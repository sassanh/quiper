/// The per-app shortcut bindings persisted with the settings — the payload
/// only; the listener machinery that registers them lives in the app.
struct AppShortcutBindings: Codable, Equatable, Sendable {
    enum Key: String, CaseIterable, Codable, Identifiable {
        case nextSession
        case previousSession
        case nextService
        case previousService
        case lockCurrentEngine

        var id: String { rawValue }
    }

    enum ModifierGroup {
        case sessionDigits
        case serviceDigitsPrimary
        case serviceDigitsSecondary
    }

    var nextSession: HotkeyConfiguration
    var previousSession: HotkeyConfiguration
    var nextService: HotkeyConfiguration
    var previousService: HotkeyConfiguration
    var lockCurrentEngine: HotkeyConfiguration
    var alternateNextSession: HotkeyConfiguration?
    var alternatePreviousSession: HotkeyConfiguration?
    var alternateNextService: HotkeyConfiguration?
    var alternatePreviousService: HotkeyConfiguration?
    var alternateLockCurrentEngine: HotkeyConfiguration?
    var sessionDigitsModifiers: UInt
    var sessionDigitsAlternateModifiers: UInt?
    var serviceDigitsModifiers: UInt?
    var serviceDigitsPrimaryModifiers: UInt
    var serviceDigitsSecondaryModifiers: UInt?

    private enum CodingKeys: String, CodingKey {
        case nextSession, previousSession, nextService, previousService, lockCurrentEngine
        case alternateNextSession, alternatePreviousSession, alternateNextService, alternatePreviousService, alternateLockCurrentEngine
        case sessionDigitsModifiers, sessionDigitsAlternateModifiers
        case serviceDigitsModifiers, serviceDigitsPrimaryModifiers, serviceDigitsSecondaryModifiers
    }

    static let defaults = AppShortcutBindings(
        nextSession: HotkeyConfiguration(
            keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: "\u{F703}"),
            modifierFlags: ShortcutModifiers([.command, .shift]).rawValue
        ),
        previousSession: HotkeyConfiguration(
            keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: "\u{F702}"),
            modifierFlags: ShortcutModifiers([.command, .shift]).rawValue
        ),
        nextService: HotkeyConfiguration(
            keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: "\u{F703}"),
            modifierFlags: ShortcutModifiers([.command, .control]).rawValue
        ),
        previousService: HotkeyConfiguration(
            keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: "\u{F702}"),
            modifierFlags: ShortcutModifiers([.command, .control]).rawValue
        ),
        lockCurrentEngine: HotkeyConfiguration(
            keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: "l"),
            modifierFlags: ShortcutModifiers([.command, .option]).rawValue
        ),
        alternateNextSession: nil,
        alternatePreviousSession: nil,
        alternateNextService: nil,
        alternatePreviousService: nil,
        alternateLockCurrentEngine: nil,
        sessionDigitsModifiers: ShortcutModifiers.command.rawValue,
        sessionDigitsAlternateModifiers: nil,
        serviceDigitsModifiers: nil,
        serviceDigitsPrimaryModifiers: ShortcutModifiers([.command, .control]).rawValue,
        serviceDigitsSecondaryModifiers: nil
    )

    func configuration(for key: Key) -> HotkeyConfiguration {
        switch key {
        case .nextSession: return nextSession
        case .previousSession: return previousSession
        case .nextService: return nextService
        case .previousService: return previousService
        case .lockCurrentEngine: return lockCurrentEngine
        }
    }

    func alternateConfiguration(for key: Key) -> HotkeyConfiguration? {
        switch key {
        case .nextSession: return alternateNextSession
        case .previousSession: return alternatePreviousSession
        case .nextService: return alternateNextService
        case .previousService: return alternatePreviousService
        case .lockCurrentEngine: return alternateLockCurrentEngine
        }
    }

    func defaultConfiguration(for key: Key) -> HotkeyConfiguration {
        AppShortcutBindings.defaults.configuration(for: key)
    }

    mutating func setConfiguration(_ configuration: HotkeyConfiguration, for key: Key) {
        switch key {
        case .nextSession: nextSession = configuration
        case .previousSession: previousSession = configuration
        case .nextService: nextService = configuration
        case .previousService: previousService = configuration
        case .lockCurrentEngine: lockCurrentEngine = configuration
        }
    }

    mutating func setAlternateConfiguration(_ configuration: HotkeyConfiguration?, for key: Key) {
        switch key {
        case .nextSession: alternateNextSession = configuration
        case .previousSession: alternatePreviousSession = configuration
        case .nextService: alternateNextService = configuration
        case .previousService: alternatePreviousService = configuration
        case .lockCurrentEngine: alternateLockCurrentEngine = configuration
        }
    }
}

extension AppShortcutBindings {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        nextSession = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .nextSession) ?? AppShortcutBindings.defaults.nextSession
        previousSession = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .previousSession) ?? AppShortcutBindings.defaults.previousSession
        nextService = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .nextService) ?? AppShortcutBindings.defaults.nextService
        previousService = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .previousService) ?? AppShortcutBindings.defaults.previousService
        lockCurrentEngine = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .lockCurrentEngine) ?? AppShortcutBindings.defaults.lockCurrentEngine
        alternateNextSession = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .alternateNextSession)
        alternatePreviousSession = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .alternatePreviousSession)
        alternateNextService = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .alternateNextService)
        alternatePreviousService = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .alternatePreviousService)
        alternateLockCurrentEngine = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .alternateLockCurrentEngine)
        sessionDigitsModifiers = try container.decodeIfPresent(UInt.self, forKey: .sessionDigitsModifiers) ?? AppShortcutBindings.defaults.sessionDigitsModifiers
        sessionDigitsAlternateModifiers = try container.decodeIfPresent(UInt.self, forKey: .sessionDigitsAlternateModifiers)
        serviceDigitsModifiers = try container.decodeIfPresent(UInt.self, forKey: .serviceDigitsModifiers)
        serviceDigitsPrimaryModifiers = try container.decodeIfPresent(UInt.self, forKey: .serviceDigitsPrimaryModifiers) ?? AppShortcutBindings.defaults.serviceDigitsPrimaryModifiers
        serviceDigitsSecondaryModifiers = try container.decodeIfPresent(UInt.self, forKey: .serviceDigitsSecondaryModifiers)
    }
}
