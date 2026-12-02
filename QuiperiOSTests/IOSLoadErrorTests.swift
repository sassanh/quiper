import Foundation
import Testing
import WebKit
@testable import QuiperiOS

/// Covers the iOS load-failure model shared with macOS: a failure surfaces
/// as a real document at the address that failed, so Back, Forward, refresh,
/// and the location bar read it from WebKit instead of the session keeping
/// error state. Cancellations and handoffs stay invisible, and only a real
/// page restores the crash-retry budget.
@MainActor
@Suite(.serialized)
struct IOSLoadErrorTests {

    @Test func cancellationsNeverSurface() {
        let session = makeSession()

        session.reportLoadFailure(URLError(.cancelled))

        #expect(session.failureDocumentNavigation == nil)
    }

    @Test func navigationHandoffsNeverSurface() {
        let session = makeSession()

        session.reportLoadFailure(NSError(domain: "WebKitErrorDomain", code: 102))
        #expect(session.failureDocumentNavigation == nil)

        session.reportLoadFailure(NSError(domain: "WebKitErrorDomain", code: 204))
        #expect(session.failureDocumentNavigation == nil)
    }

    @Test func navigationHandoffRestoresReadinessAndResumesWaiters() async throws {
        let session = makeSession()
        #expect(!session.isNavigationReady)

        let waiter = Task { try await session.waitUntilNavigationReady(timeout: .seconds(5)) }
        try? await Task.sleep(for: .milliseconds(50))
        session.reportNavigationDidFail(NSError(domain: "WebKitErrorDomain", code: 102))

        try await waiter.value
        #expect(session.isNavigationReady)
        // A later command finds the session ready instead of timing out.
        try await session.waitUntilNavigationReady(timeout: .seconds(1))
    }

