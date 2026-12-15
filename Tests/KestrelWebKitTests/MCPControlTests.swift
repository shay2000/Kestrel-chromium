import Foundation
import XCTest
@testable import KestrelWebKit

final class MCPControlTests: XCTestCase {
    @MainActor
    func testReturningToSamePageCannotRestoreGrant() async throws {
        // newTab is intentionally a no-op until CEF is running. Seed two
        // selectable pages so this also exercises a cold SwiftPM process.
        let pin = BrowserTab(title: "Example", urlString: "https://example.org/", isPinned: true)
        let windows = BrowserWindows(first: TabStore(windowPins: [pin]), settings: AppSettings())
        let tabs = windows.claim()
        let blank = tabs.selectedID
        let original = try XCTUnwrap(tabs.collection.pinnedTabs.first?.id)
        tabs.select(id: original)
        XCTAssertNotEqual(blank, original)
        let second = windows.claim()
        let control = MCPControl()
        let page = MCPControl.Page(context: .init(tabID: original, pageURL: "https://example.org/"), document: UUID())
        control.current = { page }
        windows.onActivePageChange = { control.revokeOnSelectionChange() }
        control.authorise(.codex, page: page)
        var cancellations = 0
        control.cancel = { cancellations += 1 }
        let before = control.generation
        second.select(id: try XCTUnwrap(second.collection.pinnedTabs.first?.id))
        XCTAssertTrue(control.valid)
        tabs.select(id: blank)
        XCTAssertEqual(tabs.selectedID, blank)
        tabs.select(id: original)
        XCTAssertEqual(tabs.selectedID, original)
        XCTAssertNil(control.grant)
        XCTAssertNotEqual(before, control.generation)
        XCTAssertEqual(cancellations, 1)
        control.authorise(.kilo, page: page)
        control.togglePause()
        second.onDocumentFocus?()
        tabs.onDocumentFocus?()
        XCTAssertNil(control.grant)
        XCTAssertFalse(control.valid)
    }

    @MainActor
    func testOwnershipPauseNavigationAndRevocation() async throws {
        var token = UUID().uuidString
        let server = KestrelMCPServer(requestedPort: 0, tokenLookup: { _ in .found(token) },
                                      tokenWriter: { token = $0; return true })
        let context = BrowserActionContext(tabID: UUID(), pageURL: "https://example.org/")
        var page = MCPControl.Page(context: context, document: UUID())
        let control = server.control
        var requests = 0
        control.current = { page }
        server.configure(settingsProvider: { .default }) { _ in
            requests += 1
            return .init(text: "private response")
        }
        func launch() async throws {
            server.start()
            for _ in 0..<120 where !server.isRunning { try await Task.sleep(nanoseconds: 20_000_000) }
            XCTAssertTrue(server.isRunning)
        }
        @Sendable func invoke(_ url: URL) async throws -> Int {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            request.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"kestrel_get_active_tab"}}"#.utf8)
            let (bytes, response) = try await URLSession.shared.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 404 { return 404 }
            let rpc = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
            let result = try XCTUnwrap(rpc?["result"] as? [String: Any])
            return result["isError"] as? Bool == false ? 200 : 403
        }
        try await launch()
        defer { server.stop() }
        let codex = try XCTUnwrap(server.endpoint(for: .codex).flatMap(URL.init(string:)))
        let kilo = try XCTUnwrap(server.endpoint(for: .kilo).flatMap(URL.init(string:)))
        XCTAssertTrue(codex != kilo)
        let denied = try await invoke(codex)
        XCTAssertEqual(denied, 403)
        control.authorise(.codex, page: page)
        async let a = invoke(codex)
        async let b = invoke(kilo)
        let pair = try await [a, b]
        XCTAssertEqual(pair, [200, 403])
        control.togglePause()
        let paused = try await invoke(codex)
        XCTAssertEqual(paused, 403)
        control.togglePause()
        page = .init(context: context, document: UUID())
        let stale = try await invoke(codex)
        XCTAssertEqual(stale, 403)
        control.authorise(.kilo, page: page)
        control.takeOver()
        let stopped = try await invoke(kilo)
        XCTAssertEqual(stopped, 403)
        XCTAssertEqual(requests, 1)
        XCTAssertTrue(server.revokeURLs())
        try await launch()
        var replaced = try XCTUnwrap(URLComponents(url: codex, resolvingAgainstBaseURL: false))
        replaced.port = server.endpoint(for: .codex).flatMap(URL.init(string:))?.port
        let invalid = try await invoke(XCTUnwrap(replaced.url))
        XCTAssertEqual(invalid, 404)
        let log = String(reflecting: server.activity.entries)
        XCTAssertFalse(log.contains(codex.path))
        XCTAssertFalse(log.contains("private response"))
        XCTAssertTrue(server.activity.entries.contains { server.activity.matches($0, query: "Codex failed") })
    }
}
