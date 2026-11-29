#if os(macOS)
import AppKit
#endif

/// The payload of a keyboard shortcut — the key with its modifiers — as it
/// travels through settings.
///
/// The key is a Carbon virtual key code, which names the same physical key on
/// macOS and iPadOS. `ShortcutKeyMap` translates it to the character and HID
/// usage each platform needs. The modifier bits are the ones both
/// `NSEvent.ModifierFlags` and `UIKeyModifierFlags` use.
struct HotkeyConfiguration: Codable, Equatable, Sendable {
    var keyCode: UInt32
    var modifierFlags: UInt

    var modifiers: ShortcutModifiers {
        ShortcutModifiers(rawValue: modifierFlags).supportedBits
    }

    var isDisabled: Bool {
        keyCode == 0 && modifierFlags == 0
    }

    init(keyCode: UInt32, modifierFlags: UInt) {
        self.keyCode = keyCode
        self.modifierFlags = modifierFlags
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try container.decodeIfPresent(UInt32.self, forKey: .keyCode) ?? 0
        modifierFlags = try container.decodeIfPresent(UInt.self, forKey: .modifierFlags) ?? 0
    }

    private enum CodingKeys: String, CodingKey {
        case keyCode, modifierFlags
    }
}

#if os(macOS)
extension HotkeyConfiguration {
    var cocoaFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifierFlags)
    }
}
#endif
