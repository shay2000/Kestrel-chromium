import XCTest
@testable import KestrelWebKit

final class TabGroupTests: XCTestCase {
    func testMembershipOrderUndoAndOptInRestore() throws {
        let pages = (0..<100).map { BrowserTab(urlString: "https://example.org/\($0)") }
        var model = TabCollection(tabs: pages, selectedID: pages[99].id)
        let group = try XCTUnwrap(model.join(pages[99].id, to: pages[0].id))
        XCTAssertEqual(group.name, "example.org")
        XCTAssertEqual(model.tabs[1].id, pages[99].id)
        XCTAssertEqual(model.selectedID, pages[99].id)
        model.editGroup(group.id, name: String(repeating: "a", count: 150), collapsed: true)
        XCTAssertEqual(model.groups.first?.name.count, 48)
        let data = BrowserSession.encode(collection: model, splits: [], sidebar: true, preview: nil)
        let restored = try XCTUnwrap(BrowserSession.restore(data, pins: []))
        XCTAssertEqual(restored.0.groups, model.groups)
        XCTAssertEqual(restored.0.tabs.map(\.id), model.tabs.map(\.id))
        let closed = model.tabs[0]
        model.close(id: closed.id)
        model.addTab(closed)
        XCTAssertEqual(model.tabs.prefix(2).map(\.group), [model.groups.first, model.groups.first])
        model.setPinned(true, for: closed.id)
        XCTAssertNil(model.pinnedTabs.first?.group)
        model.ungroup(group.id)
        XCTAssertTrue(model.groups.isEmpty)
    }

    #if canImport(CefSwiftUI)
    @MainActor
    func testCloseGroupAndUndoThroughCleanupQueue() throws {
        let name = "Group-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let pages = (0..<4).map { BrowserTab(urlString: "https://example.org/\($0)") }
        var model = TabCollection(tabs: pages, selectedID: pages[3].id)
        let group = try XCTUnwrap(model.join(pages[1].id, to: pages[0].id))
        _ = model.join(pages[2].id, to: pages[0].id)
        defaults.set(true, forKey: AppSettings.restoreKey)
        defaults.set(BrowserSession.encode(collection: model, splits: [], sidebar: true, preview: nil),
                     forKey: BrowserSession.key)
        let store = TabStore(pinnedTabsDefaults: defaults)
        store.closeGroup(group.id)
        XCTAssertTrue(store.canUndoCleanup)
        XCTAssertEqual(store.tabs.filter { $0.group != nil }.count, 0)
        store.undoCleanup()
        XCTAssertEqual(store.tabs.filter { $0.group == group }.map(\.id), Array(pages.prefix(3)).map(\.id))
        XCTAssertEqual(store.selectedID, pages[3].id)
        XCTAssertFalse(store.canUndoCleanup)
    }
    #endif

    func testInvalidTargetsAndReorder() throws {
        let a = BrowserTab(), b = BrowserTab(), c = BrowserTab()
        let pin = BrowserTab(isPinned: true), assistant = BrowserTab(isAssistant: true)
        var model = TabCollection(tabs: [pin,a,b,c,assistant])
        let before = model
        for id in [a.id, pin.id, assistant.id, UUID()] {
            XCTAssertNil(model.join(a.id, to: id))
        }
        XCTAssertEqual(model, before)
        let group = try XCTUnwrap(model.join(b.id, to: a.id))
        XCTAssertTrue(model.move(id: c.id, to: b.id))
        XCTAssertEqual(model.tabs.map(\.id), [pin.id,c.id,a.id,b.id,assistant.id])
        XCTAssertTrue(model.move(id: a.id, to: b.id))
        XCTAssertEqual(model.tabs[2].group, group)
        model.leaveGroup(b.id)
        XCTAssertNil(model.tabs[3].group)
    }
}
