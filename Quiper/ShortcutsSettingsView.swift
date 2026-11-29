import SwiftUI
import AppKit
import Carbon

struct KeyBindingsSettingsView: View {
    @ObservedObject private var settings = Settings.shared
    @EnvironmentObject var shortcutState: ShortcutRecordingState
    @State private var pendingDeletion: PendingDeletion?
    @State private var activationStatus: [UUID: String] = [:]
    @State private var globalHotkeyStatus = ""
    @State private var pendingGlobalDigitShortcut: PendingGlobalDigitShortcut?
    var appController: AppController?

    var body: some View {
        let resolution = ShortcutValidator.resolution()
        VStack(alignment: .leading, spacing: 16) {
            List {
                Section("Custom Actions") {
                    ForEach(Array(settings.customActions.indices), id: \.self) { index in
                        ActionRow(
                            action: $settings.customActions[index],
                            statusMessage: actionStatus(for: settings.customActions[index], in: resolution),
                            onRecord: { recordShortcut(for: settings.customActions[index].id) },
                            onClear: { clearShortcut(for: settings.customActions[index].id) },
                            onDelete: { confirmDeletion(for: settings.customActions[index]) }
                        )
                    }
                }
                
                Section("Global") {
                    GlobalShortcutRow(
                        title: "Show/Hide Quiper",
                        detail: "Defaults to ⌥Space. When running inside Xcode, ⌃Space also works for convenience.",
                        value: currentGlobalHotkeyLabel,
                        statusMessage: globalHotkeyStatus,
                        onRecord: startGlobalHotkeyCapture,
                        onClear: globalHotkeyClearAction,
                        onReset: globalHotkeyResetAction,
                        axIdentifier: "GlobalShortcutButton"
                    )
                }

                Section("Engine Number Shortcuts") {
                    SettingsLabeledControlRow(
                        title: "Global Engine Number Shortcuts",
                        detail: "Use the primary “Go to engine 1–10” modifier everywhere in macOS. The alternate modifier remains available only inside Quiper."
                    ) {
                        GlobalEngineNumberShortcutsPicker {
                            appController?.reloadServices()
                        }
                    }
                }

                Section("Control Center HUD") {
                    SettingsLabeledControlRow(
                        title: "Double tap Command",
                        detail: "Open the Control Center HUD by quickly double-tapping the Command key."
                    ) {
                        HStack(spacing: 6) {
                            Text("⌘")
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
                            Text("Double Tap")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer().frame(width: 12)
                            Toggle("", isOn: $settings.enableHUDDoubleTapCmd)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        }
                    }

                    SettingsLabeledControlRow(
                        title: "Both Command Keys",
                        detail: "Open the Control Center HUD by pressing Left and Right Command together."
                    ) {
                        HStack(spacing: 6) {
                            Text("L ⌘")
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
                            Text("+")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("R ⌘")
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
                            Spacer().frame(width: 12)
                            Toggle("", isOn: $settings.enableHUDCmdEscape)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        }
                    }
                }

                Section("Modifier Hold") {
                    SettingsLabeledControlRow(
                        title: "Session Modifier Hold",
                        detail: "What holding the Go to session modifier shows. The HUD lists open sessions."
                    ) {
                        ModifierHoldBehaviorPicker(selection: $settings.sessionModifierHoldBehavior)
                    }
                    .onChange(of: settings.sessionModifierHoldBehavior) { _, _ in
                        settings.saveSettings()
                    }

                    SettingsLabeledControlRow(
                        title: "Engine Modifier Hold",
                        detail: "What holding the Go to engine modifier shows. The HUD lists all engines."
                    ) {
                        ModifierHoldBehaviorPicker(selection: $settings.engineModifierHoldBehavior)
                    }
                    .onChange(of: settings.engineModifierHoldBehavior) { _, _ in
                        settings.saveSettings()
                    }
                }

                Section("App Shortcuts") {
                    ForEach(AppShortcutBindings.Key.allCases) { key in
                        let primary = settings.appShortcutBindings.configuration(for: key)
                        let alternate = settings.appShortcutBindings.alternateConfiguration(for: key)
                        let defaultPrimary = AppShortcutBindings.defaults.configuration(for: key)
                        let defaultAlternate = AppShortcutBindings.defaults.alternateConfiguration(for: key)
                        
                        AppShortcutRow(
                            title: title(for: key),
                            detail: detail(for: key),
                            statusMessage: appShortcutStatus(for: key, in: resolution),
                            primaryValue: ShortcutFormatter.string(for: primary),
                            alternateValue: alternate.map { ShortcutFormatter.string(for: $0) } ?? "Disabled",
                            onRecordPrimary: { recordAppShortcut(key, slot: .primary) },
                            onRecordAlternate: { recordAppShortcut(key, slot: .alternate) },
                            onClearPrimary: primary.isDisabled ? nil : { clearPrimaryAppShortcut(key) },
                            onClearAlternate: alternate == nil ? nil : { clearAlternateAppShortcut(key) },
                            onResetPrimary: primary == defaultPrimary ? nil : { resetPrimaryAppShortcut(key) },
                            onResetAlternate: alternate == defaultAlternate ? nil : { resetAlternateAppShortcut(key) },
                            primaryIdentifier: "recorder_\(key.rawValue)_primary",
                            alternateIdentifier: "recorder_\(key.rawValue)_alternate"
                        )
                    }

                    DigitModifierRow(
                        title: "Go to session 1–10",
                        detail: "Modifier + number picks a session slot (1–0).",
                        statusMessage: digitStatus(
                            for: [.sessionDigits(.primary), .sessionDigits(.alternate)],
                            in: resolution
                        ),
                        primaryValue: modifierDisplay(rawModifiers: settings.appShortcutBindings.sessionDigitsModifiers, digitLabel: "1–0"),
                        alternateValue: modifierDisplay(rawModifiers: settings.appShortcutBindings.sessionDigitsAlternateModifiers, digitLabel: "1–0"),
                        onRecordPrimary: { recordModifierCapture(.sessionDigits, slot: .primary) },
                        onRecordAlternate: { recordModifierCapture(.sessionDigits, slot: .alternate) },
                        onClearPrimary: settings.appShortcutBindings.sessionDigitsModifiers == 0 ? nil : { clearModifier(.sessionDigits) },
                        onClearAlternate: settings.appShortcutBindings.sessionDigitsAlternateModifiers == nil ? nil : { clearAlternateModifier(.sessionDigits) },
                        onResetPrimary: settings.appShortcutBindings.sessionDigitsModifiers == AppShortcutBindings.defaults.sessionDigitsModifiers ? nil : { resetModifier(.sessionDigits) },
                        onResetAlternate: settings.appShortcutBindings.sessionDigitsAlternateModifiers == AppShortcutBindings.defaults.sessionDigitsAlternateModifiers ? nil : { resetAlternateModifier(.sessionDigits) },
                        primaryIdentifier: "recorder_sessionDigits_primary",
                        alternateIdentifier: "recorder_sessionDigits_alternate"
                    )

                    DigitModifierRow(
                        title: "Go to engine 1–10",
                        detail: "Modifier + number selects an engine slot (1–10).",
                        statusMessage: digitStatus(
                            for: [.engineDigits(.primary), .engineDigits(.alternate)],
                            in: resolution
                        ),
                        primaryValue: modifierDisplay(rawModifiers: settings.appShortcutBindings.serviceDigitsPrimaryModifiers, digitLabel: "1–0"),
                        alternateValue: modifierDisplay(rawModifiers: settings.appShortcutBindings.serviceDigitsSecondaryModifiers, digitLabel: "1–0"),
                        onRecordPrimary: { recordModifierCapture(.serviceDigitsPrimary, slot: .primary) },
                        onRecordAlternate: { recordModifierCapture(.serviceDigitsSecondary, slot: .alternate) },
                        onClearPrimary: settings.appShortcutBindings.serviceDigitsPrimaryModifiers == 0 ? nil : { clearModifier(.serviceDigitsPrimary) },
                        onClearAlternate: settings.appShortcutBindings.serviceDigitsSecondaryModifiers == nil ? nil : { clearAlternateModifier(.serviceDigitsSecondary) },
                        onResetPrimary: settings.appShortcutBindings.serviceDigitsPrimaryModifiers == AppShortcutBindings.defaults.serviceDigitsPrimaryModifiers ? nil : { resetModifier(.serviceDigitsPrimary) },
                        onResetAlternate: settings.appShortcutBindings.serviceDigitsSecondaryModifiers == AppShortcutBindings.defaults.serviceDigitsSecondaryModifiers ? nil : { resetAlternateModifier(.serviceDigitsSecondary) },
                        primaryIdentifier: "recorder_serviceDigitsPrimary_primary",
                        alternateIdentifier: "recorder_serviceDigitsSecondary_alternate"
                    )
                }

                serviceHotkeysSection(resolution)
            }
            .contentMargins(16)
            .accessibilityIdentifier("ShortcutsList")
        }
        .toolbar {
            ToolbarItem {
                Menu {
                    Button("Blank Action") {
                        addBlankAction()
                    }
                    if !settings.defaultActionTemplates.isEmpty {
                        Divider()
                        ForEach(settings.defaultActionTemplates) { template in
                            Button(template.name) {
                                addAction(from: template)
                            }
                        }
                        Divider()
                        Button {
                            addAllActionTemplates()
                        } label: {
                            Label("Add All Templates", systemImage: "plus.rectangle.on.rectangle")
                        }
                    }
                } label: {
                    Label("Add Action", systemImage: "plus")
                }
                .accessibilityIdentifier("Add Action")
                .help("Create a blank action or add one from templates")
            }
        }
        .onChange(of: settings.customActions) { _, _ in
            settings.saveSettings()
        }
        .alert(item: $pendingDeletion) { pending in
            Alert(
                title: Text("Delete \(pending.displayName)?"),
                message: Text("This removes the shortcut and any custom scripts bound to this action across your engines."),
                primaryButton: .destructive(Text("Delete")) {
                    removeAction(id: pending.id)
                },
                secondaryButton: .cancel()
            )
        }
        .alert(item: $pendingGlobalDigitShortcut) { pending in
            Alert(
                title: Text("Enable Global Engine Number Shortcuts?"),
                message: Text("\(pending.shortcutLabel) already selects \(pending.engineName) inside Quiper. Enable the primary Go to engine 1–10 shortcuts everywhere in macOS?"),
                primaryButton: .default(Text("Enable")) {
                    enableGlobalEngineDigitShortcuts()
                },
                secondaryButton: .cancel()
            )
        }
    }

