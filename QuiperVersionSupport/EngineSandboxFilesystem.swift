import Foundation

/// One Seatbelt filesystem or execution operation that gets its own tab in
/// the sandbox settings. Unlisted read operations keep their default Seatbelt
/// behavior; unlisted `file-write-*` filters remain denied.
nonisolated enum EngineSandboxFileOperation: String, Codable, CaseIterable, Identifiable, Sendable {
    case readData = "file-read-data"
    case readMetadata = "file-read-metadata"
    case readExtendedAttributes = "file-read-xattr"
    case testExistence = "file-test-existence"
    case mapExecutable = "file-map-executable"
    case search = "file-search"
    case processExecution = "process-exec"
    case processExecutionInterpreter = "process-exec-interpreter"

    case writeData = "file-write-data"
    case writeCreate = "file-write-create"
    case writeUnlink = "file-write-unlink"
    case writeMode = "file-write-mode"
    case writeOwner = "file-write-owner"
    case writeFlags = "file-write-flags"
    case writeExtendedAttributes = "file-write-xattr"
    case writeACL = "file-write-acl"
    case writeSetugid = "file-write-setugid"
    case writeTimes = "file-write-times"
    case writeMount = "file-write-mount"
    case writeUnmount = "file-write-unmount"
    case link = "file-link"
    case clone = "file-clone"
    case mknod = "file-mknod"
    case mount = "file-mount"
    case unmount = "file-unmount"
    case ioctl = "file-ioctl"

    var id: String { rawValue }

    enum Kind: Sendable {
        case read
        case write
    }

    var kind: Kind {
        switch self {
        case .readData, .readMetadata, .readExtendedAttributes, .testExistence,
             .mapExecutable, .search, .processExecution, .processExecutionInterpreter:
            return .read
        case .writeData, .writeCreate, .writeUnlink, .writeMode, .writeOwner,
             .writeFlags, .writeExtendedAttributes, .writeACL, .writeSetugid,
             .writeTimes, .writeMount, .writeUnmount, .link, .clone, .mknod,
             .mount, .unmount, .ioctl:
            return .write
        }
    }

    /// The tab whose rule tree this operation follows unless customized.
    /// The two non-following defaults are the read and write data tabs.
    var defaultFollowSource: EngineSandboxFileOperation? {
        switch self {
        case .readData, .writeData:
            return nil
        case .readMetadata, .readExtendedAttributes, .testExistence,
             .mapExecutable, .search, .processExecution, .processExecutionInterpreter:
            return .readData
        case .writeCreate, .writeUnlink, .writeMode, .writeOwner, .writeFlags,
             .writeExtendedAttributes, .writeACL, .writeSetugid, .writeTimes,
             .writeMount, .writeUnmount, .link, .clone, .mknod, .mount, .unmount,
             .ioctl:
            return .writeData
        }
    }

    var displayName: String {
        switch self {
        case .readData: return "Read File Data"
        case .readMetadata: return "Read Metadata"
        case .readExtendedAttributes: return "Read Extended Attributes"
        case .testExistence: return "Test File Existence"
        case .mapExecutable: return "Map Executable"
        case .search: return "Search Directories"
        case .processExecution: return "Execute Processes"
        case .processExecutionInterpreter: return "Execute Interpreted Files"
        case .writeData: return "Write File Data"
        case .writeCreate: return "Create Files"
        case .writeUnlink: return "Delete Files"
        case .writeMode: return "Change Permissions"
        case .writeOwner: return "Change Ownership"
        case .writeFlags: return "Change File Flags"
        case .writeExtendedAttributes: return "Write Extended Attributes"
        case .writeACL: return "Change ACL"
        case .writeSetugid: return "Set Setuid/Setgid"
        case .writeTimes: return "Change File Times"
        case .writeMount: return "Write Mount Data"
        case .writeUnmount: return "Write Unmount Data"
        case .link: return "Link Files"
        case .clone: return "Clone Files"
        case .mknod: return "Create Special Files"
        case .mount: return "Mount Filesystems"
        case .unmount: return "Unmount Filesystems"
        case .ioctl: return "I/O Control"
        }
    }

    var shortLabel: String {
        switch self {
        case .readData: return "Read Data"
        case .readMetadata: return "Read Metadata"
        case .readExtendedAttributes: return "Read xattrs"
        case .testExistence: return "Existence"
        case .mapExecutable: return "Map Executable"
        case .search: return "Search"
        case .processExecution: return "Execute"
        case .processExecutionInterpreter: return "Execute Scripts"
        case .writeData: return "Write Data"
        case .writeCreate: return "Create"
        case .writeUnlink: return "Delete"
        case .writeMode: return "Permissions"
        case .writeOwner: return "Ownership"
        case .writeFlags: return "File Flags"
        case .writeExtendedAttributes: return "Write xattrs"
        case .writeACL: return "ACL"
        case .writeSetugid: return "Setuid"
        case .writeTimes: return "Timestamps"
        case .writeMount: return "Mount Writes"
        case .writeUnmount: return "Unmount Writes"
        case .link: return "Link"
        case .clone: return "Clone"
        case .mknod: return "Nodes"
        case .mount: return "Mount"
        case .unmount: return "Unmount"
        case .ioctl: return "IOCTL"
        }
    }

    var detail: String {
        switch self {
        case .readData:
            return "Read file contents and load libraries."
        case .readMetadata:
            return "Read file and directory metadata such as size, times, and ownership."
        case .readExtendedAttributes:
            return "Read extended attributes attached to files."
        case .testExistence:
            return "Check whether a file or directory exists."
        case .mapExecutable:
            return "Map executable files and shared libraries into memory."
        case .search:
            return "List directory contents."
        case .processExecution:
            return "Start executables and scripts."
        case .processExecutionInterpreter:
            return "Run scripts through an interpreter."
        case .writeData:
            return "Modify the contents of existing files."
        case .writeCreate:
            return "Create files and directories."
        case .writeUnlink:
            return "Remove files, directories, and links."
        case .writeMode:
            return "Change file permissions."
        case .writeOwner:
            return "Change file ownership and group."
        case .writeFlags:
            return "Change file flags."
        case .writeExtendedAttributes:
            return "Write extended attributes on files."
        case .writeACL:
            return "Change access control lists."
        case .writeSetugid:
            return "Set setuid and setgid bits on executables."
        case .writeTimes:
            return "Change file access and modification times."
        case .writeMount:
            return "Write filesystem mount data."
        case .writeUnmount:
            return "Write filesystem unmount data."
        case .link:
            return "Create hard links."
        case .clone:
            return "Clone files and directories copy-on-write."
        case .mknod:
            return "Create special files such as FIFOs and device nodes."
        case .mount:
            return "Mount filesystems."
        case .unmount:
            return "Unmount filesystems."
        case .ioctl:
            return "Send control commands to devices and filesystems."
        }
    }
}

