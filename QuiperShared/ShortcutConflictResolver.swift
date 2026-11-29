import Foundation

/// The command a validation or registration pass is checking, so the pass can
/// ignore the assignment the new value replaces.
enum ShortcutTarget: Hashable, Sendable {
    enum Variant: String, Hashable, Sendable {
        case primary
        case alternate
    }

    case appShortcut(AppShortcutBindings.Key, Variant)
    case sessionDigits(Variant)
    case engineDigits(Variant)
    case action(UUID)
    case engine(UUID)
    case globalShortcut

    var isLockCurrentEngine: Bool {
        if case .appShortcut(.lockCurrentEngine, _) = self { true } else { false }
    }
}

/// One key combination an assignment claims, and the command name to use when
/// another shortcut collides with it.
struct ShortcutClaim: Equatable, Sendable {
    let configuration: HotkeyConfiguration
    let title: String
}

/// A stored shortcut and every key it claims.
///
/// One assignment can own several keys: a digit group claims the top row and
/// the keypad, and locking the current engine also claims its Shift variant,
/// which locks all protected engines. Resolving assignments as whole units
/// keeps a command that owns several keys either fully available or clearly
/// reported as unavailable.
struct ShortcutAssignment: Equatable, Sendable {
    let target: ShortcutTarget
    let claims: [ShortcutClaim]

    var title: String {
        claims.first?.title ?? ""
    }

    var primaryConfiguration: HotkeyConfiguration? {
        claims.first?.configuration
    }
}

/// How a platform decides that two shortcuts are the same.
///
/// macOS dispatches user shortcuts by physical key, while iPadOS matches the
/// character a key produces. Validation and registration must use the same
/// space or a shortcut can be accepted by one and shadowed by the other.
enum ShortcutMatchSpace: Sendable {
    case physicalKey
    case character

    func identity(for configuration: HotkeyConfiguration) -> ShortcutMatchIdentity? {
        let modifierFlags = configuration.modifiers.rawValue
        switch self {
        case .physicalKey:
            return .physical(keyCode: configuration.keyCode, modifierFlags: modifierFlags)
        case .character:
            guard let character = ShortcutKeyMap.character(forKeyCode: configuration.keyCode) else {
                return nil
            }
            return .character(character, modifierFlags: modifierFlags)
        }
    }
}

enum ShortcutMatchIdentity: Hashable, Sendable {
    case physical(keyCode: UInt32, modifierFlags: UInt)
    case character(String, modifierFlags: UInt)
}

/// A command the app itself reserves, such as Settings or Inspector. A fixed
/// command may own several keys, like the main-row and keypad forms of zoom.
struct ShortcutFixedCommand: Equatable, Sendable {
    let title: String
    let configurations: [HotkeyConfiguration]
}

struct ShortcutConflict: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case systemReserved
        case fixedCommand(String)
        case duplicate(String)
        case unsupportedKey
        case requiresNoShift
    }

    let kind: Kind

    /// The command name used in a "reserved for" message.
    var title: String {
        switch kind {
        case .systemReserved:
            "System Shortcut"
        case .fixedCommand(let title), .duplicate(let title):
            title
        case .unsupportedKey:
            "Unsupported Key"
        case .requiresNoShift:
            "Lock All Protected Engines"
        }
    }

    var localizedDescription: String {
        switch kind {
        case .systemReserved:
            "That shortcut is reserved by the system."
        case .fixedCommand(let title):
            "That shortcut is fixed for \(title)."
        case .duplicate(let title):
            "That shortcut is already assigned to \(title)."
        case .unsupportedKey:
            "That key isn't supported here."
        case .requiresNoShift:
            "Record this shortcut without Shift. Shift is used to lock all protected engines."
        }
    }
}

struct ShortcutResolution {
    struct Active {
        let assignment: ShortcutAssignment
        let identities: [ShortcutMatchIdentity]
    }

    struct Inactive {
        let assignment: ShortcutAssignment
        let conflict: ShortcutConflict
    }

