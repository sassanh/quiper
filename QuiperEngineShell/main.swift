import Foundation

/// Launches an engine's shell inside its Seatbelt sandbox.
///
/// Quiper's terminal surface does not spawn the user's shell directly: it
/// spawns this helper, which creates the engine's sandbox layout, applies the
/// filesystem and network profile, points `HOME`, `TMPDIR`, and `PATH` into
/// the sandbox, and execs the shell. The helper process becomes the shell, so
/// the PTY child is one process and the profile covers everything it forks.
///
/// The same binary is also every engine helper command: each command name in
/// `sandbox/bin` is a symlink back to this executable, and the invocation
/// name selects the command before shell parsing begins.

private let usageText = """
usage: QuiperEngineShell --engine-directory <path> [options]

options:
  --inbound none|any             Inbound network scope (default: none)
  --outbound none|localhost|any  Outbound network scope (default: any)
  --filesystem-policy <json>     File access overrides (default: built-in baseline)
  --shell <path>                 Shell to launch (default: your login shell)
  --print-profile                Print the Seatbelt profile and exit
"""

private enum ExitCode {
    static let failure: Int32 = 1
    static let usage: Int32 = 64
}

private func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

private func logWarning(_ message: String) {
    FileHandle.standardError.write(Data(("warning: \(message)\n").utf8))
}

private func loginShellPath() -> String {
    if let shellPointer = getpwuid(getuid())?.pointee.pw_shell {
        let shell = String(cString: shellPointer)
        if !shell.isEmpty {
            return shell
        }
    }
    return "/bin/zsh"
}

private func loginUserName() -> String {
    if let namePointer = getpwuid(getuid())?.pointee.pw_name {
        let name = String(cString: namePointer)
        if !name.isEmpty {
            return name
        }
    }
    return NSUserName()
}

private func applyEnvironment(_ variables: [String: String]) {
    for name in ProcessInfo.processInfo.environment.keys {
        unsetenv(name)
    }
    for (name, value) in variables {
        setenv(name, value, 1)
    }
}

private func execShell(_ sandboxExecPath: String, profile: String, shellPath: String) -> Never {
    // No `-l`: a login shell runs `/etc/zprofile`, whose `path_helper`
    // rebuilds PATH from the system lists and appends the helper's entries,
    // pushing `sandbox/bin` and Homebrew to the end. The jailed home starts
    // empty and has no dotfiles to repair PATH; the helper's environment is
    // the one source of truth.
    let arguments = [sandboxExecPath, "-p", profile, shellPath]
    var cArguments: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) }
    cArguments.append(nil)
    execv(sandboxExecPath, &cArguments)
    fail("could not exec \(sandboxExecPath): \(String(cString: strerror(errno)))", code: ExitCode.failure)
}

