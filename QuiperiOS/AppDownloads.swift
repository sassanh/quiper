import Foundation

/// The Files-accessible folder where the iOS app saves downloads. Shared by
/// the download delegate that writes files and the session menu that browses
/// the folder.
enum AppDownloads {
    static var folderURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Downloads", isDirectory: true)
    }

    /// Ensures the folder exists so a browser can open it even before the
    /// first download creates it.
    static func ensureFolder() -> URL? {
        guard let folderURL else { return nil }
        try? FileManager.default.createDirectory(
            at: folderURL,
            withIntermediateDirectories: true
        )
        return folderURL
    }
}