    private var currentGlobalHotkeyLabel: String {
        ShortcutFormatter.string(for: settings.hotkeyConfiguration)
    }

    private func startGlobalHotkeyCapture() {
        let session = StandardShortcutSession(onUpdate: { update in
            shortcutState.updateMessage(update)
        }, onFinish: {
            shortcutState.cancel()
        }, reservedActionCheck: { configuration in
            ShortcutValidator.conflict(for: configuration, replacing: .globalShortcut)
        }, completion: { configuration in
            if let configuration {
                settings.hotkeyConfiguration = configuration
                settings.saveSettings()
                appController?.updateOverlayHotkey(configuration)
                globalHotkeyStatus = "Saved as \(ShortcutFormatter.string(for: configuration))"
            } else {
                globalHotkeyStatus = ""
            }
        })
        shortcutState.start(session: session, title: "Show/Hide Quiper")
    }

    private func resetGlobalHotkey() {
        let configuration = HotkeyManager.defaultConfiguration
        settings.hotkeyConfiguration = configuration
        settings.saveSettings()
        appController?.updateOverlayHotkey(configuration)
        globalHotkeyStatus = "Reset to ⌥Space"
    }
    
    private func clearGlobalHotkey() {
        settings.hotkeyConfiguration = HotkeyManager.Configuration(keyCode: 0, modifierFlags: 0)
        settings.saveSettings()
        appController?.updateOverlayHotkey(settings.hotkeyConfiguration)
        globalHotkeyStatus = "Cleared"
    }
    
