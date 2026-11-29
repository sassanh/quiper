import SwiftUI

/// The app-level shortcuts iPadOS can run, plus the fixed commands every
/// session offers. Engine and action shortcuts live beside their own settings.
struct KeyboardShortcutsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(IOSSceneCommandContext.self) private var commandContext: IOSSceneCommandContext?
    @State private var validationMessage: String?

    private enum DigitGroup {
        case sessions
        case engines

        var recorderPrefix: String {
            switch self {
            case .sessions: "session-digits"
            case .engines: "engine-digits"
            }
        }

        var title: String {
            switch self {
            case .sessions: "Session Selection"
            case .engines: "Engine Selection"
            }
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Status") {
                    Label(
                        environment.isHardwareKeyboardConnected ? "Connected" : "Not Connected",
                        systemImage: environment.isHardwareKeyboardConnected
                            ? "keyboard.badge.ellipsis" : "keyboard"
                    )
                    .foregroundStyle(environment.isHardwareKeyboardConnected ? Color.green : Color.secondary)
                }
            } footer: {
                Text("Shortcuts work whenever a physical keyboard is connected to iPhone or iPad.")
            }

            Section("Navigation") {
                ForEach(AppShortcutBindings.Key.allCases) { key in
                    shortcutPairRow(for: key)
                }
            }

            Section {
                digitModifierRow(title: "Sessions", group: .sessions)
                digitModifierRow(title: "Engines", group: .engines)
            } header: {
                Text("Direct Selection")
            } footer: {
                Text("Record a modified digit. The same modifiers are applied to 1–9 and 0.")
            }

            Section {
                ForEach(IOSFixedCommand.all) { item in
                    LabeledContent(item.title) {
                        Text(ShortcutFormatter.string(for: item.configuration))
                            .foregroundStyle(.secondary)
                            .monospaced()
                    }
                }
            } header: {
                Text("Fixed Commands")
            } footer: {
                Text("These commands are always available and cannot be reassigned.")
            }

            if !inactiveShortcuts.isEmpty {
                Section {
                    ForEach(Array(inactiveShortcuts.enumerated()), id: \.offset) { _, item in
                        LabeledContent(item.title) {
                            Text(item.reason)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Unavailable Shortcuts")
                } footer: {
                    Text("These shortcuts are stored but can't run because another command uses the same keys.")
                }
            }

            Section {
                Button("Restore Navigation Defaults") {
                    commandContext?.recordingRecorderID = nil
                    environment.restoreDefaultAppShortcuts()
                }
            } footer: {
                Text("Resets navigation shortcuts and digit modifiers. Engine and action shortcuts keep their own settings.")
            }
        }
        .navigationTitle("Keyboard Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Shortcut Unavailable", isPresented: validationMessagePresented) {
            Button("OK", role: .cancel) {
                validationMessage = nil
            }
        } message: {
            Text(validationMessage ?? "Choose a different shortcut.")
        }
    }

    private struct InactiveShortcut {
        let title: String
        let reason: String
    }

    private var inactiveShortcuts: [InactiveShortcut] {
        environment.shortcutResolution.inactive.compactMap { inactive in
            if case .globalShortcut = inactive.assignment.target {
                return nil
            }
            return InactiveShortcut(
                title: title(for: inactive.assignment.target, fallback: inactive.assignment.title),
                reason: inactive.conflict.localizedDescription
            )
        }
    }

    private func title(for target: ShortcutTarget, fallback: String) -> String {
        switch target {
        case .appShortcut(let key, let variant):
            "\(key.displayTitle) (\(variant == .primary ? "Primary" : "Alternate"))"
        case .sessionDigits, .engineDigits, .action, .engine, .globalShortcut:
            fallback
        }
    }

    private var validationMessagePresented: Binding<Bool> {
        Binding(
            get: { validationMessage != nil },
            set: { if !$0 { validationMessage = nil } }
        )
    }

    private func shortcutPairRow(for key: AppShortcutBindings.Key) -> some View {
        let primary = environment.appShortcuts.configuration(for: key)
        let alternate = environment.appShortcuts.alternateConfiguration(for: key)
        return VStack(alignment: .leading, spacing: 8) {
            Text(key.displayTitle)
            HStack {
                Text("Primary")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                ShortcutRecorderButton(
                    recorderID: "command-\(key.rawValue)-primary",
                    label: "\(key.displayTitle) primary shortcut",
                    configuration: primary
                ) { configuration in
                    setAppShortcut(configuration, for: key, variant: .primary)
                }
            }
            HStack {
                Text("Alternate")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                ShortcutRecorderButton(
                    recorderID: "command-\(key.rawValue)-alternate",
                    label: "\(key.displayTitle) alternate shortcut",
                    configuration: alternate
                ) { configuration in
                    setAppShortcut(configuration, for: key, variant: .alternate)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func digitModifierRow(title: String, group: DigitGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
            digitRecorder(label: "Primary", group: group, variant: .primary)
            digitRecorder(label: "Alternate", group: group, variant: .alternate)
        }
        .padding(.vertical, 2)
    }

    private func digitRecorder(
        label: String,
        group: DigitGroup,
        variant: IOSShortcutTarget.Variant
    ) -> some View {
        let modifiers = digitModifiers(for: group, variant: variant)
        let displayText = modifiers.map {
            "\(ShortcutFormatter.modifierSymbols($0))1–0"
        }
        return HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            ShortcutRecorderButton(
                recorderID: "\(group.recorderPrefix)-\(variant.rawValue)",
                label: "\(group.title) \(label.lowercased()) modifiers",
                configuration: modifiers.map {
                    HotkeyConfiguration(
                        keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: "1"),
                        modifierFlags: $0.rawValue
                    )
                },
                displayText: displayText
            ) { configuration in
                setDigitModifiers(
                    configuration.map { ShortcutModifiers(rawValue: $0.modifierFlags).supportedBits },
                    group: group,
                    variant: variant
                )
            }
        }
    }

    private func digitModifiers(
        for group: DigitGroup,
        variant: IOSShortcutTarget.Variant
    ) -> ShortcutModifiers? {
        let rawModifiers: UInt?
        switch (group, variant) {
        case (.sessions, .primary):
            rawModifiers = environment.appShortcuts.sessionDigitsModifiers
        case (.sessions, _):
            rawModifiers = environment.appShortcuts.sessionDigitsAlternateModifiers
        case (.engines, .primary):
            rawModifiers = environment.appShortcuts.serviceDigitsPrimaryModifiers
        case (.engines, _):
            rawModifiers = environment.appShortcuts.serviceDigitsSecondaryModifiers
        }
        guard let rawModifiers else { return nil }
        let modifiers = ShortcutModifiers(rawValue: rawModifiers).supportedBits
        return modifiers.isEmpty ? nil : modifiers
    }

    private func setAppShortcut(
        _ configuration: HotkeyConfiguration?,
        for key: AppShortcutBindings.Key,
        variant: IOSShortcutTarget.Variant
    ) {
        if let configuration, !configuration.isDisabled {
            if let issue = IOSShortcutValidator.validate(
                configuration,
                replacing: .appShortcut(key, variant),
                appShortcuts: environment.appShortcuts,
                actions: environment.customActions,
                engines: environment.services
            ) {
                validationMessage = issue.localizedDescription
                return
            }
        }
        environment.updateAppShortcuts { bindings in
            switch variant {
            case .primary:
                bindings.setConfiguration(configuration ?? Self.disabledShortcut, for: key)
            case .alternate:
                bindings.setAlternateConfiguration(configuration, for: key)
            }
        }
    }

    private func setDigitModifiers(
        _ modifiers: ShortcutModifiers?,
        group: DigitGroup,
        variant: IOSShortcutTarget.Variant
    ) {
        if let modifiers {
            let target: IOSShortcutTarget
            switch group {
            case .sessions: target = .sessionDigits(variant)
            case .engines: target = .engineDigits(variant)
            }
            if let issue = IOSShortcutValidator.validateDigitModifiers(
                modifiers,
                replacing: target,
                appShortcuts: environment.appShortcuts,
                actions: environment.customActions,
                engines: environment.services
            ) {
                validationMessage = issue.localizedDescription
                return
            }
        }
        environment.updateAppShortcuts { bindings in
            switch (group, variant) {
            case (.sessions, .primary):
                bindings.sessionDigitsModifiers = modifiers?.rawValue ?? 0
            case (.sessions, .alternate):
                bindings.sessionDigitsAlternateModifiers = modifiers?.rawValue
            case (.engines, .primary):
                bindings.serviceDigitsPrimaryModifiers = modifiers?.rawValue ?? 0
            case (.engines, .alternate):
                bindings.serviceDigitsSecondaryModifiers = modifiers?.rawValue
            }
        }
    }

    private static let disabledShortcut = HotkeyConfiguration(keyCode: 0, modifierFlags: 0)
}
