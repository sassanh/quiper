import Foundation
#if os(macOS)
import AppKit
#endif

// MARK: - Routing

enum RoutingAction: String, Codable, CaseIterable, Identifiable {
    case internalStay = "Internal"
    case popup = "Popup"
    case prompt = "Prompt"
    case external = "Safari"

    var id: String { rawValue }
}

struct RoutingRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var pattern: String
    var action: RoutingAction

    init(id: UUID = UUID(), pattern: String, action: RoutingAction) {
        self.id = id
        self.pattern = pattern
        self.action = action
    }
}

// MARK: - Service

enum EngineType: String, Codable, CaseIterable, Identifiable {
    case singleURL = "singleURL"
    case pinnedTabs = "pinnedTabs"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .singleURL: return "Single URL"
        case .pinnedTabs: return "Pinned Tabs"
        }
    }
}

struct Service: Codable, Identifiable {
    var id = UUID()
    var name: String
    var url: String
    var engineType: EngineType = .singleURL
    var pinnedTabURLs: [String] = []
    var focus_selector: String
    var actionScripts: [UUID: String] = [:]
    var activationShortcut: HotkeyConfiguration?
    var customCSS: String?
    var routingRules: [RoutingRule] = []
    /// Where links handed to Quiper by other applications open when this
    /// engine claims their domain.
    var externalLinkHandler: ExternalLinkHandler = ExternalLinkHandler()
    var iconBase64: String?
    var iconManuallyUnset: Bool?
    var isEncrypted: Bool = false
    /// True once this engine's sparsebundle was created or migrated with diskutil.
    /// True once this engine's metadata has been migrated into the secure bundle.
    /// After migration, metadata fields are no longer persisted in settings.json.
    var hasMigratedMetadata: Bool = false
    /// True for engines that were decrypted for migration export and should be
    /// automatically re-secured after import. Carries provenance that the engine
    /// originally used Secure Storage.
    var originatedFromSecureStorage: Bool = false
    var lockOnSwitchAway: Bool = true
    var lockAfterInactivity: Bool = false
    var autoLockInactivityTimeout: Int = 5
    var preservePrompt: Bool = true
    var restoreTerminalStateAfterRelaunch: Bool = true
    var sandboxInbound: EngineSandboxInbound = .none
    var sandboxOutbound: EngineSandboxOutbound = .anyIP
    var sandboxFileAccess: EngineSandboxFileAccessConfiguration = EngineSandboxFileAccessConfiguration()
    var templateActionScriptSync: [UUID: Bool] = [:]
    var templatePromptInputSelectorSync: Bool = false
    var templateCustomCSSSync: Bool = false

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case url
        case engineType
        case pinnedTabURLs
        case focus_selector
        case actionScripts
        case activationShortcut
        case routingRules
        case externalLinkHandler
        case associatedDomains // legacy
        case friendDomains // legacy
        case customCSS
        case iconBase64
        case iconManuallyUnset
        case isEncrypted
        case hasMigratedMetadata
        case originatedFromSecureStorage
        case lockOnSwitchAway
        case lockAfterInactivity
        case autoLockInactivityTimeout
        case autoLockPolicy // Keep for decoding legacy settings
        case preservePrompt
        case restoreTerminalStateAfterRelaunch
        case sandboxInbound
        case sandboxOutbound
        case sandboxFileAccess
        case templateActionScriptSync
        case templatePromptInputSelectorSync
        case templateCustomCSSSync
    }

    init(id: UUID = UUID(),
         name: String,
         url: String,
         engineType: EngineType = .singleURL,
         pinnedTabURLs: [String] = [],
         focus_selector: String,
         actionScripts: [UUID: String] = [:],
         activationShortcut: HotkeyConfiguration? = nil,
         routingRules: [RoutingRule] = [],
         customCSS: String? = nil,
         iconBase64: String? = nil,
         iconManuallyUnset: Bool? = nil,
         isEncrypted: Bool = false,
         hasMigratedMetadata: Bool = false,
         originatedFromSecureStorage: Bool = false,
         lockOnSwitchAway: Bool = true,
         lockAfterInactivity: Bool = false,
         autoLockInactivityTimeout: Int = 5,
         preservePrompt: Bool = true,
         restoreTerminalStateAfterRelaunch: Bool = true,
         templateActionScriptSync: [UUID: Bool] = [:],
         templatePromptInputSelectorSync: Bool = false,
         templateCustomCSSSync: Bool = false,
         sandboxInbound: EngineSandboxInbound = .none,
         sandboxOutbound: EngineSandboxOutbound = .anyIP,
         sandboxFileAccess: EngineSandboxFileAccessConfiguration = EngineSandboxFileAccessConfiguration()) {
        self.id = id
        self.name = name
        self.url = url
        self.engineType = engineType
        self.pinnedTabURLs = pinnedTabURLs
        self.focus_selector = focus_selector
        self.actionScripts = actionScripts
        self.activationShortcut = activationShortcut
        self.routingRules = routingRules
        self.customCSS = customCSS
        self.iconBase64 = iconBase64
        self.iconManuallyUnset = iconManuallyUnset
        self.isEncrypted = isEncrypted
        self.hasMigratedMetadata = hasMigratedMetadata
        self.originatedFromSecureStorage = originatedFromSecureStorage
        self.lockOnSwitchAway = lockOnSwitchAway
        self.lockAfterInactivity = lockAfterInactivity
        self.autoLockInactivityTimeout = autoLockInactivityTimeout
        self.preservePrompt = preservePrompt
        self.restoreTerminalStateAfterRelaunch = restoreTerminalStateAfterRelaunch
        self.sandboxInbound = sandboxInbound
        self.sandboxOutbound = sandboxOutbound
        self.sandboxFileAccess = sandboxFileAccess
        self.templateActionScriptSync = templateActionScriptSync
        self.templatePromptInputSelectorSync = templatePromptInputSelectorSync
        self.templateCustomCSSSync = templateCustomCSSSync
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Untitled Engine"
        url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        engineType = try container.decodeIfPresent(EngineType.self, forKey: .engineType) ?? .singleURL
        pinnedTabURLs = try container.decodeIfPresent([String].self, forKey: .pinnedTabURLs) ?? []
        if engineType == .pinnedTabs {
            pinnedTabURLs = Service.normalizedPinnedTabURLs(pinnedTabURLs)
        } else {
            pinnedTabURLs = []
        }
        focus_selector = try container.decodeIfPresent(String.self, forKey: .focus_selector) ?? ""
        actionScripts = try container.decodeIfPresent([UUID: String].self, forKey: .actionScripts) ?? [:]
        activationShortcut = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .activationShortcut)

        if let decodedRules = try container.decodeIfPresent([RoutingRule].self, forKey: .routingRules) {
            self.routingRules = decodedRules
        } else {
            let associated = try container.decodeIfPresent([String].self, forKey: .associatedDomains) ?? []
            let friend = try container.decodeIfPresent([String].self, forKey: .friendDomains) ?? []

            if !associated.isEmpty || !friend.isEmpty {
                var rules: [RoutingRule] = []
                for pat in associated {
                    let trimmed = pat.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.hasPrefix("!") {
                        rules.append(RoutingRule(pattern: String(trimmed.dropFirst()), action: .external))
                    } else if trimmed.hasPrefix("+") {
                        rules.append(RoutingRule(pattern: String(trimmed.dropFirst()), action: .popup))
                    } else {
                        rules.append(RoutingRule(pattern: trimmed, action: .internalStay))
                    }
                }
                for pat in friend {
                    let trimmed = pat.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.hasPrefix("!") {
                        rules.append(RoutingRule(pattern: String(trimmed.dropFirst()), action: .external))
                    } else if trimmed.hasPrefix("+") {
                        rules.append(RoutingRule(pattern: String(trimmed.dropFirst()), action: .popup))
                    } else {
                        rules.append(RoutingRule(pattern: trimmed, action: .prompt))
                    }
                }
                self.routingRules = rules
            } else {
                self.routingRules = []
            }
        }

        customCSS = try container.decodeIfPresent(String.self, forKey: .customCSS)
        iconBase64 = try container.decodeIfPresent(String.self, forKey: .iconBase64)
        iconManuallyUnset = try container.decodeBoolIfPresent(forKey: .iconManuallyUnset)
        isEncrypted = try container.decodeBoolIfPresent(forKey: .isEncrypted) ?? false
        hasMigratedMetadata = try container.decodeBoolIfPresent(forKey: .hasMigratedMetadata) ?? false
        originatedFromSecureStorage = try container.decodeBoolIfPresent(forKey: .originatedFromSecureStorage) ?? false

        let switchAway = try container.decodeBoolIfPresent(forKey: .lockOnSwitchAway)
        let inactivity = try container.decodeBoolIfPresent(forKey: .lockAfterInactivity)

        if let switchAway = switchAway, let inactivity = inactivity {
            self.lockOnSwitchAway = switchAway
            self.lockAfterInactivity = inactivity
        } else if let legacyPolicy = try container.decodeIfPresent(AutoLockPolicy.self, forKey: .autoLockPolicy) {
            self.lockOnSwitchAway = (legacyPolicy == .onSwitchAway)
            self.lockAfterInactivity = (legacyPolicy == .afterInactivity)
        } else {
            self.lockOnSwitchAway = true
            self.lockAfterInactivity = false
        }

        autoLockInactivityTimeout = try container.decodeIfPresent(Int.self, forKey: .autoLockInactivityTimeout) ?? 5
        preservePrompt = try container.decodeBoolIfPresent(forKey: .preservePrompt) ?? true
        restoreTerminalStateAfterRelaunch = try container.decodeBoolIfPresent(forKey: .restoreTerminalStateAfterRelaunch) ?? true
        sandboxInbound = try container.decodeIfPresent(EngineSandboxInbound.self, forKey: .sandboxInbound) ?? .none
        sandboxOutbound = try container.decodeIfPresent(EngineSandboxOutbound.self, forKey: .sandboxOutbound) ?? .anyIP
        sandboxFileAccess = (try? container.decodeIfPresent(
            EngineSandboxFileAccessConfiguration.self,
            forKey: .sandboxFileAccess
        )) ?? EngineSandboxFileAccessConfiguration()
        templateActionScriptSync = try container.decodeIfPresent([UUID: Bool].self, forKey: .templateActionScriptSync) ?? [:]
        templatePromptInputSelectorSync = try container.decodeBoolIfPresent(forKey: .templatePromptInputSelectorSync) ?? false
        templateCustomCSSSync = try container.decodeBoolIfPresent(forKey: .templateCustomCSSSync) ?? false
        externalLinkHandler = try container.decodeIfPresent(ExternalLinkHandler.self, forKey: .externalLinkHandler) ?? ExternalLinkHandler()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        if let activationShortcut {
            try container.encode(activationShortcut, forKey: .activationShortcut)
        }

        let isMigrated = isEncrypted && hasMigratedMetadata
        if engineType == .pinnedTabs {
            try container.encode(engineType, forKey: .engineType)
        }
        if !isMigrated {
            try container.encode(url, forKey: .url)
            if engineType == .pinnedTabs {
                try container.encode(pinnedTabURLs, forKey: .pinnedTabURLs)
            }
            try container.encode(focus_selector, forKey: .focus_selector)
            if !actionScripts.isEmpty {
                try container.encode(actionScripts, forKey: .actionScripts)
            }
            if !routingRules.isEmpty {
                try container.encode(routingRules, forKey: .routingRules)
            }
            if let customCSS, !customCSS.isEmpty {
                try container.encode(customCSS, forKey: .customCSS)
            }
            if let iconBase64 {
                try container.encode(iconBase64, forKey: .iconBase64)
            }
            if let iconManuallyUnset {
                try container.encode(iconManuallyUnset, forKey: .iconManuallyUnset)
            }
            try container.encode(preservePrompt, forKey: .preservePrompt)
            try container.encode(restoreTerminalStateAfterRelaunch, forKey: .restoreTerminalStateAfterRelaunch)
            try container.encode(sandboxInbound, forKey: .sandboxInbound)
            try container.encode(sandboxOutbound, forKey: .sandboxOutbound)
            if !sandboxFileAccess.isEmpty {
                try container.encode(sandboxFileAccess, forKey: .sandboxFileAccess)
            }
            if !templateActionScriptSync.isEmpty {
                try container.encode(templateActionScriptSync, forKey: .templateActionScriptSync)
            }
            if templatePromptInputSelectorSync {
                try container.encode(templatePromptInputSelectorSync, forKey: .templatePromptInputSelectorSync)
            }
            if templateCustomCSSSync {
                try container.encode(templateCustomCSSSync, forKey: .templateCustomCSSSync)
            }
            try container.encode(lockOnSwitchAway, forKey: .lockOnSwitchAway)
            try container.encode(lockAfterInactivity, forKey: .lockAfterInactivity)
            try container.encode(autoLockInactivityTimeout, forKey: .autoLockInactivityTimeout)
            // With the rest of an engine's metadata: for a secure engine the
            // claimed domains live inside the encrypted bundle, so while the
            // volume is locked neither settings.json nor the router can see
            // them — only the engine's name stays outside.
            if externalLinkHandler.isConfigured {
                try container.encode(externalLinkHandler, forKey: .externalLinkHandler)
            }
        }

        try container.encode(isEncrypted, forKey: .isEncrypted)
        if isEncrypted {
            try container.encode(hasMigratedMetadata, forKey: .hasMigratedMetadata)
        }
        if originatedFromSecureStorage {
            try container.encode(originatedFromSecureStorage, forKey: .originatedFromSecureStorage)
        }
    }
}