    private var globalHotkeyClearAction: (() -> Void)? {
        if settings.hotkeyConfiguration.isDisabled {
            return nil
        } else {
            return clearGlobalHotkey
        }
    }
    
    private var globalHotkeyResetAction: (() -> Void)? {
        if settings.hotkeyConfiguration == HotkeyManager.defaultConfiguration {
            return nil
        } else {
            return resetGlobalHotkey
        }
    }

    private func addBlankAction() {
        settings.customActions.append(CustomAction(name: "New Action"))
    }

    private func addAction(from template: CustomAction) {
        guard !settings.customActions.contains(where: { $0.id == template.id }) else { return }
        settings.customActions.append(template)
        applyDefaultScripts(for: template)
        settings.saveSettings()
    }

    private func addAllActionTemplates() {
        var existingIDs = Set(settings.customActions.map { $0.id })

        for template in settings.defaultActionTemplates {
            guard !existingIDs.contains(template.id) else { continue }
            settings.customActions.append(template)
            existingIDs.insert(template.id)
            applyDefaultScripts(for: template)
        }
        settings.saveSettings()
    }

    private func removeAction(id: UUID) {
        guard let index = settings.customActions.firstIndex(where: { $0.id == id }) else { return }
        settings.customActions.remove(at: index)
        settings.deleteScripts(for: id)
    }

    private func confirmDeletion(for action: CustomAction) {
        pendingDeletion = PendingDeletion(id: action.id, name: action.name)
    }

