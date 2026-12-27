import AppKit
import WebKit

protocol FindBarDelegate: AnyObject {
    func playErrorSound()
    func findBarVisibilityDidChange(_ controller: FindBarViewController)
}

extension FindBarDelegate {
    func findBarVisibilityDidChange(_ controller: FindBarViewController) {}
}

final class FindBarViewController: NSViewController, NSSearchFieldDelegate {
    weak var delegate: FindBarDelegate?
    
    // UI Elements
    private var findBar: NSVisualEffectView!
    private var findField: NSSearchField!
    private var findStatusLabel: NSTextField!
    private var findPreviousButton: NSButton!
    private var findNextButton: NSButton!
    private var closeButton: NSButton!
    
    private weak var targetWebView: WKWebView?
    var webView: WKWebView? { targetWebView }
    /// The terminal popup this bar belongs to, or nil for a page find bar.
    private let targetTerminalTab: TabIdentifier?
    var terminalTab: TabIdentifier? { targetTerminalTab }
    var isTerminalHosted: Bool { targetTerminalTab != nil }
    private var wasFocusedWhenTabHidden = false
    var windowKeyStateProvider: (NSWindow) -> Bool = { $0.isKeyWindow }
    var isVisible: Bool { !view.isHidden }
    var hasInputFocus: Bool {
        guard let window = view.window, windowKeyStateProvider(window) else { return false }
        return window.firstResponder === findField
            || window.firstResponder === findField.currentEditor()
    }

