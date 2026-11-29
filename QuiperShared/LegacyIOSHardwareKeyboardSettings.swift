import Foundation

/// The iPadOS keyboard settings written before shortcuts moved into the shared
/// shortcut fields, kept only for decoding.
///
/// A stored payload either folds into `AppShortcutBindings`, engine activation
/// shortcuts, and action shortcuts, or reports that this build cannot interpret
/// it. In the second case the caller keeps the payload verbatim so a newer build
/// can still read it.
struct LegacyIOSHardwareKeyboardSettings {
    static let currentVersion = 1

    enum Command: String, CaseIterable, Decodable {
        case nextSession
        case previousSession
        case nextEngine
        case previousEngine
        case lockCurrentEngine
    }

    struct FoldedShortcuts {
        let appShortcuts: AppShortcutBindings
        let actionShortcuts: [UUID: HotkeyConfiguration]
        let engineShortcuts: [UUID: HotkeyConfiguration]
    }

    enum DecodingError: Error {
        case unsupportedVersion(Int)
        case unmappableKey(String)
    }

    struct Shortcut: Decodable, Equatable, Sendable {
        var input: String
        var modifiers: Modifiers

        func configuration() throws -> HotkeyConfiguration {
            guard let keyCode = ShortcutKeyMap.keyCode(forCharacter: input) else {
                throw DecodingError.unmappableKey(input)
            }
            return HotkeyConfiguration(
                keyCode: keyCode,
                modifierFlags: modifiers.canonical.rawValue
            )
        }
    }

    struct DualShortcut: Decodable, Equatable, Sendable {
        var primary: Shortcut?
        var alternate: Shortcut?

        init(primary: Shortcut? = nil, alternate: Shortcut? = nil) {
            self.primary = primary
            self.alternate = alternate
        }
    }

    /// The legacy modifier bits, which are unrelated to the bits the shared
    /// model stores.
    struct Modifiers: OptionSet, Decodable, Equatable, Sendable {
        let rawValue: UInt8

        static let command = Modifiers(rawValue: 1 << 0)
        static let option = Modifiers(rawValue: 1 << 1)
        static let control = Modifiers(rawValue: 1 << 2)
        static let shift = Modifiers(rawValue: 1 << 3)

        init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            rawValue = try container.decode(UInt8.self)
        }

        var canonical: ShortcutModifiers {
            var result: ShortcutModifiers = []
            if contains(.command) { result.insert(.command) }
            if contains(.option) { result.insert(.option) }
            if contains(.control) { result.insert(.control) }
            if contains(.shift) { result.insert(.shift) }
            return result
        }
    }

    struct DualModifiers: Decodable, Equatable, Sendable {
        var primary: Modifiers?
        var alternate: Modifiers?

        init(primary: Modifiers? = nil, alternate: Modifiers? = nil) {
            self.primary = primary
            self.alternate = alternate
        }
    }

    /// Distinguishes an unconfigured item from one whose default shortcut the
    /// user deliberately cleared.
    struct ShortcutOverride: Decodable, Equatable, Sendable {
        var shortcut: Shortcut?
    }

    let version: Int
    let commandBindings: [Command: DualShortcut]
    let sessionDigitModifiers: DualModifiers
    let engineDigitModifiers: DualModifiers
    let actionBindings: [UUID: ShortcutOverride]
    let engineBindings: [UUID: ShortcutOverride]
}

extension LegacyIOSHardwareKeyboardSettings: Decodable {
    private enum CodingKeys: String, CodingKey {
        case version
        case commandBindings
        case sessionDigitModifiers
        case engineDigitModifiers
        case actionBindings
        case engineBindings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedVersion = try container.decodeIfPresent(Int.self, forKey: .version)
        version = decodedVersion ?? Self.currentVersion
        guard version <= Self.currentVersion else {
            throw DecodingError.unsupportedVersion(version)
        }

        var bindings = Self.defaultCommandBindings
        let decodedBindings = try container.decodeIfPresent(
            [Command: DualShortcut].self,
            forKey: .commandBindings
        ) ?? [:]
        bindings.merge(decodedBindings) { _, decoded in decoded }
        commandBindings = bindings

        sessionDigitModifiers = try container.decodeIfPresent(
            DualModifiers.self,
            forKey: .sessionDigitModifiers
        ) ?? DualModifiers(primary: .command)
        engineDigitModifiers = try container.decodeIfPresent(
            DualModifiers.self,
            forKey: .engineDigitModifiers
        ) ?? DualModifiers(primary: [.command, .control])
        actionBindings = try container.decodeIfPresent(
            [UUID: ShortcutOverride].self,
            forKey: .actionBindings
        ) ?? Self.defaultActionBindings
        engineBindings = try container.decodeIfPresent(
            [UUID: ShortcutOverride].self,
            forKey: .engineBindings
        ) ?? [:]
    }
}