/// A path exception below the implicit `deny /` root. Depth determines the
/// access type: top-level rules allow, their children disallow, and so on.
/// Every child must stay strictly inside its parent path.
nonisolated struct EngineSandboxFileRule: Codable, Equatable, Hashable, Sendable {
    var path: String
    var children: [EngineSandboxFileRule]

    init(path: String, children: [EngineSandboxFileRule] = []) {
        self.path = path
        self.children = children
    }

    enum CodingKeys: String, CodingKey {
        case path
        case children
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        children = try container.decodeIfPresent([EngineSandboxFileRule].self, forKey: .children) ?? []
    }

    var descendantPaths: [String] {
        children.flatMap { [$0.path] + $0.descendantPaths }
    }
}

/// The editable rule tree under the disallowed `/` root.
nonisolated struct EngineSandboxFileTree: Codable, Equatable, Hashable, Sendable {
    var rules: [EngineSandboxFileRule]

    init(rules: [EngineSandboxFileRule] = []) {
        self.rules = rules
    }

    enum CodingKeys: String, CodingKey {
        case rules
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        rules = try container.decodeIfPresent([EngineSandboxFileRule].self, forKey: .rules) ?? []
    }

    /// Whether the tree's last matching rule allows `path`. The implicit root
    /// disallows everything, so an empty tree allows nothing.
    func allowsPath(_ path: String) -> Bool {
        var allowed = false
        func visit(_ rules: [EngineSandboxFileRule], depth: Int) {
            for rule in rules {
                if Self.rulePath(rule.path, covers: path) {
                    allowed = depth % 2 == 0
                }
                visit(rule.children, depth: depth + 1)
            }
        }
        visit(rules, depth: 0)
        return allowed
    }

    /// Every allowed node in the tree, including nested re-allows.
    var allowNodePaths: [String] {
        var paths: [String] = []
        func visit(_ rules: [EngineSandboxFileRule], depth: Int) {
            for rule in rules {
                if depth % 2 == 0 {
                    paths.append(rule.path)
                }
                visit(rule.children, depth: depth + 1)
            }
        }
        visit(rules, depth: 0)
        return paths
    }

    /// Every disallow node in the tree, including nested exceptions.
    var disallowNodePaths: [String] {
        var paths: [String] = []
        func visit(_ rules: [EngineSandboxFileRule], depth: Int) {
            for rule in rules {
                if depth % 2 == 1 {
                    paths.append(rule.path)
                }
                visit(rule.children, depth: depth + 1)
            }
        }
        visit(rules, depth: 0)
        return paths
    }

    func rule(at indexPath: [Int]) -> EngineSandboxFileRule? {
        guard let first = indexPath.first, rules.indices.contains(first) else { return nil }
        if indexPath.count == 1 {
            return rules[first]
        }
        return rules[first].rule(at: Array(indexPath.dropFirst()))
    }

    mutating func appendRule(_ rule: EngineSandboxFileRule, under indexPath: [Int]) {
        if indexPath.isEmpty {
            rules.append(rule)
            return
        }
        guard let first = indexPath.first, rules.indices.contains(first) else { return }
        if indexPath.count == 1 {
            rules[first].children.append(rule)
            return
        }
        rules[first].appendRule(rule, under: Array(indexPath.dropFirst()))
    }

    mutating func removeRule(at indexPath: [Int]) {
        guard let first = indexPath.first, rules.indices.contains(first) else { return }
        if indexPath.count == 1 {
            rules.remove(at: first)
            return
        }
        rules[first].removeRule(at: Array(indexPath.dropFirst()))
    }

    mutating func renameRule(at indexPath: [Int], to path: String) {
        guard let first = indexPath.first, rules.indices.contains(first) else { return }
        if indexPath.count == 1 {
            rules[first].rename(to: path)
            return
        }
        rules[first].renameRule(at: Array(indexPath.dropFirst()), to: path)
    }

    private static func rulePath(_ rulePath: String, covers candidate: String) -> Bool {
        if rulePath == "/" {
            return candidate.hasPrefix("/")
        }
        let normalized = rulePath.hasSuffix("/") && rulePath.count > 1
            ? String(rulePath.dropLast())
            : rulePath
        return candidate == normalized || candidate.hasPrefix(normalized + "/")
    }
}

