import AppKit
import Carbon

@MainActor
enum ShortcutValidator {
    enum DigitModifierBinding: Equatable {
        case sessionPrimary
        case sessionAlternate
        case enginePrimary
        case engineAlternate

        var target: ShortcutTarget {
            switch self {
            case .sessionPrimary: .sessionDigits(.primary)
            case .sessionAlternate: .sessionDigits(.alternate)
            case .enginePrimary: .engineDigits(.primary)
            case .engineAlternate: .engineDigits(.alternate)
            }
        }
    }

    struct DigitModifierConflict {
        let configuration: HotkeyManager.Configuration
        let actionName: String
    }

    static func allows(configuration: HotkeyManager.Configuration) -> Bool {
        let modifiers = NSEvent.ModifierFlags(rawValue: configuration.modifierFlags)
        let primary = modifiers.intersection([.command, .option, .control, .shift])

        if primary.isEmpty {
            return ShortcutKeyMap.isFunctionKey(configuration.keyCode)
        }

        return conflict(for: configuration, replacing: nil) == nil
    }

    static func hasRequiredModifiers(modifiers: NSEvent.ModifierFlags, keyCode: UInt16) -> Bool {
        let primary = modifiers.intersection([.command, .option, .control, .shift])
        if primary.isEmpty {
            return ShortcutKeyMap.isFunctionKey(UInt32(keyCode))
        }
        return true
    }

    static func digitModifierConflict(
        modifiers rawModifiers: NSEvent.ModifierFlags,
        excluding excludedBinding: DigitModifierBinding
    ) -> DigitModifierConflict? {
        let modifiers = rawModifiers.intersection([.command, .option, .control, .shift])
        let excludedTarget = excludedBinding.target
        let assignments = assignments().filter { $0.target != excludedTarget }

        for keyCode in ShortcutKeyMap.digitKeyCodesInConflictOrder {
            let configuration = HotkeyManager.Configuration(
                keyCode: keyCode,
                modifierFlags: modifiers.rawValue
            )

            if let conflict = ShortcutConflictResolver.conflict(
                for: configuration,
                replacing: excludedTarget,
                assignments: assignments,
                fixedCommands: fixedCommands,
                systemReserved: systemReservedShortcuts,
                matchSpace: .physicalKey
            ) {
                return DigitModifierConflict(
                    configuration: configuration,
                    actionName: conflict.title
                )
            }
        }

        return nil
    }

    /// The conflict a shortcut would have in the current document, ignoring the
    /// assignment it replaces.
    static func conflict(
        for configuration: HotkeyManager.Configuration,
        replacing target: ShortcutTarget?
    ) -> ShortcutConflict? {
        ShortcutConflictResolver.conflict(
            for: configuration,
            replacing: target,
            assignments: assignments(),
            fixedCommands: fixedCommands,
            systemReserved: systemReservedShortcuts,
            matchSpace: .physicalKey
        )
    }

    /// Which assignments the app can register after fixed commands and earlier
    /// assignments claim their keys.
    static func resolution() -> ShortcutResolution {
        ShortcutConflictResolver.resolve(
            assignments: assignments(),
            fixedCommands: fixedCommands,
            systemReserved: systemReservedShortcuts,
            matchSpace: .physicalKey
        )
    }

    static func isDigitKey(_ keyCode: UInt16) -> Bool {
        ShortcutKeyMap.isDigitKey(UInt32(keyCode))
    }

    private static func assignments() -> [ShortcutAssignment] {
        ShortcutConflictResolver.assignments(
            appShortcuts: Settings.shared.appShortcutBindings,
            actions: Settings.shared.customActions,
            engines: Settings.shared.services,
            globalHotkey: Settings.shared.hotkeyConfiguration
        )
    }

    /// Commands Quiper itself owns. Recording a shortcut for anything else that
    /// lands on one of these keys would produce a command the app can never run.
    ///
    /// The modifier sets match what the key monitor and the menu actually
    /// accept, which is why zoom-in claims both the plain and the shifted
    /// equals key: the monitor zooms in on either.
    static let fixedCommands: [ShortcutFixedCommand] = [
        fixed("Settings", [key(kVK_ANSI_Comma, [.command, .shift])]),
        fixed("Inspector", [key(kVK_ANSI_I, [.command, .option])]),
        fixed("Shortcut Help", [key(kVK_ANSI_Slash, [.command, .shift])]),
        fixed("Minimize Overlay", [key(kVK_ANSI_M, [.command, .option])]),
        fixed("Terminal", [key(kVK_Delete, [.command])]),
        fixed("Quit", [
            key(kVK_ANSI_Q, [.command, .control, .shift]),
            key(kVK_ANSI_Q, [.control, .shift])
        ]),
        fixed("Private Browsing", [key(kVK_ANSI_P, [.command])]),
        fixed("Zoom In", [
            key(kVK_ANSI_Equal, [.command]),
            key(kVK_ANSI_Equal, [.command, .shift]),
            key(kVK_ANSI_KeypadPlus, [.command]),
            key(kVK_ANSI_KeypadPlus, [.command, .shift])
        ]),
        fixed("Zoom Out", [
            key(kVK_ANSI_Minus, [.command]),
            key(kVK_ANSI_KeypadMinus, [.command])
        ]),
        fixed("Reset Zoom", [
            key(kVK_Delete, [.command, .shift]),
            key(kVK_ForwardDelete, [.command, .shift])
        ])
    ]

    /// Shortcuts the app or its development fallback registers outside the
    /// settings document, so nothing else may claim them.
    static var systemReservedShortcuts: [HotkeyConfiguration] {
        var reserved: [HotkeyConfiguration] = []
        let overlay = Settings.shared.hotkeyConfiguration
        let overlayModifiers = overlay.modifiers
        let usesOverlayFallback = (RuntimeEnvironment.isXcodeDevelopmentSession
            || Constants.LaunchMode.isTemplateValidationServer)
            && overlay.keyCode == UInt32(kVK_Space)
            && overlayModifiers == [.option]
        if usesOverlayFallback {
            reserved.append(
                key(kVK_Space, [.control])
            )
        }
        return reserved
    }

    private static func fixed(
        _ title: String,
        _ configurations: [HotkeyConfiguration]
    ) -> ShortcutFixedCommand {
        ShortcutFixedCommand(title: title, configurations: configurations)
    }

    private static func key(
        _ keyCode: Int,
        _ modifiers: NSEvent.ModifierFlags
    ) -> HotkeyConfiguration {
        HotkeyConfiguration(
            keyCode: UInt32(keyCode),
            modifierFlags: modifiers.rawValue
        )
    }
}
