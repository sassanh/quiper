import Foundation

/// A helper reachable under a symlink to the single `QuiperEngineShell`
/// binary, which selects the command from its invocation name.
struct EngineSandboxCommand {
    typealias Handler = @MainActor (_ arguments: [String]) -> Int32

    let name: String
    let run: Handler
}

/// Installs symlinks in each engine's `sandbox/bin` pointing at the app's
/// helper binary. One binary keeps sandbox entries in sync across app
/// updates, and the `qpr-` prefix keeps them from shadowing PATH tools.
enum EngineSandboxCommands {
    static let launcherName = "QuiperEngineShell"
    static let commandPrefix = "qpr-"

    static let all: [EngineSandboxCommand] = [
        .version
    ]

    static func installedName(for name: String) -> String {
        commandPrefix + name
    }

    static func command(named name: String) -> EngineSandboxCommand? {
        command(named: name, in: all)
    }

    static func command(named name: String, in commands: [EngineSandboxCommand]) -> EngineSandboxCommand? {
        commands.first { installedName(for: $0.name) == name }
    }

    enum InstallationError: LocalizedError, Equatable {
        case invalidCommandName(String)
        case duplicateCommandName(String)

        var errorDescription: String? {
            switch self {
            case .invalidCommandName(let name):
                return "\"\(name)\" is not a valid command name"
            case .duplicateCommandName(let name):
                return "command \"\(name)\" is registered more than once"
            }
        }
    }

    /// Links every command in `commands` into `layout.binURL` with the `qpr-`
    /// prefix, retargets links whose binary moved, and removes stale Quiper
    /// links. Returns paths occupied by files the user created, which are
    /// left untouched so one collision cannot block the whole set.
    @discardableResult
    static func install(
        _ commands: [EngineSandboxCommand] = all,
        in layout: EngineSandboxLayout,
        executableURL: URL
    ) throws -> [URL] {
        let installedNames = try validatedInstalledNames(of: commands)
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: layout.binURL, withIntermediateDirectories: true)
        let destinationPath = EngineSandboxLayout.canonicalPath(of: executableURL.path)
        var skipped: [URL] = []
        for installedName in installedNames {
            let linkURL = layout.binURL.appendingPathComponent(installedName, isDirectory: false)
            if !installLink(at: linkURL, destinationPath: destinationPath, in: layout.binURL) {
                skipped.append(linkURL)
            }
        }
        try removeStaleLinks(
            in: layout.binURL,
            keeping: Set(installedNames),
            executableName: URL(fileURLWithPath: destinationPath).lastPathComponent
        )
        return skipped
    }

    private static func validatedInstalledNames(of commands: [EngineSandboxCommand]) throws -> [String] {
        var installedNames: [String] = []
        var seen: Set<String> = []
        for command in commands {
            let name = command.name
            guard !name.isEmpty,
                  !name.hasPrefix("."),
                  !name.hasPrefix(commandPrefix),
                  !name.contains("/"),
                  !name.contains("\0"),
                  !name.contains(where: \.isWhitespace) else {
                throw InstallationError.invalidCommandName(name)
            }
            let installedName = installedName(for: name)
            guard seen.insert(installedName).inserted else {
                throw InstallationError.duplicateCommandName(installedName)
            }
            installedNames.append(installedName)
        }
        return installedNames
    }

    private static func installLink(at linkURL: URL, destinationPath: String, in directoryURL: URL) -> Bool {
        let fileManager = FileManager.default
        if let currentDestination = try? fileManager.destinationOfSymbolicLink(atPath: linkURL.path) {
            if resolvedDestination(currentDestination, relativeTo: directoryURL) == destinationPath {
                return true
            }
            try? fileManager.removeItem(at: linkURL)
        } else if fileManager.fileExists(atPath: linkURL.path) {
            return false
        }
        return (try? fileManager.createSymbolicLink(
            atPath: linkURL.path,
            withDestinationPath: destinationPath
        )) != nil
    }

    private static func removeStaleLinks(
        in directoryURL: URL,
        keeping names: Set<String>,
        executableName: String
    ) throws {
        let fileManager = FileManager.default
        let entries = try fileManager.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil,
            options: []
        )
        for entry in entries where !names.contains(entry.lastPathComponent) {
            guard entry.lastPathComponent.hasPrefix(commandPrefix),
                  let destination = try? fileManager.destinationOfSymbolicLink(atPath: entry.path),
                  URL(fileURLWithPath: destination).lastPathComponent == executableName else {
                continue
            }
            try fileManager.removeItem(at: entry)
        }
    }

    private static func resolvedDestination(_ destination: String, relativeTo directoryURL: URL) -> String {
        let path: String
        if destination.hasPrefix("/") {
            path = destination
        } else {
            path = directoryURL.appendingPathComponent(destination).path
        }
        return EngineSandboxLayout.canonicalPath(of: path)
    }
}
