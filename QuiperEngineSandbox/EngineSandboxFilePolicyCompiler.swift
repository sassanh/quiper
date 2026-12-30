import Foundation

/// Turns the edited operations' rule trees into Seatbelt rules.
///
/// The implicit tree root disallows `/`, so each operation starts with a
/// blanket deny. Rules are emitted parents before children because Seatbelt
/// evaluates matching rules in order and the last match wins. Every path is
/// canonicalized first because Seatbelt matches the kernel's vnode path.
/// Directory rules use `subpath`, file rules use `literal`, and root-level
/// symlink aliases (`/etc` → `/private/etc`) get matching traversal rules.
nonisolated enum EngineSandboxFilePolicyCompiler {
    static func render(
        layout: EngineSandboxLayout,
        fileAccess: EngineSandboxFileAccessConfiguration,
        userTemporaryDirectory: String,
        helperExecutablePath: String?
    ) -> [String] {
        let canonicalRoot = EngineSandboxLayout.canonicalPath(of: layout.rootURL.path)
        let canonicalTemporaryDirectory = userTemporaryDirectory.isEmpty
            ? ""
            : EngineSandboxLayout.canonicalPath(of: userTemporaryDirectory)
        let defaults = EngineSandboxFileAccessDefaults(
            sandboxRoot: canonicalRoot,
            userTemporaryDirectory: canonicalTemporaryDirectory
        )
        let resolution = EngineSandboxFileAccessResolver.resolve(
            configuration: fileAccess,
            defaults: defaults
        )
        let aliases = rootSymlinkAliases()
        let helperExecutable = helperExecutablePath.map {
            EngineSandboxLayout.canonicalPath(of: $0)
        }
        var lines: [String] = []
        for operation in EngineSandboxFileOperation.allCases {
            guard let tab = resolution.tabs[operation] else { continue }
            lines.append("; \(operation.rawValue): \(operation.displayName)")
            lines.append("(deny \(operation.rawValue))")
            if operation.kind == .read {
                lines.append("(allow \(operation.rawValue) (literal \"/\"))")
            }
            renderOperationBody(
                operation: operation,
                tree: tab.effectiveTree,
                aliases: aliases,
                helperExecutable: helperExecutable,
                into: &lines
            )
        }
        return lines
    }

    /// Executing Quiper's `qpr-*` command symlinks needs existence testing and
    /// process execution on the helper binary itself even when the app lives
    /// outside the read baseline. The grant names only that file and is
    /// emitted before the user's rules so an explicit exception can still deny
    /// it.
    private static let helperExecutableOperations: Set<EngineSandboxFileOperation> = [
        .testExistence,
        .processExecution
    ]

    private static func renderOperationBody(
        operation: EngineSandboxFileOperation,
        tree: EngineSandboxFileTree,
        aliases: [(alias: String, target: String)],
        helperExecutable: String?,
        into lines: inout [String]
    ) {
        var aliasRoots: Set<String> = []
        if operation.kind == .read {
            let canonicalPaths = collectPaths(tree.rules).map {
                EngineSandboxLayout.canonicalPath(of: $0)
            }
            for path in canonicalPaths {
                for entry in aliases where intersects(path, aliasTarget: entry.target) {
                    aliasRoots.insert(entry.alias)
                }
            }
        }
        for aliasRoot in aliasRoots.sorted() {
            lines.append("(allow \(operation.rawValue) (literal \(EngineSandboxProfile.quoted(aliasRoot))))")
        }
        if let helperExecutable, helperExecutableOperations.contains(operation) {
            lines.append(
                "(allow \(operation.rawValue) (literal \(EngineSandboxProfile.quoted(helperExecutable))))"
            )
        }
        renderRules(
            tree.rules,
            depth: 0,
            operation: operation,
            aliases: aliases,
            into: &lines
        )
        if operation == .ioctl {
            // Interactive shells and full-screen tools call tc* ioctls on the
            // pseudo-terminal slave the terminal created for them, e.g.
            // `/dev/ttys003`. The slave node belongs to the terminal app, not
            // the user's rule tree, so the sandbox always allows it.
            lines.append("(allow file-ioctl (regex #\"^/dev/ttys[0-9]+$\"))")
        }
    }

    private static func renderRules(
        _ rules: [EngineSandboxFileRule],
        depth: Int,
        operation: EngineSandboxFileOperation,
        aliases: [(alias: String, target: String)],
        into lines: inout [String]
    ) {
        let access = depth % 2 == 0 ? "allow" : "deny"
        for rule in rules {
            let canonical = EngineSandboxLayout.canonicalPath(of: rule.path)
            guard canonical.hasPrefix("/") else { continue }
            let kind = ruleKind(for: canonical)
            lines.append("(\(access) \(operation.rawValue) (\(kind) \(EngineSandboxProfile.quoted(canonical))))")
            if operation.kind == .read {
                for entry in aliases {
                    let aliasPath: String
                    if canonical == entry.target {
                        aliasPath = entry.alias
                    } else if canonical.hasPrefix(entry.target + "/") {
                        aliasPath = entry.alias + String(canonical.dropFirst(entry.target.count))
                    } else {
                        continue
                    }
                    guard aliasPath != canonical else { continue }
                    let aliasKind = ruleKind(for: canonical)
                    lines.append("(\(access) \(operation.rawValue) (\(aliasKind) \(EngineSandboxProfile.quoted(aliasPath))))")
                }
            }
            renderRules(
                rule.children,
                depth: depth + 1,
                operation: operation,
                aliases: aliases,
                into: &lines
            )
        }
    }

    private static func collectPaths(_ rules: [EngineSandboxFileRule]) -> [String] {
        var paths: [String] = []
        for rule in rules {
            paths.append(rule.path)
            paths.append(contentsOf: collectPaths(rule.children))
        }
        return paths
    }

    private static func ruleKind(for path: String) -> String {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) {
            return isDirectory.boolValue ? "subpath" : "literal"
        }
        // A path that does not exist yet is treated as a directory prefix so
        // write rules can create files beneath it after the first session.
        return "subpath"
    }

    private static func intersects(_ canonicalPath: String, aliasTarget: String) -> Bool {
        if canonicalPath == aliasTarget {
            return true
        }
        if canonicalPath.hasPrefix(aliasTarget + "/") {
            return true
        }
        if canonicalPath == "/" {
            return true
        }
        return aliasTarget.hasPrefix(canonicalPath + "/")
    }

    private static func rootSymlinkAliases() -> [(alias: String, target: String)] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: "/") else {
            return []
        }
        var aliases: [(alias: String, target: String)] = []
        for name in names.sorted() {
            let path = "/" + name
            guard (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil else {
                continue
            }
            let resolved = EngineSandboxLayout.canonicalPath(of: path)
            guard resolved != path else { continue }
            aliases.append((alias: path, target: resolved))
        }
        return aliases
    }
}