    @Test func navigationFailureStillThrowsToWaiters() async throws {
        let session = makeSession()

        let waiter = Task { try await session.waitUntilNavigationReady(timeout: .seconds(5)) }
        try? await Task.sleep(for: .milliseconds(50))
        session.reportNavigationDidFail(URLError(.timedOut))

        await #expect(throws: URLError(.timedOut)) {
            try await waiter.value
        }
        #expect(!session.isNavigationReady)
    }

    @Test func failurePagePrefersTheAddressThatFailed() throws {
        let failedURL = try #require(URL(string: "https://failed.example/page"))
        let intendedURL = try #require(URL(string: "https://engine.example.com/chat"))

        #expect(
            WebViewSession.failurePageAddress(
                failingURL: failedURL,
                pendingAddress: intendedURL,
                activeRequestAddress: intendedURL
            ) == failedURL
        )
    }

    @Test func failurePageFallsBackToTheAddressTheSessionWasMeantToShow() throws {
        let pendingURL = try #require(URL(string: "https://pending.example/page"))
        let activeURL = try #require(URL(string: "https://active.example/page"))

        #expect(
            WebViewSession.failurePageAddress(
                failingURL: nil,
                pendingAddress: pendingURL,
                activeRequestAddress: activeURL
            ) == pendingURL
        )
        #expect(
            WebViewSession.failurePageAddress(
                failingURL: nil,
                pendingAddress: nil,
                activeRequestAddress: activeURL
            ) == activeURL
        )
    }

    @Test func failurePageSkipsTheBlankDocument() {
        #expect(
            WebViewSession.failurePageAddress(
                failingURL: URL(string: "about:blank"),
                pendingAddress: URL(string: "about:blank"),
                activeRequestAddress: nil
            ) == nil
        )
    }

    /// The failed page is a document at the failed address, not an overlay:
    /// it shows its reason and refresh re-requests that address.
    @Test func failurePageCommitsAtTheFailedAddress() async throws {
        let failedURL = try #require(URL(string: "https://unit-test.invalid/chat"))
        let session = makeSession()

        session.beginMainFrameNavigation(to: failedURL)
        session.reportLoadFailure(URLError(.cannotConnectToHost))
        #expect(session.failureDocumentNavigation != nil)

        await waitUntil("the failure page commits at the failed address") {
            session.webView.url == failedURL && session.failureDocumentNavigation == nil
        }

        let text = await renderedText(in: session.webView)
        #expect(text?.contains(WebLoadError.Kind.connectionUnavailable.title) == true)

        guard case .reloadDocument(let retryAddress) = session.refreshPlan else {
            Issue.record("A committed failure page must refresh by re-requesting its own address")
            return
        }
        #expect(retryAddress == failedURL)
    }

    /// The failure page replaces a page only when another document commits.
    /// A navigation beginning does not touch it, exactly as for any document
    /// already on screen.
    @Test func newNavigationDoesNotClearThePageOnScreen() throws {
        let failedURL = try #require(URL(string: "https://engine.example.com/chat"))
        let nextURL = try #require(URL(string: "https://engine.example.com/other"))
        let session = makeSession()

        session.beginMainFrameNavigation(to: failedURL)
        session.reportLoadFailure(URLError(.timedOut))
        let failureNavigation = try #require(session.failureDocumentNavigation)

        session.beginMainFrameNavigation(to: nextURL)

        #expect(session.failureDocumentNavigation === failureNavigation)
    }

    /// Back from a failure page returns to the page the failed navigation
    /// started from, and Forward returns to the failed address.
    @Test func backFromAFailureReturnsToThePageItCameFrom() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("IOSLoadErrorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let startPage = directory.appendingPathComponent("start.html")
        try Data("<html><body>start</body></html>".utf8).write(to: startPage)
        let failedURL = try #require(URL(string: "https://unit-test.invalid/chat"))
        let session = makeSession()

        session.webView.loadFileURL(startPage, allowingReadAccessTo: directory)
        await waitUntilCommitted("the start page commits", in: session, at: startPage)

        session.beginMainFrameNavigation(to: failedURL)
        session.reportLoadFailure(URLError(.cannotConnectToHost))
        await waitUntil("the failure page commits") {
            session.webView.url == failedURL && session.failureDocumentNavigation == nil
        }

        #expect(session.webView.canGoBack)
        session.webView.goBack()
        await waitUntilCommitted("Back returns to the start page", in: session, at: startPage)
        await waitUntil("Back leaves the failed page ahead") {
            session.webView.canGoForward
        }

        #expect(session.webView.canGoForward)
        session.webView.goForward()
        await waitUntilCommitted("Forward returns to the failed address", in: session, at: failedURL)
    }

    @Test func firstTerminationAutoRecoversAndSecondSurfaces() throws {
        let intended = try #require(URL(string: "https://unit-test.invalid/chat"))
        let session = makeSession(initialURL: intended, loadImmediately: true)

        session.reportWebContentTermination()
        #expect(session.failureDocumentNavigation == nil)

        session.reportWebContentTermination()
        #expect(session.failureDocumentNavigation != nil)
    }

    /// With no address to re-request, the first termination cannot recover;
    /// it must surface the crash instead of spending the retry on a silent
    /// no-op that leaves the page dead and unexplained.
    @Test func firstTerminationWithNoAddressSurfaces() {
        let session = makeSession()

        session.reportWebContentTermination()

        #expect(session.failureDocumentNavigation != nil)
    }

    /// A first load that never commits leaves `webView.url` nil. The address
    /// the session was asked to show is still the right reload target, so
    /// reload must load it instead of asking WebKit to reload nothing.
    @Test func reloadBeforeAnyCommitLoadsTheIntendedAddress() throws {
        let intended = try #require(URL(string: "https://unit-test.invalid/chat"))
        let session = makeSession(initialURL: intended, loadImmediately: false)

        #expect(session.refreshPlan == .loadSessionAddress(intended))

        session.reload()

        #expect(session.webView.isLoading)
    }

    /// The reported black page: the first load was cancelled, which is not a
    /// failure and surfaces no page, but reload must still recover it.
    @Test func cancelledFirstLoadStillRecoversOnReload() throws {
        let intended = try #require(URL(string: "https://unit-test.invalid/chat"))
        let session = makeSession(initialURL: intended, loadImmediately: true)

        session.reportLoadFailure(URLError(.cancelled))

        #expect(session.failureDocumentNavigation == nil)
        #expect(session.refreshPlan == .loadSessionAddress(intended))
    }

    @Test func reloadWithNoAddressDoesNothing() {
        let session = makeSession()

        #expect(session.refreshPlan == .nothing)

        session.reload()

        #expect(!session.webView.isLoading)
    }

    @Test func aLoadRecordsTheReloadTargetBeforePolicyRuns() throws {
        let intended = try #require(URL(string: "https://unit-test.invalid/chat"))
        let session = makeSession()

        session.load(intended)

        #expect(session.refreshPlan == .loadSessionAddress(intended))
    }

    /// Some WebKit versions report a navigation's URL while it is still
    /// provisional. `WKWebView.reload()` does nothing without a committed
    /// document, so a known address alone must not plan a document reload.
    @Test func provisionalAddressIsNotACommittedDocument() throws {
        let intended = try #require(URL(string: "https://unit-test.invalid/chat"))

        let plan = WebViewSession.refreshPlan(
            isDocumentCommitted: false,
            documentAddress: intended,
            pendingAddress: nil,
            activeRequestAddress: intended
        )

        #expect(plan == .loadSessionAddress(intended))
    }

    @Test func committedDocumentIsReRequestedInPlace() throws {
        let committed = try #require(URL(string: "https://engine.example.com/chat"))
        let requested = try #require(URL(string: "https://engine.example.com/other"))

        let plan = WebViewSession.refreshPlan(
            isDocumentCommitted: true,
            documentAddress: committed,
            pendingAddress: requested,
            activeRequestAddress: nil
        )

        #expect(plan == .reloadDocument(committed))
    }

    /// Waits for `url` to be the committed document, not merely the address
    /// WebKit reports while the navigation is still provisional. History and
    /// Back/Forward state change only when the document commits.
    private func waitUntilCommitted(
        _ description: String,
        in session: WebViewSession,
        at url: URL,
        timeout: Duration = .seconds(5)
    ) async {
        await waitUntil(description, timeout: timeout) {
            session.coordinator.isDocumentCommitted
                && session.webView.url?.resolvingSymlinksInPath() == url.resolvingSymlinksInPath()
        }
    }

    private func waitUntil(
        _ description: String,
        timeout: Duration = .seconds(5),
        condition: @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("Timed out waiting for \(description)")
    }

    private func renderedText(in webView: WKWebView, timeout: Duration = .seconds(5)) async -> String? {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            let text: String? = await withCheckedContinuation { continuation in
                webView.evaluateJavaScript("document.body ? document.body.innerText : null") { value, _ in
                    continuation.resume(returning: value as? String)
                }
            }
            if let text, !text.isEmpty { return text }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    private func makeSession(
        initialURL: URL? = nil,
        loadImmediately: Bool = false
    ) -> WebViewSession {
        WebViewSession(
            service: Service(name: "Load Error Test", url: "https://example.com", focus_selector: ""),
            sessionIndex: 0,
            initialURL: initialURL,
            websiteDataStore: .nonPersistent(),
            initialBackgroundColor: .black,
            loadImmediately: loadImmediately
        )
    }
}
