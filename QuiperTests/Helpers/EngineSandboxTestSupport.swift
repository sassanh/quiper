import Foundation

/// Builds throwaway engine directories for the engine sandbox tests.
enum EngineSandboxTestSupport {
    /// Creates a scratch directory holding an engine directory named `engine`.
    /// The caller removes `base` when done.
    static func makeEngineDirectory() throws -> (base: URL, engine: URL) {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("quiper-engine-sandbox-\(UUID().uuidString)", isDirectory: true)
        let engine = base.appendingPathComponent("engine", isDirectory: true)
        try FileManager.default.createDirectory(at: engine, withIntermediateDirectories: true)
        return (base, engine)
    }
}
