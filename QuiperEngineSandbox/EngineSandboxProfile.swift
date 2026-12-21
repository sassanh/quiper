import Foundation

/// How a jailed shell may open outbound network connections. Seatbelt can
/// tell localhost apart from everything else but cannot whitelist an arbitrary
/// host, address, or CIDR — only `*` and `localhost` are legal hosts — so
/// these two modes are the whole outbound switch.
enum EngineSandboxOutbound: String, CaseIterable, Sendable {
    /// Any destination: the cloud APIs most engines talk to.
    case anyIP = "any"
    /// Localhost only: local model servers and other local daemons.
    case localhostOnly = "localhost"

    var displayName: String {
        switch self {
        case .anyIP: return "Any IP"
        case .localhostOnly: return "Localhost Only"
        }
    }
}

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
/// The profile is a write-jail: reads of the Mac stay open so the shell can
/// run Homebrew, Xcode, and inspect a project; writes go to the engine's
/// sandbox root, the user's temporary directory, and the devices every
/// process needs. Listening sockets and incoming IP traffic are denied —
/// nothing in the jail is a server — including UDP, so UDP-only clients such
/// as `dig` and `host` cannot bind; `getaddrinfo` and TCP tools are
/// unaffected. The deny is scoped to IP so unix sockets stay open for IPC
/// such as ssh-agent, gpg-agent, and tmux; a bare `(deny network-bind)` would
/// take those down with it. The same scoping applies to localhost-only
/// outbound: unix-socket `connect()` counts as outbound, so the deny names
/// remote IPs and leaves unix sockets reachable. The profile is inherited
/// across fork and exec, so it covers the whole process tree.
enum EngineSandboxProfile {
    /// Devices a process writes to directly. Everything else outside the
    /// allowed directories is read-only.
    private static let writableDeviceSubpaths = ["/dev"]

    static func text(
        layout: EngineSandboxLayout,
        outbound: EngineSandboxOutbound,
        userTemporaryDirectory: String
    ) -> String {
        var writableSubpaths = [layout.rootURL.path]
        if !userTemporaryDirectory.isEmpty {
            writableSubpaths.append(userTemporaryDirectory)
        }
        writableSubpaths += writableDeviceSubpaths
        var lines: [String] = [
            "(version 1)",
            "(allow default)",
            "; Write-jail: everything outside the allowed directories is read-only.",
            "(deny file-write*)",
            "(allow file-write* \(writableSubpaths.map { "(subpath \(quoted($0)))" }.joined(separator: " ")))",
            "; Nothing in the jail is a server: no listening or incoming IP sockets.",
            "(deny network-bind (local ip \"*:*\"))",
            "(deny network-inbound (local ip \"*:*\"))"
        ]
        switch outbound {
        case .anyIP:
            break
        case .localhostOnly:
            lines.append("; Outbound connections only to localhost.")
            lines.append("(deny network-outbound (remote ip \"*:*\"))")
            lines.append("(allow network-outbound (remote ip \"localhost:*\"))")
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
