import Foundation
import Testing
@testable import Quiper

/// Covers the per-operation filesystem policy model, its defaults, follow
/// resolution, analysis hints, path validation, and Seatbelt rendering.
@MainActor
struct EngineSandboxFileAccessTests {
    private let defaults = EngineSandboxFileAccessDefaults(
        sandboxRoot: "/Users/quiper-test-user/Library/WebKit/com.example.Quiper/WebsiteDataStore/ID/sandbox",
        userTemporaryDirectory: "/private/var/folders/aa/bb/T"
    )

    private var layout: EngineSandboxLayout {
        EngineSandboxLayout.layout(
            in: URL(fileURLWithPath: "/private/tmp/quiper-file-policy-test-engine")
        )
    }

    @Test func defaults_UseOnlyTwoIndependentTabsAndSeparateReadAndWriteBaselines() throws {
        let resolution = EngineSandboxFileAccessResolver.resolve(
            configuration: EngineSandboxFileAccessConfiguration(),
            defaults: defaults
        )

        #expect(EngineSandboxFileOperation.allCases.count == 26)
        #expect(resolution.tabs.count == EngineSandboxFileOperation.allCases.count)

        let independent = Set(
            resolution.tabs.values
                .filter { $0.follows == nil }
                .map(\.operation)
        )
        #expect(independent == Set([.readData, .writeData]))

        for operation in EngineSandboxFileOperation.allCases {
            let tab = try #require(resolution.tab(for: operation))
            if let source = operation.defaultFollowSource {
                #expect(tab.follows == source)
                #expect(tab.rootSource == source)
            } else {
                #expect(tab.follows == nil)
                #expect(tab.rootSource == operation)
            }
            #expect(tab.isDefault)
            #expect(!tab.hasOverride)
        }

        let read = try #require(resolution.tab(for: .readData))
        #expect(read.effectiveTree.allowsPath("/usr/bin/git"))
        #expect(read.effectiveTree.allowsPath(defaults.sandboxRoot + "/home/file"))
        #expect(read.effectiveTree.allowsPath(defaults.userTemporaryDirectory + "/file"))
        #expect(!read.effectiveTree.allowsPath("/Users/quiper-test-user/Documents"))
        #expect(!read.effectiveTree.allowsPath("/private/tmp"))
        #expect(defaults.readBaselinePaths.allSatisfy { $0.hasPrefix("/") && !$0.hasPrefix("~") })

        let write = try #require(resolution.tab(for: .writeData))
        #expect(write.effectiveTree.allowsPath("/dev/null"))
        #expect(write.effectiveTree.allowsPath("/dev/fd/1"))
        #expect(write.effectiveTree.allowsPath("/dev/tty"))
        #expect(write.effectiveTree.allowsPath(defaults.sandboxRoot + "/home/file"))
        #expect(write.effectiveTree.allowsPath(defaults.userTemporaryDirectory + "/file"))
        #expect(!write.effectiveTree.allowsPath("/dev/disk0"))
        #expect(!write.effectiveTree.allowsPath("/usr/bin/git"))
        #expect(!write.effectiveTree.allowsPath("/Users/quiper-test-user/Documents/file"))

        // Followers derive their source's tree; write operations never inherit
        // the read baseline.
        #expect(resolution.tab(for: .processExecution)?.effectiveTree == read.effectiveTree)
        #expect(resolution.tab(for: .processExecutionInterpreter)?.effectiveTree == read.effectiveTree)
        #expect(resolution.tab(for: .writeTimes)?.effectiveTree == write.effectiveTree)
        #expect(resolution.tab(for: .writeMount)?.effectiveTree == write.effectiveTree)
        #expect(resolution.tab(for: .writeUnmount)?.effectiveTree == write.effectiveTree)
        #expect(write.effectiveTree.allowNodePaths.contains("/usr/bin") == false)
    }

