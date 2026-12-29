import AppKit

extension MainWindowController {
    /// The terminal surface hosted by the focused popup when that popup is
    /// a terminal window. Terminal windows own focus and shortcuts while
    /// they hold key status, never the page underneath.
    var focusedTerminalView: EngineTerminalView? {
        guard let popupWindow = focusedPopupWindow() else { return nil }
        return webViewManager?.terminalView(for: popupWindow)
    }

    /// The session whose terminal window Cmd+Backspace and View > Terminal
    /// toggle: the focused terminal's owner while a terminal window holds
    /// key status, otherwise the main window's active session.
    private func terminalTabForToggle() -> TabIdentifier? {
        if let terminal = focusedTerminalView {
            return terminal.tabIdentifier
        }
        return currentTabIdentifier()
    }

    /// Hides or shows the owning session's terminal window, opening one only
    /// when none exists. The surface and webview session stay alive across
    /// hide/show.
    @objc func toggleTerminalFromMenu(_ sender: Any?) {
        guard let tab = terminalTabForToggle() else { return }
        webViewManager?.toggleTerminalWindow(for: tab)
    }
}
