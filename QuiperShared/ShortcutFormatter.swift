/// Writes a shortcut the way Apple's menus do: the modifier symbols followed by
/// the key, with no spaces between them.
enum ShortcutFormatter {
    static func string(for configuration: HotkeyConfiguration) -> String {
        if configuration.isDisabled {
            return "Disabled"
        }
        return string(
            for: configuration.modifiers,
            keyCode: UInt16(configuration.keyCode),
            characters: nil
        )
    }

    static func string(for modifiers: ShortcutModifiers, digit: Int) -> String {
        guard let keyCode = ShortcutKeyMap.topRowKeyCode(forDigit: digit) else { return "" }
        return string(for: modifiers, keyCode: UInt16(keyCode), characters: nil)
    }

    static func string(
        for modifiers: ShortcutModifiers,
        keyCode: UInt16,
        characters: String?
    ) -> String {
        modifierSymbols(modifiers) + keyName(for: keyCode, fallback: characters)
    }

    static func modifierSymbols(_ modifiers: ShortcutModifiers) -> String {
        var string = ""
        if modifiers.contains(.control) { string += "⌃" }
        if modifiers.contains(.option) { string += "⌥" }
        if modifiers.contains(.shift) { string += "⇧" }
        if modifiers.contains(.command) { string += "⌘" }
        return string
    }

    private static func keyName(for keyCode: UInt16, fallback: String?) -> String {
        if let label = ShortcutKeyMap.label(forKeyCode: UInt32(keyCode)) {
            return label
        }
        if let fallback, let scalar = fallback.uppercased().first, scalar.isLetter || scalar.isNumber {
            return String(scalar)
        }
        return "Key \(keyCode)"
    }
}

#if os(macOS)
import AppKit

extension ShortcutFormatter {
    static func string(
        for modifiers: NSEvent.ModifierFlags,
        keyCode: UInt16,
        characters: String?
    ) -> String {
        string(
            for: ShortcutModifiers(rawValue: modifiers.rawValue),
            keyCode: keyCode,
            characters: characters
        )
    }

    static func string(for modifierFlags: UInt, digit: Int) -> String {
        string(for: ShortcutModifiers(rawValue: modifierFlags), digit: digit)
    }
}
#endif
