import Foundation
import Testing
@testable import Quiper

/// Covers how `qpr-version` reads the version of the app that owns the engine
/// helper, including when the helper is reached through a sandbox symlink.
@MainActor
struct EngineSandboxVersionCommandTests {

    private func makeAppBundle(
        in base: URL,
        shortVersion: String,
        buildNumber: String
    ) throws -> URL {
        let app = base.appendingPathComponent("Quiper.app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let macOS = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleShortVersionString": shortVersion,
            "CFBundleVersion": buildNumber
        ]
        let plist = try PropertyListSerialization.data(
            fromPropertyList: info,
            format: .xml,
            options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let executable = macOS.appendingPathComponent("QuiperEngineShell")
        try Data().write(to: executable)
        return executable
    }

    @Test func appVersion_ReadsTheOwningBundleThroughACommandSymlink() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let executable = try makeAppBundle(
            in: scratch.base,
            shortVersion: "9.8.7",
            buildNumber: "45"
        )
        let commandLink = scratch.base.appendingPathComponent("qpr-version")
        try FileManager.default.createSymbolicLink(
            atPath: commandLink.path,
            withDestinationPath: executable.path
        )

        #expect(EngineSandboxAppVersion.displayString(forExecutableURL: executable) == "9.8.7 (45)")
        #expect(EngineSandboxAppVersion.displayString(forExecutableURL: commandLink) == "9.8.7 (45)")
    }

    @Test func appVersion_ReturnsUnknownOutsideAnAppBundle() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let macOS = scratch.base.appendingPathComponent("Plain/Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let executable = macOS.appendingPathComponent("QuiperEngineShell")
        try Data().write(to: executable)

        #expect(EngineSandboxAppVersion.displayString(forExecutableURL: executable) == "Unknown")
    }

    @Test func appVersion_PrefersTheVersionInheritedFromTheLauncher() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let executable = scratch.base.appendingPathComponent("Plain/QuiperEngineShell")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data().write(to: executable)

        #expect(
            EngineSandboxAppVersion.displayString(
                inheritedVersion: "9.8.7 (45)",
                executableURL: executable
            ) == "9.8.7 (45)"
        )
        #expect(
            EngineSandboxAppVersion.displayString(
                inheritedVersion: "",
                executableURL: executable
            ) == "Unknown"
        )
    }
}
