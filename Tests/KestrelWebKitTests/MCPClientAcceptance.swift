import Foundation
import XCTest
@testable import KestrelWebKit

final class MCPClientAcceptance: XCTestCase {
    /// Disposable runner only. Do not launch a user's installed agents or reuse Keychain state.
    @MainActor
    func testIsolatedClients() async throws {
        guard ProcessInfo.processInfo.environment["KESTREL_CLIENT_MODULES"] != nil,
              ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted" else { return }
        var token = UUID().uuidString
        let server = KestrelMCPServer(requestedPort: 0, tokenLookup: { _ in .found(token) },
                                      tokenWriter: { token = $0; return true })
        server.configure(settingsProvider: {
            .init(isEnabled: true, sharesActiveTabMetadata: true, allowsPageReads: false)
        }) { call in
            .init(text: "Synthetic test tab", isError: call.name != "kestrel_get_active_tab")
        }
        server.start()
        defer { server.stop() }
        for _ in 0..<100 where !server.isRunning { try await Task.sleep(nanoseconds: 20_000_000) }
        let page = MCPControl.Page(context: .init(tabID: UUID(), pageURL: "https://example.org"), document: UUID())
        server.control.current = { page }
        let clients: [(String, MCPClientSetup)] = [("codex", .codex), ("claude", .claudeCode), ("kilo", .kilo), ("codebuddy", .workBuddy)]
        func launch(_ name: String, _ endpoint: String) async throws -> Int32 {
            let pipe = Pipe()
            let client = Process()
            client.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            client.arguments = ["python3", "scripts/test-mcp-clients.py", name]
            client.standardOutput = FileHandle.nullDevice
            client.standardError = FileHandle.nullDevice
            client.standardInput = pipe
            try client.run()
            try pipe.fileHandleForWriting.write(contentsOf: Data((endpoint + "\n").utf8))
            try pipe.fileHandleForWriting.close()
            for _ in 0..<1000 where client.isRunning { try await Task.sleep(nanoseconds: 100_000_000) }
            if client.isRunning { client.terminate(); XCTFail("Client timeout: " + name); return -1 }
            return client.terminationStatus
        }
        var oldPaths = [String: String]()
        for (name, setup) in clients {
            let endpoint = try XCTUnwrap(server.endpoint(for: setup))
            server.control.authorise(setup, page: page)
            let before = server.toolListCount
            let initBefore = server.initializeCount
            oldPaths[name] = URL(string: endpoint)?.path
            let status = try await launch(name, endpoint)
            let initialized = server.initializeCount > initBefore
            let listed = server.toolListCount > before
            print("MCP acceptance \(name) initialized=\(initialized) tools=\(listed) exit=\(status)")
            XCTAssertTrue(initialized && listed, name)
            XCTAssertEqual(status, 0, name)
            if name == "codex" { XCTAssertEqual(server.activity.entries.first?.state, .succeeded) }
        }

        XCTAssertTrue(server.revokeURLs())
        server.start()
        for _ in 0..<150 where !server.isRunning { try await Task.sleep(nanoseconds: 20_000_000) }
        for (name, setup) in clients {
            // The ephemeral port can change. Replay the revoked path against
            // the live listener so a closed socket cannot masquerade as revocation.
            let url = try XCTUnwrap(server.endpoint(for: setup))
            var components = try XCTUnwrap(URLComponents(string: url))
            components.path = try XCTUnwrap(oldPaths[name])
            let before = server.rejectedEndpointCount
            let handshakes = server.initializeCount
            let status = try await launch(name, XCTUnwrap(components.string))
            let rejected = server.rejectedEndpointCount > before && server.initializeCount == handshakes
            print("MCP revoked \(name) refused=\(rejected) exit=\(status)")
            XCTAssertTrue(rejected, name)
            XCTAssertNotEqual(status, 0, name)
        }
    }
}
