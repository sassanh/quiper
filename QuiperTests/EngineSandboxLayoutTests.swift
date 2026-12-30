import Foundation
import Testing
@testable import Quiper

/// Covers the engine sandbox layout and the environment its shell starts
/// with: one root under the engine directory, canonical paths Seatbelt can
/// match, and an environment that points into the sandbox without inheriting
/// the host's.
@MainActor
struct EngineSandboxLayoutTests {

    @Test func layout_PlacesEveryDirectoryUnderTheSandboxRoot() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }

        let layout = EngineSandboxLayout.layout(in: scratch.engine)

        #expect(layout.rootURL.lastPathComponent == "sandbox")
        #expect(layout.rootURL.deletingLastPathComponent().lastPathComponent == "engine")
        #expect(layout.binURL == layout.rootURL.appendingPathComponent("bin", isDirectory: true))
        #expect(layout.libURL == layout.rootURL.appendingPathComponent("lib", isDirectory: true))
        #expect(layout.etcURL == layout.rootURL.appendingPathComponent("etc", isDirectory: true))
        #expect(layout.tmpURL == layout.rootURL.appendingPathComponent("tmp", isDirectory: true))
        #expect(layout.homeURL == layout.rootURL.appendingPathComponent("home", isDirectory: true))
        #expect(layout.downloadsURL == layout.homeURL.appendingPathComponent("Downloads", isDirectory: true))
        #expect(layout.legacyDownloadsURL == layout.engineDirectoryURL.appendingPathComponent("Downloads", isDirectory: true))
        for directory in layout.directories.dropFirst() {
            #expect(directory.path.hasPrefix(layout.rootURL.path + "/"))
        }
    }

    @Test func layout_ResolvesSymlinksAllTheWayThrough() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let link = scratch.base.appendingPathComponent("engine-link", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: scratch.engine)

        let throughLink = EngineSandboxLayout.layout(in: link)
        let direct = EngineSandboxLayout.layout(in: scratch.engine)

        #expect(throughLink == direct)
        #expect(!throughLink.engineDirectoryURL.path.contains("engine-link"))
    }

    /// Foundation's `resolvingSymlinksInPath()` leaves `/var` and `/tmp`
    /// unexpanded; Seatbelt compares the kernel vnode path, which keeps the
    /// `/private` prefix. The canonical path must carry it.
    @Test func canonicalPath_KeepsThePrivatePrefixSeatbeltMatches() {
        #expect(EngineSandboxLayout.canonicalPath(of: "/tmp") == "/private/tmp")
        #expect(EngineSandboxLayout.canonicalPath(of: "/private/tmp") == "/private/tmp")
    }

    @Test func canonicalPath_JoinsMissingComponentsWithoutDoublingTheRootSlash() {
        let missingRoot = "/QuiperMissing-\(UUID().uuidString)"
        let missingChild = missingRoot + "/Allowed"
        #expect(EngineSandboxLayout.canonicalPath(of: missingRoot) == missingRoot)
        #expect(EngineSandboxLayout.canonicalPath(of: missingChild) == missingChild)

        let missingTemporary = "/tmp/quiper-missing-\(UUID().uuidString)/child"
        #expect(EngineSandboxLayout.canonicalPath(of: missingTemporary) == "/private" + missingTemporary)
    }

    @Test func createDirectories_CreatesTheWholeTree() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)

        try layout.createDirectories()

        var isDirectory: ObjCBool = false
        for directory in layout.directories {
            #expect(FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory))
            #expect(isDirectory.boolValue)
        }
    }

    @Test func createDirectories_RefusesAMissingEngineDirectory() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let missing = scratch.base.appendingPathComponent("locked-engine", isDirectory: true)
        let layout = EngineSandboxLayout.layout(in: missing)

        #expect(throws: EngineSandboxLayout.CreationError.self) {
            try layout.createDirectories()
        }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }
}

/// Covers the environment a jailed shell starts with.
@MainActor
struct EngineSandboxEnvironmentTests {

