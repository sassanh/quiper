import Combine
import Foundation
import UIKit
import WebKit

enum WebViewSessionReadinessError: LocalizedError {
    case timedOut
    case invalidated

    var errorDescription: String? {
        switch self {
        case .timedOut:
            return "The page did not finish loading in time."
        case .invalidated:
            return "The session closed before the page finished loading."
        }
    }
}

@MainActor
final class WebViewSession: NSObject, ObservableObject, UIGestureRecognizerDelegate {
    let id: UUID
    let serviceID: UUID
    let sessionIndex: Int
    let webView: WKWebView
    let coordinator: WebSessionCoordinator

    @Published var title: String = ""
    @Published var isLoading: Bool = false
    @Published var url: URL?
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var isBarCollapsed: Bool = false
    @Published var findQuery: String = ""
    @Published var findStatusText: String? = nil
    @Published var snapshot: UIImage?
    @Published private(set) var isNavigationReady = false

    init(
        service: Service,
        sessionIndex: Int,
        initialURL: URL?,
        websiteDataStore: WKWebsiteDataStore,
        initialBackgroundColor: UIColor,
        loadImmediately: Bool = true
    ) {
        self.id = UUID()
        self.serviceID = service.id
        self.sessionIndex = sessionIndex
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = websiteDataStore
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let userContentController = WKUserContentController()
        configuration.userContentController = userContentController
        if !ContentBlockerManager.isRunningTests {
            ContentBlockerManager.shared.register(userContentController)
        }

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.underPageBackgroundColor = initialBackgroundColor
        webView.backgroundColor = initialBackgroundColor
        webView.scrollView.backgroundColor = initialBackgroundColor
        self.webView = webView
        self.coordinator = WebSessionCoordinator(
            webView: webView,
            service: service,
            sessionIndex: sessionIndex
        )
        super.init()
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.allowsBackForwardNavigationGestures = true

        installDoubleTapGesture()
        coordinator.installInputTracker()

        coordinator.onInputState = { [weak self] payload in
            self?.handleInputState(payload)
        }
        coordinator.onTitle = { [weak self] title in
            self?.title = title
            self?.onTitleChange?(title)
        }
        coordinator.onLoading = { [weak self] loading in
            self?.isLoading = loading
            if loading {
                self?.isNavigationReady = false
            }
        }
        coordinator.onURL = { [weak self] url in
            self?.url = url
            self?.onURLChange?(url)
        }
        coordinator.onNavigationState = { [weak self] canGoBack, canGoForward in
            self?.canGoBack = canGoBack
            self?.canGoForward = canGoForward
        }
        coordinator.onRememberRoutingDecision = { [weak self] host, action in
            self?.onRememberRoutingDecision?(host, action)
        }
        coordinator.onDidCommit = { [weak self] navigation in
            self?.handleDidCommit(navigation)
        }
        coordinator.onDidFinish = { [weak self] navigation in
            self?.handleDidFinish(navigation)
        }
        coordinator.onDidFail = { [weak self] error in
            self?.reportNavigationDidFail(error)
        }
        coordinator.onMainFrameNavigationBegan = { [weak self] url in
            self?.beginMainFrameNavigation(to: url)
        }
        coordinator.onLoadFailure = { [weak self] error in
            self?.reportLoadFailure(error)
        }
        coordinator.onWebContentProcessTerminated = { [weak self] in
            self?.reportWebContentTermination()
        }

        installScrollObservation()

        if let initialURL {
            self.url = initialURL
            if loadImmediately {
                load(initialURL)
            } else {
                pendingLoadURL = initialURL
            }
        }
    }

    private var pendingLoadURL: URL?
    private var activeRequestURL: URL?
    /// The navigation loading Quiper's own failure page, while it is in
    /// flight. It is the one document WebKit may finish that is not proof a
    /// real page loaded, so it must not restore the crash-retry budget.
    private(set) var failureDocumentNavigation: WKNavigation?
    private var webContentTerminationRetry = WebProcessTerminationRetryState()

    private var pendingInputState: TabInputState?
    private var lastScrollY: CGFloat = 0
    private var downwardAccumulation: CGFloat = 0
    private var upwardAccumulation: CGFloat = 0
    private var scrollObservation: NSKeyValueObservation?
    private var findDebounceTask: Task<Void, Never>?
    private var findSearch = ""
    private var findCurrentIndex = 0
    private var findTotal = 0
    private var findRequestID = 0
    private var readinessWaiters: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var readinessTimeoutTasks: [UUID: Task<Void, Never>] = [:]

