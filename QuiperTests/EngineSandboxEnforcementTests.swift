import Foundation
import Testing
@testable import Quiper

/// Runs the rendered profiles through the real `sandbox-exec` so the kernel,
/// not only the SBPL text, is checked, and launches the embedded helper to
/// check the environment the shell it starts with actually sees.
@MainActor
struct EngineSandboxEnforcementTests {

    @Test func localhostOnlyProfile_AllowsUnixSocketsAndLocalhostButBlocksExternalTCP() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        let profile = EngineSandboxProfile.text(
            layout: layout,
            outbound: .localhostOnly,
            userTemporaryDirectory: EngineSandboxUserTemporaryDirectory.path()
        )
        let profileURL = scratch.base.appendingPathComponent("profile.sb")
        try profile.write(to: profileURL, atomically: true, encoding: .utf8)

        // Kept short to fit AF_UNIX's 104-byte path limit. Nothing binds it.
        let missingSocketPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("quiper-probe-\(UUID().uuidString.prefix(8)).sock").path
        let probe = """
        import socket, sys
        def attempt(label, family, address):
            connection = socket.socket(family)
            connection.settimeout(2)
            try:
                connection.connect(address)
                print(label + "=connected")
            except OSError as error:
                print(label + "=errno" + str(error.errno))
        attempt("unix", socket.AF_UNIX, sys.argv[1])
        attempt("localhost", socket.AF_INET, ("127.0.0.1", 9))
        attempt("external", socket.AF_INET, ("1.1.1.1", 443))
        """
        let result = try runProcess(
            executablePath: "/usr/bin/sandbox-exec",
            arguments: ["-f", profileURL.path, "/usr/bin/python3", "-c", probe, missingSocketPath]
        )

        #expect(result.status == 0, "sandbox-exec failed: \(result.standardError)")
        // A missing unix socket path is ENOENT (allowed) or EPERM (blocked).
        #expect(result.standardOutput.contains("unix=errno2"), "\(result.standardOutput)")
        // Nothing listens on port 9, so an allowed connect is refused.
        #expect(result.standardOutput.contains("localhost=errno61"), "\(result.standardOutput)")
        // The kernel refuses before a packet leaves the Mac.
        #expect(result.standardOutput.contains("external=errno1"), "\(result.standardOutput)")
    }

    @Test func helper_StartsWithTheConstructedPath() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let helperURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/QuiperEngineShell")
        #expect(
            FileManager.default.isExecutableFile(atPath: helperURL.path),
            "the app bundle must embed QuiperEngineShell at \(helperURL.path)"
        )

        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try layout.createDirectories()
        let staleLink = layout.binURL.appendingPathComponent(
            EngineSandboxCommands.installedName(for: "stale-command")
        )
        try FileManager.default.createSymbolicLink(
            atPath: staleLink.path,
            withDestinationPath: helperURL.path
        )

        let result = try runProcess(
            executablePath: helperURL.path,
            arguments: [
                "--engine-directory", scratch.engine.path,
                "--shell", "/bin/zsh",
                "--outbound", "any"
            ],
            standardInput: """
            print -r -- "$PATH"
            print -r -- "$(qpr-version)"
            cat <<EOF
            heredoc-ok
            EOF
            exit
            """
        )

        #expect(result.status == 0, "helper failed: \(result.standardError)")
        let expected = EngineSandboxEnvironment.path(
            sandboxBin: layout.binURL.path,
            hostEntries: EngineSandboxHostPath.entries()
        )
        let outputLines = result.standardOutput
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(outputLines.first == expected, "\(result.standardOutput)")
        #expect(outputLines.contains("heredoc-ok"), "\(result.standardOutput)")
        #expect(outputLines.contains(Bundle.main.versionDisplayString), "\(result.standardOutput)")
        #expect(!FileManager.default.fileExists(atPath: staleLink.path))
        let helperDestination = EngineSandboxLayout.canonicalPath(of: helperURL.path)
        for command in EngineSandboxCommands.all {
            let link = layout.binURL.appendingPathComponent(
                EngineSandboxCommands.installedName(for: command.name)
            )
            #expect(
                try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == helperDestination
            )
        }
    }

    private func runProcess(
        executablePath: String,
        arguments: [String],
        standardInput: String = ""
    ) throws -> (status: Int32, standardOutput: String, standardError: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        try process.run()
        inputPipe.fileHandleForWriting.write(Data(standardInput.utf8))
        inputPipe.fileHandleForWriting.closeFile()
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (
            process.terminationStatus,
            String(decoding: outputData, as: UTF8.self),
            String(decoding: errorData, as: UTF8.self)
        )
    }
}
