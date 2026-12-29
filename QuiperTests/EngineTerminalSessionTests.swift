import Testing
import AppKit
import Foundation
@testable import Quiper

@Suite(.serialized)
@MainActor
struct EngineTerminalSessionTests {

    @Test func absentTerminalSurface_ReportsNoSearchStateAndDestructionIsSafe() {
        let manager = EngineTerminalManager.shared
        let serviceID = UUID()
        let tab = TabIdentifier(serviceID: serviceID, sessionIndex: 0)
        let siblingTab = TabIdentifier(serviceID: serviceID, sessionIndex: 1)

        #expect(manager.surfaceView(for: tab) == nil)
        #expect(manager.surfaceView(for: siblingTab) == nil)
        #expect(manager.searchState(for: tab) == nil)
        #expect(manager.searchState(for: siblingTab) == nil)

        #expect(!manager.beginSearch(for: tab))
        #expect(!manager.updateSearch(for: tab, needle: "needle"))
        #expect(!manager.navigateSearch(for: tab, forward: true))
        #expect(!manager.navigateSearch(for: tab, forward: false))
        #expect(!manager.endSearch(for: tab))
        #expect(manager.searchState(for: tab) == nil)

        // Destroying an absent surface or absent surfaces for an engine is
        // idempotent and never invents terminal state.
        manager.destroySurface(for: tab)
        manager.destroySurface(for: tab)
        manager.destroySurfaces(for: serviceID, preservingSnapshots: false)
        #expect(manager.surfaceView(for: tab) == nil)
        #expect(manager.surfaceView(for: siblingTab) == nil)
        #expect(manager.searchState(for: tab) == nil)
    }

    @Test func terminalView_CarriesItsOwningTabAndAcceptsFocus() {
        let tab = TabIdentifier(serviceID: UUID(), sessionIndex: 3)
        let view = EngineTerminalView(tabIdentifier: tab)

        #expect(view.tabIdentifier == tab)
        #expect(view.surface == nil)
        #expect(view.acceptsFirstResponder)
    }

    @Test func terminalView_DestroyWithoutSurfaceIsIdempotent() {
        let view = EngineTerminalView(
            tabIdentifier: TabIdentifier(serviceID: UUID(), sessionIndex: 0)
        )
        #expect(view.surface == nil)

        view.destroySurface()
        view.destroySurface()
        #expect(view.surface == nil)
    }

    @Test func terminalBindingActions_UseExactUTF8BytesWithoutTerminator() {
        let expected: [(TerminalBindingAction, String, Int)] = [
            (.copyToClipboard, "copy_to_clipboard", 17),
            (.pasteFromClipboard, "paste_from_clipboard", 20),
            (.selectAll, "select_all", 10),
            (.increaseFontSize, "increase_font_size:1", 20),
            (.decreaseFontSize, "decrease_font_size:1", 20),
            (.resetFontSize, "reset_font_size", 15)
        ]

        for (action, name, length) in expected {
            #expect(action.rawValue == name)
            action.withUTF8Bytes { pointer, byteCount in
                let bytes = UnsafeBufferPointer(start: pointer, count: byteCount)
                #expect(byteCount == length)
                #expect(byteCount == name.utf8.count)
                #expect(String(cString: pointer) == name)
                #expect(bytes.last != 0)
            }
        }
    }

    @Test func terminalSearchBindingActions_UseExactUTF8BytesWithoutTerminator() {
        let searchNeedle = "héllo🙂"
        let expected: [(TerminalSearchBindingAction, String)] = [
            (.startSearch, "start_search"),
            (.search(searchNeedle), "search:\(searchNeedle)"),
            (.navigateNext, "navigate_search:next"),
            (.navigatePrevious, "navigate_search:previous"),
            (.endSearch, "end_search")
        ]

        for (action, name) in expected {
            #expect(action.rawValue == name)
            action.withUTF8Bytes { pointer, byteCount in
                let bytes = UnsafeRawBufferPointer(start: pointer, count: byteCount)
                #expect(byteCount == name.utf8.count)
                #expect(String(decoding: bytes, as: UTF8.self) == name)
                #expect(bytes.last != 0)
            }
        }
    }

    @Test func terminalSearchState_MapsNegativeSentinelToNil() {
        #expect(TerminalSearchState.nonnegative(-1) == nil)
        #expect(TerminalSearchState.nonnegative(0) == 0)
        #expect(TerminalSearchState.nonnegative(5) == 5)
    }
}
