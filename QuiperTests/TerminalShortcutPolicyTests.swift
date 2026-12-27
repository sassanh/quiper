import Testing
import AppKit
import Carbon
@testable import Quiper

struct TerminalShortcutPolicyTests {

    @Test func commandShortcutsMapPageActionsAndTerminalFontZoom() {
        #expect(policy(kVK_ANSI_R, [.command]) == .suppress)
        #expect(policy(kVK_ANSI_Y, [.command]) == .suppress)
        #expect(policy(kVK_ANSI_L, [.command]) == nil)
        #expect(policy(kVK_ANSI_L, [.command, .shift]) == .suppress)
        #expect(policy(kVK_ANSI_Equal, [.command]) == .increaseFontSize)
        #expect(policy(kVK_ANSI_Equal, [.command, .shift]) == .increaseFontSize)
        #expect(policy(kVK_ANSI_KeypadPlus, [.command]) == .increaseFontSize)
        #expect(policy(kVK_ANSI_Minus, [.command]) == .decreaseFontSize)
        #expect(policy(kVK_ANSI_Minus, [.command, .shift]) == .decreaseFontSize)
        #expect(policy(kVK_ANSI_KeypadMinus, [.command]) == .decreaseFontSize)
        #expect(policy(kVK_Delete, [.command]) == nil)
        #expect(policy(kVK_ForwardDelete, [.command]) == nil)
        #expect(policy(kVK_Delete, [.command, .shift]) == .resetFontSize)
        #expect(policy(kVK_ForwardDelete, [.command, .shift]) == .resetFontSize)
    }

    @Test func optionAndControlPageShortcutsAreSuppressed() {
        for keyCode in [kVK_ANSI_I, kVK_ANSI_R] {
            #expect(policy(keyCode, [.command, .option]) == .suppress)
            #expect(policy(keyCode, [.command, .control]) == .suppress)
            #expect(policy(keyCode, [.command, .option, .shift]) == .suppress)
            #expect(policy(keyCode, [.command, .control, .shift]) == .suppress)
        }

        #expect(policy(kVK_ANSI_F, [.command, .option]) == nil)
        #expect(policy(kVK_ANSI_Equal, [.command, .option]) == nil)
        #expect(policy(kVK_Delete, [.command, .option]) == nil)
    }

    @Test func findBarEditingAndUnrelatedShortcutsStayOnNormalPath() {
        #expect(policy(kVK_ANSI_F, [.command]) == nil)
        #expect(policy(kVK_ANSI_G, [.command]) == nil)
        #expect(policy(kVK_ANSI_G, [.command, .shift]) == nil)
        #expect(policy(kVK_ANSI_C, [.command]) == nil)
        #expect(policy(kVK_ANSI_V, [.command]) == nil)
        #expect(policy(kVK_ANSI_A, [.command]) == nil)
        #expect(policy(kVK_ANSI_W, [.command]) == nil)
        #expect(policy(kVK_ANSI_R, []) == nil)
        #expect(policy(kVK_ANSI_R, [.shift]) == nil)
        #expect(policy(kVK_ANSI_Equal, []) == nil)
    }

    @Test func nonActionModifiersAreIgnored() {
        #expect(
            policy(kVK_ANSI_R, [.command, .capsLock, .function, .numericPad])
                == .suppress
        )
    }

    private func policy(
        _ keyCode: Int,
        _ modifiers: NSEvent.ModifierFlags
    ) -> TerminalShortcutPolicy.Action? {
        TerminalShortcutPolicy.action(keyCode: UInt16(keyCode), modifiers: modifiers)
    }
}
