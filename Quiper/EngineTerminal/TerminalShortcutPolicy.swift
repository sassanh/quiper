import AppKit
import Carbon

/// Page-scoped command shortcuts while a terminal owns the focused keyboard.
/// Page zoom keys zoom the terminal font instead, and shortcuts that only
/// make sense for a web page become no-ops so they never reach the page
/// underneath the terminal overlay. Returning `nil` leaves the shortcut on
/// its normal path (global shortcuts, find bar, or the terminal itself).
nonisolated enum TerminalShortcutPolicy {
    enum Action: Equatable {
        case suppress
        case increaseFontSize
        case decreaseFontSize
        case resetFontSize
    }

    static func action(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags
    ) -> Action? {
        let modifiers = modifiers.intersection([.command, .option, .control, .shift])
        guard modifiers.contains(.command) else { return nil }

        if modifiers.contains(.option) || modifiers.contains(.control) {
            switch Int(keyCode) {
            case kVK_ANSI_I, kVK_ANSI_R:
                return .suppress
            default:
                return nil
            }
        }

        switch Int(keyCode) {
        case kVK_ANSI_R, kVK_ANSI_Y:
            return .suppress
        case kVK_ANSI_L:
            return modifiers.contains(.shift) ? .suppress : nil
        case kVK_ANSI_Equal, kVK_ANSI_KeypadPlus:
            return .increaseFontSize
        case kVK_ANSI_Minus, kVK_ANSI_KeypadMinus:
            return .decreaseFontSize
        case kVK_Delete, kVK_ForwardDelete:
            return modifiers.contains(.shift) ? .resetFontSize : nil
        default:
            return nil
        }
    }
}
