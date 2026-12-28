import Foundation
import Testing
@testable import Quiper

/// Covers the helper commands linked into every engine sandbox's `bin`:
/// `qpr-` prefixed multicall links to one binary, pruning of stale links, and
/// dispatch by invocation name.
@MainActor
struct EngineSandboxCommandsTests {

    private func makeCommand(_ name: String, status: Int32 = 0) -> EngineSandboxCommand {
        EngineSandboxCommand(name: name) { _ in status }
    }

    private func makeExecutable(in base: URL, named name: String) throws -> URL {
        let url = base.appendingPathComponent(name)
        try Data().write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    private func installedLink(_ name: String, in layout: EngineSandboxLayout) -> URL {
        layout.binURL.appendingPathComponent(EngineSandboxCommands.installedName(for: name))
    }

    @Test func install_LinksEveryCommandWithQuiperPrefixToTheSingleBinary() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try layout.createDirectories()
        let executable = try makeExecutable(in: scratch.base, named: "QuiperEngineShell")
        let expectedDestination = EngineSandboxLayout.canonicalPath(of: executable.path)

        try EngineSandboxCommands.install(
            [makeCommand("alpha"), makeCommand("beta")],
            in: layout,
            executableURL: executable
        )

        let fileManager = FileManager.default
        for name in ["alpha", "beta"] {
            let link = installedLink(name, in: layout)
            #expect(
                try fileManager.destinationOfSymbolicLink(atPath: link.path) == expectedDestination
            )
            #expect(!fileManager.fileExists(atPath: layout.binURL.appendingPathComponent(name).path))
        }
    }

    @Test func install_IsIdempotentAndRetargetsMovedBinaryLinks() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try layout.createDirectories()
        let firstExecutable = try makeExecutable(in: scratch.base, named: "First")
        let secondExecutable = try makeExecutable(in: scratch.base, named: "Second")
        let commands = [makeCommand("alpha")]

        try EngineSandboxCommands.install(commands, in: layout, executableURL: firstExecutable)
        try EngineSandboxCommands.install(commands, in: layout, executableURL: firstExecutable)
        try EngineSandboxCommands.install(commands, in: layout, executableURL: secondExecutable)

        let link = installedLink("alpha", in: layout)
        #expect(
            try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
                == EngineSandboxLayout.canonicalPath(of: secondExecutable.path)
        )
    }

    @Test func install_ReplacesABrokenSymlinkForARegisteredCommand() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try layout.createDirectories()
        let executable = try makeExecutable(in: scratch.base, named: "QuiperEngineShell")
        let link = installedLink("alpha", in: layout)
        try FileManager.default.createSymbolicLink(
            atPath: link.path,
            withDestinationPath: scratch.base.appendingPathComponent("missing").path
        )

        try EngineSandboxCommands.install(
            [makeCommand("alpha")],
            in: layout,
            executableURL: executable
        )

        #expect(
            try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
                == EngineSandboxLayout.canonicalPath(of: executable.path)
        )
    }

    @Test func install_PrunesStaleQuiperLinksAndKeepsOtherBinEntries() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try layout.createDirectories()
        let executable = try makeExecutable(in: scratch.base, named: "QuiperEngineShell")
        let otherTool = try makeExecutable(in: scratch.base, named: "other-tool")
        let commands = [makeCommand("alpha"), makeCommand("beta")]
        try EngineSandboxCommands.install(commands, in: layout, executableURL: executable)

        let fileManager = FileManager.default
        let staleLink = installedLink("stale", in: layout)
        try fileManager.createSymbolicLink(
            atPath: staleLink.path,
            withDestinationPath: executable.path
        )
        let unmanagedLink = layout.binURL.appendingPathComponent("helper-alias")
        try fileManager.createSymbolicLink(
            atPath: unmanagedLink.path,
            withDestinationPath: executable.path
        )
        let userLink = layout.binURL.appendingPathComponent("user-tool")
        try fileManager.createSymbolicLink(
            atPath: userLink.path,
            withDestinationPath: otherTool.path
        )
        let userFile = layout.binURL.appendingPathComponent("notes")
        try Data("keep".utf8).write(to: userFile)

        try EngineSandboxCommands.install([makeCommand("alpha")], in: layout, executableURL: executable)

        #expect(fileManager.fileExists(atPath: installedLink("alpha", in: layout).path))
        #expect(!fileManager.fileExists(atPath: installedLink("beta", in: layout).path))
        #expect(!fileManager.fileExists(atPath: staleLink.path))
        #expect(fileManager.fileExists(atPath: unmanagedLink.path))
        #expect(fileManager.fileExists(atPath: userLink.path))
        #expect(try Data(contentsOf: userFile) == Data("keep".utf8))
    }

    @Test func install_SkipsARegularFileAndStillLinksOtherCommands() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try layout.createDirectories()
        let executable = try makeExecutable(in: scratch.base, named: "QuiperEngineShell")
        let occupied = installedLink("alpha", in: layout)
        try Data("user script".utf8).write(to: occupied)

        let skipped = try EngineSandboxCommands.install(
            [makeCommand("alpha"), makeCommand("beta")],
            in: layout,
            executableURL: executable
        )
        #expect(skipped == [occupied])
        #expect(try Data(contentsOf: occupied) == Data("user script".utf8))
        #expect(
            try FileManager.default.destinationOfSymbolicLink(
                atPath: installedLink("beta", in: layout).path
            ) == EngineSandboxLayout.canonicalPath(of: executable.path)
        )
    }

    @Test func install_RejectsInvalidAndDuplicateCommandNames() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        let executable = try makeExecutable(in: scratch.base, named: "QuiperEngineShell")

        for invalidName in [
            "", ".hidden", "..", "two/parts", "with space", "qpr-already-prefixed"
        ] {
            #expect(throws: EngineSandboxCommands.InstallationError.invalidCommandName(invalidName)) {
                try EngineSandboxCommands.install(
                    [makeCommand(invalidName)],
                    in: layout,
                    executableURL: executable
                )
            }
        }
        #expect(throws: EngineSandboxCommands.InstallationError.duplicateCommandName("qpr-dup")) {
            try EngineSandboxCommands.install(
                [makeCommand("dup"), makeCommand("dup")],
                in: layout,
                executableURL: executable
            )
        }
    }

    @Test func productionCommands_InstallWithThePrefixAndHaveUniqueNames() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try layout.createDirectories()
        let executable = try makeExecutable(in: scratch.base, named: EngineSandboxCommands.launcherName)

        try EngineSandboxCommands.install(in: layout, executableURL: executable)

        let installedNames = EngineSandboxCommands.all.map {
            EngineSandboxCommands.installedName(for: $0.name)
        }
        #expect(Set(installedNames).count == installedNames.count)
        #expect(installedNames.contains("qpr-version"))
        let expectedDestination = EngineSandboxLayout.canonicalPath(of: executable.path)
        for installedName in installedNames {
            let link = layout.binURL.appendingPathComponent(installedName)
            #expect(
                try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
                    == expectedDestination
            )
        }
    }

    @Test func command_RequiresThePrefixAndPassesArgumentsToTheHandler() {
        let commands = [
            EngineSandboxCommand(name: "first") { arguments in Int32(arguments.count) },
            EngineSandboxCommand(name: "second") { _ in 7 }
        ]

        let command = EngineSandboxCommands.command(named: "qpr-first", in: commands)
        #expect(command?.run(["one", "two"]) == 2)
        #expect(EngineSandboxCommands.command(named: "qpr-second", in: commands)?.run([]) == 7)
        #expect(EngineSandboxCommands.command(named: "first", in: commands) == nil)
        #expect(EngineSandboxCommands.command(named: "qpr-missing", in: commands) == nil)
        #expect(EngineSandboxCommands.command(named: "qpr-version")?.name == "version")
    }
}
