import Foundation
import UIKit
import WebKit

@MainActor
final class WebSessionCoordinator: NSObject {
    private weak var webView: WKWebView?
    private var service: Service
    private let sessionIndex: Int
    private var notificationBridge: WebNotificationBridge?
    /// One-shot approvals for in-place loads, keyed by the canonical address
    /// the policy decision reports (see `InPlaceApproval`). A routing
    /// prompt's Open Here and an explicit new-window load each record one
    /// for the request they start.
    private var approvedInPlaceAddresses = Set<String>()
    /// Whether the webview's in-flight main-frame navigation was allowed to
    /// stay where it is, so a request that continues it — a redirect, which
    /// arrives as a `.other` request — is followed instead of being routed
    /// again. `.other` is also the type script navigations and meta
    /// refreshes carry, so one arriving while the navigation is still
    /// provisional follows it too; WebKit offers no way to tell them apart
    /// at this decision point. Mirrors macOS `WebViewManager.inPlaceNavigations`.
    private var inPlaceNavigationInFlight = false
    /// Whether the document on screen has committed. Some WebKit versions
    /// report a navigation's URL as soon as it starts, so `webView.url`
    /// alone cannot prove a document exists.
    private(set) var isDocumentCommitted = false
    private(set) var keyboardSuppressed = false
    private var activeDownloads: [ObjectIdentifier: WKDownload] = [:]

    var onInputState: (([String: Any]) -> Void)?
    var onTitle: ((String) -> Void)?
    var onLoading: ((Bool) -> Void)?
    var onURL: ((URL) -> Void)?
    var onNavigationState: ((_ canGoBack: Bool, _ canGoForward: Bool) -> Void)?
    var onRememberRoutingDecision: ((_ host: String, _ action: RoutingAction) -> Void)?
    var onDidFinish: (() -> Void)?
    var onDidFail: ((Error) -> Void)?
    var onMainFrameNavigationBegan: ((URL) -> Void)?
    var onLoadFailure: ((Error) -> Void)?
    var onWebContentProcessTerminated: (() -> Void)?

    init(webView: WKWebView, service: Service, sessionIndex: Int) {
        self.webView = webView
        self.service = service
        self.sessionIndex = sessionIndex
        super.init()

        let bridge = WebNotificationBridge(
            webView: webView,
            serviceID: service.id,
            serviceName: service.name,
            sessionIndex: sessionIndex,
            redactsContent: service.isEncrypted,
            iconProvider: { [weak self] in
                self?.service.iconBase64.flatMap { Data(base64Encoded: $0) }
            }
        )
        self.notificationBridge = bridge

        let userContentController = webView.configuration.userContentController
        userContentController.addUserScript(WebScripts.makeValueSetterInterceptorScript())
        userContentController.addUserScript(WebScripts.makeInputStateTrackerScript(
            selector: Self.resolvedFocusSelector(for: service),
            initiallyActive: true
        ))
        userContentController.add(self, name: "quiperInputState")

        let cssToInject = Self.resolvedCustomCSS(for: service)
        if !cssToInject.isEmpty {
            userContentController.addUserScript(
                WKUserScript(source: WebScripts.makeCustomCSSInjectionScript(css: cssToInject), injectionTime: .atDocumentStart, forMainFrameOnly: false)
            )
        }
    }

    /// Mirrors the macOS `customCSS(for:)` resolution: a synced template uses the
    /// bundled default, otherwise the engine's own stored CSS.
    private static func resolvedCustomCSS(for service: Service) -> String {
        ActionScripts.resolvedCustomCSS(for: service)
    }

    /// Mirrors the macOS `promptInputSelector(for:)` resolution: a synced
    /// template uses the bundled default, otherwise the engine's own selector.
    private static func resolvedFocusSelector(for service: Service) -> String {
        ActionScripts.resolvedPromptInputSelector(for: service)
    }

    func installInputTracker() {}

    func invalidate() {
        notificationBridge?.invalidate()
        notificationBridge = nil
        endInPlaceNavigation()
        guard let webView else { return }
        let userContentController = webView.configuration.userContentController
        userContentController.removeScriptMessageHandler(forName: "quiperInputState")
        userContentController.removeAllUserScripts()
        activeDownloads.values.forEach { $0.cancel { _ in } }
        activeDownloads.removeAll()
        self.webView = nil
        onInputState = nil
        onTitle = nil
        onLoading = nil
        onURL = nil
        onNavigationState = nil
        onRememberRoutingDecision = nil
        onDidFinish = nil
        onDidFail = nil
        onMainFrameNavigationBegan = nil
        onLoadFailure = nil
        onWebContentProcessTerminated = nil
        service.url = ""
        service.focus_selector = ""
        service.actionScripts = [:]
        service.customCSS = nil
        service.routingRules = []
        service.iconBase64 = nil
    }

