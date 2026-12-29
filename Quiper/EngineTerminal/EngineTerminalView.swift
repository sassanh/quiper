import AppKit
import GhosttyKit
import QuartzCore

enum TerminalUTF8Action {
    /// Invokes `body` with the action's UTF-8 bytes and their exact count.
    /// Ghostty parses only the given byte range, never a NUL terminator.
    static func withUTF8Bytes<Result>(
        _ name: String,
        _ body: (UnsafePointer<CChar>, Int) -> Result
    ) -> Result {
        name.withCString { pointer in
            body(pointer, name.utf8.count)
        }
    }
}

/// Ghostty binding actions invoked from AppKit commands and Quiper shortcuts.
enum TerminalBindingAction: String {
    case copyToClipboard = "copy_to_clipboard"
    case pasteFromClipboard = "paste_from_clipboard"
    case selectAll = "select_all"
    case increaseFontSize = "increase_font_size:1"
    case decreaseFontSize = "decrease_font_size:1"
    case resetFontSize = "reset_font_size"

    /// Invokes `body` with the action's UTF-8 bytes and their exact count.
    /// Ghostty parses only the given byte range, never a NUL terminator.
    func withUTF8Bytes<Result>(
        _ body: (UnsafePointer<CChar>, Int) -> Result
    ) -> Result {
        TerminalUTF8Action.withUTF8Bytes(rawValue, body)
    }
}

/// Ghostty search binding actions whose name carries a needle or direction.
enum TerminalSearchBindingAction: Equatable {
    case startSearch
    case search(String)
    case navigateNext
    case navigatePrevious
    case endSearch

    var rawValue: String {
        switch self {
        case .startSearch: return "start_search"
        case .search(let needle): return "search:\(needle)"
        case .navigateNext: return "navigate_search:next"
        case .navigatePrevious: return "navigate_search:previous"
        case .endSearch: return "end_search"
        }
    }

    func withUTF8Bytes<Result>(
        _ body: (UnsafePointer<CChar>, Int) -> Result
    ) -> Result {
        TerminalUTF8Action.withUTF8Bytes(rawValue, body)
    }
}

/// One session's terminal surface. The view owns the AppKit responder and
/// input translation; `EngineTerminalManager` owns the surface lifetime.
@MainActor
final class EngineTerminalView: NSView, NSTextInputClient {
    let tabIdentifier: TabIdentifier
    private(set) var surface: ghostty_surface_t?

    private var markedText = NSMutableAttributedString()
    private var keyTextAccumulator: [String]?
    private var focused = false
    private var currentCursor: NSCursor = .iBeam
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    init(tabIdentifier: TabIdentifier) {
        self.tabIdentifier = tabIdentifier
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(surface: ghostty_surface_t) {
        self.surface = surface
        updateSurfaceMetrics()
    }

    func destroySurface() {
        guard let surface else { return }
        self.surface = nil
        ghostty_surface_free(surface)
    }

    /// Captures the complete terminal state as a binary snapshot.
    func encodeSnapshot() -> Data? {
        guard let surface else { return nil }
        var snapshot = ghostty_surface_snapshot_s()
        guard ghostty_surface_encode_snapshot(surface, &snapshot),
              let data = snapshot.data else { return nil }
        defer { ghostty_surface_free_snapshot(&snapshot) }
        return Data(bytes: data, count: snapshot.len)
    }

    // MARK: - Geometry

    override func layout() {
        super.layout()
        updateSurfaceMetrics()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateSurfaceMetrics()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTrackingAreas()

        guard let surface, let window else { return }
        if let screen = window.screen,
           let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            ghostty_surface_set_display_id(surface, number.uint32Value)
        }
        updateSurfaceMetrics()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateSurfaceMetrics()
    }

    func updateSurfaceMetrics() {
        guard let surface, let window, bounds.width > 0, bounds.height > 0 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = window.backingScaleFactor
        CATransaction.commit()

        let backing = convertToBacking(bounds)
        let scaleX = backing.width / bounds.width
        let scaleY = backing.height / bounds.height
        ghostty_surface_set_content_scale(surface, scaleX, scaleY)
        ghostty_surface_set_size(
            surface,
            UInt32(max(backing.width, 1)),
            UInt32(max(backing.height, 1))
        )
    }

    // MARK: - Responder

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if result {
            focused = true
            if let surface {
                ghostty_surface_set_focus(surface, true)
            }
        }
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        if result {
            focused = false
            if let surface {
                ghostty_surface_set_focus(surface, false)
            }
        }
        return result
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        guard let surface else {
            interpretKeyEvents([event])
            return
        }

