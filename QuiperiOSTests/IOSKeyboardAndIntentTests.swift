import AppIntents
import Foundation
import SwiftUI
import Testing
import WebKit
@testable import QuiperiOS

@MainActor
@Suite(.serialized)
struct IOSKeyboardAndIntentTests {
    @Test func sharedShortcutDefaultsMatchBothPlatforms() {
        let defaults = AppShortcutBindings.defaults
        #expect(defaults.nextSession == configuration("\u{F703}", [.command, .shift]))
        #expect(defaults.previousSession == configuration("\u{F702}", [.command, .shift]))
        #expect(defaults.nextService == configuration("\u{F703}", [.command, .control]))
        #expect(defaults.previousService == configuration("\u{F702}", [.command, .control]))
        #expect(defaults.lockCurrentEngine == configuration("l", [.command, .option]))
        #expect(defaults.alternateNextSession == nil)
        #expect(defaults.alternateLockCurrentEngine == nil)
        #expect(defaults.sessionDigitsModifiers == ShortcutModifiers.command.rawValue)
        #expect(defaults.serviceDigitsPrimaryModifiers
            == ShortcutModifiers([.command, .control]).rawValue)

        let actions = DefaultActions.defaults
        #expect(actionShortcut(DefaultEngineDefinitions.newSessionActionID, in: actions)
            == configuration("n", .command))
        #expect(actionShortcut(DefaultEngineDefinitions.newTemporarySessionActionID, in: actions)
            == configuration("n", [.command, .shift]))
        #expect(actionShortcut(DefaultEngineDefinitions.shareActionID, in: actions)
            == configuration("s", [.command, .shift]))
        #expect(actionShortcut(DefaultEngineDefinitions.historyActionID, in: actions)
            == configuration("h", [.command, .shift]))
        #expect(actionShortcut(DefaultEngineDefinitions.openSettingsActionID, in: actions)
            == configuration(",", .command))
    }

    @Test func shortcutValidationRejectsUnsafeAndConflictingBindings() {
        let action = CustomAction(
            id: UUID(),
            name: "Custom",
            shortcut: configuration("1", .command)
        )
        let engine = makeService(name: "Engine")
        let bindings = AppShortcutBindings.defaults

        func validate(
            _ configuration: HotkeyConfiguration,
            replacing target: IOSShortcutTarget
        ) -> IOSShortcutValidationError? {
            IOSShortcutValidator.validate(
                configuration,
                replacing: target,
                appShortcuts: bindings,
                actions: [action],
                engines: [engine]
            )
        }

        #expect(validate(configuration("x", []), replacing: .engine(engine.id))
            == .modifierRequired)
        #expect(validate(configuration("h", .command), replacing: .engine(engine.id))
            == .systemReserved)
        #expect(validate(configuration("f", .command), replacing: .engine(engine.id))
            == .fixedCommand("Find in Page"))
        #expect(validate(configuration("l", [.command, .shift]), replacing: .engine(engine.id))
            == .fixedCommand("Open Location Bar"))
        // iPadOS sends Command-period for Escape; it stops a loading page.
        #expect(validate(configuration(".", .command), replacing: .engine(engine.id))
            == .fixedCommand("Stop Loading"))
        // Custom actions are consulted before session-digit groups, matching
        // macOS; keypad 1 is the same shortcut as top-row 1 in character space.
        #expect(validate(configuration("1", .command), replacing: .engine(engine.id))
            == .duplicate("Custom"))
        #expect(validate(
            HotkeyConfiguration(
                keyCode: 0x53,
                modifierFlags: ShortcutModifiers.command.rawValue
            ),
            replacing: .engine(engine.id)
        ) == .duplicate("Custom"))
        #expect(validate(
            HotkeyConfiguration(
                keyCode: 0x51,
                modifierFlags: ShortcutModifiers.command.rawValue
            ),
            replacing: .engine(engine.id)
        ) == .fixedCommand("Zoom In"))
        #expect(IOSShortcutValidator.validateDigitModifiers(
            .command,
            replacing: .engineDigits(.primary),
            appShortcuts: bindings,
            actions: [action],
            engines: [engine]
        ) != nil)
        #expect(validate(configuration("\u{F703}", []), replacing: .engine(engine.id))
            == .modifierRequired)
        #expect(validate(configuration("x", .shift), replacing: .engine(engine.id))
            == .modifierRequired)
        #expect(validate(configuration("\u{F704}", []), replacing: .engine(engine.id)) == nil)
        #expect(validate(configuration("k", [.control, .option]), replacing: .engine(engine.id))
            == .systemReserved)
        #expect(validate(configuration("4", [.command, .shift]), replacing: .engine(engine.id))
            == .systemReserved)
        #expect(validate(
            configuration("l", [.command, .option, .shift]),
            replacing: .action(action.id)
        ) == .duplicate("Lock All Protected Engines"))
        #expect(validate(
            configuration("k", [.command, .option, .shift]),
            replacing: .appShortcut(.lockCurrentEngine, .primary)
        ) == .requiresNoShift)
    }

    /// iPadOS drops a whole command menu when one of its commands claims a key
    /// the app menu owns, so those assignments must never reach registration.
    @Test func appMenuShortcutsAreReservedOnIPadOS() {
        let commaAction = CustomAction(
            id: UUID(),
            name: "Site Settings",
            shortcut: configuration(",", .command)
        )
        let hideOthersAction = CustomAction(
            id: UUID(),
            name: "Hide Others Action",
            shortcut: configuration("h", [.command, .option])
        )
        let resolution = IOSShortcutValidator.resolution(
            appShortcuts: AppShortcutBindings.defaults,
            actions: [commaAction, hideOthersAction],
            engines: []
        )

        for action in [commaAction, hideOthersAction] {
            #expect(!resolution.active.contains { $0.assignment.target == .action(action.id) })
            #expect(resolution.inactiveConflict(for: .action(action.id))?.kind == .systemReserved)
        }
    }

    @Test func keyboardConnectionIsReportedWithoutPersistingDetection() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let monitor = TestHardwareKeyboardMonitor(isConnected: false)
        let environment = fixture.makeEnvironment(monitor: monitor)

        #expect(!environment.isHardwareKeyboardConnected)

        monitor.setConnected(true)
        #expect(environment.isHardwareKeyboardConnected)

        monitor.setConnected(false)
        #expect(!environment.isHardwareKeyboardConnected)
    }

    @Test func initiallyConnectedKeyboardIsDetectedWithoutWaitingForNotification() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: true)
        )

        #expect(environment.isHardwareKeyboardConnected)
    }

    @Test func iosSavePreservesMacOnlyShortcutFieldsAndUnknownKeys() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        let action = CustomAction(id: UUID(), name: "Action")
        var object = try jsonObject(
            from: PersistedSettings(services: [service], customActions: [action])
        )
        object["services"] = [[
            "id": service.id.uuidString.lowercased(),
            "name": service.name,
            "url": service.url,
            "focus_selector": service.focus_selector,
            "activationShortcut": ["keyCode": 7, "modifierFlags": 1]
        ]]
        object["customActions"] = [[
            "id": action.id.uuidString.lowercased(),
            "name": action.name,
            "shortcut": ["keyCode": 8, "modifierFlags": 2]
        ]]
        object["hotkey"] = ["keyCode": 42, "modifierFlags": 1]
        object["appShortcuts"] = ["nextSession": ["keyCode": 124, "modifierFlags": 9]]
        object["futureMacField"] = ["nested": [1, 2, 3]]
        try writeJSON(object, to: fixture.settingsURL)

        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        #expect(environment.save())

        let saved = try jsonObject(at: fixture.settingsURL)
        let savedService = try #require((saved["services"] as? [[String: Any]])?.first)
        let savedAction = try #require((saved["customActions"] as? [[String: Any]])?.first)
        #expect(savedService["activationShortcut"] as? [String: Int] == [
            "keyCode": 7,
            "modifierFlags": 1
        ])
        #expect(savedAction["shortcut"] as? [String: Int] == [
            "keyCode": 8,
            "modifierFlags": 2
        ])
        #expect(saved["hotkey"] as? [String: Int] == [
            "keyCode": 42,
            "modifierFlags": 1
        ])
        let savedShortcuts = try #require(saved["appShortcuts"] as? [String: Any])
        #expect(savedShortcuts["nextSession"] as? [String: Int] == [
            "keyCode": 124,
            "modifierFlags": 9
        ])
        #expect(saved["futureMacField"] as? [String: Any] != nil)
        let firstSave = try Data(contentsOf: fixture.settingsURL)
        #expect(environment.save())
        #expect(try Data(contentsOf: fixture.settingsURL) == firstSave)
    }

    @Test func derivedAlternateDigitModifiersStayInSyncAcrossPlatforms() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        var object = try jsonObject(
            from: PersistedSettings(services: [service])
        )
        object["appShortcuts"] = [
            "sessionDigitsModifiers": ShortcutModifiers.command.rawValue,
            "sessionDigitsAlternateModifiers": ShortcutModifiers.option.rawValue
        ]
        object["sessionDigitsAlternateModifiers"] = ShortcutModifiers.shift.rawValue
        try writeJSON(object, to: fixture.settingsURL)

        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        // The top-level key is the explicit value macOS has always preferred.
        #expect(environment.appShortcuts.sessionDigitsAlternateModifiers
            == ShortcutModifiers.shift.rawValue)

        environment.updateAppShortcuts {
            $0.sessionDigitsAlternateModifiers = ShortcutModifiers.control.rawValue
        }

        let saved = try jsonObject(at: fixture.settingsURL)
        let savedShortcuts = try #require(saved["appShortcuts"] as? [String: Any])
        #expect(savedShortcuts["sessionDigitsAlternateModifiers"] as? Int
            == Int(ShortcutModifiers.control.rawValue))
        #expect(saved["sessionDigitsAlternateModifiers"] as? Int
            == Int(ShortcutModifiers.control.rawValue))

        let reloaded = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        #expect(reloaded.appShortcuts.sessionDigitsAlternateModifiers
            == ShortcutModifiers.control.rawValue)
    }

    @Test func derivedAlternateDigitModifiersApplyWithoutBindingsStruct() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        var object = try jsonObject(
            from: PersistedSettings(services: [service])
        )
        object["sessionDigitsAlternateModifiers"] = ShortcutModifiers.shift.rawValue
        try writeJSON(object, to: fixture.settingsURL)

        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        #expect(environment.appShortcuts.sessionDigitsAlternateModifiers
            == ShortcutModifiers.shift.rawValue)
        #expect(environment.appShortcuts.nextSession
            == AppShortcutBindings.defaults.nextSession)
    }

    @Test func retiredIOSKeyboardPayloadFillsSharedShortcutFields() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        let action = CustomAction(id: UUID(), name: "Action")
        var object = try jsonObject(
            from: PersistedSettings(services: [service], customActions: [action])
        )
        object["iosHardwareKeyboardSettings"] = legacyKeyboardPayload(
            commandBindings: [
                "nextSession",
                [
                    "primary": legacyShortcut("\u{F703}", legacyCommand | legacyOption),
                    "alternate": legacyShortcut("\u{F702}", legacyCommand | legacyShift)
                ]
            ],
            sessionDigitModifiers: [
                "primary": legacyCommand | legacyControl,
                "alternate": legacyCommand
            ],
            engineDigitModifiers: ["primary": legacyCommand | legacyOption],
            actionBindings: [
                action.id.uuidString,
                ["shortcut": legacyShortcut("a", legacyCommand | legacyShift)]
            ],
            engineBindings: [
                service.id.uuidString,
                ["shortcut": legacyShortcut("e", legacyCommand | legacyControl)]
            ]
        )
        try writeJSON(object, to: fixture.settingsURL)

        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )

        #expect(environment.appShortcuts.nextSession
            == configuration("\u{F703}", [.command, .option]))
        #expect(environment.appShortcuts.alternateNextSession
            == configuration("\u{F702}", [.command, .shift]))
        #expect(environment.appShortcuts.nextService
            == configuration("\u{F703}", [.command, .control]))
        #expect(environment.appShortcuts.sessionDigitsModifiers
            == ShortcutModifiers([.command, .control]).rawValue)
        #expect(environment.appShortcuts.sessionDigitsAlternateModifiers
            == ShortcutModifiers.command.rawValue)
        #expect(environment.appShortcuts.serviceDigitsPrimaryModifiers
            == ShortcutModifiers([.command, .option]).rawValue)
        #expect(environment.services.first?.activationShortcut
            == configuration("e", [.command, .control]))
        #expect(environment.customActions.first(where: { $0.id == action.id })?.shortcut
            == configuration("a", [.command, .shift]))

        #expect(environment.save())
        let saved = try jsonObject(at: fixture.settingsURL)
        #expect(saved["iosHardwareKeyboardSettings"] == nil)

        let reloaded = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        #expect(reloaded.appShortcuts.nextSession
            == configuration("\u{F703}", [.command, .option]))
        #expect(reloaded.services.first?.activationShortcut
            == configuration("e", [.command, .control]))
        #expect(reloaded.customActions.first(where: { $0.id == action.id })?.shortcut
            == configuration("a", [.command, .shift]))
    }

    @Test func retiredPayloadKeepsActionsStoredWithoutShortcutCleared() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let cleared = CustomAction(
            id: DefaultEngineDefinitions.shareActionID,
            name: "Share"
        )
        var object = try jsonObject(
            from: PersistedSettings(services: [], customActions: [cleared])
        )
        object["iosHardwareKeyboardSettings"] = legacyKeyboardPayload(
            actionBindings: [
                cleared.id.uuidString,
                [String: Any]()
            ]
        )
        try writeJSON(object, to: fixture.settingsURL)

        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )

        #expect(environment.customActions.first(where: { $0.id == cleared.id })?.shortcut == nil)
    }

    @Test func currentSharedShortcutsWinOverRetiredPayload() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        let action = CustomAction(id: UUID(), name: "Action")
        var persisted = PersistedSettings(services: [service], customActions: [action])
        var bindings = AppShortcutBindings.defaults
        bindings.nextSession = configuration("j", .command)
        persisted.appShortcuts = bindings
        var object = try jsonObject(from: persisted)
        object["iosHardwareKeyboardSettings"] = legacyKeyboardPayload(
            commandBindings: [
                "nextSession",
                ["primary": legacyShortcut("\u{F703}", legacyCommand)]
            ],
            actionBindings: [
                action.id.uuidString,
                ["shortcut": legacyShortcut("a", legacyCommand)]
            ],
            engineBindings: [
                service.id.uuidString,
                ["shortcut": legacyShortcut("e", legacyCommand)]
            ]
        )
        try writeJSON(object, to: fixture.settingsURL)

        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )

        #expect(environment.appShortcuts.nextSession == configuration("j", .command))
        #expect(environment.appShortcuts.sessionDigitsModifiers
            == ShortcutModifiers.command.rawValue)
        #expect(environment.services.first?.activationShortcut
            == configuration("e", .command))
        #expect(environment.customActions.first(where: { $0.id == action.id })?.shortcut
            == configuration("a", .command))
    }

    @Test func uninterpretableRetiredKeyboardPayloadSurvivesVerbatim() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        var object = try jsonObject(from: PersistedSettings(services: [service]))
        let payload = legacyKeyboardPayload(
            version: 2,
            commandBindings: [
                "nextSession",
                ["primary": legacyShortcut("\u{F703}", legacyCommand)]
            ],
            engineBindings: [
                service.id.uuidString,
                ["shortcut": legacyShortcut("e", legacyCommand)]
            ]
        )
        object["iosHardwareKeyboardSettings"] = payload
        try writeJSON(object, to: fixture.settingsURL)

        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )

        #expect(environment.appShortcuts == .defaults)
        #expect(environment.services.first?.activationShortcut == nil)
        #expect(environment.save())
        let saved = try jsonObject(at: fixture.settingsURL)
        #expect(try canonicalJSON(saved["iosHardwareKeyboardSettings"]) == canonicalJSON(payload))
    }

    @Test func unmappableRetiredShortcutKeepsTheWholePayload() throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        var object = try jsonObject(from: PersistedSettings(services: [service]))
        let payload = legacyKeyboardPayload(
            commandBindings: [
                "nextSession",
                ["primary": legacyShortcut("☃", legacyCommand)]
            ],
            engineBindings: [
                service.id.uuidString,
                ["shortcut": legacyShortcut("e", legacyCommand)]
            ]
        )
        object["iosHardwareKeyboardSettings"] = payload
        try writeJSON(object, to: fixture.settingsURL)

        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )

        #expect(environment.appShortcuts == .defaults)
        #expect(environment.services.first?.activationShortcut == nil)
        #expect(environment.save())
        let saved = try jsonObject(at: fixture.settingsURL)
        #expect(try canonicalJSON(saved["iosHardwareKeyboardSettings"]) == canonicalJSON(payload))
    }

    @Test func sessionAndEngineCommandsMapDigitsAndWrap() async throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let first = makeService(name: "First")
        let second = makeService(name: "Second")
        try fixture.writeSettings(
            services: [first, second],
            tabState: PersistedTabState(
                activeServiceID: first.id,
                activeIndicesByID: [first.id: 9],
                openTabs: [first.id: [9: first.url], second.id: [0: second.url]]
            )
        )
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        let executor = IOSCommandExecutor(environment: environment)

        _ = try await executor.execute(.nextSession)
        #expect(environment.activeSessionIndex(for: first.id) == 0)
        _ = try await executor.execute(.previousSession)
        #expect(environment.activeSessionIndex(for: first.id) == 9)
        _ = try await executor.execute(.selectSession(3))
        #expect(environment.activeSessionIndex(for: first.id) == 3)

        _ = try await executor.execute(.nextEngine)
        #expect(environment.activeService?.id == second.id)
        _ = try await executor.execute(.nextEngine)
        #expect(environment.activeService?.id == first.id)
        _ = try await executor.execute(.selectEngine(1))
        #expect(environment.activeService?.id == second.id)
    }

    @Test func newSessionUsesLowestEmptySlotAndNeverReplacesFullSet() async throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        try fixture.writeSettings(
            services: [service],
            tabState: PersistedTabState(
                activeServiceID: service.id,
                openTabs: [service.id: [0: service.url, 2: service.url]]
            )
        )
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        let executor = IOSCommandExecutor(environment: environment)

        _ = try await executor.execute(.openNewSession(engineID: nil))
        #expect(environment.activeSessionIndex(for: service.id) == 1)

        environment.persistedTabState.openTabs[service.id] = [:]
        environment.persistedTabState.activeIndicesByID[service.id] = 7
        _ = try await executor.execute(.openNewSession(engineID: service.id))
        #expect(environment.activeSessionIndex(for: service.id) == 0)
        #expect(environment.persistedTabState.openTabs[service.id]?.keys.sorted() == [0])

        environment.persistedTabState.openTabs[service.id] = Dictionary(
            uniqueKeysWithValues: SessionSlots.range.map { ($0, service.url) }
        )
        await #expect(throws: IOSCommandError.allSessionSlotsOccupied) {
            _ = try await executor.execute(.openNewSession(engineID: service.id))
        }
    }

    @Test func presentationAndMRUCommandsRouteThroughSceneContext() async throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService()
        try fixture.writeSettings(
            services: [service],
            tabState: PersistedTabState(
                activeServiceID: service.id,
                activeIndicesByID: [service.id: 0],
                openTabs: [service.id: [0: service.url, 1: service.url]],
                tabHistory: [TabIdentifier(serviceID: service.id, sessionIndex: 1)]
            )
        )
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        let context = IOSSceneCommandContext()
        var presentations: [IOSScenePresentationCommand] = []
        context.presentationHandler = { presentations.append($0) }
        let executor = IOSCommandExecutor(environment: environment)

        _ = try await executor.execute(.showSettings, sceneContext: context)
        _ = try await executor.execute(.showHistory, sceneContext: context)
        _ = try await executor.execute(.find(.show), sceneContext: context)
        #expect(presentations == [.showSettings, .showHistory, .showFind])

        _ = try await executor.execute(.cycleMRU(reverse: false))
        #expect(environment.activeSessionIndex(for: service.id) == 1)
    }

    @Test func pageCommandsCoverFindReloadZoomAndCloseWithoutCreatingEmptyTabs() async throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService(url: "about:blank")
        try fixture.writeSettings(
            services: [service],
            tabState: PersistedTabState(
                activeServiceID: service.id,
                openTabs: [service.id: [0: service.url]]
            )
        )
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        let executor = IOSCommandExecutor(environment: environment)
        let context = IOSSceneCommandContext()
        var presentations: [IOSScenePresentationCommand] = []
        context.presentationHandler = { presentations.append($0) }
        let initialSession = try #require(environment.activeWebSession())
        initialSession.webView.loadHTMLString(
            "<html><body><p>one match and another match</p></body></html>",
            baseURL: nil
        )
        try await initialSession.waitUntilNavigationReady(timeout: .seconds(5))

        _ = try await executor.execute(.zoom(.inStep))
        #expect(initialSession.webView.pageZoom == Zoom.default + Zoom.step)
        _ = try await executor.execute(.zoom(.outStep))
        #expect(initialSession.webView.pageZoom == Zoom.default)
        initialSession.webView.pageZoom = 1.75
        _ = try await executor.execute(.zoom(.reset))
        #expect(initialSession.webView.pageZoom == Zoom.default)

        initialSession.setFindQuery("match")
        _ = try await executor.execute(.find(.show), sceneContext: context)
        _ = try await executor.execute(.find(.next), sceneContext: context)
        _ = try await executor.execute(.find(.previous), sceneContext: context)
        #expect(presentations == [.showFind])

        _ = try await executor.execute(.reload(.normal))
        _ = try await executor.execute(.reload(.fromOrigin))
        _ = try await executor.execute(.reload(.force))
        #expect(environment.activeWebSession(createIfNeeded: false) !== initialSession)

        _ = try await executor.execute(.closeSession)
        #expect(environment.hasNoSessions(for: service.id))
        await #expect(throws: IOSCommandError.noActiveSession) {
            _ = try await executor.execute(.closeSession)
        }
        await #expect(throws: IOSCommandError.noActiveSession) {
            _ = try await executor.execute(.reload(.normal))
        }
        #expect(environment.hasNoSessions(for: service.id))
    }

    @Test func protectedCommandAuthenticatesOnceAndLockAllLocksUnlockedTargets() async throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        var service = makeService(name: "Protected")
        service.lockOnSwitchAway = false
        try fixture.writeSettings(
            services: [service],
            tabState: PersistedTabState(
                activeServiceID: service.id,
                openTabs: [service.id: [0: service.url]]
            )
        )
        let keyStore = TestEngineKeyStore()
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false),
            keyStore: keyStore
        )
        await environment.enableProtection(for: service.id)
        environment.lockService(service.id)
        let executor = IOSCommandExecutor(environment: environment)

        _ = try await executor.execute(.openEngine(service.id))
        #expect(!environment.isServiceLocked(service.id))
        #expect(keyStore.retrieveCount == 1)

        let dependency = IOSAppIntentDependency(environment: environment)
        let selectedLockIntent = LockEngineIntent(
            scope: .selected,
            engine: EngineEntity(id: service.id.uuidString, name: service.name),
            dependency: dependency
        )
        _ = try await selectedLockIntent.perform()
        #expect(environment.isServiceLocked(service.id))

        let openIntent = OpenEngineIntent(
            engine: EngineEntity(id: service.id.uuidString, name: service.name),
            dependency: dependency
        )
        _ = try await openIntent.perform()
        #expect(!environment.isServiceLocked(service.id))

        let lockAllIntent = LockEngineIntent(
            scope: .allProtected,
            engine: nil,
            dependency: dependency
        )
        _ = try await lockAllIntent.perform()
        #expect(environment.isServiceLocked(service.id))
    }

    @Test func cancelledAuthenticationDiscardsQueuedOperation() async throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        var service = makeService(name: "Protected")
        service.lockOnSwitchAway = false
        try fixture.writeSettings(services: [service])
        let keyStore = TestEngineKeyStore()
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false),
            keyStore: keyStore
        )
        await environment.enableProtection(for: service.id)
        environment.lockService(service.id)
        keyStore.cancelRetrieval = true

        await #expect(throws: IOSCommandError.self) {
            _ = try await environment.commandExecutor.execute(.openEngine(service.id))
        }
        #expect(environment.isServiceLocked(service.id))
        #expect(keyStore.retrieveCount == 1)
    }

    @Test func actionWaitsForReadinessAndSerializedCommandsRunInOrder() async throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let service = makeService(url: "about:blank")
        let action = CustomAction(id: UUID(), name: "Mark Page")
        var scriptedService = service
        scriptedService.actionScripts[action.id] = "window.__quiperRuns = (window.__quiperRuns || 0) + 1"
        try fixture.writeSettings(
            services: [scriptedService],
            actions: [action],
            tabState: PersistedTabState(
                activeServiceID: service.id,
                openTabs: [service.id: [0: service.url]]
            )
        )
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        let session = environment.activeWebSession()!
        #expect(!session.isNavigationReady)
        let executor = IOSCommandExecutor(environment: environment)

        _ = try await executor.execute(.runAction(actionID: action.id, engineID: nil))
        let didRun = try await session.webView.evaluateJavaScript("window.__quiperRuns === 1") as? Bool
        #expect(didRun == true)

        let pending = environment.webViewSession(
            for: service.id,
            sessionIndex: 1,
            initialURL: nil,
            loadImmediately: false
        )
        environment.persistedTabState.openTabs[service.id]?[1] = service.url
        environment.persistedTabState.activeIndicesByID[service.id] = 1
        #expect(!pending.isNavigationReady)
        let shortExecutor = IOSCommandExecutor(
            environment: environment,
            actionReadinessTimeout: .milliseconds(20)
        )
        let first = Task {
            try await shortExecutor.execute(.runAction(actionID: action.id, engineID: nil))
        }
        await Task.yield()
        let second = Task {
            try await shortExecutor.execute(.selectSession(2))
        }
        _ = await first.result
        _ = try await second.value
        #expect(environment.activeSessionIndex(for: service.id) == 2)
    }

    @Test func appIntentQueriesAndInjectedIntentsUseLiveConfiguration() async throws {
        let fixture = try KeyboardFixture()
        defer { fixture.remove() }
        let first = makeService(name: "Alpha")
        var second = makeService(name: "Beta", url: "about:blank")
        let action = CustomAction(id: UUID(), name: "Share")
        second.actionScripts[action.id] = "window.__intentRuns = (window.__intentRuns || 0) + 1"
        try fixture.writeSettings(services: [first, second], actions: [action])
        let environment = fixture.makeEnvironment(
            monitor: TestHardwareKeyboardMonitor(isConnected: false)
        )
        let dependency = IOSAppIntentDependency(environment: environment)
        let engineQuery = EngineEntityQuery(dependency: dependency)
        let actionQuery = ActionEntityQuery(dependency: dependency)

        #expect(try await engineQuery.suggestedEntities().map(\.name) == ["Alpha", "Beta"])
        #expect(try await engineQuery.entities(matching: "bet").map(\.id) == [second.id.uuidString])
        #expect(try await actionQuery.suggestedEntities().map(\.name) == ["Share"])

        let intent = OpenEngineIntent(
            engine: EngineEntity(id: second.id.uuidString, name: second.name),
            dependency: dependency
        )
        _ = try await intent.perform()
        #expect(environment.activeService?.id == second.id)

        let session = try #require(environment.activeWebSession())
        #expect(!session.isNavigationReady)
        let actionIntent = RunQuiperActionIntent(
            action: ActionEntity(id: action.id.uuidString, name: action.name),
            engine: nil,
            dependency: dependency
        )
        _ = try await actionIntent.perform()
        let didRun = try await session.webView.evaluateJavaScript("window.__intentRuns === 1") as? Bool
        #expect(didRun == true)

        let newSessionIntent = OpenNewQuiperSessionIntent(engine: nil, dependency: dependency)
        _ = try await newSessionIntent.perform()
        #expect(environment.activeService?.id == second.id)
        #expect(environment.activeSessionIndex(for: second.id) == 1)

        #expect(OpenEngineIntent.supportedModes == [.foreground(.immediate)])
        #expect(OpenNewQuiperSessionIntent.supportedModes == [.foreground(.immediate)])
        #expect(RunQuiperActionIntent.supportedModes == [.foreground(.immediate)])
        #expect(LockEngineIntent.supportedModes == [.foreground(.immediate)])
        #expect(OpenNewQuiperSessionIntent().engine == nil)
        #expect(RunQuiperActionIntent().engine == nil)
        #expect(LockEngineIntent().scope == .current)
    }

    private func configuration(
        _ character: String,
        _ modifiers: ShortcutModifiers
    ) -> HotkeyConfiguration {
        HotkeyConfiguration(
            keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: character),
            modifierFlags: modifiers.rawValue
        )
    }

    private func actionShortcut(
        _ id: UUID,
        in actions: [CustomAction]
    ) -> HotkeyConfiguration? {
        actions.first(where: { $0.id == id })?.shortcut
    }

    private func makeService(
        name: String = "Test",
        url: String = "https://example.com"
    ) -> Service {
        Service(name: name, url: url, focus_selector: "#prompt")
    }
}