nonisolated private extension EngineSandboxFileRule {
    func rule(at indexPath: [Int]) -> EngineSandboxFileRule? {
        guard let first = indexPath.first, children.indices.contains(first) else { return nil }
        if indexPath.count == 1 {
            return children[first]
        }
        return children[first].rule(at: Array(indexPath.dropFirst()))
    }

    mutating func appendRule(_ rule: EngineSandboxFileRule, under indexPath: [Int]) {
        guard let first = indexPath.first, children.indices.contains(first) else { return }
        if indexPath.count == 1 {
            children[first].children.append(rule)
            return
        }
        children[first].appendRule(rule, under: Array(indexPath.dropFirst()))
    }

    mutating func removeRule(at indexPath: [Int]) {
        guard let first = indexPath.first, children.indices.contains(first) else { return }
        if indexPath.count == 1 {
            children.remove(at: first)
            return
        }
        children[first].removeRule(at: Array(indexPath.dropFirst()))
    }

    mutating func renameRule(at indexPath: [Int], to path: String) {
        guard let first = indexPath.first, children.indices.contains(first) else { return }
        if indexPath.count == 1 {
            children[first].rename(to: path)
            return
        }
        children[first].renameRule(at: Array(indexPath.dropFirst()), to: path)
    }

    /// Renames this rule and carries its descendants to the matching paths
    /// under the new prefix, so every child stays strictly inside its parent.
    mutating func rename(to newPath: String) {
        let oldPath = path
        path = newPath
        for index in children.indices {
            children[index].rebase(from: oldPath, to: newPath)
        }
    }

    private mutating func rebase(from oldPrefix: String, to newPrefix: String) {
        path = Self.rebased(path, from: oldPrefix, to: newPrefix)
        for index in children.indices {
            children[index].rebase(from: oldPrefix, to: newPrefix)
        }
    }

    private static func rebased(_ path: String, from oldPrefix: String, to newPrefix: String) -> String {
        let normalizedPrefix = oldPrefix.count > 1 && oldPrefix.hasSuffix("/")
            ? String(oldPrefix.dropLast())
            : oldPrefix
        if normalizedPrefix == "/" {
            guard path.hasPrefix("/") else { return path }
            let suffix = path.dropFirst()
            return newPrefix.hasSuffix("/") ? newPrefix + suffix : newPrefix + "/" + suffix
        }
        guard path.hasPrefix(normalizedPrefix + "/") else { return path }
        return newPrefix + String(path.dropFirst(normalizedPrefix.count))
    }
}

