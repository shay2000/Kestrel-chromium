import Foundation
import XCTest
@testable import KestrelWebKit

final class MCPClientSetupTests: XCTestCase {
    let url = "http://127.0.0.1:52768/mcp/" + String(repeating: "b", count: 64) + "/mcp"

    func testClientShapesAndLoopbackOnly() throws {
        let bundle = URL(fileURLWithPath: "/Applications/Kestrel Browser.app")
        for client in MCPClientSetup.allCases {
            XCTAssertNil(client.configuration(endpoint: "https://example.org"))
            XCTAssertNil(client.configuration(endpoint: url + "?extra"))
            XCTAssertFalse(client.instructions.contains(url))
            if [MCPClientSetup.codex, .claudeCode, .manual].contains(client) {
                XCTAssertNil(client.configuration(endpoint: url))
                continue
            }
            let json = try XCTUnwrap(client.configuration(endpoint: url, bundle: bundle))
            let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [String: [String: Any]]])
            let key = client == .vscode ? "servers" : ([MCPClientSetup.kilo, .openCode].contains(client) ? "mcp" : "mcpServers")
            let entry = try XCTUnwrap(root[key]?["kestrel"])
            if client == .claudeDesktop {
                XCTAssertEqual(entry["command"] as? String, "/Applications/Kestrel Browser.app/Contents/MacOS/KestrelMCPBridge")
                XCTAssertEqual((entry["env"] as? [String: String])?["KESTREL_MCP_URL"], url)
            } else {
                XCTAssertEqual(entry[client == .gemini ? "httpUrl" : "url"] as? String, url)
                if key == "mcp" { XCTAssertEqual(entry["type"] as? String, "remote") }
                if client == .workBuddy || client == .vscode { XCTAssertEqual(entry["type"] as? String, "http") }
            }
        }
    }

    @MainActor
    func testInstructionsAndDerivedPathsNeverCarryTheGeneratedSecret() throws {
        let secret = String(repeating: "b", count: 64)
        let endpoint = "http://127.0.0.1:52768/mcp/" + secret + "/mcp"
        for client in MCPClientSetup.allCases {
            XCTAssertFalse(client.instructions.contains(secret))
            XCTAssertFalse(client.instructions.contains("52768"))
        }
        let path = MCPControl.path(.codex, secret: secret)
        XCTAssertTrue(path.hasPrefix("/mcp/") && path.hasSuffix("/mcp"))
        XCTAssertFalse(path.contains(secret))
        XCTAssertNotEqual(path, MCPControl.path(.codex, secret: String(repeating: "a", count: 64)))
        XCTAssertNotEqual(path, MCPControl.path(.kilo, secret: secret))
        XCTAssertNotNil(MCPClientSetup.kilo.configuration(endpoint: endpoint))
        XCTAssertEqual(MCPClientSetup.workBuddy.cliCommand(endpoint: endpoint),
                       "codebuddy mcp add --transport http --scope user kestrel '\(endpoint)'")
        XCTAssertEqual(MCPClientSetup.kilo.cliCommand(endpoint: endpoint),
                       "kilo mcp add kestrel --url '\(endpoint)'")
        for client in MCPClientSetup.allCases where client != .workBuddy && client != .kilo {
            XCTAssertNil(client.cliCommand(endpoint: endpoint))
        }
        for client in MCPClientSetup.allCases {
            XCTAssertNil(client.cliCommand(endpoint: "https://example.org"))
            XCTAssertNil(client.cliCommand(endpoint: endpoint + "?extra"))
        }
        XCTAssertTrue(MCPClientSetup.workBuddy.instructions.contains("~/.codebuddy/.mcp.json"))
        XCTAssertTrue(MCPClientSetup.kilo.instructions.contains("~/.config/kilo/kilo.json"))
    }
}
