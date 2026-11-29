import XCTest
@testable import Quiper
import Carbon

@MainActor
final class ShortcutValidatorTests: XCTestCase {
    func testRejectsDigitWithoutModifiers() {
        let config = HotkeyManager.Configuration(
            keyCode: UInt32(kVK_ANSI_1),
            modifierFlags: 0
        )
        XCTAssertFalse(ShortcutValidator.allows(configuration: config))
    }

    func testRejectsCommandDigit() {
        let config = HotkeyManager.Configuration(
            keyCode: UInt32(kVK_ANSI_1),
            modifierFlags: NSEvent.ModifierFlags.command.rawValue
        )
        XCTAssertFalse(ShortcutValidator.allows(configuration: config))
    }

    func testAllowsCommandOptionLetter() {
        let config = HotkeyManager.Configuration(
            keyCode: UInt32(kVK_ANSI_A),
            modifierFlags: NSEvent.ModifierFlags.command.union(.option).rawValue
        )
        XCTAssertTrue(ShortcutValidator.allows(configuration: config))
    }

    func testReservedInspectorRequiresOption() {
        // cmd+option+I is reserved
        XCTAssertNotNil(ShortcutValidator.conflict(
            for: key(kVK_ANSI_I, [.command, .option]),
            replacing: nil
        ))

        // cmd+I alone is not reserved
        XCTAssertNil(ShortcutValidator.conflict(
            for: key(kVK_ANSI_I, .command),
            replacing: nil
        ))
    }

    func testReservedKeypadDigitIsDetected() {
        XCTAssertNotNil(ShortcutValidator.conflict(
            for: key(kVK_ANSI_Keypad5, .command),
            replacing: nil
        ))
    }

    func testAllowsFunctionKeyWithoutModifiers() {
        let config = HotkeyManager.Configuration(
            keyCode: UInt32(kVK_F5),
            modifierFlags: 0
        )
        XCTAssertTrue(ShortcutValidator.allows(configuration: config))
    }

    func testRejectsUnmodifiedLetter() {
        let config = HotkeyManager.Configuration(
            keyCode: UInt32(kVK_ANSI_Q),
            modifierFlags: 0
        )
        XCTAssertFalse(ShortcutValidator.allows(configuration: config))
    }

    func testResolverClaimsTopRowAndKeypadDigits() {
        let resolution = resolve()

        XCTAssertTrue(resolution.isActive(
            .sessionDigits(.primary),
            configuration: key(kVK_ANSI_1, .command)
        ))
        XCTAssertTrue(resolution.isActive(
            .sessionDigits(.primary),
            configuration: key(kVK_ANSI_Keypad1, .command)
        ))
        XCTAssertFalse(resolution.isActive(
            .sessionDigits(.primary),
            configuration: key(kVK_ANSI_1, [.command, .shift])
        ))
    }

    func testResolverKeepsDerivedLockAllShortcut() {
        let resolution = resolve()
        let lockCurrent = AppShortcutBindings.defaults.configuration(for: .lockCurrentEngine)
        let lockAll = HotkeyConfiguration(
            keyCode: lockCurrent.keyCode,
            modifierFlags: lockCurrent.modifiers.union(.shift).rawValue
        )

        XCTAssertTrue(resolution.isActive(
            .appShortcut(.lockCurrentEngine, .primary),
            configuration: lockCurrent
        ))
        XCTAssertTrue(resolution.isActive(
            .appShortcut(.lockCurrentEngine, .primary),
            configuration: lockAll
        ))
    }

    func testFixedCommandWinsOverImportedAssignment() {
        let action = CustomAction(
            name: "Imported",
            shortcut: key(kVK_ANSI_P, .command)
        )
        let resolution = resolve(
            assignments: ShortcutConflictResolver.assignments(
                appShortcuts: .defaults,
                actions: [action],
                engines: []
            ),
            fixedCommands: ShortcutValidator.fixedCommands
        )

        XCTAssertEqual(
            resolution.inactiveConflict(for: .action(action.id)),
            ShortcutConflict(kind: .fixedCommand("Private Browsing"))
        )
    }