extension Service: Equatable {}

// MARK: - Engine type

extension Service {
    var isPinnedTabs: Bool { engineType == .pinnedTabs }

    static let pinnedTabSlotCount = 10

    static func normalizedPinnedTabURLs(_ urls: [String]) -> [String] {
        var result = Array(urls.prefix(pinnedTabSlotCount))
        while result.count < pinnedTabSlotCount {
            result.append("")
        }
        return result
    }

    static func makePinnedTabURLs(seedURL: String) -> [String] {
        var result = Array(repeating: "", count: pinnedTabSlotCount)
        result[0] = seedURL
        return result
    }

    func pinnedURL(for sessionIndex: Int) -> String? {
        guard isPinnedTabs,
              pinnedTabURLs.indices.contains(sessionIndex) else { return nil }
        let trimmed = pinnedTabURLs[sessionIndex].trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// The address a session opens at: its slot's pinned address for a
    /// pinned-tab engine, the engine's address otherwise.
    func sessionAddress(for sessionIndex: Int) -> String? {
        isPinnedTabs ? pinnedURL(for: sessionIndex) : url
    }

    /// Session slots shown in the session selector. Single-URL engines show
    /// every slot; pinned-tab engines show only slots with a URL defined.
    /// The single gate for selector filtering on every platform.
    var visibleSessionIndices: [Int] {
        guard isPinnedTabs else { return Array(SessionSlots.range) }
        return SessionSlots.range.filter { pinnedURL(for: $0) != nil }
    }

    /// Whether the engine carries no metadata that would be lost by
    /// overwriting its secure bundle with this value.
    var hasEmptyMetadata: Bool {
        let hasPinnedURLs = pinnedTabURLs.contains(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
        return url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !hasPinnedURLs
            && focus_selector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && actionScripts.isEmpty
            && routingRules.isEmpty
            && !externalLinkHandler.isConfigured
    }

    mutating func convertToPinnedTabs() {
        engineType = .pinnedTabs
        pinnedTabURLs = Service.makePinnedTabURLs(seedURL: url)
    }

    mutating func convertToSingleURL() {
        let first = pinnedTabURLs.first(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) ?? ""
        url = first
        engineType = .singleURL
        pinnedTabURLs = []
    }
}

// MARK: - Custom action

struct CustomAction: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var shortcut: HotkeyConfiguration?

    enum CodingKeys: String, CodingKey {
        case id, name
        case shortcut
    }

    init(id: UUID = UUID(), name: String, shortcut: HotkeyConfiguration? = nil) {
        self.id = id
        self.name = name
        self.shortcut = shortcut
    }
}

extension CustomAction {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        shortcut = try container.decodeIfPresent(HotkeyConfiguration.self, forKey: .shortcut)
    }

