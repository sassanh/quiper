import AppKit
import WebKit
import Combine

@MainActor
protocol WebViewManagerDelegate: AnyObject {
    func webViewDidUpdateTitle(_ title: String, for webView: WKWebView)
    func webViewDidUpdateLoading(_ isLoading: Bool, for webView: WKWebView)
    func webViewDidUpdateFullscreenState(_ state: WKWebView.FullscreenState, for webView: WKWebView)
    func webViewDidFinishNavigation(_ webView: WKWebView)
    func engineDidUnlock(serviceID: UUID)
    func inputStateRequestSave()
    /// The user chose Suggest Selector in the webview context menu.
    /// `viewPoint` is in the webview's own coordinates at click time.
    func webViewDidRequestSelectorSuggest(_ webView: WKWebView, at viewPoint: NSPoint)
    /// A link context menu item chose private open. The controller opens
    /// `url` in a private sub-window owned by the source tab.
    func webView(_ webView: WKWebView, didRequestPrivateLinkOpen url: URL)
    /// A popup title was right-clicked: build the shared page-title context
    /// menu for the popup's page — the same menu the main window's title
    /// shows, with every action targeting this page.
    func makeTitleContextMenu(for webView: WKWebView?) -> NSMenu
    /// A popup title was clicked: toggle the location bar over `hostWindow`.
    /// The bar hosts on the window it addresses, so a popup gets its own.
    func toggleLocationBarHUD(for hostWindow: NSWindow?)
    /// `hostWindow` minimized to its toolbar: dismiss the location bar if
    /// it hosts there — below a toolbar-only strip it would float over
    /// the desktop with no page under it.
    func hideLocationBarHUD(ifHostedOn hostWindow: NSWindow)
    /// A popup finished collapsing to — or expanding from — its
    /// minimized strip. Minimized windows are exempt from the focus-loss
    /// dim, so landing on or off the strip changes which rule applies and
    /// the appearance must be re-judged.
    func popupCollapseStateDidChange()
}

@MainActor
final class WebViewWrapperView: NSView {
    weak var interactiveOverlayView: NSView?
    /// The page this wrapper hosts.
    weak var pageView: WKWebView?

    override func hitTest(_ point: NSPoint) -> NSView? {
        // `point` arrives in the superview's coordinates (AppKit contract).
        // Convert to our own coordinates to test against the overlay's frame.
        let pointInSelf: NSPoint
        if let parent = superview {
            pointInSelf = convert(point, from: parent)
        } else {
            // No superview (isolated unit test): assume the point is already local.
            pointInSelf = point
        }

        if let overlay = interactiveOverlayView, !overlay.isHidden, overlay.superview === self {
            if overlay.frame.contains(pointInSelf),
               let hitView = overlay.hitTest(pointInSelf) {
                return hitView
            }
        }

        return super.hitTest(point)
    }
}

@MainActor
final class WebViewManager: NSObject {
    weak var delegate: WebViewManagerDelegate?

    /// Identity of one restorable popup: owning session plus normalized URL.
    /// Count-based (not boolean) so legit same-URL duplicates survive.
    private struct PopupOwnerURL: Hashable, Sendable {
        let serviceID: UUID
        let sessionIndex: Int
        let url: String
    }
    
    // Storage
    var webviewsByID: [UUID: [Int: WKWebView]] = [:]
    private var wrappersByID: [UUID: [Int: NSView]] = [:]
    private var serviceIDsByWebView: [ObjectIdentifier: UUID] = [:]
    // Session-owned popups: each popup webview maps to the tab that opened
    // it (or the owner inherited from a parent popup). The window registry
    // holds the windows until their close path unregisters them.
    private var popupOwnerByToken: [ObjectIdentifier: TabIdentifier] = [:]
    private var popupWindowsByToken: [ObjectIdentifier: PopupWindow] = [:]
    private var popupCreationOrder: [ObjectIdentifier: Int] = [:]
    // Terminal windows the user hid with the terminal toggle. Hiding keeps
    // the window and its surface alive; session visibility syncs leave it
    // ordered out until the toggle shows it again.
    private var userHiddenPopupTokens: Set<ObjectIdentifier> = []
    private var popupCreationCounter = 0
    // Live popup stacking, back to front (the last entry renders on top).
    // The window tree stays in AppKit's parent links; this sequence is the
    // single source for where each branch sits in it. Sibling order comes
    // from interaction — a popup taking key status raises its whole branch
    // — never from creation time. The show pass, the parent-key repair,
    // and new-popup insertion all replay this one sequence, so z-order
    // survives hide/show cycles and clicks on the parent alike.
    private var popupStackingOrder: [ObjectIdentifier] = []
    // The launch restore's record: for each session, the window its k-th
    // saved popup became (weakly). The focus descriptor's
    // owner-and-occurrence resolves through here — the same
    // owner-position identity the save wrote the descriptor from — so no
    // visibility or URL filter can shift the position between save and
    // restore. The opener resolution shares this record.
    private var restoredPopupWindowsByOwnerPosition: [TabIdentifier: [Int: WeakWindowReference]] = [:]
    private var popupFindBars: [ObjectIdentifier: FindBarViewController] = [:]
    // Intended URL (normalized) for restored popups whose load has not
    // committed yet: consulted by snapshot and dedup until the live URL
    // takes over. Cleared on commit, failure, or close.
    // The saved URL of a restored popup, keyed by its webview: its identity
    // in snapshots and dedup, set at creation and living until a usable
    // http(s) address replaces it (didFinish) or the popup unregisters.
    // A failure never replaces it: a failed load never committed.
    private var popupPendingURLByToken: [ObjectIdentifier: String] = [:]
    private var pendingLazyLoadURLs: [ObjectIdentifier: String] = [:]
    private var lastKnownTitlesByWebView: [ObjectIdentifier: String] = [:]
    private var activeRequestURLsByWebView: [ObjectIdentifier: URL] = [:]
    /// The load committing Quiper's own failure document, if one is in
    /// flight. `didFinish` compares against it so the crash-retry budget
    /// reset — which a real page's success earns — stays off that document.
    private var failureDocumentNavigationByWebView: [ObjectIdentifier: WKNavigation] = [:]
    // Context-menu link recording: the latest recorder posting, and when its
    // menu opened. A posting answers a menu only from the same webview and
    // only from within the delivery allowance before the menu opened or any
    // time after it; postings outside that window are ignored. What the
    // allowance does and does not guarantee is stated with
    // `ContextLinkRecording.menuDeliveryAllowance`.
    private var pendingContextLinkRecording: ContextLinkRecording?
    private var contextMenuOpenedAt: Date?
    /// One in-flight plain-click prediction for the open link menu: its href
    /// can trail the menu or never arrive (pages without the recorder), so
    /// the bold item resolves through this slot. Superseded by the next menu
    /// open, the next request, or the webview's removal.
    private var pendingPlainClickPrediction: PlainClickPrediction?
    private var processTerminationRetryStates: [ObjectIdentifier: WebProcessTerminationRetryState] = [:]
    /// One in-flight download: kept alive until WebKit reports it finished or
    /// failed, together with the engine page that started it so the
    /// destination decision knows whose storage (if any) the file belongs to.
    private final class ActiveDownload {
        let download: WKDownload
        let serviceID: UUID?
        weak var webView: WKWebView?
        /// Set when the destination is decided: the gate's record of where
        /// this download writes and what it may replace, settled once WebKit
        /// reports the outcome.
        var resolvedDestination: DownloadDestination.ResolvedDestination?

        init(download: WKDownload, serviceID: UUID?, webView: WKWebView?) {
            self.download = download
            self.serviceID = serviceID
            self.webView = webView
        }
    }
    private var activeDownloads: [ObjectIdentifier: ActiveDownload] = [:]
    
    // State needed for logic
    private var services: [Service] = []
    private var zoomLevels: [UUID: CGFloat] = [:]
    private(set) var windowHasFocus = true
    
    // Dependencies
    private weak var containerView: NSView?
    private weak var dragArea: NSView? // for positioning below
    private var currentContentFrame: NSRect?
    
    // Test support
    private var navigationContinuations: [ObjectIdentifier: CheckedContinuation<Void, Never>] = [:]
    private var initialLoadAwaitingFocus = Set<ObjectIdentifier>()
    private var notificationBridges: [ObjectIdentifier: WebNotificationBridge] = [:]
    private var tabInputStates: [UUID: [Int: TabInputState]] = [:]
    private var tabPromptHistories: [UUID: [Int: [PromptHistoryEntry]]] = [:]
    private var tabPromptHistoryEnabledOverrides: [UUID: [Int: Bool]] = [:]
    // MARK: - Private-webview tracking
    // Private state is owned entirely by Quiper: a webview is private
    // exactly when it runs on an isolated ephemeral store. Only private
    // sub-windows and their descendant popups qualify — main-window tabs
    // are always normal. Registration happens at creation; removal clears
    // it. Page scripts never participate, and private webviews receive no
    // injected scripts or handlers, so websites cannot detect Quiper
    // through them.
    private var privateWebviewTokens: Set<ObjectIdentifier> = []
    /// One-shot approvals for in-place main-frame loads, by webview. An
    /// approval belongs to the webview that asked for it — a typed address,
    /// or the failure page's own synthetic request — so another webview
    /// loading the same URL still makes its own routing decision. Each is
    /// keyed by the address in WebKit's canonical form, the form the policy
    /// decision reports, so the request the approval was meant for is the
    /// one that consumes it.
    private var approvedAddressesByWebView: [ObjectIdentifier: Set<String>] = [:]
    /// Webviews whose in-flight main-frame navigation is allowed to stay
    /// where it is. Armed whenever a main-frame navigation is allowed in
    /// place and consulted while it is still provisional: a request that
    /// continues that navigation — a redirect, which arrives as a `.other`
    /// request — is followed, so it opens where the navigation was going
    /// instead of being routed again. `.other` is also the type script
    /// navigations and meta refreshes carry, so one arriving while the
    /// navigation is still provisional follows it too; WebKit offers no
    /// way to tell them apart at this decision point. Disarmed by the
    /// next decision that is not a follow, by a programmatic load, and by
    /// every end of navigation: commit, failure, download, stop, teardown.
    private var inPlaceNavigations: Set<ObjectIdentifier> = []
    private var cancellables = Set<AnyCancellable>()