    private func recordShortcut(for id: UUID) {
        let session = StandardShortcutSession(onUpdate: { update in
            shortcutState.updateMessage(update)
        }, onFinish: {
            shortcutState.cancel()
        }, reservedActionCheck: { configuration in
            ShortcutValidator.conflict(for: configuration, replacing: .action(id))
        }, completion: { configuration in
            if let configuration, let index = settings.customActions.firstIndex(where: { $0.id == id }) {
                settings.customActions[index].shortcut = configuration
                settings.saveSettings()
            }
        })
        let actionName = settings.customActions.first(where: { $0.id == id })?.name ?? "Action"
        shortcutState.start(session: session, title: actionName)
    }

    private func clearShortcut(for id: UUID) {
        if let index = settings.customActions.firstIndex(where: { $0.id == id }) {
            settings.customActions[index].shortcut = nil
            settings.saveSettings()
        }
    }

    private func applyDefaultScripts(for action: CustomAction) {
        for index in settings.services.indices {
            applyDefaultScript(for: action, toServiceAt: index)
        }
    }

    private func applyDefaultScript(for action: CustomAction, toServiceAt index: Int) {
        let serviceName = settings.services[index].name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let template = settings.defaultServiceTemplates.first(where: {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == serviceName
        }),
              let defaultID = settings.defaultActionID(matching: action.name),
              let defaultScript = template.actionScripts[defaultID]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !defaultScript.isEmpty else { return }

        let existing = settings.services[index].actionScripts[action.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard existing.isEmpty,
              settings.services[index].templateActionScriptSync[action.id] != false else { return }

        settings.services[index].templateActionScriptSync[action.id] = true
        settings.services[index].actionScripts.removeValue(forKey: action.id)
        ActionScriptStorage.deleteScript(serviceID: settings.services[index].id, actionID: action.id)
    }

    private func recordAppShortcut(_ key: AppShortcutBindings.Key, slot: CaptureSlot) {
        let target = ShortcutTarget.appShortcut(
            key,
            slot == .primary ? .primary : .alternate
        )
        let session = StandardShortcutSession(onUpdate: { update in
            shortcutState.updateMessage(update)
        }, onFinish: {
            shortcutState.cancel()
        }, reservedActionCheck: { configuration in
            ShortcutValidator.conflict(for: configuration, replacing: target)
        }, completion: { configuration in
            if let configuration {
                switch slot {
                case .primary:
                    settings.appShortcutBindings.setConfiguration(configuration, for: key)
                case .alternate:
                    settings.appShortcutBindings.setAlternateConfiguration(configuration, for: key)
                }
                settings.saveSettings()
            }
        })
        shortcutState.start(session: session, title: title(for: key))
    }

    private func resetPrimaryAppShortcut(_ key: AppShortcutBindings.Key) {
        settings.appShortcutBindings.setConfiguration(settings.appShortcutBindings.defaultConfiguration(for: key), for: key)
        settings.saveSettings()
    }

    private func resetAlternateAppShortcut(_ key: AppShortcutBindings.Key) {
        let defaultAlt = AppShortcutBindings.defaults.alternateConfiguration(for: key)
        settings.appShortcutBindings.setAlternateConfiguration(defaultAlt, for: key)
        settings.saveSettings()
    }
    
    private func clearPrimaryAppShortcut(_ key: AppShortcutBindings.Key) {
        settings.appShortcutBindings.setConfiguration(HotkeyManager.Configuration(keyCode: 0, modifierFlags: 0), for: key)
        settings.saveSettings()
    }
    
    private func clearAlternateAppShortcut(_ key: AppShortcutBindings.Key) {
        settings.appShortcutBindings.setAlternateConfiguration(nil, for: key)
        settings.saveSettings()
    }

    private func recordModifierCapture(_ group: AppShortcutBindings.ModifierGroup, slot: CaptureSlot) {
        let session = ModifierCaptureSession(onUpdate: { update in
            shortcutState.updateMessage(update)
        }, onFinish: {
            shortcutState.cancel()
        }, conflictCheck: { modifiers in
            guard let conflict = ShortcutValidator.digitModifierConflict(
                modifiers: NSEvent.ModifierFlags(rawValue: modifiers),
                excluding: digitModifierBinding(for: group, slot: slot)
            ) else {
                return nil
            }
            return "\(ShortcutFormatter.string(for: conflict.configuration)) is already used by \(conflict.actionName)"
        }, completion: { modifiers, _ in
            switch group {
            case .sessionDigits:
                if slot == .primary {
                    settings.appShortcutBindings.sessionDigitsModifiers = modifiers
                } else {
                    settings.appShortcutBindings.sessionDigitsAlternateModifiers = modifiers
                }
            case .serviceDigitsPrimary:
                if slot == .primary {
                    settings.appShortcutBindings.serviceDigitsPrimaryModifiers = modifiers
                } else {
                    settings.appShortcutBindings.serviceDigitsSecondaryModifiers = modifiers
                }
            case .serviceDigitsSecondary:
                if slot == .primary {
                    settings.appShortcutBindings.serviceDigitsPrimaryModifiers = modifiers
                } else {
                    settings.appShortcutBindings.serviceDigitsSecondaryModifiers = modifiers
                }
            }
            settings.saveSettings()
            reloadGlobalEngineDigitShortcutsIfNeeded(for: group, slot: slot)
        })
        let groupTitle: String
        switch group {
        case .sessionDigits: groupTitle = "Go to session 1–10"
        case .serviceDigitsPrimary, .serviceDigitsSecondary: groupTitle = "Go to engine 1–10"
        }
        shortcutState.start(session: session, title: groupTitle)
    }

    private func digitModifierBinding(
        for group: AppShortcutBindings.ModifierGroup,
        slot: CaptureSlot
    ) -> ShortcutValidator.DigitModifierBinding {
        switch group {
        case .sessionDigits:
            return slot == .primary ? .sessionPrimary : .sessionAlternate
        case .serviceDigitsPrimary, .serviceDigitsSecondary:
            return slot == .primary ? .enginePrimary : .engineAlternate
        }
    }

    private func resetModifier(_ group: AppShortcutBindings.ModifierGroup) {
        switch group {
        case .sessionDigits:
            settings.appShortcutBindings.sessionDigitsModifiers = AppShortcutBindings.defaults.sessionDigitsModifiers
        case .serviceDigitsPrimary:
            settings.appShortcutBindings.serviceDigitsPrimaryModifiers = AppShortcutBindings.defaults.serviceDigitsPrimaryModifiers
        case .serviceDigitsSecondary:
            settings.appShortcutBindings.serviceDigitsSecondaryModifiers = AppShortcutBindings.defaults.serviceDigitsSecondaryModifiers
        }
        settings.saveSettings()
        reloadGlobalEngineDigitShortcutsIfNeeded(for: group, slot: .primary)
    }

    private func resetAlternateModifier(_ group: AppShortcutBindings.ModifierGroup) {
        switch group {
        case .sessionDigits:
            settings.appShortcutBindings.sessionDigitsAlternateModifiers = AppShortcutBindings.defaults.sessionDigitsAlternateModifiers
        case .serviceDigitsPrimary:
            settings.appShortcutBindings.serviceDigitsSecondaryModifiers = AppShortcutBindings.defaults.serviceDigitsSecondaryModifiers
        case .serviceDigitsSecondary:
            settings.appShortcutBindings.serviceDigitsSecondaryModifiers = AppShortcutBindings.defaults.serviceDigitsSecondaryModifiers
        }
        settings.saveSettings()
    }
    
    private func clearModifier(_ group: AppShortcutBindings.ModifierGroup) {
        switch group {
        case .sessionDigits:
            settings.appShortcutBindings.sessionDigitsModifiers = 0
        case .serviceDigitsPrimary:
            settings.appShortcutBindings.serviceDigitsPrimaryModifiers = 0
        case .serviceDigitsSecondary:
            settings.appShortcutBindings.serviceDigitsSecondaryModifiers = 0
        }
        settings.saveSettings()
        reloadGlobalEngineDigitShortcutsIfNeeded(for: group, slot: .primary)
    }
    
    private func clearAlternateModifier(_ group: AppShortcutBindings.ModifierGroup) {
        switch group {
        case .sessionDigits:
            settings.appShortcutBindings.sessionDigitsAlternateModifiers = nil
        case .serviceDigitsPrimary:
            settings.appShortcutBindings.serviceDigitsSecondaryModifiers = nil
        case .serviceDigitsSecondary:
            settings.appShortcutBindings.serviceDigitsSecondaryModifiers = nil
        }
        settings.saveSettings()
    }

    private func startActivationCapture(for serviceID: UUID) {
        let session = StandardShortcutSession(onUpdate: { update in
            shortcutState.updateMessage(update)
        }, onFinish: {
            shortcutState.cancel()
        }, configurationInterception: { configuration in
            interceptGlobalDigitShortcut(configuration, for: serviceID)
        }, reservedActionCheck: { configuration in
            ShortcutValidator.conflict(for: configuration, replacing: .engine(serviceID))
        }, completion: { configuration in
            if let configuration, let index = settings.services.firstIndex(where: { $0.id == serviceID }) {
                settings.services[index].activationShortcut = configuration
                settings.saveSettings()
                Task { @MainActor in
                    NSLog("[Quiper] ActionsSettingsView calling reloadServices for \(serviceID)")
                    appController?.reloadServices()
                }
                activationStatus[serviceID] = "Saved"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                    activationStatus[serviceID] = nil
                }
            }
        })
        let serviceName = settings.services.first(where: { $0.id == serviceID })?.name ?? "Engine"
        shortcutState.start(session: session, title: "Launch \(serviceName)")
    }