    @Test func environment_PointsHomeTempAndPathIntoTheSandbox() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)

        let variables = EngineSandboxEnvironment.variables(
            layout: layout,
            userName: "tester",
            shellPath: "/bin/zsh",
            carryingOver: [:],
            hostPathEntries: ["/opt/custom/bin", "/usr/bin", "/bin"]
        )

        #expect(variables["HOME"] == layout.homeURL.path)
        #expect(variables["PWD"] == layout.homeURL.path)
        #expect(variables["TMPDIR"] == layout.tmpURL.path)
        #expect(variables["TMPPREFIX"] == layout.tmpURL.appendingPathComponent("zsh").path)
        #expect(variables["USER"] == "tester")
        #expect(variables["LOGNAME"] == "tester")
        #expect(variables["SHELL"] == "/bin/zsh")
        #expect(variables["PATH"] == "\(layout.binURL.path):/opt/custom/bin:/usr/bin:/bin")
        #expect(variables[EngineSandboxAppVersion.environmentVariableName] == nil)

        let withVersion = EngineSandboxEnvironment.variables(
            layout: layout,
            userName: "tester",
            shellPath: "/bin/zsh",
            carryingOver: [:],
            appVersion: "9.8.7 (45)",
            hostPathEntries: ["/usr/bin", "/bin"]
        )
        #expect(withVersion[EngineSandboxAppVersion.environmentVariableName] == "9.8.7 (45)")
    }

    @Test func environment_CarriesTheTerminalVariablesAndDropsTheHosts() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)

        let variables = EngineSandboxEnvironment.variables(
            layout: layout,
            userName: "tester",
            shellPath: "/bin/zsh",
            carryingOver: [
                "TERM": "xterm-ghostty",
                "COLORTERM": "truecolor",
                "LANG": "de_DE.UTF-8",
                "SSH_AUTH_SOCK": "/tmp/agent.sock",
                "DYLD_INSERT_LIBRARIES": "/tmp/evil.dylib",
                "XPC_SERVICE_NAME": "app.sassanh.quiper.Quiper",
                "TMPDIR": "/var/folders/elsewhere/T/"
            ]
        )

        #expect(variables["TERM"] == "xterm-ghostty")
        #expect(variables["COLORTERM"] == "truecolor")
        #expect(variables["LANG"] == "de_DE.UTF-8")
        #expect(variables["SSH_AUTH_SOCK"] == "/tmp/agent.sock")
        #expect(variables["DYLD_INSERT_LIBRARIES"] == nil)
        #expect(variables["XPC_SERVICE_NAME"] == nil)
        #expect(variables["TMPDIR"] == layout.tmpURL.path)
    }

    @Test func environment_FallsBackWhenTheCallerHasNoTermOrLanguage() {
        let layout = EngineSandboxLayout.layout(in: URL(fileURLWithPath: "/tmp/engine"))
        let variables = EngineSandboxEnvironment.variables(
            layout: layout,
            userName: "tester",
            shellPath: "/bin/zsh",
            carryingOver: ["TERM": "", "LANG": ""]
        )

        #expect(variables["TERM"] == EngineSandboxEnvironment.fallbackTerm)
        #expect(variables["LANG"] == EngineSandboxEnvironment.fallbackLanguage)
    }

    @Test func path_PutsSandboxBinFirstAndDropsDuplicateHostEntries() {
        #expect(
            EngineSandboxEnvironment.path(
                sandboxBin: "/engine/sandbox/bin",
                hostEntries: ["/usr/bin", "/engine/sandbox/bin", "/bin", "/usr/bin"]
            ) == "/engine/sandbox/bin:/usr/bin:/bin"
        )
    }
}

/// Covers reading the host Mac's path files the way `path_helper` does.
@MainActor
struct EngineSandboxHostPathTests {

    @Test func entries_ReadsPathsFileThenNamedFilesInTheDirectory() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let pathsFile = scratch.base.appendingPathComponent("paths")
        let pathsDirectory = scratch.base.appendingPathComponent("paths.d", isDirectory: true)
        try FileManager.default.createDirectory(at: pathsDirectory, withIntermediateDirectories: true)
        try Data("/usr/bin\n/bin\n".utf8).write(to: pathsFile)
        try Data("/opt/tools/bin\n".utf8).write(to: pathsDirectory.appendingPathComponent("20-tools"))
        try Data("# comment\n/usr/local/bin\n".utf8).write(to: pathsDirectory.appendingPathComponent("10-local"))

        let entries = EngineSandboxHostPath.entries(
            pathsFile: pathsFile,
            pathsDirectory: pathsDirectory
        )

        #expect(entries == ["/usr/bin", "/bin", "/usr/local/bin", "/opt/tools/bin"])
    }

    @Test func entries_FallsBackWhenTheHostHasNoPathFiles() {
        let missing = URL(fileURLWithPath: "/tmp/quiper-missing-paths-\(UUID().uuidString)")
        #expect(
            EngineSandboxHostPath.entries(pathsFile: missing, pathsDirectory: missing)
                == EngineSandboxHostPath.fallbackEntries
        )
    }
}
