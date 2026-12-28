import Foundation

/// Reads the version of the Quiper app that owns the running engine helper.
enum EngineSandboxAppVersion {
    /// The version of the app bundle containing `executableURL`, resolving
    /// command symlinks back to the helper inside the app first.
    static func displayString(forExecutableURL executableURL: URL) -> String {
        let executablePath = EngineSandboxLayout.canonicalPath(of: executableURL.path)
        let bundleURL = URL(fileURLWithPath: executablePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        guard bundleURL.pathExtension == "app", let bundle = Bundle(url: bundleURL) else {
            return "Unknown"
        }
        return bundle.versionDisplayString
    }

    static func displayString() -> String {
        displayString(forExecutableURL: EngineSandboxExecutable.currentURL())
    }
}

extension EngineSandboxCommand {
    /// `qpr-version`: prints the Quiper version that owns this sandbox helper.
    static let version = EngineSandboxCommand(name: "version") { _ in
        print(EngineSandboxAppVersion.displayString())
        return 0
    }
}