    let active: [Active]
    let inactive: [Inactive]

    /// Whether the resolved document keeps this exact key for the target.
    func isActive(_ target: ShortcutTarget, configuration: HotkeyConfiguration) -> Bool {
        let configuration = ShortcutConflictResolver.normalized(configuration)
        return active.contains { active in
            active.assignment.target == target
                && active.assignment.claims.contains { $0.configuration == configuration }
        }
    }

    func inactiveConflict(for target: ShortcutTarget) -> ShortcutConflict? {
        inactive.first { $0.assignment.target == target }?.conflict
    }

    func inactiveAssignments(for target: ShortcutTarget) -> [Inactive] {
        inactive.filter { $0.assignment.target == target }
    }
}

/// Enumerates the shortcuts a document assigns and resolves which ones a
/// platform can actually register.
///
/// Recording validation asks whether a candidate conflicts with the document.
/// Registration resolution asks the opposite: given a document that may carry
/// imported conflicts, which assignments win. Both use the same match space, so
/// the answer a recorder gives and the command a menu registers cannot drift.
///
/// Priority follows what actually receives the key. The overlay hotkey is
/// registered with Carbon unconditionally, so it owns its key first. Quiper's
/// fixed commands are always available and come next. The remaining
/// assignments resolve in the order the key monitor consults them: app
/// shortcuts, then actions, then engines, then digit groups.
enum ShortcutConflictResolver {
    static func assignments(
        appShortcuts: AppShortcutBindings,
        actions: [CustomAction],
        engines: [Service],
        globalHotkey: HotkeyConfiguration? = nil
    ) -> [ShortcutAssignment] {
        var result: [ShortcutAssignment] = []

        if let globalHotkey, !globalHotkey.isDisabled {
            result.append(
                ShortcutAssignment(
                    target: .globalShortcut,
                    claims: [
                        ShortcutClaim(
                            configuration: normalized(globalHotkey),
                            title: "Show/Hide Quiper"
                        )
                    ]
                )
            )
        }

        for key in AppShortcutBindings.Key.allCases {
            append(
                appShortcuts.configuration(for: key),
                target: .appShortcut(key, .primary),
                title: key.displayTitle,
                to: &result
            )
            if let alternate = appShortcuts.alternateConfiguration(for: key) {
                append(
                    alternate,
                    target: .appShortcut(key, .alternate),
                    title: key.displayTitle,
                    to: &result
                )
            }
        }

        for action in actions {
            guard let shortcut = action.shortcut, !shortcut.isDisabled else { continue }
            let name = action.name.trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(
                ShortcutAssignment(
                    target: .action(action.id),
                    claims: [
                        ShortcutClaim(
                            configuration: normalized(shortcut),
                            title: name.isEmpty ? "Custom Action" : name
                        )
                    ]
                )
            )
        }

        for engine in engines {
            guard let shortcut = engine.activationShortcut, !shortcut.isDisabled else { continue }
            let name = engine.name.trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(
                ShortcutAssignment(
                    target: .engine(engine.id),
                    claims: [
                        ShortcutClaim(
                            configuration: normalized(shortcut),
                            title: "Launch \(name.isEmpty ? "Engine" : name)"
                        )
                    ]
                )
            )
        }

        appendDigits(
            appShortcuts.sessionDigitsModifiers,
            target: .sessionDigits(.primary),
            titlePrefix: "Go to Session",
            to: &result
        )
        if let alternate = appShortcuts.sessionDigitsAlternateModifiers {
            appendDigits(
                alternate,
                target: .sessionDigits(.alternate),
                titlePrefix: "Go to Session",
                to: &result
            )
        }
        appendDigits(
            appShortcuts.serviceDigitsPrimaryModifiers,
            target: .engineDigits(.primary),
            titlePrefix: "Go to Engine",
            to: &result
        )
        if let alternate = appShortcuts.serviceDigitsSecondaryModifiers {
            appendDigits(
                alternate,
                target: .engineDigits(.alternate),
                titlePrefix: "Go to Engine",
                to: &result
            )
        }

        return result
    }

