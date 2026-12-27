import AppKit
import Foundation
import UniformTypeIdentifiers

/// Decides whether a URL printed by a terminal program may be handed to
/// Launch Services. Terminal output is untrusted: it can disguise a target
/// with invisible characters or name an executable file, so only well-known
/// schemes open directly and everything else needs the user's approval.
enum TerminalURLPolicy {
    private enum Decision {
        case allow(URL)
        case confirm(URL)
        case deny(String)
    }

    static func open(
        _ string: String,
        presenter: NSWindow?,
        opener: URLOpening = NSWorkspace.shared
    ) -> Bool {
        switch decision(for: string) {
        case .allow(let url):
            return opener.open(url)

        case .confirm(let url):
            return confirmOpening(url, presenter: presenter, opener: opener)

        case .deny(let reason):
            presentBlockedAlert(reason, presenter: presenter)
            return false
        }
    }

    // MARK: - Policy

    private static func decision(for string: String) -> Decision {
        guard !string.isEmpty else {
            return .deny("The target is not an absolute URL with a scheme.")
        }
        guard !containsUnsafeCharacters(string) else {
            return .deny("The target contains invisible or line-breaking characters.")
        }
        guard let url = URL(string: string),
              let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty else {
            return .deny("The target is not an absolute URL with a scheme.")
        }

        switch scheme {
        case "http", "https":
            guard let host = url.host, !host.isEmpty else {
                return .deny("The web target does not contain a valid host.")
            }
            return .allow(url)

        case "mailto":
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  !components.path.isEmpty else {
                return .deny("The target is not an absolute URL with a scheme.")
            }
            return .allow(url)

        case "file":
            return fileDecision(for: url)

        default:
            // A custom scheme can reach any handler registered with Launch
            // Services; show the target before dispatching it.
            return .confirm(url)
        }
    }

    private static func fileDecision(for url: URL) -> Decision {
        guard url.isFileURL, url.query == nil, url.fragment == nil else {
            return .deny("The target is not an absolute URL with a scheme.")
        }
        if let host = url.host,
           !host.isEmpty,
           host.caseInsensitiveCompare("localhost") != .orderedSame {
            return .deny("The target is not an absolute URL with a scheme.")
        }

        let canonicalURL = url.standardizedFileURL.resolvingSymlinksInPath()
        let values: URLResourceValues
        do {
            values = try canonicalURL.resourceValues(forKeys: [
                .contentTypeKey,
                .isDirectoryKey,
                .isExecutableKey,
                .isRegularFileKey,
            ])
        } catch {
            return .deny("The local target does not exist or is not a regular file or directory.")
        }

        guard values.isDirectory == true || values.isRegularFile == true else {
            return .deny("The local target does not exist or is not a regular file or directory.")
        }
        guard !isUnsafeFile(canonicalURL, values: values) else {
            return .deny("Opening this local target could execute code.")
        }
        return .allow(canonicalURL)
    }

    private static func isUnsafeFile(_ url: URL, values: URLResourceValues) -> Bool {
        if unsafePathExtensions.contains(url.pathExtension.lowercased()) {
            return true
        }
        if let contentType = values.contentType,
           unsafeContentTypes.contains(where: { contentType.conforms(to: $0) }) {
            return true
        }
        return values.isDirectory != true && values.isExecutable == true
    }

    private static func containsUnsafeCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x00...0x1F, 0x7F...0x9F:
                return true
            case 0x061C, 0x200B...0x200F, 0x202A...0x202E, 0x2066...0x2069:
                return true
            case 0x2028...0x2029:
                return true
            case 0x2060, 0xFEFF:
                return true
            default:
                return false
            }
        }
    }

    private static let unsafePathExtensions: Set<String> = [
        "action", "app", "applescript", "class", "command", "desktop", "inetloc",
        "jar", "mobileconfig", "mpkg", "pkg", "scpt", "terminal", "tool", "url",
        "webloc", "workflow",
    ]

    private static let unsafeContentTypes: [UTType] = [
        .application,
        .executable,
        .script,
    ]

    // MARK: - Presentation

    private static func confirmOpening(
        _ url: URL,
        presenter: NSWindow?,
        opener: URLOpening
    ) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Open This Link?"
        alert.informativeText = displayString(for: url)
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Open Link")

        let response = run(alert, presenter: presenter)
        guard response == .alertSecondButtonReturn else { return false }
        return opener.open(url)
    }

    private static func presentBlockedAlert(_ reason: String, presenter: NSWindow?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Link Blocked"
        alert.informativeText = reason
        alert.addButton(withTitle: "OK")
        _ = run(alert, presenter: presenter)
    }

    private static func run(_ alert: NSAlert, presenter: NSWindow?) -> NSApplication.ModalResponse {
        // The terminal action callback is synchronous: the URL must be
        // accepted or refused before libghostty continues, so a modal alert
        // is the only presentation that can carry the answer back.
        _ = presenter
        return alert.runModal()
    }

    private static func displayString(for url: URL) -> String {
        let normalized = url.isFileURL
            ? url.standardizedFileURL.resolvingSymlinksInPath().path
            : url.absoluteString
        var result = ""
        result.reserveCapacity(normalized.count)
        for scalar in normalized.unicodeScalars {
            if containsUnsafeCharacters(String(scalar)) {
                result += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
