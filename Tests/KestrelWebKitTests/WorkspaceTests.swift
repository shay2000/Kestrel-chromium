import XCTest
@testable import KestrelWebKit

final class WorkspaceTests: XCTestCase {
    func testSwipeLocksToOnePageAndLeavesVerticalScrollingAlone() {
        var left = WorkspaceSwipe()
        XCTAssertNil(left.step(dx: -15, dy: 3))
        XCTAssertEqual(left.step(dx: -20, dy: 4), 1)
        XCTAssertNil(left.step(dx: -90, dy: 0))
        var right = WorkspaceSwipe()
        XCTAssertEqual(right.step(dx: 36, dy: 0), -1)
        var vertical = WorkspaceSwipe()
        XCTAssertNil(vertical.step(dx: 2, dy: -15))
        XCTAssertNil(vertical.step(dx: 80, dy: -5))
    }

    func testDotWindowContainsSelectionAtEverySidebarWidth() {
        for count in 1...BrowserWorkspace.limit {
            for index in 0..<count {
                for capacity in 2...7 {
                    let dots = WorkspaceSwipe.dots(count: count, selected: index, capacity: capacity)
                    XCTAssertTrue(dots.contains(index))
                    XCTAssertEqual(dots.count, min(capacity, count))
                    XCTAssertTrue(dots.allSatisfy { (0..<count).contains($0) })
                }
            }
        }
    }

    func testArchiveOptOutAndValidation() throws {
        let home = WorkspacePages()
        let other = BrowserWorkspace(id: UUID(), name: "Reading", tint: .teal)
        let pin = BrowserTab(title: "Notes", urlString: "https://example.org/", isPinned: true)
        let a = BrowserTab(urlString: "https://example.com/a")
        let b = BrowserTab(urlString: "https://example.com/b")
        let sensitive = BrowserTab(urlString: "https://example.com/c?token=private")
        let pair = BrowserSplit(leftTabID: a.id, rightTabID: b.id)
        let pages = WorkspacePages(collection: TabCollection(tabs: [pin,a,b,sensitive], selectedID: b.id),
                                   splits: [pair], sidebar: false)
        for enabled in [true, false] {
            let data = try XCTUnwrap(WorkspaceArchive.encode([.primary, other], selected: other.id,
                pages: [other.id: pages], restore: enabled))
            XCTAssertEqual(WorkspaceArchive.encode([.primary, other], selected: other.id,
                pages: [other.id: pages], restore: enabled), data)
            XCTAssertNotEqual(WorkspaceArchive.encode([.primary, other], selected: BrowserWorkspace.primary.id,
                pages: [other.id: pages], restore: enabled), data)
            var changed = pages
            changed.sidebar.toggle()
            let toggled = try XCTUnwrap(WorkspaceArchive.encode([.primary, other], selected: other.id,
                pages: [other.id: changed], restore: enabled))
            XCTAssertEqual(data == toggled, !enabled)
            let decoded = try XCTUnwrap(WorkspaceArchive.decode(data, home: home, restore: enabled))
            XCTAssertEqual(decoded.0, [.primary, other])
            XCTAssertEqual(decoded.1, other.id)
            let space = try XCTUnwrap(decoded.2[other.id])
            XCTAssertEqual(space.collection.pinnedTabs.map(\.id), [pin.id])
            XCTAssertEqual(space.collection.unpinnedTabs.map(\.urlString), enabled ? [a.urlString,b.urlString] : [""])
            XCTAssertEqual(space.splits.count, enabled ? 1 : 0)
            if enabled { XCTAssertEqual(space.collection.selectedID, b.id) }
            else { XCTAssertNil(try JSONDecoder().decode(WorkspaceArchive.self, from: data).entries.last?.session) }
        }
        let withoutPreview = try XCTUnwrap(WorkspaceArchive.encode([.primary, other], selected: other.id,
            pages: [other.id: pages], restore: true, preview: a.id))
        let filtered = try XCTUnwrap(WorkspaceArchive.decode(withoutPreview, home: home, restore: true)?.2[other.id])
        XCTAssertEqual(filtered.collection.unpinnedTabs.map(\.id), [b.id])
        XCTAssertTrue(filtered.splits.isEmpty)
        let collision = WorkspaceArchive.encode([.primary, other], selected: other.id, pages: [other.id: pages], restore: true)
        XCTAssertNil(WorkspaceArchive.decode(collision, home: pages, restore: true))
        XCTAssertNil(WorkspaceArchive.decode(Data("bad".utf8), home: home, restore: true))
    }

    #if canImport(CefSwiftUI)
    @MainActor
    func testMovePreservesIdentityAndRestoresDestination() throws {
        let name = "Workspace-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        settings.restoreSession = true
        let store = TabStore(initialAddress: "https://example.org/doc", pinnedTabsDefaults: defaults)
        store.observeSessionPreference(settings)
        let page = store.selectedID
        let destination = BrowserWorkspace(id: UUID(), name: "Reading", tint: .purple)
        store.saveWorkspace(destination)
        XCTAssertEqual(store.workspaceID, destination.id)
        store.nextWorkspace(-1)
        XCTAssertEqual(store.selectedID, page)
        store.moveToWorkspace(page, destination: destination.id)
        XCTAssertEqual(store.selectedID, page)
        XCTAssertEqual(store.workspaceID, destination.id)
        store.flushSession()
        let restored = TabStore(pinnedTabsDefaults: defaults)
        XCTAssertEqual(restored.selectedID, page)
        XCTAssertEqual(restored.currentWorkspace, destination)
        let incoming = TabStore(initialAddress: "https://example.org/new", pinnedTabsDefaults: defaults)
        XCTAssertEqual(incoming.currentWorkspace, destination)
        XCTAssertEqual(incoming.selectedTab?.urlString, "https://example.org/new")
        XCTAssertTrue(incoming.tabs.contains { $0.id == page })
        restored.nextWorkspace(1)
        XCTAssertFalse(restored.tabs.contains { $0.id == page })
    }
    #endif
}
