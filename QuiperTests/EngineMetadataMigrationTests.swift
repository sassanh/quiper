import XCTest
@testable import Quiper

@MainActor
final class EngineMetadataMigrationTests: XCTestCase {
    func testLoadMetadataReturnsUnmigratedServiceUnchanged() throws {
        let service = Service(
            name: "Legacy Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            customCSS: "body { color: red; }"
        )
        let originalServices = Settings.shared.services
        defer { Settings.shared.services = originalServices }
        Settings.shared.services = [service]

        let loaded = try EngineMetadataMigrationManager.shared.loadMetadataForUnlockedService(service.id)
        XCTAssertEqual(loaded.id, service.id)
        XCTAssertEqual(loaded.url, service.url)
        XCTAssertEqual(loaded.focus_selector, service.focus_selector)
        XCTAssertEqual(loaded.customCSS, service.customCSS)
    }

    func testLoadMetadataReportsMissingMigratedMetadata() {
        var service = Service(
            name: "Migrated Engine",
            url: "",
            focus_selector: "",
            isEncrypted: true,
            hasMigratedMetadata: true
        )
        service.id = UUID()

        let originalServices = Settings.shared.services
        defer { Settings.shared.services = originalServices }
        Settings.shared.services = [service]

        XCTAssertThrowsError(
            try EngineMetadataMigrationManager.shared.loadMetadataForUnlockedService(service.id)
        ) { error in
            XCTAssertTrue(error.localizedDescription.contains("Failed to read metadata from secure storage"))
        }
    }

    func testSecuredMetadataRoundTripsRestoreTerminalStateAfterRelaunch() throws {
        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            restoreTerminalStateAfterRelaunch: false
        )

