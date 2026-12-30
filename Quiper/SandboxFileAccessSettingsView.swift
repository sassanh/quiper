import AppKit
import SwiftUI

private struct SandboxRuleRow: Identifiable {
    let indexPath: [Int]
    let parentPath: String
    let path: String
    let depth: Int
    let siblingPaths: [String]

    var id: String {
        indexPath.map(String.init).joined(separator: ".")
    }

    var isAllow: Bool {
        depth % 2 == 0
    }
}

private struct SandboxPathEditorRequest: Identifiable {
    enum Kind {
        case add(
            parentIndexPath: [Int],
            parentPath: String,
            existingSiblingPaths: [String],
            createsAllowRule: Bool
        )
        case edit(
            indexPath: [Int],
            parentPath: String,
            originalPath: String,
            siblingPaths: [String],
            isAllowRule: Bool
        )
    }

    let id = UUID()
    let operation: EngineSandboxFileOperation
    let kind: Kind
}

private struct SandboxFollowConfirmation: Identifiable {
    let id = UUID()
    let operation: EngineSandboxFileOperation
    let target: EngineSandboxFileOperation
}

struct SandboxFileAccessSettingsView: View {
    @Binding var configuration: EngineSandboxFileAccessConfiguration
    let defaults: EngineSandboxFileAccessDefaults
    let onChange: () -> Void

    @State private var selectedOperation: EngineSandboxFileOperation = .readData
    @State private var pathEditor: SandboxPathEditorRequest?
    @State private var showsAllSummaryNotes = false
    @State private var showResetAllConfirmation = false
    @State private var isOperationPickerExpanded = false
    @State private var operationFilter = ""
    @State private var followConfirmation: SandboxFollowConfirmation?
    @FocusState private var isOperationFilterFocused: Bool

