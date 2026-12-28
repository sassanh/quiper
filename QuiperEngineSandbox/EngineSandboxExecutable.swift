import Foundation

/// Resolves the running engine helper executable, even when it was launched
/// through a command symlink in an engine's `sandbox/bin`.
enum EngineSandboxExecutable {
    static func currentURL() -> URL {
        var size = UInt32(PATH_MAX)
        var buffer = [CChar](repeating: 0, count: Int(size))
        if _NSGetExecutablePath(&buffer, &size) == 0 {
            return URL(fileURLWithPath: String(cString: buffer))
        }
        return URL(fileURLWithPath: CommandLine.arguments[0])
    }
}