    func setKeyboardSuppressed(_ suppressed: Bool) {
        keyboardSuppressed = suppressed
        guard suppressed, let webView else { return }
        webView.endEditing(true)
        webView.resignFirstResponder()
        webView.evaluateJavaScript(
            "document.activeElement?.blur?.();",
            completionHandler: nil
        )
    }

    /// Applies engine settings to an already-live session. Routing and prompt
    /// behavior take effect immediately; changes to document-start/end scripts
    /// reload the page so the new selector and stylesheet are actually installed.
    func updateService(_ updatedService: Service) {
        let oldService = service
        service = updatedService
        notificationBridge?.updateServiceName(updatedService.name)
        notificationBridge?.updateContentRedaction(updatedService.isEncrypted)

        let scriptsChanged = Self.resolvedFocusSelector(for: oldService) != Self.resolvedFocusSelector(for: updatedService)
            || Self.resolvedCustomCSS(for: oldService) != Self.resolvedCustomCSS(for: updatedService)
        guard scriptsChanged, let webView else { return }

        let userContentController = webView.configuration.userContentController
        userContentController.removeAllUserScripts()
        notificationBridge?.reinstall()
        userContentController.addUserScript(WebScripts.makeValueSetterInterceptorScript())
        userContentController.addUserScript(WebScripts.makeInputStateTrackerScript(
            selector: Self.resolvedFocusSelector(for: updatedService),
            initiallyActive: true
        ))
        let cssToInject = Self.resolvedCustomCSS(for: updatedService)
        if !cssToInject.isEmpty {
            userContentController.addUserScript(
                WKUserScript(
                    source: WebScripts.makeCustomCSSInjectionScript(css: cssToInject),
                    injectionTime: .atDocumentStart,
                    forMainFrameOnly: false
                )
            )
        }
        // The wipe above also strips the injected ad-blocking userscripts;
        // restore them so the reload keeps its ad layer.
        ContentBlockerManager.shared.reinstallInjectedScripts(on: userContentController)
        webView.reload()
    }

    // MARK: - JS injection

    func focusInput(restoring state: TabInputState?) {
        let selector = Self.resolvedFocusSelector(for: service)
        guard !keyboardSuppressed, let webView, !selector.isEmpty else { return }
        let shouldRestore = service.preservePrompt
        let inputState = shouldRestore ? state : nil
        let jsString = WebScripts.makeFocusInputScript(
            selector: selector,
            hasSaved: inputState != nil,
            text: inputState?.text ?? "",
            start: inputState?.start ?? 0,
            end: inputState?.end ?? 0
        )
        webView.evaluateJavaScript(jsString, completionHandler: nil)
    }

    func injectAndSubmit(_ text: String) {
        let selector = Self.resolvedFocusSelector(for: service)
        guard let webView, !selector.isEmpty else { return }
        let jsString = WebScripts.makeInjectAndSubmitScript(
            selector: selector,
            text: text
        )
        webView.evaluateJavaScript(jsString, completionHandler: nil)
    }

    // MARK: - Link routing

    private var allowWithoutAppLink: WKNavigationActionPolicy {
        WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow
    }

    private func openExternally(_ url: URL) {
        UIApplication.shared.open(url)
    }

    /// Single gate for an explicit user instruction to show `url` — the
    /// location bar, the routing prompt's Open Here, and any future trigger
    /// alike. Link routing rules and (in pinned engines) the pinned address
    /// are bypassed; the navigation's redirects then follow it. Mirrors macOS
    /// `WebViewManager.loadExplicitUserURL`.
    func loadExplicitUserURL(_ url: URL, in webView: WKWebView) {
        approveInPlaceLoad(of: url)
        // A fresh load supersedes whatever navigation was in flight; its
        // redirect chain no longer continues anything.
        endInPlaceNavigation()
        webView.load(URLRequest(url: url))
    }

    /// Records a one-shot in-place approval for `url`, shared with macOS
    /// `WebViewManager`: the next main-frame decision for the address
    /// WebKit reports for this load stays here.
    private func approveInPlaceLoad(of url: URL) {
        guard InPlaceApproval.supports(url) else { return }
        approvedInPlaceAddresses.insert(InPlaceApproval.key(for: url))
    }

