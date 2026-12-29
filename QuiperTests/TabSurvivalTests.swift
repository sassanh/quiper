import Testing
import Foundation
import AppKit
@testable import Quiper

@Suite(.serialized)
@MainActor
struct TabSurvivalTests {

    init() {
        Settings.shared.wipeAllData()
        _ = Settings.shared.loadSettings()
    }

    @Test func tabSurvivalPolicy_AllCases() {
        #expect(TabSurvivalPolicy.allCases.count == 3)
        #expect(TabSurvivalPolicy.always.rawValue == "Always Restore")
        #expect(TabSurvivalPolicy.askOnExit.rawValue == "Ask on Exit")
        #expect(TabSurvivalPolicy.never.rawValue == "Never Restore")
    }

    @Test func tabSurvivalPolicy_Codable() throws {
        for policy in TabSurvivalPolicy.allCases {
            let data = try JSONEncoder().encode(policy)
            let decoded = try JSONDecoder().decode(TabSurvivalPolicy.self, from: data)
            #expect(decoded == policy)
        }
    }

    @Test func persistedTabState_Codable() throws {
        let serviceID = UUID()
        var state = PersistedTabState()
        state.activeServiceID = serviceID
        state.activeIndicesByID = [serviceID: 2]
        state.openTabs = [serviceID: [0: "https://gemini.google.com/app", 2: "https://gemini.google.com/chat"]]
        state.tabTitles = [serviceID: [0: "Gemini", 2: "Restored chat"]]

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(PersistedTabState.self, from: data)

        #expect(decoded.activeServiceID == serviceID)
        #expect(decoded.activeIndicesByID[serviceID] == 2)
        #expect(decoded.openTabs[serviceID]?[0] == "https://gemini.google.com/app")
        #expect(decoded.openTabs[serviceID]?[2] == "https://gemini.google.com/chat")
        #expect(decoded.tabTitles[serviceID]?[0] == "Gemini")
        #expect(decoded.tabTitles[serviceID]?[2] == "Restored chat")
    }

    @Test func persistedPopupState_TerminalIdentityRoundTripsWithoutURL() throws {
        let serviceID = UUID()
        let terminal = PersistedPopupState(
            serviceID: serviceID, sessionIndex: 2,
            url: "",
            frameX: 10, frameY: 20, frameWidth: 500, frameHeight: 400,
            isMinimized: true, isTerminal: true
        )
        let page = PersistedPopupState(
            serviceID: serviceID, sessionIndex: 2,
            url: "",
            frameX: 10, frameY: 20, frameWidth: 500, frameHeight: 400
        )
        #expect(terminal != page)
        #expect(!terminal.hasSameOwnerAndURL(as: page))
        #expect(!page.hasSameOwnerAndURL(as: terminal))

        let data = try JSONEncoder().encode(terminal)
        let decoded = try JSONDecoder().decode(PersistedPopupState.self, from: data)
        #expect(decoded == terminal)
        #expect(decoded.isMinimized == true)
        #expect(decoded.isTerminal == true)

        let pageData = try JSONEncoder().encode(page)
        let pageObject = try JSONSerialization.jsonObject(with: pageData) as? [String: Any]
        #expect(pageObject?["isTerminal"] == nil)

        let legacy = try #require(
            """
            {"serviceID":"\(serviceID.uuidString)","sessionIndex":2,"url":"https://example.com","frameX":10,"frameY":20,"frameWidth":500,"frameHeight":400}
            """.data(using: .utf8)
        )
        #expect(try JSONDecoder().decode(PersistedPopupState.self, from: legacy).isTerminal == nil)

        var state = PersistedTabState()
        state.openTabs = [serviceID: [2: "https://gemini.google.com/chat"]]
        state.popups = [terminal]
        let stateData = try JSONEncoder().encode(state)
        let decodedState = try JSONDecoder().decode(PersistedTabState.self, from: stateData)
        #expect(decodedState.popups == [terminal])

        // The settings file's own decode path must carry terminal popups too.
        struct Wrapper: Decodable {
            let state: PersistedTabState
            init(from decoder: Decoder) throws {
                state = try MainActor.assumeIsolated {
                    try PersistedTabState.decode(from: decoder, services: []).state
                }
            }
        }
        let viaSettings = try JSONDecoder().decode(Wrapper.self, from: stateData).state
        #expect(viaSettings.popups == [terminal])

