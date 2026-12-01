import Foundation
import Testing
import WebKit
@testable import QuiperiOS

/// Covers the iOS load-error state machine that mirrors macOS
/// `WebViewManager`'s failure handling: cancellations stay invisible,
/// failures keep their URL for retry, and new navigations clear the panel.
@MainActor
@Suite(.serialized)
struct IOSLoadErrorTests {

    @Test func cancellationsNeverSurface() {
        let session = makeSession()

        session.reportLoadFailure(URLError(.cancelled))

        #expect(session.loadError == nil)
    }

    @Test func navigationHandoffsNeverSurface() {
        let session = makeSession()

        session.reportLoadFailure(NSError(domain: "WebKitErrorDomain", code: 102))
        #expect(session.loadError == nil)

        session.reportLoadFailure(NSError(domain: "WebKitErrorDomain", code: 204))
        #expect(session.loadError == nil)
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

    @Test func navigationFailureSurfacesWithRetryURL() throws {
        let session = makeSession()
        let failedURL = try #require(URL(string: "https://engine.example.com/chat"))

        session.beginMainFrameNavigation(to: failedURL)
        session.reportLoadFailure(URLError(.cannotConnectToHost))

        let error = try #require(session.loadError)
        #expect(error.kind == .connectionUnavailable)
        #expect(error.url == failedURL)
    }

    @Test func newNavigationClearsError() throws {
        let session = makeSession()
        let failedURL = try #require(URL(string: "https://engine.example.com/chat"))
        let nextURL = try #require(URL(string: "https://engine.example.com/other"))

        session.beginMainFrameNavigation(to: failedURL)
        session.reportLoadFailure(URLError(.timedOut))
        #expect(session.loadError != nil)

        session.beginMainFrameNavigation(to: nextURL)
        #expect(session.loadError == nil)
    }

    @Test func firstTerminationAutoRecoversAndSecondSurfaces() throws {
        let intended = try #require(URL(string: "https://unit-test.invalid/chat"))
        let session = makeSession(initialURL: intended, loadImmediately: true)

        session.reportWebContentTermination()
        #expect(session.loadError == nil)

        session.reportWebContentTermination()
        let error = try #require(session.loadError)
        #expect(error.kind == .contentProcessTerminated)
    }

    /// With no address to re-request, the first termination cannot recover;
    /// it must surface the crash instead of spending the retry on a silent
    /// no-op that leaves the page dead and unexplained.
    @Test func firstTerminationWithNoAddressSurfaces() {
        let session = makeSession()

        session.reportWebContentTermination()

        #expect(session.loadError?.kind == .contentProcessTerminated)
    }

    @Test func retryStartsLoadingTheFailedURL() throws {
        let session = makeSession()
        let failedURL = try #require(URL(string: "https://unit-test.invalid/chat"))

        session.beginMainFrameNavigation(to: failedURL)
        session.reportLoadFailure(URLError(.cannotConnectToHost))

        session.retryFailedLoad()

        #expect(session.loadError == nil)
        #expect(session.webView.isLoading)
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
    /// failure and surfaces no overlay, but reload must still recover it.
    @Test func cancelledFirstLoadStillRecoversOnReload() throws {
        let intended = try #require(URL(string: "https://unit-test.invalid/chat"))
        let session = makeSession(initialURL: intended, loadImmediately: true)

        session.reportLoadFailure(URLError(.cancelled))

        #expect(session.loadError == nil)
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