    private func clearActivation(for serviceID: UUID) {
        guard let index = settings.services.firstIndex(where: { $0.id == serviceID }) else { return }
        settings.services[index].activationShortcut = nil
        settings.saveSettings()
        Task { @MainActor in
            NSLog("[Quiper] ActionsSettingsView clearing hotkey, calling reloadServices for \(serviceID)")
            appController?.reloadServices()
        }
        activationStatus[serviceID] = "Cleared"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            activationStatus[serviceID] = nil
        }
    }
    
    @ViewBuilder
    private func serviceHotkeysSection(_ resolution: ShortcutResolution) -> some View {
        if settings.services.isEmpty {
            EmptyView()
        } else {
            Section("Engine Hotkeys") {
                SettingsLabeledControlRow(
                    title: "Use engine shortcuts as toggle",
                    detail: "When Quiper is already visible and focused on an engine, pressing that engine's global shortcut hides Quiper."
                ) {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { settings.hideQuiperWhenRetriggeringActiveEngineShortcut },
                            set: { settings.setHideQuiperWhenRetriggeringActiveEngineShortcut($0) }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityIdentifier("UseEngineShortcutsAsToggle")
                }

                ForEach(settings.services) { service in
                    ServiceLaunchShortcutRow(
                        title: service.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Engine" : service.name,
                        shortcut: service.activationShortcut,
                        globalDigitShortcut: globalDigitShortcut(for: service.id),
                        statusMessage: engineStatus(for: service, in: resolution),
                        onTap: { startActivationCapture(for: service.id) },
                        onClear: { clearActivation(for: service.id) },
                        axIdentifier: "recorder_launch_\(service.name)"
                    )
                }
            }
        }
    }

    private func globalDigitShortcut(for serviceID: UUID) -> HotkeyManager.Configuration? {
        guard settings.globalEngineDigitShortcutsEnabled,
              let index = settings.services.firstIndex(where: { $0.id == serviceID }) else {
            return nil
        }
        return EngineDigitShortcut.configuration(
            forEngineAt: index,
            modifiers: settings.appShortcutBindings.serviceDigitsPrimaryModifiers
        )
    }

    private func interceptGlobalDigitShortcut(
        _ configuration: HotkeyManager.Configuration,
        for serviceID: UUID
    ) -> Bool {
        guard let index = settings.services.firstIndex(where: { $0.id == serviceID }),
              let digitShortcut = EngineDigitShortcut.configuration(
                  forEngineAt: index,
                  modifiers: settings.appShortcutBindings.serviceDigitsPrimaryModifiers
              ), configuration == digitShortcut else {
            return false
        }

        if !settings.globalEngineDigitShortcutsEnabled {
            let engineName = settings.services[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            let pending = PendingGlobalDigitShortcut(
                serviceID: serviceID,
                engineName: engineName.isEmpty ? "engine \(index + 1)" : engineName,
                shortcutLabel: ShortcutFormatter.string(for: digitShortcut)
            )
            DispatchQueue.main.async {
                pendingGlobalDigitShortcut = pending
            }
        }
        return true
    }

    private func enableGlobalEngineDigitShortcuts() {
        settings.setGlobalEngineDigitShortcutsEnabled(true)
        appController?.reloadServices()
    }

    private func reloadGlobalEngineDigitShortcutsIfNeeded(
        for group: AppShortcutBindings.ModifierGroup,
        slot: CaptureSlot
    ) {
        guard settings.globalEngineDigitShortcutsEnabled,
              slot == .primary else {
            return
        }
        switch group {
        case .sessionDigits:
            return
        case .serviceDigitsPrimary, .serviceDigitsSecondary:
            appController?.reloadServices()
        }
    }



    private func title(for key: AppShortcutBindings.Key) -> String {
        switch key {
        case .previousSession: return "Previous session"
        case .nextSession: return "Next session"
        case .previousService: return "Previous engine"
        case .nextService: return "Next engine"
        case .lockCurrentEngine: return "Lock current engine"
        }
    }

    private func detail(for key: AppShortcutBindings.Key) -> String {
        switch key {
        case .previousSession: return "Cycle to the session on the left."
        case .nextSession: return "Cycle to the session on the right."
        case .previousService: return "Move to the previous engine."
        case .nextService: return "Move to the next engine."
        case .lockCurrentEngine: return "Lock the current secure engine. Add Shift to lock all secure engines."
        }
    }

    private func appShortcutStatus(
        for key: AppShortcutBindings.Key,
        in resolution: ShortcutResolution
    ) -> String {
        let conflicts = [
            ShortcutTarget.appShortcut(key, .primary),
            ShortcutTarget.appShortcut(key, .alternate)
        ].compactMap { resolution.inactiveConflict(for: $0) }
        return conflicts.first?.localizedDescription ?? ""
    }

    private func engineStatus(
        for service: Service,
        in resolution: ShortcutResolution
    ) -> String {
        if let conflict = resolution.inactiveConflict(for: .engine(service.id)) {
            return conflict.localizedDescription
        }
        return activationStatus[service.id] ?? ""
    }

    private func actionStatus(
        for action: CustomAction,
        in resolution: ShortcutResolution
    ) -> String {
        resolution
            .inactiveConflict(for: .action(action.id))?
            .localizedDescription ?? ""
    }

    private func digitStatus(
        for targets: [ShortcutTarget],
        in resolution: ShortcutResolution
    ) -> String {
        let inactive = targets.flatMap { resolution.inactiveAssignments(for: $0) }
        guard let first = inactive.first else { return "" }
        if inactive.count == 1 {
            return "\(first.assignment.title) can't run. \(first.conflict.localizedDescription)"
        }
        return "\(inactive.count) shortcuts in this group can't run. \(first.assignment.title): \(first.conflict.localizedDescription)"
    }

    private func modifierDisplay(rawModifiers: UInt?, digitLabel: String) -> String {
        guard let rawModifiers, rawModifiers > 0 else { return "Disabled" }
        let symbols = ShortcutFormatter.modifierSymbols(
            ShortcutModifiers(rawValue: rawModifiers)
        )
        return "\(symbols.isEmpty ? "None" : symbols) + \(digitLabel)"
    }

    private func isDigitKey(_ keyCode: UInt16) -> Bool {
        return ShortcutValidatorIsDigitKey.keyCodes.contains(keyCode)
    }
}



