import Foundation
import Testing
@testable import Quiper

/// Covers the gate that makes a mounted volume usable: the engine unlocks
/// only when the one-time downloads migration succeeded, so a failed move is
/// retried on the next unlock instead of hiding files in the legacy folder.
@MainActor
struct EncryptedVolumeManagerAdoptionTests {

    @Test func settle_UnlocksTheEngineOnceLegacyDownloadsMoved() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try FileManager.default.createDirectory(at: layout.legacyDownloadsURL, withIntermediateDirectories: true)
        try Data("report".utf8).write(to: layout.legacyDownloadsURL.appendingPathComponent("report.pdf"))
        let serviceID = UUID()
        defer { EncryptedVolumeManager.shared.markLocked(serviceID) }

        try EncryptedVolumeManager.shared.settleMountedVolume(for: serviceID, layout: layout)

        #expect(EncryptedVolumeManager.shared.isUnlocked(for: serviceID))
        #expect(
            try Data(contentsOf: layout.downloadsURL.appendingPathComponent("report.pdf")) == Data("report".utf8)
        )
    }

    @Test func settle_LeavesTheEngineLockedWhenTheMigrationThrows() throws {
        let scratch = try EngineSandboxTestSupport.makeEngineDirectory()
        defer { try? FileManager.default.removeItem(at: scratch.base) }
        let layout = EngineSandboxLayout.layout(in: scratch.engine)
        try FileManager.default.createDirectory(at: layout.legacyDownloadsURL, withIntermediateDirectories: true)
        try Data("report".utf8).write(to: layout.legacyDownloadsURL.appendingPathComponent("report.pdf"))
        // A file where the Downloads directory must go makes createDirectory fail.
        try FileManager.default.createDirectory(at: layout.homeURL, withIntermediateDirectories: true)
        try Data("blocker".utf8).write(to: layout.downloadsURL)
        let serviceID = UUID()
        defer { EncryptedVolumeManager.shared.markLocked(serviceID) }

        #expect(throws: (any Error).self) {
            try EncryptedVolumeManager.shared.settleMountedVolume(for: serviceID, layout: layout)
        }

        #expect(!EncryptedVolumeManager.shared.isUnlocked(for: serviceID))
        #expect(
            FileManager.default.fileExists(
                atPath: layout.legacyDownloadsURL.appendingPathComponent("report.pdf").path
            )
        )
    }
}
