import Foundation

/// Where a jailed engine shell keeps its files. Everything the shell may
/// write inside the engine lives under one root — `<engine-directory>/sandbox`
/// — so the engine's WebKit store and host files at the engine directory's
/// root stay out of reach of the default write baseline.
///
/// The layout is a plain value derived from the engine's directory: the
/// mounted sparsebundle for a secure engine, the ordinary WebKit store folder
/// for a non-secure one. The stored directory is resolved through symlinks
/// because Seatbelt matches the kernel's canonical vnode path, not the path
/// the caller happened to type.
nonisolated struct EngineSandboxLayout: Equatable, Sendable {
    /// Name of the jail root inside the engine directory.
    static let rootDirectoryName = "sandbox"

    /// The engine's directory: the mounted secure volume, or the WebKit
    /// store folder of a non-secure engine.
    let engineDirectoryURL: URL

    /// The jail root included in the default read and write baselines.
    var rootURL: URL {
        engineDirectoryURL.appendingPathComponent(Self.rootDirectoryName, isDirectory: true)
    }

    /// Sandbox prefix for Quiper's helper commands (symlinks to the single
    /// engine helper binary, managed by `EngineSandboxCommands`) and any other
    /// tools installed into this engine.
    var binURL: URL { rootURL.appendingPathComponent("bin", isDirectory: true) }
    var libURL: URL { rootURL.appendingPathComponent("lib", isDirectory: true) }
    var etcURL: URL { rootURL.appendingPathComponent("etc", isDirectory: true) }
    /// The shell's `TMPDIR`.
    var tmpURL: URL { rootURL.appendingPathComponent("tmp", isDirectory: true) }
    /// The shell's `HOME` and working directory.
    var homeURL: URL { rootURL.appendingPathComponent("home", isDirectory: true) }
    /// Where a secure engine's downloads land.
    var downloadsURL: URL { homeURL.appendingPathComponent("Downloads", isDirectory: true) }
    /// Where a secure engine kept its downloads before the jail existed.
    var legacyDownloadsURL: URL { engineDirectoryURL.appendingPathComponent("Downloads", isDirectory: true) }

    /// The layout of the engine stored at `engineDirectoryURL`, with the
    /// directory canonicalized. Seatbelt matches the kernel's vnode path, so
    /// a path that still runs through a symlink would allow nothing.
    static func layout(in engineDirectoryURL: URL) -> EngineSandboxLayout {
        EngineSandboxLayout(
            engineDirectoryURL: URL(fileURLWithPath: canonicalPath(of: engineDirectoryURL.path), isDirectory: true)
        )
    }

    /// The path the kernel compares against, with symlinks resolved all the
    /// way through. Foundation's `resolvingSymlinksInPath()` leaves `/var`
    /// and `/tmp` unexpanded because macOS treats the `/private` prefix as
    /// implied; Seatbelt does not, so a profile naming `/var/...` would never
    /// match a vnode whose path is `/private/var/...`. A path that does not
    /// exist yet resolves its longest existing prefix and keeps the rest.
    static func canonicalPath(of path: String) -> String {
        var cursor = URL(fileURLWithPath: path).standardizedFileURL
        var trailingComponents: [String] = []
        while !FileManager.default.fileExists(atPath: cursor.path) {
            let parent = cursor.deletingLastPathComponent()
            if parent.path == cursor.path {
                return path
            }
            trailingComponents.insert(cursor.lastPathComponent, at: 0)
            cursor = parent
        }
        guard let resolved = realPath(cursor.path) else { return path }
        guard !trailingComponents.isEmpty else { return resolved }
        let suffix = trailingComponents.joined(separator: "/")
        return resolved == "/" ? "/" + suffix : resolved + "/" + suffix
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The directories the layout promises, parents first.
    var directories: [URL] {
        [rootURL, binURL, libURL, etcURL, tmpURL, homeURL, downloadsURL]
    }

    /// Why a layout could not be created on disk.
    enum CreationError: LocalizedError {
        case missingEngineDirectory(URL)

        var errorDescription: String? {
            switch self {
            case .missingEngineDirectory(let directory):
                return "the engine directory does not exist: \(directory.path)"
            }
        }
    }

    /// Creates every directory of the layout. The engine directory itself
    /// must already exist: creating it would make a locked or missing volume
    /// look present, and the mount code would move the stray folder aside on
    /// the next unlock.
    func createDirectories() throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: engineDirectoryURL.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw CreationError.missingEngineDirectory(engineDirectoryURL)
        }
        for directory in directories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }
}