/// Either an editable tree or a read-only reference to another tab.
nonisolated enum EngineSandboxFileTabConfiguration: Equatable, Sendable {
    case independent(EngineSandboxFileTree)
    case following(EngineSandboxFileOperation)

    var tree: EngineSandboxFileTree? {
        switch self {
        case .independent(let tree): return tree
        case .following: return nil
        }
    }

    var follows: EngineSandboxFileOperation? {
        switch self {
        case .independent: return nil
        case .following(let source): return source
        }
    }
}

nonisolated extension EngineSandboxFileTabConfiguration: Codable {
    private enum CodingKeys: String, CodingKey {
        case follows
        case rules
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.follows) {
            let source = try container.decode(EngineSandboxFileOperation.self, forKey: .follows)
            self = .following(source)
        } else if container.contains(.rules) {
            let rules = try container.decode([EngineSandboxFileRule].self, forKey: .rules)
            self = .independent(EngineSandboxFileTree(rules: rules))
        } else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "A file access tab needs either rules or a follow target."
                )
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .independent(let tree):
            try container.encode(tree.rules, forKey: .rules)
        case .following(let source):
            try container.encode(source, forKey: .follows)
        }
    }
}

private struct EngineSandboxFileDynamicKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    init?(intValue: Int) {
        return nil
    }
}

/// Sparse overrides keyed by operation. Absent entries resolve to the built-in
/// default tree or default follow target; an absent configuration decodes to
/// this empty override set.
nonisolated struct EngineSandboxFileAccessConfiguration: Equatable, Sendable {
    var entries: [EngineSandboxFileOperation: EngineSandboxFileTabConfiguration]

    init(entries: [EngineSandboxFileOperation: EngineSandboxFileTabConfiguration] = [:]) {
        self.entries = entries
    }

    var isEmpty: Bool {
        entries.isEmpty
    }

    var hasOverrides: Bool {
        !entries.isEmpty
    }

    mutating func setConfiguration(
        _ configuration: EngineSandboxFileTabConfiguration?,
        for operation: EngineSandboxFileOperation,
        defaults: EngineSandboxFileAccessDefaults
    ) {
        guard let configuration else {
            entries.removeValue(forKey: operation)
            return
        }
        if configuration == defaults.defaultConfiguration(for: operation) {
            entries.removeValue(forKey: operation)
        } else {
            entries[operation] = configuration
        }
    }

    mutating func reset(_ operation: EngineSandboxFileOperation) {
        entries.removeValue(forKey: operation)
    }

    mutating func resetAll() {
        entries.removeAll()
    }

    func jsonString() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }
}

nonisolated extension EngineSandboxFileAccessConfiguration: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: EngineSandboxFileDynamicKey.self)
        var decoded: [EngineSandboxFileOperation: EngineSandboxFileTabConfiguration] = [:]
        for key in container.allKeys {
            guard let operation = EngineSandboxFileOperation(rawValue: key.stringValue) else { continue }
            guard let configuration = try? container.decode(
                EngineSandboxFileTabConfiguration.self,
                forKey: key
            ) else { continue }
            decoded[operation] = configuration
        }
        self.init(entries: decoded)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: EngineSandboxFileDynamicKey.self)
        for operation in EngineSandboxFileOperation.allCases {
            guard let configuration = entries[operation],
                  let key = EngineSandboxFileDynamicKey(stringValue: operation.rawValue) else {
                continue
            }
            try container.encode(configuration, forKey: key)
        }
    }
}