    /// The conflict a newly recorded value would have, or `nil` when the value
    /// can be assigned. Pass `replacing` to ignore the item being edited.
    static func conflict(
        for configuration: HotkeyConfiguration,
        replacing target: ShortcutTarget?,
        assignments: [ShortcutAssignment],
        fixedCommands: [ShortcutFixedCommand],
        systemReserved: [HotkeyConfiguration],
        matchSpace: ShortcutMatchSpace
    ) -> ShortcutConflict? {
        let normalizedConfiguration = normalized(configuration)
        if target?.isLockCurrentEngine == true,
           normalizedConfiguration.modifiers.contains(.shift) {
            return ShortcutConflict(kind: .requiresNoShift)
        }

        var candidates = [normalizedConfiguration]
        if target?.isLockCurrentEngine == true {
            candidates.append(shifting(normalizedConfiguration))
        }

        for candidate in candidates {
            guard let identity = matchSpace.identity(for: candidate) else {
                return ShortcutConflict(kind: .unsupportedKey)
            }
            if systemReserved.contains(where: {
                matchSpace.identity(for: normalized($0)) == identity
            }) {
                return ShortcutConflict(kind: .systemReserved)
            }
            if let fixed = fixedCommands.first(where: { command in
                command.configurations.contains {
                    matchSpace.identity(for: normalized($0)) == identity
                }
            }) {
                return ShortcutConflict(kind: .fixedCommand(fixed.title))
            }
            for assignment in assignments where assignment.target != target {
                if let claim = assignment.claims.first(where: {
                    matchSpace.identity(for: normalized($0.configuration)) == identity
                }) {
                    return ShortcutConflict(kind: .duplicate(claim.title))
                }
            }
        }
        return nil
    }

    /// Resolves a document in priority order. The first assignment to claim an
    /// identity wins; later ones are reported inactive.
    static func resolve(
        assignments: [ShortcutAssignment],
        fixedCommands: [ShortcutFixedCommand],
        systemReserved: [HotkeyConfiguration],
        matchSpace: ShortcutMatchSpace
    ) -> ShortcutResolution {
        var occupied: [ShortcutMatchIdentity: ShortcutConflict] = [:]
        var active: [ShortcutResolution.Active] = []
        var inactive: [ShortcutResolution.Inactive] = []

        // The overlay hotkey is registered with Carbon no matter what, so it
        // takes its key before anything the key monitor could see.
        for assignment in assignments where assignment.target == .globalShortcut {
            claim(assignment, occupied: &occupied, active: &active, inactive: &inactive, matchSpace: matchSpace)
        }

        for reserved in systemReserved {
            guard let identity = matchSpace.identity(for: normalized(reserved)) else {
                continue
            }
            // The overlay hotkey claimed its keys above and still wins; keep
            // the reason a later assignment sees truthful.
            if occupied[identity] == nil {
                occupied[identity] = ShortcutConflict(kind: .systemReserved)
            }
        }
        for command in fixedCommands {
            for configuration in command.configurations {
                guard let identity = matchSpace.identity(for: normalized(configuration)) else {
                    continue
                }
                if occupied[identity] == nil {
                    occupied[identity] = ShortcutConflict(kind: .fixedCommand(command.title))
                }
            }
        }

        for assignment in assignments where assignment.target != .globalShortcut {
            claim(assignment, occupied: &occupied, active: &active, inactive: &inactive, matchSpace: matchSpace)
        }

        return ShortcutResolution(
            active: active,
            inactive: inactive
        )
    }

    static func normalized(_ configuration: HotkeyConfiguration) -> HotkeyConfiguration {
        HotkeyConfiguration(
            keyCode: configuration.keyCode,
            modifierFlags: configuration.modifiers.rawValue
        )
    }