    /// Consumes the approval for `url`'s canonical address, if one is
    /// pending. One-shot: the decision it was armed for is the one it
    /// allows.
    private func consumeInPlaceApproval(for url: URL) -> Bool {
        approvedInPlaceAddresses.remove(InPlaceApproval.key(for: url)) != nil
    }

    /// Arms the in-place navigation rule: the main-frame navigation at hand
    /// is allowed to stay here, so its redirects follow it.
    private func beginInPlaceNavigation() {
        inPlaceNavigationInFlight = true
    }

    /// Disarms the in-place navigation rule: the next main-frame request
    /// either starts a fresh decision or never comes.
    private func endInPlaceNavigation() {
        inPlaceNavigationInFlight = false
    }

    private func presentRoutingPrompt(for url: URL, webView: WKWebView) {
        let alert = UIAlertController(
            title: "Security & Routing",
            message: "How would you like to open this link?\n\(url.absoluteString)",
            preferredStyle: .alert
        )
        let host = url.host ?? ""
        // Open Here shows the link in the tab right away, as the explicit
        // instruction it is, so the prompt offers it in every engine — in a
        // pinned tab the pinned address steps aside for it, and the drift
        // is transient.
        let openHere = UIAlertAction(title: "Open Here", style: .default) { [weak self] _ in
            self?.loadExplicitUserURL(url, in: webView)
        }
        let openHereAlways = UIAlertAction(title: "Always Open Here", style: .default) { [weak self] _ in
            self?.onRememberRoutingDecision?(host, .internalStay)
            self?.loadExplicitUserURL(url, in: webView)
        }
        alert.addAction(openHere)
        alert.addAction(openHereAlways)
        let openExternally = UIAlertAction(title: "Open Externally", style: .default) { [weak self] _ in
            self?.openExternally(url)
        }
        let openExternallyAlways = UIAlertAction(title: "Always Open Externally", style: .default) { [weak self] _ in
            self?.onRememberRoutingDecision?(host, .external)
            self?.openExternally(url)
        }
        alert.addAction(openExternally)
        alert.addAction(openExternallyAlways)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in })
        topViewController()?.present(alert, animated: true)
    }
}

// MARK: - WKNavigationDelegate

