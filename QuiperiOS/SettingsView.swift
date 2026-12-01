import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var pendingEngineDeletion: Service?
    @State private var pendingActionDeletion: CustomAction?
    @State private var isShowingExporter = false
    @State private var isShowingImporter = false
    @State private var configDocument: QuiperConfigDocument?
    @State private var exportErrorMessage: String?
    @State private var importErrorMessage: String?
    @State private var exportSuccessMessage: String?
    @State private var pendingEraseAllEngines = false
    @State private var pendingEraseAllActions = false
    @State private var showingImportConfirmation = false
    @State private var showingSecureExportChoice = false
    @State private var secureExportChoice: SecureExportChoice = .keepLocked
    @State private var showingSecureExportProgress = false
    @State private var secureExportServices: [Service] = []
    @State private var showingSecureImportChoice = false
    @State private var pendingImportData: Data?
    @State private var pendingImportOrphans: [Service] = []
    @State private var pendingImportTotalProtected = 0
    @State private var shouldProceedWithSecureExport = false
    @State private var pendingDecryptedEngines: [AppEnvironment.DecryptedEngineForExport]? = nil
    @State private var showingSyncProviderSetup = false
    @State private var showingSyncProviderActive = false
    @State private var syncProviderData: Data?
    @State private var showingSyncBrowser = false
    @State private var showingAddEngineSheet = false

    var body: some View {
        rootNavigation
            .overlay { secureExportProgressOverlay }
            .simultaneousGesture(
                DragGesture().onChanged { _ in environment.registerUserActivity() }
            )
    }

    private var rootNavigation: some View {
        NavigationStack {
            settingsForm
        }
    }

    private var settingsForm: some View {
        let baseForm: AnyView = AnyView(
            Form {
                enginesSection
                actionsSection
                promptHistorySection
                behaviorSection
                keyboardSection
                privacySection
                appearanceSection
                configSection
                dangerZoneSection
            }
        )
        let withNavigation: AnyView = AnyView(
            baseForm
                .navigationTitle("Settings")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }
                    }
                }
        )
        let withAlerts: AnyView = AnyView(applyAlerts(to: withNavigation))
        let withFileDialogs: AnyView = AnyView(applyFileDialogs(to: withAlerts))
        let withSheets: AnyView = AnyView(applySheets(to: withFileDialogs))
        return withSheets
    }

    private func applyAlerts(to content: AnyView) -> some View {
        content
            .alert(
                "Delete \(pendingEngineDeletion?.name ?? "Engine")?",
                isPresented: engineDeletePresented
            ) {
                Button("Delete Engine", role: .destructive) {
                    if let service = pendingEngineDeletion {
                        environment.removeService(service.id)
                    }
                    pendingEngineDeletion = nil
                }
                Button("Cancel", role: .cancel) { pendingEngineDeletion = nil }
            } message: {
                Text("This engine's sessions, drafts, and prompt history will be removed.")
            }
            .alert(
                "Delete \(pendingActionDeletion?.name.isEmpty == false ? pendingActionDeletion!.name : "Action")?",
                isPresented: actionDeletePresented
            ) {
                Button("Delete Action", role: .destructive) {
                    if let action = pendingActionDeletion {
                        environment.removeAction(id: action.id)
                    }
                    pendingActionDeletion = nil
                }
                Button("Cancel", role: .cancel) { pendingActionDeletion = nil }
            } message: {
                Text("This action and its engine scripts will be removed.")
            }
            .alert("Erase all engines?", isPresented: $pendingEraseAllEngines) {
                Button("Erase", role: .destructive) { environment.removeAllServices() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Deletes every engine and its local scripts. This cannot be undone.")
            }
            .alert("Erase all actions?", isPresented: $pendingEraseAllActions) {
                Button("Erase", role: .destructive) { environment.removeAllActions() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Removes every custom action and the scripts stored for them. This cannot be undone.")
            }
            .alert("Export failed", isPresented: Binding(get: { exportErrorMessage != nil }, set: { if !$0 { exportErrorMessage = nil } })) {
                Button("OK", role: .cancel) { exportErrorMessage = nil }
            } message: {
                Text(exportErrorMessage ?? "")
            }
            .alert("Import failed", isPresented: Binding(get: { importErrorMessage != nil }, set: { if !$0 { importErrorMessage = nil } })) {
                Button("OK", role: .cancel) { importErrorMessage = nil }
            } message: {
                Text(importErrorMessage ?? "")
            }
            .alert("Export successful", isPresented: Binding(get: { exportSuccessMessage != nil }, set: { if !$0 { exportSuccessMessage = nil } })) {
                Button("OK", role: .cancel) { exportSuccessMessage = nil }
            } message: {
                Text(exportSuccessMessage ?? "")
            }
            .alert("Import Config?", isPresented: $showingImportConfirmation) {
                Button("Import", role: .destructive) { isShowingImporter = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will overwrite all current engines, actions, and settings.")
            }
    }

    private func applyFileDialogs(to content: AnyView) -> some View {
        content
            .fileExporter(
                isPresented: $isShowingExporter,
                document: configDocument,
                contentType: ConfigPortability.contentType,
                defaultFilename: "quiper-config"
            ) { (result: Result<URL, Error>) in
                switch result {
                case .success(let url):
                    let name = url.lastPathComponent
                    exportSuccessMessage = "Config exported to \(name)"
                case .failure(let error):
                    exportErrorMessage = error.localizedDescription
                }
            }
            .fileImporter(
                isPresented: $isShowingImporter,
                allowedContentTypes: [ConfigPortability.contentType, .json],
                allowsMultipleSelection: false
            ) { (result: Result<[URL], Error>) in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let isAccessing = url.startAccessingSecurityScopedResource()
                    defer { if isAccessing { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let data = try Data(contentsOf: url)
                        handleImportData(data)
                    } catch {
                        importErrorMessage = error.localizedDescription
                    }
                case .failure(let error):
                    importErrorMessage = error.localizedDescription
                }
            }
    }

    private func applySheets(to content: AnyView) -> some View {
        content
            .sheet(isPresented: $showingAddEngineSheet) {
                AddEngineSheet(
                    templates: environment.defaultServiceTemplates,
                    existingEngines: environment.services,
                    onAddBlank: {
                        showingAddEngineSheet = false
                        environment.addService(
                            Service(name: "New Engine", url: "https://example.com", focus_selector: "")
                        )
                    },
                    onAddTemplates: { templates in
                        showingAddEngineSheet = false
                        environment.addServices(from: templates)
                    },
                    onCancel: {
                        showingAddEngineSheet = false
                    }
                )
            }
            .sheet(isPresented: $showingSecureExportChoice, onDismiss: handleSecureExportDismiss) {
                SecureExportChoiceSheet(
                    encryptedCount: secureExportServices.count,
                    selection: $secureExportChoice,
                    onCancel: { showingSecureExportChoice = false },
                    onExport: {
                        shouldProceedWithSecureExport = true
                        showingSecureExportChoice = false
                    }
                )
            }
            .sheet(isPresented: $showingSecureImportChoice) {
                SecureImportChoiceSheet(
                    orphanCount: pendingImportOrphans.count,
                    totalProtectedCount: pendingImportTotalProtected,
                    onKeep: {
                        showingSecureImportChoice = false
                        guard let data = pendingImportData else { return }
                        do {
                            try environment.importConfiguration(from: data)
                            pendingImportData = nil
                        } catch {
                            importErrorMessage = error.localizedDescription
                        }
                    },
                    onDrop: {
                        showingSecureImportChoice = false
                        guard let data = pendingImportData else { return }
                        do {
                            try environment.importConfiguration(from: data, droppingOrphans: true)
                            pendingImportData = nil
                        } catch {
                            importErrorMessage = error.localizedDescription
                        }
                    },
                    onCancel: {
                        showingSecureImportChoice = false
                        pendingImportData = nil
                    }
                )
            }
            .sheet(isPresented: $showingSyncProviderSetup) {
                QuiperSyncProviderSetupSheet(onCancel: { showingSyncProviderSetup = false }, onReady: { data in
                    syncProviderData = data
                    showingSyncProviderSetup = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showingSyncProviderActive = true
                    }
                })
                .environmentObject(environment)
            }
            .sheet(isPresented: $showingSyncProviderActive) {
                Group {
                    if let data = syncProviderData {
                        QuiperSyncProviderSheet(syncData: data) {
                            showingSyncProviderActive = false
                            syncProviderData = nil
                        }
                    } else {
                        SyncProviderPreparationFallbackView(onClose: {
                            showingSyncProviderActive = false
                            syncProviderData = nil
                        })
                    }
                }
            }
            .sheet(isPresented: $showingSyncBrowser) {
                QuiperSyncBrowserSheet(onClose: { showingSyncBrowser = false }, onSuccess: {
                    showingSyncBrowser = false
                    dismiss()
                })
                    .environmentObject(environment)
            }
    }

    private func handleSecureExportDismiss() {
        guard shouldProceedWithSecureExport else { return }
        shouldProceedWithSecureExport = false
        switch secureExportChoice {
        case .keepLocked, .exclude:
            Task {
                do {
                    let data = try await environment.exportConfiguration(secureChoice: secureExportChoice)
                    await MainActor.run {
                        configDocument = QuiperConfigDocument(data: data)
                        isShowingExporter = true
                    }
                } catch {
                    await MainActor.run { exportErrorMessage = error.localizedDescription }
                }
            }
        case .decryptForMigration:
            showingSecureExportProgress = true
        }
    }

    @ViewBuilder
    private var secureExportProgressOverlay: some View {
        if showingSecureExportProgress {
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea()
                SecureExportProgressSheet(
                    services: secureExportServices,
                    onComplete: { (decrypted: [AppEnvironment.DecryptedEngineForExport]) in
                        pendingDecryptedEngines = decrypted
                        showingSecureExportProgress = false
                        var payload = environment.makePersistedSettingsForExport(secureChoice: .decryptForMigration, decryptedEngines: decrypted)
                        ConfigPortability.inlineFileScripts(into: &payload)
                        do {
                            let finalData = try ConfigPortability.encode(payload)
                            configDocument = QuiperConfigDocument(data: finalData)
                            isShowingExporter = true
                        } catch {
                            exportErrorMessage = error.localizedDescription
                        }
                    },
                    onCancel: {
                        pendingDecryptedEngines = nil
                        showingSecureExportProgress = false
                    }
                )
                .environmentObject(environment)
                .frame(maxWidth: 400)
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(uiColor: .systemBackground))
                        .shadow(radius: 20)
                )
                .padding(24)
            }
            .transition(.opacity)
        }
    }

    private var engineDeletePresented: Binding<Bool> {
        Binding(
            get: { pendingEngineDeletion != nil },
            set: { if !$0 { pendingEngineDeletion = nil } }
        )
    }

    private var actionDeletePresented: Binding<Bool> {
        Binding(
            get: { pendingActionDeletion != nil },
            set: { if !$0 { pendingActionDeletion = nil } }
        )
    }

    private var enginesSection: some View {
        Section {
            ForEach(environment.services) { service in
                NavigationLink {
                    EngineEditView(service: service)
                        .environmentObject(environment)
                } label: {
                    HStack {
                        EngineIconView(service: service, size: 24)
                        Text(service.name)
                        Spacer()
                        if service.isEncrypted {
                            Image(systemName: environment.isServiceLocked(service.id) ? "lock.fill" : "lock.open.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .accessibilityIdentifier("settings-engine-\(service.id.uuidString)")
            }
            .onDelete { offsets in
                if let index = offsets.first, environment.services.indices.contains(index) {
                    pendingEngineDeletion = environment.services[index]
                }
            }
            Button {
                showingAddEngineSheet = true
            } label: {
                Label("Add Engine", systemImage: "plus")
            }
        } header: {
            Text("Engines")
        } footer: {
            Text("Engines are the AI sites Quiper opens. The focus selector targets the prompt input on each site.")
        }
    }

    private var actionsSection: some View {
        Section {
            ForEach(environment.customActions.indices, id: \.self) { index in
                let action = environment.customActions[index]
                NavigationLink {
                    ActionEditView(action: action)
                        .environmentObject(environment)
                } label: {
                    HStack {
                        Image(systemName: "bolt.fill")
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 24)
                        Text(action.name.isEmpty ? "Action" : action.name)
                    }
                }
            }
            .onDelete { offsets in
                if let index = offsets.first, environment.customActions.indices.contains(index) {
                    pendingActionDeletion = environment.customActions[index]
                }
            }
            Menu {
                Button("Blank Action") {
                    environment.addBlankAction()
                }
                Divider()
                ForEach(environment.defaultActionTemplates) { template in
                    Button(template.name) {
                        environment.addAction(from: template)
                    }
                }
                Divider()
                Button {
                    environment.addAllActionTemplates()
                } label: {
                    Label("Add All Templates", systemImage: "plus.rectangle.on.rectangle")
                }
            } label: {
                Label("Add Action", systemImage: "plus")
            }
        } header: {
            Text("Actions")
        } footer: {
            Text("Actions run JavaScript in the active engine. Trigger them from the toolbar, App Shortcuts, or a configured hardware-keyboard shortcut.")
        }
    }

    private var promptHistorySection: some View {
        Section {
            Toggle("Enable Prompt History", isOn: $environment.enablePromptHistory)
            Toggle("Record Submitted Prompts", isOn: $environment.promptHistoryRecordOnSubmit)
            Toggle("Record Cleared Drafts", isOn: $environment.promptHistoryRecordOnCmdBackspace)
            Toggle("Record on Selection Clear", isOn: $environment.promptHistoryRecordOnSelectionClear)
            Stepper(value: $environment.promptHistoryLimit, in: 10...500, step: 10) {
                Text("History Limit: \(environment.promptHistoryLimit)")
            }
        } header: {
            Text("Prompt History")
        } footer: {
            Text("A prompt is saved when it's sent, when the draft is cleared with Cmd+Backspace, or when its text is replaced.")
        }
    }

    private var behaviorSection: some View {
        Section {
            Picker("Tab Survival", selection: $environment.tabSurvivalPolicy) {
                ForEach(TabSurvivalPolicy.allCases.filter { $0 != .askOnExit }) { policy in
                    Text(policy.rawValue).tag(policy)
                }
            }
            Stepper(value: $environment.tabNavigationRingSize, in: 2...10) {
                Text("Tab Navigation Ring Size: \(environment.tabNavigationRingSize)")
            }
            Toggle("Automatically Switch Engine", isOn: $environment.automaticallySwitchEngineOnLastSessionClose)
            Toggle("Auto-Create Session on Empty Engine", isOn: $environment.autoCreateSessionOnEmptyEngineActivation)
            Toggle("Purge Dangling Web Data", isOn: $environment.shouldPurgeDanglingWebData)
        } header: {
            Text("Behavior")
        } footer: {
            Text("Closing the last session of an engine switches to the nearest engine with sessions. Tabs reopen on launch unless Tab Survival is set to Never Restore.")
        }
    }

    private var keyboardSection: some View {
        Section {
            NavigationLink {
                KeyboardShortcutsView()
                    .environmentObject(environment)
            } label: {
                HStack {
                    Label("Keyboard Shortcuts", systemImage: "keyboard")
                    Spacer()
                    Text(environment.isHardwareKeyboardConnected ? "Connected" : "Not Connected")
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("keyboard-shortcuts-settings")
        } header: {
            Text("Keyboard")
        } footer: {
            Text("Move between sessions and engines, select them directly, and see the commands that are always available.")
        }
    }

    private var privacySection: some View {
        Section {
            Toggle("Block Ads & Trackers", isOn: $environment.blockAdsAndTrackers)
        } header: {
            Text("Privacy")
        } footer: {
            Text("Ads and trackers are filtered with the EasyList and EasyPrivacy lists, applied by WebKit before pages load, plus AdGuard Extra and AdGuard's YouTube script for ads that rules alone can't stop — including YouTube video ads. Everything ships with the app; changes take effect across all sessions at each tab's next page load.")
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker("Color Scheme", selection: $environment.colorScheme) {
                ForEach(AppColorScheme.allCases) { scheme in
                    Text(scheme.rawValue).tag(scheme)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Toolbar Position")
                ToolbarPositionPicker(selection: toolbarPositionBinding)
            }
        } header: {
            Text("Appearance")
        } footer: {
            Text("Places the browsing controls at the top or bottom edge.")
        }
    }

    private var configSection: some View {
        Section {
            Button {
                handleExportTapped()
            } label: {
                Label("Export Config", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("export-config")
            Button {
                showingImportConfirmation = true
            } label: {
                Label("Import Config", systemImage: "square.and.arrow.down")
            }
            .accessibilityIdentifier("import-config")
            Button {
                handleSyncShareTapped()
            } label: {
                Label("Share over Local Network", systemImage: "antenna.radiowaves.left.and.right")
            }
            .accessibilityIdentifier("share-config")
            Button {
                showingSyncBrowser = true
            } label: {
                Label("Receive from Local Network", systemImage: "magnifyingglass")
            }
            .accessibilityIdentifier("receive-config")
        } header: {
            Text("Config")
        } footer: {
            Text("Export your setup to a backup file, or restore configuration from an existing backup. Importing overwrites all current engines, actions, and settings. Sync shares a snapshot on the local network; the sharer does not change.")
        }
    }

    private func handleSyncShareTapped() {
        if environment.hasEncryptedServices {
            showingSyncProviderSetup = true
        } else {
            Task { @MainActor in
                do {
                    SyncPreparationState.shared.set(.readingEngines, "Reading engines…")
                    SyncPreparationState.shared.set(.packagingSnapshot, "Inlining scripts…")
                    SyncPreparationState.shared.set(.packagingSnapshot, "Encoding snapshot…")
                    let data = try environment.exportConfiguration()
                    SyncPreparationState.shared.clear()
                    syncProviderData = data
                    showingSyncProviderActive = true
                } catch {
                    SyncPreparationState.shared.clear()
                    exportErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func handleExportTapped() {
        guard environment.hasEncryptedServices else {
            do {
                let data = try environment.exportConfiguration()
                configDocument = QuiperConfigDocument(data: data)
                isShowingExporter = true
            } catch {
                exportErrorMessage = error.localizedDescription
            }
            return
        }
        secureExportServices = environment.services.filter { $0.isEncrypted }
        secureExportChoice = .keepLocked
        showingSecureExportChoice = true
    }

    private func handleImportData(_ data: Data) {
        do {
            let persisted = try ConfigPortability.decode(from: data)
            let orphans = environment.orphanedServicesForImport(in: persisted)
            if orphans.isEmpty {
                try environment.importConfiguration(from: data)
            } else {
                pendingImportData = data
                pendingImportOrphans = orphans
                pendingImportTotalProtected = persisted.minimalEncryptedServices.count
                showingSecureImportChoice = true
            }
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    private var dangerZoneSection: some View {
        Section {
            Button(role: .destructive) {
                pendingEraseAllEngines = true
            } label: {
                Label("Erase All Engines", systemImage: "trash")
                    .foregroundStyle(.red)
            }
            .accessibilityIdentifier("erase-all-engines")
            .disabled(!environment.securityOperationServiceIDs.isEmpty)
            Button(role: .destructive) {
                pendingEraseAllActions = true
            } label: {
                Label("Erase All Actions", systemImage: "trash")
                    .foregroundStyle(.red)
            }
            .accessibilityIdentifier("erase-all-actions")
        } header: {
            Text("Danger Zone")
                .foregroundStyle(.red)
        } footer: {
            Text("These actions cannot be undone. Erasing engines removes every engine and its scripts; erasing actions removes every custom action across all engines.")
        }
    }

    private var toolbarPositionBinding: Binding<DragAreaPosition> {
        Binding(
            get: { environment.dragAreaPosition },
            set: { position in
                environment.dragAreaPosition = position
                environment.save()
            }
        )
    }
}

private struct ToolbarPositionPicker: View {
    @Binding var selection: DragAreaPosition

    var body: some View {
        HStack(spacing: 12) {
            positionButton(.top)
            positionButton(.bottom)
        }
    }

    private func positionButton(_ position: DragAreaPosition) -> some View {
        let isSelected = selection == position
        return Button {
            selection = position
        } label: {
            VStack(spacing: 8) {
                ZStack(alignment: position == .top ? .top : .bottom) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.secondary.opacity(0.45), lineWidth: 1)
                        .frame(width: 44, height: 76)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.accentColor.opacity(0.8))
                        .frame(width: 36, height: 9)
                        .padding(.vertical, 4)
                }
                Text(position.rawValue)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.quiperSelection.opacity(0.12) : Color.accentColor.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected ? Color.quiperSelection : Color.secondary.opacity(0.2),
                        lineWidth: isSelected ? 2 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Toolbar at \(position.rawValue.lowercased())")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct EngineEditView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @State private var service: Service
    @State private var originalService: Service
    @State private var showingDiscardConfirmation = false
    @State private var showingDeleteConfirmation = false
    @State private var showingPinnedToSingleConfirmation = false
    @State private var isFetchingIcon = false
    @State private var protectionDisclosure: ProtectionDisclosure?
    @State private var validationMessage: String?
    @Environment(\.dismiss) private var dismiss

    private var engineTypeBinding: Binding<EngineType> {
        Binding(
            get: { service.engineType },
            set: { newType in
                if newType == .pinnedTabs {
                    service.convertToPinnedTabs()
                } else if newType != service.engineType {
                    showingPinnedToSingleConfirmation = true
                }
            }
        )
    }

    private var pinnedURLCount: Int {
        service.pinnedTabURLs.filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
    }

    private var pinnedToSingleConfirmationMessage: String {
        let firstURL = service.pinnedTabURLs.first(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) ?? ""
        var message = "The first pinned URL"
        message += firstURL.isEmpty ? " (empty)" : " (\(firstURL))"
        message += " becomes the engine URL and the other pinned URLs are removed. This can't be undone."
        return message
    }

    init(service: Service) {
        _service = State(initialValue: service)
        _originalService = State(initialValue: service)
    }

    private var isDirty: Bool {
        service != originalService
    }

    private var isTemplateSelectorBacked: Bool {
        ActionScripts.defaultPromptInputSelector(for: service) != nil
    }

    private var isTemplateSelectorInSync: Bool {
        isTemplateSelectorBacked && service.templatePromptInputSelectorSync
    }

    private func toggleTemplateSelectorSync(_ newValue: Bool) {
        guard let defaultSelector = ActionScripts.defaultPromptInputSelector(for: service) else { return }
        service.templatePromptInputSelectorSync = newValue
        if newValue {
            service.focus_selector = ""
        } else {
            service.focus_selector = defaultSelector
        }
    }

    var body: some View {
        Form {
            if environment.isServiceLocked(service.id) {
                Section {
                    TextField("Name", text: $service.name)
                        .accessibilityIdentifier("engine-edit-name-\(service.id.uuidString)")
                    Label("Unlock this engine to edit its type, URLs, prompt selector, icon, routing rules, or custom CSS.", systemImage: "lock.fill")
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Protected Details")
                }
            } else {
                Section("Details") {
                TextField("Name", text: $service.name)
                    .accessibilityIdentifier("engine-edit-name-\(service.id.uuidString)")
                Picker("Type", selection: engineTypeBinding) {
                    ForEach(EngineType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                if service.isPinnedTabs {
                    NavigationLink {
                        PinnedTabsEditView(service: $service)
                    } label: {
                        HStack {
                            Image(systemName: "pin.fill")
                            Text("Pinned Tabs")
                            Spacer()
                            Text("\(pinnedURLCount)/\(Service.pinnedTabSlotCount)")
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    TextField("URL", text: $service.url)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
            }
            Section {
                HStack(spacing: 16) {
                    EngineIconView(service: service, size: 48)
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            Task { await fetchIconFromWebsite() }
                        } label: {
                            Label("Fetch from Website", systemImage: "arrow.down.circle")
                        }
                        .disabled(isFetchingIcon || iconSourceURL.isEmpty)
                        if service.iconBase64 != nil {
                            Button("Remove Icon", role: .destructive) {
                                service.iconBase64 = nil
                                service.iconManuallyUnset = true
                            }
                        }
                    }
                }
            } header: {
                Text("Icon")
            } footer: {
                Text("Automatically fetched from the engine's site when available, otherwise provided by the bundled defaults.")
            }
            Section {
                if isTemplateSelectorBacked {
                    LatestDefaultToggle(
                        isInSync: isTemplateSelectorInSync,
                        syncedDescription: "This selector follows Quiper's bundled engine template and updates automatically.",
                        customDescription: "This engine uses a custom editable selector.",
                        setInSync: toggleTemplateSelectorSync
                    )
                }
                CodeEditorView(
                    code: Binding(
                        get: { ActionScripts.resolvedPromptInputSelector(for: service) },
                        set: { newValue in
                            guard !isTemplateSelectorInSync else { return }
                            service.focus_selector = newValue
                        }
                    ),
                    language: .cssSelector,
                    isReadOnly: isTemplateSelectorInSync
                )
                .frame(minHeight: 150)
                Toggle("Preserve Prompt", isOn: $service.preservePrompt)
            } header: {
                Text("Prompt Input")
            } footer: {
                Text(isTemplateSelectorInSync
                     ? "Quiper targets this engine's prompt input with the bundled template's selector."
                     : "The CSS selector Quiper uses to find the prompt input on this engine's page.")
            }
            Section {
                NavigationLink {
                    RoutingRulesEditView(service: $service)
                } label: {
                    HStack {
                        Image(systemName: "arrow.triangle.branch")
                        Text("Routing Rules")
                        Spacer()
                        if !service.routingRules.isEmpty {
                            Text("\(service.routingRules.count)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Link Routing")
            } footer: {
                Text("Rules decide how links are opened. They run from top to bottom and the first match wins; unmatched links open externally.")
            }
            Section {
                NavigationLink {
                    CustomCSSEditView(service: $service)
                } label: {
                    HStack {
                        Image(systemName: "paintpalette.fill")
                        Text("Custom CSS")
                        Spacer()
                        if service.templateCustomCSSSync {
                            Text("Latest Default")
                                .foregroundStyle(.secondary)
                        } else if let css = service.customCSS, !css.isEmpty {
                            Text("Custom")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Styling")
            } footer: {
                Text("Inject custom CSS into this engine's pages to adjust colors, fonts, or hide unwanted UI, or follow Quiper's bundled stylesheet for the engine.")
            }
            }
            shortcutSection
            securitySection
        }
        .navigationTitle(service.name)
        .navigationBarBackButtonHidden(isDirty)
        .interactiveDismissDisabled(isDirty)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if isDirty {
                    Button {
                        showingDiscardConfirmation = true
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Back")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    showingDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete engine")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    environment.updateService(service)
                    dismiss()
                }
                .font(.body.weight(.semibold))
                .disabled(!isDirty)
            }
        }
        .alert(
            "Delete \(service.name)?",
            isPresented: $showingDeleteConfirmation
        ) {
            Button("Delete Engine", role: .destructive) {
                environment.removeService(service.id)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This engine's sessions, drafts, and prompt history will be removed.")
        }
        .alert(
            "Discard Changes?",
            isPresented: $showingDiscardConfirmation
        ) {
            Button("Discard Changes", role: .destructive) {
                dismiss()
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("You have unsaved changes to this engine.")
        }
        .alert(
            "Switch to Single URL?",
            isPresented: $showingPinnedToSingleConfirmation
        ) {
            Button("Switch", role: .destructive) {
                service.convertToSingleURL()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(pinnedToSingleConfirmationMessage)
        }
        .alert("Shortcut Unavailable", isPresented: validationMessagePresented) {
            Button("OK", role: .cancel) {
                validationMessage = nil
            }
        } message: {
            Text(validationMessage ?? "Choose a different shortcut.")
        }
        .sheet(item: $protectionDisclosure) { disclosure in
            EngineProtectionDisclosureView(
                enabling: disclosure.enabling,
                engineName: service.name,
                isWorking: environment.securityOperationServiceIDs.contains(service.id),
                onConfirm: {
                    Task {
                        if disclosure.enabling {
                            await environment.enableProtection(for: service.id)
                        } else {
                            await environment.disableProtection(for: service.id)
                        }
                        syncFromEnvironment()
                        protectionDisclosure = nil
                    }
                },
                onCancel: { protectionDisclosure = nil }
            )
        }
        .onChange(of: environment.unlockedServiceIDs) {
            if environment.isServiceLocked(service.id) {
                syncFromEnvironment()
            }
        }
    }

    @ViewBuilder
    private var shortcutSection: some View {
        Section {
            HStack {
                Text("Activation Shortcut")
                Spacer()
                ShortcutRecorderButton(
                    recorderID: "engine-\(service.id)",
                    label: "Activation Shortcut",
                    configuration: service.activationShortcut
                ) { configuration in
                    setActivationShortcut(configuration)
                }
            }
            if let conflict = environment.shortcutResolution.inactiveConflict(for: .engine(service.id)) {
                Text(conflict.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Shortcut")
        } footer: {
            Text("Opens this engine from anywhere in Quiper.")
        }
    }

    @ViewBuilder
    private var securitySection: some View {
        Section {
            if service.isEncrypted {
                LabeledContent("Status") {
                    Label(
                        environment.isServiceLocked(service.id) ? "Locked" : "Unlocked",
                        systemImage: environment.isServiceLocked(service.id) ? "lock.fill" : "lock.open.fill"
                    )
                    .foregroundStyle(environment.isServiceLocked(service.id) ? Color.secondary : Color.green)
                }
                Toggle("Lock When Leaving Engine", isOn: $service.lockOnSwitchAway)
                Toggle("Lock After Inactivity", isOn: $service.lockAfterInactivity)
                if service.lockAfterInactivity {
                    Stepper(value: $service.autoLockInactivityTimeout, in: 1...1440) {
                        Text("Inactivity: \(service.autoLockInactivityTimeout) min")
                    }
                }
                if environment.isServiceLocked(service.id) {
                    Button {
                        Task {
                            await environment.unlockService(service.id)
                            syncFromEnvironment()
                        }
                    } label: {
                        Label("Unlock Engine", systemImage: "lock.open")
                    }
                    .disabled(isDirty || environment.securityOperationServiceIDs.contains(service.id))
                } else {
                    Button {
                        environment.lockService(service.id)
                        syncFromEnvironment()
                    } label: {
                        Label("Lock Now", systemImage: "lock")
                    }
                    .disabled(isDirty)
                }
                Button("Remove Protection…", role: .destructive) {
                    protectionDisclosure = ProtectionDisclosure(enabling: false)
                }
                .disabled(isDirty || environment.securityOperationServiceIDs.contains(service.id))
            } else {
                Button {
                    protectionDisclosure = ProtectionDisclosure(enabling: true)
                } label: {
                    Label("Protect Engine…", systemImage: "lock.shield")
                }
                .accessibilityIdentifier("protect-engine-\(service.id.uuidString)")
                .disabled(isDirty || environment.securityOperationServiceIDs.contains(service.id))
            }
            if let error = environment.securityError(for: service.id) {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Security")
        } footer: {
            if isDirty {
                Text("Save or discard your current edits before changing protection.")
            } else if service.isEncrypted {
                Text("Protected engine details and browsing state are encrypted with a device-only key. Lock rules remain visible so iOS can enforce them.")
            } else {
                Text("Protect this engine’s configuration, drafts, prompt history, URLs, and titles with device authentication.")
            }
        }
    }

    private func syncFromEnvironment() {
        guard let updated = environment.services.first(where: { $0.id == service.id }) else { return }
        service = updated
        originalService = updated
    }

    private func setActivationShortcut(_ configuration: HotkeyConfiguration?) {
        guard let configuration, !configuration.isDisabled else {
            service.activationShortcut = nil
            return
        }
        if let issue = IOSShortcutValidator.validate(
            configuration,
            replacing: .engine(service.id),
            appShortcuts: environment.appShortcuts,
            actions: environment.customActions,
            engines: environment.services
        ) {
            validationMessage = issue.localizedDescription
            return
        }
        service.activationShortcut = configuration
    }

    private var validationMessagePresented: Binding<Bool> {
        Binding(
            get: { validationMessage != nil },
            set: { if !$0 { validationMessage = nil } }
        )
    }

    private var iconSourceURL: String {
        if service.isPinnedTabs {
            return service.pinnedTabURLs.first(where: {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }) ?? ""
        }
        return service.url
    }

    private func fetchIconFromWebsite() async {
        guard !isFetchingIcon else { return }
        isFetchingIcon = true
        defer { isFetchingIcon = false }
        if let base64 = await FaviconFetcher.fetchFavicon(for: iconSourceURL) {
            service.iconBase64 = base64
            service.iconManuallyUnset = false
        }
    }
}

private struct ProtectionDisclosure: Identifiable {
    let id = UUID()
    let enabling: Bool
}

private struct EngineProtectionDisclosureView: View {
    let enabling: Bool
    let engineName: String
    let isWorking: Bool
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: enabling ? "lock.shield.fill" : "lock.open.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(enabling ? Color.accentColor : Color.orange)
                    Text(enabling ? "Protect \(engineName)" : "Remove Protection")
                        .font(.largeTitle.bold())
                    Text(
                        enabling
                            ? "Review exactly what this protection covers before continuing."
                            : "Quiper will authenticate you, decrypt the protected profile, and return its contents to the shared settings document."
                    )
                    disclosureRow(
                        icon: "lock.doc.fill",
                        title: "Encrypted by Quiper",
                        detail: "The engine URL and configuration, custom scripts and CSS, routing rules, tab URLs and titles, drafts, and prompt history use AES-GCM with a unique key."
                    )
                    disclosureRow(
                        icon: "safari.fill",
                        title: "Website Data Is Isolated",
                        detail: "Cookies, local storage, IndexedDB, service workers, and caches live in this engine’s own WebKit store. iOS Complete Data Protection protects that store while the device is locked; it is not encrypted with Quiper’s AES key."
                    )
                    disclosureRow(
                        icon: "eye",
                        title: "What Remains Visible",
                        detail: "The engine name, protection status, and lock rules remain in settings so Quiper can identify and lock the engine. Protected notification previews are redacted."
                    )
                    disclosureRow(
                        icon: "arrow.down.doc",
                        title: "Downloads Are Separate",
                        detail: "Downloaded files remain in Quiper’s Files-accessible Downloads folder and are outside the AES-encrypted engine profile."
                    )
                    disclosureRow(
                        icon: "exclamationmark.triangle.fill",
                        title: "No Recovery or Transfer",
                        detail: "The key stays on this device and requires its passcode. Removing the device passcode, replacing the device, or restoring a backup makes this protected profile permanently unrecoverable."
                    )
                    .foregroundStyle(.red)
                    Button(action: onConfirm) {
                        HStack {
                            if isWorking {
                                ProgressView()
                            }
                            Text(enabling ? "Authenticate and Protect" : "Authenticate and Remove Protection")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(enabling ? Color.accentColor : Color.red)
                    .controlSize(.large)
                    .disabled(isWorking)
                    Button("Cancel", action: onCancel)
                        .frame(maxWidth: .infinity)
                        .disabled(isWorking)
                }
                .frame(maxWidth: 620, alignment: .leading)
                .padding(28)
            }
            .interactiveDismissDisabled(isWorking)
        }
    }

    private func disclosureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct ActionEditView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var action: CustomAction
    @State private var originalName: String
    @State private var originalShortcut: HotkeyConfiguration?
    @State private var showingDiscardConfirmation = false
    @State private var showingDeleteConfirmation = false
    @State private var validationMessage: String?

    init(action: CustomAction) {
        _action = State(initialValue: action)
        _originalName = State(initialValue: action.name)
        _originalShortcut = State(initialValue: action.shortcut)
    }

    private var isDirty: Bool {
        action.name != originalName || action.shortcut != originalShortcut
    }

    private var validationMessagePresented: Binding<Bool> {
        Binding(
            get: { validationMessage != nil },
            set: { if !$0 { validationMessage = nil } }
        )
    }

    private func setShortcut(_ configuration: HotkeyConfiguration?) {
        guard let configuration, !configuration.isDisabled else {
            action.shortcut = nil
            return
        }
        if let issue = IOSShortcutValidator.validate(
            configuration,
            replacing: .action(action.id),
            appShortcuts: environment.appShortcuts,
            actions: environment.customActions,
            engines: environment.services
        ) {
            validationMessage = issue.localizedDescription
            return
        }
        action.shortcut = configuration
    }

    var body: some View {
        Form {
            Section("Details") {
                TextField("Name", text: $action.name)
            }
            Section {
                HStack {
                    Text("Keyboard Shortcut")
                    Spacer()
                    ShortcutRecorderButton(
                        recorderID: "action-\(action.id)",
                        label: "Keyboard Shortcut",
                        configuration: action.shortcut
                    ) { configuration in
                        setShortcut(configuration)
                    }
                }
                if let conflict = environment.shortcutResolution.inactiveConflict(for: .action(action.id)) {
                    Text(conflict.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Runs this action from any engine.")
            }
            Section {
                ForEach(environment.services) { service in
                    NavigationLink {
                        ActionScriptEditView(action: action, service: service, environment: environment)
                    } label: {
                        HStack {
                            Text(service.name)
                            Spacer()
                            if environment.isServiceLocked(service.id) {
                                Image(systemName: "lock.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(environment.isServiceLocked(service.id))
                }
            } header: {
                Text("Engine Scripts")
            } footer: {
                Text("The JavaScript each engine runs when this action is triggered.")
            }
        }
        .navigationTitle(action.name.isEmpty ? "Action" : action.name)
        .navigationBarBackButtonHidden(isDirty)
        .interactiveDismissDisabled(isDirty)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if isDirty {
                    Button {
                        showingDiscardConfirmation = true
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Back")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    showingDeleteConfirmation = true
                } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete action")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    environment.updateAction(
                        id: action.id,
                        name: action.name,
                        shortcut: action.shortcut
                    )
                    dismiss()
                }
                .font(.body.weight(.semibold))
                .disabled(!isDirty)
            }
        }
        .alert("Shortcut Unavailable", isPresented: validationMessagePresented) {
            Button("OK", role: .cancel) {
                validationMessage = nil
            }
        } message: {
            Text(validationMessage ?? "Choose a different shortcut.")
        }
        .alert(
            "Delete \(action.name.isEmpty ? "Action" : action.name)?",
            isPresented: $showingDeleteConfirmation
        ) {
            Button("Delete Action", role: .destructive) {
                environment.removeAction(id: action.id)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This action and its engine scripts will be removed.")
        }
        .alert(
            "Discard Changes?",
            isPresented: $showingDiscardConfirmation
        ) {
            Button("Discard Changes", role: .destructive) {
                dismiss()
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("You have unsaved changes to this action.")
        }
    }
}

struct ActionScriptEditView: View {
    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    let action: CustomAction
    let service: Service
    @State private var code: String
    @State private var savedCode: String
    @State private var isInSync: Bool
    @State private var isTemplateBacked: Bool
    @State private var showingDiscardConfirmation = false

    init(action: CustomAction, service: Service, environment: AppEnvironment) {
        self.action = action
        self.service = service
        let defaultScript = ActionScripts.defaultScript(for: service, action: action)
        let initial = environment.actionScript(for: service, action: action)
        _isTemplateBacked = State(initialValue: defaultScript != nil)
        _isInSync = State(initialValue: defaultScript != nil && service.templateActionScriptSync[action.id] == true)
        _code = State(initialValue: initial)
        _savedCode = State(initialValue: initial)
    }

    private var isDirty: Bool {
        !isInSync && code != savedCode
    }

    var body: some View {
        Form {
            if isTemplateBacked {
                Section {
                    LatestDefaultToggle(
                        isInSync: isInSync,
                        syncedDescription: "This action runs Quiper's bundled template script and updates automatically.",
                        customDescription: "This action uses a custom editable script.",
                        setInSync: toggleSync
                    )
                } header: {
                    Text("Source")
                }
            }
            Section {
                CodeEditorView(code: $code, language: .javaScript, isReadOnly: isInSync)
                    .frame(minHeight: 300)
            } header: {
                Text("Script")
            } footer: {
                Text(isInSync
                     ? "This action runs Quiper's bundled template script and updates automatically. Disable latest default to edit it."
                     : "JavaScript executed in \(service.name) when this action runs.")
            }
        }
        .navigationTitle("\(action.name.isEmpty ? "Action" : action.name) · \(service.name)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isDirty)
        .interactiveDismissDisabled(isDirty)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if isDirty {
                    Button {
                        showingDiscardConfirmation = true
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Back")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") {
                    environment.saveCustomActionScript(code, serviceID: service.id, actionID: action.id)
                    dismiss()
                }
                .font(.body.weight(.semibold))
                .disabled(!isDirty)
            }
        }
        .background {
            NavigationPopGestureLock(isLocked: isDirty)
                .frame(width: 0, height: 0)
        }
        .alert(
            "Discard Changes?",
            isPresented: $showingDiscardConfirmation
        ) {
            Button("Discard Changes", role: .destructive) {
                dismiss()
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("Your unsaved script changes will be lost.")
        }
    }

    private func toggleSync(_ newValue: Bool) {
        guard let defaultScript = ActionScripts.defaultScript(for: service, action: action) else { return }
        environment.setTemplateActionScriptSync(newValue, serviceID: service.id, actionID: action.id)
        isInSync = newValue
        code = defaultScript
        savedCode = defaultScript
    }
}

private struct NavigationPopGestureLock: UIViewControllerRepresentable {
    let isLocked: Bool

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        let isLocked = isLocked
        DispatchQueue.main.async { [weak controller] in
            controller?.navigationController?.interactivePopGestureRecognizer?.isEnabled = !isLocked
        }
    }

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: ()) {
        controller.navigationController?.interactivePopGestureRecognizer?.isEnabled = true
    }
}

struct RoutingRulesEditView: View {
    @Binding var service: Service
    @FocusState private var focusedRuleID: UUID?

    var body: some View {
        Form {
            Section {
                if service.routingRules.isEmpty {
                    Text("No routing rules defined. Links will open externally by default.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(service.routingRules.indices), id: \.self) { index in
                        RoutingRuleField(
                            rule: $service.routingRules[index],
                            ruleID: service.routingRules[index].id,
                            focusedRuleID: $focusedRuleID,
                            allowedActions: service.isPinnedTabs ? [.popup, .external] : nil
                        )
                    }
                    .onDelete { offsets in
                        service.routingRules.remove(atOffsets: offsets)
                    }
                    .onMove { source, destination in
                        service.routingRules.move(fromOffsets: source, toOffset: destination)
                    }
                }
                Button {
                    service.routingRules.append(RoutingRule(pattern: "", action: service.isPinnedTabs ? .popup : .internalStay))
                } label: {
                    Label("Add Routing Rule", systemImage: "plus")
                }
            } header: {
                Text("Rules")
            } footer: {
                if service.isPinnedTabs {
                    Text("Rules are evaluated from top to bottom. The first matching pattern determines the action. Pinned tabs never navigate in place: stays open in a popup.")
                } else {
                    Text("Rules are evaluated from top to bottom. The first matching pattern determines the action. Reorder rules to adjust their priority.")
                }
            }
        }
        .navigationTitle("Routing Rules")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
    }
}

struct PinnedTabsEditView: View {
    @Binding var service: Service

    var body: some View {
        Form {
            Section {
                ForEach(Array(service.pinnedTabURLs.indices), id: \.self) { index in
                    HStack {
                        Text(SessionSlots.label(for: index))
                            .font(.body.monospacedDigit())
                            .fontWeight(.semibold)
                            .foregroundStyle(.secondary)
                            .frame(width: 24, alignment: .center)
                            .accessibilityLabel("Tab \(SessionSlots.label(for: index))")
                        TextField("https://example.com", text: $service.pinnedTabURLs[index])
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }
                .onMove { source, destination in
                    service.pinnedTabURLs.move(fromOffsets: source, toOffset: destination)
                }
            } header: {
                Text("Tab URLs")
            } footer: {
                Text("Each tab always opens its pinned URL. Closing a tab never loses it: selecting the tab again reopens the pinned address. Links never navigate a pinned tab in place; they open externally.")
            }
        }
        .navigationTitle("Pinned Tabs")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
        .onAppear {
            if service.pinnedTabURLs.count != Service.pinnedTabSlotCount {
                service.pinnedTabURLs = Service.normalizedPinnedTabURLs(service.pinnedTabURLs)
            }
        }
    }
}

struct CustomCSSEditView: View {
    @Binding var service: Service
    @State private var code: String
    @State private var isInSync: Bool
    @State private var isTemplateBacked: Bool

    init(service: Binding<Service>) {
        _service = service
        let defaultCSS = ActionScripts.defaultCustomCSS(for: service.wrappedValue)
        _isTemplateBacked = State(initialValue: defaultCSS != nil)
        _isInSync = State(initialValue: defaultCSS != nil && service.wrappedValue.templateCustomCSSSync)
        _code = State(initialValue: ActionScripts.resolvedCustomCSS(for: service.wrappedValue))
    }

    var body: some View {
        Form {
            if isTemplateBacked {
                Section {
                    LatestDefaultToggle(
                        isInSync: isInSync,
                        syncedDescription: "This stylesheet follows Quiper's bundled engine template and updates automatically.",
                        customDescription: "This engine uses a custom editable stylesheet.",
                        setInSync: toggleSync
                    )
                } header: {
                    Text("Source")
                } footer: {
                    Text("Use Latest Default keeps this engine's stylesheet in sync with Quiper's bundled template. Disable it to edit a custom stylesheet.")
                }
            }
            Section {
                CodeEditorView(code: $code, language: .css, isReadOnly: isInSync)
                    .frame(minHeight: 300)
            } header: {
                Text("Custom CSS")
            } footer: {
                Text(isInSync
                     ? "This engine follows Quiper's bundled stylesheet and cannot be edited."
                     : "Custom CSS injected into this engine's pages to adjust colors, fonts, or hide unwanted UI.")
            }
        }
        .navigationTitle("Custom CSS")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: code) { _, newValue in
            guard !isInSync else { return }
            service.customCSS = newValue
            service.templateCustomCSSSync = false
        }
    }

    private func toggleSync(_ newValue: Bool) {
        guard let defaultCSS = ActionScripts.defaultCustomCSS(for: service) else { return }
        isInSync = newValue
        service.templateCustomCSSSync = newValue
        if newValue {
            service.customCSS = nil
        } else {
            service.customCSS = defaultCSS
        }
        code = defaultCSS
    }
}

struct QuiperConfigDocument: FileDocument {
    static var readableContentTypes: [UTType] { [ConfigPortability.contentType] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func snapshot(contentType: UTType) throws -> Data {
        data
    }

    func fileWrapper(snapshot: Data, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: snapshot)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct SyncProviderPreparationFallbackView: View {
    var onClose: () -> Void
    @ObservedObject private var prep = SyncPreparationState.shared
    @State private var longWait = false
    @State private var timedOut = false

    var body: some View {
        Group {
            if timedOut {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: 32)).foregroundStyle(.orange)
                    Text("Sharing preparation timed out").font(.callout.weight(.semibold))
                    if let detail = prep.status?.detail {
                        Text(detail).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    Text("Close and try again.").font(.caption2).foregroundStyle(.secondary)
                    Button("Close", action: onClose).buttonStyle(.borderedProminent)
                }
            } else if longWait {
                VStack(spacing: 14) {
                    ProgressView()
                    Text("Still preparing…").font(.callout.weight(.medium))
                    if let status = prep.status, let detail = status.detail {
                        if let headline = status.stage.headline {
                            VStack(spacing: 4) {
                                Text(headline).font(.caption2).foregroundStyle(.secondary)
                                Text(detail).font(.caption.weight(.medium)).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
                            }
                        } else {
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Packaging snapshot…").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Close", action: onClose).buttonStyle(.bordered)
                }
            } else {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("Preparing sharing…").font(.callout).foregroundStyle(.secondary)
                    if let detail = prep.status?.detail {
                        Text(detail).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !timedOut { longWait = true }
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            timedOut = true
        }
    }
}