private enum CaptureSlot: Equatable {
    case primary
    case alternate
}

private struct AppShortcutRow: View {
    let title: String
    let detail: String
    var statusMessage: String = ""
    let primaryValue: String
    let alternateValue: String
    var onRecordPrimary: () -> Void
    var onRecordAlternate: () -> Void
    var onClearPrimary: (() -> Void)?
    var onClearAlternate: (() -> Void)?
    var onResetPrimary: (() -> Void)?
    var onResetAlternate: (() -> Void)?
    var primaryIdentifier: String?
    var alternateIdentifier: String?

    var body: some View {
        SettingsLabeledControlRow(
            title: title,
            detail: detail,
            statusMessage: statusMessage,
            labelWidth: .compact
        ) {
            HStack(alignment: .top, spacing: 20) {
                LabeledShortcutButton(
                    label: "Primary",
                    text: primaryValue,
                    isPlaceholder: primaryValue == "Disabled",
                    onTap: onRecordPrimary,
                    onClear: onClearPrimary,
                    onReset: onResetPrimary,
                    axIdentifier: primaryIdentifier
                )
                
                LabeledShortcutButton(
                    label: "Alternate",
                    text: alternateValue,
                    isPlaceholder: alternateValue == "Disabled",
                    onTap: onRecordAlternate,
                    onClear: onClearAlternate,
                    onReset: onResetAlternate,
                    axIdentifier: alternateIdentifier
                )
            }
        }
    }
}