extension WebSessionCoordinator: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if navigationAction.shouldPerformDownload {
            // A download supersedes the page navigation in flight; its
            // redirect chain no longer continues anything.
            endInPlaceNavigation()
            decisionHandler(.download)
            return
        }

        // Explicit new-window requests (target=_blank, window.open) always
        // stay in Quiper: createWebViewWith loads them in place with an
        // approval. Let them through so routing cannot divert the same
        // gesture to the system browser here first. Mirrors macOS
        // WebViewManager.
        if navigationAction.targetFrame == nil {
            decisionHandler(allowWithoutAppLink)
            return
        }

        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            decisionHandler(.allow)
            return
        }
        // Pinned-tab engines resolve the session's pinned URL from the
        // engine definition; the tab address never changes.
        let pinnedURL = RoutingResolver.pinnedURL(for: service, sessionIndex: sessionIndex)
        guard let serviceURL = pinnedURL ?? URL(string: service.url) else {
            decisionHandler(.allow)
            return
        }

        // Only route in-place main-frame navigations. New windows
        // (targetFrame == nil) are handled above by the in-place path.
        let targetFrameIsMain = navigationAction.targetFrame?.isMainFrame ?? true
        if !targetFrameIsMain {
            decisionHandler(.allow)
            return
        }

        if let requestURL = navigationAction.request.url {
            onMainFrameNavigationBegan?(requestURL)
        }

        if consumeInPlaceApproval(for: url) {
            beginInPlaceNavigation()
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
        if inPlaceNavigationInFlight, navigationAction.navigationType == .other {
            decisionHandler(allowWithoutAppLink)
            return
        }
        // Any other decision starts a fresh outcome for this webview.
        endInPlaceNavigation()

        switch RoutingResolver.route(for: url, service: service, serviceURL: serviceURL, pinnedURL: pinnedURL, currentURL: webView.url) {
        case .openHere:
            beginInPlaceNavigation()
            decisionHandler(allowWithoutAppLink)
        case .openNewWindow:
            decisionHandler(.cancel)
            openExternally(url)
        case .openExternal:
            // The divert protects the tab's pinned address: while the tab
            // still holds it, it never navigates in place on its own, even
            // for form submits and redirects. iOS has no popup windows, so
            // non-link navigations leave for the system browser. A tab the
            // explicit Open Here instruction has already sent elsewhere
            // has no pinned address left to protect: the instruction's
            // chain — a landing page's own redirect — follows in place
            // instead of stranding the tab on the stub.
            if service.isPinnedTabs,
               RoutingResolver.holdsPinnedAddress(currentURL: webView.url, pinnedURL: pinnedURL),
               navigationAction.navigationType != .linkActivated {
                decisionHandler(.cancel)
                openExternally(url)
                return
            }
            if navigationAction.navigationType == .linkActivated {
                decisionHandler(.cancel)
                openExternally(url)
            } else {
                // A page-initiated navigation (a form submit, a JS
                // navigation) stays in place — and its redirects then
                // follow it.
                beginInPlaceNavigation()
                decisionHandler(.allow)
            }
        case .showPrompt:
            decisionHandler(.cancel)
            presentRoutingPrompt(for: url, webView: webView)
        case .openPrivate:
            // Unreachable on iOS: only click modifiers force this decision
            // and touch clicks carry none; iOS also ships no private tabs.
            decisionHandler(.allow)
        case .cancel:
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
        isDocumentCommitted = false
        onLoading?(true)
        notifyNavigationState(for: webView)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation?) {
        // The page committed: the navigation's redirect chain is over.
        isDocumentCommitted = true
        endInPlaceNavigation()
        notifyNavigationState(for: webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        onLoading?(false)
        if let url = webView.url {
            onURL?(url)
        }
        onTitle?(webView.title ?? "")
        notifyNavigationState(for: webView)
        onDidFinish?()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
        endInPlaceNavigation()
        onLoading?(false)
        notifyNavigationState(for: webView)
        onLoadFailure?(error)
        onDidFail?(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) {
        endInPlaceNavigation()
        onLoading?(false)
        notifyNavigationState(for: webView)
        onLoadFailure?(error)
        onDidFail?(error)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
        // Server responses — including 4xx/5xx error pages — render natively,
        // matching macOS.
        if navigationResponse.canShowMIMEType {
            decisionHandler(.allow)
        } else {
            decisionHandler(.download)
        }
    }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                  completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        ServerAuthenticationCoordinator.shared.handle(
            challenge,
            serviceName: service.name,
            completionHandler: completionHandler
        ) { [weak self] prompt, respond in
            guard let self else {
                respond(.cancel)
                return
            }
            self.presentAuthenticationPrompt(prompt, completion: respond)
        }
    }

    private func presentAuthenticationPrompt(_ prompt: ServerAuthenticationPrompt,
                                             completion: @escaping (ServerAuthenticationDecision) -> Void) {
        guard let presenter = topViewController() else {
            completion(.cancel)
            return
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
        let alert = UIAlertController(
            title: "Sign in to \(prompt.serviceName ?? prompt.displayHost)",
            message: details.isEmpty ? nil : details.joined(separator: "\n"),
            preferredStyle: .alert
        )
        alert.addTextField { textField in
            textField.placeholder = "User Name"
            textField.text = prompt.suggestedUsername
            textField.autocapitalizationType = .none
            textField.autocorrectionType = .no
        }
        alert.addTextField { textField in
            textField.placeholder = "Password"
            textField.isSecureTextEntry = true
        }
        var observation: NSObjectProtocol?
        func done(_ decision: ServerAuthenticationDecision) {
            if let observation {
                NotificationCenter.default.removeObserver(observation)
            }
            completion(decision)
        }
        let signIn = UIAlertAction(title: "Sign In", style: .default) { _ in
            done(.signIn(
                username: alert.textFields?[0].text ?? "",
                password: alert.textFields?[1].text ?? "",
                remember: false
            ))
        }
        let rememberAndSignIn = UIAlertAction(title: "Remember & Sign In", style: .default) { _ in
            done(.signIn(
                username: alert.textFields?[0].text ?? "",
                password: alert.textFields?[1].text ?? "",
                remember: true
            ))
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(.cancel) })
        alert.addAction(signIn)
        alert.addAction(rememberAndSignIn)

        let updateEnabled = { [weak alert] in
            let username = alert?.textFields?[0].text ?? ""
            let password = alert?.textFields?[1].text ?? ""
            let complete = !username.isEmpty && !password.isEmpty
            signIn.isEnabled = complete
            rememberAndSignIn.isEnabled = complete
        }
        updateEnabled()
        observation = NotificationCenter.default.addObserver(
            forName: UITextField.textDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in updateEnabled() }

        presenter.present(alert, animated: true) {
            if !prompt.suggestedUsername.isEmpty {
                alert.textFields?[1].becomeFirstResponder()
            }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The process died mid-navigation; nothing is left to follow.
        isDocumentCommitted = false
        endInPlaceNavigation()
        onWebContentProcessTerminated?()
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        // The navigation ended as a download: nothing is left to follow.
        endInPlaceNavigation()
        retain(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        // The navigation ended as a download: no commit or failure callback
        // follows it, so this is the only place its in-place state ends.
        endInPlaceNavigation()
        retain(download)
    }

    /// WebKit creates context-menu downloads — its native "Download Linked
    /// File" — outside any navigation and reports them only through this
    /// private navigation-delegate callback. A delegate that doesn't
    /// implement it never receives the download, so the menu item silently
    /// does nothing. Same wiring as macOS and WebKit's own MiniBrowser.
    @objc func _webView(_ webView: WKWebView, contextMenuDidCreateDownload download: WKDownload) {
        retain(download)
    }

    private func notifyNavigationState(for webView: WKWebView) {
        onNavigationState?(webView.canGoBack, webView.canGoForward)
    }
}

// MARK: - WKDownloadDelegate

extension WebSessionCoordinator: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping @MainActor (URL?) -> Void) {
        let fileManager = FileManager.default
        guard let documentsURL = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            release(download)
            completionHandler(nil)
            return
        }

        let downloadsURL = documentsURL.appendingPathComponent("Downloads", isDirectory: true)
        do {
            try fileManager.createDirectory(at: downloadsURL, withIntermediateDirectories: true)
        } catch {
            release(download)
            completionHandler(nil)
            return
        }

        let responseFilename = response.url?.lastPathComponent ?? ""
        let requestedFilename = suggestedFilename.isEmpty ? responseFilename : suggestedFilename
        let filename = URL(fileURLWithPath: requestedFilename).lastPathComponent
        let safeFilename = filename.isEmpty ? "download" : filename
        var destination = downloadsURL.appendingPathComponent(safeFilename)
        if fileManager.fileExists(atPath: destination.path) {
            let name = destination.deletingPathExtension().lastPathComponent
            let extensionSuffix = destination.pathExtension.isEmpty ? "" : ".\(destination.pathExtension)"
            destination = downloadsURL.appendingPathComponent("\(name)-\(UUID().uuidString.prefix(8))\(extensionSuffix)")
        }
        completionHandler(destination)
    }

    func downloadDidFinish(_ download: WKDownload) {
        release(download)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        release(download)
    }

    func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, decisionHandler: @escaping @MainActor (WKDownload.RedirectPolicy) -> Void) {
        decisionHandler(.allow)
    }

    func download(_ download: WKDownload, didReceive challenge: URLAuthenticationChallenge,
                  completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(.performDefaultHandling, nil)
    }

    private func retain(_ download: WKDownload) {
        activeDownloads[ObjectIdentifier(download)] = download
        download.delegate = self
    }

    private func release(_ download: WKDownload) {
        activeDownloads.removeValue(forKey: ObjectIdentifier(download))
    }
}

// MARK: - WKScriptMessageHandler

extension WebSessionCoordinator: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "quiperInputState",
              let payload = message.body as? [String: Any] else {
            return
        }
        onInputState?(payload)
    }
}

// MARK: - WKUIDelegate

extension WebSessionCoordinator: WKUIDelegate {
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        Task { @MainActor in
            let granted = await MediaCapturePermission.ensureAccess(for: type)
            decisionHandler(granted ? .grant : .deny)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        // Explicit new-window requests always stay in Quiper: iOS has no
        // popup windows, so they load in place. The approval carries this
        // load through the routing pass in decidePolicyFor.
        if navigationAction.targetFrame == nil, let url = navigationAction.request.url {
            approveInPlaceLoad(of: url)
            // A fresh load supersedes whatever navigation was in flight;
            // its redirect chain no longer continues anything.
            endInPlaceNavigation()
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler() })
        topViewController()?.present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        topViewController()?.present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { textField in textField.text = defaultText }
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        topViewController()?.present(alert, animated: true)
    }

    private func topViewController() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else { return nil }
        var top = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
