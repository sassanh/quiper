import Foundation
import Testing
@testable import Quiper

/// Covers the Seatbelt profile the engine shell runs under: a write-jail on
/// the sandbox root, no listening or incoming IP sockets, and the two outbound
/// modes.
@MainActor
struct EngineSandboxProfileTests {

    private let layout = EngineSandboxLayout.layout(in: URL(fileURLWithPath: "/tmp/engine"))
    private let userTemporaryDirectory = "/private/var/folders/aa/bb/T"

    private func text(outbound: EngineSandboxOutbound) -> String {
        EngineSandboxProfile.text(
            layout: layout,
            outbound: outbound,
            userTemporaryDirectory: userTemporaryDirectory
        )
    }

    @Test func profile_DeniesWritesAndAllowsOnlyTheSandboxTheTempDirectoryAndDevices() {
        let profile = text(outbound: .anyIP)

        #expect(profile.contains("(version 1)"))
        #expect(profile.contains("(deny file-write*)"))
        let allowLines = profile.split(separator: "\n").filter { $0.contains("(allow file-write*") }
        #expect(allowLines.count == 1)
        for allowedPath in [layout.rootURL.path, userTemporaryDirectory, "/dev"] {
            #expect(profile.contains("(subpath \"\(allowedPath)\")"))
        }
        // A sibling with the same prefix is not inside the root.
        #expect(!profile.contains("(subpath \"\(layout.rootURL.path)x\")"))
    }

    @Test func profile_DeniesListeningAndIncomingIPSocketsButLeavesUnixSocketsOpen() {
        let profile = text(outbound: .anyIP)

        // The rule is "no IP servers at all": it covers UDP as well as TCP, so
        // UDP clients that bind a socket (`dig`, `host`) are expected to fail
        // while `getaddrinfo` and TCP tools keep working.
        #expect(profile.contains("(deny network-bind (local ip \"*:*\"))"))
        #expect(profile.contains("(deny network-inbound (local ip \"*:*\"))"))
        // A bare deny on bind would also take down unix-socket IPC.
        #expect(!profile.contains("(deny network-bind)\n"))
        #expect(!profile.contains("(deny network-inbound)\n"))
    }

    @Test func profile_AnyIPLeavesOutboundOpen() {
        #expect(!text(outbound: .anyIP).contains("network-outbound"))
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

    @Test func profile_OmitsTheTempDirectoryRuleWhenThereIsNoTempDirectory() {
        let profile = EngineSandboxProfile.text(
            layout: layout,
            outbound: .anyIP,
            userTemporaryDirectory: ""
        )

        #expect(profile.contains("(subpath \"\(layout.rootURL.path)\")"))
        #expect(!profile.contains("(subpath \"\")"))
    }

    @Test func quoted_EscapesQuotesAndBackslashes() {
        #expect(EngineSandboxProfile.quoted("/Users/a/My \"Project\"/sandbox") == "\"/Users/a/My \\\"Project\\\"/sandbox\"")
        #expect(EngineSandboxProfile.quoted("/Users/a/back\\slash") == "\"/Users/a/back\\\\slash\"")
        #expect(EngineSandboxProfile.quoted("/plain/path") == "\"/plain/path\"")
    }
}
