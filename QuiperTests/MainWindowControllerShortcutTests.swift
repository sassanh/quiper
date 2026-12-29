import XCTest
import AppKit
import Carbon
@testable import Quiper

@MainActor
final class MainWindowControllerShortcutTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        // Ensure tests are not affected by any persisted shortcut customizations.
        await MainActor.run {
            Settings.shared.wipeAllData()
            _ = Settings.shared.loadSettings()
            Settings.shared.appShortcutBindings = .defaults
        }
    }

    override func tearDown() async throws {
        await MainActor.run {
            Settings.shared.wipeAllData()
        }
        try await super.tearDown()
    }

    func testCommandArrowAdvancesSession() {
        let controller = makeController()

        let handled = controller.handleCommandShortcut(event: arrowEvent(keyCode: UInt16(kVK_RightArrow), modifiers: [.command, .shift]))

        XCTAssertTrue(handled)
        XCTAssertEqual(controller.activeSessionIndex, 1)
    }

    func testCommandArrowWrapsSessionLeft() {
        let controller = makeController()
        controller.switchSession(to: 0)

        let handled = controller.handleCommandShortcut(event: arrowEvent(keyCode: UInt16(kVK_LeftArrow), modifiers: [.command, .shift]))

        XCTAssertTrue(handled)
        XCTAssertEqual(controller.activeSessionIndex, 9)
    }

    func testCommandControlArrowChangesService() {
        let controller = makeController()

        let handled = controller.handleCommandShortcut(event: arrowEvent(keyCode: UInt16(kVK_RightArrow), modifiers: [.command, .control]))

        XCTAssertTrue(handled)
        XCTAssertEqual(controller.activeServiceID, controller.services[1].id)
    }

    func testCommandOptionArrowIsIgnored() {
        let controller = makeController()
        controller.switchSession(to: 3)

        let handled = controller.handleCommandShortcut(event: arrowEvent(keyCode: UInt16(kVK_RightArrow), modifiers: [.command, .option]))

        XCTAssertFalse(handled)
        XCTAssertEqual(controller.activeSessionIndex, 3)
    }

    func testDigitShortcutSelectsSession() {
        let controller = makeController()
        controller.switchSession(to: 0)

        let handled = controller.handleCommandShortcut(event: digitEvent(number: 3, modifiers: [.command]))

        XCTAssertTrue(handled)
        XCTAssertEqual(controller.activeSessionIndex, 2)
    }

    func testDigitShortcutShowsFindBarOnlyForOwningSession() throws {
        let controller = makeController()
        controller.switchSession(to: 0)
        let window = try XCTUnwrap(controller.window)
        window.orderFront(nil)
        defer {
            controller.findBarViewControllers.values.forEach { $0.hide() }
            window.orderOut(nil)
        }

        let firstFindBar = controller.findBarViewController!
        firstFindBar.windowKeyStateProvider = { _ in true }
        firstFindBar.show()
        XCTAssertTrue(firstFindBar.isVisible)
        XCTAssertTrue(firstFindBar.hasInputFocus)

        let handled = controller.handleCommandShortcut(event: digitEvent(number: 2, modifiers: [.command]))

        XCTAssertTrue(handled)
        XCTAssertEqual(controller.activeSessionIndex, 1)
        XCTAssertFalse(controller.findBarViewController === firstFindBar)
        XCTAssertEqual(firstFindBar.view.superview?.isHidden, true)
        XCTAssertFalse(controller.findBarViewController.isVisible)

        let returnHandled = controller.handleCommandShortcut(event: digitEvent(number: 1, modifiers: [.command]))

        XCTAssertTrue(returnHandled)
        XCTAssertEqual(controller.activeSessionIndex, 0)
        XCTAssertTrue(controller.findBarViewController === firstFindBar)
        XCTAssertEqual(firstFindBar.view.superview?.isHidden, false)
        XCTAssertTrue(firstFindBar.isVisible)
        XCTAssertTrue(firstFindBar.hasInputFocus)
    }

    func testReturningToSessionDoesNotFocusFindBarWhenItWasUnfocused() throws {
        let controller = makeController()
        controller.switchSession(to: 0)
        let window = try XCTUnwrap(controller.window)
        window.orderFront(nil)
        defer {
            controller.findBarViewControllers.values.forEach { $0.hide() }
            window.orderOut(nil)
        }

        let firstFindBar = controller.findBarViewController!
        firstFindBar.windowKeyStateProvider = { _ in true }
        firstFindBar.show()
        window.makeFirstResponder(controller.activeWebView)
        XCTAssertTrue(firstFindBar.isVisible)
        XCTAssertFalse(firstFindBar.hasInputFocus)

        _ = controller.handleCommandShortcut(event: digitEvent(number: 2, modifiers: [.command]))
        _ = controller.handleCommandShortcut(event: digitEvent(number: 1, modifiers: [.command]))

        XCTAssertEqual(controller.activeSessionIndex, 0)
        XCTAssertTrue(controller.findBarViewController === firstFindBar)
        XCTAssertTrue(firstFindBar.isVisible)
        XCTAssertFalse(firstFindBar.hasInputFocus)
    }

    func testSwitchingBetweenSessionsWithOpenFindBarsUsesTabOwnedViews() {
        let controller = makeController()
        controller.switchSession(to: 0)
        controller.window?.orderFront(nil)
        defer {
            controller.findBarViewControllers.values.forEach { $0.hide() }
            controller.window?.orderOut(nil)
        }

        let firstFindBar = controller.findBarViewController!
        firstFindBar.show()
        _ = controller.handleCommandShortcut(event: digitEvent(number: 2, modifiers: [.command]))
        let secondFindBar = controller.findBarViewController!
        secondFindBar.show()

        _ = controller.handleCommandShortcut(event: digitEvent(number: 1, modifiers: [.command]))

        XCTAssertEqual(controller.activeSessionIndex, 0)
        XCTAssertTrue(controller.findBarViewController === firstFindBar)
        XCTAssertFalse(firstFindBar === secondFindBar)
        XCTAssertTrue(firstFindBar.isVisible)
        XCTAssertTrue(secondFindBar.isVisible)
        XCTAssertEqual(firstFindBar.view.superview?.isHidden, false)
        XCTAssertEqual(secondFindBar.view.superview?.isHidden, true)
    }

    func testFindBarControlsAndBackgroundWinHitTestingOverWebView() throws {
        let controller = makeController()
        controller.switchSession(to: 0)

        let findBar = try XCTUnwrap(controller.findBarViewController)
        let webView = try XCTUnwrap(findBar.webView)
        let wrapper = try XCTUnwrap(webView.superview)
        // `NSView.hitTest` takes a point in the receiver's superview coordinates.
        let container = try XCTUnwrap(wrapper.superview)
        findBar.show()
        defer { findBar.hide() }

        for control in findBar.view.subviews.compactMap({ $0 as? NSControl }) {
            let controlCenter = NSPoint(x: control.bounds.midX, y: control.bounds.midY)
            let pointInContainer = control.convert(controlCenter, to: container)
            let hitView = try XCTUnwrap(wrapper.hitTest(pointInContainer))

            XCTAssertFalse(hitView === webView)
            XCTAssertTrue(hitView === control || hitView.isDescendant(of: control))
        }

        let backgroundPoint = findBar.view.convert(NSPoint(x: 4, y: 4), to: container)
        XCTAssertTrue(wrapper.hitTest(backgroundPoint) === findBar.view)
    }

    func testTerminalPopupRegistersForOwningSessionWithTerminalChrome() throws {
        let controller = makeController()
        controller.switchSession(to: 0)
        let service = controller.services[0]
        let manager = try XCTUnwrap(controller.webViewManager)
        let sessionWebView = try XCTUnwrap(manager.getWebView(for: service, sessionIndex: 0))
        let fixture = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 0,
            title: "Alpha Terminal"
        )
        let popup = fixture.popup
        let view = fixture.view
        let tab = fixture.tab

        XCTAssertTrue(manager.terminalPopupWindow(for: tab) === popup)
        XCTAssertTrue(manager.terminalView(for: popup) === view)
        XCTAssertNil(manager.popupWebView(for: popup))
        XCTAssertTrue(manager.isPopupWindow(popup))
        XCTAssertEqual(manager.ownerTab(forPopupWindow: popup), tab)
        XCTAssertTrue(popup.hostedTerminalView === view)
        XCTAssertNil(popup.hostedWebView)

        XCTAssertTrue(popup.toolbarView.isTerminal)
        XCTAssertEqual(popup.toolbarView.titleLabel.stringValue, "Alpha Terminal")
        XCTAssertTrue(popup.toolbarView.navigationButtonGroup.isHidden)
        XCTAssertTrue(popup.toolbarView.refreshStopButton.isHidden)
        XCTAssertTrue(popup.toolbarView.loadingBorderView.isHidden)
        XCTAssertTrue(view.superview === popup.contentView)
        XCTAssertEqual(view.frame, popup.webContentFrame)
        XCTAssertEqual(view.autoresizingMask, [.width, .height])

        let snapshot = manager.getPopupSnapshotState()
        XCTAssertEqual(snapshot.count, 1)
        let saved = try XCTUnwrap(snapshot.first)
        XCTAssertEqual(saved.owner, tab)
        XCTAssertEqual(saved.url, "")
        XCTAssertEqual(saved.isTerminal, true)
        XCTAssertFalse(popup.isCollapsed)

        popup.close()

        XCTAssertNil(manager.terminalPopupWindow(for: tab))
        XCTAssertNil(manager.terminalView(for: popup))
        XCTAssertNil(manager.ownerTab(forPopupWindow: popup))
        XCTAssertFalse(manager.isPopupWindow(popup))
        XCTAssertTrue(manager.getWebView(for: service, sessionIndex: 0) === sessionWebView)
        XCTAssertTrue(manager.getPopupSnapshotState().isEmpty)
    }

    func testTerminalPopupTakesTypingFocusWhenHostedAndOnKeyDown() throws {
        let controller = makeController()
        let service = controller.services[0]
        let fixture = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 0
        )
        let popup = fixture.popup
        let view = fixture.view
        defer {
            popup.close()
            controller.webViewManager?.removeWebView(for: service, sessionIndex: 0)
            controller.window?.orderOut(nil)
        }

        XCTAssertTrue(popup.initialFirstResponder === view)
        XCTAssertTrue(popup.firstResponder === view)

        let decoy = TypingFocusDecoyView(frame: .zero)
        popup.contentView?.addSubview(decoy)
        XCTAssertTrue(popup.makeFirstResponder(decoy))
        XCTAssertTrue(popup.firstResponder === decoy)

        popup.windowDidBecomeKey(
            Notification(name: NSWindow.didBecomeKeyNotification, object: popup)
        )
        XCTAssertTrue(popup.firstResponder === view)

        XCTAssertTrue(popup.makeFirstResponder(decoy))
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: popup.windowNumber,
            context: nil,
            characters: "a",
            charactersIgnoringModifiers: "a",
            isARepeat: false,
            keyCode: 0
        ))
        popup.keyDown(with: event)
        XCTAssertTrue(popup.firstResponder === view)
    }

    func testCommandBackspaceHidesAndShowsSameTerminalWindow() throws {
        let controller = makeController()
        controller.switchSession(to: 0)
        controller.switchSession(to: 1)
        controller.switchSession(to: 0)
        let service = controller.services[0]
        let manager = try XCTUnwrap(controller.webViewManager)
        let window = try XCTUnwrap(controller.window)
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let first = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 0
        )
        let second = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 1
        )
        defer {
            first.popup.close()
            second.popup.close()
        }
        manager.syncPopupVisibility(forActiveTab: first.tab)
        XCTAssertTrue(first.popup.isVisible)
        XCTAssertFalse(second.popup.isVisible)
        let firstView = first.popup.hostedTerminalView
        let secondView = second.popup.hostedTerminalView

        let hideHandled = controller.handleCommandShortcut(
            event: commandKeyEvent(keyCode: UInt16(kVK_Delete), character: "")
        )

        XCTAssertTrue(hideHandled)
        XCTAssertFalse(first.popup.isVisible)
        XCTAssertTrue(manager.terminalPopupWindow(for: first.tab) === first.popup)
        XCTAssertTrue(manager.terminalView(for: first.popup) === firstView)
        XCTAssertTrue(manager.isPopupWindow(first.popup))
        XCTAssertNotNil(manager.getWebView(for: service, sessionIndex: 0))
        XCTAssertNotNil(manager.getWebView(for: service, sessionIndex: 1))
        XCTAssertTrue(manager.terminalPopupWindow(for: second.tab) === second.popup)
        XCTAssertTrue(second.popup.hostedTerminalView === secondView)
        XCTAssertEqual(controller.liveSessionIndices(for: service), [0, 1])

        // A session visibility sync must not resurrect a terminal the user hid.
        manager.syncPopupVisibility(forActiveTab: first.tab)
        XCTAssertFalse(first.popup.isVisible)
        XCTAssertFalse(second.popup.isVisible)

        let showHandled = controller.handleCommandShortcut(
            event: commandKeyEvent(keyCode: UInt16(kVK_Delete), character: "")
        )

        XCTAssertTrue(showHandled)
        XCTAssertTrue(first.popup.isVisible)
        XCTAssertTrue(manager.terminalPopupWindow(for: first.tab) === first.popup)
        XCTAssertTrue(first.popup.hostedTerminalView === firstView)
        XCTAssertFalse(second.popup.isVisible)
        XCTAssertTrue(manager.terminalPopupWindow(for: second.tab) === second.popup)
        let snapshot = manager.getPopupSnapshotState()
        XCTAssertEqual(snapshot.map(\.owner), [first.tab, second.tab])
        XCTAssertEqual(snapshot.compactMap(\.isTerminal), [true, true])
    }

    func testCommandBackspaceInEmptyStateCreatesNoTerminalOrSession() throws {
        Settings.shared.autoCreateSessionOnEmptyEngineActivation = false
        defer { Settings.shared.autoCreateSessionOnEmptyEngineActivation = true }
        let service = Service(name: "Alpha", url: "https://alpha.test", focus_selector: "body")
        let controller = MainWindowController(services: [service])
        controller.showEmptyState()
        XCTAssertTrue(controller.isEmptyStateActive)
        let manager = try XCTUnwrap(controller.webViewManager)
        let tab = TabIdentifier(serviceID: service.id, sessionIndex: 0)

        let handled = controller.handleCommandShortcut(
            event: commandKeyEvent(keyCode: UInt16(kVK_Delete), character: "")
        )

        XCTAssertTrue(handled)
        XCTAssertNil(manager.terminalPopupWindow(for: tab))
        XCTAssertTrue(manager.popupWindows.isEmpty)
        XCTAssertTrue(controller.liveSessionIndices(for: service).isEmpty)
        XCTAssertNil(manager.getWebView(for: service, sessionIndex: 0))
        XCTAssertTrue(manager.getPopupSnapshotState().isEmpty)
    }

    func testTerminalFindBarIsHostedInsidePopupAndOnlyInterceptsVisibleBar() throws {
        let controller = makeController()
        controller.switchSession(to: 0)
        let service = controller.services[0]
        let manager = try XCTUnwrap(controller.webViewManager)
        let fixture = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 0
        )
        let popup = fixture.popup
        let terminalView = fixture.view
        let tab = fixture.tab
        let bar = try XCTUnwrap(manager.findBarController(forPopupWindow: popup))

        XCTAssertTrue(manager.findBarController(forPopupWindow: popup) === bar)
        XCTAssertTrue(bar.isTerminalHosted)
        XCTAssertEqual(bar.terminalTab, tab)
        XCTAssertNil(bar.webView)
        XCTAssertTrue(bar.view.superview === popup.contentView)
        XCTAssertTrue(bar.view.superview === terminalView.superview)
        XCTAssertFalse(bar.view.isDescendant(of: terminalView))

        let contentFrame = popup.webContentFrame
        XCTAssertEqual(bar.view.frame.width, 424, accuracy: 0.5)
        XCTAssertEqual(bar.view.frame.height, 46, accuracy: 0.5)
        XCTAssertEqual(bar.view.frame.maxX, contentFrame.width - 12, accuracy: 0.5)
        XCTAssertEqual(bar.view.frame.maxY, contentFrame.height - 12, accuracy: 0.5)

        let barView = bar.view
        let control = try XCTUnwrap(barView.subviews.compactMap { $0 as? NSControl }.first)
        XCTAssertTrue(barView.isHidden)
        XCTAssertFalse(bar.isVisible)
        XCTAssertNil(barView.hitTest(NSPoint(x: 0, y: 0)))
        let controlPoint = control.convert(
            NSPoint(x: control.bounds.midX, y: control.bounds.midY),
            to: barView.superview
        )
        XCTAssertNil(barView.hitTest(controlPoint))

        bar.show()
        defer { bar.hide() }

        XCTAssertFalse(barView.isHidden)
        XCTAssertTrue(bar.isVisible)
        let controlHit = try XCTUnwrap(barView.hitTest(controlPoint))
        XCTAssertTrue(controlHit === control || controlHit.isDescendant(of: control))
        let backgroundPoint = barView.convert(
            NSPoint(x: 4, y: 4),
            to: barView.superview
        )
        let backgroundHit = try XCTUnwrap(barView.hitTest(backgroundPoint))
        XCTAssertTrue(backgroundHit === barView)

        manager.terminalSearchStateDidChange(for: tab)
        XCTAssertTrue(bar.isVisible)

        bar.hide()
        XCTAssertTrue(barView.isHidden)
        XCTAssertFalse(bar.isVisible)
        XCTAssertNil(barView.hitTest(controlPoint))

        popup.close()
        XCTAssertNil(manager.findBarController(forPopupWindow: popup))
    }

    func testClosingOwningSessionClosesItsTerminalPopup() throws {
        let controller = makeController()
        controller.switchSession(to: 0)
        let service = controller.services[0]
        let manager = try XCTUnwrap(controller.webViewManager)
        let fixture = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 0
        )
        let popup = fixture.popup
        let tab = fixture.tab

        controller.removeTabWithoutSaving(for: service.id, sessionIndex: 0)

        XCTAssertNil(manager.terminalPopupWindow(for: tab))
        XCTAssertFalse(manager.isPopupWindow(popup))
        XCTAssertNil(manager.getWebView(for: service, sessionIndex: 0))
        XCTAssertFalse(controller.isLiveSession(for: service, sessionIndex: 0))
    }

    func testSessionPopupVisibilityIncludesTerminalWindows() throws {
        let controller = makeController()
        controller.switchSession(to: 0)
        controller.switchSession(to: 1)
        controller.switchSession(to: 0)
        let service = controller.services[0]
        let manager = try XCTUnwrap(controller.webViewManager)
        let window = try XCTUnwrap(controller.window)
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        let first = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 0
        )
        let second = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 1
        )
        defer {
            first.popup.close()
            second.popup.close()
        }

        manager.syncPopupVisibility(forActiveTab: first.tab)
        XCTAssertTrue(first.popup.isVisible)
        XCTAssertFalse(second.popup.isVisible)
        XCTAssertEqual(manager.focusablePopups(for: first.tab).first, first.popup)
        XCTAssertEqual(manager.frontmostPopup(for: first.tab) as? PopupWindow, first.popup)

        manager.syncPopupVisibility(forActiveTab: second.tab)
        XCTAssertFalse(first.popup.isVisible)
        XCTAssertTrue(second.popup.isVisible)
        XCTAssertEqual(manager.focusablePopups(for: first.tab), [])
        XCTAssertNil(manager.frontmostPopup(for: first.tab))
    }

    func testReloadServicesWithEngineTypeChangeClosesOnlyChangedEnginesTerminalPopups() throws {
        let controller = makeController()
        controller.switchSession(to: 0)
        let changedService = controller.services[0]
        let unchangedService = controller.services[1]
        let manager = try XCTUnwrap(controller.webViewManager)
        let changed = try makeTerminalPopup(
            in: controller,
            service: changedService,
            sessionIndex: 0
        )
        let unchanged = try makeTerminalPopup(
            in: controller,
            service: unchangedService,
            sessionIndex: 0
        )
        defer { unchanged.popup.close() }

        var reloaded = controller.services
        reloaded[0].convertToPinnedTabs()
        controller.reloadServices(reloaded)

        XCTAssertNil(manager.terminalPopupWindow(for: changed.tab))
        XCTAssertFalse(manager.isPopupWindow(changed.popup))
        XCTAssertTrue(manager.terminalPopupWindow(for: unchanged.tab) === unchanged.popup)
    }

    func testTerminalPopupNeverMakesWebviewlessSessionLiveOrOccupied() throws {
        Settings.shared.autoCreateSessionOnEmptyEngineActivation = false
        defer { Settings.shared.autoCreateSessionOnEmptyEngineActivation = true }
        let service = Service(name: "Alpha", url: "https://alpha.test", focus_selector: "body")
        let controller = MainWindowController(services: [service])
        controller.showEmptyState()
        XCTAssertTrue(controller.isEmptyStateActive)
        let manager = try XCTUnwrap(controller.webViewManager)
        let fixture = try makeTerminalPopup(
            in: controller,
            service: service,
            sessionIndex: 4
        )
        defer { fixture.popup.close() }

        XCTAssertFalse(controller.isLiveSession(for: service, sessionIndex: 4))
        XCTAssertTrue(controller.liveSessionIndices(for: service).isEmpty)
        XCTAssertTrue(controller.sessionIndicesForHUD(service: service).isEmpty)
        XCTAssertTrue(controller.occupiedSessionSlots(for: service).isEmpty)
        let collapsibleSessionSelector = try XCTUnwrap(controller.collapsibleSessionSelector)
        let collapsibleServiceSelector = try XCTUnwrap(controller.collapsibleServiceSelector)
        let sessionSelector = try XCTUnwrap(controller.sessionSelector)
        let serviceSelector = try XCTUnwrap(controller.serviceSelector)
        XCTAssertFalse(controller.selector(collapsibleSessionSelector, isInstantiated: 4))
        XCTAssertFalse(controller.selector(collapsibleServiceSelector, isInstantiated: 0))
        XCTAssertFalse(controller.segmentedControl(sessionSelector, isInstantiated: 4))
        XCTAssertFalse(controller.segmentedControl(serviceSelector, isInstantiated: 0))
        XCTAssertTrue(manager.getPopupSnapshotState().isEmpty)
        XCTAssertTrue(manager.terminalPopupWindow(for: fixture.tab) === fixture.popup)
    }

    func testDigitShortcutSelectsService() {
        let controller = makeController()

        let handled = controller.handleCommandShortcut(event: digitEvent(number: 2, modifiers: [.command, .control]))

        XCTAssertTrue(handled)
        XCTAssertEqual(controller.activeServiceID, controller.services[1].id)
    }

    func testClearedShortcutDoesNotCaptureTyping() {
        let controller = makeController()
        
        // Simulate clearing the Next Session shortcut (keyCode 0, modifierFlags 0)
        Settings.shared.appShortcutBindings.nextSession = HotkeyManager.Configuration(keyCode: 0, modifierFlags: 0)
        
        // Simulate typing the 'a' key (keyCode 0, no modifiers)
        let aEvent = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "a",
            charactersIgnoringModifiers: "a",
            isARepeat: false,
            keyCode: UInt16(kVK_ANSI_A)
        )!
        
        let handled = controller.handleCommandShortcut(event: aEvent)
        
        XCTAssertFalse(handled, "Typing 'a' should not be captured when a shortcut is cleared")
    }

    // MARK: - Helpers

    private func makeController() -> MainWindowController {
        let services = [
            Service(name: "Alpha", url: "https://alpha.test", focus_selector: "body"),
            Service(name: "Beta", url: "https://beta.test", focus_selector: "body")
        ]
        let controller = MainWindowController(services: services)
        controller.switchSession(to: 0)
        return controller
    }

    private func makeTerminalPopup(
        in controller: MainWindowController,
        service: Service,
        sessionIndex: Int,
        title: String = "Terminal",
        startHidden: Bool = true
    ) throws -> (popup: PopupWindow, view: EngineTerminalView, tab: TabIdentifier) {
        let manager = try XCTUnwrap(controller.webViewManager)
        let parentWindow = try XCTUnwrap(controller.window)
        let tab = TabIdentifier(serviceID: service.id, sessionIndex: sessionIndex)
        let view = EngineTerminalView(tabIdentifier: tab)
        let popup = manager.makeTerminalPopupWindow(parentWindow: parentWindow, restoredFrame: nil)
        manager.registerTerminalPopupWindow(
            popup,
            owner: tab,
            terminalView: view,
            title: title,
            startHidden: startHidden
        )
        return (popup, view, tab)
    }

    private func arrowEvent(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> NSEvent {
        return NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private func commandKeyEvent(keyCode: UInt16, character: String) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: character,
            charactersIgnoringModifiers: character,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private func digitEvent(number: Int, modifiers: NSEvent.ModifierFlags) -> NSEvent {
        let digitKeyCode: UInt16
        switch number {
        case 1: digitKeyCode = UInt16(kVK_ANSI_1)
        case 2: digitKeyCode = UInt16(kVK_ANSI_2)
        case 3: digitKeyCode = UInt16(kVK_ANSI_3)
        case 4: digitKeyCode = UInt16(kVK_ANSI_4)
        case 5: digitKeyCode = UInt16(kVK_ANSI_5)
        case 6: digitKeyCode = UInt16(kVK_ANSI_6)
        case 7: digitKeyCode = UInt16(kVK_ANSI_7)
        case 8: digitKeyCode = UInt16(kVK_ANSI_8)
        case 9: digitKeyCode = UInt16(kVK_ANSI_9)
        case 0: digitKeyCode = UInt16(kVK_ANSI_0)
        default: fatalError("Unsupported digit \(number)")
        }

        return NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\(number)",
            charactersIgnoringModifiers: "\(number)",
            isARepeat: false,
            keyCode: digitKeyCode
        )!
    }
}

private final class TypingFocusDecoyView: NSView {
    override var acceptsFirstResponder: Bool { true }
}
