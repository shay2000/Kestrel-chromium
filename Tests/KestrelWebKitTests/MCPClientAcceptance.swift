import Foundation
import XCTest
@testable import KestrelWebKit

final class MCPClientAcceptance: XCTestCase {
    /// Disposable runner only. Do not launch a user's installed agents or reuse Keychain state.
    @MainActor
    func testIsolatedClients() async throws {
        guard ProcessInfo.processInfo.environment["KESTREL_CLIENT_MODULES"] != nil,
              ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted" else { return }
        let server = KestrelMCPServer(requestedPort: 0, tokenLookup: { _ in .found(UUID().uuidString) })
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
        for (name, setup) in clients {
            let endpoint = try XCTUnwrap(server.endpoint(for: setup))
            server.control.authorise(setup, page: page)
            let before = server.toolListCount
            let initBefore = server.initializeCount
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
            if client.isRunning { client.terminate(); XCTFail("Client timeout: " + name); continue }
            let initialized = server.initializeCount > initBefore
            let listed = server.toolListCount > before
            print("MCP acceptance \(name) initialized=\(initialized) tools=\(listed) exit=\(client.terminationStatus)")
            XCTAssertTrue(initialized && listed, name)
            XCTAssertEqual(client.terminationStatus, 0, name)
            if name == "codex" { XCTAssertEqual(server.activity.entries.first?.state, .succeeded) }
        }
    }
}