@MainActor
private func run() -> Int32 {
    let invocationName = URL(fileURLWithPath: CommandLine.arguments[0]).lastPathComponent
    if invocationName != EngineSandboxCommands.launcherName {
        guard let command = EngineSandboxCommands.command(named: invocationName) else {
            fail("unknown command \(invocationName)\n\(usageText)", code: ExitCode.usage)
        }
        return command.run(Array(CommandLine.arguments.dropFirst()))
    }

    var engineDirectoryPath: String?
    var inbound = EngineSandboxInbound.none
    var outbound = EngineSandboxOutbound.anyIP
    var fileAccess = EngineSandboxFileAccessConfiguration()
    var shellPath: String?
    var printsProfileOnly = false

    var arguments = Array(CommandLine.arguments.dropFirst())
    while !arguments.isEmpty {
        let argument = arguments.removeFirst()
        switch argument {
        case "--engine-directory":
            guard let value = arguments.first else {
                fail("--engine-directory needs a path\n\(usageText)", code: ExitCode.usage)
            }
            arguments.removeFirst()
            engineDirectoryPath = value
        case "--inbound":
            guard let value = arguments.first, let parsed = EngineSandboxInbound(rawValue: value) else {
                fail("--inbound must be \"none\" or \"any\"\n\(usageText)", code: ExitCode.usage)
            }
            arguments.removeFirst()
            inbound = parsed
        case "--outbound":
            guard let value = arguments.first, let parsed = EngineSandboxOutbound(rawValue: value) else {
                fail("--outbound must be \"none\", \"localhost\", or \"any\"\n\(usageText)", code: ExitCode.usage)
            }
            arguments.removeFirst()
            outbound = parsed
        case "--filesystem-policy":
            guard let value = arguments.first else {
                fail("--filesystem-policy needs a JSON configuration\n\(usageText)", code: ExitCode.usage)
            }
            arguments.removeFirst()
            do {
                fileAccess = try JSONDecoder().decode(
                    EngineSandboxFileAccessConfiguration.self,
                    from: Data(value.utf8)
                )
            } catch {
                fail(
                    "--filesystem-policy is not a valid file access configuration: \(error.localizedDescription)",
                    code: ExitCode.usage
                )
            }
        case "--shell":
            guard let value = arguments.first else {
                fail("--shell needs a path\n\(usageText)", code: ExitCode.usage)
            }
            arguments.removeFirst()
            shellPath = value
        case "--print-profile":
            printsProfileOnly = true
        case "--help", "-h":
            print(usageText)
            return 0
        default:
            fail("unexpected argument \(argument)\n\(usageText)", code: ExitCode.usage)
        }
    }

    guard let engineDirectoryPath else {
        fail("--engine-directory is required\n\(usageText)", code: ExitCode.usage)
    }
    let engineDirectoryURL = URL(fileURLWithPath: engineDirectoryPath, isDirectory: true)
    let layout = EngineSandboxLayout.layout(in: engineDirectoryURL)
    let profile = EngineSandboxProfile.text(
        layout: layout,
        inbound: inbound,
        outbound: outbound,
        userTemporaryDirectory: EngineSandboxUserTemporaryDirectory.path(),
        fileAccess: fileAccess,
        helperExecutablePath: EngineSandboxExecutable.currentURL().path
    )
    if printsProfileOnly {
        print(profile)
        return 0
    }

    do {
        try layout.createDirectories()
    } catch {
        fail(
            "could not create the sandbox in \(layout.rootURL.path): \(error.localizedDescription)",
            code: ExitCode.failure
        )
    }
    do {
        let skipped = try EngineSandboxCommands.install(
            in: layout,
            executableURL: EngineSandboxExecutable.currentURL()
        )
        for url in skipped {
            logWarning("\(url.path) is not a symlink; leaving it unchanged")
        }
    } catch {
        logWarning("could not install the engine commands in \(layout.binURL.path): \(error.localizedDescription)")
    }

    let sandboxExecPath = "/usr/bin/sandbox-exec"
    guard FileManager.default.isExecutableFile(atPath: sandboxExecPath) else {
        fail("\(sandboxExecPath) is not available on this Mac", code: ExitCode.failure)
    }
    let resolvedShell = shellPath ?? loginShellPath()
    applyEnvironment(EngineSandboxEnvironment.variables(
        layout: layout,
        userName: loginUserName(),
        shellPath: resolvedShell,
        carryingOver: ProcessInfo.processInfo.environment,
        appVersion: EngineSandboxAppVersion.displayString(
            forExecutableURL: EngineSandboxExecutable.currentURL()
        )
    ))
    guard FileManager.default.changeCurrentDirectoryPath(layout.homeURL.path) else {
        fail("could not enter \(layout.homeURL.path)", code: ExitCode.failure)
    }
    execShell(sandboxExecPath, profile: profile, shellPath: resolvedShell)
}

@MainActor
private func launch() -> Never {
    exit(run())
}

MainActor.assumeIsolated {
    launch()
}
