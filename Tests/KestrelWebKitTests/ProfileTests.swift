import XCTest
@testable import KestrelWebKit

final class ProfileTests: XCTestCase {
    @MainActor
    func testProfilesHaveIndependentStorageAndAssistantState() throws {
        let a = UUID(), b = UUID()
        let base = URL(fileURLWithPath: "/tmp/Support")
        XCTAssertNotEqual(BrowserProfile.chromiumRoot(base, id: a), BrowserProfile.chromiumRoot(base, id: b))
        XCTAssertEqual(BrowserProfile.directory(nil), "")
        let first = BrowserProfile.preferences(a), second = BrowserProfile.preferences(b)
        for key in ["kestrel.assistant.conversations.v1", "kestrel.chromium.approved-extension-paths.v1",
                    "kestrel.tabs.session.v1", BrowserWorkspace.key] {
            first.set(["fixture"], forKey: key)
            XCTAssertNil(second.object(forKey: key))
            XCTAssertEqual(BrowserProfile.preferences(a).stringArray(forKey: key), ["fixture"])
            first.removeObject(forKey: key)
        }
        let settings = AppSettings(defaults: first)
        settings.agentMCP = AgentMCPSettings(isEnabled: true, sharesActiveTabMetadata: true, allowsPageReads: true)
        settings.assistantConversations = [
            AssistantConversation(title: "Private", messages: [AIMessage(role: .user, text: "A page in profile A")])
        ]
        XCTAssertEqual(AppSettings(defaults: first).assistantConversations.first?.title, "Private")
        XCTAssertTrue(AppSettings(defaults: second).assistantConversations.isEmpty)
        XCTAssertTrue(AppSettings(defaults: first).agentMCP.allowsPageReads)
        XCTAssertEqual(AppSettings(defaults: second).agentMCP, .default)
        first.removeObject(forKey: "kestrel.agent-mcp.settings.v1")
        first.removeObject(forKey: "kestrel.assistant.conversations.v1")
        settings.restoreSession = true
        XCTAssertTrue(AppSettings(defaults: first).restoreSession)
        XCTAssertFalse(AppSettings(defaults: second).restoreSession)
        first.removeObject(forKey: AppSettings.restoreKey)
    }
}
