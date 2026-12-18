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
    func testAutoApprovalDoesNotTransferQueuedActionsToReloadedDocuments() {
        let control = MCPControl()
        let context = BrowserActionContext(tabID: UUID(), pageURL: "https://example.org/a")
        var page = MCPControl.Page(context: context, document: UUID())
        control.current = { page }
        control.autoApprove = true
        let original = control.approvalCheck(for: page)
        XCTAssertTrue(original())
        page = .init(context: context, document: UUID())
        XCTAssertTrue(control.valid)
        XCTAssertFalse(original())
        let fresh = control.approvalCheck(for: page)
        XCTAssertTrue(fresh())
        control.togglePause()
        control.togglePause()
        XCTAssertFalse(fresh())
    }

    @MainActor
    func testBlanketAutoApprovalCoversAllClientsAcrossPagesUntilPausedOrTakenOver() {
        let control = MCPControl()
        let context = BrowserActionContext(tabID: UUID(), pageURL: "https://example.org/a")
        var page: MCPControl.Page? = MCPControl.Page(context: context, document: UUID())
        control.current = { page }
        var cancellations = 0
        control.cancel = { cancellations += 1 }

        XCTAssertFalse(control.autoApprove)
        XCTAssertFalse(control.valid)
        XCTAssertFalse(control.permits(.codex))
        XCTAssertFalse(control.permits(.kilo))

        control.autoApprove = true
        XCTAssertTrue(control.autoApprove)
        XCTAssertTrue(control.valid)
        XCTAssertTrue(control.permits(.codex))
        XCTAssertTrue(control.permits(.kilo))
        XCTAssertNil(control.grant)
        page = nil
        XCTAssertFalse(control.valid, "Blanket auto-approval still requires a current Personal page")
        XCTAssertFalse(control.permits(.codex))
        page = .init(context: context, document: UUID())

        let beforePageChange = control.generation
        control.revokeOnSelectionChange()
        XCTAssertNotEqual(control.generation, beforePageChange)
        XCTAssertTrue(control.autoApprove, "Blanket auto-approval applies to the page the user switches to")
        XCTAssertTrue(control.valid)
        XCTAssertTrue(control.permits(.codex))
        XCTAssertTrue(control.permits(.kilo))

        control.togglePause()
        XCTAssertTrue(control.paused)
        control.revokeOnSelectionChange()
        page = .init(context: context, document: UUID())
        XCTAssertTrue(control.paused, "Switching pages must not resume access")
        XCTAssertFalse(control.permits(nil))
        XCTAssertFalse(control.valid)
        XCTAssertFalse(control.permits(.codex))
        XCTAssertFalse(control.permits(.kilo))
        control.togglePause()
        XCTAssertFalse(control.paused)
        XCTAssertTrue(control.permits(.kilo))

        let beforeTakeOver = control.generation
        control.takeOver()
        XCTAssertFalse(control.autoApprove)
        XCTAssertNil(control.grant)
        XCTAssertNotEqual(control.generation, beforeTakeOver)
        XCTAssertFalse(control.valid)
        XCTAssertFalse(control.permits(.codex))
        XCTAssertFalse(control.permits(.kilo))
        XCTAssertGreaterThanOrEqual(cancellations, 1)

        control.autoApprove = true
        let beforeOff = control.generation
        control.autoApprove = false
        XCTAssertNotEqual(control.generation, beforeOff)
        XCTAssertFalse(control.valid)
        XCTAssertFalse(control.permits(.codex))
    }

    @MainActor
    func testBlanketAutoApprovalAllowsEveryClientThroughTheServerAndRevokesOnPause() async throws {
        var token = UUID().uuidString
        let server = KestrelMCPServer(requestedPort: 0, tokenLookup: { _ in .found(token) },
                                      tokenWriter: { token = $0; return true })
        let context = BrowserActionContext(tabID: UUID(), pageURL: "https://example.org/a")
        var page = MCPControl.Page(context: context, document: UUID())
        let control = server.control
        control.current = { page }
        server.configure(settingsProvider: { .default }) { call in
            KestrelMCPToolReply(text: call.name)
        }
        try await Self.launch(server)
        defer { server.stop() }
        let codex = try XCTUnwrap(server.endpoint(for: .codex).flatMap(URL.init(string:)))
        let kilo = try XCTUnwrap(server.endpoint(for: .kilo).flatMap(URL.init(string:)))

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

        let denied = try await invoke(codex)
        XCTAssertEqual(denied, 403)
        control.autoApprove = true
        let codexAllowed = try await invoke(codex)
        let kiloAllowed = try await invoke(kilo)
        XCTAssertEqual(codexAllowed, 200)
        XCTAssertEqual(kiloAllowed, 200)

        page = .init(context: context, document: UUID())
        control.revokeOnSelectionChange()
        let afterChange = try await invoke(codex)
        XCTAssertEqual(afterChange, 200, "Blanket auto-approval follows a page switch instead of requiring another grant")

        control.togglePause()
        let paused = try await invoke(codex)
        XCTAssertEqual(paused, 403)
        control.togglePause()
        let resumed = try await invoke(codex)
        XCTAssertEqual(resumed, 200)
        control.autoApprove = false
        let disabled = try await invoke(kilo)
        XCTAssertEqual(disabled, 403)
        control.autoApprove = true
        control.takeOver()
        let takenOver = try await invoke(kilo)
        XCTAssertEqual(takenOver, 403)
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

    @MainActor
    func testServerDeniesCallsWhenInstalledBrowserHasNoCurrentPage() async throws {
        var token = UUID().uuidString
        let server = KestrelMCPServer(requestedPort: 0, tokenLookup: { _ in .found(token) },
                                      tokenWriter: { token = $0; return true })
        let context = BrowserActionContext(tabID: UUID(), pageURL: "https://example.org/a")
        var page: MCPControl.Page?
        let control = server.control
        var requests = 0
        control.current = { page }
        server.configure(settingsProvider: { .default }) { _ in
            requests += 1
            return .init(text: "SENTINEL_PAGE_TEXT")
        }
        try await Self.launch(server)
        defer { server.stop() }
        let codex = try XCTUnwrap(server.endpoint(for: .codex).flatMap(URL.init(string:)))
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
        // An installed browser closure returning nil models a focused private
        // window, a loading page or a failed navigation. It must not be treated
        // like the standalone transport fixture that has no browser at all.
        let noPage = try await invoke(codex)
        XCTAssertEqual(noPage, 403)
        XCTAssertEqual(requests, 0)

        let firstPage = MCPControl.Page(context: context, document: UUID())
        page = firstPage
        let ungranted = try await invoke(codex)
        XCTAssertEqual(ungranted, 403)
        XCTAssertEqual(requests, 0)

        control.autoApprove = true
        let autoApproved = try await invoke(codex)
        XCTAssertEqual(autoApproved, 200)
        XCTAssertEqual(requests, 1)
        page = nil
        let hiddenWhileAutoApproved = try await invoke(codex)
        XCTAssertEqual(hiddenWhileAutoApproved, 403)
        XCTAssertEqual(requests, 1)

        control.autoApprove = false
        let grantedPage = MCPControl.Page(context: context, document: UUID())
        page = grantedPage
        control.authorise(.codex, page: grantedPage)
        let granted = try await invoke(codex)
        XCTAssertEqual(granted, 200)
        XCTAssertEqual(requests, 2)
        page = nil
        let hiddenAfterGrant = try await invoke(codex)
        XCTAssertEqual(hiddenAfterGrant, 403)
        XCTAssertEqual(requests, 2)
    }

    @MainActor
    func testInFlightPageReadIsDeniedWhenPageChangesBeforeCompletion() async throws {
        var token = UUID().uuidString
        let server = KestrelMCPServer(requestedPort: 0, tokenLookup: { _ in .found(token) },
                                      tokenWriter: { token = $0; return true })
        let context = BrowserActionContext(tabID: UUID(), pageURL: "https://example.org/a")
        var page = MCPControl.Page(context: context, document: UUID())
        let control = server.control
        var privateActive = false
        control.current = { privateActive ? nil : page }
        let sentinel = "SENTINEL_PAGE_TEXT_\(UUID().uuidString)"
        let suspended = SuspendedRead()
        var cancellations = 0
        control.cancel = { cancellations += 1 }
        var settings = AgentMCPSettings.default
        settings.allowsPageReads = true
        server.configure(settingsProvider: { settings }) { call in
            guard call.name == "kestrel_read_active_page" else {
                return KestrelMCPToolReply(text: "Unexpected tool in this test.", isError: true)
            }
            await suspended.wait()
            return KestrelMCPToolReply(text: sentinel)
        }
        try await Self.launch(server)
        defer { server.stop() }
        let codex = try XCTUnwrap(server.endpoint(for: .codex).flatMap(URL.init(string:)))

        @Sendable func invoke(_ url: URL, name: String, arguments: [String: Any] = [:]) async throws -> (Int, String) {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": ["name": name, "arguments": arguments]
            ])
            let (bytes, response) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
            let rpc = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
            let result = try XCTUnwrap(rpc?["result"] as? [String: Any])
            let content = try XCTUnwrap(result["content"] as? [[String: Any]])
            let text = content.first?["text"] as? String ?? ""
            return (result["isError"] as? Bool == false ? 200 : 403, text)
        }
        func deniedAfter(automatic: Bool = false, _ mutate: () -> Void, file: StaticString = #filePath, line: UInt = #line) async throws {
            if automatic { control.autoApprove = true }
            else { control.authorise(.codex, page: page) }
            suspended.reset()
            async let pending = invoke(codex, name: "kestrel_read_active_page")
            for _ in 0..<200 where !suspended.started { try await Task.sleep(nanoseconds: 10_000_000) }
            XCTAssertTrue(suspended.started, "The read must be in flight before ownership changes", file: file, line: line)
            mutate()
            suspended.resumeOnce()
            let (status, text) = try await pending
            XCTAssertEqual(status, 403, file: file, line: line)
            XCTAssertFalse(text.contains(sentinel), file: file, line: line)
            XCTAssertEqual(server.activity.entries.first?.client, .codex, file: file, line: line)
            XCTAssertEqual(server.activity.entries.first?.state, .failed, file: file, line: line)
            XCTAssertFalse(String(reflecting: server.activity.entries).contains(sentinel), file: file, line: line)
        }

        try await deniedAfter { page = .init(context: context, document: UUID()) }
        let pageA = page
        try await deniedAfter {
            page = .init(context: context, document: UUID())
            control.revokeOnSelectionChange()
            page = pageA
        }
        try await deniedAfter { control.revokeOnSelectionChange() }
        try await deniedAfter { control.togglePause() }
        try await deniedAfter { control.authorise(.kilo, page: page) }
        XCTAssertEqual(cancellations, 9)

        for automatic in [false, true] {
            try await deniedAfter(automatic: automatic) {
                let pendingApproval = control.approvalCheck(for: page)
                XCTAssertTrue(pendingApproval())
                let before = cancellations
                privateActive = true
                control.revokeForPrivateWindow()
                control.revokeForPrivateWindow()
                XCTAssertEqual(cancellations, before + 1)
                privateActive = false
                XCTAssertFalse(control.autoApprove)
                XCTAssertNil(control.grant)
                XCTAssertFalse(control.permits(.codex))
                XCTAssertFalse(pendingApproval())
            }
            suspended.resumeOnce() // A regression must fail promptly instead of hanging.
            let (denied, reply) = try await invoke(codex, name: "kestrel_read_active_page")
            XCTAssertEqual(denied, 403)
            XCTAssertFalse(reply.contains(sentinel))
        }

        try await deniedAfter { settings.allowsPageReads = false }
        settings.allowsPageReads = true

        // Positive control: an unchanged page and grant return the suspended read.
        control.authorise(.codex, page: page)
        suspended.reset()
        async let allowed = invoke(codex, name: "kestrel_read_active_page")
        for _ in 0..<200 where !suspended.started { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(suspended.started)
        suspended.resumeOnce()
        let (status, text) = try await allowed
        XCTAssertEqual(status, 200)
        XCTAssertTrue(text.contains(sentinel))
        XCTAssertEqual(server.activity.entries.first?.state, .succeeded)
        XCTAssertFalse(String(reflecting: server.activity.entries).contains(sentinel))

        // Revoking the endpoint while a read is in flight must also deny it.
        try await deniedAfter { XCTAssertTrue(server.revokeURLs()) }
        XCTAssertFalse(server.isRunning)
    }

    @MainActor
    func testActionStatusStaysWithItsClientAndPendingApprovalIsCancelled() async throws {
        var token = UUID().uuidString
        let server = KestrelMCPServer(requestedPort: 0, tokenLookup: { _ in .found(token) },
                                      tokenWriter: { token = $0; return true })
        let page = MCPControl.Page(context: .init(tabID: UUID(), pageURL: "https://example.org/"), document: UUID())
        let control = server.control
        control.current = { page }
        let actionID = UUID()
        server.configure(settingsProvider: { .default }) { call in
            call.name == "kestrel_request_browser_action"
                ? KestrelMCPToolReply(text: "requestID: \(actionID.uuidString)", actionID: actionID)
                : KestrelMCPToolReply(text: "status reply")
        }
        try await Self.launch(server)
        defer { server.stop() }
        let codex = try XCTUnwrap(server.endpoint(for: .codex).flatMap(URL.init(string:)))
        let kilo = try XCTUnwrap(server.endpoint(for: .kilo).flatMap(URL.init(string:)))
        @Sendable func invoke(_ url: URL, name: String, arguments: [String: Any] = [:]) async throws -> Int {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": ["name": name, "arguments": arguments]
            ])
            let (bytes, _) = try await URLSession.shared.data(for: request)
            let rpc = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
            let result = try XCTUnwrap(rpc?["result"] as? [String: Any])
            return result["isError"] as? Bool == false ? 200 : 403
        }
        control.authorise(.codex, page: page)
        let requested = try await invoke(codex, name: "kestrel_request_browser_action",
                                         arguments: ["action": "reload"])
        XCTAssertEqual(requested, 200)
        let statusArguments = ["requestID": actionID.uuidString]
        let unrelated = try await invoke(kilo, name: "kestrel_get_action_status", arguments: statusArguments)
        XCTAssertEqual(unrelated, 403)
        let owned = try await invoke(codex, name: "kestrel_get_action_status", arguments: statusArguments)
        XCTAssertEqual(owned, 200)

        var cancellations = 0
        control.cancel = { cancellations += 1 }
        control.revokeOnSelectionChange()
        XCTAssertEqual(cancellations, 1)
        XCTAssertNil(control.grant)
        let revoked = try await invoke(codex, name: "kestrel_get_action_status", arguments: statusArguments)
        XCTAssertEqual(revoked, 403)
        control.authorise(.kilo, page: page)
        let replacement = try await invoke(kilo, name: "kestrel_get_action_status", arguments: statusArguments)
        XCTAssertEqual(replacement, 403)
        control.authorise(.codex, page: page)
        let freshGrant = try await invoke(codex, name: "kestrel_get_action_status", arguments: statusArguments)
        XCTAssertEqual(freshGrant, 200)
        control.togglePause()
        let paused = try await invoke(codex, name: "kestrel_get_action_status", arguments: statusArguments)
        XCTAssertEqual(paused, 403)
        XCTAssertEqual(cancellations, 4)
    }

    @MainActor
    private static func launch(_ server: KestrelMCPServer) async throws {
        server.start()
        for _ in 0..<120 where !server.isRunning { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertTrue(server.isRunning)
    }
}

@MainActor
private final class SuspendedRead {
    private(set) var started = false
    private var continuation: CheckedContinuation<Void, Never>?
    private var resumePending = false

    func reset() {
        started = false
        resumePending = false
    }

    func wait() async {
        started = true
        if resumePending {
            resumePending = false
            return
        }
        await withCheckedContinuation { continuation = $0 }
    }

    func resumeOnce() {
        if let continuation {
            continuation.resume()
            self.continuation = nil
        } else {
            resumePending = true
        }
    }
}