    var displayShortcut: String {
        guard let shortcut else { return "Not assigned" }
        return ShortcutFormatter.string(for: shortcut)
    }
}

// MARK: - Tabs and prompt history

nonisolated struct TabIdentifier: Equatable, Codable, Hashable {
    let serviceID: UUID
    let sessionIndex: Int
}

/// A persisted popup window: its owning session, current URL, frame,
/// whether it was minimized when saved, the owner-position of the popup
/// that opened it, and its own position in creation order (oldest first)
/// — the identity order the focus descriptor indexes into. The opener
/// link lets restores rebuild the saved opener tree instead of inventing
/// one.
nonisolated struct PersistedPopupState: Equatable, Codable, Sendable {
    var serviceID: UUID
    var sessionIndex: Int
    /// Normalized http(s) address: the popup's restore and dedup identity.
    var url: String
    var frameX: Double
    var frameY: Double
    var frameWidth: Double
    var frameHeight: Double
    /// Whether the popup was minimized — its toolbar strip — when this
    /// entry was saved, so a relaunch brings it back that way. Nil on
    /// saves that predate the field: an expanded popup, the only state
    /// those versions knew. Decodes as a present-or-absent key, so old
    /// data reads unchanged and re-encoding an old entry round-trips.
    var isMinimized: Bool? = nil
    /// Position among its owning session's saved popups (creation order)
    /// of the popup that opened this one; nil when it opened straight
    /// from its session or its opener did not persist. Owner-scoped, so
    /// the save's per-engine split of the snapshot array cannot shift it.
    /// Structure, not identity: equality ignores it.
    var openerOccurrence: Int? = nil
    /// A terminal window owns no page address: its entry persists the
    /// frame and owning session rather than a URL. Nil/false is a web popup.
    var isTerminal: Bool? = nil

    var owner: TabIdentifier {
        TabIdentifier(serviceID: serviceID, sessionIndex: sessionIndex)
    }

    /// Identity: owning session, address, and frame. The opener link is
    /// structure, so a snapshot without it still matches the saved entry
    /// it describes.
    static func == (lhs: PersistedPopupState, rhs: PersistedPopupState) -> Bool {
        lhs.serviceID == rhs.serviceID
            && lhs.sessionIndex == rhs.sessionIndex
            && lhs.url == rhs.url
            && lhs.isTerminal == rhs.isTerminal
            && lhs.frameX == rhs.frameX
            && lhs.frameY == rhs.frameY
            && lhs.frameWidth == rhs.frameWidth
            && lhs.frameHeight == rhs.frameHeight
    }

    /// Restore/merge identity: same owning session and URL regardless of
    /// frame, so a moved window does not duplicate across sources.
    func hasSameOwnerAndURL(as other: PersistedPopupState) -> Bool {
        serviceID == other.serviceID
            && sessionIndex == other.sessionIndex
            && url == other.url
            && isTerminal == other.isTerminal
    }
}

nonisolated struct TabInputState: Codable, Equatable {
    var text: String
    var isContentEditable: Bool
    var start: Int
    var end: Int
}

nonisolated struct PromptHistoryEntry: Codable, Equatable {
    var text: String
    var timestamp: Date
}

enum PromptHistoryPolicy {
    /// Builds a recordable history entry for a submitted prompt, or nil when the
    /// text is too short to keep. Stores the original (untrimmed) text.
    static func makeEntryIfEligible(submittedText: String) -> PromptHistoryEntry? {
        let trimmed = submittedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }
        return PromptHistoryEntry(text: submittedText, timestamp: Date())
    }
}

enum TabSurvivalPolicy: String, Codable, CaseIterable, Identifiable {
    case always = "Always Restore"
    case askOnExit = "Ask on Exit"
    case never = "Never Restore"

    var id: String { rawValue }
}

// MARK: - Auto lock

enum AutoLockPolicy: String, Codable, CaseIterable, Identifiable {
    case onAppQuit = "On App Quit"
    case onSwitchAway = "On Switch Away"
    case afterInactivity = "After Inactivity"

    var id: String { rawValue }
}
