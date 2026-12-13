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