@MainActor
private final class KeyboardFixture {
    let directoryURL: URL
    let settingsURL: URL
    let profileDirectoryURL: URL

    init() throws {
        directoryURL = FileManager.default.temporaryDirectory.appendingPathComponent(
            "quiper-ios-keyboard-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        settingsURL = directoryURL.appendingPathComponent("settings.json")
        profileDirectoryURL = directoryURL.appendingPathComponent("profiles", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    func writeSettings(
        services: [Service],
        actions: [CustomAction] = [],
        tabState: PersistedTabState? = nil
    ) throws {
        let settings = PersistedSettings(
            services: services,
            customActions: actions,
            persistedTabState: tabState
        )
        try JSONEncoder().encode(settings).write(to: settingsURL, options: .atomic)
    }

    func makeEnvironment(
        monitor: TestHardwareKeyboardMonitor,
        keyStore: TestEngineKeyStore? = nil
    ) -> AppEnvironment {
        let resolvedKeyStore = keyStore ?? TestEngineKeyStore()
        return AppEnvironment(
            settingsURL: settingsURL,
            enrichMissingIcons: false,
            websiteDataStoreManager: KeyboardWebsiteDataStoreManager(),
            engineKeyStore: resolvedKeyStore,
            secureProfileStore: FileSecureProfileStore(directoryURL: profileDirectoryURL),
            allowsNetworkWork: false,
            hardwareKeyboardMonitor: monitor
        )
    }

    func remove() {
        try? FileManager.default.removeItem(at: directoryURL)
    }
}

@MainActor
private final class TestHardwareKeyboardMonitor: HardwareKeyboardMonitoring {
    private(set) var isConnected: Bool
    var onConnectionChanged: ((Bool) -> Void)?

    init(isConnected: Bool) {
        self.isConnected = isConnected
    }

    func start() { }

    func setConnected(_ connected: Bool) {
        isConnected = connected
        onConnectionChanged?(connected)
    }
}

@MainActor
private final class TestEngineKeyStore: EngineKeyStoring {
    private var keys: [UUID: Data] = [:]
    var cancelRetrieval = false
    private(set) var retrieveCount = 0

    func containsKey(for serviceID: UUID) -> Bool {
        keys[serviceID] != nil
    }

    func createKey(for serviceID: UUID, reason: String) async throws -> Data {
        if let key = keys[serviceID] { return key }
        let key = Data(repeating: 0x91, count: 32)
        keys[serviceID] = key
        return key
    }

    func retrieveKey(for serviceID: UUID, reason: String) async throws -> Data {
        retrieveCount += 1
        if cancelRetrieval { throw CancellationError() }
        guard let key = keys[serviceID] else { throw EngineKeyStoreError.keyMissing }
        return key
    }

    func removeKey(for serviceID: UUID) throws {
        keys[serviceID] = nil
    }
}

@MainActor
private final class KeyboardWebsiteDataStoreManager: WebsiteDataStoreManaging {
    func dataStore(for serviceID: UUID) -> WKWebsiteDataStore {
        WKWebsiteDataStore.nonPersistent()
    }

    func resetLegacyDefaultStore() async { }
    func removeDataStore(for serviceID: UUID) async throws { }
}

private func jsonObject(from settings: PersistedSettings) throws -> [String: Any] {
    try #require(
        JSONSerialization.jsonObject(with: JSONEncoder().encode(settings)) as? [String: Any]
    )
}

private func jsonObject(at url: URL) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
}

private func writeJSON(_ object: [String: Any], to url: URL) throws {
    try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        .write(to: url, options: .atomic)
}

private let legacyCommand = 1 << 0
private let legacyOption = 1 << 1
private let legacyControl = 1 << 2
private let legacyShift = 1 << 3

private func legacyShortcut(_ input: String, _ modifiers: Int) -> [String: Any] {
    ["input": input, "modifiers": modifiers]
}

private func legacyKeyboardPayload(
    version: Int = 1,
    commandBindings: [Any]? = nil,
    sessionDigitModifiers: [String: Any] = ["primary": legacyCommand],
    engineDigitModifiers: [String: Any] = ["primary": legacyCommand | legacyControl],
    actionBindings: [Any] = [],
    engineBindings: [Any] = []
) -> [String: Any] {
    var payload: [String: Any] = [
        "hasSeenHardwareKeyboard": true,
        "sessionDigitModifiers": sessionDigitModifiers,
        "engineDigitModifiers": engineDigitModifiers,
        "actionBindings": actionBindings,
        "engineBindings": engineBindings
    ]
    payload["version"] = version
    if let commandBindings {
        payload["commandBindings"] = commandBindings
    }
    return payload
}

private func canonicalJSON(_ value: Any?) throws -> Data? {
    guard let value else { return nil }
    return try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
}
