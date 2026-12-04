import XCTest
import AppKit
import WebKit
@testable import Quiper

/// Refresh must act on a real address. A page with an address of its own —
/// including the page a failed load leaves behind, which commits at the
/// address that failed — re-requests that address. A page with none, the
/// initial `about:blank` a session sits on until its first load starts,
/// loads the address the session was meant to show instead, because
/// re-requesting the blank document succeeds without fetching anything and
/// strands the session on an empty page.
///
/// Every address here is a local file, so the recovery rules are exercised
/// without a network.
@MainActor
final class SessionRefreshRecoveryTests: XCTestCase {
    // WebViewManager holds its container weakly; the test must retain it.
    private var liveContainers: [NSView] = []
    private var liveWindows: [NSWindow] = []
    private var temporaryDirectory: URL?

    override func tearDownWithError() throws {
        if let temporaryDirectory {
            try? FileManager.default.removeItem(at: temporaryDirectory)
        }
        temporaryDirectory = nil
        liveContainers.removeAll()
        liveWindows.removeAll()
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("SessionRefreshRecoveryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectory = directory
        return directory
    }

    private func writePage(named name: String, in directory: URL) throws -> URL {
        let pageURL = directory.appendingPathComponent(name)
        try Data("<html><body>\(name)</body></html>".utf8).write(to: pageURL)
        return pageURL
    }

    private func makeHostWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 800, height: 600),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        liveWindows.append(window)
        return window
    }

    private func makeManager(with service: Service, in window: NSWindow) -> WebViewManager {
        let originalServices = Settings.shared.services
        addTeardownBlock {
            Settings.shared.services = originalServices
        }
        Settings.shared.services = [service]
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        liveContainers.append(container)
        window.contentView = container
        let manager = WebViewManager(containerView: container)
        manager.updateServices([service])
        return manager
    }

    private func makeService(url: String) -> Service {
        Service(name: "Refresh Recovery Engine", url: url, focus_selector: "input")
    }

    private func waitUntil(
        _ description: String,
        timeout: TimeInterval = 30,
        condition: @MainActor () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Timed out waiting for \(description)")
    }

    /// Whether the web view shows `address`. Comparisons resolve symlinks:
    /// the committed file URL WebKit reports may spell the temporary
    /// directory through its `/private` alias.
    private func isShowing(_ webView: WKWebView, address: URL) -> Bool {
        guard let committedURL = webView.url else { return false }
        return committedURL.resolvingSymlinksInPath() == address.resolvingSymlinksInPath()
    }

    /// Waits until `webView` has finished loading the document at `address`.
    /// `webView.url` alone is provisional — WebKit reports the destination
    /// as soon as a navigation starts — so a refresh issued on that reading
    /// races a load that has not committed. `isLoading` is true from the
    /// moment a load is issued until its document settles, including the
    /// failure document a failed load leaves behind.
    private func waitUntilLoaded(
        _ description: String,
        in webView: WKWebView,
        at address: URL
    ) async {
        await waitUntil(description) {
            self.isShowing(webView, address: address) && !webView.isLoading
        }
    }

    /// Waits until the navigation `webView` is running has settled.
    private func waitUntilSettled(_ description: String, in webView: WKWebView) async {
        await waitUntil(description) { !webView.isLoading }
    }

    /// The text the document showing in `webView` renders, or nil while it
    /// has none. Polls because a committed document can only be read once it
    /// has loaded.
    private func documentText(in webView: WKWebView, timeout: TimeInterval = 30) async -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let text: String? = await withCheckedContinuation { continuation in
                webView.evaluateJavaScript("document.body ? document.body.innerText : null") { value, _ in
                    continuation.resume(returning: value as? String)
                }
            }
            if let text, !text.isEmpty { return text }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return nil
    }

    func testRefreshLoadsTheAddressOfASessionThatNeverStartedOne() async throws {
        let directory = try makeTemporaryDirectory()
        let engineAddress = try writePage(named: "engine.html", in: directory)
        let service = makeService(url: engineAddress.absoluteString)
        let window = makeHostWindow()
        let manager = makeManager(with: service, in: window)
        let webView = manager.getOrCreateWebView(
            for: service,
            sessionIndex: 0,
            dragArea: nil,
            loadImmediately: false
        )
        defer {
            manager.removeWebView(for: service, sessionIndex: 0)
            window.close()
        }

        XCTAssertEqual(
            manager.refreshPlan(for: webView),
            .loadSessionAddress(engineAddress),
            "A session that never started loading must refresh to its engine's address"
        )

        manager.reload(webView)
        await waitUntilLoaded("the session's address loads", in: webView, at: engineAddress)
    }

    func testRefreshRecoversASessionStrandedOnBlank() async throws {
        let directory = try makeTemporaryDirectory()
        let sessionAddress = try writePage(named: "session.html", in: directory)
        let engineAddress = try writePage(named: "engine.html", in: directory)
        let service = makeService(url: engineAddress.absoluteString)
        let window = makeHostWindow()
        let manager = makeManager(with: service, in: window)
        let webView = manager.getOrCreateWebView(
            for: service,
            sessionIndex: 0,
            dragArea: nil,
            targetURL: sessionAddress.absoluteString,
            loadImmediately: true
        )
        defer {
            manager.removeWebView(for: service, sessionIndex: 0)
            window.close()
        }
        await waitUntilLoaded("the session's own address loads", in: webView, at: sessionAddress)

        // The reported bad state: the session settles on the initial blank
        // document, which has no address of its own.
        webView.load(URLRequest(url: URL(string: "about:blank")!))
        await waitUntil("the page settles on about:blank") {
            webView.url?.absoluteString == "about:blank" && !webView.isLoading
        }

        XCTAssertEqual(
            manager.refreshPlan(for: webView),
            .loadSessionAddress(sessionAddress),
            "A blank page must resolve to the address the session was meant to show"
        )
        manager.reload(webView)
        await waitUntilLoaded(
            "refresh brings back the session's own address",
            in: webView,
            at: sessionAddress
        )
    }

    func testRefreshKeepsAnAddressedPageOnItsOwnAddress() async throws {
        let directory = try makeTemporaryDirectory()
        let sessionAddress = try writePage(named: "session.html", in: directory)
        let engineAddress = try writePage(named: "engine.html", in: directory)
        let service = makeService(url: engineAddress.absoluteString)
        let window = makeHostWindow()
        let manager = makeManager(with: service, in: window)
        let webView = manager.getOrCreateWebView(
            for: service,
            sessionIndex: 0,
            dragArea: nil,
            targetURL: sessionAddress.absoluteString,
            loadImmediately: true
        )
        defer {
            manager.removeWebView(for: service, sessionIndex: 0)
            window.close()
        }
        await waitUntilLoaded("the session's own address loads", in: webView, at: sessionAddress)

        XCTAssertEqual(
            manager.refreshPlan(for: webView),
            .reloadDocument(sessionAddress),
            "A page with an address of its own refreshes by re-requesting that address"
        )
        manager.reload(webView)
        await waitUntilSettled("the refresh settles", in: webView)
        XCTAssertTrue(
            isShowing(webView, address: sessionAddress),
            "Refresh must never redirect an addressed page to the engine's address"
        )
    }

    func testRefreshOfAFailedInitializationTargetsTheAddressItRequested() async throws {
        let directory = try makeTemporaryDirectory()
        let engineAddress = try writePage(named: "engine.html", in: directory)
        let failedAddress = directory.appendingPathComponent("missing.html")
        let service = makeService(url: engineAddress.absoluteString)
        let window = makeHostWindow()
        let manager = makeManager(with: service, in: window)
        let webView = manager.getOrCreateWebView(
            for: service,
            sessionIndex: 0,
            dragArea: nil,
            targetURL: failedAddress.absoluteString,
            loadImmediately: true
        )
        defer {
            manager.removeWebView(for: service, sessionIndex: 0)
            window.close()
        }

        await waitUntilLoaded(
            "the failure loads its page at the failed address",
            in: webView,
            at: failedAddress
        )
        guard case .reloadDocument(let retryAddress) = manager.refreshPlan(for: webView) else {
            XCTFail("A committed error page refreshes by re-requesting its own address")
            return
        }
        XCTAssertEqual(
            retryAddress.resolvingSymlinksInPath(),
            failedAddress.resolvingSymlinksInPath(),
            "Refresh must retry the address the session failed to load, not fall back to the engine's root"
        )
    }

    func testRefreshWithNothingKnownActsOnNothingAndTheCrashRetryExplainsItself() async throws {
        // An engine whose address is itself the blank document, on a tab
        // that never loaded anything: no queued, requested, or engine
        // address qualifies, so there is nothing real to refresh.
        let service = makeService(url: "about:blank")
        let window = makeHostWindow()
        let manager = makeManager(with: service, in: window)
        let webView = manager.getOrCreateWebView(
            for: service,
            sessionIndex: 0,
            dragArea: nil,
            loadImmediately: false
        )
        defer {
            manager.removeWebView(for: service, sessionIndex: 0)
            window.close()
        }

        XCTAssertEqual(
            manager.refreshPlan(for: webView),
            .nothing,
            "With no loadable address anywhere, a refresh has nothing real to act on"
        )
        manager.reload(webView)
        let fabricatedText = await documentText(in: webView, timeout: 0.5)
        XCTAssertNil(
            fabricatedText,
            "A refresh with nothing to do must not fabricate a load error"
        )

        manager.webViewWebContentProcessDidTerminate(webView)
        let crashText = await documentText(in: webView)
        XCTAssertTrue(
            crashText?.contains(WebLoadError.Kind.contentProcessTerminated.title) == true,
            "A crash retry with nothing to re-request must surface the crash instead of ending in silence"
        )
        XCTAssertTrue(
            crashText?.contains(WebLoadError.Kind.contentProcessTerminated.message) == true,
            "The crash page must explain the failure"
        )
    }

    /// A pinned-tab engine has no single engine address: each session opens
    /// its own pinned address. Force reload and refresh recovery both resolve
    /// the session address through `sessionURL`, so a slot must never answer
    /// with the engine's own address.
    func testPinnedSessionsResolveTheirOwnPinnedAddresses() throws {
        let firstAddress = "https://pinned.example/one"
        let secondAddress = "https://pinned.example/two"
        let service = Service(
            name: "Pinned Engine",
            url: "https://pinned.example/engine",
            engineType: .pinnedTabs,
            pinnedTabURLs: [firstAddress, secondAddress],
            focus_selector: "input"
        )
        let window = makeHostWindow()
        let manager = makeManager(with: service, in: window)
        let first = manager.getOrCreateWebView(
            for: service,
            sessionIndex: 0,
            dragArea: nil,
            loadImmediately: false
        )
        let second = manager.getOrCreateWebView(
            for: service,
            sessionIndex: 1,
            dragArea: nil,
            loadImmediately: false
        )
        defer {
            manager.removeWebView(for: service, sessionIndex: 0)
            manager.removeWebView(for: service, sessionIndex: 1)
            window.close()
        }

        XCTAssertEqual(manager.sessionURL(for: first)?.absoluteString, firstAddress)
        XCTAssertEqual(manager.sessionURL(for: second)?.absoluteString, secondAddress)
        XCTAssertEqual(
            manager.refreshPlan(for: second),
            .loadSessionAddress(try XCTUnwrap(URL(string: secondAddress))),
            "Refresh recovery in a pinned tab must target that tab's pinned address"
        )
    }
}
