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
            inbound: .none,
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

    @Test func outboundNoneProfile_BlocksAllOutboundIPButKeepsUnixSocketsReachable() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        let profile = EngineSandboxProfile.text(
            layout: layout,
            inbound: .none,
            outbound: .none,
            userTemporaryDirectory: EngineSandboxUserTemporaryDirectory.path()
        )
        let profileURL = scratch.base.appendingPathComponent("profile.sb")
        try profile.write(to: profileURL, atomically: true, encoding: .utf8)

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
        // Unix sockets are still reachable; the missing path yields ENOENT.
        #expect(result.standardOutput.contains("unix=errno2"), "\(result.standardOutput)")
        // Both localhost and external IP connects are refused by the profile.
        #expect(result.standardOutput.contains("localhost=errno1"), "\(result.standardOutput)")
        #expect(result.standardOutput.contains("external=errno1"), "\(result.standardOutput)")
    }

    @Test func inboundModes_ControlBindingInTheProfile() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        let probe = """
        import socket
        listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        try:
            listener.bind(("127.0.0.1", 0))
            print("bind=ok")
        except OSError as error:
            print("bind=errno" + str(error.errno))
        """
        for (inbound, expected) in [(EngineSandboxInbound.none, "bind=errno1"), (.any, "bind=ok")] {
            let profile = EngineSandboxProfile.text(
                layout: layout,
                inbound: inbound,
                outbound: .anyIP,
                userTemporaryDirectory: EngineSandboxUserTemporaryDirectory.path()
            )
            let profileURL = scratch.base.appendingPathComponent("profile-\(inbound.rawValue).sb")
            try profile.write(to: profileURL, atomically: true, encoding: .utf8)

            let result = try runProcess(
                executablePath: "/usr/bin/sandbox-exec",
                arguments: ["-f", profileURL.path, "/usr/bin/python3", "-c", probe]
            )

            #expect(result.status == 0, "sandbox-exec failed: \(result.standardError)")
            #expect(result.standardOutput.contains(expected), "\(inbound.rawValue): \(result.standardOutput)")
        }
    }

    @Test func filesystemPolicy_AllowsNestedExceptionsAndSeparatesReadFromWrite() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        let probeRoot = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent("quiper-file-policy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: probeRoot) }
        let allowedDirectory = probeRoot.appendingPathComponent("allowed", isDirectory: true)
        let blockedDirectory = probeRoot.appendingPathComponent("blocked", isDirectory: true)
        try FileManager.default.createDirectory(at: allowedDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: blockedDirectory, withIntermediateDirectories: true)
        try Data("readable".utf8).write(to: allowedDirectory.appendingPathComponent("read.txt"))
        try Data("secret".utf8).write(to: blockedDirectory.appendingPathComponent("secret.txt"))

        let canonicalProbeRoot = EngineSandboxLayout.canonicalPath(of: probeRoot.path)
        let canonicalBlocked = EngineSandboxLayout.canonicalPath(of: blockedDirectory.path)
        let probeRule = EngineSandboxFileRule(
            path: canonicalProbeRoot,
            children: [EngineSandboxFileRule(path: canonicalBlocked)]
        )
        let defaults = EngineSandboxFileAccessDefaults(
            sandboxRoot: EngineSandboxLayout.canonicalPath(of: layout.rootURL.path),
            userTemporaryDirectory: EngineSandboxUserTemporaryDirectory.path()
        )
        var readRules = defaults.defaultTree(for: .readData).rules
        readRules.append(probeRule)
        var writeRules = defaults.defaultTree(for: .writeData).rules
        writeRules.append(probeRule)
        let configuration = EngineSandboxFileAccessConfiguration(entries: [
            .readData: .independent(EngineSandboxFileTree(rules: readRules)),
            .writeData: .independent(EngineSandboxFileTree(rules: writeRules))
        ])
        let profile = EngineSandboxProfile.text(
            layout: layout,
            inbound: .none,
            outbound: .anyIP,
            userTemporaryDirectory: EngineSandboxUserTemporaryDirectory.path(),
            fileAccess: configuration
        )
        let profileURL = scratch.base.appendingPathComponent("filesystem-profile.sb")
        try profile.write(to: profileURL, atomically: true, encoding: .utf8)

        let probe = """
        import os, sys
        allowed, blocked = sys.argv[1], sys.argv[2]
        attempts = [
            ("read_allowed", os.path.join(allowed, "read.txt"), "r"),
            ("read_blocked", os.path.join(blocked, "secret.txt"), "r"),
            ("write_allowed", os.path.join(allowed, "created.txt"), "w"),
            ("write_blocked", os.path.join(blocked, "created.txt"), "w"),
        ]
        for label, path, mode in attempts:
            try:
                with open(path, mode) as file:
                    if mode == "r":
                        file.read()
                    else:
                        file.write("written")
                print(label + "=ok")
            except OSError as error:
                print(label + "=errno" + str(error.errno))
        """
        let result = try runProcess(
            executablePath: "/usr/bin/sandbox-exec",
            arguments: [
                "-f", profileURL.path,
                "/usr/bin/python3", "-c", probe,
                canonicalProbeRoot + "/allowed",
                canonicalProbeRoot + "/blocked"
            ]
        )

        #expect(result.status == 0, "sandbox-exec failed: \(result.standardError)")
        #expect(result.standardOutput.contains("read_allowed=ok"), "\(result.standardOutput)")
        #expect(result.standardOutput.contains("read_blocked=errno1"), "\(result.standardOutput)")
        #expect(result.standardOutput.contains("write_allowed=ok"), "\(result.standardOutput)")
        #expect(result.standardOutput.contains("write_blocked=errno1"), "\(result.standardOutput)")
        #expect(FileManager.default.fileExists(atPath: allowedDirectory.appendingPathComponent("created.txt").path))
        #expect(!FileManager.default.fileExists(atPath: blockedDirectory.appendingPathComponent("created.txt").path))
    }

    @Test func helper_PrintProfileUsesFilesystemPolicy() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let helperURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/QuiperEngineShell")
        #expect(
            FileManager.default.isExecutableFile(atPath: helperURL.path),
            "the app bundle must embed QuiperEngineShell at \(helperURL.path)"
        )
        let policy = """
        {"file-read-data":{"rules":[{"path":"/QuiperTest/Allowed","children":[{"path":"/QuiperTest/Allowed/Private"}]}]}}
        """
        let result = try runProcess(
            executablePath: helperURL.path,
            arguments: [
                "--engine-directory", scratch.engine.path,
                "--filesystem-policy", policy,
                "--print-profile"
            ]
        )

        #expect(result.status == 0, "helper failed: \(result.standardError)")
        #expect(result.standardOutput.contains("(deny file-read-data)"))
        #expect(result.standardOutput.contains("(allow file-read-data (subpath \"/QuiperTest/Allowed\"))"))
        #expect(result.standardOutput.contains("(deny file-read-data (subpath \"/QuiperTest/Allowed/Private\"))"))
        #expect(result.standardOutput.contains("(allow file-read-metadata (subpath \"/QuiperTest/Allowed\"))"))
        #expect(result.standardOutput.contains("(deny file-write*)"))
    }

    @Test func helper_RejectsMalformedFilesystemPolicy() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let helperURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/QuiperEngineShell")
        let result = try runProcess(
            executablePath: helperURL.path,
            arguments: [
                "--engine-directory", scratch.engine.path,
                "--filesystem-policy", "not-json",
                "--print-profile"
            ]
        )

        #expect(result.status == 64)
        #expect(result.standardError.contains("--filesystem-policy is not a valid file access configuration"))
    }

    @Test func helper_PrintProfileUsesSelectedNetworkModes() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let helperURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/QuiperEngineShell")
        #expect(
            FileManager.default.isExecutableFile(atPath: helperURL.path),
            "the app bundle must embed QuiperEngineShell at \(helperURL.path)"
        )

        let listeningWithLocalhostOutbound = try runProcess(
            executablePath: helperURL.path,
            arguments: [
                "--engine-directory", scratch.engine.path,
                "--inbound", "any",
                "--outbound", "localhost",
                "--print-profile"
            ]
        )
        #expect(
            listeningWithLocalhostOutbound.status == 0,
            "helper failed: \(listeningWithLocalhostOutbound.standardError)"
        )
        #expect(!listeningWithLocalhostOutbound.standardOutput.contains("network-bind"))
        #expect(!listeningWithLocalhostOutbound.standardOutput.contains("network-inbound"))
        #expect(
            listeningWithLocalhostOutbound.standardOutput.contains(
                "(deny network-outbound (remote ip \"*:*\"))"
            )
        )
        #expect(
            listeningWithLocalhostOutbound.standardOutput.contains(
                "(allow network-outbound (remote ip \"localhost:*\"))"
            )
        )

        let fullyClosed = try runProcess(
            executablePath: helperURL.path,
            arguments: [
                "--engine-directory", scratch.engine.path,
                "--inbound", "none",
                "--outbound", "none",
                "--print-profile"
            ]
        )
        #expect(fullyClosed.status == 0, "helper failed: \(fullyClosed.standardError)")
        #expect(fullyClosed.standardOutput.contains("(deny network-inbound (local ip \"*:*\"))"))
        #expect(fullyClosed.standardOutput.contains("(deny network-outbound (remote ip \"*:*\"))"))
        #expect(!fullyClosed.standardOutput.contains("(allow network-outbound"))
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
