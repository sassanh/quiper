import Foundation
import Testing
@testable import Quiper

/// Covers moving a secure engine's pre-sandbox `Downloads` folder into the
/// jailed home: every item lands once, nothing is overwritten, and a second
/// run finds nothing to do.
@MainActor
struct EngineSandboxDownloadsMigrationTests {

    @Test func run_MovesLegacyDownloadsIntoTheSandboxHomeAndRemovesTheOldFolder() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        let legacy = layout.legacyDownloadsURL
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("report".utf8).write(to: legacy.appendingPathComponent("report.pdf"))
        try FileManager.default.createDirectory(
            at: legacy.appendingPathComponent("attachments", isDirectory: true),
            withIntermediateDirectories: true
        )
        try Data("notes".utf8).write(to: legacy.appendingPathComponent("attachments/notes.txt"))

        let outcome = try EngineSandboxDownloadsMigration.run(for: layout)

        #expect(outcome.moved == ["attachments", "report.pdf"])
        #expect(outcome.kept.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        #expect(
            try Data(contentsOf: layout.downloadsURL.appendingPathComponent("report.pdf")) == Data("report".utf8)
        )
        #expect(
            try Data(contentsOf: layout.downloadsURL.appendingPathComponent("attachments/notes.txt")) == Data("notes".utf8)
        )
    }

    @Test func run_KeepsBothCopiesWhenTheNewFolderAlreadyHoldsTheName() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        let legacy = layout.legacyDownloadsURL
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: layout.downloadsURL, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: legacy.appendingPathComponent("report.pdf"))
        try Data("new".utf8).write(to: layout.downloadsURL.appendingPathComponent("report.pdf"))
        try Data("only old".utf8).write(to: legacy.appendingPathComponent("fresh.txt"))

        let outcome = try EngineSandboxDownloadsMigration.run(for: layout)

        #expect(outcome.kept == ["report.pdf"])
        #expect(outcome.moved == ["fresh.txt"])
        #expect(try Data(contentsOf: layout.downloadsURL.appendingPathComponent("report.pdf")) == Data("new".utf8))
        #expect(try Data(contentsOf: legacy.appendingPathComponent("report.pdf")) == Data("old".utf8))
        #expect(try Data(contentsOf: layout.downloadsURL.appendingPathComponent("fresh.txt")) == Data("only old".utf8))
    }

    @Test func run_SecondRunChangesNothing() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        let legacy = layout.legacyDownloadsURL
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("report".utf8).write(to: legacy.appendingPathComponent("report.pdf"))
        try EngineSandboxDownloadsMigration.run(for: layout)

        let secondRun = try EngineSandboxDownloadsMigration.run(for: layout)

        #expect(secondRun == EngineSandboxDownloadsMigration.Outcome())
        #expect(try Data(contentsOf: layout.downloadsURL.appendingPathComponent("report.pdf")) == Data("report".utf8))
    }

    @Test func run_DoesNothingWithoutALegacyFolder() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)

        let outcome = try EngineSandboxDownloadsMigration.run(for: layout)

        #expect(outcome == EngineSandboxDownloadsMigration.Outcome())
        #expect(!FileManager.default.fileExists(atPath: layout.downloadsURL.path))
    }

    @Test func run_LeavesAFileNamedDownloadsAlone() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try Data("not a folder".utf8).write(to: layout.legacyDownloadsURL)

        let outcome = try EngineSandboxDownloadsMigration.run(for: layout)

        #expect(outcome == EngineSandboxDownloadsMigration.Outcome())
        #expect(try Data(contentsOf: layout.legacyDownloadsURL) == Data("not a folder".utf8))
        #expect(!FileManager.default.fileExists(atPath: layout.downloadsURL.path))
    }
}
