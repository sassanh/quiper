import Foundation

/// Whether a jailed engine shell may accept inbound IP connections.
/// Seatbelt cannot scope listening to loopback: `localhost` in a local-address
/// filter means every address owned by this Mac, so the enforceable choices
/// are no listening or listening on all host interfaces.
enum EngineSandboxInbound: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case any

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "None"
        case .any: return "Any"
        }
    }
}

/// How a jailed engine shell may open outbound IP connections. Seatbelt can
/// tell localhost apart from other hosts but cannot name a specific address
/// or subnet, so these three modes are the whole outbound switch. Unix
/// sockets stay reachable in every mode.
enum EngineSandboxOutbound: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case localhostOnly = "localhost"
    case anyIP = "any"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return "None"
        case .localhostOnly: return "Localhost"
        case .anyIP: return "Any"
        }
    }
}
