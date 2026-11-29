/// The modifier keys of a shortcut, stored in the bit positions AppKit and
/// UIKit already use.
///
/// `NSEvent.ModifierFlags` and `UIKeyModifierFlags` agree on these bits, so a
/// shortcut keeps its exact value across macOS and iPadOS. SwiftUI's
/// `EventModifiers` uses a different layout and converts at the point a key
/// command is built.
struct ShortcutModifiers: OptionSet, Sendable {
    let rawValue: UInt

    static let shift = ShortcutModifiers(rawValue: 1 << 17)
    static let control = ShortcutModifiers(rawValue: 1 << 18)
    static let option = ShortcutModifiers(rawValue: 1 << 19)
    static let command = ShortcutModifiers(rawValue: 1 << 20)

    static let supported: ShortcutModifiers = [.shift, .control, .option, .command]

    init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    /// The modifiers that define a shortcut; device bits such as caps lock or
    /// the numeric keypad do not change its identity.
    var supportedBits: ShortcutModifiers {
        intersection(.supported)
    }
}