private struct DigitModifierRow: View {
    let title: String
    let detail: String
    var statusMessage: String = ""
    let primaryValue: String
    let alternateValue: String
    var onRecordPrimary: () -> Void
    var onRecordAlternate: () -> Void
    var onClearPrimary: (() -> Void)?
    var onClearAlternate: (() -> Void)?
    var onResetPrimary: (() -> Void)?
    var onResetAlternate: (() -> Void)?
    var primaryIdentifier: String?
    var alternateIdentifier: String?

    var body: some View {
        SettingsLabeledControlRow(
            title: title,
            detail: detail,
            statusMessage: statusMessage,
            labelWidth: .compact
        ) {
            HStack(alignment: .top, spacing: 20) {
                LabeledShortcutButton(
                    label: "Primary",
                    text: primaryValue,
                    isPlaceholder: primaryValue == "Disabled",
                    onTap: onRecordPrimary,
                    onClear: onClearPrimary,
                    onReset: onResetPrimary,
                    axIdentifier: primaryIdentifier
                )
                LabeledShortcutButton(
                    label: "Alternate",
                    text: alternateValue,
                    isPlaceholder: alternateValue == "Disabled",
                    onTap: onRecordAlternate,
                    onClear: onClearAlternate,
                    onReset: onResetAlternate,
                    axIdentifier: alternateIdentifier
                )
            }
        }
    }
}