        let secure = SecureTabState(
            activeIndex: 2,
            openTabs: [2: "https://secure.example/chat"],
            tabTitles: nil, tabInputs: nil,
            tabPromptHistories: nil, tabPromptHistoryEnabledOverrides: nil,
            popups: [terminal]
        )
        let secureData = try JSONEncoder().encode(secure)
        let secureDecoded = try JSONDecoder().decode(SecureTabState.self, from: secureData)
        #expect(secureDecoded.popups == [terminal])
    }

    @Test func persistedTabState_Codable_WithInputs() throws {
        let serviceID = UUID()
        let inputState = TabInputState(text: "Hello World", isContentEditable: true, start: 5, end: 11)
        var state = PersistedTabState()
        state.activeServiceID = serviceID
        state.activeIndicesByID = [serviceID: 2]
        state.openTabs = [serviceID: [2: "https://gemini.google.com/chat"]]
        state.tabInputs = [serviceID: [2: inputState]]

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(PersistedTabState.self, from: data)

        #expect(decoded.activeServiceID == serviceID)
        #expect(decoded.activeIndicesByID[serviceID] == 2)
        #expect(decoded.openTabs[serviceID]?[2] == "https://gemini.google.com/chat")
        #expect(decoded.tabInputs[serviceID]?[2] == inputState)
    }

    @Test func persistedSettings_LegacyServiceIdentifiersMigrateLosslessly() throws {
        let serviceID = try #require(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        let jsonStr = """
        {
            "services": [{
                "id": "\(serviceID.uuidString)",
                "name": "Gemini",
                "url": "https://gemini.google.com",
                "focus_selector": "textarea"
            }],
            "serviceZoomLevels": {
                "https://gemini.google.com": 1.25
            },
            "persistedTabState": {
                "activeServiceURL": "https://gemini.google.com",
                "activeIndicesByURL": {"https://gemini.google.com": 2},
                "openTabs": {
                    "https://gemini.google.com": {
                        "2": "https://gemini.google.com/chat"
                    }
                },
                "tabTitles": {
                    "https://gemini.google.com": {
                        "2": "Restored chat"
                    }
                },
                "tabInputs": {
                    "https://gemini.google.com": {
                        "2": {
                            "text": "Draft",
                            "isContentEditable": false,
                            "start": 5,
                            "end": 5
                        }
                    }
                },
                "tabPromptHistoryEnabledOverrides": {
                    "https://gemini.google.com": {
                        "2": false
                    }
                },
                "tabHistory": [{
                    "serviceURL": "https://gemini.google.com",
                    "sessionIndex": 2
                }]
            }
        }
        """
        let legacyData = try #require(jsonStr.data(using: .utf8))
        let migrated = try JSONDecoder().decode(PersistedSettings.self, from: legacyData)
        let tabState = try #require(migrated.persistedTabState)

        #expect(migrated.didDecodeLegacyServiceIdentifiers)
        #expect(migrated.serviceZoomLevels?[serviceID] == 1.25)
        #expect(tabState.activeServiceID == serviceID)
        #expect(tabState.activeIndicesByID[serviceID] == 2)
        #expect(tabState.openTabs[serviceID]?[2] == "https://gemini.google.com/chat")
        #expect(tabState.tabTitles[serviceID]?[2] == "Restored chat")
        #expect(tabState.tabInputs[serviceID]?[2]?.text == "Draft")
        #expect(tabState.tabPromptHistoryEnabledOverrides[serviceID]?[2] == false)
        #expect(tabState.tabHistory == [TabIdentifier(serviceID: serviceID, sessionIndex: 2)])

        let migratedData = try JSONEncoder().encode(migrated)
        let migratedObject = try #require(
            JSONSerialization.jsonObject(with: migratedData) as? [String: Any]
        )
        let migratedTabState = try #require(
            migratedObject["persistedTabState"] as? [String: Any]
        )
        #expect(migratedTabState["activeServiceURL"] == nil)
        #expect(migratedTabState["activeIndicesByURL"] == nil)
        #expect(migratedTabState["activeServiceID"] as? String == serviceID.uuidString)
        #expect(migratedObject["serviceZoomLevels"] is [Any])

        let repeatedRead = try JSONDecoder().decode(PersistedSettings.self, from: migratedData)
        #expect(!repeatedRead.didDecodeLegacyServiceIdentifiers)
        #expect(repeatedRead.serviceZoomLevels?[serviceID] == 1.25)
        #expect(repeatedRead.persistedTabState?.activeServiceID == serviceID)
        #expect(repeatedRead.persistedTabState?.openTabs[serviceID]?[2] == "https://gemini.google.com/chat")
    }

    @Test func persistedSettings_MixedServiceIdentifiersPreferCurrentAndRequestRewrite() throws {
        let currentServiceID = try #require(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        let legacyServiceID = try #require(UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
        let jsonStr = """
        {
            "services": [
                {
                    "id": "\(currentServiceID.uuidString)",
                    "name": "Current",
                    "url": "https://current.example",
                    "focus_selector": "textarea"
                },
                {
                    "id": "\(legacyServiceID.uuidString)",
                    "name": "Legacy",
                    "url": "https://legacy.example",
                    "focus_selector": "textarea"
                }
            ],
            "persistedTabState": {
                "activeServiceID": "\(currentServiceID.uuidString)",
                "activeServiceURL": "https://legacy.example"
            }
        }
        """
        let mixedData = try #require(jsonStr.data(using: .utf8))
        let decoded = try JSONDecoder().decode(PersistedSettings.self, from: mixedData)

        #expect(decoded.persistedTabState?.activeServiceID == currentServiceID)
        #expect(decoded.didDecodeLegacyServiceIdentifiers)

        let migratedData = try JSONEncoder().encode(decoded)
        let migratedObject = try #require(
            JSONSerialization.jsonObject(with: migratedData) as? [String: Any]
        )
        let migratedTabState = try #require(
            migratedObject["persistedTabState"] as? [String: Any]
        )
        #expect(migratedTabState["activeServiceURL"] == nil)
    }

    @Test func secureTabState_TitlePersistenceAndBackwardCompatibility() throws {
        let state = SecureTabState(
            activeIndex: 2,
            openTabs: [2: "https://secure.example/chat"],
            tabTitles: [2: "Secure chat"],
            tabInputs: nil,
            tabPromptHistories: nil,
            tabPromptHistoryEnabledOverrides: nil
        )
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(SecureTabState.self, from: data)

        #expect(decoded.tabTitles?[2] == "Secure chat")

        let legacyData = try #require(
            """
            {
                "activeIndex": 2,
                "openTabs": {"2": "https://secure.example/chat"}
            }
            """.data(using: .utf8)
        )
        let legacyState = try JSONDecoder().decode(SecureTabState.self, from: legacyData)

        #expect(legacyState.tabTitles == nil)
    }

    @Test func persistedTabState_Codable_WithPromptHistories() throws {
        let serviceID = UUID()
        let entry1 = PromptHistoryEntry(text: "Prompt 1", timestamp: Date(timeIntervalSince1970: 1000))
        let entry2 = PromptHistoryEntry(text: "Prompt 2", timestamp: Date(timeIntervalSince1970: 2000))
        var state = PersistedTabState()
        state.activeServiceID = serviceID
        state.openTabs = [serviceID: [2: "https://gemini.google.com/chat"]]
        state.tabPromptHistories = [serviceID: [2: [entry1, entry2]]]
        state.tabPromptHistoryEnabledOverrides = [serviceID: [2: false]]

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(PersistedTabState.self, from: data)

        #expect(decoded.tabPromptHistories[serviceID]?[2]?.count == 2)
        #expect(decoded.tabPromptHistories[serviceID]?[2]?[0].text == "Prompt 1")
        #expect(decoded.tabPromptHistories[serviceID]?[2]?[1].text == "Prompt 2")
        #expect(decoded.tabPromptHistoryEnabledOverrides[serviceID]?[2] == false)
    }

    @Test func promptHistoryLimit_DefaultPersistenceAndClamping() throws {
        let settings = Settings.shared
        _ = settings.loadSettings()
        #expect(settings.promptHistoryLimit == Settings.defaultPromptHistoryLimit)

        settings.promptHistoryLimit = 24
        let persisted = settings.makePersistedSettings()
        let data = try JSONEncoder().encode(persisted)
        let decoded = try JSONDecoder().decode(PersistedSettings.self, from: data)
        #expect(decoded.promptHistoryLimit == 24)

        settings.promptHistoryLimit = 99
        #expect(settings.promptHistoryLimit == Settings.promptHistoryLimitRange.upperBound)

        settings.promptHistoryLimit = 0
        #expect(settings.promptHistoryLimit == Settings.promptHistoryLimitRange.lowerBound)
    }

    @Test func ghosttyConfigSync_DefaultPersistenceAndFiles() throws {
        let settings = Settings.shared
        _ = settings.loadSettings()
        settings.ghosttyConfigSync = Settings.defaultGhosttyConfigSync
        GhosttyConfigStorage.deleteConfig()
        #expect(settings.ghosttyConfigSync == Settings.defaultGhosttyConfigSync)
        #expect(settings.ghosttyConfig() == GhosttyConfigStorage.defaultConfig)

        settings.setGhosttyConfigSync(false)
        #expect(!settings.ghosttyConfigSync)
        #expect(FileManager.default.fileExists(atPath: GhosttyConfigStorage.configURL.path))
        #expect(GhosttyConfigStorage.loadConfig() == GhosttyConfigStorage.defaultConfig)

        settings.saveGhosttyConfig("font-size = 15\n")
        #expect(GhosttyConfigStorage.loadConfig() == "font-size = 15\n")
        var payload = settings.makePersistedSettings()
        #expect(payload.ghosttyConfigSync == false)
        let decoded = try JSONDecoder().decode(
            PersistedSettings.self,
            from: JSONEncoder().encode(payload)
        )
        #expect(decoded.ghosttyConfigSync == false)

        settings.setGhosttyConfigSync(true)
        #expect(!FileManager.default.fileExists(atPath: GhosttyConfigStorage.configURL.path))

        payload.ghosttyConfigSync = nil
        settings.applyPersistedSettings(payload)
        #expect(settings.ghosttyConfigSync == Settings.defaultGhosttyConfigSync)

        settings.setGhosttyConfigSync(false)
        settings.setGhosttyConfigSync(true)
    }

    @Test func settings_TabSurvivalPolicyPersistence() throws {
        let settings = Settings.shared
        _ = settings.loadSettings() // Ensure settings are loaded/initialized first
        let originalPolicy = settings.tabSurvivalPolicy
        let originalState = settings.persistedTabState

        defer {
            settings.tabSurvivalPolicy = originalPolicy
            settings.persistedTabState = originalState
            settings.saveSettings()
        }

        // Change settings
        settings.tabSurvivalPolicy = .askOnExit
        let serviceID = try #require(settings.services.first?.id)
        var state = PersistedTabState()
        state.activeServiceID = serviceID
        state.activeIndicesByID = [serviceID: 5]
        state.openTabs = [serviceID: [5: "https://custom.engine/sub"]]
        settings.persistedTabState = state

        settings.saveSettings()

        // Re-read from disk (simulate app restart)
        // Make a fresh settings instance by calling reset then re-applying from disk load
        settings.reset()
        #expect(settings.tabSurvivalPolicy == .always)
        #expect(settings.persistedTabState == nil)

        // Trigger load Settings
        let persisted = settings.loadSettings()
        #expect(!persisted.isEmpty) // Should have default engines

        // Verify values are reloaded
        #expect(settings.tabSurvivalPolicy == .askOnExit)
        #expect(settings.persistedTabState?.activeServiceID == serviceID)
        #expect(settings.persistedTabState?.activeIndicesByID[serviceID] == 5)
        #expect(settings.persistedTabState?.openTabs[serviceID]?[5] == "https://custom.engine/sub")
    }

    @Test func settings_DiscardSavedTabs() throws {
        let settings = Settings.shared
        let originalState = settings.persistedTabState

        defer {
            settings.persistedTabState = originalState
            settings.saveSettings()
        }

        var state = PersistedTabState()
        state.activeServiceID = UUID()
        settings.persistedTabState = state
        settings.saveSettings()

        #expect(settings.persistedTabState != nil)

        settings.discardSavedTabs()

        #expect(settings.persistedTabState == nil)

        // Check it was saved to disk as nil
        settings.reset()
        _ = settings.loadSettings()
        #expect(settings.persistedTabState == nil)
    }

    @Test func persistedTabState_Codable_WithPopups() throws {
        let serviceID = UUID()
        let first = PersistedPopupState(
            serviceID: serviceID, sessionIndex: 1,
            url: "https://example.com/a",
            frameX: 100, frameY: 200, frameWidth: 600, frameHeight: 700
        )
        let second = PersistedPopupState(
            serviceID: serviceID, sessionIndex: 1,
            url: "https://example.com/b",
            frameX: 120, frameY: 220, frameWidth: 600, frameHeight: 700
        )
        var state = PersistedTabState()
        state.openTabs = [serviceID: [1: "https://gemini.google.com/chat"]]
        state.popups = [first, second]

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(PersistedTabState.self, from: data)

        // Order survives the round trip: the array stays the creation
        // order that restores index their opener edges and the focus
        // descriptor against.
        #expect(decoded.popups == [first, second])
        #expect(decoded.popups?.first?.owner == TabIdentifier(serviceID: serviceID, sessionIndex: 1))
    }

    @Test func persistedTabState_LegacyDataDecodesWithoutPopups() throws {
        // UUID-keyed dictionaries encode as arrays (see settings.json),
        // never objects: legacy data predates popups but keeps that shape.
        let json = """
        {"openTabs": [], "tabTitles": []}
        """.data(using: .utf8) ?? Data()
        let decoded = try JSONDecoder().decode(PersistedTabState.self, from: json)

        #expect(decoded.popups == nil)
        #expect(decoded.openTabs.isEmpty)
    }

    @Test func persistedTabState_CorruptPopupsFallsBackToNil() throws {
        struct Wrapper: Decodable {
            let state: PersistedTabState
            init(from decoder: Decoder) throws {
                // The app decodes tab state on the main actor (see
                // PersistedSettings decoding), so assume it here too.
                state = try MainActor.assumeIsolated {
                    try PersistedTabState.decode(from: decoder, services: []).state
                }
            }
        }
        let json = """
        {"openTabs": [], "popups": "oops"}
        """.data(using: .utf8) ?? Data()
        let decoded = try JSONDecoder().decode(Wrapper.self, from: json)

        #expect(decoded.state.popups == nil)
        #expect(decoded.state.openTabs.isEmpty)

        // The direct Decodable entry point is equally lenient.
        let direct = try JSONDecoder().decode(PersistedTabState.self, from: json)
        #expect(direct.popups == nil)
        #expect(direct.openTabs.isEmpty)
    }

    @Test func persistedTabState_Codable_WithKeyWindow() throws {
        let serviceID = UUID()
        let owner = TabIdentifier(serviceID: serviceID, sessionIndex: 3)
        var state = PersistedTabState()
        state.activeServiceID = serviceID
        state.openTabs = [serviceID: [3: "https://gemini.google.com/chat"]]
        state.keyWindow = .popup(owner: owner, occurrence: 2)

        let data = try JSONEncoder().encode(state)
        let direct = try JSONDecoder().decode(PersistedTabState.self, from: data)
        #expect(direct.keyWindow == .popup(owner: owner, occurrence: 2))

        // The settings file's own decode path must carry it too: that is
        // the path a real relaunch reads.
        struct Wrapper: Decodable {
            let state: PersistedTabState
            init(from decoder: Decoder) throws {
                state = try MainActor.assumeIsolated {
                    try PersistedTabState.decode(from: decoder, services: []).state
                }
            }
        }
        let viaSettingsPath = try JSONDecoder().decode(Wrapper.self, from: data).state
        #expect(viaSettingsPath.keyWindow == .popup(owner: owner, occurrence: 2))

        var overlayState = PersistedTabState()
        overlayState.keyWindow = .overlay
        let overlayData = try JSONEncoder().encode(overlayState)
        let overlayDecoded = try JSONDecoder().decode(PersistedTabState.self, from: overlayData)
        #expect(overlayDecoded.keyWindow == .overlay)
    }

    @Test func persistedTabState_WithoutKeyWindowEncodesNoRecord() throws {
        // Absent stays absent in both directions: a save with no focus
        // record writes no field, and a file from before the field decodes
        // as no record.
        let data = try JSONEncoder().encode(PersistedTabState())
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["keyWindow"] == nil)

        let preFieldJSON = """
        {"openTabs": [], "tabTitles": []}
        """.data(using: .utf8) ?? Data()
        let decoded = try JSONDecoder().decode(PersistedTabState.self, from: preFieldJSON)
        #expect(decoded.keyWindow == nil)
    }

    @Test func persistedTabState_CorruptKeyWindowFallsBackToNil() throws {
        struct Wrapper: Decodable {
            let state: PersistedTabState
            init(from decoder: Decoder) throws {
                state = try MainActor.assumeIsolated {
                    try PersistedTabState.decode(from: decoder, services: []).state
                }
            }
        }
        let json = """
        {"openTabs": [], "keyWindow": 7}
        """.data(using: .utf8) ?? Data()
        let decoded = try JSONDecoder().decode(Wrapper.self, from: json)

        #expect(decoded.state.keyWindow == nil)
        #expect(decoded.state.openTabs.isEmpty)

        // The direct Decodable entry point is equally lenient.
        let direct = try JSONDecoder().decode(PersistedTabState.self, from: json)
        #expect(direct.keyWindow == nil)
        #expect(direct.openTabs.isEmpty)
    }

    @Test func secureTabState_Codable_WithPopups() throws {
        let serviceID = UUID()
        let popup = PersistedPopupState(
            serviceID: serviceID, sessionIndex: 0,
            url: "https://example.com/secure",
            frameX: 50, frameY: 60, frameWidth: 500, frameHeight: 600
        )
        let state = SecureTabState(
            activeIndex: 0,
            openTabs: [0: "https://gemini.google.com/chat"],
            tabTitles: nil, tabInputs: nil,
            tabPromptHistories: nil, tabPromptHistoryEnabledOverrides: nil,
            popups: [popup]
        )

        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(SecureTabState.self, from: data)

        #expect(decoded.popups == [popup])
    }

    @Test func secureTabState_LegacyDataDecodesWithoutPopups() throws {
        let json = """
        {"activeIndex": 0, "openTabs": {"0": "https://gemini.google.com/chat"}}
        """.data(using: .utf8) ?? Data()
        let decoded = try JSONDecoder().decode(SecureTabState.self, from: json)

        #expect(decoded.popups == nil)
        #expect(decoded.openTabs[0] == "https://gemini.google.com/chat")
    }

    @Test func secureTabState_CorruptPopupsFallsBackToNil() throws {
        let json = """
        {"activeIndex": 0, "openTabs": {"0": "https://gemini.google.com/chat"}, "popups": "oops"}
        """.data(using: .utf8) ?? Data()
        let decoded = try JSONDecoder().decode(SecureTabState.self, from: json)

        #expect(decoded.popups == nil)
        #expect(decoded.openTabs[0] == "https://gemini.google.com/chat")
    }

    @Test func saveTabsState_PersistsTerminalPopupForLiveOwnerAndSkipsOrphan() throws {
        let originalServices = Settings.shared.services
        let originalPolicy = Settings.shared.tabSurvivalPolicy
        Settings.shared.tabSurvivalPolicy = .always
        Settings.shared.autoCreateSessionOnEmptyEngineActivation = false
        let service = Service(name: "Alpha", url: "https://alpha.test", focus_selector: "body")
        Settings.shared.services = [service]
        var popupCleanup: (() -> Void)?
        defer {
            popupCleanup?()
            Settings.shared.services = originalServices
            Settings.shared.tabSurvivalPolicy = originalPolicy
            Settings.shared.autoCreateSessionOnEmptyEngineActivation = true
            Settings.shared.persistedTabState = nil
        }
        let controller = MainWindowController(services: [service])
        controller.switchSession(to: 0)
        let manager = try #require(controller.webViewManager)
        let service0 = try #require(controller.services.first)
        let parentWindow = try #require(controller.window)
        #expect(controller.isLiveSession(for: service0, sessionIndex: 0))
        let tab = TabIdentifier(serviceID: service0.id, sessionIndex: 0)
        let popup = manager.makeTerminalPopupWindow(parentWindow: parentWindow, restoredFrame: nil)
        manager.registerTerminalPopupWindow(
            popup,
            owner: tab,
            terminalView: EngineTerminalView(tabIdentifier: tab),
            title: "Terminal",
            startHidden: true
        )
        let orphanTab = TabIdentifier(serviceID: service0.id, sessionIndex: 5)
        let orphanPopup = manager.makeTerminalPopupWindow(parentWindow: parentWindow, restoredFrame: nil)
        manager.registerTerminalPopupWindow(
            orphanPopup,
            owner: orphanTab,
            terminalView: EngineTerminalView(tabIdentifier: orphanTab),
            title: "Terminal",
            startHidden: true
        )
        popupCleanup = {
            orphanPopup.close()
            popup.close()
            manager.removeWebView(for: service0, sessionIndex: 0)
            controller.window?.orderOut(nil)
        }

        let snapshot = manager.getPopupSnapshotState()
        #expect(snapshot.count == 1)
        let entry = try #require(snapshot.first)
        #expect(entry.owner == tab)
        #expect(entry.url.isEmpty)
        #expect(entry.isTerminal == true)
        #expect(entry.isMinimized == false)
        #expect(entry.frameWidth == Double(popup.frame.width))
        #expect(entry.frameHeight == Double(popup.frame.height))

        controller.saveTabsState()
        let saved = try #require(Settings.shared.persistedTabState)
        #expect(saved.popups == [entry])
        #expect(saved.openTabs[service0.id]?[0] != nil)
        #expect(saved.openTabs[service0.id]?[5] == nil)
        #expect(!controller.isLiveSession(for: service0, sessionIndex: 5))

        // Minimized state persists the strip flag plus the expanded frame to
        // restore, never the toolbar-only height.
        let expandedFrame = popup.frame
        popup.setCollapsed(true, animated: false)
        let collapsedSnapshot = try #require(manager.getPopupSnapshotState().first)
        #expect(collapsedSnapshot.isMinimized == true)
        #expect(collapsedSnapshot.isTerminal == true)
        #expect(collapsedSnapshot.frameWidth == Double(expandedFrame.width))
        #expect(collapsedSnapshot.frameHeight == Double(expandedFrame.height))
        popup.setCollapsed(false, animated: false)
    }

    @Test func saveTabsState_DoesNotCreateEmptySessionForOrphanTerminalPopup() throws {
        let originalServices = Settings.shared.services
        let originalPolicy = Settings.shared.tabSurvivalPolicy
        Settings.shared.tabSurvivalPolicy = .always
        Settings.shared.autoCreateSessionOnEmptyEngineActivation = false
        let service = Service(name: "Alpha", url: "https://alpha.test", focus_selector: "body")
        Settings.shared.services = [service]
        var popupCleanup: (() -> Void)?
        defer {
            popupCleanup?()
            Settings.shared.services = originalServices
            Settings.shared.tabSurvivalPolicy = originalPolicy
            Settings.shared.autoCreateSessionOnEmptyEngineActivation = true
            Settings.shared.persistedTabState = nil
        }
        let controller = MainWindowController(services: [service])
        controller.showEmptyState()
        #expect(controller.isEmptyStateActive)
        let manager = try #require(controller.webViewManager)
        let parentWindow = try #require(controller.window)
        let orphanTab = TabIdentifier(serviceID: service.id, sessionIndex: 2)
        let popup = manager.makeTerminalPopupWindow(parentWindow: parentWindow, restoredFrame: nil)
        manager.registerTerminalPopupWindow(
            popup,
            owner: orphanTab,
            terminalView: EngineTerminalView(tabIdentifier: orphanTab),
            title: "Terminal",
            startHidden: true
        )
        popupCleanup = {
            popup.close()
            controller.window?.orderOut(nil)
        }

        controller.saveTabsState()

        let saved = try #require(Settings.shared.persistedTabState)
        #expect(saved.openTabs[service.id]?.isEmpty ?? true)
        #expect(saved.popups == nil)
        #expect(controller.liveSessionIndices(for: service).isEmpty)
        #expect(manager.terminalPopupWindow(for: orphanTab) != nil)
    }

    @Test func persistSnapshots_KeepsExistingSnapshotWhenSurfaceIsGone() throws {
        let service = Service(
            name: "Terminal Engine",
            url: "https://terminal.test",
            focus_selector: "body",
            restoreTerminalStateAfterRelaunch: true
        )
        let engineDirectory = EncryptedVolumeManager.shared.getMountPointURL(for: service.id)
        let snapshotDirectory = engineDirectory.appendingPathComponent("terminal-snapshots", isDirectory: true)
        let snapshotURL = snapshotDirectory.appendingPathComponent("0.snapshot")
        defer { try? FileManager.default.removeItem(at: engineDirectory) }
        try FileManager.default.createDirectory(at: snapshotDirectory, withIntermediateDirectories: true)
        let payload = Data("existing scrollback".utf8)
        try payload.write(to: snapshotURL)
        let tab = TabIdentifier(serviceID: service.id, sessionIndex: 0)

        // A save with no live surface (lock/teardown) must not prune the file.
        EngineTerminalManager.shared.persistSnapshots(
            for: [service],
            openTerminalTabs: [tab]
        )
        #expect(try Data(contentsOf: snapshotURL) == payload)
        EngineTerminalManager.shared.persistSnapshots(
            for: [service],
            openTerminalTabs: []
        )
        #expect(try Data(contentsOf: snapshotURL) == payload)

        // Disabling restore is the intentional prune.
        var disabled = service
        disabled.restoreTerminalStateAfterRelaunch = false
        EngineTerminalManager.shared.persistSnapshots(
            for: [disabled],
            openTerminalTabs: [tab]
        )
        #expect(!FileManager.default.fileExists(atPath: snapshotDirectory.path))
    }

    @Test func deleteSnapshots_RemovesEngineFilesWithoutSettingsEntry() throws {
        let serviceID = UUID()
        let engineDirectory = EncryptedVolumeManager.shared.getMountPointURL(for: serviceID)
        let snapshotDirectory = engineDirectory.appendingPathComponent("terminal-snapshots", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: engineDirectory) }
        try FileManager.default.createDirectory(at: snapshotDirectory, withIntermediateDirectories: true)
        try Data("snapshot".utf8).write(to: snapshotDirectory.appendingPathComponent("0.snapshot"))

        EngineTerminalManager.shared.deleteSnapshots(for: serviceID)

        #expect(!FileManager.default.fileExists(atPath: snapshotDirectory.path))
    }

    @Test func saveTabsState_PreservesSecureTabStateDuringLockTeardown() throws {
        let settings = Settings.shared
        let originalServices = settings.services
        let originalPolicy = settings.tabSurvivalPolicy
        let originalState = settings.persistedTabState
        let originalAutoCreate = settings.autoCreateSessionOnEmptyEngineActivation
        let service = Service(
            name: "Secure",
            url: "https://secure.test",
            focus_selector: "body",
            isEncrypted: true
        )
        let engineDirectory = EncryptedVolumeManager.shared.getMountPointURL(for: service.id)
        let secureStateURL = EncryptedVolumeManager.shared.tabStateURL(for: service.id)
        let createdEngineDirectory = !FileManager.default.fileExists(atPath: engineDirectory.path)
        defer {
            settings.services = originalServices
            settings.tabSurvivalPolicy = originalPolicy
            settings.persistedTabState = originalState
            settings.autoCreateSessionOnEmptyEngineActivation = originalAutoCreate
            EncryptedVolumeManager.shared.markLocked(service.id)
            try? FileManager.default.removeItem(at: secureStateURL)
            if createdEngineDirectory {
                try? FileManager.default.removeItem(at: engineDirectory)
            }
        }
        try FileManager.default.createDirectory(at: engineDirectory, withIntermediateDirectories: true)
        let secureState = SecureTabState(
            activeIndex: 1,
            openTabs: [1: "https://secure.test/saved"],
            tabTitles: nil,
            tabInputs: nil,
            tabPromptHistories: nil,
            tabPromptHistoryEnabledOverrides: nil,
            popups: nil
        )
        SecureTabStateStore.save(secureState, to: secureStateURL)
        EncryptedVolumeManager.shared.markUnlocked(service.id)
        settings.tabSurvivalPolicy = .always
        settings.autoCreateSessionOnEmptyEngineActivation = false
        settings.persistedTabState = nil
        settings.services = [service]

        let controller = MainWindowController(services: [service])
        defer { controller.window?.orderOut(nil) }
        controller.showEmptyState()
        #expect(controller.webViewManager?.getWebView(for: service, sessionIndex: 0) == nil)

        controller.enginesPendingLock.insert(service.id)
        controller.saveTabsState()
        #expect(SecureTabStateStore.load(from: secureStateURL)?.openTabs[1] == "https://secure.test/saved")

        controller.enginesPendingLock.remove(service.id)
        controller.saveTabsState()
        #expect(SecureTabStateStore.load(from: secureStateURL) == nil)
    }

    @Test func restorePopups_SkipsTerminalEntriesWithoutLiveOwningSession() {
        let service = Service(name: "Alpha", url: "https://alpha.test", focus_selector: "body")
        // Skip is decided from this manager's live webviews. A keyable
        // window or Settings mutation is not part of that contract.
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let manager = WebViewManager(containerView: container)
        manager.updateServices([service])

        let terminalOwner = TabIdentifier(serviceID: service.id, sessionIndex: 3)
        let pageOwner = TabIdentifier(serviceID: service.id, sessionIndex: 4)
        let terminalEntry = PersistedPopupState(
            serviceID: service.id, sessionIndex: 3,
            url: "",
            frameX: 100, frameY: 100, frameWidth: 500, frameHeight: 400,
            isMinimized: false, isTerminal: true
        )
        let pageEntry = PersistedPopupState(
            serviceID: service.id, sessionIndex: 4,
            url: "https://example.com",
            frameX: 100, frameY: 100, frameWidth: 500, frameHeight: 400
        )

        manager.restorePopups([terminalEntry, pageEntry])

        #expect(manager.terminalPopupWindow(for: terminalOwner) == nil)
        #expect(manager.popupWindows.isEmpty)
        #expect(manager.getWebView(for: service, sessionIndex: 3) == nil)
        #expect(manager.getWebView(for: service, sessionIndex: 4) == nil)
        #expect(manager.restoredPopupWindow(owner: terminalOwner, occurrence: 0) == nil)
        #expect(manager.restoredPopupWindow(owner: pageOwner, occurrence: 0) == nil)
        #expect(manager.getPopupSnapshotState().isEmpty)
    }
}
