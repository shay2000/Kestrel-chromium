#if canImport(SwiftUI) && canImport(CefSwiftUI)
import Foundation
import XCTest
@testable import KestrelWebKit

final class MCPActivityTests: XCTestCase {
    @MainActor
    func testLocalToolCallDoesNotRetainArgumentsOrClaimEarlySuccess() async throws {
        let action = UUID()
        let server = KestrelMCPServer(requestedPort: 0, tokenLookup: { _ in .found(UUID().uuidString) })
        server.configure(settingsProvider: { .default }) { _ in
            KestrelMCPToolReply(text: "private reply", actionID: action)
        }
        server.start()
        defer { server.stop() }
        for _ in 0..<100 where !server.isRunning { try await Task.sleep(nanoseconds: 20_000_000) }
        let address = try XCTUnwrap(server.endpointURL)
        var request = URLRequest(url: try XCTUnwrap(URL(string: address)))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"kestrel_request_browser_action","arguments":{"action":"find_text","query":"private query"}}}"#.utf8)
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let history = server.activity
        XCTAssertEqual(history.entries.first?.state, .waiting)
        XCTAssertEqual(history.entries.first?.title, "Find text")
        history.update(action, status: "running")
        history.update(action, status: "cancelled")
        history.update(action, status: "succeeded")
        XCTAssertEqual(history.entries.first?.events.map(\.state), [.received, .waiting, .running, .cancelled])
        let recorded = String(reflecting: history.entries)
        XCTAssertFalse(recorded.contains("private"))
        XCTAssertFalse(recorded.contains(address))
    }

    @MainActor
    func testHistoryBoundAndClearDuringPendingAction() {
        let history = MCPActivity()
        let call = KestrelMCPToolCall(name: "sensitive tool name", action: nil, url: nil, query: nil, maxCharacters: nil)
        let action = UUID()
        history.finish(history.begin(call), error: false, actionID: action)
        for _ in 0..<30 { history.finish(history.begin(call), error: true, actionID: nil) }
        XCTAssertEqual(history.entries.count, 16)
        XCTAssertEqual(history.entries.first?.title, "Unknown tool")
        XCTAssertEqual(history.entries.first?.state, .failed)
        XCTAssertEqual(history.entries.last?.actionID, action)
        history.clear()
        history.update(action, status: "declined")
        XCTAssertTrue(history.entries.isEmpty)
    }

    @MainActor
    func testSeventeenCallsKeepLatestSixteenClientsAndOutcomeDetail() {
        let history = MCPActivity()
        let sentinel = "SENTINEL_ARGUMENT_\(UUID().uuidString)"
        var ids: [UUID] = []
        for index in 0..<17 {
            let call = KestrelMCPToolCall(name: index.isMultiple(of: 2) ? "kestrel_get_active_tab" : "kestrel_read_active_page",
                action: nil, url: nil, query: sentinel, maxCharacters: nil)
            let id = history.begin(call, client: index.isMultiple(of: 2) ? .codex : .kilo)
            ids.append(id)
            history.finish(id, error: index % 3 == 0, actionID: nil)
        }
        XCTAssertEqual(history.entries.count, 16)
        XCTAssertEqual(history.entries.first?.id, ids[16])
        XCTAssertNil(history.entries.first { $0.id == ids[0] })
        XCTAssertEqual(history.entries.filter { history.matches($0, query: "Codex") }.count, 8)
        XCTAssertEqual(history.entries.filter { history.matches($0, query: "Codex failed") }.count, 2)
        XCTAssertFalse(String(reflecting: history.entries).contains(sentinel))

        let action = UUID()
        let pending = history.begin(KestrelMCPToolCall(name: "kestrel_request_browser_action",
            action: "reload", url: nil, query: sentinel, maxCharacters: nil), client: .kilo)
        history.finish(pending, error: false, actionID: action)
        XCTAssertEqual(history.entries.first?.state, .waiting)
        history.update(action, status: "running")
        history.update(action, status: "succeeded")
        XCTAssertEqual(history.entries.first?.events.map(\.state), [.received, .waiting, .running, .succeeded])
        XCTAssertTrue(history.matches(history.entries.first!, query: "Kilo succeeded"))
        XCTAssertFalse(String(reflecting: history.entries).contains(sentinel))
        XCTAssertTrue(MCPActivity().entries.isEmpty, "A relaunched app starts with an empty timeline")
    }
}
#endif