    private static let collapseThreshold: CGFloat = 80
    private static let restoreThreshold: CGFloat = 40
    private static let scrollNoiseFloor: CGFloat = 1

    var onPromptRecorded: ((_ text: String, _ clearType: String) -> Void)?
    var onURLChange: ((URL) -> Void)?
    var onTitleChange: ((String) -> Void)?
    var onRememberRoutingDecision: ((_ host: String, _ action: RoutingAction) -> Void)?
    var onInputStateChanged: ((TabInputState) -> Void)?
    var onRequestRestoreInputState: (() -> TabInputState?)?
    var onInputStateCommitted: (() -> Void)?
    var onUserActivity: (() -> Void)?

    var onRingSecondTapDown: ((CGPoint) -> Void)?
    var onRingHoldBegan: (() -> Void)?
    var onRingHoldUpdate: ((CGPoint) -> Void)?
    var onRingQuickEnd: ((CGPoint) -> Void)?
    var onRingHoldEnd: ((CGPoint) -> Void)?
    var onRingCancel: (() -> Void)?
    var onSnapshot: ((UIImage?) -> Void)?

    private var ringGestureRecognizer: DoubleTapGestureRecognizer?
    private var ringTouchShield: RingTouchShield?
    private var suspendedWebViewRecognizers: [UIGestureRecognizer] = []