    @Test func configuration_StoresOnlyOverridesAndRoundTripsSparseJSON() throws {
        var configuration = EngineSandboxFileAccessConfiguration()
        configuration.setConfiguration(
            defaults.defaultConfiguration(for: .readData),
            for: .readData,
            defaults: defaults
        )
        #expect(configuration.isEmpty)

        let customTree = EngineSandboxFileTree(
            rules: [EngineSandboxFileRule(path: "/custom/only")]
        )
        configuration.setConfiguration(
            .independent(customTree),
            for: .readData,
            defaults: defaults
        )
        #expect(configuration.entries.count == 1)
        #expect(configuration.entries[.readData] == .independent(customTree))

        let json = try configuration.jsonString()
        #expect(json.contains("\"file-read-data\""))
        #expect(!json.contains("\"file-write-data\""))

        let decoded = try JSONDecoder().decode(
            EngineSandboxFileAccessConfiguration.self,
            from: Data(json.utf8)
        )
        #expect(decoded == configuration)

        configuration.setConfiguration(
            .following(.writeData),
            for: .readMetadata,
            defaults: defaults
        )
        #expect(configuration.entries[.readMetadata] == .following(.writeData))
        configuration.reset(.readMetadata)
        #expect(configuration.entries[.readMetadata] == nil)
        configuration.resetAll()
        #expect(configuration.isEmpty)
    }

