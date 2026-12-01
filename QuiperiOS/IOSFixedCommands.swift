import Foundation

/// A command whose iPadOS shortcut is part of the app rather than the user's
/// settings, listed in Settings for reference and registered in the Quiper menu.
struct IOSFixedCommand: Identifiable {
    let id: String
    let title: String
    let configuration: HotkeyConfiguration
    let command: IOSAppCommand

    static let all: [IOSFixedCommand] = [
        IOSFixedCommand(
            id: "history",
            title: "Prompt History",
            configuration: configuration("y", .command),
            command: .showHistory
        ),
        IOSFixedCommand(
            id: "mru",
            title: "Next Recent Session",
            configuration: configuration("`", .command),
            command: .cycleMRU(reverse: false)
        ),
        IOSFixedCommand(
            id: "mru-reverse",
            title: "Previous Recent Session",
            configuration: configuration("`", [.command, .shift]),
            command: .cycleMRU(reverse: true)
        ),
        IOSFixedCommand(
            id: "close",
            title: "Close Session",
            configuration: configuration("w", .command),
            command: .closeSession
        ),
        IOSFixedCommand(
            id: "reload",
            title: "Reload",
            configuration: configuration("r", .command),
            command: .reload(.normal)
        ),
        IOSFixedCommand(
            id: "force-reload",
            title: "Force Reload",
            configuration: configuration("r", [.command, .shift]),
            command: .reload(.force)
        ),
        IOSFixedCommand(
            id: "origin-reload",
            title: "Reload from Origin",
            configuration: configuration("r", [.command, .option]),
            command: .reload(.fromOrigin)
        ),
        IOSFixedCommand(
            id: "stop",
            title: "Stop Loading",
            configuration: configuration(".", .command),
            command: .stopLoading
        ),
        IOSFixedCommand(
            id: "find",
            title: "Find in Page",
            configuration: configuration("f", .command),
            command: .find(.show)
        ),
        IOSFixedCommand(
            id: "find-next",
            title: "Find Next",
            configuration: configuration("g", .command),
            command: .find(.next)
        ),
        IOSFixedCommand(
            id: "find-previous",
            title: "Find Previous",
            configuration: configuration("g", [.command, .shift]),
            command: .find(.previous)
        ),
        IOSFixedCommand(
            id: "location",
            title: "Open Location Bar",
            configuration: configuration("l", [.command, .shift]),
            command: .showLocationBar
        ),
        IOSFixedCommand(
            id: "settings",
            title: "Quiper Settings",
            configuration: configuration(",", [.command, .shift]),
            command: .showSettings
        ),
        IOSFixedCommand(
            id: "zoom-in",
            title: "Zoom In",
            configuration: configuration("=", .command),
            command: .zoom(.inStep)
        ),
        IOSFixedCommand(
            id: "zoom-out",
            title: "Zoom Out",
            configuration: configuration("-", .command),
            command: .zoom(.outStep)
        ),
        IOSFixedCommand(
            id: "zoom-reset",
            title: "Actual Size",
            configuration: configuration("0", [.command, .option]),
            command: .zoom(.reset)
        )
    ]

    private static func configuration(
        _ character: String,
        _ modifiers: ShortcutModifiers
    ) -> HotkeyConfiguration {
        HotkeyConfiguration(
            keyCode: ShortcutKeyMap.knownKeyCode(forCharacter: character),
            modifierFlags: modifiers.rawValue
        )
    }
}
