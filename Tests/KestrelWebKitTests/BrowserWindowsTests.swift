#if canImport(CefSwiftUI)
import XCTest
@testable import KestrelWebKit

final class BrowserWindowsTests: XCTestCase {
    @MainActor
    func testSeparateSelectionBackgroundBindingAndWindowUndo() throws {
        let suite = "WindowUndo-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pages = ["left", "right"].map { BrowserTab(urlString: "https://example.org/" + $0) }
        let pair = BrowserSplit(leftTabID: pages[0].id, rightTabID: pages[1].id)
        defaults.set(true, forKey: AppSettings.restoreKey)
        defaults.set(BrowserSession.encode(collection: TabCollection(tabs: pages), splits: [pair],
                                           sidebar: true, preview: nil), forKey: BrowserSession.key)
        let primary = TabStore(pinnedTabsDefaults: defaults)
        let windows = BrowserWindows(first: primary, settings: AppSettings())
        XCTAssertTrue(windows.claim() === primary)
        let first = primary.selectedID
        let split = primary.split
        XCTAssertNotNil(split)
        windows.bindBackground(first)
        let second = windows.claim()
        second.documentActivityChanged(true)
        XCTAssertTrue(windows.active === second)
        XCTAssertTrue(windows.agentStore === primary)
        XCTAssertNotEqual(second.selectedID, first)
        XCTAssertNil(second.split)
        let saved = second.selectedID
        windows.close(second) { XCTFail("Empty document should close") }
        XCTAssertTrue(windows.active === primary)
        XCTAssertEqual(primary.split, split)
        windows.reopen { XCTAssertEqual(windows.claim().selectedID, saved) }
        XCTAssertTrue(windows.closed.isEmpty)
        windows.bindBackground(nil)
    }

    @MainActor
    func testClosedWindowsEvictOldestAndEmptyUndoIsInert() {
        let windows = BrowserWindows(first: TabStore(), settings: AppSettings())
        _ = windows.claim()
        windows.reopen { XCTFail("Nothing to reopen") }
        for _ in 0..<7 { windows.close(windows.claim()) { XCTFail("Unexpected cancellation") } }
        XCTAssertEqual(windows.closed.count, 5)
    }
}
#endif