        let translatedMods = TerminalInput.eventModifierFlags(
            ghostty_surface_key_translation_mods(
                surface,
                TerminalInput.mods(event.modifierFlags)
            )
        )

        var translationMods = event.modifierFlags
        for flag in [NSEvent.ModifierFlags.shift, .control, .option, .command] {
            if translatedMods.contains(flag) {
                translationMods.insert(flag)
            } else {
                translationMods.remove(flag)
            }
        }

        let translationEvent: NSEvent
        if translationMods == event.modifierFlags {
            translationEvent = event
        } else {
            translationEvent = NSEvent.keyEvent(
                with: event.type,
                location: event.locationInWindow,
                modifierFlags: translationMods,
                timestamp: event.timestamp,
                windowNumber: event.windowNumber,
                context: nil,
                characters: event.characters(byApplyingModifiers: translationMods) ?? "",
                charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
                isARepeat: event.isARepeat,
                keyCode: event.keyCode
            ) ?? event
        }

        let action: ghostty_input_action_e = event.isARepeat ? GHOSTTY_ACTION_REPEAT : GHOSTTY_ACTION_PRESS
        keyTextAccumulator = []
        defer { keyTextAccumulator = nil }

        let markedTextBefore = markedText.length > 0
        interpretKeyEvents([translationEvent])
        syncPreedit(clearIfNeeded: markedTextBefore)

        let composing = markedText.length > 0 || markedTextBefore

        if markedTextBefore, let accumulated = keyTextAccumulator, !accumulated.isEmpty {
            for text in accumulated where !shouldSuppressComposingControlInput(text, composing: composing) {
                _ = committedTextAction(action, text: text)
            }
            if shouldReplayCommittedPreeditKey(translationEvent) {
                _ = keyAction(action, event: event, translationEvent: translationEvent, composing: false)
            }
            return
        }