    func testEarlierAssignmentWinsDuplicate() {
        let first = CustomAction(
            name: "First",
            shortcut: key(kVK_ANSI_X, [.command, .option])
        )
        let second = CustomAction(
            name: "Second",
            shortcut: key(kVK_ANSI_X, [.command, .option])
        )
        let resolution = resolve(
            assignments: ShortcutConflictResolver.assignments(
                appShortcuts: .defaults,
                actions: [first, second],
                engines: []
            )
        )

        XCTAssertNil(resolution.inactiveConflict(for: .action(first.id)))
        XCTAssertEqual(
            resolution.inactiveConflict(for: .action(second.id)),
            ShortcutConflict(kind: .duplicate("First"))
        )
    }

    func testGlobalShortcutWinsOverEngine() {
        let shortcut = key(kVK_ANSI_A, .option)
        let engine = Service(
            name: "Engine",
            url: "https://example.com",
            focus_selector: "",
            activationShortcut: shortcut
        )
        let resolution = resolve(
            assignments: ShortcutConflictResolver.assignments(
                appShortcuts: .defaults,
                actions: [],
                engines: [engine],
                globalHotkey: shortcut
            )
        )

        XCTAssertNil(resolution.inactiveConflict(for: .globalShortcut))
        XCTAssertEqual(
            resolution.inactiveConflict(for: .engine(engine.id)),
            ShortcutConflict(kind: .duplicate("Show/Hide Quiper"))
        )
    }

    func testGlobalShortcutWinsOverFixedCommand() {
        let shortcut = key(kVK_ANSI_P, .command)
        let action = CustomAction(name: "Imported", shortcut: shortcut)
        let resolution = resolve(
            assignments: ShortcutConflictResolver.assignments(
                appShortcuts: .defaults,
                actions: [action],
                engines: [],
                globalHotkey: shortcut
            ),
            fixedCommands: ShortcutValidator.fixedCommands
        )

        XCTAssertNil(resolution.inactiveConflict(for: .globalShortcut))
        XCTAssertEqual(
            resolution.inactiveConflict(for: .action(action.id)),
            ShortcutConflict(kind: .duplicate("Show/Hide Quiper"))
        )
    }

    func testRecordingIgnoresTheAssignmentItReplaces() {
        let shortcut = key(kVK_ANSI_E, [.command, .control])
        let engine = Service(
            name: "Engine",
            url: "https://example.com",
            focus_selector: "",
            activationShortcut: shortcut
        )
        let assignments = ShortcutConflictResolver.assignments(
            appShortcuts: .defaults,
            actions: [],
            engines: [engine]
        )

        XCTAssertNil(ShortcutConflictResolver.conflict(
            for: shortcut,
            replacing: .engine(engine.id),
            assignments: assignments,
            fixedCommands: ShortcutValidator.fixedCommands,
            systemReserved: [],
            matchSpace: .physicalKey
        ))
        XCTAssertEqual(
            ShortcutConflictResolver.conflict(
                for: shortcut,
                replacing: nil,
                assignments: assignments,
                fixedCommands: ShortcutValidator.fixedCommands,
                systemReserved: [],
                matchSpace: .physicalKey
            ),
            ShortcutConflict(kind: .duplicate("Launch Engine"))
        )
    }

    private func resolve(
        assignments: [ShortcutAssignment]? = nil,
        fixedCommands: [ShortcutFixedCommand] = []
    ) -> ShortcutResolution {
        ShortcutConflictResolver.resolve(
            assignments: assignments ?? ShortcutConflictResolver.assignments(
                appShortcuts: .defaults,
                actions: [],
                engines: []
            ),
            fixedCommands: fixedCommands,
            systemReserved: [],
            matchSpace: .physicalKey
        )
    }

    private func key(
        _ keyCode: Int,
        _ modifiers: NSEvent.ModifierFlags
    ) -> HotkeyConfiguration {
        HotkeyConfiguration(
            keyCode: UInt32(keyCode),
            modifierFlags: modifiers.rawValue
        )
    }
}
