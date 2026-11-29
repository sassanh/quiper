/// A physical key, described once for every platform Quiper runs on.
///
/// macOS names keys with Carbon virtual key codes and iOS names them with HID
/// usages. Both also produce a character on a US layout, which is what a
/// SwiftUI `KeyEquivalent` matches. Keeping all three in one table lets a
/// shortcut recorded on either platform resolve to the same physical key on the
/// other.
struct ShortcutKeyDefinition: Sendable {
    /// The Carbon virtual key code macOS reports for the key.
    let keyCode: UInt32
    /// The HID usage iOS reports for the key.
    let hidUsage: UInt32
    /// The character the key produces, unmodified, on a US layout.
    let character: String
    /// How the key is written in a shortcut, such as `A`, `→` or `F5`.
    let label: String
    let kind: Kind

    enum Kind: Equatable, Sendable {
        case key
        case digit(Int)
        case keypadDigit(Int)
        case functionKey
    }
}

extension ShortcutKeyDefinition.Kind {
    var digitValue: Int? {
        switch self {
        case .digit(let value), .keypadDigit(let value): value
        case .key, .functionKey: nil
        }
    }

    var isKeypadDigit: Bool {
        if case .keypadDigit = self { true } else { false }
    }

    var isFunctionKey: Bool {
        if case .functionKey = self { true } else { false }
    }
}

