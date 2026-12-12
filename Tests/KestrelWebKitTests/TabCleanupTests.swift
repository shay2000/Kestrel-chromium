import XCTest
@testable import KestrelWebKit

final class TabCleanupTests: XCTestCase {
    func testSelectionExclusionsAndExactURLs() {
        let tabs = ["a", "b", "b", "a", "b?x=1", "c", "a"].map { BrowserTab(urlString: "https://example.com/" + $0) }
        let pin = BrowserTab(urlString: "https://example.com/c", isPinned: true)
        func result(_ mode: TabCleanup) -> [UUID] {
            mode.candidates(in: [pin] + tabs + [BrowserTab(), BrowserTab(isAssistant: true)],
                            keeping: tabs[3].id, protected: [tabs[6].id], lastUsed: [:]).map(\.id)
        }
        XCTAssertEqual(result(.duplicates), [tabs[0].id, tabs[2].id, tabs[5].id])
        XCTAssertEqual(result(.above), Array(tabs.prefix(3)).map(\.id))
        XCTAssertEqual(result(.below), [tabs[4].id, tabs[5].id])
        XCTAssertEqual(result(.others).count, 5)
        XCTAssertTrue(result(.inactive).isEmpty)
        XCTAssertTrue(TabCleanup.others.candidates(in: tabs, keeping: UUID(), protected: [], lastUsed: [:]).isEmpty)
    }

    func testActivityUsesLastSelection() {
        let now = Date()
        let a = BrowserTab(urlString: "https://a.example", createdAt: now.addingTimeInterval(-90000))
        let b = BrowserTab(urlString: "https://b.example", createdAt: a.createdAt)
        let current = BrowserTab()
        XCTAssertEqual(TabCleanup.inactive.candidates(in: [a,b,current], keeping: current.id,
                                                      protected: [], lastUsed: [a.id: now], now: now), [b])
    }

    #if canImport(CefSwiftUI)
    @MainActor
    func testCleanupRestoresOnlyReviewedTabsAndClearsMute() throws {
        let name = "Cleanup-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let pages = (0..<4).map { BrowserTab(urlString: "https://example.org/\($0)") }
        defaults.set(true, forKey: AppSettings.restoreKey)
        defaults.set(BrowserSession.encode(collection: TabCollection(tabs: pages),
                                           splits: [], sidebar: true, preview: nil), forKey: BrowserSession.key)
        let store = TabStore(pinnedTabsDefaults: defaults)
        store.toggleMute(pages[1].id)
        XCTAssertTrue(store.mutedIDs.contains(pages[1].id))
        store.cleanUp([pages[0], pages[1], pages[2]])
        XCTAssertEqual(store.recentlyClosedTabs.map(\.id), [pages[1].id, pages[2].id])
        XCTAssertTrue(store.mutedIDs.isEmpty)
        XCTAssertTrue(store.canUndoCleanup)
        store.undoCleanup()
        XCTAssertEqual(store.collection.unpinnedTabs.count, 4)
        XCTAssertEqual(store.selectedID, pages[0].id)
        XCTAssertTrue(store.recentlyClosedTabs.isEmpty)
        XCTAssertFalse(store.canUndoCleanup)
    }
    @MainActor
    func testReviewRevalidationAndBoundedReopen() throws {
        let name = "Review-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let pages = (0..<24).map { BrowserTab(urlString: "https://example.org/\($0)") }
        defaults.set(true, forKey: AppSettings.restoreKey)
        defaults.set(BrowserSession.encode(collection: TabCollection(tabs: pages),
                                           splits: [], sidebar: true, preview: nil), forKey: BrowserSession.key)
        let store = TabStore(pinnedTabsDefaults: defaults)
        var stale = pages[1]
        stale.urlString += "/changed"
        store.cleanUp([stale])
        XCTAssertTrue(store.recentlyClosedTabs.isEmpty)
        XCTAssertEqual(store.collection.unpinnedTabs.count, 24)
        for page in pages.dropFirst() { store.closeTab(id: page.id) }
        XCTAssertEqual(store.recentlyClosedTabs.map(\.id), pages.suffix(20).map(\.id))
        XCTAssertEqual(store.closedAt.count, 20)
        store.reopenClosedTab(id: pages[1].id)
        XCTAssertEqual(store.selectedID, pages[0].id)
        store.reopenClosedTab(id: pages[5].id)
        XCTAssertEqual(store.selectedID, pages[5].id)
        store.reopenClosedTab()
        XCTAssertEqual(store.selectedID, pages[23].id)
        XCTAssertNil(store.closedAt[pages[5].id])
    }
    #endif
}
