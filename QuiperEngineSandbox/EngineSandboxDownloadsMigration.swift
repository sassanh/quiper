import Foundation

/// Moves a secure engine's downloads folder from the engine directory's root
/// into the jailed home, where downloads now land.
///
/// Eligibility comes from the filesystem alone: the legacy folder's existence
/// is the whole predicate, and a non-secure engine never has one. Every move
/// is a same-volume rename. Nothing already in the new folder is overwritten:
/// a colliding item stays in the legacy folder so a retry after a partial
/// move cannot lose either copy, and the legacy folder is removed only once
/// it is empty. Re-running after a complete move therefore changes nothing.
enum EngineSandboxDownloadsMigration {
    struct Outcome: Equatable {
        var moved: [String] = []
        var kept: [String] = []
    }

    @discardableResult
    static func run(for layout: EngineSandboxLayout) throws -> Outcome {
        let fileManager = FileManager.default
        let legacyDirectory = layout.legacyDownloadsURL
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: legacyDirectory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return Outcome()
        }
        try fileManager.createDirectory(at: layout.downloadsURL, withIntermediateDirectories: true)
        let items = try fileManager.contentsOfDirectory(
            at: legacyDirectory,
            includingPropertiesForKeys: nil
        ).sorted { $0.lastPathComponent < $1.lastPathComponent }

        var outcome = Outcome()
        for item in items {
            let destination = layout.downloadsURL.appendingPathComponent(item.lastPathComponent)
            if fileManager.fileExists(atPath: destination.path) {
                outcome.kept.append(item.lastPathComponent)
                continue
            }
            try fileManager.moveItem(at: item, to: destination)
            outcome.moved.append(item.lastPathComponent)
        }
        if (try? fileManager.contentsOfDirectory(atPath: legacyDirectory.path))?.isEmpty == true {
            try fileManager.removeItem(at: legacyDirectory)
        }
        return outcome
    }
}
