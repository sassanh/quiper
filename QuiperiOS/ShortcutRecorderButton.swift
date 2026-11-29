import SwiftUI
import UIKit

/// Records a shortcut and shows it the way Quiper's menus write it.
///
/// The scene context owns which recorder is capturing, so the key commands and
/// every screen agree on it: while a shortcut is being recorded,
/// `IOSKeyboardCommands` stops claiming key equivalents and the keys reach this
/// view instead of triggering a command.
struct ShortcutRecorderButton: View {
    let recorderID: String
    let label: String
    let configuration: HotkeyConfiguration?
    var displayText: String?
    let onChange: (HotkeyConfiguration?) -> Void

    @Environment(IOSSceneCommandContext.self) private var commandContext: IOSSceneCommandContext?

    private var isRecording: Bool {
        commandContext?.recordingRecorderID == recorderID
    }

    private var formattedShortcut: String {
        if let displayText {
            return displayText
        }
        if let configuration, !configuration.isDisabled {
            return ShortcutFormatter.string(for: configuration)
        }
        return "Not Set"
    }

    var body: some View {
        Button {
            commandContext?.recordingRecorderID = isRecording ? nil : recorderID
        } label: {
            Text(isRecording ? "Press Shortcut…" : formattedShortcut)
                .font(.callout.monospaced())
                .foregroundStyle(isRecording ? Color.accentColor : Color.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .background {
            if isRecording {
                UIKitKeyPressCapture { result in
                    switch result {
                    case .cancel:
                        break
                    case .clear:
                        onChange(nil)
                    case .shortcut(let shortcut):
                        onChange(shortcut)
                    }
                    commandContext?.recordingRecorderID = nil
                }
                .frame(width: 1, height: 1)
                .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(label)
        .accessibilityValue(formattedShortcut)
        .onDisappear {
            if isRecording {
                commandContext?.recordingRecorderID = nil
            }
        }
    }
}

private enum UIKitKeyCaptureResult {
    case cancel
    case clear
    case shortcut(HotkeyConfiguration)
}

private struct UIKitKeyPressCapture: UIViewRepresentable {
    let onResult: (UIKitKeyCaptureResult) -> Void

    func makeUIView(context: Context) -> KeyCaptureView {
        let view = KeyCaptureView()
        view.onResult = onResult
        view.requestsFirstResponder = true
        return view
    }

    func updateUIView(_ uiView: KeyCaptureView, context: Context) {
        uiView.onResult = onResult
        uiView.requestsFirstResponder = true
        uiView.activateIfPossible()
    }

    static func dismantleUIView(_ uiView: KeyCaptureView, coordinator: Void) {
        uiView.requestsFirstResponder = false
        uiView.resignFirstResponder()
    }

    @MainActor
    final class KeyCaptureView: UIView {
        var onResult: ((UIKitKeyCaptureResult) -> Void)?
        var requestsFirstResponder = false

        override var canBecomeFirstResponder: Bool { true }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            activateIfPossible()
        }

        func activateIfPossible() {
            guard requestsFirstResponder, window != nil, !isFirstResponder else { return }
            becomeFirstResponder()
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            guard let key = presses.compactMap(\.key).first else {
                super.pressesBegan(presses, with: event)
                return
            }
            switch key.keyCode.rawValue {
            case 0x29: // UIKeyboardHIDUsageKeyboardEscape
                onResult?(.cancel)
            case 0x2A, 0x4C: // Backspace or forward delete
                onResult?(.clear)
            default:
                guard let definition = ShortcutKeyMap.definition(
                    forHIDUsage: UInt32(key.keyCode.rawValue)
                ) ?? ShortcutKeyMap.definition(forCharacter: key.charactersIgnoringModifiers) else {
                    return
                }
                onResult?(
                    .shortcut(
                        HotkeyConfiguration(
                            keyCode: definition.keyCode,
                            modifierFlags: ShortcutModifiers(key.modifierFlags).rawValue
                        )
                    )
                )
            }
        }
    }
}

private extension ShortcutModifiers {
    init(_ flags: UIKeyModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.alternate) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.shift) { insert(.shift) }
    }
}
