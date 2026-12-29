import AppKit

@MainActor
enum GhosttyConfigStorage {
    static var configURL: URL {
        SettingsPersistence.settingsFile
            .deletingLastPathComponent()
            .appendingPathComponent("ghostty.conf", isDirectory: false)
    }

    static var defaultConfigURL: URL? {
        Bundle.main.url(forResource: "ghostty", withExtension: "conf")
    }

    static var defaultConfig: String {
        guard let url = defaultConfigURL,
              let contents = try? String(contentsOf: url, encoding: .utf8) else {
            return "# Global Ghostty configuration\n"
        }
        return contents
    }

    static func loadConfig() -> String {
        (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
    }

    static func saveConfig(_ text: String) {
        try? FileManager.default.createDirectory(
            at: configURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        TextFileStorage.save(text, to: configURL)
    }

    static func deleteConfig() {
        try? FileManager.default.removeItem(at: configURL)
    }

    static func openInDefaultEditor(contents: String) {
        saveConfig(contents)
        NSWorkspace.shared.open(configURL)
    }

    static func revealInFinder(contents: String) {
        saveConfig(contents)
        NSWorkspace.shared.activateFileViewerSelecting([configURL])
    }

    static func copyPath(contents: String) {
        saveConfig(contents)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(configURL.path, forType: .string)
    }
}