/// The editable baseline paths for an engine's sandbox root and the logged-in
/// user's temporary directory. Paths passed here must already be canonical.
nonisolated struct EngineSandboxFileAccessDefaults: Equatable, Sendable {
    let sandboxRoot: String
    let userTemporaryDirectory: String

    static let systemReadBaselinePaths: [String] = [
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/Library",
        "/Applications",
        "/private/etc",
        "/private/var/db",
        "/private/var/run",
        "/private/var/select",
        "/opt",
        "/dev"
    ]

    /// Basic terminal I/O needs only these writes under `/dev`: discarding
    /// output, opening inherited stdio paths (`/dev/stdout` and
    /// `/dev/stderr`), and prompting through the controlling terminal. Tools
    /// that allocate their own pseudo-terminals (such as `tmux` or `script`)
    /// also write `/dev/ptmx` and `/dev/ttys*` nodes, so they need the user to
    /// allow more of `/dev`.
    static let deviceWriteBaselinePaths: [String] = ["/dev/null", "/dev/fd", "/dev/tty"]

    init(sandboxRoot: String, userTemporaryDirectory: String) {
        self.sandboxRoot = sandboxRoot
        self.userTemporaryDirectory = userTemporaryDirectory
    }

    var readBaselinePaths: [String] {
        Self.deduplicated(
            Self.systemReadBaselinePaths + [sandboxRoot, userTemporaryDirectory]
        )
    }

    var writeBaselinePaths: [String] {
        Self.deduplicated(
            [sandboxRoot, userTemporaryDirectory] + Self.deviceWriteBaselinePaths
        )
    }

    func baselinePaths(for operation: EngineSandboxFileOperation) -> [String] {
        switch operation.kind {
        case .read: return readBaselinePaths
        case .write: return writeBaselinePaths
        }
    }

    func defaultTree(for operation: EngineSandboxFileOperation) -> EngineSandboxFileTree {
        EngineSandboxFileTree(
            rules: baselinePaths(for: operation).map { EngineSandboxFileRule(path: $0) }
        )
    }

    func defaultConfiguration(
        for operation: EngineSandboxFileOperation
    ) -> EngineSandboxFileTabConfiguration {
        if let source = operation.defaultFollowSource {
            return .following(source)
        }
        return .independent(defaultTree(for: operation))
    }

    private static func deduplicated(_ paths: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for path in paths where !path.isEmpty {
            if seen.insert(path).inserted {
                result.append(path)
            }
        }
        return result
    }
}

nonisolated struct EngineSandboxFileAccessResolvedTab: Equatable, Sendable {
    let operation: EngineSandboxFileOperation
    let configuration: EngineSandboxFileTabConfiguration
    let effectiveTree: EngineSandboxFileTree
    let follows: EngineSandboxFileOperation?
    let rootSource: EngineSandboxFileOperation
    let hasOverride: Bool
    let isDefault: Bool
    let isRepairedCycle: Bool
}

nonisolated struct EngineSandboxFileAccessResolution: Equatable, Sendable {
    let tabs: [EngineSandboxFileOperation: EngineSandboxFileAccessResolvedTab]
    let repairedCycles: [[EngineSandboxFileOperation]]

    func tab(for operation: EngineSandboxFileOperation) -> EngineSandboxFileAccessResolvedTab? {
        tabs[operation]
    }

    func followedByCount(for operation: EngineSandboxFileOperation) -> Int {
        EngineSandboxFileOperation.allCases.reduce(into: 0) { count, candidate in
            if tabs[candidate]?.follows == operation {
                count += 1
            }
        }
    }

    /// Targets that would not create a follow cycle for `operation`.
    func validFollowTargets(for operation: EngineSandboxFileOperation) -> [EngineSandboxFileOperation] {
        EngineSandboxFileOperation.allCases.filter { target in
            guard target != operation else { return false }
            var current: EngineSandboxFileOperation? = target
            var seen: Set<EngineSandboxFileOperation> = []
            while let candidate = current, seen.insert(candidate).inserted {
                if candidate == operation {
                    return false
                }
                if let tab = tabs[candidate], let next = tab.follows {
                    current = next
                } else {
                    current = nil
                }
            }
            return true
        }
    }
}