    init(containerView: NSView) {
        self.containerView = containerView
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(webDataClearedNotification(_:)), name: .webDataCleared, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(promptHistoryLimitChangedNotification(_:)), name: .promptHistoryLimitChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(engineCustomCSSChangedNotification(_:)), name: .engineCustomCSSChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(enginePromptSelectorChangedNotification(_:)), name: .enginePromptSelectorChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applicationWillTerminateNotification(_:)), name: NSApplication.willTerminateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(popupDidBecomeKey(_:)), name: .quiperKeyWindowDidBecomeKey, object: nil)
        Settings.shared.$enablePromptHistory
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshAllRecordingIndicators()
            }
            .store(in: &cancellables)
        Settings.shared.$promptRecordingIndicatorStyle
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshAllRecordingIndicators()
            }
            .store(in: &cancellables)
    }
    
    func updateServices(_ newServices: [Service]) {
        // Commit-only: engine deletes and encryption flips destroy live tabs,
        // so the callers that mutate settings (Settings delete/erase/migrate
        // flows) warn through TabCloseGate before reaching this.
        let incomingIDs = Set(newServices.map { $0.id })
        let existingIDs = Set(webviewsByID.keys)

        let removedIDs = existingIDs.subtracting(incomingIDs)
        for id in removedIDs {
            closePopups(forServiceID: id)
            if let removedWebviews = webviewsByID[id] {
                removedWebviews.values.forEach { tearDownWebView($0) }
            }
            webviewsByID.removeValue(forKey: id)
            wrappersByID.removeValue(forKey: id)
        }

        // Also check if any existing service has changed its encryption status
        // or engine type. Both change what a session loads: encryption swaps
        // the backing store, and the engine type swaps the session URLs, so
        // live webviews would otherwise keep serving stale addresses.
        for newService in newServices {
            if let existingWebviews = webviewsByID[newService.id] {
                if let oldService = self.services.first(where: { $0.id == newService.id }),
                   oldService.isEncrypted != newService.isEncrypted
                    || oldService.engineType != newService.engineType {
                    NSLog("[WebViewManager] Engine configuration changed for service %@. Tearing down existing webviews.", newService.name)
                    closePopups(forServiceID: newService.id)
                    existingWebviews.values.forEach { tearDownWebView($0) }
                    webviewsByID[newService.id] = [:]
                    wrappersByID[newService.id] = [:]
                }
            }
        }
        
        for service in newServices where webviewsByID[service.id] == nil {
            webviewsByID[service.id] = [:]
            wrappersByID[service.id] = [:]
        }
        
        self.services = newServices
        let incomingServiceIDs = Set(newServices.map { $0.id })

        for serviceID in tabInputStates.keys {
            if !incomingServiceIDs.contains(serviceID) {
                tabInputStates.removeValue(forKey: serviceID)
            }
        }
        for serviceID in tabPromptHistories.keys {
            if !incomingServiceIDs.contains(serviceID) {
                tabPromptHistories.removeValue(forKey: serviceID)
            }
        }
        for serviceID in tabPromptHistoryEnabledOverrides.keys {
            if !incomingServiceIDs.contains(serviceID) {
                tabPromptHistoryEnabledOverrides.removeValue(forKey: serviceID)
            }
        }
    }
    
    func updateZoomLevels(_ levels: [UUID: CGFloat]) {
        self.zoomLevels = levels
        for service in services {
            guard let level = levels[service.id] else { continue }
            for entry in webViews(for: service.id) {
                entry.webView.pageZoom = level
            }
        }
    }
    
    func applyZoom(_ level: CGFloat, for serviceID: UUID) {
        zoomLevels[serviceID] = level
        guard services.contains(where: { $0.id == serviceID }) else { return }
        for entry in webViews(for: serviceID) {
            entry.webView.pageZoom = level
        }
    }

    /// Single gate for engine stylesheet changes: rebuilds the creation-time
    /// user scripts so later navigations start with the current CSS, and
    /// pushes it into every live session by updating the tagged style
    /// element. Callers never care why it changed (user edit, Hide, template
    /// sync toggle): persisting posts `.engineCustomCSSChanged`, which lands
    /// here. Covers tabs and popups alike. Private webviews are skipped:
    /// their pages stay marker-free.
    func refreshCustomCSS(for serviceID: UUID) {
        for (_, webView) in webViews(for: serviceID) {
            syncEngineUserScripts(to: webView)
            applyCurrentCustomCSS(to: webView)
        }
    }

    /// Rebuilds the webview's creation-time user scripts with the current
    /// stylesheet and prompt selector. User scripts are captured at creation,
    /// so without this the next navigation replays stale CSS until `didFinish`
    /// patches the live page — the visible flash of unhidden elements.
    private func syncEngineUserScripts(to webView: WKWebView) {
        guard !isPrivateWebView(webView),
              let (snapshotService, _) = findServiceAndSession(for: webView),
              let service = Self.authoritativeService(for: snapshotService.id, snapshot: services)
        else { return }
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        Self.addEngineUserScripts(to: controller, service: service)
        // The wipe above also strips the injected ad-blocking userscripts;
        // restore them so later navigations keep their ad layer.
        ContentBlockerManager.shared.reinstallInjectedScripts(on: controller)
        notificationBridges[ObjectIdentifier(webView)]?.reinstall()
    }

    /// Single source for engine page scripts: the custom stylesheet plus the
    /// input tracking and context-menu scripts. Creation and CSS/selector
    /// refreshes both go through here so later navigations never replay stale
    /// content.
    private static func addEngineUserScripts(to controller: WKUserContentController, service: Service) {
        let cssToInject = Settings.shared.customCSS(for: service)
        if !cssToInject.isEmpty {
            let userScript = WKUserScript(source: WebScripts.makeCustomCSSInjectionScript(css: cssToInject), injectionTime: .atDocumentStart, forMainFrameOnly: false)
            controller.addUserScript(userScript)
        }

        // Inject input setter interceptor script at document start
        let startScript = WebScripts.makeValueSetterInterceptorScript()
        controller.addUserScript(startScript)

        // Inject input state tracking user script
        let inputScript = WebScripts.makeInputStateTrackerScript(
            selector: Settings.shared.promptInputSelector(for: service),
            initiallyActive: false
        )
        controller.addUserScript(inputScript)

        // Record right-click points for context-menu direct picking
        controller.addUserScript(WebScripts.makeContextMenuRecorderScript())
    }

    /// Pushes the webview's engine stylesheet into its live page. Idempotent:
    /// the tagged node is created or updated, never duplicated. Also runs on
    /// every finished navigation, since loads re-run the creation-time script
    /// with whatever CSS was current at webview creation.
    private func applyCurrentCustomCSS(to webView: WKWebView) {
        guard !isPrivateWebView(webView),
              let (snapshotService, _) = findServiceAndSession(for: webView),
              let service = Self.authoritativeService(for: snapshotService.id, snapshot: services)
        else { return }
        webView.evaluateJavaScript(
            WebScripts.makeCustomCSSInjectionScript(css: Settings.shared.customCSS(for: service)),
            completionHandler: nil
        )
    }

    /// Fresh settings record by ID, falling back to the snapshot. Manager
    /// snapshots lag Settings mutations (e.g. a template-synced engine going
    /// custom), and resolving CSS from stale flags pushes the wrong
    /// stylesheet — typically the bare template on the first change.
    static func authoritativeService(for serviceID: UUID, snapshot: [Service]) -> Service? {
        Settings.shared.services.first(where: { $0.id == serviceID })
            ?? snapshot.first(where: { $0.id == serviceID })
    }
    
    func getWebView(for service: Service, sessionIndex: Int) -> WKWebView? {
        webviewsByID[service.id]?[sessionIndex]
    }

    /// Every live webview belonging to `serviceID`: session tabs plus their
    /// popups, each paired with the session it belongs to. Service-scoped
    /// state (stylesheets, prompt selectors, zoom, indicators) must reach all
    /// of them through here or tabs and popups drift apart.
    func webViews(for serviceID: UUID) -> [(sessionIndex: Int, webView: WKWebView)] {
        var result: [(sessionIndex: Int, webView: WKWebView)] = []
        if let sessionMap = webviewsByID[serviceID] {
            result += sessionMap.map { (sessionIndex: $0.key, webView: $0.value) }
        }
        for (token, owner) in popupOwnerByToken where owner.serviceID == serviceID {
            guard let webView = popupWindowsByToken[token]?.hostedWebView else { continue }
            result.append((sessionIndex: owner.sessionIndex, webView: webView))
        }
        return result
    }

    // Authoritative element-fullscreen signal: WebKit reports the fullscreen state
    // directly on the webview, so no window/space inference is involved.
    func webViewInFullScreen() -> WKWebView? {
        for sessionMap in webviewsByID.values {
            for webView in sessionMap.values {
                if webView.fullscreenState == .inFullscreen || webView.fullscreenState == .enteringFullscreen {
                    return webView
                }
            }
        }
        return nil
    }

    func sessionTitle(for service: Service, sessionIndex: Int) -> String? {
        guard let webView = getWebView(for: service, sessionIndex: sessionIndex) else { return nil }
        let token = ObjectIdentifier(webView)
        return Self.normalizedTitle(webView.title) ?? lastKnownTitlesByWebView[token]
    }
    
    func removeWebView(for service: Service, sessionIndex: Int) {
        removeWebView(for: service.id, sessionIndex: sessionIndex)
    }

    /// Commit-only primitive behind `TabCloseGate` (`TabCloseGate.swift`):
    /// destroying a webview drops whatever page state it holds, so callers
    /// must confirm `beforeunload` through `requestCloseTabs` (or a
    /// pre-confirmed settings/quit flow) before reaching this.
    func removeWebView(for serviceID: UUID, sessionIndex: Int) {
        // Close owned popups first: the tab's popups must go even when the
        // webview itself is already gone (early return below).
        closePopups(for: TabIdentifier(serviceID: serviceID, sessionIndex: sessionIndex))
        guard let webView = webviewsByID[serviceID]?[sessionIndex] else { return }
        tearDownWebView(webView)
        webviewsByID[serviceID]?.removeValue(forKey: sessionIndex)
        wrappersByID[serviceID]?.removeValue(forKey: sessionIndex)
        tabInputStates[serviceID]?.removeValue(forKey: sessionIndex)
        tabPromptHistories[serviceID]?.removeValue(forKey: sessionIndex)
        tabPromptHistoryEnabledOverrides[serviceID]?.removeValue(forKey: sessionIndex)
    }

    func getOpenSessionTitlesState() -> [UUID: [Int: String]] {
        var state: [UUID: [Int: String]] = [:]

        for service in services {
            guard let sessionIndices = webviewsByID[service.id]?.keys else { continue }
            let titles = sessionIndices.reduce(into: [Int: String]()) { result, sessionIndex in
                if let title = sessionTitle(for: service, sessionIndex: sessionIndex) {
                    result[sessionIndex] = title
                }
            }
            if !titles.isEmpty {
                state[service.id] = titles
            }
        }

        return state
    }

    func getOpenSessionsState() -> [UUID: [Int: String]] {
        var state: [UUID: [Int: String]] = [:]
        let currentSavedState = Settings.shared.persistedTabState?.openTabs

        for service in services {
            // Pinned-tab URLs live in the engine definition and never persist.
            guard !service.isPinnedTabs else { continue }
            guard let sessionMap = webviewsByID[service.id] else { continue }
            var sessionURLs: [Int: String] = [:]
            for (idx, webView) in sessionMap {
                if let committedURL = webView.url, Self.isLoadableAddress(committedURL) {
                    sessionURLs[idx] = committedURL.absoluteString
                } else if let previouslySavedURL = currentSavedState?[service.id]?[idx], !previouslySavedURL.isEmpty {
                    sessionURLs[idx] = previouslySavedURL
                } else {
                    sessionURLs[idx] = service.url
                }
            }
            if !sessionURLs.isEmpty {
                state[service.id] = sessionURLs
            }
        }
        return state
    }

    // MARK: - Private-state record
    //
    // A webview is private exactly when it runs on an isolated ephemeral
    // store: a private sub-window or a popup descended from one. Creation
    // registers the token; teardown clears it. Nothing else writes it.

    /// Whether the webview is private — a private sub-window or a popup of
    /// one. Never persists.
    func isPrivateWebView(_ webView: WKWebView) -> Bool {
        privateWebviewTokens.contains(ObjectIdentifier(webView))
    }

    /// Registers the creation flag for a private webview.
    private func registerPrivateWebView(_ webView: WKWebView) {
        privateWebviewTokens.insert(ObjectIdentifier(webView))
    }

    func getOpenSessionsInputState() -> [UUID: [Int: TabInputState]] {
        tabInputStates
    }

    func getTabInputState(for serviceID: UUID, sessionIndex: Int) -> TabInputState? {
        return tabInputStates[serviceID]?[sessionIndex]
    }

    func setTabInputState(_ state: TabInputState, for serviceID: UUID, sessionIndex: Int) {
        if tabInputStates[serviceID] == nil {
            tabInputStates[serviceID] = [:]
        }
        tabInputStates[serviceID]?[sessionIndex] = state
    }

    func restoreTabInputStates(_ states: [UUID: [Int: TabInputState]]) {
        for (id, sessionMap) in states {
            if self.tabInputStates[id] == nil {
                self.tabInputStates[id] = [:]
            }
            for (idx, state) in sessionMap {
                self.tabInputStates[id]?[idx] = state
            }
        }
    }

    func getOpenSessionsPromptHistories() -> [UUID: [Int: [PromptHistoryEntry]]] {
        tabPromptHistories
    }

    func getOpenSessionsPromptHistoryOverrides() -> [UUID: [Int: Bool]] {
        tabPromptHistoryEnabledOverrides
    }

    func restoreTabPromptHistories(_ states: [UUID: [Int: [PromptHistoryEntry]]]) {
        for (id, sessionMap) in states {
            if self.tabPromptHistories[id] == nil {
                self.tabPromptHistories[id] = [:]
            }
            for (idx, history) in sessionMap {
                self.tabPromptHistories[id]?[idx] = Self.trimmedPromptHistory(history)
            }
        }
    }

    func restoreTabPromptHistoryOverrides(_ states: [UUID: [Int: Bool]]) {
        for (id, sessionMap) in states {
            if self.tabPromptHistoryEnabledOverrides[id] == nil {
                self.tabPromptHistoryEnabledOverrides[id] = [:]
            }
            for (idx, override) in sessionMap {
                self.tabPromptHistoryEnabledOverrides[id]?[idx] = override
            }
        }
    }

    func getPromptHistory(for serviceID: UUID, sessionIndex: Int) -> [PromptHistoryEntry] {
        return tabPromptHistories[serviceID]?[sessionIndex] ?? []
    }

    func addPromptHistoryEntry(_ entry: PromptHistoryEntry, for serviceID: UUID, sessionIndex: Int) {
        if tabPromptHistories[serviceID] == nil {
            tabPromptHistories[serviceID] = [:]
        }
        if tabPromptHistories[serviceID]?[sessionIndex] == nil {
            tabPromptHistories[serviceID]?[sessionIndex] = []
        }
        
        tabPromptHistories[serviceID]?[sessionIndex]?.removeAll(where: { $0.text == entry.text })
        
        tabPromptHistories[serviceID]?[sessionIndex]?.append(entry)
        trimPromptHistory(for: serviceID, sessionIndex: sessionIndex)
    }

    private static func trimmedPromptHistory(_ history: [PromptHistoryEntry]) -> [PromptHistoryEntry] {
        let limit = Settings.clampedPromptHistoryLimit(Settings.shared.promptHistoryLimit)
        guard history.count > limit else { return history }
        return Array(history.suffix(limit))
    }

    private func trimPromptHistory(for serviceID: UUID, sessionIndex: Int) {
        guard let history = tabPromptHistories[serviceID]?[sessionIndex] else { return }
        tabPromptHistories[serviceID]?[sessionIndex] = Self.trimmedPromptHistory(history)
    }

    private func trimAllPromptHistories() {
        for serviceID in tabPromptHistories.keys {
            guard let sessionMap = tabPromptHistories[serviceID] else { continue }
            for sessionIndex in sessionMap.keys {
                trimPromptHistory(for: serviceID, sessionIndex: sessionIndex)
            }
        }
    }

    func clearPromptHistory(for serviceID: UUID, sessionIndex: Int) {
        tabPromptHistories[serviceID]?.removeValue(forKey: sessionIndex)
    }

    func deletePromptHistoryEntry(_ entry: PromptHistoryEntry, for serviceID: UUID, sessionIndex: Int) {
        guard var history = tabPromptHistories[serviceID]?[sessionIndex] else { return }
        if let idx = history.firstIndex(of: entry) {
            history.remove(at: idx)
            tabPromptHistories[serviceID]?[sessionIndex] = history
        }
    }

    func isPromptHistoryEnabled(for serviceID: UUID, sessionIndex: Int) -> Bool {
        guard Settings.shared.enablePromptHistory else {
            return false
        }
        if let override = tabPromptHistoryEnabledOverrides[serviceID]?[sessionIndex] {
            return override
        }
        return true
    }

    func setPromptHistoryEnabled(_ enabled: Bool, for serviceID: UUID, sessionIndex: Int) {
        if tabPromptHistoryEnabledOverrides[serviceID] == nil {
            tabPromptHistoryEnabledOverrides[serviceID] = [:]
        }
        tabPromptHistoryEnabledOverrides[serviceID]?[sessionIndex] = enabled
        guard let service = services.first(where: { $0.id == serviceID }) else { return }
        // The tab plus its popups: the indicator follows the setting on every
        // page of that session, not just the main-window one.
        for entry in webViews(for: serviceID) where entry.sessionIndex == sessionIndex {
            pushRecordingIndicatorState(to: entry.webView, service: service, sessionIndex: sessionIndex)
        }
    }

    /// Whether the composer should show the recording indicator for this session.
    func shouldShowRecordingIndicator(for service: Service, sessionIndex: Int) -> Bool {
        Settings.shared.promptRecordingIndicatorStyle != .off
            && service.preservePrompt
            && isPromptHistoryEnabled(for: service.id, sessionIndex: sessionIndex)
    }

    func pushRecordingIndicatorState(to webView: WKWebView) {
        guard !isPrivateWebView(webView),
              let (service, sessionIndex) = findServiceAndSession(for: webView) else { return }
        pushRecordingIndicatorState(to: webView, service: service, sessionIndex: sessionIndex)
    }

    func pushRecordingIndicatorState(to webView: WKWebView, service: Service, sessionIndex: Int) {
        guard !isPrivateWebView(webView) else { return }
        applyRecordingIndicatorState(to: webView, service: service, sessionIndex: sessionIndex)
        // Re-evaluate rather than replaying stale state if visibility/settings change during the delay.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self, weak webView] in
            guard let self, let webView else { return }
            self.applyRecordingIndicatorState(to: webView, service: service, sessionIndex: sessionIndex)
        }
    }

    private func applyRecordingIndicatorState(to webView: WKWebView, service: Service, sessionIndex: Int) {
        let isVisible = isWebContentVisible(webView)
        let enabled = isVisible && shouldShowRecordingIndicator(for: service, sessionIndex: sessionIndex)
        let style: String
        switch Settings.shared.promptRecordingIndicatorStyle {
        case .glow:
            style = "glow"
        case .dashed:
            style = "dashed"
        case .off:
            style = "off"
        }
        let focusValue = windowHasFocus ? "true" : "false"
        let js = """
        window.__quiperRecordingIndicatorStyle = "\(style)";
        window.__quiperRecordingEnabled = \(enabled ? "true" : "false");
        document.documentElement.dataset.quiperFocus = "\(focusValue)";
        if (typeof window.__quiperUpdateRecordingIndicator === 'function') {
            window.__quiperUpdateRecordingIndicator();
        } else {
            // Script not ready yet (document still loading); retry shortly.
            setTimeout(function() {
                if (typeof window.__quiperUpdateRecordingIndicator === 'function') {
                    window.__quiperUpdateRecordingIndicator();
                }
            }, 400);
        }
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Focus-loss dim for the main window's session pages, so focus loss
    /// reads through the page itself; popups are judged per window via
    /// `setPopupContentFocusLossLevel(_:for:)`. Clicks on the overlay are
    /// still caught by the focus shield above the session wrappers, never
    /// by the page.
    private var lastSessionContentLevel: FocusLossLevel = .clear

    /// The main window's session wrappers — one population of the hosted
    /// web content, kept apart from popups because each window dims by
    /// its own focus.
    private var sessionWrappers: [WebViewWrapperView] {
        wrappersByID.values
            .flatMap { $0.values }
            .compactMap { $0 as? WebViewWrapperView }
    }

    func setSessionContentFocusLossLevel(_ level: FocusLossLevel) {
        guard lastSessionContentLevel != level else { return }
        lastSessionContentLevel = level
        for wrapper in sessionWrappers {
            wrapper.alphaValue = level.alpha
        }
    }

    /// Focus-loss dim for one popup's window, judged from that window's
    /// own tier: only the popup holding key status renders clear; a popup
    /// on the key window's ancestor/descendant line takes the standard
    /// dim; a popup outside that line renders dimmed harder. A minimized
    /// strip is exempt from all of it — it is chrome, not content, and
    /// has no inactive look to drop — so while collapsed it renders
    /// clear at every tier. For windows that do dim, the toolbar dims
    /// exactly with the page and its title strengthens to stay readable
    /// through the dim.
    func setPopupContentFocusLossLevel(_ level: FocusLossLevel, for popupWindow: NSWindow) {
        guard let popup = popupWindowsByToken.values.first(where: { $0 === popupWindow }) else { return }
        let effectiveLevel = popup.isCollapsed ? FocusLossLevel.clear : level
        popup.toolbarView.setFocusLossDimmed(effectiveLevel)
        if let hostedWebView = popup.hostedWebView,
           let wrapper = hostingWrapper(for: hostedWebView) {
            wrapper.alphaValue = effectiveLevel.alpha
        } else {
            popup.hostedTerminalView?.alphaValue = effectiveLevel.alpha
        }
    }

    /// Pushes window focus to every managed webview so the composer recording
    /// indicator can hide its animations while Quiper as a whole is
    /// unfocused — any of the overlay's windows being key counts as focused,
    /// so a recording keeps showing while the user works in a popup.
    /// Private webviews are skipped: they carry no Quiper markers and must
    /// stay marker-free.
    func setWindowHasFocus(_ focused: Bool) {
        guard windowHasFocus != focused else { return }
        windowHasFocus = focused
        // Re-evaluate indicator visibility against the new focus state.
        // applyRecordingIndicatorState stamps the dataset, covering pages
        // whose document was replaced since the last push.
        refreshAllRecordingIndicators()
    }

    func refreshAllRecordingIndicators() {
        for service in services {
            for entry in webViews(for: service.id) {
                pushRecordingIndicatorState(to: entry.webView, service: service, sessionIndex: entry.sessionIndex)
            }
        }
    }

    /// The single answer to "which Quiper view hosts this webView right
    /// now". Returns nil while WebKit hosts the webView in its
    /// element-fullscreen window — the superview is then a WebKit-owned
    /// view — and when the webView is unhosted. Every consumer that would
    /// lay out, hide, or re-parent a hosting wrapper goes through here:
    /// acting on WebKit's fullscreen view would corrupt the fullscreen
    /// Space (overlay layout would shrink the edge-to-edge fullscreen
    /// content to the Quiper window's frame in the bottom-left corner).
    private func hostingWrapper(for webView: WKWebView) -> WebViewWrapperView? {
        webView.superview as? WebViewWrapperView
    }

    /// Whether a managed webview is actually on screen. Ordered-out windows
    /// (hidden-session popups, hidden overlay) hide their content regardless
    /// of wrapper state; session tabs additionally hide behind their
    /// wrapper's flag while the overlay stays up. Every consumer of "is this
    /// page visible" goes through here so tabs and popups answer identically.
    func isWebContentVisible(_ webView: WKWebView) -> Bool {
        guard let window = webView.window, window.isVisible else { return false }
        // Fullscreen-hosted or unhosted: no wrapper flag to consult, and a
        // visible window means the page itself is on screen.
        guard let wrapper = hostingWrapper(for: webView) else { return true }
        return !wrapper.isHidden
    }

    /// Syncs the page's input-tracker activation. Every
    /// `__quiperInputTrackerActive` write goes through here so marker-free
    /// (private) pages are never touched, no matter the caller's context.
    func pushInputTrackerState(_ active: Bool, to webView: WKWebView) {
        guard !isPrivateWebView(webView) else {
            return
        }
        webView.evaluateJavaScript(
            "window.__quiperInputTrackerActive = \(active ? "true" : "false");",
            completionHandler: nil
        )
    }

    func didReceiveInputTrackerReadyMessage(_ message: WKScriptMessage) {
        guard message.name == "quiperInputTrackerReady",
              message.frameInfo.isMainFrame,
              let webView = message.webView,
              let (service, sessionIndex) = findServiceAndSession(for: webView) else {
            return
        }

        pushInputTrackerState(isWebContentVisible(webView), to: webView)
        pushRecordingIndicatorState(to: webView, service: service, sessionIndex: sessionIndex)
    }

    func didReceiveInputStateMessage(_ message: WKScriptMessage) {
        NSLog("[Quiper] didReceiveInputStateMessage: name=\(message.name)")
        guard message.name == "quiperInputState" else {
            NSLog("[Quiper] [Error] message name mismatch: \(message.name)")
            return
        }
        
        guard let payload = message.body as? [String: Any] else {
            NSLog("[Quiper] [Error] message body is not a dictionary: \(String(describing: message.body))")
            return
        }

        let parsed = InputStatePayload(payload)

        NSLog("[Quiper] [Payload] Received input state payload: textLength=\(parsed.text.count), wasSent=\(parsed.wasSent), sentTextLength=\(parsed.wasSentText.count), clearType=\(parsed.clearType)")

        guard let webView = message.webView,
              let (service, sessionIndex) = findServiceAndSession(for: webView) else {
            NSLog("[Quiper] [Error] webView or service/sessionIndex not found in mapping")
            return
        }

        NSLog("[Quiper] [State] Target service: \(service.name), sessionIndex: \(sessionIndex), preservePrompt: \(service.preservePrompt)")

        guard service.preservePrompt else {
            return
        }

        if parsed.wasSent {
            let clearType = parsed.clearType
            var shouldRecord = false
            if clearType == "submit" {
                shouldRecord = Settings.shared.promptHistoryRecordOnSubmit
            } else if clearType == "cmdBackspace" {
                shouldRecord = Settings.shared.promptHistoryRecordOnCmdBackspace
            } else if clearType == "selectionClear" {
                shouldRecord = Settings.shared.promptHistoryRecordOnSelectionClear
            }

            NSLog("[Quiper] [History] wasSent is true. Text length: \(parsed.wasSentText.count), clearType: \(clearType), shouldRecord: \(shouldRecord)")

            if shouldRecord {
                let trimmedCount = parsed.wasSentText.trimmingCharacters(in: .whitespacesAndNewlines).count
                if let newEntry = PromptHistoryPolicy.makeEntryIfEligible(submittedText: parsed.wasSentText),
                   isPromptHistoryEnabled(for: service.id, sessionIndex: sessionIndex) {
                    addPromptHistoryEntry(newEntry, for: service.id, sessionIndex: sessionIndex)
                    acknowledgePromptSaved(in: webView, service: service, sessionIndex: sessionIndex)
                    NSLog("[Quiper] [History] Successfully added entry to session \(sessionIndex) prompt history")
                    self.delegate?.inputStateRequestSave()
                } else {
                    NSLog("[Quiper] [History] Entry ignored. Trimmed length: \(trimmedCount), enabled: \(isPromptHistoryEnabled(for: service.id, sessionIndex: sessionIndex))")
                }
            }
        }

        let inputState = TabInputState(text: parsed.text, isContentEditable: parsed.isContentEditable, start: parsed.start, end: parsed.end)
        setTabInputState(inputState, for: service.id, sessionIndex: sessionIndex)

        if parsed.wasSent {
            self.delegate?.inputStateRequestSave()
        }
    }

    private func acknowledgePromptSaved(in webView: WKWebView, service: Service, sessionIndex: Int) {
        guard shouldShowRecordingIndicator(for: service, sessionIndex: sessionIndex) else {
            return
        }
        webView.evaluateJavaScript(
            """
            if (typeof window.__quiperAcknowledgePromptSaved === 'function') {
                window.__quiperAcknowledgePromptSaved();
            }
            """,
            completionHandler: nil
        )
    }

    /// Session membership for a managed webview: a session tab resolves to
    /// itself; a popup resolves to the tab that owns it. Single lookup behind
    /// every per-message decision (input tracking, prompt history, selector
    /// suggest, live stylesheet patches, pinned routing), so both populations
    /// behave identically and neither can be looked up through a diverging
    /// path. Nil for unknown webviews and for popups whose owner session is
    /// gone.
    func findServiceAndSession(for webView: WKWebView) -> (Service, Int)? {
        let token = ObjectIdentifier(webView)
        guard let serviceID = serviceIDsByWebView[token],
              let service = services.first(where: { $0.id == serviceID }) else {
            return nil
        }
        if let sessionMap = webviewsByID[serviceID],
           let match = sessionMap.first(where: { $0.value === webView }) {
            return (service, match.key)
        }
        if let owner = popupOwnerByToken[token],
           owner.serviceID == serviceID,
           webviewsByID[serviceID]?[owner.sessionIndex] != nil {
            return (service, owner.sessionIndex)
        }
        return nil
    }

    /// Whether this webview is a session's own pinned tab rather than a popup
    /// opened from that session. Pinned-tab semantics — an address that never
    /// navigates in place on its own — belong to the tab itself; a popup lives
    /// under the same engine but browses like any other window, so a landing
    /// page it carries may redirect itself in place instead of being diverted
    /// into yet another window and stranded behind it.
    func isPinnedTabSurface(_ webView: WKWebView) -> Bool {
        guard let service = service(for: webView),
              service.isPinnedTabs,
              let (_, sessionIndex) = findServiceAndSession(for: webView) else { return false }
        return webviewsByID[service.id]?[sessionIndex] === webView
    }
    
    #if DEBUG
    func mockReceiveInputStateMessage(payload: [String: Any], service: Service, sessionIndex: Int) {
        let parsed = InputStatePayload(payload)

        guard service.preservePrompt else {
            return
        }

        if parsed.wasSent {
            let clearType = parsed.clearType
            var shouldRecord = false
            if clearType == "submit" {
                shouldRecord = Settings.shared.promptHistoryRecordOnSubmit
            } else if clearType == "cmdBackspace" {
                shouldRecord = Settings.shared.promptHistoryRecordOnCmdBackspace
            } else if clearType == "selectionClear" {
                shouldRecord = Settings.shared.promptHistoryRecordOnSelectionClear
            }

            if shouldRecord {
                if let newEntry = PromptHistoryPolicy.makeEntryIfEligible(submittedText: parsed.wasSentText),
                   isPromptHistoryEnabled(for: service.id, sessionIndex: sessionIndex) {
                    addPromptHistoryEntry(newEntry, for: service.id, sessionIndex: sessionIndex)
                }
            }
        }

        let inputState = TabInputState(text: parsed.text, isContentEditable: parsed.isContentEditable, start: parsed.start, end: parsed.end)
        setTabInputState(inputState, for: service.id, sessionIndex: sessionIndex)
    }
    #endif

    @objc private func promptHistoryLimitChangedNotification(_ notification: Notification) {
        trimAllPromptHistories()
    }

    @objc private func engineCustomCSSChangedNotification(_ notification: Notification) {
        guard let serviceID = notification.object as? UUID else { return }
        refreshCustomCSS(for: serviceID)
    }

    /// Prompt selector edits take effect on the next navigation, never the
    /// live page: unlike CSS there is no live patch, and unlike iOS there is
    /// no reload, since reloading would drop form and scroll state. Focus
    /// paths already resolve the fresh selector, so only the background input
    /// tracker lags until navigation.
    @objc private func enginePromptSelectorChangedNotification(_ notification: Notification) {
        guard let serviceID = notification.object as? UUID else { return }
        for (_, webView) in webViews(for: serviceID) {
            syncEngineUserScripts(to: webView)
        }
    }

    
    private func resolvedService(for service: Service) -> Service {
        Settings.shared.services.first(where: { $0.id == service.id }) ?? service
    }

    func getOrCreateWebView(for inputService: Service, sessionIndex: Int, dragArea: NSView?, targetURL: String? = nil, restoredTitle: String? = nil, loadImmediately: Bool = true) -> WKWebView {
        let service = resolvedService(for: inputService)
        if let dragArea = dragArea {
            self.dragArea = dragArea
        }
        
        if let existing = webviewsByID[service.id]?[sessionIndex] {
            retainTitle(restoredTitle, for: existing)
            return existing
        }
        
        guard let contentView = containerView else {
            fatalError("WebViewManager containerView is nil")
        }
        
        // Calculate frame - use current content frame if available (e.g. border expansion active)
        let frame: NSRect
        if let contentFrame = currentContentFrame {
            frame = contentFrame
        } else {
            let isHeaderHidden = Settings.shared.topBarVisibility == .hidden
            let dragHeight = isHeaderHidden ? 0 : (self.dragArea?.bounds.height ?? 0)
            let availableHeight = contentView.bounds.height - dragHeight
            let isBottom = Settings.shared.dragAreaPosition == .bottom
            frame = NSRect(
                x: 0,
                y: isBottom ? dragHeight : 0,
                width: contentView.bounds.width,
                height: availableHeight
            )
        }
        
        // Wrapper View (Holds WebView + Docked Inspector)
        let wrapperView = WebViewWrapperView(frame: frame)
        wrapperView.autoresizingMask = []
        wrapperView.wantsLayer = true
        wrapperView.layer?.cornerRadius = Constants.WINDOW_CORNER_RADIUS
        updateMaskedCorners(for: wrapperView)
        wrapperView.layer?.masksToBounds = true
        wrapperView.alphaValue = lastSessionContentLevel.alpha
        wrapperView.isHidden = true
        
        let isUnlocked = !service.isEncrypted || EncryptedVolumeManager.shared.isUnlocked(for: service.id)
        
        // WebView inside Wrapper (non-persistent while locked, persistent once unlocked).
        let webview = createWebViewInstance(
            for: service,
            sessionIndex: sessionIndex,
            bounds: wrapperView.bounds,
            isPersistent: isUnlocked
        )
        wrapperView.pageView = webview
        wrapperView.addSubview(webview)

        // Add Wrapper to Container
        if let dragArea = self.dragArea {
            contentView.addSubview(wrapperView, positioned: .below, relativeTo: dragArea)
        } else {
            contentView.addSubview(wrapperView)
        }
        
        if webviewsByID[service.id] == nil {
            webviewsByID[service.id] = [:]
        }
        webviewsByID[service.id]?[sessionIndex] = webview
        
        if wrappersByID[service.id] == nil {
            wrappersByID[service.id] = [:]
        }
        wrappersByID[service.id]?[sessionIndex] = wrapperView
        
        serviceIDsByWebView[ObjectIdentifier(webview)] = service.id
        
        let token = ObjectIdentifier(webview)
        retainTitle(restoredTitle, for: webview)
        initialLoadAwaitingFocus.insert(token)
        
        // Clean up any existing LockOverlayView from previous states
        for subview in wrapperView.subviews {
            if subview is LockOverlayView {
                subview.removeFromSuperview()
            }
        }
        
        // Pinned-tab engines always resolve the session's pinned URL from the
        // engine definition; saved or passed-in addresses are never trusted.
        let requestedURLString: String
        if service.isPinnedTabs {
            requestedURLString = service.pinnedURL(for: sessionIndex) ?? ""
        } else {
            requestedURLString = targetURL ?? service.url
        }

        // Load initial address through the load gate, so the address this
        // session was meant to show is recorded before the request goes
        // out and a failure stays retryable and refresh-recoverable.
        if service.isEncrypted {
            if EncryptedVolumeManager.shared.isUnlocked(for: service.id) {
                if loadImmediately {
                    let activeURLString = requestedURLString
                    if let url = URL(string: activeURLString) {
                        load(url, in: webview)
                    } else {
                        showLoadError(WebLoadError(kind: .invalidURL), for: webview)
                    }
                } else {
                    pendingLazyLoadURLs[token] = requestedURLString
                }
            } else {
                // Show LockOverlayView on top of wrapper
                let serviceId = service.id
                let requestedURL = targetURL
                
                var lockOverlayRef: LockOverlayView? = nil
                let lockOverlay = LockOverlayView(frame: wrapperView.bounds, serviceName: service.name) { [weak self, weak webview, weak wrapperView] context in
                    NSLog("[LockOverlay] onUnlock closure entered")
                    guard let self = self else {
                        NSLog("[LockOverlay] self (WebViewManager) is nil, aborting")
                        return
                    }
                    guard let webview = webview else {
                        NSLog("[LockOverlay] webview is nil, aborting")
                        return
                    }
                    guard let wrapperView = wrapperView else {
                        NSLog("[LockOverlay] wrapperView is nil, aborting")
                        return
                    }
                    
                    guard let overlay = lockOverlayRef else { return }
                    
                    overlay.startLoading()
                    
                    NSLog("[LockOverlay] All references valid, starting Task")
                    Task { @MainActor in
                        do {
                            overlay.updateStatus("Authenticating...")
                            NSLog("[LockOverlay] Retrieving key from Keychain for service %@", serviceId.uuidString)
                            let key = try await SecureStorageManager.shared.retrieveKeyFromKeychain(for: serviceId, context: context)
                            NSLog("[LockOverlay] Key retrieved successfully")
                            
                            overlay.updateStatus("Mounting encrypted volume...")
                            if !EncryptedVolumeManager.shared.bundleExists(for: serviceId) {
                                NSLog("[LockOverlay] Creating new volume")
                                try await EncryptedVolumeManager.shared.createVolume(for: serviceId, passphrase: key)
                            }
                            NSLog("[LockOverlay] Mounting volume")
                            try await EncryptedVolumeManager.shared.mountVolume(for: serviceId, passphrase: key)
                            
                            // Metadata migration: move engine metadata from settings into secure bundle
                            if let currentService = Settings.shared.services.first(where: { $0.id == serviceId }),
                               EngineMetadataMigrationManager.shared.hasLegacyMetadata(for: currentService) {
                                overlay.updateStatus("Migrating engine metadata...")
                                do {
                                    try await EngineMetadataMigrationManager.shared.migrateMetadata(for: serviceId, context: context)
                                } catch {
                                    NSLog("[MetadataMigration] Migration failed for %@: %@", serviceId.uuidString, error.localizedDescription)
                                }
                            }
                            
                            // Refresh the authoritative service model before creating the
                            // persistent webview. The locked webview captured a pre-unlock
                            // Service value, which intentionally omits migrated metadata.
                            let unlockedService = try EngineMetadataMigrationManager.shared.loadMetadataForUnlockedService(serviceId)
                            self.updateServices(Settings.shared.services)
                            
                            overlay.updateStatus("Loading secure session...")
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                            
                            // Shared teardown of the placeholder: stops loading,
                            // detaches the notification bridge, clears delegates,
                            // scripts, handlers, observation, and token
                            // bookkeeping, then removes it and its wrapper.
                            self.tearDownWebContent(webview, hostingWrapper: wrapperView)
                            
                            // Remove lock overlay
                            for subview in wrapperView.subviews {
                                if subview is LockOverlayView {
                                    subview.removeFromSuperview()
                                }
                            }
                            
                            // Create the real persistent webview
                            let realWebView = self.createWebViewInstance(for: unlockedService, sessionIndex: sessionIndex, bounds: wrapperView.bounds, isPersistent: true)
                            wrapperView.pageView = realWebView
                            wrapperView.addSubview(realWebView)
                            
                            // Update maps
                            self.webviewsByID[unlockedService.id]?[sessionIndex] = realWebView
                            self.serviceIDsByWebView[ObjectIdentifier(realWebView)] = unlockedService.id
                            
                            // Load real URL
                            var targetURLString: String
                            if unlockedService.isPinnedTabs {
                                targetURLString = unlockedService.pinnedURL(for: sessionIndex) ?? ""
                            } else {
                                targetURLString = requestedURL ?? unlockedService.url
                            }
                            if Settings.shared.tabSurvivalPolicy != .never {
                                let stateURL = EncryptedVolumeManager.shared.tabStateURL(for: serviceId)
                                if let data = try? Data(contentsOf: stateURL),
                                   let state = try? JSONDecoder().decode(SecureTabState.self, from: data) {
                                    // Pinned-tab URLs come from the engine
                                    // definition; saved addresses never win.
                                    if !unlockedService.isPinnedTabs, let saved = state.openTabs[sessionIndex] {
                                        targetURLString = saved
                                    }
                                    if let secureInputs = state.tabInputs {
                                        self.restoreTabInputStates([unlockedService.id: secureInputs])
                                    }
                                    if let secureHistories = state.tabPromptHistories {
                                        self.restoreTabPromptHistories([unlockedService.id: secureHistories])
                                    }
                                    if let secureOverrides = state.tabPromptHistoryEnabledOverrides {
                                        self.restoreTabPromptHistoryOverrides([unlockedService.id: secureOverrides])
                                    }
                                }
                            }
                            
                            if let url = URL(string: targetURLString) {
                                NSLog("[LockOverlay] Loading URL: %@", targetURLString)
                                self.load(url, in: realWebView)
                            } else {
                                self.showLoadError(WebLoadError(kind: .invalidURL), for: realWebView)
                            }
                            
                            overlay.stopLoading()
                            
                            NSLog("[LockOverlay] Unlock complete")
                            self.delegate?.engineDidUnlock(serviceID: serviceId)
                        } catch {
                            NSLog("[LockOverlay] Error: %@", error.localizedDescription)
                            let errString = error.localizedDescription
                            if errString.contains("Canceled") || errString.contains("cancel") || errString.contains("denied") {
                                // User cancelled biometric prompt
                                overlay.stopLoading()
                                return
                            }
                            
                            overlay.showError(error.localizedDescription)
                        }
                    }
                }
                lockOverlayRef = lockOverlay
                wrapperView.addSubview(lockOverlay)
            }
        } else {
            // Unencrypted path: clear any leftover symlinks
            let fileManager = FileManager.default
            if let libraryURL = fileManager.urls(for: .libraryDirectory, in: .userDomainMask).first {
                let targetLinkURL = libraryURL
                    .appendingPathComponent("WebKit")
                    .appendingPathComponent("WebsiteData")
                    .appendingPathComponent("Custom")
                    .appendingPathComponent(service.id.uuidString)
                
                if fileManager.fileExists(atPath: targetLinkURL.path) {
                    var isDir: ObjCBool = false
                    if fileManager.fileExists(atPath: targetLinkURL.path, isDirectory: &isDir) {
                        let attrs = try? fileManager.attributesOfItem(atPath: targetLinkURL.path)
                        if attrs?[.type] as? FileAttributeType == .typeSymbolicLink {
                            try? fileManager.removeItem(at: targetLinkURL)
                        }
                    }
                }
            }
            
            if loadImmediately {
                let activeURLString = requestedURLString
                if let url = URL(string: activeURLString) {
                    load(url, in: webview)
                } else {
                    showLoadError(WebLoadError(kind: .invalidURL), for: webview)
                }
            } else {
                pendingLazyLoadURLs[token] = requestedURLString
            }
        }
        
        return webview
    }
    
    /// Single gate for the media playback preferences WebKit defaults off
    /// for macOS WKWebView: element fullscreen (public API) and
    /// picture-in-picture. The PiP default is false for the WebKit frontend
    /// on macOS (true only on iOS/Safari, per `AllowsPictureInPictureMediaPlayback`
    /// in WebKit's `UnifiedWebPreferences.yaml`); without it,
    /// `webkitSupportsPresentationMode('picture-in-picture')` is false and
    /// the native PiP control stays disabled even for a playing video. The
    /// setter exists as `_setAllowsPictureInPictureMediaPlayback:` since
    /// macOS 10.13 (`WKPreferencesPrivate.h`), applied here with the same KVC
    /// approach as `developerExtrasEnabled`. The setter is private, so verify
    /// it with `responds(to:)` before KVC: a missing key would otherwise
    /// raise. Session and popup webviews both go through here so neither path
    /// can lose PiP.
    private static func applyMediaPlaybackPreferences(to preferences: WKPreferences) {
        preferences.isElementFullscreenEnabled = true
        let pictureInPictureSetter = NSSelectorFromString("_setAllowsPictureInPictureMediaPlayback:")
        guard preferences.responds(to: pictureInPictureSetter) else { return }
        preferences.setValue(true, forKey: "allowsPictureInPictureMediaPlayback")
    }

    /// Builds a session webview's configuration. Storage policy is the only
    /// session-specific input: locked tabs get an isolated store, unlocked
    /// ones the engine's own data store. Everything else — injected content,
    /// handlers, dressing, observation — comes from `makeManagedWebView`, the
    /// single creation gate shared with popups.
    private func createWebViewInstance(for service: Service, sessionIndex: Int, bounds: NSRect, isPersistent: Bool) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController = WKUserContentController()
        let isRunningTests = RuntimeEnvironment.areXCTestClassesLoaded || RuntimeEnvironment.isXCTestInjected
        if isPersistent && !isRunningTests {
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: service.id)
        } else {
            config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        }

        return makeManagedWebView(
            configuration: config,
            frame: bounds,
            service: service,
            sessionIndex: sessionIndex,
            isQuiperPrivate: false
        )
    }

    /// Single creation gate for every managed webview — session tabs and
    /// popups alike. The caller supplies the configuration (its data store is
    /// hosting policy the gate must not touch); this gate owns everything
    /// that must be identical across both populations: engine scripts and
    /// message handlers on the webview's own content controller, page
    /// preferences, the `ContextMenuWebView` class, user agent, background
    /// drawing, zoom, delegates, the notification bridge, and key-value
    /// observation. Marker-free (private) webviews get none of the injected
    /// content, so websites cannot detect Quiper through them.
    private func makeManagedWebView(
        configuration: WKWebViewConfiguration,
        frame: NSRect,
        service: Service,
        sessionIndex: Int,
        isQuiperPrivate: Bool
    ) -> WKWebView {
        let userContentController = configuration.userContentController
        if !isQuiperPrivate {
            Self.addEngineUserScripts(to: userContentController, service: service)

            let inputHandler = InputStateScriptMessageHandler(manager: self)
            userContentController.add(inputHandler, name: "quiperInputState")
            userContentController.add(inputHandler, name: "quiperInputTrackerReady")
            userContentController.add(
                ContextLinkScriptMessageHandler(manager: self),
                name: WebScripts.contextLinkHandlerName
            )

            // Ad and tracker blocking: every session tab and popup passes
            // through here, so one registration covers both. Marker-free
            // webviews stay unregistered so their content rule lists cannot
            // betray them.
            if !ContentBlockerManager.isRunningTests {
                ContentBlockerManager.shared.register(userContentController)
            }
        }

        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        Self.applyMediaPlaybackPreferences(to: configuration.preferences)
        configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")

        let webview = ContextMenuWebView(frame: frame, configuration: configuration)
        webview.setValue(false, forKey: "drawsBackground")
        webview.autoresizingMask = [.width, .height]
        webview.uiDelegate = self
        webview.navigationDelegate = self
        webview.contextMenuDelegate = self
        webview.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        webview.pageZoom = zoomLevels[service.id] ?? 1.0

        // Private webviews get no notification bridge either: any
        // page-visible handler name lets websites detect Quiper.
        if !isQuiperPrivate {
            attachNotificationBridge(to: webview, service: service, sessionIndex: sessionIndex)
        }

        startObservingWebContent(webview)
        NSLog(
            "[Quiper][Temporary] webview created for %@ session %d with %d scripts (private=%d)",
            service.name,
            sessionIndex,
            userContentController.userScripts.count,
            isQuiperPrivate ? 1 : 0
        )
        return webview
    }

    private func beginMainFrameNavigation(_ webView: WKWebView, to url: URL) {
        recordAddress(url, for: webView)
    }

    /// The single writer of the address a page is recorded as showing.
    /// Both stages write it — the request (`beginMainFrameNavigation`,
    /// which every main-frame navigation passes through, including a plain
    /// `webView.load(...)`) and the commit (`webView(_:didFinish)`) — and
    /// both go through here, so a document with no address of its own (the
    /// initial `about:blank`) can never become the address a refresh or a
    /// retry targets, whichever stage reports it. The commit stage still
    /// matters on its own: a real request can commit blank through a
    /// redirect, and only the commit knows that.
    private func recordAddress(_ url: URL?, for webView: WKWebView) {
        guard let url, Self.isLoadableAddress(url) else { return }
        activeRequestURLsByWebView[ObjectIdentifier(webView)] = url
    }

    /// Shows the failure as a document at the address that failed. The page
    /// commits into history like any other, so Back, Forward, refresh, the
    /// location bar, and tab restore all read it from WebKit instead of
    /// keeping error state of their own.
    ///
    /// A failure at the address already showing needs no special case:
    /// WebKit replaces the current history entry for a load of the address
    /// it already has, so a retry that fails again updates that one page
    /// rather than stacking a second.
    private func showLoadError(_ error: WebLoadError, for webView: WKWebView) {
        // A page needs an address to stand for: the blank document never
        // qualifies — retrying it "succeeds" without fetching anything —
        // so the address the session was meant to show is the last resort.
        let candidates = [error.url, intendedAddress(for: webView)]
        guard let address = candidates.compactMap({ $0 }).first(where: { Self.isLoadableAddress($0) }) else {
            // No address to stand for: show the page in place, with no
            // history entry and nothing to retry.
            commitLoadErrorPage(error, at: nil, for: webView)
            return
        }

        commitLoadErrorPage(error, at: address, for: webView)
    }

    private func commitLoadErrorPage(_ error: WebLoadError, at address: URL?, for webView: WKWebView) {
        endInPlaceNavigation(webView)
        let token = ObjectIdentifier(webView)
        let html = WebLoadErrorPage.html(for: error, address: address)
        let navigation: WKNavigation?
        if let address {
            // The synthetic request is Quiper's own page for an address the
            // user already asked for, not a link the page offered: it must not
            // be routed to a popup, the system browser, or a prompt. Approve it
            // exactly as a typed address is approved (`loadExplicitUserURL`),
            // one-shot.
            approveInPlaceLoad(of: address, in: webView)
            navigation = webView.loadSimulatedRequest(URLRequest(url: address), responseHTML: html)
        } else {
            navigation = webView.loadHTMLString(html, baseURL: nil)
        }
        failureDocumentNavigationByWebView[token] = navigation
    }

    private func handleNavigationFailure(_ error: Error, for webView: WKWebView) {
        guard WebLoadError.shouldSurface(error) else { return }

        let nsError = error as NSError
        NSLog("[Quiper] Page load failed: domain=%@ code=%d url=%@",
              nsError.domain,
              nsError.code,
              (nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString ?? "nil")

        let token = ObjectIdentifier(webView)
        let loadError = WebLoadError(error: error, fallbackURL: activeRequestURLsByWebView[token])
        showLoadError(loadError, for: webView)
    }

    /// Performs a fresh main-frame load of `url` in `webView`. All
    /// programmatic navigations must go through here so the address a
    /// refresh would target is recorded before the request goes out.
    func load(_ url: URL, in webView: WKWebView) {
        // A fresh load supersedes whatever navigation was in flight; its
        // redirect chain no longer continues anything.
        endInPlaceNavigation(webView)
        beginMainFrameNavigation(webView, to: url)
        if url.isFileURL {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    /// Explicit "show it here" instructions — the address bar, a private
    /// window's initial load, "Open Private" inside a private sub-window —
    /// load in place, bypassing link routing (popup/external/prompt); typed
    /// addresses do so even against pinned-tab pinning: each is an explicit
    /// instruction to show the address here. One-shot: only this address
    /// needs approval; the navigation's redirects then follow it (see the
    /// in-place navigation rule in `decidePolicyFor`). Link actions have
    /// their own gates: `openLinkHere`, `openLinkInNewWindow`,
    /// `openLinkPrivately`.
    func loadExplicitUserURL(_ url: URL, in webView: WKWebView) {
        approveInPlaceLoad(of: url, in: webView)
        load(url, in: webView)
    }

    /// Approves exactly this navigation to stay in `webView`, bypassing the
    /// link-routing rules. One-shot: the next main-frame policy decision for
    /// this address in this webview consumes it. Internal rather than
    /// private so the per-webview boundary can be asserted without a live
    /// navigation.
    func approveInPlaceLoad(of url: URL, in webView: WKWebView) {
        guard InPlaceApproval.supports(url) else { return }
        approvedAddressesByWebView[ObjectIdentifier(webView), default: []].insert(InPlaceApproval.key(for: url))
    }

    /// Consumes the approval for `url` in `webView`, if one is pending.
    func consumeInPlaceApproval(for url: URL, in webView: WKWebView) -> Bool {
        let token = ObjectIdentifier(webView)
        guard var approvedAddresses = approvedAddressesByWebView[token],
              approvedAddresses.remove(InPlaceApproval.key(for: url)) != nil
        else { return false }
        approvedAddressesByWebView[token] = approvedAddresses.isEmpty ? nil : approvedAddresses
        return true
    }

    /// Single gate for the "Open Link Here" action — the context-menu
    /// item, ⌥-clicks, the routing prompt's Open Here, and any future
    /// trigger alike: show `url` in `webView` right now, as an explicit
    /// instruction. Link routing rules and (in pinned engines) the pinned
    /// address are bypassed, so the tab may show the link until its slot
    /// is rebuilt — the drift is transient. Every trigger must come
    /// through here, so the action is defined in exactly one place.
    func openLinkHere(_ url: URL, in webView: WKWebView) {
        loadExplicitUserURL(url, in: webView)
    }

    func stopLoading(_ webView: WKWebView) {
        // A stopped navigation has no redirects left to follow.
        endInPlaceNavigation(webView)
        webView.stopLoading()
    }

    /// Stops a loading page or refreshes a settled one — the behavior both
    /// toolbars share. The refresh itself is `reload(_:)`, the single
    /// implementation behind every refresh control (both toolbars, the
    /// Reload menu items, ⌘R), so reload semantics cannot drift.
    func refreshOrStop(_ webView: WKWebView) {
        if webView.isLoading {
            stopLoading(webView)
        } else {
            reload(webView)
        }
    }

    /// The one refresh behind the Reload menu items, ⌘R, and the toolbars'
    /// refresh button.
    ///
    /// A page whose document has no address of its own — the initial
    /// `about:blank` left behind when a session's first load never landed,
    /// typically after a failed initialization on a bad network — has
    /// nothing to re-request: WebKit reports success on the blank document
    /// and leaves the session on an empty page no number of ⌘R presses will
    /// leave. Such a page loads the address the session was meant to show
    /// instead, so a plain refresh always recovers it.
    func reload(_ webView: WKWebView) {
        refresh(webView, bypassingCache: false)
    }

    /// The cache-bypassing variant behind ⌥⌘R. A page with no address of
    /// its own refreshes exactly like the plain one: a document that never
    /// loaded has no cache to bypass.
    func reloadFromOrigin(_ webView: WKWebView) {
        refresh(webView, bypassingCache: true)
    }

    /// What a refresh does for `webView`, decided without touching the
    /// webview. Internal rather than private so the addressless-recovery
    /// rules can be asserted without a live network.
    enum RefreshPlan: Equatable {
        /// The document has no address of its own — the initial
        /// `about:blank` — so refreshing means loading the address the
        /// session was meant to show.
        case loadSessionAddress(URL)
        /// The document has an address; refreshing re-requests it.
        case reloadDocument(URL)
        /// Nothing real to act on: an addressless document and no session
        /// address anywhere. A refresh must not pretend.
        case nothing
    }

    func refreshPlan(for webView: WKWebView) -> RefreshPlan {
        if let committedURL = webView.url, Self.isLoadableAddress(committedURL) {
            return .reloadDocument(committedURL)
        }
        if let sessionAddress = intendedAddress(for: webView) {
            return .loadSessionAddress(sessionAddress)
        }
        return .nothing
    }

    private func refresh(_ webView: WKWebView, bypassingCache: Bool) {
        switch refreshPlan(for: webView) {
        case .loadSessionAddress(let sessionAddress):
            // What loads now supersedes any load still queued for this
            // tab; keeping the queue would restart the page from scratch
            // the next time the tab is shown.
            pendingLazyLoadURLs.removeValue(forKey: ObjectIdentifier(webView))
            load(sessionAddress, in: webView)
        case .reloadDocument(let committedURL):
            beginMainFrameNavigation(webView, to: committedURL)
            if bypassingCache {
                webView.reloadFromOrigin()
            } else {
                webView.reload()
            }
        case .nothing:
            // Re-requesting the blank document would "succeed" without
            // fetching anything, leaving the session stranded on an empty
            // page behind a green refresh.
            break
        }
    }

    /// The address this page is meant to show — the load queued for a tab
    /// that never started one, else the last address it requested, else the
    /// engine's own address — skipping candidates the blank document would
    /// satisfy. Nil when nothing better than the blank document is known.
    private func intendedAddress(for webView: WKWebView) -> URL? {
        let token = ObjectIdentifier(webView)
        let queued = pendingLazyLoadURLs[token].flatMap { URL(string: $0) }
        let requested = activeRequestURLsByWebView[token]
        return [queued, requested, sessionURL(for: webView)]
            .compactMap { $0 }
            .first { Self.isLoadableAddress($0) }
    }

    /// Whether `url` names an address a refresh can fetch. The initial
    /// `about:blank` — and no address at all — do not: WebKit reports a
    /// reload of them as success without fetching anything, which is how a
    /// session stranded on a blank page stayed stranded.
    private static func isLoadableAddress(_ url: URL?) -> Bool {
        guard let urlString = url?.absoluteString else { return false }
        return !urlString.isEmpty && urlString != "about:blank"
    }

    func hideAll() {
        webviewsByID.values.forEach { sessionMap in
            sessionMap.values.forEach { webView in
                // A fullscreen-hosted webView has no wrapper to hide: its
                // wrapper is empty while the page lives in WebKit's
                // fullscreen window, and its visibility is re-established
                // when fullscreen exits (handleWindowDidExitWebFullScreen).
                guard let wrapper = hostingWrapper(for: webView) else { return }
                wrapper.isHidden = true
                pushInputTrackerState(false, to: webView)
                pushRecordingIndicatorState(to: webView)
            }
        }
    }
    

    /// Sets the unified inner content frame (cached for future session switches) and resizes all wrapper views.
    func setContentFrame(_ rect: NSRect, animated: Bool = false) {
        currentContentFrame = rect
        updateLayout(animated: animated)
    }
    
    /// Updates the layout of all webview wrapper frames.
    /// Uses the cached `currentContentFrame` if set, otherwise falls back to a calculated container-bounds frame.
    func updateLayout(animated: Bool = false) {
        guard let container = containerView else { return }
        
        let frame: NSRect
        if let savedFrame = currentContentFrame {
            frame = savedFrame
        } else {
            assertionFailure("[WebViewManager] updateLayout called before setContentFrame was initialized.")
            let isHeaderHidden = Settings.shared.topBarVisibility == .hidden
            let dragHeight = isHeaderHidden ? 0 : (self.dragArea?.bounds.height ?? 0)
            let availableHeight = container.bounds.height - dragHeight
            
            if Settings.shared.dragAreaPosition == .top {
                frame = NSRect(
                    x: 0,
                    y: 0,
                    width: container.bounds.width,
                    height: availableHeight
                )
            } else {
                frame = NSRect(
                    x: 0,
                    y: dragHeight,
                    width: container.bounds.width,
                    height: availableHeight
                )
            }
        }
        
        for sessionMap in webviewsByID.values {
            for webView in sessionMap.values {
                // During element fullscreen WebKit hosts the webView in its
                // own fullscreen window, so its superview is a WebKit-owned
                // view, not our wrapper. Laying that view out would size the
                // fullscreen content to the overlay's frame — the fullscreen
                // video would drop to the Quiper window's size in the
                // bottom-left of the fullscreen Space. Skip it; the wrapper
                // pass below keeps the empty wrapper at the correct overlay
                // size as the re-parent target for fullscreen exit.
                guard let wrapper = hostingWrapper(for: webView) else { continue }
                // Ensure no autoresizing conflicts with manual layout
                wrapper.autoresizingMask = []
                if animated {
                    wrapper.animator().frame = frame
                } else {
                    wrapper.frame = frame
                }
                updateMaskedCorners(for: wrapper)
                // After element-fullscreen, WebKit leaves the webView sized to
                // the fullscreen window. The wrapper itself is already the
                // correct (small) size, so autoresizing does not fire and the
                // web process keeps a fullscreen viewport (innerWidth stays at
                // screen width, media queries stay desktop). Force the webView
                // back to the wrapper bounds so the viewport recomputes.
                if webView.frame != wrapper.bounds {
                    webView.frame = wrapper.bounds
                }
            }
        }
        // Wrappers whose webView is currently hosted in the WebKit fullscreen
        // window (skipped by the pass above) are sized here too, so the
        // webView has a correct target to be restored into on didExit.
        for wrapperMap in wrappersByID.values {
            for wrapper in wrapperMap.values {
                if wrapper.superview != nil, wrapper.frame != frame {
                    wrapper.frame = frame
                    updateMaskedCorners(for: wrapper)
                }
            }
        }
    }
    
    private func updateMaskedCorners(for wrapper: NSView) {
        let isHeaderHidden = Settings.shared.topBarVisibility == .hidden
        if isHeaderHidden {
            wrapper.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        } else {
            if Settings.shared.dragAreaPosition == .top {
                // Top bar is at the top, so we want the bottom corners of the webview to be rounded
                wrapper.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
            } else {
                // Top bar is at the bottom, so we want the top corners of the webview to be rounded
                wrapper.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
            }
        }
    }

    /// Forces every visible webView's viewport to recompute after the WebKit
    /// element-fullscreen exit. WebKit re-parents the webView from the
    /// fullscreen window back to its wrapper but leaves the webView's frame
    /// at fullscreen size; `updateLayout()` above corrects the frame, and a
    /// synthetic resize event forces media queries / JS listeners to reflow.
    func refreshViewportAfterFullscreenExit() {
        updateLayout()
        containerView?.needsLayout = true
        containerView?.layoutSubtreeIfNeeded()
        for sessionMap in webviewsByID.values {
            for webView in sessionMap.values {
                // On the immediate willExit pass WebKit may not have
                // re-parented the page back into its wrapper yet; the later
                // passes catch the wrapper once it hosts the page again.
                if let wrapper = hostingWrapper(for: webView) {
                    wrapper.needsLayout = true
                    wrapper.layoutSubtreeIfNeeded()
                }
                webView.needsLayout = true
                // Dispatch resize in the web process; harmless for background tabs.
                webView.evaluateJavaScript("window.dispatchEvent(new Event('resize'));", completionHandler: nil)
            }
        }
    }
    
    func showSession(_ webView: WKWebView) {
        // Element fullscreen: the webView lives in WebKit's fullscreen
        // window, so the overlay has nothing to show. Acting on WebKit's
        // hosting view would un-hide it and re-parent it into the overlay
        // container, corrupting the fullscreen Space.
        guard let wrapper = hostingWrapper(for: webView) else {
            if webView.superview == nil {
                NSLog("[WebViewManager] showSession failed: webView has no superview!")
            }
            return
        }
        
        wrapper.isHidden = false
        pushInputTrackerState(true, to: webView)
        pushRecordingIndicatorState(to: webView)
        
        if let container = containerView, wrapper.superview != container {
            if let dragArea = self.dragArea {
                container.addSubview(wrapper, positioned: .below, relativeTo: dragArea)
            } else {
                container.addSubview(wrapper)
            }
        }
        
        let token = ObjectIdentifier(webView)
        if let targetURLString = pendingLazyLoadURLs.removeValue(forKey: token) {
            if let url = URL(string: targetURLString) {
                NSLog("[WebViewManager] Lazy loading background session webview: %@", targetURLString)
                load(url, in: webView)
            } else {
                showLoadError(WebLoadError(kind: .invalidURL), for: webView)
            }
        }
        
        updateLayout()
    }
    
    /// The address `webView`'s session opens at.
    func sessionURL(for webView: WKWebView) -> URL? {
        guard let (service, sessionIndex) = findServiceAndSession(for: webView) else { return nil }
        return service.sessionAddress(for: sessionIndex).flatMap { URL(string: $0) }
    }

    func service(for webView: WKWebView) -> Service? {
        guard let serviceID = serviceIDsByWebView[ObjectIdentifier(webView)] else {
            return nil
        }
        return services.first(where: { $0.id == serviceID })
    }
    
    func waitForNavigation(on webView: WKWebView) async {
        await withCheckedContinuation { continuation in
            let id = ObjectIdentifier(webView)
            navigationContinuations[id] = continuation
            Task {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if let cont = navigationContinuations.removeValue(forKey: id) {
                    cont.resume()
                }
            }
        }
    }
    
    // MARK: - KVO
    
    /// Webviews this manager observes. Teardown removes exactly what creation
    /// registered, so no path can double-remove an observer or leak one past
    /// the webview's deallocation.
    private var observedWebViewTokens: Set<ObjectIdentifier> = []

    private func startObservingWebContent(_ webView: WKWebView) {
        guard observedWebViewTokens.insert(ObjectIdentifier(webView)).inserted else { return }
        webView.addObserver(self, forKeyPath: "title", options: .new, context: nil)
        webView.addObserver(self, forKeyPath: "loading", options: .new, context: nil)
        webView.addObserver(self, forKeyPath: "fullscreenState", options: .new, context: nil)
    }

    private func stopObservingWebContent(_ webView: WKWebView) {
        guard observedWebViewTokens.remove(ObjectIdentifier(webView)) != nil else { return }
        webView.removeObserver(self, forKeyPath: "title")
        webView.removeObserver(self, forKeyPath: "loading")
        webView.removeObserver(self, forKeyPath: "fullscreenState")
    }

    nonisolated override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey : Any]?, context: UnsafeMutableRawPointer?) {
        guard let webView = object as? WKWebView else { return }
        
        MainActor.assumeIsolated {
            if keyPath == "title" {
                retainTitle(webView.title, for: webView)
                delegate?.webViewDidUpdateTitle(webView.title ?? "", for: webView)
                updatePopupWindowTitle(for: webView)
            } else if keyPath == "loading" {
                delegate?.webViewDidUpdateLoading(webView.isLoading, for: webView)
            } else if keyPath == "fullscreenState" {
                delegate?.webViewDidUpdateFullscreenState(webView.fullscreenState, for: webView)
            }
        }
    }

    /// Popup windows render the page title through the same manager
    /// observation as session tabs: "page title - engine name", falling back
    /// to the engine name while the page has none. One string feeds both
    /// the window title (Window menu, accessibility) and the borderless
    /// toolbar label, which has no native title bar to draw it.
    private func updatePopupWindowTitle(for webView: WKWebView) {
        guard let popupWindow = popupWindowsByToken[ObjectIdentifier(webView)],
              let serviceName = service(for: webView)?.name else { return }
        let displayTitle = Self.normalizedTitle(webView.title).map { "\($0) - \(serviceName)" } ?? serviceName
        popupWindow.title = displayTitle
        popupWindow.setToolbarTitle(displayTitle)
    }
    
    // MARK: - Private Helpers
    
    private func tearDownWebView(_ webView: WKWebView) {
        // Session chrome: resolve the wrapper even while the webView sits in
        // the WebKit element-fullscreen window (where `hostingWrapper` is
        // nil), so no ghost wrapper shows the fullscreen webView as a
        // background behind the overlay's transparent areas.
        var wrapper = hostingWrapper(for: webView)
        if wrapper == nil, let serviceID = serviceIDsByWebView[ObjectIdentifier(webView)],
           let sessionMap = webviewsByID[serviceID] {
            for (sessionIndex, candidate) in sessionMap where candidate === webView {
                if let found = wrappersByID[serviceID]?[sessionIndex] as? WebViewWrapperView {
                    wrapper = found
                    break
                }
            }
        }
        // If the webView is currently hosted in a different window than its
        // wrapper (the WebKit element-fullscreen window), close that window.
        // This prevents the fullscreen window from lingering as a ghost
        // background behind the overlay's transparent regions after the lock
        // tears the webView down. The close will trigger
        // NSWindow.willExitFullScreenNotification and clear MainWindowController
        // state via handleWindowWillExitWebFullScreen.
        if let currentWindow = webView.window,
           let wrapperWindow = wrapper?.window ?? containerView?.window,
           currentWindow !== wrapperWindow {
            currentWindow.close()
        }

        tearDownWebContent(webView, hostingWrapper: wrapper)
    }

    /// Single teardown for every managed webview — session tabs and popups
    /// alike. Each managed webview exclusively owns its user content
    /// controller (popups swap in a fresh one at creation), so the full
    /// uninstall is safe for both populations: loading stops, delegates are
    /// cleared before deallocation, the notification bridge and message
    /// handlers are removed, token-scoped bookkeeping is dropped, injected
    /// scripts are stripped, and observation is cancelled exactly once.
    /// `hostingWrapper` is the wrapper the caller resolved from its hosting
    /// context (sessions: the wrapper, including the fullscreen-reparented
    /// lookup; popups: the popup's own wrapper); it is detached and removed
    /// here so no teardown path can leave a ghost surface behind. Popup
    /// window duties stay with the popup's close path.
    private func tearDownWebContent(_ webView: WKWebView, hostingWrapper: WebViewWrapperView?) {
        let token = ObjectIdentifier(webView)
        webView.stopLoading()

        // Nil delegates to prevent callbacks during/after deallocation
        webView.uiDelegate = nil
        webView.navigationDelegate = nil
        (webView as? ContextMenuWebView)?.contextMenuDelegate = nil

        detachNotificationBridge(from: webView)
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: "quiperInputState")
        controller.removeScriptMessageHandler(forName: "quiperInputTrackerReady")
        controller.removeScriptMessageHandler(forName: WebScripts.contextLinkHandlerName)

        // Resume and clear any pending navigation continuation to prevent CheckedContinuation leaks
        if let continuation = navigationContinuations.removeValue(forKey: token) {
            continuation.resume()
        }
        initialLoadAwaitingFocus.remove(token)
        serviceIDsByWebView.removeValue(forKey: token)
        privateWebviewTokens.remove(token)
        pendingLazyLoadURLs.removeValue(forKey: token)
        lastKnownTitlesByWebView.removeValue(forKey: token)
        // A destroyed webview's recording can never answer a menu again;
        // dropping it keeps the slot from holding dead state.
        if pendingContextLinkRecording?.webViewIdentifier == token {
            pendingContextLinkRecording = nil
        }
        if pendingPlainClickPrediction?.webViewToken == token {
            pendingPlainClickPrediction = nil
        }
        removeLoadState(for: token)

        // The controller is this webview's own, so stripping it breaks the
        // configuration's references without touching any other webview.
        controller.removeAllUserScripts()

        stopObservingWebContent(webView)
        if hostingWrapper?.pageView === webView {
            hostingWrapper?.pageView = nil
        }
        webView.removeFromSuperview()
        hostingWrapper?.removeFromSuperview()
    }

    private static func normalizedTitle(_ title: String?) -> String? {
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmedTitle.isEmpty ? nil : trimmedTitle
    }

    private func retainTitle(_ title: String?, for webView: WKWebView) {
        guard let title = Self.normalizedTitle(title) else { return }
        lastKnownTitlesByWebView[ObjectIdentifier(webView)] = title
    }

    private func removeLoadState(for token: ObjectIdentifier) {
        activeRequestURLsByWebView.removeValue(forKey: token)
        failureDocumentNavigationByWebView.removeValue(forKey: token)
        approvedAddressesByWebView.removeValue(forKey: token)
        processTerminationRetryStates.removeValue(forKey: token)
        inPlaceNavigations.remove(token)
    }

    /// Arms the in-place navigation rule for `webView`: the main-frame
    /// navigation at hand is allowed to stay here, so its redirects follow it.
    private func beginInPlaceNavigation(_ webView: WKWebView) {
        inPlaceNavigations.insert(ObjectIdentifier(webView))
    }

    /// Disarms the in-place navigation rule for `webView`: the next
    /// main-frame request either starts a fresh decision or never comes.
    private func endInPlaceNavigation(_ webView: WKWebView) {
        inPlaceNavigations.remove(ObjectIdentifier(webView))
    }

    private func attachNotificationBridge(to webView: WKWebView, service: Service, sessionIndex: Int) {
        let identifier = ObjectIdentifier(webView)
        notificationBridges[identifier] = WebNotificationBridge(
            webView: webView,
            serviceID: service.id,
            serviceName: service.name,
            sessionIndex: sessionIndex,
            iconProvider: {
                Settings.shared.services.first(where: { $0.id == service.id })?
                    .iconBase64.flatMap { Data(base64Encoded: $0) }
            }
        )
    }

    private func detachNotificationBridge(from webView: WKWebView) {
        let identifier = ObjectIdentifier(webView)
        notificationBridges[identifier]?.invalidate()
        notificationBridges.removeValue(forKey: identifier)
    }
    
    @MainActor
    private func openInPopup(url: URL, service: Service, configuration: WKWebViewConfiguration, parentWindow: NSWindow, opener: WKWebView) {
        guard let popupWebView = makePopupWebView(for: service, configuration: configuration, parentWindow: parentWindow, opener: opener) else { return }
        // The popup exists to show this URL: approve the initial load the
        // same way `createWebViewWith` does, so the decision that opened
        // the popup is not second-guessed by the popup's own policy pass —
        // and the page's redirects stay in the popup.
        loadExplicitUserURL(url, in: popupWebView)
    }

    /// Single gate for every popup webview: resolves the owning tab, hands
    /// the creation gate a WebKit-derived configuration, and registers the
    /// service association so links inside popups go through the same
    /// `RoutingResolver` path as main-window webviews.
    ///
    /// The popup is owned by the tab that opened it (`opener`): popups opened
    /// from inside another popup inherit that popup's owner, so the whole
    /// chain hides and shows with the originating session. Ownership is the
    /// single source for session-scoped visibility in
    /// `syncPopupVisibility(forActiveTab:)`; callers never manage popup
    /// windows directly. Returns nil when no owner can be resolved: an
    /// unattributable popup would be half-managed, and WebKit only asks for
    /// popups from live webviews, so this indicates a teardown race.
    @MainActor
    private func makePopupWebView(for service: Service, configuration: WKWebViewConfiguration, parentWindow: NSWindow, opener: WKWebView? = nil, restoredOwner: TabIdentifier? = nil, restoredFrame: NSRect? = nil, restoredURL: String? = nil, startHidden: Bool = false) -> WKWebView? {
        guard let owner = restoredOwner ?? opener.flatMap({ ownerTab(for: $0) }) else {
            NSLog("[Quiper] Dropped popup for %@: could not resolve the owning tab", service.name)
            return nil
        }
        let popupWindow = makePopupWindow(parentWindow: parentWindow, restoredFrame: restoredFrame)

        // WebKit hands us a copy of the opener's configuration and requires
        // the popup be created with it: data store, process pool, and opener
        // relationship must stay opener-derived. Only the app-owned content
        // controller is replaced, so each managed webview exclusively owns
        // its scripts and handlers — one install path, one teardown, and
        // popup close can never reach back into the opener's controller.
        configuration.userContentController = WKUserContentController()
        // A popup descended from a private window inherits its whole private
        // identity: marker-free creation AND the token every privacy gate
        // reads — persistence exclusion, script/CSS skips, menu rules. The
        // restore path passes no opener, so restored popups are never
        // private.
        let inheritsPrivacy = opener.map { isPrivateWebView($0) } ?? false
        let popupWebView = makeManagedWebView(
            configuration: configuration,
            frame: popupWindow.webContentFrame,
            service: service,
            sessionIndex: owner.sessionIndex,
            isQuiperPrivate: inheritsPrivacy
        )
        if inheritsPrivacy {
            registerPrivateWebView(popupWebView)
        }

        registerAndHostPopup(popupWebView, in: popupWindow, service: service, owner: owner, restoredURL: restoredURL, startHidden: startHidden)
        return popupWebView
    }

    /// Single gate for a private sub-window — the marker-free counterpart of
    /// `makePopupWebView`. The window and hosting are the shared popup
    /// machinery; the webview runs on a fresh isolated store with none of the
    /// injected scripts or handlers, and the window carries the private
    /// signature: a dashed, spinning border. Every call creates a new
    /// sub-window owned by `owner`, so it hides and returns with that tab
    /// exactly like any other sub-window.
    @MainActor
    func openPrivateWindow(url: URL, owner: TabIdentifier, parentWindow: NSWindow) {
        guard let service = services.first(where: { $0.id == owner.serviceID }) else { return }
        let popupWindow = makePopupWindow(parentWindow: parentWindow, restoredFrame: nil)

        // A private sub-window never inherits an opener's configuration: an
        // opener-derived data store could carry persistent state, and this
        // window is not WebKit-initiated, so there is no opener relationship
        // to preserve.
        let configuration = WKWebViewConfiguration()
        configuration.userContentController = WKUserContentController()
        configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        let popupWebView = makeManagedWebView(
            configuration: configuration,
            frame: popupWindow.webContentFrame,
            service: service,
            sessionIndex: owner.sessionIndex,
            isQuiperPrivate: true
        )
        registerPrivateWebView(popupWebView)
        popupWindow.setEphemeral(true)

        registerAndHostPopup(popupWebView, in: popupWindow, service: service, owner: owner, restoredURL: nil, startHidden: false)
        loadExplicitUserURL(url, in: popupWebView)
    }

    /// Builds a session-owned terminal window through the same popup
    /// construction path as page popups, so default sizing, cascading,
    /// retained-window behavior, and parent nesting stay single-sourced.
    @MainActor
    func makeTerminalPopupWindow(parentWindow: NSWindow, restoredFrame: NSRect?) -> PopupWindow {
        makePopupWindow(parentWindow: parentWindow, restoredFrame: restoredFrame)
    }

    /// Registers a terminal window in the popup registry so session
    /// visibility, stacking, focus restoration, and persistence flow through
    /// the same lifecycle as page popups.
    @MainActor
    @discardableResult
    func registerTerminalPopupWindow(
        _ popupWindow: PopupWindow,
        owner: TabIdentifier,
        terminalView: EngineTerminalView,
        title: String,
        startHidden: Bool
    ) -> ObjectIdentifier {
        let token = ObjectIdentifier(popupWindow)
        popupOwnerByToken[token] = owner
        popupWindowsByToken[token] = popupWindow
        popupCreationCounter += 1
        popupCreationOrder[token] = popupCreationCounter
        insertIntoStackingOrder(token, parentWindow: popupWindow.parent)
        popupWindow.hostTerminalContent(terminalView, title: title)
        popupWindow.onCollapseStateChanged = { [weak self] in
            self?.delegate?.popupCollapseStateDidChange()
        }
        popupWindow.onTerminalSearchStateChanged = { [weak self] tab in
            self?.terminalSearchStateDidChange(for: tab)
        }
        popupWindow.onClose = { [weak self] in
            self?.unregisterPopupWebView(token: token)
            EngineTerminalManager.shared.destroySurface(for: owner)
            self?.delegate?.inputStateRequestSave()
        }
        if startHidden {
            setPopupVisibility(token: token, hidden: true)
        } else {
            KeyFocusGate.shared.focus(popupWindow)
            focusPopupContent(popupWindow)
            popupWindow.display()
        }
        return token
    }

    /// Reclaims the registry slot of a terminal window whose close path has
    /// already torn down its surface.
    @MainActor
    func unregisterTerminalPopupWindow(_ window: NSWindow) {
        guard let token = popupWindowsByToken.first(where: { $0.value === window })?.key else { return }
        unregisterPopupWebView(token: token)
    }

    /// The live terminal window owned by `owner`, if one exists.
    @MainActor
    func terminalPopupWindow(for owner: TabIdentifier) -> PopupWindow? {
        terminalPopupEntry(for: owner)?.window
    }

    private func terminalPopupEntry(
        for owner: TabIdentifier
    ) -> (token: ObjectIdentifier, window: PopupWindow)? {
        for (token, popupWindow) in popupWindowsByToken
        where popupOwnerByToken[token] == owner && popupWindow.hostedTerminalView != nil {
            return (token, popupWindow)
        }
        return nil
    }

    /// The terminal surface hosted by a managed popup window, or nil for a
    /// page popup or an unknown window.
    @MainActor
    func terminalView(for window: NSWindow) -> EngineTerminalView? {
        popupWindowsByToken.values.first(where: { $0 === window })?.hostedTerminalView
    }

    /// Hides the owning session's terminal window when it is showing, or
    /// shows the existing window when it is hidden. Hiding and showing keep
    /// the same window and surface alive; a new terminal opens only when the
    /// session has none.
    @MainActor
    @discardableResult
    func toggleTerminalWindow(for tab: TabIdentifier) -> PopupWindow? {
        if let entry = terminalPopupEntry(for: tab) {
            let isHidden = userHiddenPopupTokens.contains(entry.token)
                || !entry.window.isVisible
            if isHidden {
                userHiddenPopupTokens.remove(entry.token)
                setPopupVisibility(token: entry.token, hidden: false)
                if entry.window.isVisible {
                    KeyFocusGate.shared.focusPopup(entry.window)
                }
            } else {
                userHiddenPopupTokens.insert(entry.token)
                setPopupVisibility(token: entry.token, hidden: true)
            }
            return entry.window
        }
        return openTerminalWindow(for: tab)
    }

    @MainActor
    @discardableResult
    func openTerminalWindow(for tab: TabIdentifier) -> PopupWindow? {
        guard let sessionWebView = webView(for: tab),
              !isLockedPlaceholder(sessionWebView),
              let overlayWindow = containerView?.window ?? sessionWebView.window,
              let service = services.first(where: { $0.id == tab.serviceID }) else {
            return nil
        }
        let shouldShow = hostingWrapper(for: sessionWebView)?.isHidden == false && overlayWindow.isVisible
        guard let popupWindow = EngineTerminalManager.shared.restoreTerminalWindow(
            for: tab,
            service: service,
            parentWindow: overlayWindow,
            restoredFrame: nil,
            startHidden: !shouldShow,
            in: self
        ) else { return nil }
        delegate?.inputStateRequestSave()
        return popupWindow
    }

    /// Builds a popup window under `parentWindow` — the shared sub-window
    /// chrome, freshly framed and cascaded, or restored to its saved frame.
    @MainActor
    private func makePopupWindow(parentWindow: NSWindow, restoredFrame: NSRect?) -> PopupWindow {
        // Nest under the opener's window: AppKit pins a child above its
        // parent, so a popup opened from another popup stays above its
        // opener even when the opener is clicked.
        let popupWindow = PopupWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultPopupContentSize(for: parentWindow)),
            parentWindow: parentWindow
        )
        if let restoredFrame {
            popupWindow.setFrame(restoredFrame, display: false)
        } else {
            popupWindow.center()
            // Cascade: a newly opened popup shifts right and down from
            // center per live sibling, so it never lands exactly over them.
            popupWindow.setFrameOrigin(
                cascadedPopupOrigin(centeredFrame: popupWindow.frame, siblingCount: popupWindowsByToken.count)
            )
        }
        return popupWindow
    }

    /// The default size new sub-windows open at: a 3:2 landscape window —
    /// web content reads landscape, and the proportion suits popups and
    /// private windows alike — clamped down to fit the screen the opener
    /// lives on, with room to spare, and never below the window minimum so
    /// it stays usable on the smallest displays. Restored windows keep
    /// their saved frames; only fresh ones use this.
    @MainActor
    private static func defaultPopupContentSize(for parentWindow: NSWindow) -> NSSize {
        let preferred = NSSize(width: 900, height: 600)
        let visible = (parentWindow.screen ?? NSScreen.main)?.visibleFrame.size
            ?? NSSize(width: 1440, height: 900)
        return NSSize(
            width: min(preferred.width, max(visible.width - 80, Constants.WINDOW_MIN_WIDTH)),
            height: min(preferred.height, max(visible.height - 80, Constants.WINDOW_MIN_HEIGHT))
        )
    }

    /// Registers a new popup window's webview with the shared popup
    /// bookkeeping and hosts it in the window's chrome. Single home for
    /// registration, callbacks, wrapper hosting, and the initial focus or
    /// hide decision, so managed popups and private sub-windows behave
    /// identically from the outside.
    @MainActor
    private func registerAndHostPopup(_ popupWebView: WKWebView, in popupWindow: PopupWindow, service: Service, owner: TabIdentifier, restoredURL: String?, startHidden: Bool) {
        let token = ObjectIdentifier(popupWebView)
        serviceIDsByWebView[token] = service.id
        popupOwnerByToken[token] = owner
        popupWindowsByToken[token] = popupWindow
        // A restored popup's saved URL is its identity from the moment the
        // window exists: the focus this function triggers below records a
        // snapshot synchronously, before any caller could set it.
        popupPendingURLByToken[token] = restoredURL
        popupCreationCounter += 1
        popupCreationOrder[token] = popupCreationCounter
        // A new child lands at the top of its parent's band — the end of
        // that window's run in the stacking order — and an unparented
        // window (attaching to a hidden overlay can fail silently) has no
        // band, so it appends to the stack.
        insertIntoStackingOrder(token, parentWindow: popupWindow.parent)
        popupWindow.hostedWebView = popupWebView
        popupWindow.onClose = { [weak self] in
            self?.unregisterPopupWebView(token: token)
        }
        popupWindow.onRefreshStop = { [weak self, weak popupWebView] in
            guard let self, let popupWebView else { return }
            self.refreshOrStop(popupWebView)
        }
        popupWindow.pageTitleContextMenuProvider = { [weak self] webView in
            self?.delegate?.makeTitleContextMenu(for: webView)
        }
        popupWindow.onTitleClick = { [weak self] hostWindow in
            self?.delegate?.toggleLocationBarHUD(for: hostWindow)
        }
        popupWindow.onWillCollapse = { [weak self, weak popupWindow] in
            guard let self, let popupWindow else { return }
            self.delegate?.hideLocationBarHUD(ifHostedOn: popupWindow)
        }
        popupWindow.onCollapseStateChanged = { [weak self] in
            self?.delegate?.popupCollapseStateDidChange()
        }
        updatePopupWindowTitle(for: popupWebView)

        // Host the popup webview in the same wrapper sessions use, so the
        // load-error surface, first-responder plumbing, and find bar behave
        // identically inside popups. The wrapper rounds like the overlay's
        // content: popups share its borderless chrome now.
        let wrapper = WebViewWrapperView(frame: popupWindow.webContentFrame)
        // Seeds the focus-loss dim this popup will be judged by: dimmed
        // only when the effect is on and the overlay is inactive — every
        // other case starts clear. The popup's own key notification then
        // re-evaluates the exact state for this window right away.
        let seedLevel: FocusLossLevel = (Settings.shared.focusLossEffectEnabled && !NSApp.isActive) ? .dimmed : .clear
        wrapper.alphaValue = seedLevel.alpha
        popupWindow.hostWebContent(wrapper)
        wrapper.pageView = popupWebView
        wrapper.addSubview(popupWebView)
        if startHidden {
            // Relaunch restore: stay ordered out until the session switch /
            // overlay show path syncs visibility for the active tab.
            setPopupVisibility(token: token, hidden: true)
        } else {
            KeyFocusGate.shared.focus(popupWindow)
            // Composite immediately so opener chains attach to displayed
            // parents even when the whole tree shows at once.
            popupWindow.display()
        }
    }

    /// Resolves the owning session for a new popup opened from `opener`.
    /// Popups opened from inside another popup inherit that popup's owner so
    /// the whole chain stays bound to the originating session.
    @MainActor
    private func ownerTab(for opener: WKWebView) -> TabIdentifier? {
        let openerToken = ObjectIdentifier(opener)
        if let inherited = popupOwnerByToken[openerToken] {
            return inherited
        }
        if let (service, sessionIndex) = findServiceAndSession(for: opener) {
            return TabIdentifier(serviceID: service.id, sessionIndex: sessionIndex)
        }
        return nil
    }

    /// Whether `window` is one of this manager's session popup windows.
    /// Single source for popup identity: callers (e.g. the shortcut modal
    /// gate) never sniff window classes directly.
    @MainActor
    func isPopupWindow(_ window: NSWindow) -> Bool {
        popupWindowsByToken.values.contains { $0 === window }
    }

    /// Whether any popup window currently holds key status. The overlay's
    /// focus gate counts popup focus exactly like main-window focus, so
    /// clicking a popup can never strand every window in the focus-loss dim.
    @MainActor
    var hasKeyPopupWindow: Bool {
        popupWindowsByToken.values.contains { $0.isKeyWindow }
    }

    /// The manager's live popup windows, so focus-driven appearance can be
    /// judged and applied to each window individually.
    @MainActor
    var popupWindows: [NSWindow] {
        Array(popupWindowsByToken.values)
    }

    /// The popup webview hosted by `window`, or nil when `window` is not a
    /// session popup or hosts a terminal surface instead of a page.
    @MainActor
    func popupWebView(for window: NSWindow) -> WKWebView? {
        for popupWindow in popupWindowsByToken.values where popupWindow === window {
            return popupWindow.hostedWebView
        }
        return nil
    }

    /// Minimizes or restores `window` to its toolbar — the keyboard's
    /// route into a popup's collapse state; it ends in the same
    /// `toggleCollapsed()` the toolbar's minimize button calls, so both
    /// entry points share one transition. No-op when `window` is not a
    /// managed popup.
    @MainActor
    func togglePopupCollapsed(for window: NSWindow) {
        (window as? PopupWindow)?.toggleCollapsed()
    }

    /// The session that owns `window`'s popup, or nil when `window` is not
    /// a session popup. Single gate for popup ownership: focus-history
    /// recording never sniffs popup internals.
    @MainActor
    func ownerTab(forPopupWindow window: NSWindow) -> TabIdentifier? {
        for (token, popupWindow) in popupWindowsByToken where popupWindow === window {
            return popupOwnerByToken[token]
        }
        return nil
    }

    /// `tab`'s visible popup windows in creation order — the identity
    /// order the save derives the focus descriptor from. Stacking is
    /// interaction-driven and lives in the stacking order, so a position
    /// here never implies a z position; `frontmostPopup(for:)` answers
    /// that question.
    @MainActor
    func focusablePopups(for tab: TabIdentifier) -> [NSWindow] {
        popupWindowsByToken
            .filter { token, popupWindow in
                popupOwnerByToken[token] == tab && popupWindow.isVisible
            }
            .sorted { lhs, rhs in
                (popupCreationOrder[lhs.key] ?? 0) < (popupCreationOrder[rhs.key] ?? 0)
            }
            .map(\.value)
    }

    /// `tab`'s visible popup that renders on top of the stack — the window
    /// the user sees in front. Read from the stacking order interaction
    /// maintains, never from creation time.
    @MainActor
    func frontmostPopup(for tab: TabIdentifier) -> NSWindow? {
        for token in popupStackingOrder.reversed() {
            guard let popupWindow = popupWindowsByToken[token],
                  popupWindow.isVisible,
                  popupOwnerByToken[token] == tab else { continue }
            return popupWindow
        }
        return nil
    }

    /// Gives content focus — the responder chain — to a managed, visible
    /// popup. The content-focus half of `KeyFocusGate.focusPopup`, which
    /// moves key status through the gate first; key status never moves
    /// here, so sibling stacking stays untouched.
    @MainActor
    func focusPopupContent(_ window: NSWindow) {
        guard let popupWindow = popupWindowsByToken.values.first(where: { $0 === window }),
              popupWindow.isVisible else { return }
        if let terminalView = popupWindow.hostedTerminalView {
            popupWindow.makeFirstResponder(terminalView)
            return
        }
        guard let hostedWebView = popupWindow.hostedWebView,
              hostedWebView.superview != nil else { return }
        popupWindow.makeFirstResponder(hostedWebView)
    }

    /// Re-pins every visible popup in its recorded position by replaying
    /// the stacking order, back to front: order cycles drop child
    /// stacking, and replaying repairs it without re-deciding where
    /// anything sits, so the order interaction built survives
    /// interacting with the parent.
    @MainActor
    func raisePopupWindows() {
        for token in popupStackingOrder {
            guard let popupWindow = popupWindowsByToken[token],
                  popupWindow.isVisible,
                  let parentWindow = popupWindow.parent else { continue }
            redeclareTopChild(popupWindow, of: parentWindow)
        }
    }

    /// Re-declares `popupWindow` as the top child of `parentWindow` —
    /// the one call the window server honors for sibling position.
    ///
    /// `addChildWindow(_:ordered:)` applies only when the link is new:
    /// re-adding an already-child window does nothing, and every
    /// `order`/`orderFront` variant parks a child directly above its
    /// parent — child windows get no click-to-front among siblings, so
    /// sibling position has to be re-declared. Detaching and making the
    /// declaration again moves the child above its siblings; its subtree
    /// rides along, key status is untouched, and no key notification
    /// fires, so the fan-out never re-enters.
    @MainActor
    private func redeclareTopChild(_ popupWindow: NSWindow, of parentWindow: NSWindow) {
        parentWindow.removeChildWindow(popupWindow)
        parentWindow.addChildWindow(popupWindow, ordered: .above)
    }

    /// The gate's key-status fan-out: a popup taking key status re-declares
    /// its whole branch as the front band of the stack — the interaction
    /// that decides z-order, since the window server gives child windows
    /// no click-to-front among siblings and sibling position is never
    /// implied by creation time. Pure stacking: key status never moves
    /// here, it only follows the key the gate already recorded.
    @objc private func popupDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let token = popupWindowsByToken.first(where: { $0.value === window })?.key
        else { return }
        raisePopupBranch(of: token)
    }

    /// Raises `token`'s branch: at every level from the popup up to the
    /// overlay, the branch is re-declared as the top sibling, so the
    /// popup comes to the front of the whole stack with its subtree riding
    /// along — and unrelated branches keep their relative order.
    @MainActor
    private func raisePopupBranch(of token: ObjectIdentifier) {
        var childToken: ObjectIdentifier? = token
        while let current = childToken,
              let popupWindow = popupWindowsByToken[current],
              let parentWindow = popupWindow.parent {
            let insertionIndex: Int
            var parentToken: ObjectIdentifier?
            if let candidate = popupWindowsByToken.first(where: { $0.value === parentWindow })?.key,
               let parentIndex = popupStackingOrder.firstIndex(of: candidate) {
                parentToken = candidate
                // Top of the parent's band = the end of its contiguous run.
                insertionIndex = endOfStackingRun(startingAt: parentIndex, of: candidate)
            } else {
                // The overlay has no run of its own: its children sit at
                // the top of the whole stack.
                insertionIndex = popupStackingOrder.count
            }
            moveStackingRun(of: current, toTopAt: insertionIndex)
            // Apply the move to AppKit in the same step: the record and
            // the rendered stack move together, so the raise shows
            // immediately and the next replay agrees with what is on
            // screen. A click path reaches no other ordering call.
            redeclareTopChild(popupWindow, of: parentWindow)
            childToken = parentToken
        }
    }

    /// Places a new popup at the top of its parent's band — the end of
    /// that window's contiguous run in the stacking order, or the end of
    /// the whole order when the parent is the overlay.
    @MainActor
    private func insertIntoStackingOrder(_ token: ObjectIdentifier, parentWindow: NSWindow?) {
        guard let parentWindow,
              let parentToken = popupWindowsByToken.first(where: { $0.value === parentWindow })?.key,
              let parentIndex = popupStackingOrder.firstIndex(of: parentToken)
        else {
            popupStackingOrder.append(token)
            return
        }
        popupStackingOrder.insert(token, at: endOfStackingRun(startingAt: parentIndex, of: parentToken))
    }

    /// Moves `token`'s band to the top of its parent's band: the
    /// contiguous run (the popup plus every live descendant) is extracted
    /// and reinserted, keeping the subtree's internal order intact.
    @MainActor
    private func moveStackingRun(of token: ObjectIdentifier, toTopAt insertionIndex: Int) {
        guard let tokenIndex = popupStackingOrder.firstIndex(of: token) else { return }
        let end = endOfStackingRun(startingAt: tokenIndex, of: token)
        let run = Array(popupStackingOrder[tokenIndex..<end])
        var order = popupStackingOrder
        order.removeSubrange(tokenIndex..<end)
        // The insertion point was measured before the removal; the target
        // band always ends at or past the run, so the shift is exact.
        order.insert(contentsOf: run, at: insertionIndex - run.count)
        popupStackingOrder = order
    }

    /// The end of `token`'s contiguous band in the stacking order: the
    /// popup itself plus every following entry that descends from it in
    /// the window tree. Bands stay contiguous by construction — insertion
    /// lands inside the parent's run, a raise moves whole runs, and a
    /// close removes one entry after its children closed.
    @MainActor
    private func endOfStackingRun(startingAt index: Int, of token: ObjectIdentifier) -> Int {
        guard let tokenWindow = popupWindowsByToken[token] else { return index + 1 }
        var end = index + 1
        while end < popupStackingOrder.count,
              let candidateWindow = popupWindowsByToken[popupStackingOrder[end]],
              isDescendant(candidateWindow, of: tokenWindow) {
            end += 1
        }
        return end
    }

    /// Whether `window` hangs under `ancestor` in the window tree. The
    /// parent links are the tree: they change only at popup creation and
    /// close, never by stacking.
    private func isDescendant(_ window: NSWindow, of ancestor: NSWindow) -> Bool {
        var current = window.parent
        while let parent = current {
            if parent === ancestor { return true }
            current = parent.parent
        }
        return false
    }

    /// Single gate for a popup's find bar. Each popup owns one
    /// `FindBarViewController` (same class as main-window tabs, so find
    /// semantics never drift), attached to the page's wrapper or, for a
    /// terminal window, beside the terminal surface inside that window.
    @MainActor
    func findBarController(forPopupWebView webView: WKWebView) -> FindBarViewController? {
        let token = ObjectIdentifier(webView)
        guard let popupWindow = popupWindowsByToken[token],
              popupWindow.hostedWebView === webView else { return nil }
        prunePopupFindBars()
        if let existing = popupFindBars[token], existing.webView === webView {
            return existing
        }
        // Hosting context, not ownership: the bar attaches once, at
        // creation, beside wherever the page lives then — it is not
        // re-attached if the page later moves.
        guard let hostView = webView.superview else { return nil }
        let controller = FindBarViewController()
        if let findDelegate = delegate as? FindBarDelegate {
            controller.delegate = findDelegate
        }
        controller.attach(to: webView, in: hostView)
        popupFindBars[token] = controller
        return controller
    }

    /// Find bar for a terminal popup window: a sibling of the terminal
    /// surface inside that window, keyed by the window's popup token.
    @MainActor
    func findBarController(forPopupWindow window: NSWindow) -> FindBarViewController? {
        guard let popupWindow = popupWindowsByToken.values.first(where: { $0 === window }) else {
            return nil
        }
        if let terminalView = popupWindow.hostedTerminalView {
            let token = ObjectIdentifier(popupWindow)
            prunePopupFindBars()
            if let existing = popupFindBars[token],
               existing.terminalTab == terminalView.tabIdentifier {
                return existing
            }
            let controller = FindBarViewController(terminalTab: terminalView.tabIdentifier)
            if let findDelegate = delegate as? FindBarDelegate {
                controller.delegate = findDelegate
            }
            controller.attach(toTerminalIn: popupWindow)
            popupFindBars[token] = controller
            return controller
        }
        if let webView = popupWindow.hostedWebView {
            return findBarController(forPopupWebView: webView)
        }
        return nil
    }

    private func prunePopupFindBars() {
        popupFindBars = popupFindBars.filter { token, controller in
            guard let popupWindow = popupWindowsByToken[token] else { return false }
            if let webView = controller.webView {
                return popupWindow.hostedWebView === webView
            }
            if let tab = controller.terminalTab {
                return popupWindow.hostedTerminalView?.tabIdentifier == tab
            }
            return false
        }
    }

    /// Updates the owning terminal popup's find bar with Ghostty's latest
    /// search totals/selections.
    @MainActor
    func terminalSearchStateDidChange(for tab: TabIdentifier) {
        for (token, popupWindow) in popupWindowsByToken {
            guard popupWindow.hostedTerminalView?.tabIdentifier == tab,
                  let findBar = popupFindBars[token] else { continue }
            findBar.terminalSearchStateDidChange(tabIdentifier: tab)
        }
    }

    /// Includes hidden and nested session popups, not just attached children.
    /// Keep existing child ordering and visibility while changing stacking.
    func updatePopupWindowLevels(_ level: NSWindow.Level) {
        for popupWindow in popupWindowsByToken.values {
            popupWindow.level = level
        }
    }

    /// Applies session-scoped popup visibility and syncs the popup page's
    /// input tracker to the new state in the same step, so a popup that
    /// loaded while hidden still tracks input the moment it is shown.
    private func setPopupVisibility(token: ObjectIdentifier, hidden: Bool) {
        guard let popupWindow = popupWindowsByToken[token] else { return }
        popupWindow.setSessionHidden(hidden)
        if let hostedWebView = popupWindow.hostedWebView {
            pushInputTrackerState(!hidden, to: hostedWebView)
        }
    }

    /// Hides every popup whose owner is not `active` and re-shows (at its
    /// preserved frame) every popup owned by `active`. Popups without a known
    /// owner stay visible for every session, preserving the pre-scoping
    /// behavior for unresolvable openers. Visibility is driven only from the
    /// session switch path and the overlay show path (AppKit re-shows
    /// ordered-out children on parent show, so the show path must re-hide
    /// inactive ones).
    @MainActor
    func syncPopupVisibility(forActiveTab active: TabIdentifier) {
        // Two passes so a show can never be buried by a later hide; the
        // show pass runs back to front through the stacking order, each
        // re-add topping the ones already shown, so the finished stack
        // matches the order interaction built before the switch. A terminal
        // the user hid stays ordered out until the terminal toggle shows it.
        let orderedTokens = popupStackingOrder
        for token in orderedTokens {
            if let owner = popupOwnerByToken[token], owner != active {
                setPopupVisibility(token: token, hidden: true)
            }
        }
        for token in orderedTokens {
            if let owner = popupOwnerByToken[token] {
                if owner == active {
                    setPopupVisibility(
                        token: token,
                        hidden: userHiddenPopupTokens.contains(token)
                    )
                }
            } else {
                setPopupVisibility(token: token, hidden: false)
            }
        }
    }

    /// Hides every session-owned popup without closing it. Used when the
    /// overlay has no active session (empty state).
    @MainActor
    func hideAllSessionPopups() {
        for token in popupWindowsByToken.keys {
            setPopupVisibility(token: token, hidden: true)
        }
    }

    /// Snapshots open popups for tab survival, oldest first — the identity
    /// order the focus descriptor indexes — with each entry's opener link
    /// recorded, so restores rebuild the saved opener tree instead of
    /// inventing one. Only popups with a known owner, a live owning
    /// session, and a real http(s) URL persist; ownerless popups, private
    /// windows and their descendants, and blank pages stay in-memory only.
    /// URLs are stored
    /// normalized (lowercased host, no trailing slash or fragment) so
    /// redirect-canonicalized addresses dedup stably. A still-loading
    /// restored popup contributes its pending URL until the load commits.
    @MainActor
    func getPopupSnapshotState() -> [PersistedPopupState] {
        let orderedTokens = popupWindowsByToken.keys.sorted {
            (popupCreationOrder[$0] ?? 0) < (popupCreationOrder[$1] ?? 0)
        }
        var entries: [(token: ObjectIdentifier, state: PersistedPopupState, ownerPosition: Int)] = []
        var ownerCounts: [TabIdentifier: Int] = [:]
        for token in orderedTokens {
            guard let state = popupSnapshotState(forToken: token) else { continue }
            let ownerPosition = ownerCounts[state.owner, default: 0]
            ownerCounts[state.owner] = ownerPosition + 1
            entries.append((token, state, ownerPosition))
        }
        // An opener edge points into this same snapshot: the opener's
        // position among its session's entries — a position the save's
        // per-engine split of this array cannot shift — and nothing when
        // the parent did not persist, then the saved popup opens straight
        // from its session on restore.
        let ownerPositionByToken = Dictionary(uniqueKeysWithValues: entries.map { ($0.token, $0.ownerPosition) })
        for index in entries.indices {
            guard let parentWindow = popupWindowsByToken[entries[index].token]?.parent,
                  let parentToken = popupWindowsByToken.first(where: { $0.value === parentWindow })?.key,
                  let openerOccurrence = ownerPositionByToken[parentToken] else { continue }
            entries[index].state.openerOccurrence = openerOccurrence
        }
        return entries.map(\.state)
    }

    /// The URL a popup persists and counts under: its committed URL once
    /// the load commits, the restore-pending URL until then, and nil when
    /// the popup has neither. Every path that derives saved state from a
    /// popup's address resolves it here, so a still-loading restored
    /// popup contributes its pending URL uniformly instead of dropping
    /// out of some snapshots and staying in others.
    @MainActor
    private func persistablePopupURLString(forToken token: ObjectIdentifier) -> String? {
        let rawURL = popupWindowsByToken[token]?.hostedWebView?.url?.absoluteString
        return rawURL.flatMap(Self.normalizedPopupURLString) ?? popupPendingURLByToken[token]
    }

    /// The snapshot entry one popup token contributes, or nil when it does
    /// not persist. Single source behind both snapshot consumers — the
    /// saved popup array and a window's focus descriptor can never
    /// disagree about what a popup is.
    @MainActor
    private func popupSnapshotState(forToken token: ObjectIdentifier) -> PersistedPopupState? {
        guard let popupWindow = popupWindowsByToken[token],
              let owner = popupOwnerByToken[token],
              // Private sub-windows never persist: their tokens stay in-memory only.
              !privateWebviewTokens.contains(token),
              webviewsByID[owner.serviceID]?[owner.sessionIndex] != nil
        else { return nil }
        // A minimized popup persists the expanded rectangle it returns to,
        // never the toolbar-only strip the restore validator would drop —
        // plus the minimized flag itself, so relaunch brings it back as
        // the strip it was saved from.
        let frame = popupWindow.persistedFrame
        if popupWindow.hostedTerminalView != nil {
            return PersistedPopupState(
                serviceID: owner.serviceID,
                sessionIndex: owner.sessionIndex,
                url: "",
                frameX: frame.origin.x,
                frameY: frame.origin.y,
                frameWidth: frame.size.width,
                frameHeight: frame.size.height,
                isMinimized: popupWindow.isCollapsed,
                isTerminal: true
            )
        }
        guard let urlString = persistablePopupURLString(forToken: token),
              !urlString.isEmpty else { return nil }
        return PersistedPopupState(
            serviceID: owner.serviceID,
            sessionIndex: owner.sessionIndex,
            url: urlString,
            frameX: frame.origin.x,
            frameY: frame.origin.y,
            frameWidth: frame.size.width,
            frameHeight: frame.size.height,
            isMinimized: popupWindow.isCollapsed
        )
    }

    /// The snapshot entry `window`'s popup contributes to a save, or nil
    /// when `window` is not a popup or its popup does not persist (a
    /// secure engine's, a blank or still-unsaved page).
    @MainActor
    func popupSnapshotState(for window: NSWindow) -> PersistedPopupState? {
        guard let token = popupWindowsByToken.first(where: { $0.value === window })?.key else { return nil }
        return popupSnapshotState(forToken: token)
    }

    /// Recreates persisted popups in stored (creation) order, nesting each
    /// under the popup its saved opener link names — so the restored
    /// window tree is the tree that was saved, not a chain invented from
    /// creation order. Each popup reloads its URL in its session's
    /// configuration (same store/process pool as its owner); the JS
    /// `window.opener` link, history, and POST state are inherently
    /// unrestorable. Popups whose owner has no live session are skipped.
    /// The pass records which owner-position became which window, the
    /// record the focus descriptor resolves through. Callers sync
    /// visibility for the active tab afterwards (late arrivals self-show
    /// when their owner is displayed).
    @MainActor
    func restorePopups(_ popups: [PersistedPopupState]) {
        var occurrenceByKey: [PopupOwnerURL: Int] = [:]
        // Owner positions count every saved entry before any guard, so
        // they stay aligned with the positions the snapshot wrote, even
        // if a legacy entry fails to normalize below.
        var ownerPositionCounts: [TabIdentifier: Int] = [:]
        var windowByOwnerPosition: [TabIdentifier: [Int: NSWindow]] = [:]
        let baseline = livePopupCountsByOwnerURL()
        for popup in popups {
            let owner = popup.owner
            let ownerPosition = ownerPositionCounts[owner, default: 0]
            ownerPositionCounts[owner] = ownerPosition + 1
            let openerWindow = popup.openerOccurrence.flatMap { windowByOwnerPosition[owner]?[$0] }
            if popup.isTerminal == true {
                if let existing = terminalPopupWindow(for: owner) {
                    windowByOwnerPosition[owner, default: [:]][ownerPosition] = existing
                } else if let restoredWindow = restoreOneTerminalPopup(popup, openerWindow: openerWindow) {
                    windowByOwnerPosition[owner, default: [:]][ownerPosition] = restoredWindow
                }
                continue
            }
            guard let normalizedURL = Self.normalizedPopupURLString(popup.url) else { continue }
            let key = PopupOwnerURL(serviceID: popup.serviceID, sessionIndex: popup.sessionIndex, url: normalizedURL)
            let occurrence = (occurrenceByKey[key] ?? 0) + 1
            occurrenceByKey[key] = occurrence
            if let correspondingWindow = restoreOnePopup(popup, key: key, occurrence: occurrence, baseline: baseline, openerWindow: openerWindow) {
                windowByOwnerPosition[owner, default: [:]][ownerPosition] = correspondingWindow
            }
        }
        // Merged into the record, never replacing it: each pass restores
        // only the popups it was handed (the unlock pass gets just its
        // engine's), and a wholesale write would drop entries an earlier
        // pass recorded — the descriptor the launch restore still has to
        // resolve would silently stop matching.
        let restored = windowByOwnerPosition.mapValues { position in
            position.mapValues { WeakWindowReference(window: $0) }
        }
        for (owner, positions) in restored {
            restoredPopupWindowsByOwnerPosition[owner, default: [:]]
                .merge(positions) { _, incoming in incoming }
        }
    }

    /// Restores one persisted terminal window under its live owning session.
    /// The session remains the source of liveness: no terminal-only session
    /// is created when its webview is absent or its engine is still locked.
    @MainActor
    private func restoreOneTerminalPopup(_ popup: PersistedPopupState, openerWindow: NSWindow?) -> NSWindow? {
        guard let sessionWebView = webviewsByID[popup.serviceID]?[popup.sessionIndex],
              !isLockedPlaceholder(sessionWebView),
              let overlayWindow = containerView?.window ?? sessionWebView.window,
              let service = services.first(where: { $0.id == popup.serviceID })
        else { return nil }
        let frame = NSRect(
            x: popup.frameX, y: popup.frameY,
            width: popup.frameWidth, height: popup.frameHeight
        )
        let shouldShow = hostingWrapper(for: sessionWebView)?.isHidden == false && overlayWindow.isVisible
        guard let popupWindow = EngineTerminalManager.shared.restoreTerminalWindow(
            for: popup.owner,
            service: service,
            parentWindow: openerWindow ?? overlayWindow,
            restoredFrame: validatedRestoredFrame(frame),
            startHidden: !shouldShow,
            in: self,
            restoreSnapshot: true
        ) else { return nil }
        if popup.isMinimized == true {
            popupWindow.setCollapsed(true, animated: false)
        }
        return popupWindow
    }

    /// Creates one persisted popup now. The k-th persisted entry for an
    /// owner+URL is skipped while k live ones already cover it, making
    /// repeat restores idempotent without collapsing legit same-URL
    /// duplicates. Nests under its saved opener's window (or the overlay
    /// when it opened straight from its session), and shows immediately
    /// when its owner is displayed. Returns the window this entry now
    /// corresponds to — the one just created, or the live window covering
    /// a skipped entry — so later entries can nest under it.
    @MainActor
    private func restoreOnePopup(_ popup: PersistedPopupState, key: PopupOwnerURL, occurrence: Int, baseline: [PopupOwnerURL: Int], openerWindow: NSWindow?) -> NSWindow? {
        guard let service = services.first(where: { $0.id == popup.serviceID }),
              let sessionWebView = webviewsByID[service.id]?[popup.sessionIndex],
              !isLockedPlaceholder(sessionWebView),
              let overlayWindow = containerView?.window ?? sessionWebView.window
        else { return nil }
        let liveNow = livePopupCountsByOwnerURL()[key] ?? 0
        guard liveNow < (baseline[key] ?? 0) + occurrence else {
            return coveringPopupWindow(for: key, occurrence: occurrence, baseline: baseline)
        }
        guard let url = URL(string: key.url) else { return nil }
        let frame = NSRect(
            x: popup.frameX, y: popup.frameY,
            width: popup.frameWidth, height: popup.frameHeight
        )
        let shouldShow = hostingWrapper(for: sessionWebView)?.isHidden == false && overlayWindow.isVisible
        guard let popupWebView = makePopupWebView(
            for: service,
            configuration: sessionWebView.configuration,
            parentWindow: openerWindow ?? overlayWindow,
            restoredOwner: popup.owner,
            restoredFrame: validatedRestoredFrame(frame),
            restoredURL: key.url,
            startHidden: !shouldShow
        ) else { return nil }
        // The restored popup shows its saved address: approve the load so
        // routing does not second-guess where the popup was.
        loadExplicitUserURL(url, in: popupWebView)
        let restoredWindow = popupWebView.window
        // A saved-minimized popup comes back as its strip: the frame it
        // restored to is the expanded rectangle, so collapse it before
        // anything shows it — the same settle as any other minimize,
        // including the shared strip width. Mid-animation saves never
        // reach this branch's opposite: the snapshot's flag tracks the
        // settled target, never a half-animated frame.
        if popup.isMinimized == true, let popupWindow = restoredWindow as? PopupWindow {
            popupWindow.setCollapsed(true, animated: false)
        }
        return restoredWindow
    }

    /// The live window that already covers a skipped restore entry: the
    /// entry's slot in the live stack of its owner and address — the
    /// popups that were there before this pass, plus this entry's own rank
    /// beyond them, matching the skip guard's arithmetic.
    @MainActor
    private func coveringPopupWindow(for key: PopupOwnerURL, occurrence: Int, baseline: [PopupOwnerURL: Int]) -> NSWindow? {
        let liveWindows = popupWindowsByToken.keys
            .filter { token in
                guard let owner = popupOwnerByToken[token],
                      owner.serviceID == key.serviceID,
                      owner.sessionIndex == key.sessionIndex else { return false }
                return persistablePopupURLString(forToken: token) == key.url
            }
            .sorted { (popupCreationOrder[$0] ?? 0) < (popupCreationOrder[$1] ?? 0) }
            .compactMap { popupWindowsByToken[$0] }
        let index = (baseline[key] ?? 0) + occurrence - 1
        guard liveWindows.indices.contains(index) else { return nil }
        return liveWindows[index]
    }

    /// The live window for the focus descriptor's `occurrence`-th saved
    /// popup of `owner`: resolved through the launch restore's own record
    /// of which owner-position became which window — the descriptor the
    /// save wrote carries the same owner-position identity, and no
    /// visibility or URL filter can shift it between the two.
    @MainActor
    func restoredPopupWindow(owner: TabIdentifier, occurrence: Int) -> NSWindow? {
        restoredPopupWindowsByOwnerPosition[owner]?[occurrence]?.window
    }

    /// Cascade origin for a newly opened popup: centered frame shifted right
    /// and down one step per live sibling, wrapping every 8 so long chains
    /// stay on screen. Falls back to center when the shift would leave all
    /// screens.
    @MainActor
    private func cascadedPopupOrigin(centeredFrame: NSRect, siblingCount: Int) -> NSPoint {
        let step = CGFloat(siblingCount % 8)
        let origin = NSPoint(x: centeredFrame.origin.x + step * 26, y: centeredFrame.origin.y - step * 22)
        let shifted = NSRect(origin: origin, size: centeredFrame.size)
        guard NSScreen.screens.contains(where: { $0.frame.intersects(shifted) }) else {
            return centeredFrame.origin
        }
        return origin
    }

    /// Keeps a persisted frame only when it is sanely sized and at least
    /// partially on a current screen; otherwise nil falls back to centering.
    @MainActor
    private func validatedRestoredFrame(_ frame: NSRect) -> NSRect? {
        guard frame.width >= 300, frame.height >= 200,
              frame.width <= 4000, frame.height <= 3000,
              NSScreen.screens.contains(where: { $0.frame.intersects(frame) })
        else { return nil }
        return frame
    }

    /// Canonical popup URL for persistence and dedup: http(s) only, with
    /// lowercased host, no trailing slash, and no fragment, so
    /// redirect-canonicalized addresses match their persisted form.
    private static func normalizedPopupURLString(_ urlString: String) -> String? {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        var path = url.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host.lowercased()
        components.port = url.port
        components.path = path
        components.query = url.query
        guard let normalized = components.string, !normalized.isEmpty else { return nil }
        return normalized
    }

    /// Live (or still-loading) popup counts per owner+URL, backing
    /// idempotent restores.
    @MainActor
    private func livePopupCountsByOwnerURL() -> [PopupOwnerURL: Int] {
        var counts: [PopupOwnerURL: Int] = [:]
        for (token, owner) in popupOwnerByToken {
            guard let normalized = persistablePopupURLString(forToken: token) else { continue }
            let key = PopupOwnerURL(serviceID: owner.serviceID, sessionIndex: owner.sessionIndex, url: normalized)
            counts[key, default: 0] += 1
        }
        return counts
    }

    /// The overlay shielding `tab` while its encrypted engine is still
    /// locked, or nil once unlocked (or for an unencrypted engine). The
    /// single way callers reach a locked session's unlock UI.
    func lockOverlay(for tab: TabIdentifier) -> LockOverlayView? {
        guard let webView = webView(for: tab) else { return nil }
        return Self.lockOverlay(in: hostingWrapper(for: webView))
    }

    /// The single detection of a lock overlay inside a session's hosting view.
    private static func lockOverlay(in hostingView: NSView?) -> LockOverlayView? {
        hostingView?.subviews.first(where: { $0 is LockOverlayView }) as? LockOverlayView
    }

    /// Whether the session is still behind its lock overlay (encrypted engine
    /// not yet unlocked): its placeholder webview must not sprout popups.
    @MainActor
    private func isLockedPlaceholder(_ sessionWebView: WKWebView) -> Bool {
        Self.lockOverlay(in: hostingWrapper(for: sessionWebView)) != nil
    }

    /// Closes every popup owned by `tab`. Called when the owning session is
    /// destroyed; the window's close path unregisters it.
    @MainActor
    private func closePopups(for tab: TabIdentifier) {
        let tokens = popupOwnerByToken.filter { $0.value == tab }.map(\.key)
        for token in tokens {
            if let popupWindow = popupWindowsByToken[token] {
                popupWindow.close()
            } else {
                unregisterPopupWebView(token: token)
            }
        }
    }

    /// Closes every popup associated with `serviceID`, owned or global.
    @MainActor
    private func closePopups(forServiceID serviceID: UUID) {
        var tokens = Set(popupOwnerByToken.filter { $0.value.serviceID == serviceID }.map(\.key))
        tokens.formUnion(serviceIDsByWebView.filter { $0.value == serviceID }.map(\.key).filter { popupWindowsByToken[$0] != nil })
        for token in tokens {
            if let popupWindow = popupWindowsByToken[token] {
                popupWindow.close()
            } else {
                unregisterPopupWebView(token: token)
            }
        }
    }

    @MainActor
    private func unregisterPopupWebView(token: ObjectIdentifier) {
        if let window = popupWindowsByToken[token] {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: window)
            // The close path guarantees the hosted webview is still alive
            // here; the shared teardown strips scripts, handlers, the
            // notification bridge, observation, and token bookkeeping — all
            // on the popup's own content controller, never the opener's.
            if let hostedWebView = window.hostedWebView {
                // Element-fullscreen reparents the webview into a WebKit
                // window; close it so no ghost fullscreen surface outlives
                // the popup.
                if let currentWindow = hostedWebView.window, currentWindow !== window {
                    currentWindow.close()
                }
                // The wrapper is the webview's host normally; while it is
                // fullscreen-reparented it stays behind in the popup
                // content view.
                let wrapper = hostingWrapper(for: hostedWebView)
                    ?? (window.contentView?.subviews.first(where: { $0 is WebViewWrapperView }) as? WebViewWrapperView)
                tearDownWebContent(hostedWebView, hostingWrapper: wrapper)
            }
        }
        popupOwnerByToken.removeValue(forKey: token)
        popupWindowsByToken.removeValue(forKey: token)
        popupCreationOrder.removeValue(forKey: token)
        userHiddenPopupTokens.remove(token)
        // Children close before their parent (the cleanup path closes the
        // subtree first), so this removes one band's last entry cleanly.
        popupStackingOrder.removeAll { $0 == token }
        popupPendingURLByToken.removeValue(forKey: token)
        popupFindBars.removeValue(forKey: token)
    }

    @MainActor
    private func routingContext(for webView: WKWebView, service: Service) -> (serviceURL: URL?, pinnedURL: URL?) {
        if service.isPinnedTabs,
           let (_, sessionIndex) = findServiceAndSession(for: webView),
           let pinned = RoutingResolver.pinnedURL(for: service, sessionIndex: sessionIndex) {
            return (pinned, pinned)
        }
        return (URL(string: service.url), nil)
    }

    @MainActor
    private func presentRoutingPrompt(for url: URL, service: Service, webView: WKWebView, completion: @escaping @MainActor @Sendable (RoutingResolver.Decision, Bool) -> Void) {
        guard let window = webView.window else {
            completion(.openExternal, false)
            return
        }
        
        let alert = NSAlert()
        alert.messageText = "Security & Routing"
        alert.informativeText = "How would you like to open this link?\n\(url.absoluteString)"

        // Open Here is the explicit instruction the context-menu item
        // performs, so the prompt offers it in every engine — in a pinned
        // tab the pinned address steps aside for it, and the drift is
        // transient.
        alert.addButton(withTitle: "Open Here")
        alert.addButton(withTitle: "Open in New Window")
        alert.addButton(withTitle: "Open Externally")
        let cancelBtn = alert.addButton(withTitle: "Cancel")
        cancelBtn.keyEquivalent = "\u{1b}" // Escape key

        let checkbox = NSButton(checkboxWithTitle: "Remember my choice for this domain", target: nil, action: nil)
        checkbox.font = .systemFont(ofSize: 11)
        alert.accessoryView = checkbox

        alert.beginSheetModal(for: window) { response in
            let action: RoutingResolver.Decision
            switch response {
            case .alertFirstButtonReturn:
                action = .openHere
            case .alertSecondButtonReturn:
                action = .openNewWindow
            case .alertThirdButtonReturn:
                action = .openExternal
            default:
                action = .cancel
            }
            let remember = checkbox.state == .on
            completion(action, remember)
        }
    }

    @MainActor
    private func rememberDecision(for host: String, action: RoutingResolver.Decision, service: Service) {
        guard !host.isEmpty else { return }
        
        guard let index = Settings.shared.services.firstIndex(where: { $0.id == service.id }) else { return }

        let routingAction: RoutingAction
        switch action {
        case .openHere:
            // Pinned tabs never stay by rule; remember the popup form.
            routingAction = Settings.shared.services[index].isPinnedTabs ? .popup : .internalStay
        case .openNewWindow:
            routingAction = .popup
        case .openExternal:
            routingAction = .external
        default:
            return
        }
        
        Settings.shared.services[index] = RoutingResolver.applyingRememberedRule(host: host, action: routingAction, to: Settings.shared.services[index])
        Settings.shared.saveSettings()
    }
    
    /// Commit-only primitive behind `TabCloseGate`: see `removeWebView(for:)`.
    func tearDownAllWebViews(for service: Service) {
        guard let sessionMap = webviewsByID[service.id] else { return }
        for sessionIndex in Array(sessionMap.keys) {
            removeWebView(for: service, sessionIndex: sessionIndex)
        }
    }
}

// MARK: - WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate

/// A popup browser window: a non-modal child of its opener that stays
/// pinned above the parent while the parent remains fully interactive.
/// It can also minimize to its toolbar: the window collapses to the strip
/// alone with its top edge anchored, so the toolbar never moves.
@MainActor
final class PopupWindow: NSWindow, NSWindowDelegate {
    override func keyDown(with event: NSEvent) {
        if let terminalView = hostedTerminalView {
            if firstResponder !== terminalView {
                makeFirstResponder(terminalView)
            }
            terminalView.keyDown(with: event)
            return
        }
        // WebKit has already routed the key to the page. The page may perform
        // its default action while still reporting the event as unhandled;
        // NSWindow's fallback would then beep. A web surface stays silent.
    }

    var onClose: (@MainActor () -> Void)?
    /// Set by the manager: the shared refresh/stop toggle for this popup's
    /// page, so reload semantics stay single-sourced with the main toolbar.
    var onRefreshStop: (@MainActor () -> Void)?
    /// Set by the manager: builds the shared page-title context menu for
    /// this popup's page — the main window's menu, retargeted here.
    var pageTitleContextMenuProvider: ((WKWebView) -> NSMenu?)?
    /// Set by the manager: toggles the location bar over this window.
    var onTitleClick: ((NSWindow) -> Void)?
    /// Set by the manager: runs when this window minimizes to its toolbar,
    /// so chrome the manager owns that hangs below the strip (the location
    /// bar) can dismiss instead of floating over the desktop.
    var onWillCollapse: (@MainActor () -> Void)?
    /// Set by the manager: runs when a collapse or expand lands — at both
    /// settle points, after frame and bounds are final. The focus-loss
    /// dim exempts minimized windows, so landing on or off the strip
    /// changes which rule applies and the appearance must be re-judged.
    var onCollapseStateChanged: (@MainActor () -> Void)?
    /// Set by the manager: Ghostty reported new search state for the
    /// terminal surface this window hosts.
    var onTerminalSearchStateChanged: ((TabIdentifier) -> Void)?
    weak var hostedWebView: WKWebView? {
        didSet {
            guard let hostedWebView else { return }
            observeNavigationState(of: hostedWebView)
        }
    }
    /// The terminal surface this window hosts, or nil for a page popup.
    private(set) weak var hostedTerminalView: EngineTerminalView?
    let toolbarView = PopupToolbarView(frame: .zero)
    private let outlineView = WindowOutlineView(frame: .zero)
    private var navigationObservations: [NSKeyValueObservation] = []
    private weak var parentWin: NSWindow?
    private var isCleaningUp = false

    /// Whether the window is minimized to its toolbar strip.
    private(set) var isCollapsed = false
    /// The size a collapse remembers and an expand restores. A popup is
    /// created expanded, so it starts at the ordinary minimum and the
    /// first collapse overwrites it — snapshots happen only outside an
    /// in-flight animation, so retargeting ⌘M mid-animation can never
    /// capture an intermediate size.
    private var expandedSize = NSSize(
        width: Constants.WINDOW_MIN_WIDTH,
        height: Constants.WINDOW_MIN_HEIGHT
    )
    /// The width every minimized strip shares, so all of them present the
    /// same silhouette. Resizing one strip horizontally re-writes it and
    /// the others follow; height stays pinned to the toolbar.
    static var collapsedWidth: CGFloat = Constants.WINDOW_MIN_WIDTH
    /// How far a strip can be dragged inward; otherwise its width is free.
    private static let minimumCollapsedWidth: CGFloat = 160
    /// The resize ceiling in force before the collapse. A settled strip
    /// pins the height through `maxSize`; the expand lifts that pin by
    /// putting back exactly the ceiling it replaced.
    private var expandedMaxSize = NSSize(
        width: CGFloat.greatestFiniteMagnitude,
        height: CGFloat.greatestFiniteMagnitude
    )
    /// Bumped on every transition; completion work of a superseded
    /// animation finds a stale generation and does nothing.
    private var collapseAnimationGeneration = 0
    /// Whether a collapse/expand frame animation is currently running,
    /// guarding both settled-window snapshots and the constraint settle.
    private var isCollapseAnimationInFlight = false

    /// Whether the window is inside its close path. Children check their
    /// parent's flag before handing focus back, so closing an opener does
    /// not re-show it via a child's deferred activation.
    var isClosing: Bool { isCleaningUp }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// A click on an inactive popup activates it and nothing else — the
    /// whole window's first click, not just the web page's (which already
    /// behaves this way natively). Key status moves through the focus
    /// gate and the event is swallowed, so toolbar buttons, the close
    /// control, and drags only take effect on the next click, once the
    /// window is key. A minimized strip is the exception: with the page
    /// hidden it is nothing but a control, so the activating click is
    /// handed to it and expands the window in the same gesture.
    override func sendEvent(_ event: NSEvent) {
        let isClick = event.type == .leftMouseDown
            || event.type == .rightMouseDown
            || event.type == .otherMouseDown
        if isClick, !isKeyWindow {
            KeyFocusGate.shared.focus(self, ordering: .keyOnly)
            NSApp.activate(ignoringOtherApps: true)
            guard isCollapsed else { return }
        }
        super.sendEvent(event)
    }

    /// Borderless windows have no close button for AppKit's default path;
    /// the toolbar button and ⌘W both land here.
    override func performClose(_ sender: Any?) {
        close()
    }
    
    init(contentRect: NSRect, parentWindow: NSWindow) {
        self.parentWin = parentWindow
        super.init(contentRect: contentRect, styleMask: [.borderless, .resizable], backing: .buffered, defer: false)
        
        self.level = parentWindow.level
        self.collectionBehavior = Settings.shared.showOnAllSpaces
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            : [.moveToActiveSpace, .fullScreenAuxiliary]
        self.isReleasedWhenClosed = false // Critical: Prevent double-release when used with addChildWindow
        self.delegate = self
        // The overlay's window shape: clear, rounded by its container,
        // shadowed, and resizable from the edges.
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.minSize = NSSize(width: Constants.WINDOW_MIN_WIDTH, height: Constants.WINDOW_MIN_HEIGHT)
        
        parentWindow.addChildWindow(self, ordered: .above)
        
        // Center relative to parent
        let parentFrame = parentWindow.frame
        let x = parentFrame.midX - contentRect.width / 2
        let y = parentFrame.midY - contentRect.height / 2
        self.setFrameOrigin(NSPoint(x: x, y: y))

        installChrome()
    }
    
    /// Builds the borderless window's chrome: rounded container, blur
    /// material, the toolbar strip at the top, and the outline that must
    /// stay above web content. The web wrapper is inserted below the
    /// toolbar later, in `hostWebContent`.
    private func installChrome() {
        guard let existingContent = contentView else { return }

        let container = WindowContentView(frame: existingContent.bounds)
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(white: 0, alpha: 0.01).cgColor
        container.layer?.cornerRadius = Constants.WINDOW_CORNER_RADIUS
        container.layer?.masksToBounds = true
        contentView = container

        let effect = NSVisualEffectView(frame: container.bounds)
        effect.material = .underWindowBackground
        effect.state = .active
        effect.blendingMode = .behindWindow
        effect.autoresizingMask = [.width, .height]
        effect.wantsLayer = true
        effect.layer?.cornerRadius = Constants.WINDOW_CORNER_RADIUS
        effect.layer?.masksToBounds = true
        container.addSubview(effect, positioned: .below, relativeTo: nil)

        let barHeight = CGFloat(Constants.DRAGGABLE_AREA_HEIGHT)
        toolbarView.frame = NSRect(
            x: 0,
            y: container.bounds.height - barHeight,
            width: container.bounds.width,
            height: barHeight
        )
        // Rounded where it meets the window's top corners, like the
        // overlay's bar.
        toolbarView.layer?.cornerRadius = Constants.WINDOW_CORNER_RADIUS
        toolbarView.layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        container.addSubview(toolbarView)

        outlineView.frame = container.bounds
        outlineView.autoresizingMask = [.width, .height]
        container.addSubview(outlineView)

        toolbarView.onBack = { [weak self] in self?.hostedWebView?.goBack() }
        toolbarView.onForward = { [weak self] in self?.hostedWebView?.goForward() }
        toolbarView.onLongPressBack = { [weak self] in
            guard let webView = self?.hostedWebView else { return [] }
            return webView.backForwardList.backList.reversed().map { ($0.title ?? "", $0.url) }
        }
        toolbarView.onLongPressForward = { [weak self] in
            guard let webView = self?.hostedWebView else { return [] }
            return webView.backForwardList.forwardList.map { ($0.title ?? "", $0.url) }
        }
        toolbarView.onNavigateToBackItem = { [weak self] index in
            guard let webView = self?.hostedWebView else { return }
            let backList = Array(webView.backForwardList.backList.reversed())
            guard index < backList.count else { return }
            webView.go(to: backList[index])
        }
        toolbarView.onNavigateToForwardItem = { [weak self] index in
            guard let webView = self?.hostedWebView else { return }
            let forwardList = webView.backForwardList.forwardList
            guard index < forwardList.count else { return }
            webView.go(to: forwardList[index])
        }
        toolbarView.onRefreshStop = { [weak self] in self?.onRefreshStop?() }
        toolbarView.onClose = { [weak self] in self?.performClose(nil) }
        toolbarView.onToggleCollapse = { [weak self] in self?.toggleCollapsed() }
        toolbarView.onCollapseMenuItemSelected = { [weak self] item in
            self?.setCollapsedWithChildren(item == .collapseSubtree)
        }
        // The title behaves like the main window's: a click toggles this
        // popup's location bar, a right-click shows the shared page-title
        // menu, both targeting this popup's page. A minimized strip has
        // no controls left — not even a way to expand — so a click
        // anywhere on it, title or bare margins, expands the window.
        toolbarView.titleLabel.onClick = { [weak self] in
            guard let self else { return }
            if self.isCollapsed {
                self.toggleCollapsed()
            } else if self.hostedTerminalView == nil {
                self.onTitleClick?(self)
            }
        }
        toolbarView.onClick = { [weak self] in
            guard let self, self.isCollapsed else { return }
            self.toggleCollapsed()
        }
        toolbarView.titleLabel.contextMenuProvider = { [weak self] _ in
            guard let self, self.hostedTerminalView == nil,
                  let webView = self.hostedWebView else { return nil }
            return self.pageTitleContextMenuProvider?(webView)
        }
    }

    /// The frame for this popup's web content: the window below the
    /// toolbar strip.
    var webContentFrame: NSRect {
        guard let contentView else { return .zero }
        return NSRect(
            x: 0,
            y: 0,
            width: contentView.bounds.width,
            height: max(0, contentView.bounds.height - CGFloat(Constants.DRAGGABLE_AREA_HEIGHT))
        )
    }

    /// Hosts the web content wrapper below the toolbar and beneath the
    /// outline, which must stay above web content. The wrapper rounds its
    /// bottom corners like the overlay's content; the toolbar owns the
    /// top.
    func hostWebContent(_ wrapper: NSView) {
        wrapper.frame = webContentFrame
        wrapper.autoresizingMask = [.width, .height]
        wrapper.wantsLayer = true
        wrapper.layer?.cornerRadius = Constants.WINDOW_CORNER_RADIUS
        wrapper.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        wrapper.layer?.masksToBounds = true
        contentView?.addSubview(wrapper, positioned: .below, relativeTo: toolbarView)
    }

    /// Hosts a terminal surface in this window's content area below the
    /// toolbar. Terminal windows use the popup chrome without page controls:
    /// the title names the terminal and only collapse/close remain.
    func hostTerminalContent(_ terminalView: EngineTerminalView, title: String) {
        hostedTerminalView = terminalView
        toolbarView.setTerminalMode()
        toolbarView.setTitleText(title)
        terminalView.frame = webContentFrame
        terminalView.autoresizingMask = [.width, .height]
        contentView?.addSubview(terminalView, positioned: .below, relativeTo: toolbarView)
        initialFirstResponder = terminalView
        makeFirstResponder(terminalView)
    }

    /// Mirrors the window title into the toolbar label; a borderless
    /// window has no native title bar to render it.
    func setToolbarTitle(_ title: String) {
        toolbarView.setTitleText(title)
    }

    /// Whether this window carries the private signature. Read by the
    /// loading sync to decide whether the outline spins with the page.
    private(set) var isEphemeral = false

    /// The private window signature: the dashed border that spins while
    /// the page loads and settles back to static dashes. The outline path
    /// is inset from the window edge because the container clips to its
    /// rounded bounds — the outline view expands its path outward, so
    /// without an inset the whole stroke is cut away.
    func setEphemeral(_ ephemeral: Bool) {
        isEphemeral = ephemeral
        outlineView.contentInset = ephemeral ? Self.privateOutlineInset : 0
        outlineView.setEphemeral(ephemeral)
        // A load already in flight when the flag lands still needs its ring.
        if let hostedWebView {
            outlineView.setLoading(hostedWebView.isLoading)
        }
    }

    /// Inset for the dashed private border, so the whole stroke renders
    /// inside the clipped container instead of outside the window: the
    /// dashed stroke is 3pt wide at the default appearance width and sits
    /// flush with the window edge.
    private static let privateOutlineInset: CGFloat = 3

    /// The frame this window persists for relaunch: the expanded rectangle
    /// it returns to whenever it is not settled and expanded — minimized
    /// or mid-transition — so relaunch never stores the toolbar strip or a
    /// half-animated frame the restore validator would drop or misplace.
    var persistedFrame: NSRect {
        guard isCollapsed || isCollapseAnimationInFlight else { return frame }
        var rect = frame
        rect.size = expandedSize
        rect.origin.y = frame.maxY - expandedSize.height
        rect.origin.x = frame.midX - expandedSize.width / 2
        return rect
    }

    /// Toggles between the expanded window and the toolbar-only strip.
    /// The one entry point the toolbar's minimize button and ⌘M share.
    func toggleCollapsed() {
        setCollapsed(!isCollapsed, animated: true)
    }

    /// Minimizes or restores this window together with every popup it
    /// parented, at any depth — the tree action the minimize control's
    /// hold menu runs. Each window runs its own transition, so one that is
    /// mid-animation retargets cleanly instead of being driven twice.
    func setCollapsedWithChildren(_ collapsed: Bool) {
        setCollapsed(collapsed, animated: true)
        for child in descendantPopups {
            child.setCollapsed(collapsed, animated: true)
        }
    }

    /// Every popup nested under this window, depth-first. Other child
    /// windows — the location bar, HUD panels — are not popups and never
    /// appear here.
    private var descendantPopups: [PopupWindow] {
        (childWindows ?? []).flatMap { child -> [PopupWindow] in
            guard let popup = child as? PopupWindow else { return [] }
            return [popup] + popup.descendantPopups
        }
    }

    /// Minimizes or restores the window at a fixed top edge, so the
    /// toolbar holds its screen position through the transition.
    ///
    /// The resize bounds are not touched here: they describe the settled
    /// state and are written once, when a transition lands (see
    /// `settleResizeConstraints()`), so a settled strip pins its height
    /// and carries the width every minimized window shares.
    func setCollapsed(_ collapsed: Bool, animated: Bool) {
        guard collapsed != isCollapsed else { return }

        if collapsed {
            // Snapshots happen only from a settled window: an expand still
            // in flight already holds the right values to return to.
            if !isCollapseAnimationInFlight {
                expandedSize = frame.size
                expandedMaxSize = maxSize
            }
            onWillCollapse?()
        }
        isCollapsed = collapsed
        toolbarView.setCollapsed(collapsed)
        collapseAnimationGeneration += 1
        let generation = collapseAnimationGeneration
        let targetFrame = collapseTargetFrame(collapsed: collapsed)

        guard animated else {
            isCollapseAnimationInFlight = false
            setFrame(targetFrame, display: true)
            settleResizeConstraints()
            onCollapseStateChanged?()
            return
        }

        isCollapseAnimationInFlight = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.animator().setFrame(targetFrame, display: true)
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.collapseAnimationGeneration == generation else { return }
                self.isCollapseAnimationInFlight = false
                self.settleResizeConstraints()
                self.onCollapseStateChanged?()
            }
        })
    }

    /// The height of the minimized window: exactly the toolbar strip.
    private var collapsedHeight: CGFloat { CGFloat(Constants.DRAGGABLE_AREA_HEIGHT) }

    /// The frame a transition targets: today's top edge and horizontal
    /// center, with either the shared strip size or the remembered
    /// expanded size — so the toolbar holds its place vertically while
    /// the window narrows to the width all minimized windows share.
    private func collapseTargetFrame(collapsed: Bool) -> NSRect {
        let size = collapsed
            ? NSSize(width: Self.collapsedWidth, height: collapsedHeight)
            : expandedSize
        return NSRect(
            x: frame.midX - size.width / 2,
            y: frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// The bounds a landed transition leaves behind — the only place they
    /// are written: minimized, `minSize` and `maxSize` agree on the
    /// height so no drag can move the strip off the toolbar, while the
    /// width stays free to drag and re-writes the shared width for every
    /// strip; expanded, the ordinary minimum and the ceiling captured
    /// before the collapse go back unchanged. The transitions themselves
    /// never consult these bounds — `setFrame` ignores them — so one in
    /// progress animates freely, and a transition superseded mid-flight
    /// finds a stale generation and never reaches here. Landing minimized
    /// also lands on the shared width, in case a drag moved it while this
    /// transition ran.
    private func settleResizeConstraints() {
        if isCollapsed {
            minSize = NSSize(width: Self.minimumCollapsedWidth, height: collapsedHeight)
            maxSize = NSSize(width: maxSize.width, height: collapsedHeight)
            if abs(frame.width - Self.collapsedWidth) > 0.5 {
                resizeToSharedCollapsedWidth()
            }
        } else {
            minSize = NSSize(width: Constants.WINDOW_MIN_WIDTH, height: Constants.WINDOW_MIN_HEIGHT)
            maxSize = expandedMaxSize
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard let terminalView = hostedTerminalView else { return }
        if firstResponder is NSText || firstResponder is NSSearchField { return }
        if firstResponder === terminalView { return }
        makeFirstResponder(terminalView)
    }

    /// A drag on a minimized strip's edges: the settled bounds pin the
    /// height, so this is the width path — one strip's new width becomes
    /// the width every minimized strip shares, and the others follow at
    /// their own centers. Transitions land on the shared width already,
    /// and a strip mid-animation is skipped (it re-syncs when it lands),
    /// so nothing here can loop or fight a running animation.
    func windowDidResize(_ notification: Notification) {
        guard isCollapsed, !isCollapseAnimationInFlight else { return }
        let newWidth = frame.width
        guard abs(newWidth - Self.collapsedWidth) > 0.5 else { return }
        Self.collapsedWidth = newWidth
        for other in NSApp.windows {
            guard let popup = other as? PopupWindow,
                  popup !== self,
                  popup.isCollapsed,
                  !popup.isCollapseAnimationInFlight else { continue }
            popup.resizeToSharedCollapsedWidth()
        }
    }

    /// Re-lays this strip out at the shared width, keeping its center and
    /// top edge — the two anchors every minimized frame uses.
    private func resizeToSharedCollapsedWidth() {
        setFrame(NSRect(
            x: frame.midX - Self.collapsedWidth / 2,
            y: frame.maxY - collapsedHeight,
            width: Self.collapsedWidth,
            height: collapsedHeight
        ), display: true)
    }

    /// Back/forward availability and loading state for this popup's page —
    /// the same observation the main window keeps on its current tab.
    private func observeNavigationState(of webView: WKWebView) {
        navigationObservations = [
            webView.observe(\.canGoBack, options: [.new]) { [weak self] webView, _ in
                DispatchQueue.main.async { self?.syncNavigationState(for: webView) }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] webView, _ in
                DispatchQueue.main.async { self?.syncNavigationState(for: webView) }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                DispatchQueue.main.async { self?.syncLoadingState(for: webView) }
            },
        ]
        syncNavigationState(for: webView)
        syncLoadingState(for: webView)
    }

    private func syncNavigationState(for webView: WKWebView) {
        guard webView === hostedWebView else { return }
        toolbarView.updateNavigation(showBack: webView.canGoBack, showForward: webView.canGoForward)
    }

    private func syncLoadingState(for webView: WKWebView) {
        guard webView === hostedWebView else { return }
        toolbarView.setLoading(webView.isLoading)
        // The private window's signature spins: while its page loads the
        // dashed border becomes a rotating dashed ring, then settles back
        // to static dashes. Ordinary popups keep the toolbar spinner only.
        if isEphemeral {
            outlineView.setLoading(webView.isLoading)
        }
    }

    /// Session-scoped hide/show. Hiding orders the window out (preserving its
    /// frame for an exact restore); showing restores it at the preserved frame
    /// and, when the Quiper window itself is visible, re-orders it front above
    /// its parent. When Quiper is hidden the reorder is deferred to the overlay
    /// show path, which re-syncs visibility after AppKit restores child windows.
    /// Visibility only: which window holds key status is decided by the show
    /// and session-switch focus stages, never by merely appearing here.
    func setSessionHidden(_ hidden: Bool) {
        if hidden {
            KeyFocusGate.shared.orderOut(self)
        } else {
            guard let parentWin, parentWin.isVisible == true else { return }
            // Re-pin child above parent, then order front: the show pass
            // calls this back to front through the stacking order, so each
            // re-add tops the siblings already shown and the finished
            // stack matches the order interaction built. orderOut cycles
            // plus AppKit's automatic reshow do not reliably restore child
            // stacking themselves.
            parentWin.addChildWindow(self, ordered: .above)
            // Orders an ordered-out window back in at its preserved frame
            // without touching key status: AppKit's own reshow of a hidden
            // tree does not reliably restore child stacking either.
            orderFront(nil)
            // Commit the mapping before younger siblings show, so opener
            // chains pin even when the whole tree shows at once.
            CATransaction.flush()
            display()
        }
    }
    
    private func cleanup() {
        guard !isCleaningUp else { return }
        isCleaningUp = true

        navigationObservations.forEach { $0.invalidate() }
        navigationObservations = []

        // Close child popups first so none outlive their parent as detached
        // orphans. Copied: closing detaches each child from this window.
        for child in childWindows?.compactMap({ $0 as? PopupWindow }) ?? [] {
            child.close()
        }
        
        // 1. Hand the hosted webview to the manager's shared teardown while
        // this window still hosts it: it stops loading, clears delegates,
        // uninstalls scripts, handlers, the notification bridge, and
        // observation, then removes the webview. The shared path strips only
        // this popup's own content controller, never the opener's.
        let onClose = onClose
        self.onClose = nil
        onClose?()
        
        // 2. Decide the key hand-back BEFORE the close takes focus away:
        // if this popup holds key status the gate keys its parent first,
        // synchronously — AppKit never gets to choose a successor, and a
        // hidden parent is never re-ordered front. Skipped when the parent
        // is itself closing (cascade close), whose own cleanup hands
        // focus upward.
        if let parent = parentWin {
            KeyFocusGate.shared.popupWillClose(
                self,
                parent: parent,
                parentIsClosing: (parent as? PopupWindow)?.isClosing ?? false
            )
            parent.removeChildWindow(self)
        }
        
        // 3. Break self-delegate cycle to allow deallocation
        self.delegate = nil
    }
    
    func windowWillClose(_ notification: Notification) {
        cleanup()
    }
}

@MainActor
fileprivate final class PopupUIDelegate: NSObject, WKUIDelegate {
    static let shared = PopupUIDelegate()

    func webViewDidClose(_ webView: WKWebView) {
        webView.window?.close()
    }

    @MainActor
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void) {
        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = false
        openPanel.allowsMultipleSelection = parameters.allowsMultipleSelection
        
        if #available(macOS 10.13.4, *) {
            if parameters.allowsDirectories {
                openPanel.canChooseDirectories = true
            }
        }

        guard let window = webView.window else {
            completionHandler(nil)
            return
        }

        openPanel.beginSheetModal(for: window) { response in
            if response == .OK {
                completionHandler(openPanel.urls)
            } else {
                completionHandler(nil)
            }
        }
    }

    @MainActor
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.buttons[0].keyEquivalent = "\u{1b}"
        if let window = webView.window {
            alert.beginSheetModal(for: window) { _ in completionHandler() }
        } else {
            alert.runModal()
            completionHandler()
        }
    }

    @MainActor
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[1].keyEquivalent = "\u{1b}"
        if let window = webView.window {
            alert.beginSheetModal(for: window) { response in
                completionHandler(response == .alertFirstButtonReturn)
            }
        } else {
            completionHandler(alert.runModal() == .alertFirstButtonReturn)
        }
    }

    @MainActor
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = prompt
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[1].keyEquivalent = "\u{1b}"
        
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        input.stringValue = defaultText ?? ""
        alert.accessoryView = input
        
        if let window = webView.window {
            alert.beginSheetModal(for: window) { response in
                completionHandler(response == .alertFirstButtonReturn ? input.stringValue : nil)
            }
        } else {
            completionHandler(alert.runModal() == .alertFirstButtonReturn ? input.stringValue : nil)
        }
    }

    @available(macOS 12.0, *)
    @MainActor
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        Task { @MainActor in
            let granted = await MediaCapturePermission.ensureAccess(for: type)
            decisionHandler(granted ? .grant : .deny)
        }
    }
}

extension WebViewManager: WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    
    @MainActor
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let isUITesting = Constants.LaunchMode.isUITesting
        let allowedSchemes = isUITesting ? ["http", "https", "file"] : ["http", "https"]
        
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased(),
              allowedSchemes.contains(scheme),
              let service = service(for: webView) else {
            if let url = navigationAction.request.url {
                 NSWorkspace.shared.open(url)
            }
            return nil
        }
        // A page-driven new-window request — a click handler's `window.open` —
        // arrives as `.other` with no modifiers of WebKit's own, so the click
        // the webview saw is the only record of what the user held. Held
        // modifiers act on it exactly as on a link: ⌥ opens it right here,
        // ⌘⌥ sends it to the system browser, and ⌘⇧ opens it privately,
        // through the same execution point as every other frame; ⌘ and a bare
        // click keep the popup.
        if navigationAction.navigationType == .other,
           let forced = RoutingResolver.modifierDecision(modifiers: recentClickModifiers(in: webView)),
           forced != .openNewWindow {
            performForcedClickAction(forced, for: url, service: service, in: webView)
            return nil
        }
        // Explicit new-window requests (context-menu "Open Link in New
        // Window", target=_blank, window.open) always open a Quiper popup.
        // Link routing decides plain left-clicks in decidePolicyFor; applying
        // it here sent the same menu item to Safari or a prompt depending on
        // hidden rules. The approval carries the initial load through the
        // popup's own decidePolicyFor pass.
        guard let parentWindow = webView.window,
              let popupWebView = makePopupWebView(
                  for: service,
                  configuration: configuration,
                  parentWindow: parentWindow,
                  opener: webView
              )
        else { return nil }
        // The popup's first load is the request that opened it, not a link
        // it offered: approve it for the popup's own routing pass.
        approveInPlaceLoad(of: url, in: popupWebView)
        return popupWebView
    }

    @MainActor
    func webViewDidClose(_ webView: WKWebView) {
        // `window.close()` from JS must only ever dismiss a popup. Main-window
        // webviews are owned by the overlay and never close this way.
        if let popupWindow = webView.window, isPopupWindow(popupWindow) {
            popupWindow.close()
        }
    }

    @MainActor
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable ([URL]?) -> Void) {
        PopupUIDelegate.shared.webView(webView, runOpenPanelWith: parameters, initiatedByFrame: frame, completionHandler: completionHandler)
    }

    @MainActor
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        PopupUIDelegate.shared.webView(webView, runJavaScriptAlertPanelWithMessage: message, initiatedByFrame: frame, completionHandler: completionHandler)
    }

    @MainActor
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        PopupUIDelegate.shared.webView(webView, runJavaScriptConfirmPanelWithMessage: message, initiatedByFrame: frame, completionHandler: completionHandler)
    }

    @MainActor
    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (String?) -> Void) {
        PopupUIDelegate.shared.webView(webView, runJavaScriptTextInputPanelWithPrompt: prompt, defaultText: defaultText, initiatedByFrame: frame, completionHandler: completionHandler)
    }

    @available(macOS 12.0, *)
    @MainActor
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        PopupUIDelegate.shared.webView(webView, requestMediaCapturePermissionFor: origin, initiatedByFrame: frame, type: type, decisionHandler: decisionHandler)
    }

    @MainActor
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        let allowWithoutAppLink = WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow
        if #available(macOS 11.3, *) {
            if navigationAction.shouldPerformDownload {
                // A download supersedes the page navigation in flight; its
                // redirect chain no longer continues anything.
                endInPlaceNavigation(webView)
                decisionHandler(.download)
                return
            }
        }

        let targetFrameIsMain = navigationAction.targetFrame?.isMainFrame ?? true
        // New-window requests (targetFrame == nil) are owned by
        // createWebViewWith, which always opens a Quiper popup for explicit
        // gestures. Let them through so routing cannot divert the same
        // gesture to Safari here before the popup is created.
        if navigationAction.targetFrame == nil {
            // Held ⌘/⌥/⇧ act on the link even on this path, through the
            // same execution point as every other frame: ⌘⇧ opens it in a
            // private sub-window, ⌥ performs the explicit Open Link Here
            // action right here, and ⌘⌥ sends it to the system browser.
            // ⌘ — like no modifier at all — keeps the popup below: a
            // new-window request's popup stays WebKit's to make. Only
            // http(s) link clicks are redirected: other schemes and
            // JS-issued window.open keep the popup path.
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
               let service = service(for: webView),
               let forced = RoutingResolver.modifierDecision(modifiers: ClickModifiers(navigationAction.modifierFlags)),
               forced != .openNewWindow {
                decisionHandler(.cancel)
                performForcedClickAction(forced, for: url, service: service, in: webView)
                return
            }
            decisionHandler(allowWithoutAppLink)
            return
        }
        if targetFrameIsMain, let requestURL = navigationAction.request.url {
            beginMainFrameNavigation(webView, to: requestURL)
        }

        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let service = service(for: webView) else {
            decisionHandler(.allow)
            return
        }
        let (serviceURL, pinnedURL) = routingContext(for: webView, service: service)
        guard let serviceURL else {
            decisionHandler(.allow)
            return
        }

        // Held modifiers act on the link wherever the click goes — a
        // subframe and a main-frame destination alike — and settle through
        // one execution point, so a modifier can only ever mean one thing:
        // ⌥ performs the explicit Open Link Here action itself, exactly
        // what the context-menu item does.
        if navigationAction.navigationType == .linkActivated,
           let forced = RoutingResolver.modifierDecision(modifiers: ClickModifiers(navigationAction.modifierFlags)) {
            decisionHandler(.cancel)
            performForcedClickAction(forced, for: url, service: service, in: webView)
            return
        }

        // Only route in-place main-frame navigations. New windows
        // (targetFrame == nil) are handled above by the popup path; bare
        // subframe clicks keep their frame-local outcome.
        if !targetFrameIsMain {
            decisionHandler(.allow)
            return
        }

        // A one-shot in-place approval — a typed address or the failure
        // page's own synthetic request — lands here for its webview only.
        if consumeInPlaceApproval(for: url, in: webView) {
            beginInPlaceNavigation(webView)
            decisionHandler(allowWithoutAppLink)
            return
        }

        // A redirect continues the navigation that was already allowed to
        // stay here: it opens where that navigation was going instead of
        // being routed again. Redirects arrive as `.other` requests; that
        // type also carries script navigations and meta refreshes, so one
        // landing while this navigation is still provisional follows it
        // too — WebKit offers no way to tell them apart here. A click or
        // form submit below starts a fresh decision.
        if inPlaceNavigations.contains(ObjectIdentifier(webView)),
           navigationAction.navigationType == .other {
            decisionHandler(allowWithoutAppLink)
            return
        }
        // Any other decision starts a fresh outcome for this webview.
        endInPlaceNavigation(webView)

        let action = RoutingResolver.route(
            for: url,
            service: service,
            serviceURL: serviceURL,
            pinnedURL: pinnedURL,
            currentURL: webView.url
        )
        switch action {
        case .openHere:
            beginInPlaceNavigation(webView)
            decisionHandler(allowWithoutAppLink)
            
        case .openNewWindow:
            if let parentWindow = webView.window {
                openInPopup(url: url, service: service, configuration: webView.configuration, parentWindow: parentWindow, opener: webView)
            }
            decisionHandler(.cancel)
            
        case .openExternal:
            if isPinnedTabSurface(webView),
               RoutingResolver.holdsPinnedAddress(currentURL: webView.url, pinnedURL: pinnedURL),
               navigationAction.navigationType != .linkActivated {
                // The divert protects the tab's pinned address: while the
                // tab still holds it, it never navigates in place on its
                // own, even for form submits and redirects. The popup
                // shares the engine's store, so sessions set during auth
                // bounces survive; Safari would strand them outside
                // Quiper. A popup opened from that engine is not the
                // pinned tab, and neither is a tab an explicit instruction
                // (Open Link Here, ⌥, the prompt's Open Here) has already
                // sent elsewhere: with no pinned address left to protect,
                // the instruction's chain — a landing page's own redirect —
                // follows in place instead of leaving the tab on the stub
                // while the destination opens in a second window.
                if let parentWindow = webView.window {
                    openInPopup(url: url, service: service, configuration: webView.configuration, parentWindow: parentWindow, opener: webView)
                } else {
                    NSWorkspace.shared.open(url)
                }
                decisionHandler(.cancel)
                return
            }
            // A clicked link leaves for the system browser; a page-initiated
            // navigation (a form submit, a JS navigation) stays in place —
            // and its redirects then follow it.
            if navigationAction.navigationType == .linkActivated {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            beginInPlaceNavigation(webView)
            decisionHandler(.allow)
            
        case .openPrivate:
            openLinkPrivately(url, from: webView)
            decisionHandler(.cancel)

        case .showPrompt:
            decisionHandler(.cancel)
            presentRoutingPrompt(for: url, service: service, webView: webView) { [weak self] chosenAction, remember in
                guard let self = self else { return }
                if remember {
                    let host = url.host ?? ""
                    self.rememberDecision(for: host, action: chosenAction, service: service)
                }
                
                switch chosenAction {
                case .openHere:
                    self.openLinkHere(url, in: webView)
                case .openNewWindow:
                    if let parentWindow = webView.window {
                        self.openInPopup(url: url, service: service, configuration: webView.configuration, parentWindow: parentWindow, opener: webView)
                    }
                case .openExternal:
                    NSWorkspace.shared.open(url)
                case .showPrompt, .cancel, .openPrivate:
                    // The prompt offers no private choice; nothing to do.
                    break
                }
            }
        case .cancel:
            decisionHandler(.cancel)
        }
    }

    @MainActor
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        // Server responses — including 4xx/5xx error pages — render natively:
        // the site's own error content is almost always more useful than a
        // generic panel, and cancelling here would strand policy-interrupted
        // navigations with a misleading failure.
        if navigationResponse.canShowMIMEType {
            decisionHandler(.allow)
        } else {
             if #available(macOS 11.3, *) {
                 
                 decisionHandler(.download)
             } else {
                 
                 decisionHandler(.cancel)
             }
        }
    }

    @MainActor
    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge, completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        ServerAuthenticationCoordinator.shared.handle(
            challenge,
            serviceName: service(for: webView)?.name,
            completionHandler: completionHandler
        ) { [weak self] prompt, respond in
            guard let self else {
                respond(.cancel)
                return
            }
            self.presentAuthenticationPrompt(prompt, for: webView, completion: respond)
        }
    }

    @MainActor
    private func presentAuthenticationPrompt(_ prompt: ServerAuthenticationPrompt, for webView: WKWebView, completion: @escaping (ServerAuthenticationDecision) -> Void) {
        guard let window = webView.window else {
            completion(.cancel)
            return
        }

        let alert = NSAlert()
        if let serviceName = prompt.serviceName, !serviceName.isEmpty {
            alert.messageText = "Sign in to \(serviceName)"
        } else {
            alert.messageText = "Sign in to \(prompt.displayHost)"
        }
        var details: [String] = []
        if prompt.serviceName != nil {
            details.append(prompt.displayHost)
        }
        if prompt.isRetry {
            details.append("The previous user name or password was incorrect.")
        }
        if prompt.showsUnencryptedWarning {
            details.append("Your password will be sent unencrypted.")
        }
        alert.informativeText = details.joined(separator: "\n")

        let usernameField = NSTextField()
        usernameField.placeholderString = "User Name"
        usernameField.stringValue = prompt.suggestedUsername
        let passwordField = NSSecureTextField()
        passwordField.placeholderString = "Password"
        let rememberCheckbox = NSButton(checkboxWithTitle: "Remember this password", target: nil, action: nil)
        rememberCheckbox.font = .systemFont(ofSize: 11)
        // NSAlert doesn't size stack-based accessories reliably (overlap/clipping),
        // so lay the form out in an explicitly framed container instead.
        let formWidth: CGFloat = 300
        let fieldHeight: CGFloat = 24
        let checkboxHeight: CGFloat = 18
        let fieldSpacing: CGFloat = 8
        let checkboxSpacing: CGFloat = 10
        let formHeight = fieldHeight * 2 + checkboxHeight + fieldSpacing + checkboxSpacing
        passwordField.frame = NSRect(x: 0, y: checkboxHeight + checkboxSpacing, width: formWidth, height: fieldHeight)
        usernameField.frame = NSRect(
            x: 0,
            y: checkboxHeight + checkboxSpacing + fieldHeight + fieldSpacing,
            width: formWidth,
            height: fieldHeight
        )
        rememberCheckbox.frame = NSRect(x: 0, y: 0, width: formWidth, height: checkboxHeight)
        let formView = NSView(frame: NSRect(x: 0, y: 0, width: formWidth, height: formHeight))
        formView.addSubview(usernameField)
        formView.addSubview(passwordField)
        formView.addSubview(rememberCheckbox)
        alert.accessoryView = formView

        alert.addButton(withTitle: "Sign In")
        let cancelButton = alert.addButton(withTitle: "Cancel")
        cancelButton.keyEquivalent = "\u{1b}" // Escape key
        let signInButton = alert.buttons[0]
        signInButton.isEnabled = !usernameField.stringValue.isEmpty && !passwordField.stringValue.isEmpty

        var observation: NSObjectProtocol?
        observation = NotificationCenter.default.addObserver(
            forName: NSControl.textDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            signInButton.isEnabled = !usernameField.stringValue.isEmpty && !passwordField.stringValue.isEmpty
        }

        alert.window.initialFirstResponder = prompt.suggestedUsername.isEmpty ? usernameField : passwordField
        alert.beginSheetModal(for: window) { response in
            if let observation {
                NotificationCenter.default.removeObserver(observation)
            }
            guard response == .alertFirstButtonReturn else {
                completion(.cancel)
                return
            }
            completion(.signIn(
                username: usernameField.stringValue,
                password: passwordField.stringValue,
                remember: rememberCheckbox.state == .on
            ))
        }
    }

    @available(macOS 11.3, *)
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        // The navigation ended as a download: no commit or failure callback
        // follows it, so this is the only place its in-place state ends.
        endInPlaceNavigation(webView)
        startTracking(download, in: webView)
    }

    @available(macOS 11.3, *)
    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        // The navigation ended as a download: nothing is left to follow.
        endInPlaceNavigation(webView)
        startTracking(download, in: webView)
    }

    /// WebKit creates context-menu downloads — its native "Download Linked
    /// File" and "Download Image" — outside any navigation and reports them
    /// only through this private navigation-delegate callback. A delegate that
    /// doesn't implement it never receives the download, so no destination is
    /// ever decided and the menu item silently does nothing. Handing the
    /// download to the same tracking as every other download routes it
    /// through the one destination gate; WebKit's own MiniBrowser wires it
    /// identically. If a future WebKit drops the callback the item degrades
    /// back to inert, never to a broken menu.
    @objc func _webView(_ webView: WKWebView, contextMenuDidCreateDownload download: WKDownload) {
        startTracking(download, in: webView)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The process died mid-navigation; nothing is left to follow.
        endInPlaceNavigation(webView)
        let token = ObjectIdentifier(webView)
        var retryState = processTerminationRetryStates[token] ?? WebProcessTerminationRetryState()
        if retryState.shouldRetry() {
            processTerminationRetryStates[token] = retryState
            // The shared refresh recovers a page with no address of its
            // own from its session's address. When nothing is known at
            // all, the retry must surface the crash instead of ending in
            // a silent no-op that would leave the tab dead, unexplained,
            // with its retry spent.
            switch refreshPlan(for: webView) {
            case .loadSessionAddress, .reloadDocument:
                reload(webView)
            case .nothing:
                showLoadError(
                    WebLoadError(kind: .contentProcessTerminated),
                    for: webView
                )
            }
        } else {
            showLoadError(
                WebLoadError(kind: .contentProcessTerminated, url: webView.url ?? activeRequestURLsByWebView[token]),
                for: webView
            )
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        // We handle loading state via KVO and delegates, so mostly nothing needed here
        // Except explicit reset calls if needed
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // The page committed: the navigation's redirect chain is over.
        endInPlaceNavigation(webView)
        // A different navigation committed: a failure document still in
        // flight will never finish, so stop pinning it.
        let token = ObjectIdentifier(webView)
        if failureDocumentNavigationByWebView[token] !== navigation {
            failureDocumentNavigationByWebView.removeValue(forKey: token)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let token = ObjectIdentifier(webView)
        // The failure document is Quiper's own page, not proof that the
        // service loaded: it must not reset the crash-retry budget.
        if failureDocumentNavigationByWebView[token] === navigation {
            failureDocumentNavigationByWebView.removeValue(forKey: token)
        } else {
            processTerminationRetryStates[token]?.reset()
        }
        recordAddress(webView.url, for: webView)
        // Loads re-run the creation-time stylesheet, so re-apply whatever is
        // current (covers lazy tabs and post-edit navigations).
        applyCurrentCustomCSS(to: webView)
        // A restored popup's load committed: a usable live address takes
        // over from the saved one in snapshots and dedup. Only an
        // http(s)-normalizable commit retires it — an about:blank or
        // otherwise unusable commit leaves the popup without an address,
        // and the saved URL is then its only identity.
        let committedURL = webView.url.flatMap { Self.normalizedPopupURLString($0.absoluteString) }
        if committedURL != nil {
            popupPendingURLByToken.removeValue(forKey: token)
        }
        
        if let continuation = navigationContinuations.removeValue(forKey: token) {
            continuation.resume()
        }
        
        delegate?.webViewDidFinishNavigation(webView)
        
        if initialLoadAwaitingFocus.contains(token) {
            initialLoadAwaitingFocus.remove(token)
            delegate?.webViewDidFinishNavigation(webView) 
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        // The pending URL survives until the error page for it commits:
        // until then no live URL exists to take over (didFinish's rule).
        // Clearing it here would leave the popup permanently URL-less, and
        // every later snapshot — and with it the focus descriptor — would
        // write nil for a popup that is still alive.
        endInPlaceNavigation(webView)
        handleNavigationFailure(error, for: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        endInPlaceNavigation(webView)
        handleNavigationFailure(error, for: webView)
    }
    
    // MARK: WKDownloadDelegate
    
    @available(macOS 11.3, *)
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let active = activeDownloads[ObjectIdentifier(download)]
        DownloadDestination.resolve(
            service: active?.serviceID.flatMap { serviceID in services.first(where: { $0.id == serviceID }) },
            suggestedFilename: suggestedFilename,
            responseURL: response.url,
            window: active?.webView?.window
        ) { resolved in
            if let resolved {
                if resolved.replacesExisting {
                    NSLog("[Quiper][WKDownload] Saving to %@ via staged file %@", resolved.destination.path, resolved.stagingFile.path)
                } else {
                    NSLog("[Quiper][WKDownload] Saving to %@", resolved.destination.path)
                }
                active?.resolvedDestination = resolved
            }
            // WebKit only accepts a destination that does not exist yet, so an
            // occupied destination is written through its staged file and
            // swapped into place once the download lands.
            completionHandler(resolved?.stagingFile)
        }
    }

    @available(macOS 11.3, *)
    func downloadDidFinish(_ download: WKDownload) {
        let identifier = ObjectIdentifier(download)
        if let active = activeDownloads[identifier], let resolved = active.resolvedDestination {
            DownloadDestination.finishReplacement(resolved, window: active.webView?.window)
        }
        activeDownloads.removeValue(forKey: identifier)
    }

    @available(macOS 11.3, *)
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        NSLog("[Quiper][WKDownload] Failed: %@", error.localizedDescription)
        if let active = activeDownloads[ObjectIdentifier(download)], let resolved = active.resolvedDestination {
            DownloadDestination.abandonReplacement(resolved)
        }
        activeDownloads.removeValue(forKey: ObjectIdentifier(download))
    }

    /// Remembers where a download came from until it finishes, so its
    /// destination can be decided against the engine that started it.
    @available(macOS 11.3, *)
    private func startTracking(_ download: WKDownload, in webView: WKWebView) {
        download.delegate = self
        activeDownloads[ObjectIdentifier(download)] = ActiveDownload(
            download: download,
            serviceID: service(for: webView)?.id,
            webView: webView
        )
    }

    /// A quit ends in-flight downloads without WebKit reporting an outcome,
    /// which would strand their staged files. Releasing them here keeps every
    /// replaced file and drops the stand-in, exactly as a failed download
    /// would — only the staged files this instance owns are touched, so a
    /// second running Quiper keeps its live downloads intact. Engine storage
    /// may already be unmounted by the time this runs, leaving its stand-in
    /// behind the locked volume; the replaced file is safe either way.
    @objc private func applicationWillTerminateNotification(_ notification: Notification) {
        for active in activeDownloads.values {
            guard let resolved = active.resolvedDestination else { continue }
            DownloadDestination.abandonReplacement(resolved)
        }
    }

    @objc private func webDataClearedNotification(_ notification: Notification) {
        guard let serviceID = notification.object as? UUID else { return }
        handleWebDataCleared(for: serviceID)
    }

    /// Drops the engine's persisted popups so the clear-triggered unlock
    /// cannot resurrect pre-clear popup URLs over fresh sessions.
    private func stripSecurePopups(for serviceID: UUID) {
        guard EncryptedVolumeManager.shared.isUnlocked(for: serviceID) else { return }
        let stateURL = EncryptedVolumeManager.shared.tabStateURL(for: serviceID)
        guard let data = try? Data(contentsOf: stateURL),
              var secureState = try? JSONDecoder().decode(SecureTabState.self, from: data),
              secureState.popups != nil else { return }
        secureState.popups = nil
        if let updated = try? JSONEncoder().encode(secureState) {
            try? updated.write(to: stateURL, options: .atomic)
        }
    }

    /// Commit-only: the web-data reset flow warns through TabCloseGate
    /// before clearing the store and posting `.webDataCleared`.
    private func handleWebDataCleared(for serviceID: UUID) {
        NSLog("[WebViewManager] Handling web data cleared for service: %@", serviceID.uuidString)
        
        // 1. Find all active session indices for this service ID
        guard let sessionMap = webviewsByID[serviceID] else { return }
        let sessionIndices = Array(sessionMap.keys)

        // 2. Tear down the old webviews (and their session-owned popups)
        closePopups(forServiceID: serviceID)
        stripSecurePopups(for: serviceID)
        sessionMap.values.forEach { tearDownWebView($0) }
        webviewsByID[serviceID] = [:]
        wrappersByID[serviceID] = [:]
        
        // 3. Recreate them cleanly
        guard let service = services.first(where: { $0.id == serviceID }) else { return }
        for index in sessionIndices {
            _ = getOrCreateWebView(for: service, sessionIndex: index, dragArea: self.dragArea)
        }
        
        // 4. Update the delegate so it sets up layout correctly
        self.delegate?.engineDidUnlock(serviceID: serviceID)
    }
}

private final class InputStateScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var manager: WebViewManager?

    init(manager: WebViewManager) {
        self.manager = manager
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let mgr = manager
        Task { @MainActor in
            switch message.name {
            case "quiperInputState":
                mgr?.didReceiveInputStateMessage(message)
            case "quiperInputTrackerReady":
                mgr?.didReceiveInputTrackerReadyMessage(message)
            default:
                break
            }
        }
    }
}

/// Delivers the context-menu recorder's link posting to the manager.
/// Deliberately non-isolated like `InputStateScriptMessageHandler`: WebKit
/// calls back from its own context, so the handler hops to the main actor.
private final class ContextLinkScriptMessageHandler: NSObject, WKScriptMessageHandler {
    private weak var manager: WebViewManager?

    init(manager: WebViewManager) {
        self.manager = manager
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == WebScripts.contextLinkHandlerName else { return }
        let mgr = manager
        Task { @MainActor in
            mgr?.didReceiveContextLinkMessage(message)
        }
    }
}

// MARK: - Webview context menu
//
// WebKit exposes no delegate API for its context menu on macOS, but the
// native menu passes through `NSView.willOpenMenu`, where
// `ContextMenuWebView` replaces the default Open-Link items with ours and
// inserts Suggest Selector on top. The manager resolves the href and
// performs the navigation, so explicit link choices always load exactly
// where chosen, bypassing link routing. Resolution prefers the posting the
// context-menu recorder made inside the frame that received the right-click
// — the only document that can see anchors inside a subframe — and falls
// back to point math in the main frame. When the menu opens it also asks
// which item a click would perform under each held-modifier combination,
// so that item is rendered bold and follows the modifiers while the menu
// is open; that prediction runs through the same sources without
// consuming the posting, which the chosen action still needs.

/// One context-menu link posting: the anchor href resolved inside the frame
/// that received a right-click, with the anchor facts a plain click's
/// destination depends on, identified by the webview it came from and the
/// moment native received it.
struct ContextLinkRecording {
    /// Binds a posting to its menu. Posting and menu open are milliseconds
    /// apart, so one second is orders of magnitude above normal delivery;
    /// the bound exists so an earlier menu's posting can only answer a later
    /// one when this menu's own posting never arrives and the earlier one
    /// landed inside this window.
    static let menuDeliveryAllowance: TimeInterval = 1

    let href: String
    /// The anchor's `target` attribute as the page wrote it: empty, `_self`,
    /// `_blank`, and friends decide whether a click stays, routes, or opens
    /// a new window.
    let target: String
    /// Whether the anchor carries `download`, which turns the click into a
    /// download before routing ever runs.
    let isDownload: Bool
    /// Whether the posting came from the main frame; the menu replaces the
    /// native menu of whatever frame was right-clicked.
    let isMainFrame: Bool
    /// Whether the posting frame's parent is the main frame (true for the
    /// main frame itself, which has no parent), deciding where
    /// `target="_parent"` lands.
    let parentFrameIsMainFrame: Bool
    let webViewIdentifier: ObjectIdentifier
    let receivedAt: Date

    /// Whether this posting answers the menu that opened at `openedAt` on
    /// `webView`: same webview, and received within the delivery allowance
    /// before the menu opened or any time after it (delivery can trail the
    /// menu). A posting outside that window is from an earlier right-click
    /// and must fall back to point resolution rather than open a stale link.
    func answers(menuOpenedAt openedAt: Date, on webView: WKWebView) -> Bool {
        webViewIdentifier == ObjectIdentifier(webView)
            && receivedAt >= openedAt.addingTimeInterval(-Self.menuDeliveryAllowance)
    }
}

/// The link a context menu was opened for, with the anchor and frame facts
/// a plain click's outcome depends on.
struct ContextLink {
    let url: URL
    let target: String
    let isDownload: Bool
    let isMainFrame: Bool
    let parentFrameIsMainFrame: Bool
}

/// One in-flight "what would a click do" request for an open link menu:
/// the per-modifier emphasis waits here until the link resolves, against
/// the menu that requested it (`menuOpenedAt`) and the webview it was
/// opened on.
@MainActor
private final class PlainClickPrediction {
    let menuOpenedAt: Date
    let point: NSPoint
    let webViewToken: ObjectIdentifier
    weak var webView: WKWebView?
    let completion: @MainActor @Sendable (PlainClickEmphasis?) -> Void

    init(
        menuOpenedAt: Date,
        point: NSPoint,
        webView: WKWebView,
        completion: @escaping @MainActor @Sendable (PlainClickEmphasis?) -> Void
    ) {
        self.menuOpenedAt = menuOpenedAt
        self.point = point
        self.webViewToken = ObjectIdentifier(webView)
        self.webView = webView
        self.completion = completion
    }
}

@MainActor
extension WebViewManager {
    /// Accepts the anchor the context-menu recorder posted from whichever
    /// frame received the right-click. Every right-click posts at most one
    /// posting — empty href when it hit no link. A posting native cannot
    /// attribute to a webview clears the slot instead of being dropped, so
    /// resolution falls back rather than risk an earlier menu's link.
    func didReceiveContextLinkMessage(_ message: WKScriptMessage) {
        guard message.name == WebScripts.contextLinkHandlerName else { return }
        guard let payload = message.body as? [String: Any],
              let webView = message.webView else {
            pendingContextLinkRecording = nil
            return
        }
        let frame = message.frameInfo
        recordContextLinkPosting(
            href: payload["href"] as? String ?? "",
            target: payload["target"] as? String ?? "",
            isDownload: payload["download"] as? Bool ?? false,
            isMainFrame: frame.isMainFrame,
            parentFrameIsMainFrame: payload["parentIsMainFrame"] as? Bool ?? true,
            webView: webView
        )
    }

    /// Records one recorder posting and offers it to the open menu's
    /// plain-click prediction. The prediction accepts it only when it answers
    /// that prediction's own webview and menu — checked against the
    /// prediction's webview, never against the posting's own, which was just
    /// built from it and so always matches itself. A posting for another
    /// webview still takes the shared slot: every reader gates on the webview
    /// it expects.
    func recordContextLinkPosting(
        href: String,
        target: String,
        isDownload: Bool,
        isMainFrame: Bool,
        parentFrameIsMainFrame: Bool,
        webView: WKWebView
    ) {
        let recording = ContextLinkRecording(
            href: href,
            target: target,
            isDownload: isDownload,
            isMainFrame: isMainFrame,
            parentFrameIsMainFrame: parentFrameIsMainFrame,
            webViewIdentifier: ObjectIdentifier(webView),
            receivedAt: Date()
        )
        pendingContextLinkRecording = recording
        if let prediction = pendingPlainClickPrediction,
           let predictionWebView = prediction.webView,
           let link = Self.recordedContextLink(recording: recording, menuOpenedAt: prediction.menuOpenedAt, for: predictionWebView) {
            pendingPlainClickPrediction = nil
            completePlainClickPrediction(with: link, on: predictionWebView, completion: prediction.completion)
        }
    }
}

@MainActor
extension WebViewManager: WebViewContextMenuDelegate {
    func webView(_ webView: WKWebView, didRequestPageSelectorSuggestAt point: NSPoint) {
        delegate?.webViewDidRequestSelectorSuggest(webView, at: point)
    }

    func webViewWillOpenContextMenu(_ webView: WKWebView) {
        // The next menu supersedes any prediction still waiting for the
        // previous one; the view's generation guard would drop its answer.
        pendingPlainClickPrediction = nil
        contextMenuOpenedAt = Date()
    }

    func webViewDidCloseContextMenu(_ webView: WKWebView) {
        // AppKit restores the interrupted window when the menu closes; when
        // that restore is left undone the overlay sits dim behind a menu
        // window no longer on screen. The gate re-keys the interrupted
        // window itself — and only when no live window of ours holds key
        // status, so restore-driven cases are untouched.
        KeyFocusGate.shared.reassertKeyAfterContextMenu()
    }

    func webViewAllowsPageSelectorSuggest(_ webView: WKWebView) -> Bool {
        guard findServiceAndSession(for: webView) != nil else { return false }
        return !isPrivateWebView(webView)
    }

    /// Predicts which menu item a click on the link at `point` performs for
    /// every held-modifier combination, so the menu can render that item
    /// bold and move the bold as modifiers change. Nothing is committed
    /// immediately: this request runs in the same turn that stamped
    /// `contextMenuOpenedAt`, so any recording already in the slot predates
    /// this menu and may be an earlier right-click's leftover — while this
    /// menu's own posting can still be in flight. Committing to the slot
    /// would bold the previous link for the menu's whole lifetime. The
    /// answer instead arrives when this menu's posting lands during the
    /// grace window, or from the window itself — where the newest posting
    /// supersedes an older one, and only a slot holding no posting that
    /// answers this menu falls through to point resolution in the main
    /// frame. The posting is only read: the chosen action still consumes it
    /// through `resolveLinkURL`.
    func webView(_ webView: WKWebView, resolvePlainClickActionAt point: NSPoint, completion: @escaping @MainActor @Sendable (PlainClickEmphasis?) -> Void) {
        let prediction = PlainClickPrediction(
            menuOpenedAt: contextMenuOpenedAt ?? Date(),
            point: point,
            webView: webView,
            completion: completion
        )
        pendingPlainClickPrediction = prediction
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.contextLinkDeliveryGrace) { [weak self] in
            guard let self, self.pendingPlainClickPrediction === prediction else { return }
            self.resolvePendingPlainClickPrediction()
        }
    }

    /// How long the plain-click prediction waits for the recorder's posting
    /// before resolving: an in-flight posting arrives within it and answers,
    /// a posting already waiting in the slot answers when it expires — the
    /// same `answers` allowance link actions live with — and a slot that
    /// answers no posting for this menu falls through to point resolution.
    /// Delivery is typically single-digit milliseconds; 50ms stays under
    /// the threshold where an emphasis appearing would be noticed.
    static let contextLinkDeliveryGrace: TimeInterval = 0.05

    /// Resolves the pending prediction once the grace window passes: the
    /// posting wins — one that landed during the window, or one already
    /// waiting in the slot — otherwise the main-frame point fallback, the
    /// same two sources link actions use.
    private func resolvePendingPlainClickPrediction() {
        guard let prediction = pendingPlainClickPrediction else { return }
        pendingPlainClickPrediction = nil
        guard let webView = prediction.webView else {
            prediction.completion(nil)
            return
        }
        if let link = Self.recordedContextLink(recording: pendingContextLinkRecording, menuOpenedAt: prediction.menuOpenedAt, for: webView) {
            completePlainClickPrediction(with: link, on: webView, completion: prediction.completion)
            return
        }
        let completion = prediction.completion
        let zoom = webView.pageZoom > 0 ? webView.pageZoom : 1
        let client = NSPoint(x: prediction.point.x / zoom, y: (webView.bounds.height - prediction.point.y) / zoom)
        webView.evaluateJavaScript(WebScripts.makeLinkContextScript(x: client.x, y: client.y)) { [weak self] result, _ in
            guard let self else { return }
            self.completePlainClickPrediction(with: Self.contextLink(fromPointEvaluation: result), on: webView, completion: completion)
        }
    }

    /// Runs the prediction for a resolved link: routing decides each
    /// combination's main-frame destination exactly as `decidePolicyFor`
    /// will for the click itself, and the anchor's target and frame pick the
    /// matching menu item. All four combinations resolve now so the open
    /// menu can move its bold the moment modifiers change, without
    /// resolving the link again.
    private func completePlainClickPrediction(with link: ContextLink?, on webView: WKWebView, completion: @escaping @MainActor @Sendable (PlainClickEmphasis?) -> Void) {
        guard let link, let service = service(for: webView) else {
            completion(nil)
            return
        }
        let (serviceURL, pinnedURL) = routingContext(for: webView, service: service)
        guard let serviceURL else {
            completion(nil)
            return
        }
        let currentURL = webView.url
        func emphasis(_ modifiers: ClickModifiers) -> ContextMenuLinkAction? {
            ContextMenuLinkAction.predictedByClick(
                target: link.target,
                isDownload: link.isDownload,
                isMainFrame: link.isMainFrame,
                parentFrameIsMainFrame: link.parentFrameIsMainFrame,
                routingDecision: RoutingResolver.route(
                    for: link.url,
                    service: service,
                    serviceURL: serviceURL,
                    pinnedURL: pinnedURL,
                    currentURL: currentURL,
                    modifiers: modifiers
                ),
                modifiers: modifiers
            )
        }
        completion(PlainClickEmphasis(
            bare: emphasis(.none),
            command: emphasis(ClickModifiers(commandPressed: true)),
            commandShift: emphasis(ClickModifiers(commandPressed: true, shiftPressed: true)),
            commandOption: emphasis(ClickModifiers(commandPressed: true, optionPressed: true)),
            option: emphasis(ClickModifiers(optionPressed: true))
        ))
    }

    func webView(_ webView: WKWebView, didRequestLinkAction action: ContextMenuLinkAction, at point: NSPoint) {
        resolveLinkURL(in: webView, at: point) { [weak self] url in
            guard let self, let url else { return }
            switch action {
            case .openHere:
                self.openLinkHere(url, in: webView)
            case .openNewWindow:
                self.openLinkInNewWindow(url, from: webView)
            case .openSystemBrowser:
                NSWorkspace.shared.open(url)
            case .openPrivate:
                self.openLinkPrivately(url, from: webView)
            }
        }
    }

    /// Single gate for explicit "Open Link in New Window": a Quiper popup
    /// owned by the source tab. Explicit menu choices bypass link routing.
    func openLinkInNewWindow(_ url: URL, from opener: WKWebView) {
        guard let service = service(for: opener),
              let parentWindow = opener.window else { return }
        openInPopup(url: url, service: service, configuration: opener.configuration, parentWindow: parentWindow, opener: opener)
    }

    /// The modifiers of the click that a new-window request answers, read
    /// from the webview that saw it. Any other webview has no click record.
    private func recentClickModifiers(in webView: WKWebView) -> ClickModifiers {
        (webView as? ContextMenuWebView)?.recentClickModifiers ?? .none
    }

    /// Performs what a held ⌘/⌥/⇧ forces on a link click — the single
    /// execution point shared by every frame path, so a modifier can only
    /// ever mean one thing. ⌥ performs the explicit Open Link Here action
    /// itself, exactly what its context-menu item does. The caller has
    /// already dropped the click's own navigation: a link click cancelled in
    /// `decidePolicyFor`, or a page-driven new-window request answered with
    /// no popup.
    private func performForcedClickAction(_ action: RoutingResolver.Decision, for url: URL, service: Service, in webView: WKWebView) {
        switch action {
        case .openHere:
            openLinkHere(url, in: webView)
        case .openNewWindow:
            if let parentWindow = webView.window {
                openInPopup(url: url, service: service, configuration: webView.configuration, parentWindow: parentWindow, opener: webView)
            }
        case .openExternal:
            NSWorkspace.shared.open(url)
        case .openPrivate:
            openLinkPrivately(url, from: webView)
        case .showPrompt, .cancel:
            // Click modifiers never force these.
            break
        }
    }

    /// Single gate for "Open Private" — the context-menu item and
    /// ⌘⇧-clicks alike: a webview that already is private loads the link
    /// in place, anything else asks the delegate to open a private
    /// sub-window, so both entry points open exactly the same way.
    private func openLinkPrivately(_ url: URL, from webView: WKWebView) {
        if isPrivateWebView(webView) {
            loadExplicitUserURL(url, in: webView)
        } else {
            delegate?.webView(webView, didRequestPrivateLinkOpen: url)
        }
    }

    /// Resolves the link chosen from the context menu. Prefers the href the
    /// recorder posted from the frame that received the right-click — the
    /// only path that sees anchors inside a subframe — when that posting
    /// belongs to this menu; otherwise falls back to resolving at the view
    /// point in the main frame, preferring the recorder's fresh contextmenu
    /// point. Nil when neither path yields an http(s) link. A posting is
    /// consumed either way: one posting resolves at most one menu action.
    private func resolveLinkURL(in webView: WKWebView, at viewPoint: NSPoint, completion: @escaping @MainActor @Sendable (URL?) -> Void) {
        let recording = pendingContextLinkRecording
        pendingContextLinkRecording = nil
        if let url = Self.recordedContextLinkURL(
            recording: recording,
            menuOpenedAt: contextMenuOpenedAt,
            for: webView
        ) {
            completion(url)
            return
        }
        let zoom = webView.pageZoom > 0 ? webView.pageZoom : 1
        let client = NSPoint(x: viewPoint.x / zoom, y: (webView.bounds.height - viewPoint.y) / zoom)
        webView.evaluateJavaScript(WebScripts.makeLinkContextScript(x: client.x, y: client.y)) { result, _ in
            completion(Self.contextLink(fromPointEvaluation: result)?.url)
        }
    }

    /// The recorded half of `resolveLinkURL` and of the plain-click
    /// prediction: the link when `recording` answers the menu open since
    /// `openedAt` on `webView`. Nil — each falls back to point resolution —
    /// with no recording, no recorded menu, another webview's posting, a
    /// posting from before the allowance window, or a non-http(s) href.
    static func recordedContextLink(
        recording: ContextLinkRecording?,
        menuOpenedAt: Date?,
        for webView: WKWebView
    ) -> ContextLink? {
        guard let recording, let openedAt = menuOpenedAt,
              recording.answers(menuOpenedAt: openedAt, on: webView),
              let url = validatedLinkURL(from: recording.href)
        else { return nil }
        return ContextLink(
            url: url,
            target: recording.target,
            isDownload: recording.isDownload,
            isMainFrame: recording.isMainFrame,
            parentFrameIsMainFrame: recording.parentFrameIsMainFrame
        )
    }

    /// The URL half of `recordedContextLink`, kept for the action path's
    /// callers that only need where to navigate.
    static func recordedContextLinkURL(
        recording: ContextLinkRecording?,
        menuOpenedAt: Date?,
        for webView: WKWebView
    ) -> URL? {
        recordedContextLink(recording: recording, menuOpenedAt: menuOpenedAt, for: webView)?.url
    }

    /// The point-fallback half: the link the script found at the menu point.
    /// The script runs in the main frame, so whatever it finds sits in the
    /// main frame, whose parent question answers true. Nil when the point
    /// hit no http(s) link.
    static func contextLink(fromPointEvaluation result: Any?) -> ContextLink? {
        guard let payload = result as? [String: Any],
              let url = validatedLinkURL(from: payload["href"] as? String ?? "") else { return nil }
        return ContextLink(
            url: url,
            target: payload["target"] as? String ?? "",
            isDownload: payload["download"] as? Bool ?? false,
            isMainFrame: true,
            parentFrameIsMainFrame: true
        )
    }

    /// Single validation for link actions: only http(s) hrefs qualify.
    private static func validatedLinkURL(from href: String) -> URL? {
        guard !href.isEmpty,
              let url = URL(string: href),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else { return nil }
        return url
    }
}