    /// Installs the double-tap recognizer that drives the navigation ring and
    /// disables WKWebView's built-in double-tap zoom so the two never fight. A
    /// touch shield over the page swallows the second tap so the web view never
    /// receives it (no text selection or click while the ring is open).
    private func installDoubleTapGesture() {
        disableWebViewDoubleTapZoom()

        let shield = RingTouchShield()
        shield.frame = webView.bounds
        shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.addSubview(shield)
        ringTouchShield = shield

        let recognizer = DoubleTapGestureRecognizer()
        recognizer.delegate = self
        recognizer.onFirstTapEnded = { [weak self, weak shield] location in
            self?.onUserActivity?()
            shield?.arm(at: location)
        }
        recognizer.onSecondTapDown = { [weak self, weak shield] location in
            shield?.disarm()
            self?.onRingSecondTapDown?(location)
        }
        recognizer.onHoldBegan = { [weak self] in
            self?.onRingHoldBegan?()
        }
        recognizer.onHoldUpdate = { [weak self] location in
            self?.onRingHoldUpdate?(location)
        }
        recognizer.onQuickEnd = { [weak self] location in
            self?.onRingQuickEnd?(location)
        }
        recognizer.onHoldEnd = { [weak self] location in
            self?.onRingHoldEnd?(location)
        }
        recognizer.onCancel = { [weak self, weak shield] in
            shield?.disarm()
            self?.onRingCancel?()
        }
        webView.addGestureRecognizer(recognizer)
        ringGestureRecognizer = recognizer
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    /// WKWebView handles double-tap zoom inside its own content view; disabling
    /// those recognizers leaves single-tap and scroll behavior untouched.
    private func disableWebViewDoubleTapZoom() {
        let recognizers = webView.scrollView.subviews
            .compactMap { $0.gestureRecognizers }
            .flatMap { $0 }
        for recognizer in recognizers {
            guard let tap = recognizer as? UITapGestureRecognizer,
                  tap.numberOfTapsRequired == 2 else { continue }
            tap.isEnabled = false
        }
    }

    /// Freezes the page's own gestures while the ring is open so the held
    /// finger does not scroll or select text in the web view.
    func suspendWebViewInteraction() {
        let recognizers = webView.scrollView.gestureRecognizers ?? []
        suspendedWebViewRecognizers = recognizers.filter { $0.isEnabled && $0 !== ringGestureRecognizer }
        for recognizer in suspendedWebViewRecognizers {
            recognizer.isEnabled = false
        }
    }

    func resumeWebViewInteraction() {
        for recognizer in suspendedWebViewRecognizers {
            recognizer.isEnabled = true
        }
        suspendedWebViewRecognizers = []
    }

    func handleInputState(_ payload: [String: Any]) {
        let parsed = InputStatePayload(payload)
        if parsed.wasSent,
           PromptHistoryPolicy.makeEntryIfEligible(submittedText: parsed.wasSentText) != nil {
            onPromptRecorded?(parsed.wasSentText, parsed.clearType)
        }
        let inputState = TabInputState(
            text: parsed.text,
            isContentEditable: parsed.isContentEditable,
            start: parsed.start,
            end: parsed.end
        )
        onInputStateChanged?(inputState)
        if parsed.wasSent {
            onInputStateCommitted?()
        }
    }

    func submitPrompt(_ text: String) {
        coordinator.injectAndSubmit(text)
    }

    func focusInput() {
        coordinator.focusInput(restoring: onRequestRestoreInputState?())
    }

    func setKeyboardSuppressed(_ suppressed: Bool) {
        coordinator.setKeyboardSuppressed(suppressed)
    }

    var isKeyboardSuppressed: Bool {
        coordinator.keyboardSuppressed
    }

    func updateService(_ service: Service) {
        coordinator.updateService(service)
    }

    /// Mirrors macOS: once the page finishes loading, re-apply the tab's saved
    /// input state (text + selection) into the composer so drafts survive reloads.
    func restoreInputStateIfNeeded() {
        guard let state = onRequestRestoreInputState?() else { return }
        let hasContent = !state.text.isEmpty || state.start != 0 || state.end != 0
        guard hasContent else { return }
        coordinator.focusInput(restoring: state)
    }

    func reload() {
        refresh(bypassingCache: false)
    }

    func reloadFromOrigin() {
        refresh(bypassingCache: true)
    }

    /// What a reload does for this session, decided without touching the
    /// webview. Mirrors macOS `WebViewManager.RefreshPlan`: a committed
    /// document is re-requested; before that `WKWebView.reload()` does
    /// nothing, so the address the session was asked to show is loaded
    /// instead.
    enum RefreshPlan: Equatable {
        case loadSessionAddress(URL)
        case reloadDocument(URL)
        case nothing
    }

    var refreshPlan: RefreshPlan {
        Self.refreshPlan(
            isDocumentCommitted: coordinator.isDocumentCommitted,
            documentAddress: webView.url,
            pendingAddress: pendingLoadURL,
            activeRequestAddress: activeRequestURL
        )
    }

    /// The decision behind `refreshPlan`, with its inputs named separately:
    /// a URL WebKit reports while a navigation is still provisional is not a
    /// committed document, and reloading it would be a silent no-op.
    static func refreshPlan(
        isDocumentCommitted: Bool,
        documentAddress: URL?,
        pendingAddress: URL?,
        activeRequestAddress: URL?
    ) -> RefreshPlan {
        if isDocumentCommitted,
           let documentAddress,
           Self.isLoadableAddress(documentAddress) {
            return .reloadDocument(documentAddress)
        }
        let intended = [pendingAddress, activeRequestAddress]
            .compactMap { $0 }
            .first { Self.isLoadableAddress($0) }
        if let intended {
            return .loadSessionAddress(intended)
        }
        return .nothing
    }

    private func refresh(bypassingCache: Bool) {
        switch refreshPlan {
        case .loadSessionAddress(let address):
            load(address)
        case .reloadDocument(let address):
            beginMainFrameNavigation(to: address)
            if bypassingCache {
                webView.reloadFromOrigin()
            } else {
                webView.reload()
            }
        case .nothing:
            // Re-requesting the blank document would "succeed" without
            // fetching anything, leaving the session stranded behind a
            // reload that appears to work.
            break
        }
    }

    /// Whether `url` names an address a load can fetch. The initial
    /// `about:blank` — and no address at all — do not.
    private static func isLoadableAddress(_ url: URL?) -> Bool {
        guard let urlString = url?.absoluteString else { return false }
        return !urlString.isEmpty && urlString != "about:blank"
    }

    /// Performs a fresh main-frame load of `url`. Every programmatic
    /// navigation goes through here so the address a reload would target is
    /// recorded before the request goes out.
    func load(_ url: URL) {
        if pendingLoadURL == url {
            pendingLoadURL = nil
        }
        beginMainFrameNavigation(to: url)
        webView.load(URLRequest(url: url))
    }

    /// Shows `url` in this session as an explicit user instruction, such as an
    /// address typed into the location bar. Link routing rules and a pinned
    /// tab's pinned address step aside for it.
    func loadExplicitUserURL(_ url: URL) {
        coordinator.loadExplicitUserURL(url, in: webView)
    }

    // MARK: - Load errors

    /// Mirrors macOS `beginMainFrameNavigation`: a new main-frame request
    /// started, so it is tracked as the address the page is meant to show.
    /// A failure already on screen stays there — as a real document, it is
    /// replaced only when another document commits, not when a navigation
    /// simply begins.
    func beginMainFrameNavigation(to url: URL) {
        if Self.isLoadableAddress(url) {
            activeRequestURL = url
        }
    }

    /// Mirrors macOS `handleNavigationFailure`: cancellations and benign
    /// navigation handoffs (policy interruptions, download/plug-in takeovers)
    /// never surface; every other main-frame failure becomes a page at the
    /// address that failed.
    func reportLoadFailure(_ error: Error) {
        guard WebLoadError.shouldSurface(error) else {
            return
        }
        let failure = WebLoadError(error: error, fallbackURL: activeRequestURL)
        showLoadError(failure)
    }

    /// The address a failure page stands for: the address that failed, else
    /// the address the session was asked to show, skipping the blank document
    /// a retry would "load" without fetching anything. Nil only when nothing
    /// better than the blank document is known.
    static func failurePageAddress(
        failingURL: URL?,
        pendingAddress: URL?,
        activeRequestAddress: URL?
    ) -> URL? {
        [failingURL, pendingAddress, activeRequestAddress]
            .compactMap { $0 }
            .first { isLoadableAddress($0) }
    }

    /// Shows the failure as a document at the address that failed. The page
    /// commits into history like any other, so Back, Forward, refresh, and
    /// the location bar read it from WebKit instead of the session keeping
    /// error state of its own.
    ///
    /// A failure at the address already showing needs no special case:
    /// WebKit replaces the current history entry for a load of the address
    /// it already has, so a retry that fails again updates that one page
    /// rather than stacking a second.
    private func showLoadError(_ error: WebLoadError) {
        let address = Self.failurePageAddress(
            failingURL: error.url,
            pendingAddress: pendingLoadURL,
            activeRequestAddress: activeRequestURL
        )
        commitLoadErrorPage(error, at: address)
    }

    private func commitLoadErrorPage(_ error: WebLoadError, at address: URL?) {
        let html = WebLoadErrorPage.html(for: error, address: address)
        if let address {
            // The synthetic request is Quiper's own page for an address the
            // user already asked for, not a link the page offered: it must not
            // be routed to the system browser or a prompt. Approve it exactly
            // as an explicit user load is approved, one-shot.
            coordinator.approveInPlaceLoad(of: address)
            failureDocumentNavigation = webView.loadSimulatedRequest(
                URLRequest(url: address),
                responseHTML: html
            )
        } else {
            failureDocumentNavigation = webView.loadHTMLString(html, baseURL: nil)
        }
    }

    /// A different navigation committed: a failure page still in flight will
    /// never finish, so stop pinning it.
    private func handleDidCommit(_ navigation: WKNavigation?) {
        if failureDocumentNavigation !== navigation {
            failureDocumentNavigation = nil
        }
    }

    /// A navigation finished. Only a real page proves the web process is
    /// healthy; the failure page is Quiper's own document and must not
    /// restore the crash-retry budget.
    private func handleDidFinish(_ navigation: WKNavigation?) {
        if failureDocumentNavigation === navigation {
            failureDocumentNavigation = nil
        } else {
            webContentTerminationRetry.reset()
        }
        isNavigationReady = true
        completeReadinessWaiters()
        restoreInputStateIfNeeded()
        captureSnapshot()
    }

    /// Single gate for failed navigations reaching readiness waiters. A
    /// handoff leaves the page in place and interactive — there is no
    /// follow-up navigation coming — so the session returns to ready and
    /// waiters resume successfully instead of failing with the benign
    /// NSError. Anything else keeps the existing throwing behavior. Uses
    /// `isNavigationHandoff` directly (not `shouldSurface`): this decides
    /// resume-vs-throw, and cancellations correctly keep throwing.
    func reportNavigationDidFail(_ error: Error) {
        if WebLoadError.isNavigationHandoff(error) {
            isNavigationReady = true
            completeReadinessWaiters()
        } else {
            completeReadinessWaiters(throwing: error)
        }
    }

    /// Mirrors macOS: the first web-content process crash auto-reloads once;
    /// a second crash surfaces as an error page.
    func reportWebContentTermination() {
        guard webContentTerminationRetry.shouldRetry() else {
            showLoadError(
                WebLoadError(
                    kind: .contentProcessTerminated,
                    url: webView.url ?? activeRequestURL
                )
            )
            return
        }
        if case .nothing = refreshPlan {
            // The retry is spent and there is nothing to re-request; surface
            // the crash instead of ending in a silent no-op.
            showLoadError(WebLoadError(kind: .contentProcessTerminated))
            return
        }
        refresh(bypassingCache: false)
    }

    func loadIfNeeded() {
        guard let pending = pendingLoadURL else { return }
        load(pending)
    }

    func waitUntilNavigationReady(timeout: Duration = .seconds(15)) async throws {
        if isNavigationReady {
            return
        }
        let waiterID = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                readinessWaiters[waiterID] = continuation
                readinessTimeoutTasks[waiterID] = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: timeout)
                    guard !Task.isCancelled else { return }
                    self?.completeReadinessWaiter(
                        waiterID,
                        throwing: WebViewSessionReadinessError.timedOut
                    )
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.completeReadinessWaiter(waiterID, throwing: CancellationError())
            }
        }
    }

    func stopLoading() {
        webView.stopLoading()
    }

    func invalidate() {
        findDebounceTask?.cancel()
        scrollObservation?.invalidate()
        scrollObservation = nil
        pendingLoadURL = nil
        pendingInputState = nil
        activeRequestURL = nil
        failureDocumentNavigation = nil
        findQuery = ""
        findSearch = ""
        findStatusText = nil
        snapshot = nil
        isNavigationReady = false
        completeReadinessWaiters(throwing: WebViewSessionReadinessError.invalidated)
        title = ""
        url = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        coordinator.invalidate()
        onPromptRecorded = nil
        onURLChange = nil
        onTitleChange = nil
        onRememberRoutingDecision = nil
        onInputStateChanged = nil
        onRequestRestoreInputState = nil
        onInputStateCommitted = nil
        onUserActivity = nil
        onSnapshot = nil
    }

    private func completeReadinessWaiters(throwing error: Error? = nil) {
        for waiterID in Array(readinessWaiters.keys) {
            completeReadinessWaiter(waiterID, throwing: error)
        }
    }

    private func completeReadinessWaiter(_ waiterID: UUID, throwing error: Error?) {
        readinessTimeoutTasks.removeValue(forKey: waiterID)?.cancel()
        guard let continuation = readinessWaiters.removeValue(forKey: waiterID) else { return }
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }

    func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    func goForward() {
        if webView.canGoForward { webView.goForward() }
    }
    // MARK: - Ring previews

    /// Captures the current page content so the navigation ring can show a
    /// live preview of each tab instead of a static label card.
    func captureSnapshot(completion: ((UIImage?) -> Void)? = nil) {
        guard !isLoading, webView.url != nil else {
            completion?(nil)
            return
        }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 1024
        webView.takeSnapshot(with: configuration) { [weak self] image, _ in
            guard let image else {
                completion?(nil)
                return
            }
            Task { @MainActor [weak self] in
                self?.snapshot = image
                self?.onSnapshot?(image)
                completion?(image)
            }
        }
    }

    /// Captures the current page content asynchronously and returns it, waiting
    /// (by suspending, never blocking or spinning the run loop) for WebKit to
    /// deliver the snapshot. The ring defers presentation until this returns so
    /// it opens on the exact state on screen. Bounded by a safety timeout.
    @MainActor
    func captureFreshSnapshot() async -> UIImage? {
        guard !isLoading, webView.url != nil else { return nil }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = 1024
        let image: UIImage? = await withCheckedContinuation { continuation in
            var resumed = false
            webView.takeSnapshot(with: configuration) { result, _ in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: result)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: nil)
            }
        }
        snapshot = image
        return image
    }
    // MARK: - Scroll-collapse bar

    private func installScrollObservation() {
        scrollObservation = webView.scrollView.observe(\.contentOffset, options: [.new]) { [weak self] scrollView, _ in
            MainActor.assumeIsolated {
                self?.handleScroll(
                    scrollView.contentOffset.y,
                    userInitiated: scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
                )
            }
        }
    }

    private func handleScroll(_ y: CGFloat, userInitiated: Bool) {
        if userInitiated {
            onUserActivity?()
        }
        if y <= 0 {
            lastScrollY = y
            downwardAccumulation = 0
            upwardAccumulation = 0
            isBarCollapsed = false
            return
        }
        let delta = y - lastScrollY
        lastScrollY = y
        guard abs(delta) > Self.scrollNoiseFloor else { return }

        if isBarCollapsed {
            if delta < 0 {
                upwardAccumulation += -delta
                if upwardAccumulation >= Self.restoreThreshold {
                    downwardAccumulation = 0
                    upwardAccumulation = 0
                    isBarCollapsed = false
                }
            } else {
                upwardAccumulation = 0
            }
            return
        }

        if delta > 0 {
            downwardAccumulation += delta
            if downwardAccumulation >= Self.collapseThreshold {
                downwardAccumulation = 0
                upwardAccumulation = 0
                isBarCollapsed = true
            }
        } else {
            downwardAccumulation = max(0, downwardAccumulation + delta)
        }
    }

    func expandBar() {
        downwardAccumulation = 0
        upwardAccumulation = 0
        isBarCollapsed = false
    }

    // MARK: - Find in page

    func setFindQuery(_ query: String) {
        findQuery = query
        findDebounceTask?.cancel()
        findRequestID += 1
        findStatusText = nil
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            resetFind()
            return
        }
        findDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.performFind(forward: true, newSearch: true)
        }
    }

    func stepFind(forward: Bool) {
        findDebounceTask?.cancel()
        guard !findQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        performFind(forward: forward, newSearch: false)
    }

    func resetFind() {
        findDebounceTask?.cancel()
        findRequestID += 1
        findSearch = ""
        findCurrentIndex = 0
        findTotal = 0
        findStatusText = nil
        webView.find("", configuration: WKFindConfiguration()) { _ in }
        webView.findInteraction?.dismissFindNavigator()
        webView.evaluateJavaScript(WebScripts.makeResetFindScript(), completionHandler: nil)
    }

    private func performFind(forward: Bool, newSearch: Bool) {
        let trimmed = findQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            resetFind()
            return
        }
        findRequestID += 1
        let requestID = findRequestID
        let escaped = WebScripts.escapeForJavaScript(trimmed)
        let countScript = WebScripts.makeFindMatchCountScript(search: escaped)
        webView.evaluateJavaScript(countScript) { [weak self] result, error in
            guard let self else { return }
            guard requestID == self.findRequestID,
                  trimmed == self.findQuery.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            guard error == nil else {
                self.findStatusText = "No matches"
                return
            }
            let total = (result as? NSNumber)?.intValue ?? 0
            let configuration = WKFindConfiguration()
            configuration.backwards = !forward
            configuration.caseSensitive = false
            configuration.wraps = true
            self.webView.find(trimmed, configuration: configuration) { [weak self] result in
                guard let self,
                      requestID == self.findRequestID,
                      trimmed == self.findQuery.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
                self.updateNativeFindStatus(
                    matchFound: result.matchFound,
                    search: trimmed,
                    total: total,
                    forward: forward,
                    resetIndex: newSearch
                )
            }
        }
    }

    private func updateNativeFindStatus(
        matchFound: Bool,
        search: String,
        total: Int,
        forward: Bool,
        resetIndex: Bool
    ) {
        guard matchFound else {
            findSearch = search
            findCurrentIndex = 0
            findTotal = total
            findStatusText = "No matches"
            return
        }

        let shouldReset = resetIndex || findSearch != search || findTotal != total || findCurrentIndex == 0
        findSearch = search
        findTotal = total
        if shouldReset {
            findCurrentIndex = forward ? 1 : max(total, 1)
        } else if forward {
            findCurrentIndex = findCurrentIndex >= total ? 1 : findCurrentIndex + 1
        } else {
            findCurrentIndex = findCurrentIndex <= 1 ? max(total, 1) : findCurrentIndex - 1
        }
        updateFindStatus(matchFound: true, index: findCurrentIndex, total: total)
        let escaped = WebScripts.escapeForJavaScript(search)
        webView.evaluateJavaScript(
            WebScripts.makeScrollToFindMatchScript(search: escaped, index: findCurrentIndex),
            completionHandler: nil
        )
    }

    private func updateFindStatus(matchFound: Bool, index: Int?, total: Int?) {
        if !matchFound {
            findStatusText = "No matches"
        } else if let idx = index, let total, total > 0 {
            findStatusText = "\(idx) of \(total)"
        } else {
            findStatusText = "Match found"
        }
    }
}