nonisolated enum EngineSandboxFileAccessResolver {
    static func resolve(
        configuration: EngineSandboxFileAccessConfiguration,
        defaults: EngineSandboxFileAccessDefaults
    ) -> EngineSandboxFileAccessResolution {
        var effective: [EngineSandboxFileOperation: EngineSandboxFileTabConfiguration] = [:]
        for operation in EngineSandboxFileOperation.allCases {
            effective[operation] = configuration.entries[operation]
                ?? defaults.defaultConfiguration(for: operation)
        }

        var repairedOps: Set<EngineSandboxFileOperation> = []
        var repairedCycles: [[EngineSandboxFileOperation]] = []
        while let cycle = findCycle(in: effective) {
            let order = EngineSandboxFileOperation.allCases
            let breaker = cycle.min { lhs, rhs in
                (order.firstIndex(of: lhs) ?? 0) < (order.firstIndex(of: rhs) ?? 0)
            } ?? cycle[0]
            repairedCycles.append(rotated(cycle, startingAt: breaker))
            repairedOps.insert(breaker)
            effective[breaker] = .independent(defaults.defaultTree(for: breaker))
        }

        func rootSource(for operation: EngineSandboxFileOperation) -> EngineSandboxFileOperation {
            var current = operation
            var seen: Set<EngineSandboxFileOperation> = []
            while let tab = effective[current], case .following(let next) = tab,
                  seen.insert(current).inserted {
                current = next
            }
            return current
        }

        var tabs: [EngineSandboxFileOperation: EngineSandboxFileAccessResolvedTab] = [:]
        for operation in EngineSandboxFileOperation.allCases {
            guard let tabConfiguration = effective[operation] else { continue }
            let root = rootSource(for: operation)
            let rootTree: EngineSandboxFileTree
            switch effective[root] {
            case .independent(let tree):
                rootTree = tree
            case .following, .none:
                rootTree = defaults.defaultTree(for: operation)
            }
            let defaultConfiguration = defaults.defaultConfiguration(for: operation)
            let isRepairedCycle = repairedOps.contains(operation)
            let isDefault = !isRepairedCycle && tabConfiguration == defaultConfiguration
            tabs[operation] = EngineSandboxFileAccessResolvedTab(
                operation: operation,
                configuration: tabConfiguration,
                effectiveTree: rootTree,
                follows: tabConfiguration.follows,
                rootSource: root,
                hasOverride: !isDefault,
                isDefault: isDefault,
                isRepairedCycle: isRepairedCycle
            )
        }
        return EngineSandboxFileAccessResolution(tabs: tabs, repairedCycles: repairedCycles)
    }

    private static func findCycle(
        in effective: [EngineSandboxFileOperation: EngineSandboxFileTabConfiguration]
    ) -> [EngineSandboxFileOperation]? {
        var visiting: Set<EngineSandboxFileOperation> = []
        var visited: Set<EngineSandboxFileOperation> = []
        var stack: [EngineSandboxFileOperation] = []

        func visit(_ operation: EngineSandboxFileOperation) -> [EngineSandboxFileOperation]? {
            if visiting.contains(operation) {
                guard let start = stack.firstIndex(of: operation) else { return nil }
                return Array(stack[start...])
            }
            if visited.contains(operation) {
                return nil
            }
            visiting.insert(operation)
            stack.append(operation)
            if let configuration = effective[operation],
               case .following(let target) = configuration,
               let cycle = visit(target) {
                return cycle
            }
            stack.removeLast()
            visiting.remove(operation)
            visited.insert(operation)
            return nil
        }

        for operation in EngineSandboxFileOperation.allCases {
            if let cycle = visit(operation) {
                return cycle
            }
        }
        return nil
    }

    private static func rotated(
        _ cycle: [EngineSandboxFileOperation],
        startingAt first: EngineSandboxFileOperation
    ) -> [EngineSandboxFileOperation] {
        guard let index = cycle.firstIndex(of: first) else { return cycle }
        return Array(cycle[index...] + cycle[..<index])
    }
}

nonisolated enum EngineSandboxFileAccessNoteKind: String, Sendable {
    case repairedCycle
    case missingBaseline
    case sourceMissingBaseline
    case writeWithoutRead
    case emptyPolicy
}

nonisolated struct EngineSandboxFileAccessNote: Identifiable, Equatable, Sendable {
    let id: String
    let kind: EngineSandboxFileAccessNoteKind
    let operations: [EngineSandboxFileOperation]
    let source: EngineSandboxFileOperation?
    let paths: [String]
    let cycle: [EngineSandboxFileOperation]?

    var summaryText: String {
        switch kind {
        case .repairedCycle:
            return "Follow cycle repaired: \(cycleDescription)."
        case .missingBaseline:
            guard let operation = operations.first else { return "" }
            return "\(operation.displayName) is missing default paths: \(pathList)."
        case .sourceMissingBaseline:
            let sourceName = source?.displayName ?? "its source"
            let count = operations.count
            let noun = count == 1 ? "tab" : "tabs"
            return "\(count) \(noun) following \(sourceName) \(count == 1 ? "is" : "are") missing default paths: \(pathList)."
        case .writeWithoutRead:
            let path = paths.first ?? "/"
            if operations.count == 1, let operation = operations.first {
                return "\(operation.displayName) allows \(path), which Read File Data does not."
            }
            return "Write operations allow \(path), which Read File Data does not."
        case .emptyPolicy:
            guard let operation = operations.first else { return "" }
            if operation == .readData {
                return "Read File Data allows no paths; terminal shells will not start."
            }
            return "Write File Data allows no paths; terminal writes will fail."
        }
    }

    func text(for operation: EngineSandboxFileOperation) -> String? {
        guard operations.contains(operation) else { return nil }
        switch kind {
        case .repairedCycle, .emptyPolicy:
            return summaryText
        case .missingBaseline:
            return summaryText
        case .sourceMissingBaseline:
            let sourceName = source?.displayName ?? "its source"
            return "Following \(sourceName) is missing default paths: \(pathList)."
        case .writeWithoutRead:
            let path = paths.first ?? "/"
            return "Allows \(path), which Read File Data does not allow."
        }
    }

    private var pathList: String {
        paths.joined(separator: ", ")
    }

    private var cycleDescription: String {
        guard let cycle, let first = cycle.first else { return "" }
        return (cycle + [first]).map(\.displayName).joined(separator: " → ")
    }
}