        let metadata = SecuredEngineMetadata(from: service)
        let decoded = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: JSONEncoder().encode(metadata)
        )
        decoded.apply(to: &service)
        XCTAssertFalse(service.restoreTerminalStateAfterRelaunch)

        let data = try JSONEncoder().encode(service)
        let decodedService = try JSONDecoder().decode(Service.self, from: data)
        XCTAssertFalse(decodedService.restoreTerminalStateAfterRelaunch)
    }

    func testLegacySecuredMetadataDefaultsRestoreTerminalStateToEnabled() throws {
        let json = """
        {"url":"https://example.com","focus_selector":"#prompt"}
        """
        let metadata = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: Data(json.utf8)
        )
        XCTAssertTrue(metadata.restoreTerminalStateAfterRelaunch)

        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            restoreTerminalStateAfterRelaunch: false
        )
        metadata.apply(to: &service)
        XCTAssertTrue(service.restoreTerminalStateAfterRelaunch)
    }

    func testSecuredMetadataIsAuthoritativeOverOuterRestoreTerminalState() throws {
        let json = """
        {"url":"https://example.com","focus_selector":"#prompt","preservePrompt":true,"restoreTerminalStateAfterRelaunch":false}
        """
        let metadata = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: Data(json.utf8)
        )

        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            restoreTerminalStateAfterRelaunch: true
        )
        metadata.apply(to: &service)
        XCTAssertFalse(service.restoreTerminalStateAfterRelaunch)
    }

    func testSecuredMetadataRoundTripsSandboxNetworkModes() throws {
        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            sandboxInbound: .any,
            sandboxOutbound: .none
        )

        let metadata = SecuredEngineMetadata(from: service)
        let decoded = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: JSONEncoder().encode(metadata)
        )
        service.sandboxInbound = .none
        service.sandboxOutbound = .anyIP
        decoded.apply(to: &service)
        XCTAssertEqual(service.sandboxInbound, .any)
        XCTAssertEqual(service.sandboxOutbound, .none)

        let data = try JSONEncoder().encode(service)
        let decodedService = try JSONDecoder().decode(Service.self, from: data)
        XCTAssertEqual(decodedService.sandboxInbound, .any)
        XCTAssertEqual(decodedService.sandboxOutbound, .none)
    }

    func testLegacySecuredMetadataDefaultsSandboxNetworkModes() throws {
        let json = """
        {"url":"https://example.com","focus_selector":"#prompt"}
        """
        let metadata = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(metadata.sandboxInbound, .none)
        XCTAssertEqual(metadata.sandboxOutbound, .anyIP)

        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            sandboxInbound: .any,
            sandboxOutbound: .none
        )
        metadata.apply(to: &service)
        XCTAssertEqual(service.sandboxInbound, .none)
        XCTAssertEqual(service.sandboxOutbound, .anyIP)
    }

    func testSecuredMetadataSandboxModesAreAuthoritativeOverOuterService() throws {
        let json = """
        {"url":"https://example.com","focus_selector":"#prompt","preservePrompt":true,"sandboxInbound":"any","sandboxOutbound":"localhost"}
        """
        let metadata = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: Data(json.utf8)
        )

        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            sandboxInbound: .none,
            sandboxOutbound: .anyIP
        )
        metadata.apply(to: &service)
        XCTAssertEqual(service.sandboxInbound, .any)
        XCTAssertEqual(service.sandboxOutbound, .localhostOnly)
    }

    func testSecuredMetadataRoundTripsSandboxFileAccess() throws {
        let configuration = EngineSandboxFileAccessConfiguration(entries: [
            .readData: .independent(
                EngineSandboxFileTree(
                    rules: [
                        EngineSandboxFileRule(
                            path: "/Users",
                            children: [EngineSandboxFileRule(path: "/Users/shared")]
                        )
                    ]
                )
            ),
            .writeData: .following(.readData)
        ])
        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            sandboxFileAccess: configuration
        )

        let metadata = SecuredEngineMetadata(from: service)
        let decoded = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: JSONEncoder().encode(metadata)
        )
        service.sandboxFileAccess = EngineSandboxFileAccessConfiguration()
        decoded.apply(to: &service)
        XCTAssertEqual(service.sandboxFileAccess, configuration)

        let data = try JSONEncoder().encode(service)
        let decodedService = try JSONDecoder().decode(Service.self, from: data)
        XCTAssertEqual(decodedService.sandboxFileAccess, configuration)
    }

    func testLegacySecuredMetadataDefaultsSandboxFileAccessToEmptyOverrides() throws {
        let json = """
        {"url":"https://example.com","focus_selector":"#prompt"}
        """
        let metadata = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: Data(json.utf8)
        )
        XCTAssertTrue(metadata.sandboxFileAccess.isEmpty)

        let configuration = EngineSandboxFileAccessConfiguration(entries: [
            .readData: .independent(
                EngineSandboxFileTree(rules: [EngineSandboxFileRule(path: "/custom")])
            )
        ])
        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            sandboxFileAccess: configuration
        )
        metadata.apply(to: &service)
        XCTAssertTrue(service.sandboxFileAccess.isEmpty)
    }

    func testSecuredMetadataSandboxFileAccessIsAuthoritativeOverOuterService() throws {
        let json = """
        {"url":"https://example.com","focus_selector":"#prompt","preservePrompt":true,"sandboxFileAccess":{"file-read-data":{"rules":[{"path":"/custom"}]},"file-write-data":{"follows":"file-read-data"}}}
        """
        let metadata = try JSONDecoder().decode(
            SecuredEngineMetadata.self,
            from: Data(json.utf8)
        )

        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt"
        )
        metadata.apply(to: &service)
        XCTAssertEqual(service.sandboxFileAccess.entries.count, 2)
        XCTAssertEqual(
            service.sandboxFileAccess.entries[.readData],
            .independent(EngineSandboxFileTree(rules: [EngineSandboxFileRule(path: "/custom")]))
        )
        XCTAssertEqual(service.sandboxFileAccess.entries[.writeData], .following(.readData))
    }

    func testLockedExportDefaultsEncryptedRestoreTerminalState() throws {
        let originalServices = Settings.shared.services
        defer { Settings.shared.services = originalServices }
        let configuration = EngineSandboxFileAccessConfiguration(entries: [
            .readData: .independent(
                EngineSandboxFileTree(rules: [EngineSandboxFileRule(path: "/custom")])
            )
        ])
        var service = Service(
            name: "Secure Engine",
            url: "https://example.com",
            focus_selector: "#prompt",
            restoreTerminalStateAfterRelaunch: false,
            sandboxInbound: .any,
            sandboxOutbound: .none,
            sandboxFileAccess: configuration
        )
        service.isEncrypted = true
        service.hasMigratedMetadata = true
        Settings.shared.services = [service]

        let exported = Settings.shared.makePersistedSettings(
            secureChoice: .keepLocked,
            decryptedEngines: []
        )
        XCTAssertEqual(exported.services.first?.restoreTerminalStateAfterRelaunch, true)
        XCTAssertEqual(exported.services.first?.sandboxInbound, EngineSandboxInbound.none)
        XCTAssertEqual(exported.services.first?.sandboxOutbound, .anyIP)
        XCTAssertTrue(exported.services.first?.sandboxFileAccess.isEmpty == true)
    }
}