    private static func claim(
        _ assignment: ShortcutAssignment,
        occupied: inout [ShortcutMatchIdentity: ShortcutConflict],
        active: inout [ShortcutResolution.Active],
        inactive: inout [ShortcutResolution.Inactive],
        matchSpace: ShortcutMatchSpace
    ) {
        if assignment.target.isLockCurrentEngine,
           let base = assignment.primaryConfiguration,
           base.modifiers.contains(.shift) {
            inactive.append(
                .init(
                    assignment: assignment,
                    conflict: .init(kind: .requiresNoShift)
                )
            )
            return
        }

        var claimed: [(identity: ShortcutMatchIdentity, title: String)] = []
        var conflict: ShortcutConflict?
        for claim in assignment.claims {
            guard let identity = matchSpace.identity(for: normalized(claim.configuration)) else {
                conflict = .init(kind: .unsupportedKey)
                break
            }
            if claimed.contains(where: { $0.identity == identity }) {
                continue
            }
            if let existing = occupied[identity] {
                conflict = existing
                break
            }
            claimed.append((identity, claim.title))
        }

        if let conflict {
            inactive.append(.init(assignment: assignment, conflict: conflict))
            return
        }

        active.append(
            .init(assignment: assignment, identities: claimed.map(\.identity))
        )
        for claim in claimed {
            occupied[claim.identity] = ShortcutConflict(kind: .duplicate(claim.title))
        }
    }

    private static func shifting(_ configuration: HotkeyConfiguration) -> HotkeyConfiguration {
        HotkeyConfiguration(
            keyCode: configuration.keyCode,
            modifierFlags: configuration.modifiers.union(.shift).rawValue
        )
    }

    private static func append(
        _ configuration: HotkeyConfiguration,
        target: ShortcutTarget,
        title: String,
        to assignments: inout [ShortcutAssignment]
    ) {
        guard !configuration.isDisabled else { return }
        var claims = [
            ShortcutClaim(configuration: normalized(configuration), title: title)
        ]
        if target.isLockCurrentEngine {
            claims.append(
                ShortcutClaim(
                    configuration: shifting(configuration),
                    title: "Lock All Protected Engines"
                )
            )
        }
        assignments.append(ShortcutAssignment(target: target, claims: claims))
    }

    private static func appendDigits(
        _ rawModifiers: UInt,
        target: ShortcutTarget,
        titlePrefix: String,
        to assignments: inout [ShortcutAssignment]
    ) {
        let modifiers = ShortcutModifiers(rawValue: rawModifiers).supportedBits
        guard !modifiers.isEmpty else { return }
        let variantTitle = target.digitVariant == .alternate ? " (Alternate)" : ""
        for slot in SessionSlots.range {
            let label = SessionSlots.label(for: slot)
            let claims = ShortcutKeyMap.all
                .filter { $0.kind.digitValue == (slot == SessionSlots.count - 1 ? 0 : slot + 1) }
                .map {
                    ShortcutClaim(
                        configuration: HotkeyConfiguration(
                            keyCode: $0.keyCode,
                            modifierFlags: modifiers.rawValue
                        ),
                        title: "\(titlePrefix) \(label)\(variantTitle)"
                    )
                }
            guard !claims.isEmpty else { continue }
            assignments.append(ShortcutAssignment(target: target, claims: claims))
        }
    }
}

private extension ShortcutTarget {
    var digitVariant: Variant? {
        switch self {
        case .sessionDigits(let variant), .engineDigits(let variant): variant
        case .appShortcut, .action, .engine, .globalShortcut: nil
        }
    }
}

extension AppShortcutBindings.Key {
    /// How settings and conflict messages name the command.
    var displayTitle: String {
        switch self {
        case .nextSession: "Next Session"
        case .previousSession: "Previous Session"
        case .nextService: "Next Engine"
        case .previousService: "Previous Engine"
        case .lockCurrentEngine: "Lock Current Engine"
        }
    }
}
