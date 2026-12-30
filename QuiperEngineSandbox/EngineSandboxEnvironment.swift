import Foundation

/// Directories the host Mac puts on PATH, in the same order `path_helper`
/// uses: `/etc/paths`, then `/etc/paths.d` in name order. Homebrew, Nix, or
/// anything else appears only if that Mac registered it there.
enum EngineSandboxHostPath {
    static let pathsFilePath = "/etc/paths"
    static let pathsDirectoryPath = "/etc/paths.d"

    /// POSIX directories a shell can still run when the host has no path
    /// files. Not a package-manager prefix.
    static let fallbackEntries = ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    static func entries(
        pathsFile: URL = URL(fileURLWithPath: pathsFilePath),
        pathsDirectory: URL = URL(fileURLWithPath: pathsDirectoryPath),
        contentsOf: (URL) throws -> String = { try String(contentsOf: $0, encoding: .utf8) },
        directoryContents: (URL) throws -> [URL] = {
            try FileManager.default.contentsOfDirectory(
                at: $0,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        }
    ) -> [String] {
        var entries: [String] = []
        var seen: Set<String> = []
        func append(from content: String) {
            for line in content.split(whereSeparator: \.isNewline) {
                let path = line.trimmingCharacters(in: .whitespaces)
                guard !path.isEmpty, !path.hasPrefix("#"), !seen.contains(path) else { continue }
                seen.insert(path)
                entries.append(path)
            }
        }
        if let content = try? contentsOf(pathsFile) {
            append(from: content)
        }
        let files = ((try? directoryContents(pathsDirectory)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            if let content = try? contentsOf(file) {
                append(from: content)
            }
        }
        return entries.isEmpty ? fallbackEntries : entries
    }
}

/// The environment a jailed engine shell starts with. The host process's
/// environment is not inherited: it carries the app's own bundle and XPC
/// variables and paths into the real home. Only the variables a terminal
/// needs to render and to reach the user's agent are carried over. PATH is
/// the sandbox `bin` plus this Mac's `/etc/paths` and `/etc/paths.d`.
enum EngineSandboxEnvironment {
    /// Variables copied from the caller when present.
    static let carriedVariableNames = [
        "TERM", "COLORTERM", "LANG", "LC_ALL", "LC_CTYPE", "SSH_AUTH_SOCK"
    ]

    static let fallbackTerm = "xterm-256color"
    static let fallbackLanguage = "en_US.UTF-8"

    static func variables(
        layout: EngineSandboxLayout,
        userName: String,
        shellPath: String,
        carryingOver inherited: [String: String],
        appVersion: String = "",
        hostPathEntries: [String] = EngineSandboxHostPath.entries()
    ) -> [String: String] {
        var variables: [String: String] = [:]
        for name in carriedVariableNames {
            if let value = inherited[name], !value.isEmpty {
                variables[name] = value
            }
        }
        if variables["TERM"] == nil {
            variables["TERM"] = fallbackTerm
        }
        if variables["LANG"] == nil {
            variables["LANG"] = fallbackLanguage
        }
        variables["HOME"] = layout.homeURL.path
        variables["PWD"] = layout.homeURL.path
        variables["TMPDIR"] = layout.tmpURL.path
        // zsh here-documents use TMPPREFIX (default `/tmp/zsh`) and ignore
        // TMPDIR; pointing it into the sandbox keeps them writable in the jail.
        variables["TMPPREFIX"] = layout.tmpURL.appendingPathComponent("zsh").path
        variables["PATH"] = path(sandboxBin: layout.binURL.path, hostEntries: hostPathEntries)
        variables["USER"] = userName
        variables["LOGNAME"] = userName
        variables["SHELL"] = shellPath
        if !appVersion.isEmpty {
            variables[EngineSandboxAppVersion.environmentVariableName] = appVersion
        }
        return variables
    }

    /// `sandbox/bin` first, then the host entries, duplicates dropped.
    static func path(sandboxBin: String, hostEntries: [String]) -> String {
        var seen: Set<String> = []
        var entries: [String] = []
        for entry in [sandboxBin] + hostEntries {
            guard !entry.isEmpty, !seen.contains(entry) else { continue }
            seen.insert(entry)
            entries.append(entry)
        }
        return entries.joined(separator: ":")
    }
}