    var body: some View {
        let analysis = EngineSandboxFileAccessAnalyzer.analyze(
            configuration: configuration,
            defaults: defaults
        )
        SettingsSection(
            title: "File Access",
            icon: "folder.badge.gearshape",
            iconColor: .teal.settingsResolved
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Each operation has its own editable tree under a disallowed / root. Top-level rules allow paths; child rules are exceptions of the opposite type. Following tabs share their source's tree and stay read-only.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                summaryPanel(analysis)

                operationSelector(analysis)

                if let tab = analysis.resolution.tab(for: selectedOperation) {
                    operationDetail(operation: selectedOperation, tab: tab, analysis: analysis)
                }
            }
            .padding(16)
            .onChange(of: isOperationPickerExpanded) { _, isExpanded in
                if isExpanded {
                    isOperationFilterFocused = true
                } else {
                    operationFilter = ""
                    isOperationFilterFocused = false
                }
            }
        }
        .sheet(item: $pathEditor) { request in
            SandboxPathEditorSheet(
                request: request,
                validate: { input in
                    try validatePath(input, for: request)
                },
                commit: { canonicalPath in
                    commitPath(canonicalPath, for: request)
                }
            )
        }
        .alert("Reset all file access settings?", isPresented: $showResetAllConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                var updated = configuration
                updated.resetAll()
                commit(updated)
            }
        } message: {
            Text("Every operation will go back to its built-in baseline or follow default.")
        }
    }

    private func summaryPanel(_ analysis: EngineSandboxFileAccessAnalysis) -> some View {
        let independentCount = analysis.resolution.tabs.values.filter { $0.follows == nil }.count
        let followingCount = analysis.resolution.tabs.values.count - independentCount
        let notes = analysis.notes
        let visibleNotes = showsAllSummaryNotes ? notes : Array(notes.prefix(3))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Label("\(independentCount) independent", systemImage: "slider.horizontal.3")
                    .font(.caption.weight(.semibold))
                Label("\(followingCount) following", systemImage: "link")
                    .font(.caption.weight(.semibold))
                Spacer()
                if configuration.hasOverrides {
                    Button("Reset All to Defaults") {
                        showResetAllConfirmation = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if !visibleNotes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(visibleNotes) { note in
                        noteRow(note)
                    }
                    if notes.count > 3 {
                        Button(showsAllSummaryNotes ? "Show Fewer Hints" : "Show \(notes.count - 3) More Hints") {
                            showsAllSummaryNotes.toggle()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    private func noteRow(_ note: EngineSandboxFileAccessNote) -> some View {
        Button {
            if let operation = note.operations.first {
                selectOperation(operation)
            }
        } label: {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.orange)
                    .padding(.top, 1)
                Text(note.summaryText)
                    .font(.caption)
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let operation = note.operations.first, operation != selectedOperation {
                    Text(operation.shortLabel)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func operationSelector(_ analysis: EngineSandboxFileAccessAnalysis) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            operationPickerButton(analysis)
            if isOperationPickerExpanded {
                operationPickerPanel(analysis)
            }
        }
    }

    private func operationPickerButton(_ analysis: EngineSandboxFileAccessAnalysis) -> some View {
        let tab = analysis.resolution.tab(for: selectedOperation)
        let isFollowing = tab?.follows != nil
        let isModified = tab?.hasOverride ?? false
        let hasWarnings = !analysis.notes(for: selectedOperation).isEmpty
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                isOperationPickerExpanded.toggle()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isFollowing ? "link" : "slider.horizontal.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.teal.settingsResolved)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(selectedOperation.displayName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(.primary)
                        if hasWarnings {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(.orange)
                        } else if isModified {
                            Circle()
                                .fill(Color.teal.settingsResolved)
                                .frame(width: 5, height: 5)
                        }
                    }
                    Text(
                        isFollowing
                            ? "Following \(tab?.follows?.displayName ?? "")"
                            : "Independent"
                    )
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .rotationEffect(.degrees(isOperationPickerExpanded ? 180 : 0))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pickerCardStyle(isSelected: isOperationPickerExpanded, accentColor: .teal)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("SandboxFileOperationPicker")
    }

    private func operationPickerPanel(_ analysis: EngineSandboxFileAccessAnalysis) -> some View {
        let query = operationFilter.trimmingCharacters(in: .whitespacesAndNewlines)
        let readOperations = filteredOperations(kind: .read, query: query)
        let writeOperations = filteredOperations(kind: .write, query: query)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                TextField("Filter operations", text: $operationFilter)
                    .textFieldStyle(.plain)
                    .font(.callout)
                    .focused($isOperationFilterFocused)
                    .accessibilityIdentifier("SandboxFileOperationFilter")
                if !operationFilter.isEmpty {
                    Button {
                        operationFilter = ""
                        isOperationFilterFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear operation filter")
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(NSColor.textBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
            )

            if readOperations.isEmpty && writeOperations.isEmpty {
                Text("No operations match “\(query)”.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 4)
            } else {
                if !readOperations.isEmpty {
                    operationGrid(
                        title: "Read Operations",
                        operations: readOperations,
                        analysis: analysis
                    )
                }
                if !writeOperations.isEmpty {
                    operationGrid(
                        title: "Write Operations",
                        operations: writeOperations,
                        analysis: analysis
                    )
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    private func filteredOperations(
        kind: EngineSandboxFileOperation.Kind,
        query: String
    ) -> [EngineSandboxFileOperation] {
        let operations = EngineSandboxFileOperation.allCases.filter { $0.kind == kind }
        guard !query.isEmpty else { return operations }
        let kindName: String
        switch kind {
        case .read: kindName = "read"
        case .write: kindName = "write"
        }
        return operations.filter { operation in
            [operation.displayName, operation.shortLabel, operation.rawValue, operation.detail, kindName]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    private func selectOperation(_ operation: EngineSandboxFileOperation) {
        selectedOperation = operation
        isOperationPickerExpanded = false
        operationFilter = ""
        isOperationFilterFocused = false
    }

    private func operationGrid(
        title: String,
        operations: [EngineSandboxFileOperation],
        analysis: EngineSandboxFileAccessAnalysis
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 136), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(operations) { operation in
                    operationTab(operation, analysis: analysis)
                }
            }
        }
    }

    private func operationTab(
        _ operation: EngineSandboxFileOperation,
        analysis: EngineSandboxFileAccessAnalysis
    ) -> some View {
        let tab = analysis.resolution.tab(for: operation)
        let isFollowing = tab?.follows != nil
        let isModified = tab?.hasOverride ?? false
        let hasWarnings = !analysis.notes(for: operation).isEmpty
        let isSelected = selectedOperation == operation
        return Button {
            selectOperation(operation)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(operation.shortLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if hasWarnings {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(.orange)
                    } else if isModified {
                        Circle()
                            .fill(Color.teal.settingsResolved)
                            .frame(width: 5, height: 5)
                    }
                }
                HStack(spacing: 4) {
                    Image(systemName: isFollowing ? "link" : "slider.horizontal.3")
                        .font(.system(size: 9, weight: .medium))
                    Text(isFollowing ? "Follows \(tab?.follows?.shortLabel ?? "")" : "Independent")
                        .font(.system(size: 10))
                        .lineLimit(1)
                }
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pickerCardStyle(isSelected: isSelected, accentColor: .teal)
        }
        .buttonStyle(.plain)
        .help(operation.detail)
        .accessibilityIdentifier("SandboxFileTab\(operation.rawValue)")
    }

    private func operationDetail(
        operation: EngineSandboxFileOperation,
        tab: EngineSandboxFileAccessResolvedTab,
        analysis: EngineSandboxFileAccessAnalysis
    ) -> some View {
        let tabNotes = analysis.notes(for: operation)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(operation.displayName)
                            .font(.headline)
                        if tab.isDefault {
                            badge("Default", color: .secondary)
                        } else {
                            badge("Modified", color: .teal.settingsResolved)
                        }
                        if tab.isRepairedCycle {
                            badge("Cycle Repaired", color: .orange)
                        }
                    }
                    Text(operation.detail)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(defaultDescription(for: operation))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if tab.follows == nil {
                        let followedByCount = analysis.resolution.followedByCount(for: operation)
                        if followedByCount > 0 {
                            Label(
                                "Followed by \(followedByCount) \(followedByCount == 1 ? "tab" : "tabs")",
                                systemImage: "arrow.triangle.branch"
                            )
                            .font(.caption)
                            .foregroundColor(.secondary)
                        }
                    }
                }
                Spacer(minLength: 8)
                if !tab.isDefault {
                    Button("Reset to Default") {
                        resetOperation(operation)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Remove this tab's overrides and return to its default configuration")
                }
            }

            if !tabNotes.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(tabNotes) { note in
                        if let text = note.text(for: operation) {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(.orange)
                                    .padding(.top, 1)
                                Text(text)
                                    .font(.caption)
                                    .foregroundColor(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.orange.opacity(0.08))
                )
            }

            modePicker(operation: operation, tab: tab, analysis: analysis)

            if let source = tab.follows {
                followSourceControl(operation: operation, tab: tab, source: source, analysis: analysis)
            }

            rulesSection(operation: operation, tab: tab)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
        )
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(color.opacity(0.14))
            )
    }

    private func defaultDescription(for operation: EngineSandboxFileOperation) -> String {
        if let source = operation.defaultFollowSource {
            return "Default: follows \(source.displayName)."
        }
        let count = defaults.baselinePaths(for: operation).count
        return "Default: independent with \(count) baseline \(count == 1 ? "path" : "paths")."
    }

    private func modePicker(
        operation: EngineSandboxFileOperation,
        tab: EngineSandboxFileAccessResolvedTab,
        analysis: EngineSandboxFileAccessAnalysis
    ) -> some View {
        let validTargets = analysis.resolution.validFollowTargets(for: operation)
        let canFollow = tab.follows != nil || !validTargets.isEmpty
        return HStack(spacing: 10) {
            modeCard(
                title: "Independent",
                subtitle: "Edit this tab's own tree",
                icon: "slider.horizontal.3",
                isSelected: tab.follows == nil,
                isEnabled: true
            ) {
                guard tab.follows != nil else { return }
                var updated = configuration
                updated.setConfiguration(
                    .independent(tab.effectiveTree),
                    for: operation,
                    defaults: defaults
                )
                commit(updated)
            }
            modeCard(
                title: "Follow Another Tab",
                subtitle: "Read-only shared tree",
                icon: "link",
                isSelected: tab.follows != nil,
                isEnabled: canFollow
            ) {
                guard tab.follows == nil, let target = followTarget(
                    for: operation,
                    validTargets: validTargets
                ) else {
                    return
                }
                requestFollow(
                    operation: operation,
                    target: target,
                    tab: tab,
                    analysis: analysis
                )
            }
            .help(canFollow ? "Follow another operation's tree" : "No other tab can be followed without creating a cycle.")
        }
        .alert(
            "Replace Independent Rules?",
            isPresented: Binding(
                get: { followConfirmation != nil },
                set: { isPresented in
                    if !isPresented {
                        followConfirmation = nil
                    }
                }
            ),
            presenting: followConfirmation
        ) { request in
            Button("Cancel", role: .cancel) {
                followConfirmation = nil
            }
            Button("Follow and Discard Rules", role: .destructive) {
                applyFollow(operation: request.operation, target: request.target)
                followConfirmation = nil
            }
        } message: { request in
            Text("\(request.operation.displayName) currently has its own rules. Following \(request.target.displayName) replaces them with a read-only link; switching back to Independent will start from \(request.target.displayName)'s tree.")
        }
    }

    private func modeCard(
        title: String,
        subtitle: String,
        icon: String,
        isSelected: Bool,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isSelected ? .teal.settingsResolved : .secondary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pickerCardStyle(isSelected: isSelected, accentColor: .teal)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
    }

    private func followTarget(
        for operation: EngineSandboxFileOperation,
        validTargets: [EngineSandboxFileOperation]
    ) -> EngineSandboxFileOperation? {
        if let preferred = operation.defaultFollowSource, validTargets.contains(preferred) {
            return preferred
        }
        return validTargets.first
    }

    private func followSourceControl(
        operation: EngineSandboxFileOperation,
        tab: EngineSandboxFileAccessResolvedTab,
        source: EngineSandboxFileOperation,
        analysis: EngineSandboxFileAccessAnalysis
    ) -> some View {
        let validTargets = analysis.resolution.validFollowTargets(for: operation)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(validTargets) { target in
                        Button {
                            applyFollow(operation: operation, target: target)
                        } label: {
                            if target == source {
                                Label(target.displayName, systemImage: "checkmark")
                            } else {
                                Text(target.displayName)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Following \(source.displayName)")
                            .font(.callout)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color(NSColor.controlBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.secondary.opacity(0.35), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                Spacer(minLength: 4)
                Button("Edit \(tab.rootSource.shortLabel)") {
                    selectOperation(tab.rootSource)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Text(followDescription(tab: tab, source: source))
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func followDescription(
        tab: EngineSandboxFileAccessResolvedTab,
        source: EngineSandboxFileOperation
    ) -> String {
        if tab.rootSource != source {
            return "Read-only tree derived from \(tab.rootSource.displayName) through \(source.displayName)."
        }
        return "Read-only tree derived from \(source.displayName)."
    }

    private func requestFollow(
        operation: EngineSandboxFileOperation,
        target: EngineSandboxFileOperation,
        tab: EngineSandboxFileAccessResolvedTab,
        analysis: EngineSandboxFileAccessAnalysis
    ) {
        if tab.follows == nil,
           let targetTree = analysis.resolution.tab(for: target)?.effectiveTree,
           targetTree != tab.effectiveTree {
            followConfirmation = SandboxFollowConfirmation(operation: operation, target: target)
            return
        }
        applyFollow(operation: operation, target: target)
    }

    private func applyFollow(
        operation: EngineSandboxFileOperation,
        target: EngineSandboxFileOperation
    ) {
        var updated = configuration
        updated.setConfiguration(.following(target), for: operation, defaults: defaults)
        commit(updated)
    }

    private func rulesSection(
        operation: EngineSandboxFileOperation,
        tab: EngineSandboxFileAccessResolvedTab
    ) -> some View {
        let isReadOnly = tab.follows != nil
        let tree = tab.effectiveTree
        let rows = flattenedRows(tree.rules)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(isReadOnly ? "Rules (read-only)" : "Rules")
                    .font(.subheadline.weight(.semibold))
                if isReadOnly {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                Spacer()
                if !isReadOnly {
                    Button {
                        presentAdd(
                            operation: operation,
                            parentIndexPath: [],
                            parentPath: "/",
                            existingSiblingPaths: tree.rules.map(\.path),
                            createsAllowRule: true
                        )
                    } label: {
                        Label("Add Allowed Path", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                rootRuleRow
                if rows.isEmpty {
                    Text(isReadOnly ? "This tab allows no paths." : "No paths are allowed. Add an allowed path to permit access.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                } else {
                    ForEach(rows) { row in
                        Divider()
                            .padding(.leading, CGFloat(row.depth) * 18 + 10)
                        ruleRow(row, operation: operation, tree: tree, isReadOnly: isReadOnly)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(NSColor.textBackgroundColor).opacity(0.45))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
            )
        }
    }

    private var rootRuleRow: some View {
        HStack(spacing: 8) {
            accessBadge(isAllow: false)
            Text("/")
                .font(.system(.callout, design: .monospaced))
                .fontWeight(.semibold)
            Spacer()
            Text("Root")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private func ruleRow(
        _ row: SandboxRuleRow,
        operation: EngineSandboxFileOperation,
        tree: EngineSandboxFileTree,
        isReadOnly: Bool
    ) -> some View {
        HStack(spacing: 8) {
            if row.depth > 0 {
                Image(systemName: "arrow.turn.down.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            accessBadge(isAllow: row.isAllow)
            Text(row.path)
                .font(.system(.callout, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .help(row.path)
            Spacer(minLength: 4)
            if !isReadOnly {
                Button {
                    let childPaths = tree.rule(at: row.indexPath)?.children.map(\.path) ?? []
                    presentAdd(
                        operation: operation,
                        parentIndexPath: row.indexPath,
                        parentPath: row.path,
                        existingSiblingPaths: childPaths,
                        createsAllowRule: !row.isAllow
                    )
                } label: {
                    Image(systemName: "plus.circle")
                }
                .buttonStyle(.borderless)
                .help("Add \(row.isAllow ? "disallowed" : "allowed") exception inside this path")
                .accessibilityLabel("Add \(row.isAllow ? "disallowed" : "allowed") exception under \(row.path)")

                Button {
                    presentEdit(row, operation: operation, tree: tree)
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .help("Edit path")
                .accessibilityLabel("Edit \(row.path)")

                Button {
                    removeRule(at: row.indexPath, operation: operation)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Remove rule and its child exceptions")
                .accessibilityLabel("Remove \(row.path)")
            }
        }
        .padding(.leading, CGFloat(row.depth) * 18 + 10)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func accessBadge(isAllow: Bool) -> some View {
        let color: Color = isAllow ? .green : .red
        return Text(isAllow ? "Allow" : "Disallow")
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundColor(color)
            .frame(width: 52)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(color.opacity(0.13))
            )
    }

    private func flattenedRows(
        _ rules: [EngineSandboxFileRule],
        parentPath: String = "/",
        parentIndexPath: [Int] = [],
        depth: Int = 0
    ) -> [SandboxRuleRow] {
        let siblingPaths = rules.map { EngineSandboxLayout.canonicalPath(of: $0.path) }
        var result: [SandboxRuleRow] = []
        for (index, rule) in rules.enumerated() {
            let indexPath = parentIndexPath + [index]
            result.append(
                SandboxRuleRow(
                    indexPath: indexPath,
                    parentPath: parentPath,
                    path: rule.path,
                    depth: depth,
                    siblingPaths: siblingPaths
                )
            )
            result.append(
                contentsOf: flattenedRows(
                    rule.children,
                    parentPath: rule.path,
                    parentIndexPath: indexPath,
                    depth: depth + 1
                )
            )
        }
        return result
    }

    private func presentAdd(
        operation: EngineSandboxFileOperation,
        parentIndexPath: [Int],
        parentPath: String,
        existingSiblingPaths: [String],
        createsAllowRule: Bool
    ) {
        pathEditor = SandboxPathEditorRequest(
            operation: operation,
            kind: .add(
                parentIndexPath: parentIndexPath,
                parentPath: EngineSandboxLayout.canonicalPath(of: parentPath),
                existingSiblingPaths: existingSiblingPaths.map(EngineSandboxLayout.canonicalPath),
                createsAllowRule: createsAllowRule
            )
        )
    }

    private func presentEdit(
        _ row: SandboxRuleRow,
        operation: EngineSandboxFileOperation,
        tree: EngineSandboxFileTree
    ) {
        guard let rule = tree.rule(at: row.indexPath) else { return }
        let parentPath: String
        if row.indexPath.count == 1 {
            parentPath = "/"
        } else {
            parentPath = tree.rule(at: Array(row.indexPath.dropLast()))?.path ?? "/"
        }
        pathEditor = SandboxPathEditorRequest(
            operation: operation,
            kind: .edit(
                indexPath: row.indexPath,
                parentPath: EngineSandboxLayout.canonicalPath(of: parentPath),
                originalPath: EngineSandboxLayout.canonicalPath(of: rule.path),
                siblingPaths: row.siblingPaths,
                isAllowRule: row.isAllow
            )
        )
    }

    private func validatePath(
        _ input: String,
        for request: SandboxPathEditorRequest
    ) throws -> String {
        switch request.kind {
        case .add(_, let parentPath, let existingSiblingPaths, _):
            return try EngineSandboxFilePathValidator.exceptionPath(
                input,
                parentPath: parentPath,
                existingSiblingPaths: existingSiblingPaths,
                canonicalize: EngineSandboxLayout.canonicalPath
            )
        case .edit(_, let parentPath, let originalPath, let siblingPaths, _):
            return try EngineSandboxFilePathValidator.editedPath(
                input,
                originalPath: originalPath,
                parentPath: parentPath,
                siblingPaths: siblingPaths,
                canonicalize: EngineSandboxLayout.canonicalPath
            )
        }
    }

    private func commitPath(
        _ canonicalPath: String,
        for request: SandboxPathEditorRequest
    ) {
        let resolution = EngineSandboxFileAccessResolver.resolve(
            configuration: configuration,
            defaults: defaults
        )
        guard let tab = resolution.tab(for: request.operation), tab.follows == nil else { return }
        var tree = tab.effectiveTree
        switch request.kind {
        case .add(let parentIndexPath, _, _, _):
            tree.appendRule(EngineSandboxFileRule(path: canonicalPath), under: parentIndexPath)
        case .edit(let indexPath, _, _, _, _):
            tree.renameRule(at: indexPath, to: canonicalPath)
        }
        var updated = configuration
        updated.setConfiguration(.independent(tree), for: request.operation, defaults: defaults)
        commit(updated)
    }

    private func removeRule(at indexPath: [Int], operation: EngineSandboxFileOperation) {
        let resolution = EngineSandboxFileAccessResolver.resolve(
            configuration: configuration,
            defaults: defaults
        )
        guard let tab = resolution.tab(for: operation), tab.follows == nil else { return }
        var tree = tab.effectiveTree
        tree.removeRule(at: indexPath)
        var updated = configuration
        updated.setConfiguration(.independent(tree), for: operation, defaults: defaults)
        commit(updated)
    }

    private func resetOperation(_ operation: EngineSandboxFileOperation) {
        var updated = configuration
        updated.reset(operation)
        commit(updated)
    }

    private func commit(_ updated: EngineSandboxFileAccessConfiguration) {
        guard updated != configuration else { return }
        configuration = updated
        onChange()
    }
}

private struct SandboxPathEditorSheet: View {
    let request: SandboxPathEditorRequest
    let validate: (String) throws -> String
    let commit: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pathText: String
    @State private var errorMessage = ""

    init(
        request: SandboxPathEditorRequest,
        validate: @escaping (String) throws -> String,
        commit: @escaping (String) -> Void
    ) {
        self.request = request
        self.validate = validate
        self.commit = commit
        switch request.kind {
        case .add(_, let parentPath, _, _):
            let prefix = parentPath == "/" ? "" : parentPath + "/"
            _pathText = State(initialValue: prefix)
        case .edit(_, _, let originalPath, _, _):
            _pathText = State(initialValue: originalPath)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            Text(explanation)
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                TextField("/absolute/path", text: $pathText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
                Button("Choose in Finder…") {
                    chooseInFinder()
                }
            }

            if !errorMessage.isEmpty {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.red)
                        .padding(.top, 1)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Save") {
                    save()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(pathText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 540)
    }

    private var title: String {
        switch request.kind {
        case .add(_, let parentPath, _, let createsAllowRule):
            if parentPath == "/" {
                return "Add Allowed Path"
            }
            return createsAllowRule ? "Add Allowed Exception" : "Add Disallowed Exception"
        case .edit(_, _, _, _, let isAllowRule):
            return isAllowRule ? "Edit Allowed Path" : "Edit Disallowed Exception"
        }
    }

    private var parentPath: String {
        switch request.kind {
        case .add(_, let parentPath, _, _):
            return parentPath
        case .edit(_, let parentPath, _, _, _):
            return parentPath
        }
    }

    private var explanation: String {
        switch request.kind {
        case .add(_, let parentPath, _, let createsAllowRule):
            if parentPath == "/" {
                return "Enter an absolute path. This rule allows the path and its contents."
            }
            let kind = createsAllowRule ? "allow" : "disallow"
            return "Enter an absolute path inside \(parentPath). This \(kind) exception overrides its parent for the path and its contents."
        case .edit(_, let parentPath, _, _, _):
            return "Enter an absolute path inside \(parentPath). Child exceptions move with this path."
        }
    }

    private func chooseInFinder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.showsHiddenFiles = true
        panel.prompt = "Choose"
        panel.message = "Choose a file or folder inside \(parentPath)."
        if let directoryURL = existingDirectoryURL(from: parentPath) {
            panel.directoryURL = directoryURL
        }
        if panel.runModal() == .OK, let url = panel.url {
            pathText = EngineSandboxLayout.canonicalPath(of: url.path)
            errorMessage = ""
        }
    }

    private func existingDirectoryURL(from path: String) -> URL? {
        var cursor = URL(fileURLWithPath: path, isDirectory: true)
        while true {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: cursor.path, isDirectory: &isDirectory) {
                return isDirectory.boolValue ? cursor : nil
            }
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path {
                return nil
            }
            cursor = parent
        }
    }

    private func save() {
        do {
            let canonicalPath = try validate(pathText)
            commit(canonicalPath)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
