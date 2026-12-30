import Foundation

/// The per-user temporary directory macOS hands out
/// (`/var/folders/…/T/`). System tools such as macOS's `mktemp`, clang, and
/// Cocoa's temporary files use it directly and ignore `TMPDIR`, so the jail
/// allows writes there even though `TMPDIR` points inside the sandbox.
enum EngineSandboxUserTemporaryDirectory {
    static func path() -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard length > 0 else { return "" }
        return EngineSandboxLayout.canonicalPath(of: String(cString: buffer))
    }
}

/// Renders the Seatbelt profile the engine shell helper runs under.
///
/// Filesystem and execution operations come from the engine's editable
/// allow/disallow rule trees, each compiled as a deny-all root followed by
/// ordered allow and deny exceptions. Inbound and outbound IP scopes are
/// chosen per engine. The inbound deny is scoped to IP so unix sockets stay
/// open for IPC such as ssh-agent, gpg-agent, and tmux; a bare
/// `(deny network-bind)` would take those down with it. The same scoping
/// applies to localhost-only outbound: unix-socket `connect()` counts as
/// outbound, so the deny names remote IPs and leaves unix sockets reachable.
/// The profile is inherited across fork and exec, so it covers the whole
/// process tree.
nonisolated enum EngineSandboxProfile {
    static func text(
        layout: EngineSandboxLayout,
        inbound: EngineSandboxInbound,
        outbound: EngineSandboxOutbound,
        userTemporaryDirectory: String,
        fileAccess: EngineSandboxFileAccessConfiguration = EngineSandboxFileAccessConfiguration(),
        helperExecutablePath: String? = nil
    ) -> String {
        var lines: [String] = [
            "(version 1)",
            "(allow default)",
            "; Unlisted write filters stay closed; the operation trees allow selected writes.",
            "(deny file-write*)",
            "; Filesystem and execution operations are allowed only by their rule trees."
        ]
        lines.append(
            contentsOf: EngineSandboxFilePolicyCompiler.render(
                layout: layout,
                fileAccess: fileAccess,
                userTemporaryDirectory: userTemporaryDirectory,
                helperExecutablePath: helperExecutablePath
            )
        )
        switch inbound {
        case .none:
            lines.append("; Nothing in the jail is a server: no listening or incoming IP sockets.")
            lines.append("(deny network-bind (local ip \"*:*\"))")
            lines.append("(deny network-inbound (local ip \"*:*\"))")
        case .any:
            lines.append("; Inbound IP connections are allowed on every local interface.")
        }
        switch outbound {
        case .none:
            lines.append("; Outbound IP connections are denied; unix sockets stay reachable.")
            lines.append("(deny network-outbound (remote ip \"*:*\"))")
        case .localhostOnly:
            lines.append("; Outbound IP connections limited to localhost.")
            lines.append("(deny network-outbound (remote ip \"*:*\"))")
            lines.append("(allow network-outbound (remote ip \"localhost:*\"))")
        case .anyIP:
            break
        }
        return lines.joined(separator: "\n")
    }

    /// A path as an SBPL string literal. Quotes and backslashes inside a path
    /// must not end the literal.
    static func quoted(_ path: String) -> String {
        var escaped = ""
        for character in path {
            if character == "\\" || character == "\"" {
                escaped.append("\\")
            }
            escaped.append(character)
        }
        return "\"\(escaped)\""
    }
}