enum ShortcutKeyMap {
    static let all: [ShortcutKeyDefinition] = [
        // Letters
        ShortcutKeyDefinition(keyCode: 0x00, hidUsage: 0x04, character: "a", label: "A", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x0B, hidUsage: 0x05, character: "b", label: "B", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x08, hidUsage: 0x06, character: "c", label: "C", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x02, hidUsage: 0x07, character: "d", label: "D", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x0E, hidUsage: 0x08, character: "e", label: "E", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x03, hidUsage: 0x09, character: "f", label: "F", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x05, hidUsage: 0x0A, character: "g", label: "G", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x04, hidUsage: 0x0B, character: "h", label: "H", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x22, hidUsage: 0x0C, character: "i", label: "I", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x26, hidUsage: 0x0D, character: "j", label: "J", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x28, hidUsage: 0x0E, character: "k", label: "K", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x25, hidUsage: 0x0F, character: "l", label: "L", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x2E, hidUsage: 0x10, character: "m", label: "M", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x2D, hidUsage: 0x11, character: "n", label: "N", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x1F, hidUsage: 0x12, character: "o", label: "O", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x23, hidUsage: 0x13, character: "p", label: "P", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x0C, hidUsage: 0x14, character: "q", label: "Q", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x0F, hidUsage: 0x15, character: "r", label: "R", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x01, hidUsage: 0x16, character: "s", label: "S", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x11, hidUsage: 0x17, character: "t", label: "T", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x20, hidUsage: 0x18, character: "u", label: "U", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x09, hidUsage: 0x19, character: "v", label: "V", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x0D, hidUsage: 0x1A, character: "w", label: "W", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x07, hidUsage: 0x1B, character: "x", label: "X", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x10, hidUsage: 0x1C, character: "y", label: "Y", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x06, hidUsage: 0x1D, character: "z", label: "Z", kind: .key),

        // Top-row digits, in shortcut order (1–9, then 0)
        ShortcutKeyDefinition(keyCode: 0x12, hidUsage: 0x1E, character: "1", label: "1", kind: .digit(1)),
        ShortcutKeyDefinition(keyCode: 0x13, hidUsage: 0x1F, character: "2", label: "2", kind: .digit(2)),
        ShortcutKeyDefinition(keyCode: 0x14, hidUsage: 0x20, character: "3", label: "3", kind: .digit(3)),
        ShortcutKeyDefinition(keyCode: 0x15, hidUsage: 0x21, character: "4", label: "4", kind: .digit(4)),
        ShortcutKeyDefinition(keyCode: 0x17, hidUsage: 0x22, character: "5", label: "5", kind: .digit(5)),
        ShortcutKeyDefinition(keyCode: 0x16, hidUsage: 0x23, character: "6", label: "6", kind: .digit(6)),
        ShortcutKeyDefinition(keyCode: 0x1A, hidUsage: 0x24, character: "7", label: "7", kind: .digit(7)),
        ShortcutKeyDefinition(keyCode: 0x1C, hidUsage: 0x25, character: "8", label: "8", kind: .digit(8)),
        ShortcutKeyDefinition(keyCode: 0x19, hidUsage: 0x26, character: "9", label: "9", kind: .digit(9)),
        ShortcutKeyDefinition(keyCode: 0x1D, hidUsage: 0x27, character: "0", label: "0", kind: .digit(0)),

        // Punctuation
        ShortcutKeyDefinition(keyCode: 0x0A, hidUsage: 0x64, character: "§", label: "§", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x18, hidUsage: 0x2E, character: "=", label: "=", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x1B, hidUsage: 0x2D, character: "-", label: "-", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x1E, hidUsage: 0x30, character: "]", label: "]", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x21, hidUsage: 0x2F, character: "[", label: "[", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x27, hidUsage: 0x34, character: "'", label: "'", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x29, hidUsage: 0x33, character: ";", label: ";", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x2A, hidUsage: 0x31, character: "\\", label: "\\", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x2B, hidUsage: 0x36, character: ",", label: ",", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x2C, hidUsage: 0x38, character: "/", label: "/", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x2F, hidUsage: 0x37, character: ".", label: ".", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x32, hidUsage: 0x35, character: "`", label: "`", kind: .key),

        // Whitespace and editing
        ShortcutKeyDefinition(keyCode: 0x24, hidUsage: 0x28, character: "\r", label: "↩", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x30, hidUsage: 0x2B, character: "\t", label: "Tab", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x31, hidUsage: 0x2C, character: " ", label: "Space", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x33, hidUsage: 0x2A, character: "\u{8}", label: "Delete", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x35, hidUsage: 0x29, character: "\u{1B}", label: "⎋", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x75, hidUsage: 0x4C, character: "\u{F728}", label: "⌦", kind: .key),

        // Navigation
        ShortcutKeyDefinition(keyCode: 0x7E, hidUsage: 0x52, character: "\u{F700}", label: "↑", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x7D, hidUsage: 0x51, character: "\u{F701}", label: "↓", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x7B, hidUsage: 0x50, character: "\u{F702}", label: "←", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x7C, hidUsage: 0x4F, character: "\u{F703}", label: "→", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x73, hidUsage: 0x4A, character: "\u{F729}", label: "Home", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x77, hidUsage: 0x4D, character: "\u{F72B}", label: "End", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x74, hidUsage: 0x4B, character: "\u{F72C}", label: "Page Up", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x79, hidUsage: 0x4E, character: "\u{F72D}", label: "Page Down", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x72, hidUsage: 0x75, character: "\u{F746}", label: "Help", kind: .key),

        // Function keys. macOS defines Carbon key codes through F20; keyboards
        // that report F21–F24 have no portable key code to store.
        ShortcutKeyDefinition(keyCode: 0x7A, hidUsage: 0x3A, character: "\u{F704}", label: "F1", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x78, hidUsage: 0x3B, character: "\u{F705}", label: "F2", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x63, hidUsage: 0x3C, character: "\u{F706}", label: "F3", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x76, hidUsage: 0x3D, character: "\u{F707}", label: "F4", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x60, hidUsage: 0x3E, character: "\u{F708}", label: "F5", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x61, hidUsage: 0x3F, character: "\u{F709}", label: "F6", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x62, hidUsage: 0x40, character: "\u{F70A}", label: "F7", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x64, hidUsage: 0x41, character: "\u{F70B}", label: "F8", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x65, hidUsage: 0x42, character: "\u{F70C}", label: "F9", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x6D, hidUsage: 0x43, character: "\u{F70D}", label: "F10", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x67, hidUsage: 0x44, character: "\u{F70E}", label: "F11", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x6F, hidUsage: 0x45, character: "\u{F70F}", label: "F12", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x69, hidUsage: 0x68, character: "\u{F710}", label: "F13", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x6B, hidUsage: 0x69, character: "\u{F711}", label: "F14", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x71, hidUsage: 0x6A, character: "\u{F712}", label: "F15", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x6A, hidUsage: 0x6B, character: "\u{F713}", label: "F16", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x40, hidUsage: 0x6C, character: "\u{F714}", label: "F17", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x4F, hidUsage: 0x6D, character: "\u{F715}", label: "F18", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x50, hidUsage: 0x6E, character: "\u{F716}", label: "F19", kind: .functionKey),
        ShortcutKeyDefinition(keyCode: 0x5A, hidUsage: 0x6F, character: "\u{F717}", label: "F20", kind: .functionKey),

        // Keypad
        ShortcutKeyDefinition(keyCode: 0x47, hidUsage: 0x53, character: "\u{F73A}", label: "Clear", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x4B, hidUsage: 0x54, character: "/", label: "/", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x43, hidUsage: 0x55, character: "*", label: "*", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x4E, hidUsage: 0x56, character: "-", label: "-", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x45, hidUsage: 0x57, character: "+", label: "+", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x4C, hidUsage: 0x58, character: "\r", label: "Enter", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x53, hidUsage: 0x59, character: "1", label: "1", kind: .keypadDigit(1)),
        ShortcutKeyDefinition(keyCode: 0x54, hidUsage: 0x5A, character: "2", label: "2", kind: .keypadDigit(2)),
        ShortcutKeyDefinition(keyCode: 0x55, hidUsage: 0x5B, character: "3", label: "3", kind: .keypadDigit(3)),
        ShortcutKeyDefinition(keyCode: 0x56, hidUsage: 0x5C, character: "4", label: "4", kind: .keypadDigit(4)),
        ShortcutKeyDefinition(keyCode: 0x57, hidUsage: 0x5D, character: "5", label: "5", kind: .keypadDigit(5)),
        ShortcutKeyDefinition(keyCode: 0x58, hidUsage: 0x5E, character: "6", label: "6", kind: .keypadDigit(6)),
        ShortcutKeyDefinition(keyCode: 0x59, hidUsage: 0x5F, character: "7", label: "7", kind: .keypadDigit(7)),
        ShortcutKeyDefinition(keyCode: 0x5B, hidUsage: 0x60, character: "8", label: "8", kind: .keypadDigit(8)),
        ShortcutKeyDefinition(keyCode: 0x5C, hidUsage: 0x61, character: "9", label: "9", kind: .keypadDigit(9)),
        ShortcutKeyDefinition(keyCode: 0x52, hidUsage: 0x62, character: "0", label: "0", kind: .keypadDigit(0)),
        ShortcutKeyDefinition(keyCode: 0x41, hidUsage: 0x63, character: ".", label: ".", kind: .key),
        ShortcutKeyDefinition(keyCode: 0x51, hidUsage: 0x67, character: "=", label: "=", kind: .key)
    ]