nonisolated struct EngineSandboxFileAccessAnalysis: Equatable, Sendable {
    let resolution: EngineSandboxFileAccessResolution
    let notes: [EngineSandboxFileAccessNote]

    func notes(for operation: EngineSandboxFileOperation) -> [EngineSandboxFileAccessNote] {
        notes.filter { $0.text(for: operation) != nil }
    }
}

nonisolated enum EngineSandboxFileAccessAnalyzer {
    static func analyze(
        configuration: EngineSandboxFileAccessConfiguration,
        defaults: EngineSandboxFileAccessDefaults
    ) -> EngineSandboxFileAccessAnalysis {
        let resolution = EngineSandboxFileAccessResolver.resolve(
            configuration: configuration,
            defaults: defaults
        )
        var notes: [EngineSandboxFileAccessNote] = []
        let operationOrder = EngineSandboxFileOperation.allCases

        for cycle in resolution.repairedCycles {
            let ordered = operationOrder.filter { cycle.contains($0) }
            notes.append(
                EngineSandboxFileAccessNote(
                    id: "cycle-\(ordered.map(\.rawValue).joined(separator: "-"))",
                    kind: .repairedCycle,
                    operations: ordered,
                    source: nil,
                    paths: [],
                    cycle: ordered
                )
            )
        }

        for operation in operationOrder {
            guard let tab = resolution.tabs[operation],
                  case .independent = tab.configuration else {
                continue
            }
            let expected = defaults.baselinePaths(for: operation)
            let missing = expected.filter { !tab.effectiveTree.allowsPath($0) }
            if !missing.isEmpty {
                notes.append(
                    EngineSandboxFileAccessNote(
                        id: "missing-\(operation.rawValue)",
                        kind: .missingBaseline,
                        operations: [operation],
                        source: nil,
                        paths: missing,
                        cycle: nil
                    )
                )
            }
        }

        struct SourceMissingKey: Hashable {
            let source: EngineSandboxFileOperation
            let missing: [String]
        }
        var sourceMissingOperations: [SourceMissingKey: [EngineSandboxFileOperation]] = [:]
        var sourceMissingOrder: [SourceMissingKey] = []
        for operation in operationOrder {
            guard let tab = resolution.tabs[operation],
                  let source = tab.follows else {
                continue
            }
            let expected = defaults.baselinePaths(for: operation)
            let missing = expected.filter { !tab.effectiveTree.allowsPath($0) }
            guard !missing.isEmpty else { continue }
            let key = SourceMissingKey(source: source, missing: missing)
            if sourceMissingOperations[key] == nil {
                sourceMissingOrder.append(key)
            }
            sourceMissingOperations[key, default: []].append(operation)
        }
        for key in sourceMissingOrder {
            let operations = sourceMissingOperations[key] ?? []
            notes.append(
                EngineSandboxFileAccessNote(
                    id: "source-missing-\(key.source.rawValue)-\(key.missing.joined(separator: "|"))",
                    kind: .sourceMissingBaseline,
                    operations: operations,
                    source: key.source,
                    paths: key.missing,
                    cycle: nil
                )
            )
        }

        if let readTab = resolution.tabs[.readData] {
            let readTree = readTab.effectiveTree
            var writeOperationsByPath: [String: [EngineSandboxFileOperation]] = [:]
            var pathOrder: [String] = []
            for operation in operationOrder where operation.kind == .write {
                guard let writeTab = resolution.tabs[operation] else { continue }
                var candidates = writeTab.effectiveTree.allowNodePaths
                candidates += readTree.disallowNodePaths
                var seen: Set<String> = []
                for candidate in candidates where seen.insert(candidate).inserted {
                    guard writeTab.effectiveTree.allowsPath(candidate),
                          !readTree.allowsPath(candidate) else {
                        continue
                    }
                    if writeOperationsByPath[candidate] == nil {
                        pathOrder.append(candidate)
                    }
                    if writeOperationsByPath[candidate]?.contains(operation) != true {
                        writeOperationsByPath[candidate, default: []].append(operation)
                    }
                }
            }
            for path in pathOrder {
                notes.append(
                    EngineSandboxFileAccessNote(
                        id: "write-without-read-\(path)",
                        kind: .writeWithoutRead,
                        operations: writeOperationsByPath[path] ?? [],
                        source: nil,
                        paths: [path],
                        cycle: nil
                    )
                )
            }
        }

        for operation in [EngineSandboxFileOperation.readData, .writeData] {
            guard let tab = resolution.tabs[operation],
                  tab.effectiveTree.allowNodePaths.isEmpty else {
                continue
            }
            notes.append(
                EngineSandboxFileAccessNote(
                    id: "empty-\(operation.rawValue)",
                    kind: .emptyPolicy,
                    operations: [operation],
                    source: nil,
                    paths: [],
                    cycle: nil
                )
            )
        }

        return EngineSandboxFileAccessAnalysis(resolution: resolution, notes: notes)
    }
}