    @Test func configuration_DecodesMissingUnknownAndMalformedEntriesConservatively() throws {
        let empty = try JSONDecoder().decode(
            EngineSandboxFileAccessConfiguration.self,
            from: Data("{}".utf8)
        )
        #expect(empty.isEmpty)

        let json = """
        {
          "file-read-data": {"rules": [{"path": "/custom/only"}]},
          "file-read-metadata": {"follows": "file-write-data"},
          "file-write-data": {"rules": "not-an-array"},
          "unknown-operation": {"rules": []}
        }
        """
        let decoded = try JSONDecoder().decode(
            EngineSandboxFileAccessConfiguration.self,
            from: Data(json.utf8)
        )
        #expect(decoded.entries.count == 2)
        #expect(
            decoded.entries[.readData]
                == .independent(EngineSandboxFileTree(rules: [EngineSandboxFileRule(path: "/custom/only")]))
        )
        #expect(decoded.entries[.readMetadata] == .following(.writeData))
        #expect(decoded.entries[.writeData] == nil)
    }

    @Test func tree_DepthAlternatesAccessAndSupportsEditing() {
        var tree = EngineSandboxFileTree()
        #expect(!tree.allowsPath("/anything"))

        tree.appendRule(EngineSandboxFileRule(path: "/Users"), under: [])
        tree.appendRule(EngineSandboxFileRule(path: "/Users/shared"), under: [0])
        tree.appendRule(EngineSandboxFileRule(path: "/Users/shared/public"), under: [0, 0])

        #expect(tree.allowsPath("/Users/me/file"))
        #expect(!tree.allowsPath("/Users/shared/private"))
        #expect(tree.allowsPath("/Users/shared/public/file"))
        #expect(!tree.allowsPath("/Users2/me/file"))
        #expect(tree.allowNodePaths == ["/Users", "/Users/shared/public"])
        #expect(tree.disallowNodePaths == ["/Users/shared"])
        #expect(tree.rule(at: [0, 0, 0])?.path == "/Users/shared/public")
        #expect(tree.rules[0].descendantPaths == ["/Users/shared", "/Users/shared/public"])

        tree.renameRule(at: [0, 0], to: "/Users/common")
        #expect(tree.rule(at: [0, 0, 0])?.path == "/Users/common/public")
        #expect(tree.allowsPath("/Users/shared/file"))
        #expect(!tree.allowsPath("/Users/common/file"))
        #expect(tree.allowsPath("/Users/common/public/file"))

        tree.removeRule(at: [0, 0])
        #expect(tree.disallowNodePaths.isEmpty)
        tree.removeRule(at: [0])
        #expect(tree.rules.isEmpty)
        #expect(!tree.allowsPath("/Users/me/file"))
    }

    @Test func resolution_FollowsTransitivelyFromTheRootSource() throws {
        var readTree = defaults.defaultTree(for: .readData)
        readTree.rules.append(EngineSandboxFileRule(path: "/custom/read"))
        let configuration = EngineSandboxFileAccessConfiguration(entries: [
            .readData: .independent(readTree),
            .writeData: .following(.readData)
        ])

        let resolution = EngineSandboxFileAccessResolver.resolve(
            configuration: configuration,
            defaults: defaults
        )

        let processExec = try #require(resolution.tab(for: .processExecution))
        #expect(processExec.follows == .readData)
        #expect(processExec.rootSource == .readData)
        #expect(processExec.effectiveTree == readTree)
        #expect(processExec.effectiveTree.allowsPath("/custom/read/file"))

        let writeCreate = try #require(resolution.tab(for: .writeCreate))
        #expect(writeCreate.follows == .writeData)
        #expect(writeCreate.rootSource == .readData)
        #expect(writeCreate.effectiveTree == readTree)
        #expect(writeCreate.configuration.tree == nil)
        #expect(resolution.followedByCount(for: .readData) == 8)
        #expect(resolution.followedByCount(for: .writeData) == 17)
    }

    @Test func resolution_RepairsFollowCyclesAndReportsThem() throws {
        let configuration = EngineSandboxFileAccessConfiguration(entries: [
            .readData: .following(.writeData),
            .writeData: .following(.readData)
        ])

        let analysis = EngineSandboxFileAccessAnalyzer.analyze(
            configuration: configuration,
            defaults: defaults
        )
        #expect(analysis.resolution.repairedCycles.count == 1)
        #expect(Set(analysis.resolution.repairedCycles[0]) == Set([.readData, .writeData]))

        let readTab = try #require(analysis.resolution.tab(for: .readData))
        #expect(readTab.follows == nil)
        #expect(readTab.isRepairedCycle)
        #expect(!readTab.isDefault)
        #expect(readTab.hasOverride)

        let writeTab = try #require(analysis.resolution.tab(for: .writeData))
        #expect(writeTab.follows == .readData)
        #expect(!writeTab.isRepairedCycle)
        #expect(writeTab.effectiveTree == defaults.defaultTree(for: .readData))

        let cycleNotes = analysis.notes.filter { $0.kind == .repairedCycle }
        #expect(cycleNotes.count == 1)
        #expect(cycleNotes.first?.operations == [.readData, .writeData])
        #expect(analysis.notes(for: .readData).contains { $0.kind == .repairedCycle })
        #expect(analysis.notes(for: .writeData).contains { $0.kind == .repairedCycle })
    }

    @Test func resolution_ValidFollowTargetsExcludeEveryCyclePath() {
        let defaultResolution = EngineSandboxFileAccessResolver.resolve(
            configuration: EngineSandboxFileAccessConfiguration(),
            defaults: defaults
        )
        let readTargets = defaultResolution.validFollowTargets(for: .readData)
        #expect(!readTargets.contains(.readData))
        #expect(!readTargets.contains(.readMetadata))
        #expect(readTargets.contains(.writeData))

        let writeTargets = defaultResolution.validFollowTargets(for: .writeData)
        #expect(!writeTargets.contains(.writeData))
        #expect(!writeTargets.contains(.writeCreate))
        #expect(writeTargets.contains(.readData))

        let configuration = EngineSandboxFileAccessConfiguration(entries: [
            .writeData: .following(.readData),
            .writeCreate: .following(.writeUnlink),
            .writeUnlink: .following(.writeData)
        ])
        let resolution = EngineSandboxFileAccessResolver.resolve(
            configuration: configuration,
            defaults: defaults
        )
        let writeDataTargets = resolution.validFollowTargets(for: .writeData)
        #expect(writeDataTargets.contains(.readData))
        #expect(!writeDataTargets.contains(.writeCreate))
        #expect(!writeDataTargets.contains(.writeUnlink))

        let writeUnlinkTargets = resolution.validFollowTargets(for: .writeUnlink)
        #expect(!writeUnlinkTargets.contains(.writeCreate))
        #expect(writeUnlinkTargets.contains(.writeData))

        let cyclicReadTargets = resolution.validFollowTargets(for: .readData)
        #expect(!cyclicReadTargets.contains(.writeData))
        #expect(!cyclicReadTargets.contains(.writeCreate))
        #expect(!cyclicReadTargets.contains(.writeUnlink))
    }

    @Test func analyzer_ReportsMissingBaselinesAndWriteWithoutReadHints() throws {
        let defaultAnalysis = EngineSandboxFileAccessAnalyzer.analyze(
            configuration: EngineSandboxFileAccessConfiguration(),
            defaults: defaults
        )
        #expect(defaultAnalysis.notes.isEmpty)

        let readTreeWithoutUsr = EngineSandboxFileTree(
            rules: defaults.defaultTree(for: .readData).rules.filter { $0.path != "/usr" }
        )
        var missingConfiguration = EngineSandboxFileAccessConfiguration()
        missingConfiguration.setConfiguration(
            .independent(readTreeWithoutUsr),
            for: .readData,
            defaults: defaults
        )
        let missingAnalysis = EngineSandboxFileAccessAnalyzer.analyze(
            configuration: missingConfiguration,
            defaults: defaults
        )
        let missingRead = try #require(
            missingAnalysis.notes.first {
                $0.kind == .missingBaseline && $0.operations == [.readData]
            }
        )
        #expect(missingRead.paths == ["/usr"])
        let missingFollowers = try #require(
            missingAnalysis.notes.first {
                $0.kind == .sourceMissingBaseline && $0.source == .readData
            }
        )
        #expect(missingFollowers.paths == ["/usr"])
        #expect(missingFollowers.operations.contains(.processExecution))

        var writeTreeRules = defaults.defaultTree(for: .writeData).rules
        writeTreeRules.append(EngineSandboxFileRule(path: "/Users/quiper-test-user/Shared"))
        var writeWithoutReadConfiguration = EngineSandboxFileAccessConfiguration()
        writeWithoutReadConfiguration.setConfiguration(
            .independent(EngineSandboxFileTree(rules: writeTreeRules)),
            for: .writeData,
            defaults: defaults
        )
        let writeAnalysis = EngineSandboxFileAccessAnalyzer.analyze(
            configuration: writeWithoutReadConfiguration,
            defaults: defaults
        )
        let writeWithoutRead = try #require(
            writeAnalysis.notes.first {
                $0.kind == .writeWithoutRead
                    && $0.paths == ["/Users/quiper-test-user/Shared"]
            }
        )
        #expect(writeWithoutRead.operations.contains(.writeData))
        #expect(writeWithoutRead.summaryText == "Write operations allow /Users/quiper-test-user/Shared, which Read File Data does not.")

        var emptyConfiguration = EngineSandboxFileAccessConfiguration()
        emptyConfiguration.setConfiguration(
            .independent(EngineSandboxFileTree(rules: [])),
            for: .readData,
            defaults: defaults
        )
        let emptyAnalysis = EngineSandboxFileAccessAnalyzer.analyze(
            configuration: emptyConfiguration,
            defaults: defaults
        )
        let emptyNote = try #require(
            emptyAnalysis.notes.first { $0.kind == .emptyPolicy && $0.operations == [.readData] }
        )
        #expect(emptyNote.summaryText.contains("terminal shells will not start"))
    }

    @Test func validator_RequiresCanonicalAbsolutePathsInsideTheirParent() throws {
        let canonicalize: (String) -> String = { path in
            if path.hasPrefix("/tmp/") {
                return "/private/tmp/" + String(path.dropFirst("/tmp/".count))
            }
            return path
        }

        #expect(
            try EngineSandboxFilePathValidator.exceptionPath(
                "  /tmp/Project/file.txt  ",
                parentPath: "/private/tmp/Project",
                existingSiblingPaths: [],
                canonicalize: canonicalize
            ) == "/private/tmp/Project/file.txt"
        )
        expectPathError(.empty) {
            try EngineSandboxFilePathValidator.exceptionPath(
                "   ",
                parentPath: "/",
                existingSiblingPaths: [],
                canonicalize: canonicalize
            )
        }
        expectPathError(.homeShortcut) {
            try EngineSandboxFilePathValidator.exceptionPath(
                "~/Library",
                parentPath: "/",
                existingSiblingPaths: [],
                canonicalize: canonicalize
            )
        }
        expectPathError(.relative) {
            try EngineSandboxFilePathValidator.exceptionPath(
                "System/Library",
                parentPath: "/",
                existingSiblingPaths: [],
                canonicalize: canonicalize
            )
        }
        expectPathError(.notInsideParent(canonicalPath: "/Systemic", parentPath: "/System")) {
            try EngineSandboxFilePathValidator.exceptionPath(
                "/Systemic",
                parentPath: "/System",
                existingSiblingPaths: [],
                canonicalize: canonicalize
            )
        }
        expectPathError(.notInsideParent(canonicalPath: "/System", parentPath: "/System")) {
            try EngineSandboxFilePathValidator.exceptionPath(
                "/System",
                parentPath: "/System",
                existingSiblingPaths: [],
                canonicalize: canonicalize
            )
        }
        expectPathError(.duplicate(path: "/System/Library")) {
            try EngineSandboxFilePathValidator.exceptionPath(
                "/System/Library",
                parentPath: "/System",
                existingSiblingPaths: ["/System/Library"],
                canonicalize: canonicalize
            )
        }

        let edited = try EngineSandboxFilePathValidator.editedPath(
            "/private/tmp/Project/new",
            originalPath: "/private/tmp/Project/old",
            parentPath: "/private/tmp/Project",
            siblingPaths: ["/private/tmp/Project/old", "/private/tmp/Project/sibling"],
            canonicalize: canonicalize
        )
        #expect(edited == "/private/tmp/Project/new")
        #expect(
            try EngineSandboxFilePathValidator.editedPath(
                "/private/tmp/Project/old",
                originalPath: "/private/tmp/Project/old",
                parentPath: "/private/tmp/Project",
                siblingPaths: ["/private/tmp/Project/old", "/private/tmp/Project/sibling"],
                canonicalize: canonicalize
            ) == "/private/tmp/Project/old"
        )
        expectPathError(.duplicate(path: "/private/tmp/Project/sibling")) {
            try EngineSandboxFilePathValidator.editedPath(
                "/private/tmp/Project/sibling",
                originalPath: "/private/tmp/Project/old",
                parentPath: "/private/tmp/Project",
                siblingPaths: ["/private/tmp/Project/old", "/private/tmp/Project/sibling"],
                canonicalize: canonicalize
            )
        }
    }

    @Test func profile_EmitsPerOperationDeniesRootLiteralsAndReadOnlyAliases() {
        let profile = EngineSandboxProfile.text(
            layout: layout,
            inbound: .none,
            outbound: .anyIP,
            userTemporaryDirectory: defaults.userTemporaryDirectory,
            fileAccess: EngineSandboxFileAccessConfiguration()
        )
        let lines = profile.split(separator: "\n").map(String.init)

        for operation in EngineSandboxFileOperation.allCases {
            #expect(lines.contains("(deny \(operation.rawValue))"))
            if operation.kind == .read {
                #expect(lines.contains("(allow \(operation.rawValue) (literal \"/\"))"))
            } else {
                #expect(!lines.contains("(allow \(operation.rawValue) (literal \"/\"))"))
            }
        }

        let sandboxRoot = EngineSandboxLayout.canonicalPath(of: layout.rootURL.path)
        #expect(lines.contains("(allow file-read-data (subpath \"/private/etc\"))"))
        #expect(lines.contains("(allow file-read-data (subpath \"\(defaults.userTemporaryDirectory)\"))"))
        #expect(lines.contains("(allow file-read-data (subpath \"\(sandboxRoot)\"))"))
        #expect(lines.contains("(allow file-write-data (subpath \"\(sandboxRoot)\"))"))
        #expect(lines.contains("(allow file-write-data (subpath \"\(defaults.userTemporaryDirectory)\"))"))
        #expect(lines.contains("(allow file-write-data (literal \"/dev/null\"))"))
        #expect(lines.contains("(allow file-write-data (literal \"/dev/tty\"))"))
        #expect(lines.contains("(allow file-write-data (subpath \"/dev/fd\"))"))
        #expect(!lines.contains("(allow file-write-data (subpath \"/dev\"))"))
        #expect(!lines.contains("(allow file-write-data (subpath \"/usr\"))"))
        #expect(lines.contains("(allow file-read-metadata (literal \"/etc\"))"))
        #expect(lines.contains("(allow file-read-data (literal \"/var\"))"))
        #expect(profile.contains("(deny file-write*)"))
        #expect(!profile.contains("(allow file-write*"))

        for operation in EngineSandboxFileOperation.allCases where operation.kind == .write {
            #expect(!lines.contains("(allow \(operation.rawValue) (literal \"/var\"))"))
            #expect(!lines.contains("(allow \(operation.rawValue) (literal \"/tmp\"))"))
            #expect(!lines.contains("(allow \(operation.rawValue) (literal \"/etc\"))"))
        }
    }

    @Test func profile_CanonicalizesRulesAndEmitsParentsBeforeChildren() throws {
        let tree = EngineSandboxFileTree(rules: [
            EngineSandboxFileRule(
                path: "/tmp/quiper-file-policy",
                children: [
                    EngineSandboxFileRule(
                        path: "/tmp/quiper-file-policy/secret",
                        children: [
                            EngineSandboxFileRule(path: "/tmp/quiper-file-policy/secret/allowed")
                        ]
                    )
                ]
            ),
            EngineSandboxFileRule(path: "/etc/hosts")
        ])
        var configuration = EngineSandboxFileAccessConfiguration()
        configuration.entries[.readData] = .independent(tree)

        let lines = EngineSandboxFilePolicyCompiler.render(
            layout: layout,
            fileAccess: configuration,
            userTemporaryDirectory: defaults.userTemporaryDirectory,
            helperExecutablePath: nil
        )

        let operationDeny = try #require(lines.firstIndex(of: "(deny file-read-data)"))
        let parentAllow = try #require(
            lines.firstIndex(of: "(allow file-read-data (subpath \"/private/tmp/quiper-file-policy\"))")
        )
        let childDeny = try #require(
            lines.firstIndex(of: "(deny file-read-data (subpath \"/private/tmp/quiper-file-policy/secret\"))")
        )
        let grandchildAllow = try #require(
            lines.firstIndex(of: "(allow file-read-data (subpath \"/private/tmp/quiper-file-policy/secret/allowed\"))")
        )
        let fileRule = try #require(
            lines.firstIndex(of: "(allow file-read-data (literal \"/private/etc/hosts\"))")
        )

        #expect(operationDeny < parentAllow)
        #expect(parentAllow < childDeny)
        #expect(childDeny < grandchildAllow)
        #expect(grandchildAllow < fileRule)
        #expect(lines.contains("(allow file-read-metadata (subpath \"/private/tmp/quiper-file-policy\"))"))
        #expect(!lines.contains("(allow file-write-data (subpath \"/private/tmp/quiper-file-policy\"))"))
    }

    @Test func compiler_AllowsTerminalIOCTLOnPseudoTerminalSlaves() {
        let configuration = EngineSandboxFileAccessConfiguration(entries: [
            .ioctl: .independent(EngineSandboxFileTree(rules: []))
        ])
        let lines = EngineSandboxFilePolicyCompiler.render(
            layout: layout,
            fileAccess: configuration,
            userTemporaryDirectory: defaults.userTemporaryDirectory,
            helperExecutablePath: nil
        )

        let operationDeny = lines.firstIndex(of: "(deny file-ioctl)")
        let terminalAllow = lines.firstIndex(of: "(allow file-ioctl (regex #\"^/dev/ttys[0-9]+$\"))")
        #expect(operationDeny != nil)
        #expect(terminalAllow != nil)
        if let operationDeny, let terminalAllow {
            #expect(operationDeny < terminalAllow)
        }
        #expect(lines.filter { $0.contains("(regex ") }.count == 1)
    }

    @Test func compiler_AllowsOnlyTheHelperExecutableForItsOwnOperations() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let appBundle = scratch.base.appendingPathComponent("Quiper.app", isDirectory: true)
        let executable = appBundle.appendingPathComponent("Contents/MacOS/QuiperEngineShell")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data().write(to: executable)

        let lines = EngineSandboxFilePolicyCompiler.render(
            layout: EngineSandboxLayout.layout(in: scratch.engine),
            fileAccess: EngineSandboxFileAccessConfiguration(),
            userTemporaryDirectory: EngineSandboxUserTemporaryDirectory.path(),
            helperExecutablePath: executable.path
        )
        let canonicalExecutable = EngineSandboxLayout.canonicalPath(of: executable.path)
        let executableArgument = EngineSandboxProfile.quoted(canonicalExecutable)
        let canonicalBundle = EngineSandboxLayout.canonicalPath(of: appBundle.path)
        let bundleArgument = EngineSandboxProfile.quoted(canonicalBundle)
        let helperOperations: Set<EngineSandboxFileOperation> = [
            .testExistence,
            .processExecution
        ]

        for operation in EngineSandboxFileOperation.allCases {
            let helperAllow = "(allow \(operation.rawValue) (literal \(executableArgument)))"
            if helperOperations.contains(operation) {
                #expect(lines.contains(helperAllow))
            } else {
                #expect(!lines.contains(helperAllow))
            }
            #expect(!lines.contains("(allow \(operation.rawValue) (subpath \(bundleArgument)))"))
            #expect(!lines.contains("(allow \(operation.rawValue) (literal \(bundleArgument)))"))
        }
    }

    @Test func compiler_EmitsHelperExecutableAllowBeforeUserRulesSoExceptionsCanDenyIt() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let appBundle = scratch.base.appendingPathComponent("Quiper.app", isDirectory: true)
        let executable = appBundle.appendingPathComponent("Contents/MacOS/QuiperEngineShell")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data().write(to: executable)

        let canonicalBase = EngineSandboxLayout.canonicalPath(of: scratch.base.path)
        let canonicalBundle = EngineSandboxLayout.canonicalPath(of: appBundle.path)
        let canonicalExecutable = EngineSandboxLayout.canonicalPath(of: executable.path)
        let tree = EngineSandboxFileTree(rules: [
            EngineSandboxFileRule(
                path: canonicalBase,
                children: [EngineSandboxFileRule(path: canonicalBundle)]
            )
        ])
        var configuration = EngineSandboxFileAccessConfiguration()
        configuration.entries[.readData] = .independent(tree)
        let lines = EngineSandboxFilePolicyCompiler.render(
            layout: EngineSandboxLayout.layout(in: scratch.engine),
            fileAccess: configuration,
            userTemporaryDirectory: EngineSandboxUserTemporaryDirectory.path(),
            helperExecutablePath: executable.path
        )

        let helperAllow = try #require(
            lines.firstIndex(
                of: "(allow process-exec (literal \(EngineSandboxProfile.quoted(canonicalExecutable))))"
            )
        )
        let userDeny = try #require(
            lines.firstIndex(
                of: "(deny process-exec (subpath \(EngineSandboxProfile.quoted(canonicalBundle))))"
            )
        )
        #expect(helperAllow < userDeny)
    }

    private func expectPathError(
        _ expected: EngineSandboxFilePathError,
        _ body: () throws -> String
    ) {
        do {
            _ = try body()
            Issue.record("Expected \(expected)")
        } catch let error as EngineSandboxFilePathError {
            #expect(error == expected)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