    static func definition(forKeyCode keyCode: UInt32) -> ShortcutKeyDefinition? {
        byKeyCode[keyCode]
    }

    static func definition(forHIDUsage hidUsage: UInt32) -> ShortcutKeyDefinition? {
        byHIDUsage[hidUsage]
    }

    static func definition(forCharacter character: String) -> ShortcutKeyDefinition? {
        byCharacter[normalized(character)]
    }

    static func label(forKeyCode keyCode: UInt32) -> String? {
        byKeyCode[keyCode]?.label
    }

    static func character(forKeyCode keyCode: UInt32) -> String? {
        byKeyCode[keyCode]?.character
    }

    static func character(forHIDUsage hidUsage: UInt32) -> String? {
        byHIDUsage[hidUsage]?.character
    }

    static func keyCode(forCharacter character: String) -> UInt32? {
        byCharacter[normalized(character)]?.keyCode
    }

    /// The key code for a character the table must contain, such as a key named
    /// by a default. A missing definition is a programming error.
    static func knownKeyCode(forCharacter character: String) -> UInt32 {
        guard let keyCode = keyCode(forCharacter: character) else {
            preconditionFailure("No key definition for \(character)")
        }
        return keyCode
    }

    static func topRowKeyCode(forDigit digit: Int) -> UInt32? {
        all.first { $0.kind == .digit(digit) }?.keyCode
    }

    static func digitValue(forKeyCode keyCode: UInt32) -> Int? {
        byKeyCode[keyCode]?.kind.digitValue
    }

    static func isDigitKey(_ keyCode: UInt32) -> Bool {
        digitValue(forKeyCode: keyCode) != nil
    }

    static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        byKeyCode[keyCode]?.kind.isFunctionKey == true
    }

    /// Every digit key, top row first, so a conflict names the familiar key
    /// before its keypad twin.
    static let digitKeyCodesInConflictOrder: [UInt32] = all
        .filter { $0.kind.digitValue != nil }
        .sorted { lhs, rhs in
            if lhs.kind.isKeypadDigit != rhs.kind.isKeypadDigit {
                return !lhs.kind.isKeypadDigit
            }
            return conflictOrder(lhs.kind.digitValue) < conflictOrder(rhs.kind.digitValue)
        }
        .map(\.keyCode)

    private static func conflictOrder(_ digit: Int?) -> Int {
        switch digit {
        case .none: Int.max
        case 0: 10
        case let value?: value
        }
    }

    private static func normalized(_ character: String) -> String {
        character.count == 1 ? character.lowercased() : character
    }

    private static let byKeyCode: [UInt32: ShortcutKeyDefinition] = {
        var result: [UInt32: ShortcutKeyDefinition] = [:]
        for definition in all {
            assert(result[definition.keyCode] == nil, "Duplicate key code \(definition.keyCode)")
            result[definition.keyCode] = definition
        }
        return result
    }()

    private static let byHIDUsage: [UInt32: ShortcutKeyDefinition] = {
        var result: [UInt32: ShortcutKeyDefinition] = [:]
        for definition in all {
            assert(result[definition.hidUsage] == nil, "Duplicate HID usage \(definition.hidUsage)")
            result[definition.hidUsage] = definition
        }
        return result
    }()

    /// Keypad keys share characters with the rest of the keyboard, so the first
    /// definition in table order wins; only the key code survives that lookup.
    private static let byCharacter: [String: ShortcutKeyDefinition] = {
        var result: [String: ShortcutKeyDefinition] = [:]
        for definition in all where result[definition.character] == nil {
            result[definition.character] = definition
        }
        return result
    }()
}