nonisolated enum EngineSandboxFilePathError: LocalizedError, Equatable {
    case empty
    case homeShortcut
    case relative
    case notInsideParent(canonicalPath: String, parentPath: String)
    case duplicate(path: String)

    var errorDescription: String? {
        switch self {
        case .empty:
            return "Enter an absolute path."
        case .homeShortcut:
            return "Use an absolute path; ~ shortcuts are not supported."
        case .relative:
            return "Use an absolute path starting with /."
        case .notInsideParent(let canonicalPath, let parentPath):
            return "\(canonicalPath) is outside \(parentPath). Choose a path inside \(parentPath)."
        case .duplicate(let path):
            return "\(path) is already an exception here."
        }
    }
}

nonisolated enum EngineSandboxFilePathValidator {
    static func exceptionPath(
        _ input: String,
        parentPath: String,
        existingSiblingPaths: [String],
        canonicalize: (String) -> String
    ) throws -> String {
        let canonical = try canonicalInput(input, canonicalize: canonicalize)
        guard isStrictDescendant(canonical, of: parentPath) else {
            throw EngineSandboxFilePathError.notInsideParent(
                canonicalPath: canonical,
                parentPath: parentPath
            )
        }
        if existingSiblingPaths.contains(canonical) {
            throw EngineSandboxFilePathError.duplicate(path: canonical)
        }
        return canonical
    }

    static func editedPath(
        _ input: String,
        originalPath: String,
        parentPath: String,
        siblingPaths: [String],
        canonicalize: (String) -> String
    ) throws -> String {
        let canonical = try canonicalInput(input, canonicalize: canonicalize)
        guard isStrictDescendant(canonical, of: parentPath) else {
            throw EngineSandboxFilePathError.notInsideParent(
                canonicalPath: canonical,
                parentPath: parentPath
            )
        }
        if canonical != originalPath, siblingPaths.contains(canonical) {
            throw EngineSandboxFilePathError.duplicate(path: canonical)
        }
        return canonical
    }

    static func isStrictDescendant(_ path: String, of parent: String) -> Bool {
        let normalizedParent: String
        if parent == "/" {
            normalizedParent = "/"
        } else if parent.hasSuffix("/") {
            normalizedParent = String(parent.dropLast())
        } else {
            normalizedParent = parent
        }
        if normalizedParent == "/" {
            return path.hasPrefix("/") && path != "/"
        }
        return path.hasPrefix(normalizedParent + "/") && path != normalizedParent
    }

    private static func canonicalInput(
        _ input: String,
        canonicalize: (String) -> String
    ) throws -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            throw EngineSandboxFilePathError.empty
        }
        if trimmed.hasPrefix("~") {
            throw EngineSandboxFilePathError.homeShortcut
        }
        guard trimmed.hasPrefix("/") else {
            throw EngineSandboxFilePathError.relative
        }
        return canonicalize(trimmed)
    }
}
