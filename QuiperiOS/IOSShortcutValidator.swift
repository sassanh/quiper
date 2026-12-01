import Foundation

/// The shortcut being recorded, so validation ignores the assignment the new
/// value replaces.
typealias IOSShortcutTarget = ShortcutTarget

enum IOSShortcutValidationError: LocalizedError, Equatable {
    case modifierRequired
    case systemReserved
    case fixedCommand(String)
    case duplicate(String)
    case digitGroupConflict(String)
    case unsupportedKey
    case requiresNoShift

    var errorDescription: String? {
        switch self {
        case .modifierRequired:
            "Add Command, Option, or Control to this key."
        case .systemReserved:
            "That shortcut is reserved by iOS or iPadOS."
        case .fixedCommand(let title):
            "That shortcut is fixed for \(title)."
        case .duplicate(let title):
            "That shortcut is already assigned to \(title)."
        case .digitGroupConflict(let title):
            "One or more digit shortcuts conflict with \(title)."
        case .unsupportedKey:
            "That key isn't supported on iPad."
        case .requiresNoShift:
            "Record this shortcut without Shift. Shift is used to lock all protected engines."
        }
    }
}

/// Checks a recorded shortcut against the commands iPadOS reserves, the fixed
/// Quiper commands, and every other configured assignment.
///
/// iPadOS matches key commands by the character a key produces, so this
/// validator compares in that same space. A keypad digit and a top-row digit
/// are one shortcut here even though they carry different key codes.
enum IOSShortcutValidator {
    static func validate(
        _ configuration: HotkeyConfiguration,
        replacing target: ShortcutTarget,
        appShortcuts: AppShortcutBindings,
        actions: [CustomAction],
        engines: [Service]
    ) -> IOSShortcutValidationError? {
        let normalizedConfiguration = ShortcutConflictResolver.normalized(configuration)
        let applicationModifiers = normalizedConfiguration.modifiers.intersection(
            [.command, .option, .control]
        )
        if applicationModifiers.isEmpty
            && !ShortcutKeyMap.isFunctionKey(normalizedConfiguration.keyCode) {
            return .modifierRequired
        }
        if normalizedConfiguration.modifiers.contains([.control, .option]) {
            return .systemReserved
        }
        guard let conflict = ShortcutConflictResolver.conflict(
            for: normalizedConfiguration,
            replacing: target,
            assignments: ShortcutConflictResolver.assignments(
                appShortcuts: appShortcuts,
                actions: actions,
                engines: engines
            ),
            fixedCommands: fixedCommands,
            systemReserved: systemReservedShortcuts,
            matchSpace: .character
        ) else {
            return nil
        }
        return error(for: conflict)
    }

    static func validateDigitModifiers(
        _ modifiers: ShortcutModifiers,
        replacing target: ShortcutTarget,
        appShortcuts: AppShortcutBindings,
        actions: [CustomAction],
        engines: [Service]
    ) -> IOSShortcutValidationError? {
        let modifiers = modifiers.supportedBits
        guard !modifiers.isEmpty else { return .modifierRequired }
        for slot in SessionSlots.range {
            let configuration = HotkeyConfiguration(
                keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: SessionSlots.label(for: slot)),
                modifierFlags: modifiers.rawValue
            )
            if let issue = validate(
                configuration,
                replacing: target,
                appShortcuts: appShortcuts,
                actions: actions,
                engines: engines
            ) {
                switch issue {
                case .fixedCommand(let title), .duplicate(let title):
                    return .digitGroupConflict(title)
                default:
                    return issue
                }
            }
        }
        return nil
    }

    /// Which assignments the Quiper menu can register after fixed commands and
    /// earlier assignments claim their keys.
    static func resolution(
        appShortcuts: AppShortcutBindings,
        actions: [CustomAction],
        engines: [Service]
    ) -> ShortcutResolution {
        ShortcutConflictResolver.resolve(
            assignments: ShortcutConflictResolver.assignments(
                appShortcuts: appShortcuts,
                actions: actions,
                engines: engines
            ),
            fixedCommands: fixedCommands,
            systemReserved: systemReservedShortcuts,
            matchSpace: .character
        )
    }

    static let fixedCommands: [ShortcutFixedCommand] = IOSFixedCommand.all.map {
        ShortcutFixedCommand(title: $0.title, configurations: [$0.configuration])
    }

    private static func error(for conflict: ShortcutConflict) -> IOSShortcutValidationError {
        switch conflict.kind {
        case .systemReserved:
            .systemReserved
        case .fixedCommand(let title):
            .fixedCommand(title)
        case .duplicate(let title):
            .duplicate(title)
        case .unsupportedKey:
            .unsupportedKey
        case .requiresNoShift:
            .requiresNoShift
        }
    }

    private static let systemReservedShortcuts: [HotkeyConfiguration] = [
        // iPadOS 26 and later give the app menu these keys: Settings, Hide, and
        // Hide Others. A command that claims one of them makes the system drop
        // the entire Quiper menu, key equivalents included, so nothing else
        // may own them.
        configuration(",", .command),
        configuration("h", .command),
        configuration("h", [.command, .option]),
        configuration(" ", .command),
        configuration("\t", .command),
        configuration("d", [.command, .option]),
        configuration("3", [.command, .shift]),
        configuration("4", [.command, .shift]),
        configuration("5", [.command, .shift]),
        configuration(" ", .control)
    ]

    private static func configuration(
        _ character: String,
        _ modifiers: ShortcutModifiers
    ) -> HotkeyConfiguration {
        HotkeyConfiguration(
            keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: character),
            modifierFlags: modifiers.rawValue
        )
    }
}