    init(terminalTab: TabIdentifier? = nil) {
        self.targetTerminalTab = terminalTab
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // State
    private var isFindBarVisible = false
    private var currentFindString: String = ""
    private var findDebouncer = FindDebouncer()
    
    // Constants
    private let barWidth: CGFloat = 424
    private let barHeight: CGFloat = 46
    
    override func loadView() {
        view = FindBarEventView()
        view.wantsLayer = true
        setupFindBar()
    }
    
    func attach(to webView: WKWebView, in tabView: NSView) {
        targetWebView = webView
        let padding: CGFloat = 12
        view.frame = NSRect(
            x: tabView.bounds.width - barWidth - padding,
            y: tabView.bounds.height - barHeight - padding,
            width: barWidth,
            height: barHeight
        )
        view.autoresizingMask = [.minXMargin, .minYMargin]
        view.isHidden = true
        tabView.addSubview(view, positioned: .above, relativeTo: webView)
        (tabView as? WebViewWrapperView)?.interactiveOverlayView = view
    }

    /// Hosts a terminal popup's find bar inside that popup window as a
    /// sibling above the terminal surface, never in the main window.
    func attach(toTerminalIn popupWindow: PopupWindow) {
        targetWebView = nil
        guard let host = popupWindow.contentView,
              let terminalView = popupWindow.hostedTerminalView else { return }
        let padding: CGFloat = 12
        let contentFrame = popupWindow.webContentFrame
        view.frame = NSRect(
            x: contentFrame.width - barWidth - padding,
            y: contentFrame.height - barHeight - padding,
            width: barWidth,
            height: barHeight
        )
        view.autoresizingMask = [.minXMargin, .minYMargin]
        view.isHidden = true
        host.addSubview(view, positioned: .above, relativeTo: terminalView)
    }
    
    private func setupFindBar() {
        let bar = FindBarEventView(frame: NSRect(x: 0, y: 0, width: barWidth, height: barHeight))
        bar.material = .menu
        bar.state = .active
        bar.wantsLayer = true
        bar.layer?.cornerRadius = 10
        bar.layer?.masksToBounds = true
        
        let field = NSSearchField(frame: .zero)
        field.placeholderString = "Find in page"
        field.delegate = self
        field.target = self
        field.font = NSFont.systemFont(ofSize: 13)
        if let cell = field.cell as? NSSearchFieldCell {
            cell.sendsSearchStringImmediately = true
            cell.sendsWholeSearchString = false
        }
        
        let status = NSTextField(labelWithString: "")
        status.font = NSFont.systemFont(ofSize: 12)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        
        let prevButton = NSButton(title: "‹", target: self, action: #selector(findPreviousTapped))
        prevButton.bezelStyle = .roundRect
        prevButton.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        
        let nextButton = NSButton(title: "›", target: self, action: #selector(findNextTapped))
        nextButton.bezelStyle = .roundRect
        nextButton.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        
        let closeBtn = NSButton(title: "Done", target: self, action: #selector(closeTapped))
        closeBtn.bezelStyle = .roundRect
        closeBtn.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        
        // Layout
        let padding: CGFloat = 12
        let buttonWidth: CGFloat = 32
        let buttonHeight: CGFloat = 24
        
        field.frame = NSRect(
            x: padding,
            y: (barHeight - buttonHeight) / 2,
            width: 170,
            height: buttonHeight
        )
        
        let statusWidth: CGFloat = 90
        status.frame = NSRect(
            x: field.frame.maxX + 8,
            y: (barHeight - 18) / 2,
            width: statusWidth,
            height: 18
        )
        
        prevButton.frame = NSRect(
            x: status.frame.maxX + 6,
            y: (barHeight - buttonHeight) / 2,
            width: buttonWidth,
            height: buttonHeight
        )
        
        nextButton.frame = NSRect(
            x: prevButton.frame.maxX + 4,
            y: prevButton.frame.minY,
            width: buttonWidth,
            height: buttonHeight
        )
        
        let doneWidth: CGFloat = 50
        closeBtn.frame = NSRect(
            x: nextButton.frame.maxX + 8,
            y: nextButton.frame.minY,
            width: doneWidth,
            height: buttonHeight
        )
        
        bar.addSubview(field)
        bar.addSubview(status)
        bar.addSubview(prevButton)
        bar.addSubview(nextButton)
        bar.addSubview(closeBtn)
        
        self.view = bar
        self.findBar = bar
        self.findField = field
        self.findStatusLabel = status
        self.findPreviousButton = prevButton
        self.findNextButton = nextButton
        self.closeButton = closeBtn
        self.view.isHidden = true
        
        findDebouncer.callback = { [weak self] in
            self?.performFind(forward: true, newSearch: true)
        }
    }
    
    // MARK: - API
    
    func show() {
        if let terminalTab = targetTerminalTab {
            let manager = EngineTerminalManager.shared
            _ = manager.beginSearch(for: terminalTab)
            let trimmed = currentFindString.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                _ = manager.updateSearch(for: terminalTab, needle: trimmed)
            }
            revealBar()
            updateTerminalFindStatus(for: terminalTab)
            return
        }
        guard targetWebView != nil else { return }
        revealBar()
        updateFindStatus(matchFound: nil, index: nil, total: nil)
    }

    private func revealBar() {
        view.isHidden = false
        isFindBarVisible = true
        delegate?.findBarVisibilityDidChange(self)
        view.window?.makeFirstResponder(findField)
        if findField.stringValue.isEmpty {
            findField.stringValue = currentFindString
        }
        if let editor = findField.currentEditor() {
            editor.selectAll(nil)
        }
    }
    
    func hide() {
        hide(restoreWebViewFocus: true)
    }

    func tabWillHide() {
        wasFocusedWhenTabHidden = isFindBarVisible && hasInputFocus
    }

    @discardableResult
    func tabDidShow() -> Bool {
        guard isFindBarVisible, wasFocusedWhenTabHidden else {
            return false
        }
        view.window?.makeFirstResponder(findField)
        return hasInputFocus
    }

    func hide(restoreWebViewFocus: Bool) {
        currentFindString = findField.stringValue
        view.isHidden = true
        isFindBarVisible = false
        wasFocusedWhenTabHidden = false
        delegate?.findBarVisibilityDidChange(self)
        findStatusLabel.stringValue = ""
        findDebouncer.cancel()
        if let terminalTab = targetTerminalTab {
            updateFindStatus(matchFound: nil, index: nil, total: nil)
            _ = EngineTerminalManager.shared.endSearch(for: terminalTab)
        } else {
            resetFind(in: targetWebView)
        }
        if restoreWebViewFocus,
           let window = view.window, window.isVisible {
            if let terminalView = (window as? PopupWindow)?.hostedTerminalView {
                window.makeFirstResponder(terminalView)
            } else if let webView = targetWebView {
                window.makeFirstResponder(webView)
            }
        }
    }
    
    func toggle() {
        if isFindBarVisible {
            hide()
        } else {
            show()
        }
    }
    
    func handleFindRepeat(shortcutShifted: Bool) {
        if !isFindBarVisible {
            show()
            // Cmd+G (Find Next) implies you want to navigate results, not type.
            // Return keys to the terminal or page the find bar rides over.
            if let terminalView = (view.window as? PopupWindow)?.hostedTerminalView {
                view.window?.makeFirstResponder(terminalView)
            } else if let webView = targetWebView {
                view.window?.makeFirstResponder(webView)
            }
        }
        
        let trimmedField = findField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedField.isEmpty {
            if currentFindString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                view.window?.makeFirstResponder(findField)
                delegate?.playErrorSound()
                return
            }
            findField.stringValue = currentFindString
        }
        performFind(forward: !shortcutShifted)
    }
    
    // MARK: - Find Logic
    
    @objc func findPreviousTapped() {
        performFind(forward: false)
    }
    
    @objc func findNextTapped() {
        performFind(forward: true)
    }
    
    @objc func closeTapped() {
        hide()
    }
    
    private func resetFind(in webView: WKWebView?) {
        updateFindStatus(matchFound: nil, index: nil, total: nil)
        webView?.evaluateJavaScript(WebScripts.makeResetFindScript(), completionHandler: nil)
    }
    
    private func performFind(forward: Bool, newSearch: Bool = false) {
        guard isFindBarVisible else { return }
        if let terminalTab = targetTerminalTab {
            performTerminalFind(for: terminalTab, forward: forward, newSearch: newSearch)
            return
        }
        guard let webView = targetWebView else { return }
        
        let searchString = findField.stringValue
        if newSearch && searchString == currentFindString {
            return
        }
        currentFindString = searchString
        let trimmed = currentFindString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            resetFind(in: webView)
            return
        }
        searchPage(webView: webView, query: trimmed, forward: forward, newSearch: newSearch)
    }

    private func performTerminalFind(for tab: TabIdentifier, forward: Bool, newSearch: Bool) {
        let searchString = findField.stringValue
        if newSearch && searchString == currentFindString {
            return
        }
        currentFindString = searchString
        let trimmed = currentFindString.trimmingCharacters(in: .whitespacesAndNewlines)
        let manager = EngineTerminalManager.shared
        if trimmed.isEmpty {
            updateFindStatus(matchFound: nil, index: nil, total: nil)
            _ = manager.endSearch(for: tab)
            return
        }
        if newSearch {
            if manager.searchState(for: tab) == nil {
                _ = manager.beginSearch(for: tab)
            }
            _ = manager.updateSearch(for: tab, needle: trimmed)
        } else {
            if manager.searchState(for: tab) == nil {
                _ = manager.beginSearch(for: tab)
                _ = manager.updateSearch(for: tab, needle: trimmed)
            }
            _ = manager.navigateSearch(for: tab, forward: forward)
        }
        updateTerminalFindStatus(for: tab)
    }

    private func searchPage(webView: WKWebView, query trimmed: String, forward: Bool, newSearch: Bool) {
        let escaped = WebScripts.escapeForJavaScript(trimmed)
        let script = WebScripts.makeFindScript(search: escaped, backwards: !forward, resetSelection: newSearch)
        
        webView.evaluateJavaScript(script) { [weak self] result, error in
            guard let self,
                  self.isFindBarVisible,
                  self.targetWebView === webView else { return }
            guard error == nil else {
                self.updateFindStatus(matchFound: false, index: nil, total: nil)
                return
            }
            if let dict = result as? [String: Any],
               let match = dict["match"] as? Bool {
                let current = dict["current"] as? Int
                let total = dict["total"] as? Int
                self.updateFindStatus(matchFound: match, index: current, total: total)
            } else {
                self.updateFindStatus(matchFound: false, index: nil, total: nil)
            }
        }
    }

    func terminalSearchStateDidChange(tabIdentifier: TabIdentifier) {
        guard targetTerminalTab == tabIdentifier else { return }
        updateTerminalFindStatus(for: tabIdentifier)
    }

    private func updateTerminalFindStatus(for tab: TabIdentifier) {
        let trimmed = currentFindString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let state = EngineTerminalManager.shared.searchState(for: tab) else {
            findStatusLabel?.stringValue = ""
            return
        }
        guard let total = state.total else {
            if let selected = state.selected {
                updateFindStatus(matchFound: true, index: Int(selected) + 1, total: nil)
            } else {
                findStatusLabel?.stringValue = ""
            }
            return
        }
        if total == 0 {
            updateFindStatus(matchFound: false, index: nil, total: 0)
        } else if let selected = state.selected {
            updateFindStatus(matchFound: true, index: Int(selected) + 1, total: Int(total))
        } else {
            updateFindStatus(matchFound: true, index: nil, total: Int(total))
        }
    }
    
    private func updateFindStatus(matchFound: Bool?, index: Int?, total: Int?) {
        guard let label = findStatusLabel else { return }
        guard let matchFound else {
            label.stringValue = currentFindString.isEmpty ? "" : "No matches"
            return
        }

        if !matchFound {
            label.stringValue = "No matches"
            return
        }

        if let idx = index, let total, total > 0 {
            label.stringValue = "\(idx) of \(total)"
        } else {
            label.stringValue = "Match found"
        }
    }
    
    // MARK: - NSSearchFieldDelegate
    
    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSSearchField, field == findField else { return }
        findDebouncer.debounce()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard control == findField else { return false }
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            performFind(forward: true)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            hide()
            return true
        }
        if commandSelector == #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)) {
            performFind(forward: false)
            return true
        }
        return false
    }
}

private final class FindDebouncer: NSObject {
    private var timer: Timer?
    var callback: (() -> Void)?
    
    func debounce(interval: TimeInterval = 0.3) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(timeInterval: interval,
                                     target: self,
                                     selector: #selector(timerFired),
                                     userInfo: nil,
                                     repeats: false)
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
    }
    
    @objc private func timerFired() {
        timer = nil
        callback?()
    }
}

private final class FindBarEventView: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        // `point` arrives in the superview's coordinates (AppKit contract).
        if isHidden { return nil }
        let pointInSelf: NSPoint
        if let parent = superview {
            pointInSelf = convert(point, from: parent)
        } else {
            // No superview (isolated unit test): assume the point is already local.
            pointInSelf = point
        }
        guard bounds.contains(pointInSelf) else { return nil }

        for subview in subviews.reversed() where !subview.isHidden && subview.alphaValue > 0 {
            let pointInSubview = convert(pointInSelf, to: subview)
            guard subview.bounds.contains(pointInSubview) else { continue }
            // `hitTest` expects a point in the subview's superview (self).
            return subview.hitTest(pointInSelf) ?? subview
        }

        return self
    }

    override func mouseMoved(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}
}
