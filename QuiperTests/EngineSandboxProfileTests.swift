import Foundation
import Testing
@testable import Quiper

/// Covers the Seatbelt profile the engine shell runs under: the combined
/// filesystem rules and the independent inbound and outbound IP scopes.
@MainActor
struct EngineSandboxProfileTests {

    private let layout = EngineSandboxLayout.layout(in: URL(fileURLWithPath: "/tmp/engine"))
    private let userTemporaryDirectory = "/private/var/folders/aa/bb/T"

    private func text(
        inbound: EngineSandboxInbound = .none,
        outbound: EngineSandboxOutbound
    ) -> String {
        EngineSandboxProfile.text(
            layout: layout,
            inbound: inbound,
            outbound: outbound,
            userTemporaryDirectory: userTemporaryDirectory
        )
    }

    @Test func profile_DeniesOperationsThenAllowsDefaultReadAndWriteBaselines() {
        let profile = text(outbound: .anyIP)
        let lines = profile.split(separator: "\n").map(String.init)

        #expect(lines.contains("(version 1)"))
        #expect(lines.contains("(deny file-read-data)"))
        #expect(lines.contains("(deny file-write-data)"))
        #expect(lines.contains("(deny file-write*)"))
        for allowedPath in [layout.rootURL.path, userTemporaryDirectory] {
            #expect(
                lines.contains("(allow file-read-data (subpath \"\(allowedPath)\"))")
            )
            #expect(
                lines.contains("(allow file-write-data (subpath \"\(allowedPath)\"))")
            )
        }
        #expect(lines.contains("(allow file-write-data (literal \"/dev/null\"))"))
        #expect(lines.contains("(allow file-write-data (literal \"/dev/tty\"))"))
        #expect(lines.contains("(allow file-write-data (subpath \"/dev/fd\"))"))
        #expect(!lines.contains("(allow file-write-data (subpath \"/dev\"))"))
        // A sibling with the same prefix is not inside the root.
        #expect(!profile.contains("(subpath \"\(layout.rootURL.path)x\")"))
    }

    @Test func profile_DeniesListeningAndIncomingIPSocketsWhenInboundIsNone() {
        let profile = text(inbound: .none, outbound: .anyIP)

        // The rule is "no IP servers at all": it covers UDP as well as TCP, so
        // UDP clients that bind a socket (`dig`, `host`) are expected to fail
        // while `getaddrinfo` and TCP tools keep working.
        #expect(profile.contains("(deny network-bind (local ip \"*:*\"))"))
        #expect(profile.contains("(deny network-inbound (local ip \"*:*\"))"))
        // A bare deny on bind would also take down unix-socket IPC.
        #expect(!profile.contains("(deny network-bind)\n"))
        #expect(!profile.contains("(deny network-inbound)\n"))
    }

    @Test func profile_LeavesInboundOpenWhenInboundIsAny() {
        let profile = text(inbound: .any, outbound: .anyIP)

        #expect(!profile.contains("network-bind"))
        #expect(!profile.contains("network-inbound"))
        #expect(!profile.contains("network-outbound"))
    }

    @Test func profile_AnyIPLeavesOutboundOpen() {
        #expect(!text(outbound: .anyIP).contains("network-outbound"))
    }

    @Test func profile_NoneDeniesEveryOutboundIP() {
        let lines = text(outbound: .none).split(separator: "\n").map(String.init)

        #expect(lines.contains("(deny network-outbound (remote ip \"*:*\"))"))
        // A bare deny also blocks unix-socket connect, taking down ssh-agent,
        // tmux, and mDNSResponder; the outbound deny must name remote IPs.
        #expect(!lines.contains("(deny network-outbound)"))
        #expect(!lines.contains { $0.contains("(allow network-outbound") })
    }

    @Test func profile_LocalhostOnlyDeniesOutboundThenAllowsLocalhost() throws {
        let lines = text(outbound: .localhostOnly).split(separator: "\n").map(String.init)
        let denyIndex = try #require(lines.firstIndex(of: "(deny network-outbound (remote ip \"*:*\"))"))
        let allowIndex = try #require(
            lines.firstIndex(of: "(allow network-outbound (remote ip \"localhost:*\"))")
        )

        #expect(denyIndex < allowIndex)
        // A bare deny also blocks unix-socket connect, taking down ssh-agent,
        // tmux, and mDNSResponder; the outbound deny must name remote IPs.
        #expect(!lines.contains("(deny network-outbound)"))
        // Nothing may reopen outbound through a local-endpoint match: that
        // pattern matches every socket's local address and reopens the Mac.
        #expect(!lines.contains { $0.contains("network-outbound") && $0.contains("(local ip") })
    }

    @Test func profile_CombinesIndependentInboundAndOutboundScopes() {
        let listeningWithLocalhostOutbound = text(inbound: .any, outbound: .localhostOnly)
        #expect(!listeningWithLocalhostOutbound.contains("network-bind"))
        #expect(!listeningWithLocalhostOutbound.contains("network-inbound"))
        #expect(listeningWithLocalhostOutbound.contains("(deny network-outbound (remote ip \"*:*\"))"))
        #expect(listeningWithLocalhostOutbound.contains("(allow network-outbound (remote ip \"localhost:*\"))"))

        let fullyClosed = text(inbound: .none, outbound: .none)
        #expect(fullyClosed.contains("(deny network-inbound (local ip \"*:*\"))"))
        #expect(fullyClosed.contains("(deny network-outbound (remote ip \"*:*\"))"))
    }

    @Test func profile_OmitsTheTempDirectoryRuleWhenThereIsNoTempDirectory() {
        let profile = EngineSandboxProfile.text(
            layout: layout,
            inbound: .none,
            outbound: .anyIP,
            userTemporaryDirectory: ""
        )

        #expect(profile.contains("(allow file-read-data (subpath \"\(layout.rootURL.path)\"))"))
        #expect(profile.contains("(allow file-write-data (subpath \"\(layout.rootURL.path)\"))"))
        #expect(!profile.contains("(subpath \"\")"))
    }

    @Test func quoted_EscapesQuotesAndBackslashes() {
        #expect(EngineSandboxProfile.quoted("/Users/a/My \"Project\"/sandbox") == "\"/Users/a/My \\\"Project\\\"/sandbox\"")
        #expect(EngineSandboxProfile.quoted("/Users/a/back\\slash") == "\"/Users/a/back\\\\slash\"")
        #expect(EngineSandboxProfile.quoted("/plain/path") == "\"/plain/path\"")
    }
}
