import SwiftUI

private struct IOSResolvedCommandShortcut: Identifiable {
    let id: String
    let title: String
    let command: IOSAppCommand
    let configuration: HotkeyConfiguration
}

@MainActor
struct IOSKeyboardCommands: Commands {
    @ObservedObject var environment: AppEnvironment
    @FocusedValue(IOSSceneCommandContext.self) private var sceneContext

    var body: some Commands {
        CommandMenu("Quiper") {
            ForEach(resolvedShortcuts) { item in
                commandButton(item)
            }

            Divider()

            ForEach(Self.fixedShortcuts) { item in
                commandButton(item)
            }
        }
    }

    @ViewBuilder
    private func commandButton(_ item: IOSResolvedCommandShortcut) -> some View {
        if let shortcut = item.configuration.keyEquivalent,
           sceneContext?.isRecordingShortcut != true {
            Button(item.title) {
                execute(item.command)
            }
            .keyboardShortcut(shortcut.key, modifiers: shortcut.modifiers)
            .disabled(sceneContext == nil)
        } else {
            Button(item.title) {
                execute(item.command)
            }
            .disabled(sceneContext == nil || sceneContext?.isRecordingShortcut == true)
        }
    }

    /// The commands the menu can register after fixed commands and earlier
    /// assignments claim their keys. A shortcut that loses a conflict is left
    /// out here and reported in Settings.
    private var resolvedShortcuts: [IOSResolvedCommandShortcut] {
        var result: [IOSResolvedCommandShortcut] = []
        for active in environment.shortcutResolution.active {
            let assignment = active.assignment
            guard let configuration = assignment.primaryConfiguration else { continue }
            switch assignment.target {
            case .appShortcut(let key, let variant):
                result.append(
                    IOSResolvedCommandShortcut(
                        id: "command-\(key.rawValue)-\(variant.rawValue)",
                        title: key.displayTitle,
                        command: appCommand(for: key),
                        configuration: configuration
                    )
                )
                if key == .lockCurrentEngine, assignment.claims.count > 1 {
                    result.append(
                        IOSResolvedCommandShortcut(
                            id: "command-lock-all-\(variant.rawValue)",
                            title: "Lock All Protected Engines",
                            command: .lock(.allProtected),
                            configuration: assignment.claims[1].configuration
                        )
                    )
                }
            case .sessionDigits(let variant):
                guard let digit = ShortcutKeyMap.digitValue(
                    forKeyCode: configuration.keyCode
                ) else { continue }
                let index = digit == 0 ? SessionSlots.count - 1 : digit - 1
                result.append(
                    IOSResolvedCommandShortcut(
                        id: "session-\(variant.rawValue)-\(digit)",
                        title: assignment.title,
                        command: .selectSession(index),
                        configuration: configuration
                    )
                )
            case .engineDigits(let variant):
                guard let digit = ShortcutKeyMap.digitValue(
                    forKeyCode: configuration.keyCode
                ) else { continue }
                let index = digit == 0 ? SessionSlots.count - 1 : digit - 1
                guard index < environment.services.count else { continue }
                result.append(
                    IOSResolvedCommandShortcut(
                        id: "engine-\(variant.rawValue)-\(digit)",
                        title: assignment.title,
                        command: .selectEngine(index),
                        configuration: configuration
                    )
                )
            case .action(let actionID):
                result.append(
                    IOSResolvedCommandShortcut(
                        id: "action-\(actionID)",
                        title: assignment.title,
                        command: .runAction(actionID: actionID, engineID: nil),
                        configuration: configuration
                    )
                )
            case .engine(let serviceID):
                let name = environment.services.first { $0.id == serviceID }?.name ?? "Engine"
                result.append(
                    IOSResolvedCommandShortcut(
                        id: "engine-binding-\(serviceID)",
                        title: "Open \(name)",
                        command: .openEngine(serviceID),
                        configuration: configuration
                    )
                )
            case .globalShortcut:
                continue
            }
        }
        return result
    }

    private func execute(_ command: IOSAppCommand) {
        guard let sceneContext, !sceneContext.isRecordingShortcut else { return }
        Task {
            do {
                _ = try await environment.commandExecutor.execute(command, sceneContext: sceneContext)
            } catch {
                sceneContext.report(error)
            }
        }
    }

    private static let fixedShortcuts: [IOSResolvedCommandShortcut] =
        IOSFixedCommand.all.map { item in
            IOSResolvedCommandShortcut(
                id: item.id,
                title: item.title,
                command: item.command,
                configuration: item.configuration
            )
        }

    private func appCommand(for key: AppShortcutBindings.Key) -> IOSAppCommand {
        switch key {
        case .nextSession: .nextSession
        case .previousSession: .previousSession
        case .nextService: .nextEngine
        case .previousService: .previousEngine
        case .lockCurrentEngine: .lock(.current)
        }
    }
}

private extension HotkeyConfiguration {
    /// The key and modifiers SwiftUI matches for this shortcut, or `nil` when
    /// the shortcut is disabled or its key produces no character.
    var keyEquivalent: (key: KeyEquivalent, modifiers: EventModifiers)? {
        guard !isDisabled,
              let character = ShortcutKeyMap.character(forKeyCode: keyCode)?.first else {
            return nil
        }
        return (KeyEquivalent(character), EventModifiers(modifiers))
    }
}

private extension EventModifiers {
    init(_ modifiers: ShortcutModifiers) {
        self = []
        if modifiers.contains(.command) { insert(.command) }
        if modifiers.contains(.option) { insert(.option) }
        if modifiers.contains(.control) { insert(.control) }
        if modifiers.contains(.shift) { insert(.shift) }
    }
}