private enum ShortcutValidatorIsDigitKey {
    static let keyCodes: Set<UInt16> = [
        UInt16(kVK_ANSI_0), UInt16(kVK_ANSI_1), UInt16(kVK_ANSI_2), UInt16(kVK_ANSI_3),
        UInt16(kVK_ANSI_4), UInt16(kVK_ANSI_5), UInt16(kVK_ANSI_6), UInt16(kVK_ANSI_7),
        UInt16(kVK_ANSI_8), UInt16(kVK_ANSI_9),
        UInt16(kVK_ANSI_Keypad0), UInt16(kVK_ANSI_Keypad1), UInt16(kVK_ANSI_Keypad2),
        UInt16(kVK_ANSI_Keypad3), UInt16(kVK_ANSI_Keypad4), UInt16(kVK_ANSI_Keypad5),
        UInt16(kVK_ANSI_Keypad6), UInt16(kVK_ANSI_Keypad7), UInt16(kVK_ANSI_Keypad8),
        UInt16(kVK_ANSI_Keypad9)
    ]
}

private struct ActionRow: View {
    @Binding var action: CustomAction
    var statusMessage: String = ""
    var onRecord: () -> Void
    var onClear: () -> Void
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                TextField("Action name", text: $action.name)
                    .accessibilityIdentifier(action.name)
                Spacer()
                ShortcutButton(
                    text: action.shortcut.map { ShortcutFormatter.string(for: $0) } ?? "Record Shortcut",
                    isPlaceholder: action.shortcut == nil,
                    onTap: onRecord,
                    onClear: action.shortcut != nil ? onClear : nil,
                    onReset: nil,
                    width: 160
                )

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Delete action")
            }
            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct PendingDeletion: Identifiable {
    let id: UUID
    let name: String

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "this action" : "\(trimmed)"
    }
}

private struct PendingGlobalDigitShortcut: Identifiable {
    let serviceID: UUID
    let engineName: String
    let shortcutLabel: String

    var id: UUID { serviceID }
}

private final class ModifierCaptureSession: CancellableSession {
    private var monitor: Any?
    private let onUpdate: (String) -> Void
    private let onFinish: () -> Void
    private let conflictCheck: (UInt) -> String?
    private let completion: (UInt, UInt16) -> Void

    init(
        onUpdate: @escaping (String) -> Void,
        onFinish: @escaping () -> Void,
        conflictCheck: @escaping (UInt) -> String?,
        completion: @escaping (UInt, UInt16) -> Void
    ) {
        self.onUpdate = onUpdate
        self.onFinish = onFinish
        self.conflictCheck = conflictCheck
        self.completion = completion
        self.onUpdate("Press modifier + digit (1–0)")
        attachKeyMonitor()
    }

    func cancel() {
        finish(nil, nil)
    }

    private func attachKeyMonitor() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == UInt16(kVK_Escape) {
                self.finish(nil, nil)
                return nil
            }
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let keyCode = UInt16(event.keyCode)
            
            guard ShortcutValidatorIsDigitKey.keyCodes.contains(keyCode), !modifiers.isEmpty else {
                NSSound.beep()
                self.onUpdate("Use modifiers with digits 0–9")
                return nil
            }

            if let conflictMessage = self.conflictCheck(modifiers.rawValue) {
                NSSound.beep()
                self.onUpdate(conflictMessage)
                return nil
            }
            
            self.finish(modifiers.rawValue, keyCode)
            return nil
        }
    }

    private var isFinished = false

    private func finish(_ modifiers: UInt?, _ keyCode: UInt16?) {
        guard !isFinished else { return }
        isFinished = true
        
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if let modifiers, let keyCode {
            completion(modifiers, keyCode)
        }
        onFinish()
    }
}

private struct GlobalShortcutRow: View {
    let title: String
    let detail: String
    let value: String
    let statusMessage: String
    var onRecord: () -> Void
    var onClear: (() -> Void)?
    var onReset: (() -> Void)?
    var axIdentifier: String?

    var body: some View {
        SettingsLabeledControlRow(
            title: title,
            detail: detail,
            statusMessage: statusMessage
        ) {
            ShortcutButton(
                text: value,
                isPlaceholder: value == "Disabled",
                onTap: onRecord,
                onClear: onClear,
                onReset: onReset,
                width: 200,
                axIdentifier: axIdentifier ?? "ShortcutRecorder"
            )
        }
    }
}