        if let accumulated = keyTextAccumulator, !accumulated.isEmpty {
            for text in accumulated where !shouldSuppressComposingControlInput(text, composing: composing) {
                _ = keyAction(action, event: event, translationEvent: translationEvent, text: text)
            }
        } else {
            if shouldSuppressComposingControlInput(event.characters, composing: composing) {
                return
            }
            _ = keyAction(
                action,
                event: event,
                translationEvent: translationEvent,
                text: TerminalInput.characters(translationEvent),
                composing: composing
            )
        }
    }

    override func keyUp(with event: NSEvent) {
        _ = keyAction(GHOSTTY_ACTION_RELEASE, event: event)
    }

    override func flagsChanged(with event: NSEvent) {
        let modifier: UInt32
        switch event.keyCode {
        case 0x39: modifier = GHOSTTY_MODS_CAPS.rawValue
        case 0x38, 0x3C: modifier = GHOSTTY_MODS_SHIFT.rawValue
        case 0x3B, 0x3E: modifier = GHOSTTY_MODS_CTRL.rawValue
        case 0x3A, 0x3D: modifier = GHOSTTY_MODS_ALT.rawValue
        case 0x37, 0x36: modifier = GHOSTTY_MODS_SUPER.rawValue
        default: return
        }

        if hasMarkedText() { return }

        let mods = TerminalInput.mods(event.modifierFlags)
        var action = GHOSTTY_ACTION_RELEASE
        if mods.rawValue & modifier != 0 {
            let sidePressed: Bool
            switch event.keyCode {
            case 0x3C:
                sidePressed = event.modifierFlags.rawValue & UInt(NX_DEVICERSHIFTKEYMASK) != 0
            case 0x3E:
                sidePressed = event.modifierFlags.rawValue & UInt(NX_DEVICERCTLKEYMASK) != 0
            case 0x3D:
                sidePressed = event.modifierFlags.rawValue & UInt(NX_DEVICERALTKEYMASK) != 0
            case 0x36:
                sidePressed = event.modifierFlags.rawValue & UInt(NX_DEVICERCMDKEYMASK) != 0
            default:
                sidePressed = true
            }
            if sidePressed {
                action = GHOSTTY_ACTION_PRESS
            }
        }

        _ = keyAction(action, event: event)
    }

    override func doCommand(by selector: Selector) {
        // Prevent the standard beep for commands the terminal handles itself.
    }

    private func keyAction(
        _ action: ghostty_input_action_e,
        event: NSEvent,
        translationEvent: NSEvent? = nil,
        text: String? = nil,
        composing: Bool = false
    ) -> Bool {
        guard let surface else { return false }

        var keyEvent = TerminalInput.keyEvent(
            event,
            action: action,
            translationMods: translationEvent?.modifierFlags
        )
        keyEvent.composing = composing

        if let text = text?.keyEventText {
            return text.withCString { pointer in
                keyEvent.text = pointer
                return ghostty_surface_key(surface, keyEvent)
            }
        }
        return ghostty_surface_key(surface, keyEvent)
    }

    private func committedTextAction(_ action: ghostty_input_action_e, text: String) -> Bool {
        guard let surface else { return false }

        var keyEvent = ghostty_input_key_s()
        keyEvent.action = action
        keyEvent.keycode = 0
        keyEvent.text = nil
        keyEvent.composing = false
        keyEvent.mods = GHOSTTY_MODS_NONE
        keyEvent.consumed_mods = GHOSTTY_MODS_NONE
        keyEvent.unshifted_codepoint = 0

        return text.withCString { pointer in
            keyEvent.text = pointer
            return ghostty_surface_key(surface, keyEvent)
        }
    }

    private func shouldReplayCommittedPreeditKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 0x7D, 0x7C, 0x7E: // down, right, up
            return true
        case 0x7B: // left: replay only with a navigation modifier
            return !event.modifierFlags.isDisjoint(with: [.shift, .control, .option, .command])
        default:
            return false
        }
    }

    private func shouldSuppressComposingControlInput(_ text: String?, composing: Bool) -> Bool {
        guard composing, let text else { return false }
        let scalars = text.unicodeScalars
        guard let first = scalars.first,
              scalars.index(after: scalars.startIndex) == scalars.endIndex else {
            return false
        }
        return first.value < 0x20
    }

    private func syncPreedit(clearIfNeeded: Bool = true) {
        guard let surface else { return }

        if markedText.length > 0 {
            let text = markedText.string
            let length = text.utf8CString.count
            if length > 0 {
                text.withCString { pointer in
                    ghostty_surface_preedit(surface, pointer, UInt(length - 1))
                }
            }
        } else if clearIfNeeded {
            ghostty_surface_preedit(surface, nil, 0)
        }
    }

    // MARK: - NSTextInputClient

    func hasMarkedText() -> Bool {
        markedText.length > 0
    }

    func markedRange() -> NSRange {
        guard markedText.length > 0 else { return NSRange() }
        return NSRange(location: 0, length: markedText.length)
    }

    func selectedRange() -> NSRange {
        guard let surface else { return NSRange() }
        var text = ghostty_text_s()
        guard ghostty_surface_read_selection(surface, &text) else { return NSRange() }
        defer { ghostty_surface_free_text(surface, &text) }
        return NSRange(location: Int(text.offset_start), length: Int(text.offset_len))
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        switch string {
        case let value as NSAttributedString:
            markedText = NSMutableAttributedString(attributedString: value)
        case let value as String:
            markedText = NSMutableAttributedString(string: value)
        default:
            return
        }

        if keyTextAccumulator == nil {
            syncPreedit()
        }
    }

    func unmarkText() {
        if markedText.length > 0 {
            markedText.mutableString.setString("")
            syncPreedit()
        }
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] {
        []
    }

    func attributedSubstring(
        forProposedRange range: NSRange,
        actualRange: NSRangePointer?
    ) -> NSAttributedString? {
        guard let surface, range.length > 0 else { return nil }
        var text = ghostty_text_s()
        guard ghostty_surface_read_selection(surface, &text) else { return nil }
        defer { ghostty_surface_free_text(surface, &text) }
        guard let pointer = text.text else { return nil }
        return NSAttributedString(string: String(cString: pointer))
    }

    func characterIndex(for point: NSPoint) -> Int {
        0
    }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let surface, let window else {
            return NSRect(origin: frame.origin, size: .zero)
        }

        var x: Double = 0
        var y: Double = 0
        var width: Double = 1
        var height: Double = 1
        ghostty_surface_ime_point(surface, &x, &y, &width, &height)

        let viewRect = NSRect(
            x: x,
            y: frame.size.height - y,
            width: max(width, 1),
            height: max(height, 1)
        )
        let windowRect = convert(viewRect, to: nil)
        return window.convertToScreen(windowRect)
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        guard NSApp.currentEvent != nil else { return }

        let characters: String
        switch string {
        case let value as NSAttributedString:
            characters = value.string
        case let value as NSString:
            characters = value as String
        case let value as String:
            characters = value
        default:
            return
        }

        unmarkText()

        if var accumulated = keyTextAccumulator {
            accumulated.append(characters)
            keyTextAccumulator = accumulated
            return
        }

        if !characters.isEmpty {
            _ = committedTextAction(GHOSTTY_ACTION_PRESS, text: characters)
        }
    }

    // MARK: - Mouse

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .inVisibleRect, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseDown(with event: NSEvent) {
        guard let surface else { return }
        window?.makeFirstResponder(self)
        ghostty_surface_mouse_button(
            surface,
            GHOSTTY_MOUSE_PRESS,
            GHOSTTY_MOUSE_LEFT,
            TerminalInput.mods(event.modifierFlags)
        )
    }

    override func mouseUp(with event: NSEvent) {
        guard let surface else { return }
        ghostty_surface_mouse_button(
            surface,
            GHOSTTY_MOUSE_RELEASE,
            GHOSTTY_MOUSE_LEFT,
            TerminalInput.mods(event.modifierFlags)
        )
        ghostty_surface_mouse_pressure(surface, 0, 0)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let surface else { return super.rightMouseDown(with: event) }
        if ghostty_surface_mouse_button(
            surface,
            GHOSTTY_MOUSE_PRESS,
            GHOSTTY_MOUSE_RIGHT,
            TerminalInput.mods(event.modifierFlags)
        ) {
            return
        }
        super.rightMouseDown(with: event)
    }

    override func rightMouseUp(with event: NSEvent) {
        guard let surface else { return super.rightMouseUp(with: event) }
        if ghostty_surface_mouse_button(
            surface,
            GHOSTTY_MOUSE_RELEASE,
            GHOSTTY_MOUSE_RIGHT,
            TerminalInput.mods(event.modifierFlags)
        ) {
            return
        }
        super.rightMouseUp(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        guard let surface else { return }
        ghostty_surface_mouse_button(
            surface,
            GHOSTTY_MOUSE_PRESS,
            TerminalInput.mouseButton(from: event.buttonNumber),
            TerminalInput.mods(event.modifierFlags)
        )
    }

    override func otherMouseUp(with event: NSEvent) {
        guard let surface else { return }
        ghostty_surface_mouse_button(
            surface,
            GHOSTTY_MOUSE_RELEASE,
            TerminalInput.mouseButton(from: event.buttonNumber),
            TerminalInput.mods(event.modifierFlags)
        )
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        sendMousePosition(event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard NSEvent.pressedMouseButtons == 0, let surface else { return }
        ghostty_surface_mouse_pos(surface, -1, -1, TerminalInput.mods(event.modifierFlags))
    }

    override func mouseMoved(with event: NSEvent) {
        sendMousePosition(event)
    }

    override func mouseDragged(with event: NSEvent) {
        sendMousePosition(event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        sendMousePosition(event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        sendMousePosition(event)
    }

    private func sendMousePosition(_ event: NSEvent) {
        guard let surface else { return }
        let position = convert(event.locationInWindow, from: nil)
        ghostty_surface_mouse_pos(
            surface,
            position.x,
            frame.height - position.y,
            TerminalInput.mods(event.modifierFlags)
        )
    }

    override func scrollWheel(with event: NSEvent) {
        guard let surface else { return }

        var x = event.scrollingDeltaX
        var y = event.scrollingDeltaY
        let precise = event.hasPreciseScrollingDeltas
        if precise {
            x *= 2
            y *= 2
        }

        ghostty_surface_mouse_scroll(
            surface,
            x,
            y,
            TerminalInput.scrollMods(precision: precise, phase: event.momentumPhase)
        )
    }

    override func pressureChange(with event: NSEvent) {
        guard let surface else { return }
        ghostty_surface_mouse_pressure(surface, UInt32(event.stage), Double(event.pressure))
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: currentCursor)
    }

    func setCursorShape(_ shape: ghostty_action_mouse_shape_e) {
        let cursor: NSCursor
        switch shape {
        case GHOSTTY_MOUSE_SHAPE_DEFAULT:
            cursor = .arrow
        case GHOSTTY_MOUSE_SHAPE_TEXT:
            cursor = .iBeam
        case GHOSTTY_MOUSE_SHAPE_GRAB:
            cursor = .openHand
        case GHOSTTY_MOUSE_SHAPE_GRABBING:
            cursor = .closedHand
        case GHOSTTY_MOUSE_SHAPE_POINTER:
            cursor = .pointingHand
        case GHOSTTY_MOUSE_SHAPE_CROSSHAIR:
            cursor = .crosshair
        case GHOSTTY_MOUSE_SHAPE_NOT_ALLOWED:
            cursor = .operationNotAllowed
        case GHOSTTY_MOUSE_SHAPE_CONTEXT_MENU:
            cursor = .contextualMenu
        case GHOSTTY_MOUSE_SHAPE_VERTICAL_TEXT:
            cursor = .iBeamCursorForVerticalLayout
        case GHOSTTY_MOUSE_SHAPE_W_RESIZE:
            cursor = .resizeLeft
        case GHOSTTY_MOUSE_SHAPE_E_RESIZE:
            cursor = .resizeRight
        case GHOSTTY_MOUSE_SHAPE_N_RESIZE:
            cursor = .resizeUp
        case GHOSTTY_MOUSE_SHAPE_S_RESIZE:
            cursor = .resizeDown
        case GHOSTTY_MOUSE_SHAPE_NS_RESIZE:
            cursor = .resizeUpDown
        case GHOSTTY_MOUSE_SHAPE_EW_RESIZE:
            cursor = .resizeLeftRight
        default:
            return
        }

        currentCursor = cursor
        window?.invalidateCursorRects(for: self)
    }

    func setCursorVisibility(_ visible: Bool) {
        NSCursor.setHiddenUntilMouseMoves(!visible)
    }

    // MARK: - Context menu

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let surface else { return nil }

        switch event.type {
        case .rightMouseDown:
            break
        case .leftMouseDown:
            guard event.modifierFlags.contains(.control) else { return nil }
            guard !ghostty_surface_mouse_captured(surface) else { return nil }
            ghostty_surface_mouse_button(
                surface,
                GHOSTTY_MOUSE_PRESS,
                GHOSTTY_MOUSE_RIGHT,
                TerminalInput.mods(event.modifierFlags)
            )
        default:
            return nil
        }

        let menu = NSMenu()
        let addItem: (String, Selector) -> Void = { title, selector in
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        if ghostty_surface_has_selection(surface) {
            addItem("Copy", #selector(copy(_:)))
        }
        addItem("Paste", #selector(paste(_:)))
        menu.addItem(.separator())
        addItem("Select All", #selector(selectAll(_:)))
        return menu
    }

    @objc func copy(_ sender: Any?) {
        performBindingAction(.copyToClipboard)
    }

    @objc func paste(_ sender: Any?) {
        performBindingAction(.pasteFromClipboard)
    }

    @objc override func selectAll(_ sender: Any?) {
        performBindingAction(.selectAll)
    }

    func increaseFontSize() {
        performBindingAction(.increaseFontSize)
    }

    func decreaseFontSize() {
        performBindingAction(.decreaseFontSize)
    }

    func resetFontSize() {
        performBindingAction(.resetFontSize)
    }

    @discardableResult
    func performBindingAction(_ action: TerminalBindingAction) -> Bool {
        performBindingAction(named: action.rawValue)
    }

    @discardableResult
    func startSearch() -> Bool {
        performBindingAction(named: TerminalSearchBindingAction.startSearch.rawValue)
    }

    @discardableResult
    func search(_ needle: String) -> Bool {
        performBindingAction(named: TerminalSearchBindingAction.search(needle).rawValue)
    }

    @discardableResult
    func navigateSearch(forward: Bool) -> Bool {
        let action: TerminalSearchBindingAction = forward ? .navigateNext : .navigatePrevious
        return performBindingAction(named: action.rawValue)
    }

    @discardableResult
    func endSearch() -> Bool {
        performBindingAction(named: TerminalSearchBindingAction.endSearch.rawValue)
    }

    @discardableResult
    private func performBindingAction(named name: String) -> Bool {
        guard let surface else { return false }
        return TerminalUTF8Action.withUTF8Bytes(name) { pointer, length in
            ghostty_surface_binding_action(surface, pointer, UInt(length))
        }
    }
}

// MARK: - Input translation

private enum TerminalInput {
    static func mods(_ flags: NSEvent.ModifierFlags) -> ghostty_input_mods_e {
        var raw: UInt32 = GHOSTTY_MODS_NONE.rawValue
        if flags.contains(.shift) { raw |= GHOSTTY_MODS_SHIFT.rawValue }
        if flags.contains(.control) { raw |= GHOSTTY_MODS_CTRL.rawValue }
        if flags.contains(.option) { raw |= GHOSTTY_MODS_ALT.rawValue }
        if flags.contains(.command) { raw |= GHOSTTY_MODS_SUPER.rawValue }
        if flags.contains(.capsLock) { raw |= GHOSTTY_MODS_CAPS.rawValue }

        let rawFlags = flags.rawValue
        if rawFlags & UInt(NX_DEVICERSHIFTKEYMASK) != 0 { raw |= GHOSTTY_MODS_SHIFT_RIGHT.rawValue }
        if rawFlags & UInt(NX_DEVICERCTLKEYMASK) != 0 { raw |= GHOSTTY_MODS_CTRL_RIGHT.rawValue }
        if rawFlags & UInt(NX_DEVICERALTKEYMASK) != 0 { raw |= GHOSTTY_MODS_ALT_RIGHT.rawValue }
        if rawFlags & UInt(NX_DEVICERCMDKEYMASK) != 0 { raw |= GHOSTTY_MODS_SUPER_RIGHT.rawValue }
        return ghostty_input_mods_e(raw)
    }

    static func eventModifierFlags(_ mods: ghostty_input_mods_e) -> NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags(rawValue: 0)
        if mods.rawValue & GHOSTTY_MODS_SHIFT.rawValue != 0 { flags.insert(.shift) }
        if mods.rawValue & GHOSTTY_MODS_CTRL.rawValue != 0 { flags.insert(.control) }
        if mods.rawValue & GHOSTTY_MODS_ALT.rawValue != 0 { flags.insert(.option) }
        if mods.rawValue & GHOSTTY_MODS_SUPER.rawValue != 0 { flags.insert(.command) }
        return flags
    }

    static func keyEvent(
        _ event: NSEvent,
        action: ghostty_input_action_e,
        translationMods: NSEvent.ModifierFlags?
    ) -> ghostty_input_key_s {
        var keyEvent = ghostty_input_key_s()
        keyEvent.action = action
        keyEvent.keycode = UInt32(event.keyCode)
        keyEvent.text = nil
        keyEvent.composing = false
        keyEvent.mods = mods(event.modifierFlags)
        keyEvent.consumed_mods = mods(
            (translationMods ?? event.modifierFlags).subtracting([.control, .command])
        )
        keyEvent.unshifted_codepoint = 0

        if event.type == .keyDown || event.type == .keyUp,
           let characters = event.characters(byApplyingModifiers: []),
           let scalar = characters.unicodeScalars.first {
            keyEvent.unshifted_codepoint = scalar.value
        }
        return keyEvent
    }

    static func characters(_ event: NSEvent) -> String? {
        guard let characters = event.characters else { return nil }

        if characters.count == 1, let scalar = characters.unicodeScalars.first {
            if scalar.value < 0x20 {
                return event.characters(byApplyingModifiers: event.modifierFlags.subtracting(.control))
            }
            if scalar.value >= 0xF700 && scalar.value <= 0xF8FF {
                return nil
            }
        }
        return characters
    }

    static func mouseButton(from buttonNumber: Int) -> ghostty_input_mouse_button_e {
        switch buttonNumber {
        case 0: return GHOSTTY_MOUSE_LEFT
        case 1: return GHOSTTY_MOUSE_RIGHT
        case 2: return GHOSTTY_MOUSE_MIDDLE
        case 3: return GHOSTTY_MOUSE_EIGHT
        case 4: return GHOSTTY_MOUSE_NINE
        case 5: return GHOSTTY_MOUSE_SIX
        case 6: return GHOSTTY_MOUSE_SEVEN
        case 7: return GHOSTTY_MOUSE_FOUR
        case 8: return GHOSTTY_MOUSE_FIVE
        case 9: return GHOSTTY_MOUSE_TEN
        case 10: return GHOSTTY_MOUSE_ELEVEN
        default: return GHOSTTY_MOUSE_UNKNOWN
        }
    }

    static func scrollMods(precision: Bool, phase: NSEvent.Phase) -> ghostty_input_scroll_mods_t {
        var raw: Int32 = precision ? 1 : 0
        let momentum: UInt8
        switch phase {
        case .began: momentum = 1
        case .stationary: momentum = 2
        case .changed: momentum = 3
        case .ended: momentum = 4
        case .cancelled: momentum = 5
        case .mayBegin: momentum = 6
        default: momentum = 0
        }
        raw |= Int32(momentum) << 1
        return raw
    }
}

private extension String {
    var keyEventText: String? {
        guard !isEmpty, let scalar = unicodeScalars.first else { return nil }
        guard scalar.value >= 0x20 && scalar.value != 0x7F else { return nil }
        return self
    }
}
