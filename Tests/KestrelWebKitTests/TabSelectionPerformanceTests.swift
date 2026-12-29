#if canImport(CefSwiftUI)
import Combine
import XCTest
@testable import KestrelWebKit

final class TabSelectionPerformanceTests: XCTestCase {
    @MainActor
    func testOnlyChangedSelectionPublishesWhenSearchIsClosed() throws {
        let pin = BrowserTab(title: "Notes", urlString: "https://example.org/", isPinned: true)
        let tabs = TabStore(windowPins: [pin])
        let id = try XCTUnwrap(tabs.tabs.first(where: { $0.isPinned })?.id)
        let blank = tabs.selectedID
        XCTAssertNotEqual(blank, id)
        XCTAssertNil(tabs.preparedBrowser(for: id))
        XCTAssertNil(tabs.preparedBrowser(for: blank))
        tabs.dismissNewTabSearch()
        var updates = 0
        let observation = tabs.objectWillChange.sink { updates += 1 }
        defer { observation.cancel() }

        tabs.select(id: id)
        XCTAssertEqual(tabs.selectedID, id)
        XCTAssertEqual(updates, 1)
        tabs.select(id: id)
        tabs.dismissNewTabSearch()
        tabs.select(id: UUID())
        XCTAssertEqual(updates, 1)
        tabs.select(id: blank)
        XCTAssertEqual(updates, 2)

        tabs.presentNewTabSearch()
        tabs.newTabSearchQuery = "draft"
        tabs.select(id: id)
        XCTAssertFalse(tabs.isNewTabSearchPresented)
        XCTAssertTrue(tabs.newTabSearchQuery.isEmpty)
    }

    @MainActor
    func testColdStoreKeepsExistingMetadataUntilPageChanges() throws {
        let pin = BrowserTab(title: "Notes", urlString: "https://example.org/",
                             faviconURL: "https://example.org/icon.png", isPinned: true)
        let tabs = TabStore(windowPins: [pin])
        let saved = try XCTUnwrap(tabs.tabs.first { $0.isPinned })
        var updates = 0
        let observation = tabs.objectWillChange.sink { updates += 1 }
        defer { observation.cancel() }
        let store = tabs.browser(for: saved.id)
        XCTAssertEqual(store.pageTitle, pin.title)
        XCTAssertEqual(store.faviconURL, pin.faviconURL)
        XCTAssertEqual(updates, 0)
        store.addressText = "https://example.org/next"
        XCTAssertEqual(tabs.tabs.first { $0.id == saved.id }?.urlString, store.addressText)
        XCTAssertEqual(updates, 1)
    }

    @MainActor
    func testSingleTabCyclingDoesNotPublish() {
        let tabs = TabStore()
        let id = tabs.selectedID
        var updates = 0
        let observation = tabs.objectWillChange.sink { updates += 1 }
        defer { observation.cancel() }
        tabs.selectNext()
        tabs.selectPrevious()
        XCTAssertEqual(tabs.selectedID, id)
        XCTAssertEqual(updates, 0)
    }
}
#endif