extension LegacyIOSHardwareKeyboardSettings {
    /// The current shared value for a shortcut the legacy settings recorded, or
    /// `nil` when the legacy settings cannot express it.
    static func fold(_ payload: JSONValue) -> FoldedShortcuts? {
        guard let data = try? JSONEncoder().encode(payload),
              let legacy = try? JSONDecoder().decode(Self.self, from: data) else {
            return nil
        }
        return try? legacy.foldedShortcuts()
    }

    private func foldedShortcuts() throws -> FoldedShortcuts {
        var appShortcuts = AppShortcutBindings.defaults

        for command in Command.allCases {
            let binding = commandBindings[command] ?? DualShortcut()
            let primary = try binding.primary.map { try $0.configuration() }
            let alternate = try binding.alternate.map { try $0.configuration() }
            appShortcuts.setConfiguration(primary ?? Self.disabledShortcut, for: command.key)
            appShortcuts.setAlternateConfiguration(alternate, for: command.key)
        }

        appShortcuts.sessionDigitsModifiers = sessionDigitModifiers.primary?.canonical.rawValue ?? 0
        appShortcuts.sessionDigitsAlternateModifiers = sessionDigitModifiers.alternate?.canonical.rawValue
        appShortcuts.serviceDigitsPrimaryModifiers = engineDigitModifiers.primary?.canonical.rawValue ?? 0
        appShortcuts.serviceDigitsSecondaryModifiers = engineDigitModifiers.alternate?.canonical.rawValue

        // An action stored with a nil shortcut was deliberately cleared, so it
        // contributes no entry; an action missing from the payload keeps
        // whatever the shared fields already carry.
        var actionShortcuts: [UUID: HotkeyConfiguration] = [:]
        for (actionID, override) in actionBindings {
            guard let shortcut = override.shortcut else { continue }
            actionShortcuts[actionID] = try shortcut.configuration()
        }

        var engineShortcuts: [UUID: HotkeyConfiguration] = [:]
        for (engineID, override) in engineBindings {
            guard let shortcut = override.shortcut else { continue }
            engineShortcuts[engineID] = try shortcut.configuration()
        }

        return FoldedShortcuts(
            appShortcuts: appShortcuts,
            actionShortcuts: actionShortcuts,
            engineShortcuts: engineShortcuts
        )
    }

    private static let disabledShortcut = HotkeyConfiguration(keyCode: 0, modifierFlags: 0)

    private static let leftArrowInput = "\u{F702}"
    private static let rightArrowInput = "\u{F703}"

    private static let defaultCommandBindings: [Command: DualShortcut] = [
        .nextSession: DualShortcut(
            primary: Shortcut(input: rightArrowInput, modifiers: [.command, .shift])
        ),
        .previousSession: DualShortcut(
            primary: Shortcut(input: leftArrowInput, modifiers: [.command, .shift])
        ),
        .nextEngine: DualShortcut(
            primary: Shortcut(input: rightArrowInput, modifiers: [.command, .control])
        ),
        .previousEngine: DualShortcut(
            primary: Shortcut(input: leftArrowInput, modifiers: [.command, .control])
        ),
        .lockCurrentEngine: DualShortcut(
            primary: Shortcut(input: "l", modifiers: [.command, .option])
        )
    ]

    private static let defaultActionBindings: [UUID: ShortcutOverride] = [
        DefaultEngineDefinitions.newSessionActionID:
            ShortcutOverride(shortcut: Shortcut(input: "n", modifiers: .command)),
        DefaultEngineDefinitions.newTemporarySessionActionID:
            ShortcutOverride(shortcut: Shortcut(input: "n", modifiers: [.command, .shift])),
        DefaultEngineDefinitions.shareActionID:
            ShortcutOverride(shortcut: Shortcut(input: "s", modifiers: [.command, .shift])),
        DefaultEngineDefinitions.historyActionID:
            ShortcutOverride(shortcut: Shortcut(input: "h", modifiers: [.command, .shift])),
        DefaultEngineDefinitions.openSettingsActionID:
            ShortcutOverride(shortcut: Shortcut(input: ",", modifiers: .command))
    ]
}

private extension LegacyIOSHardwareKeyboardSettings.Command {
    var key: AppShortcutBindings.Key {
        switch self {
        case .nextSession: .nextSession
        case .previousSession: .previousSession
        case .nextEngine: .nextService
        case .previousEngine: .previousService
        case .lockCurrentEngine: .lockCurrentEngine
        }
    }
}
