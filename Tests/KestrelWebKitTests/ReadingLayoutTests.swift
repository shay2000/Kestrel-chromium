import XCTest
@testable import KestrelWebKit

final class ReadingLayoutTests: XCTestCase {
    func testThirdPaneAndStackRestoration() throws {
        let pages = (0...2).map { BrowserTab(urlString: "https://example.org/\($0)") }
        let ids = pages.map(\.id)
        var split = BrowserSplit(leftTabID: ids[0], rightTabID: ids[1])
        split.addThird(ids[0])
        XCTAssertNil(split.thirdTabID)
        split.addThird(ids[2])
        split.stacked = true
        split.place(ids[2], on: .left)
        XCTAssertEqual(split.members, [ids[2], ids[1], ids[0]])
        let collection = TabCollection(tabs: pages, selectedID: ids[0])
        let data = BrowserSession.encode(collection: collection, splits: [split], sidebar: true, preview: nil)
        let restored = try XCTUnwrap(BrowserSession.restore(data, pins: []))
        XCTAssertEqual(restored.0.selectedID, ids[0])
        XCTAssertEqual(restored.1.first?.members, split.members)
        XCTAssertEqual(restored.1.first?.stacked, true)
        let excluded = BrowserSession.encode(collection: collection, splits: [split], sidebar: true, preview: ids[0])
        XCTAssertEqual(BrowserSession.restore(excluded, pins: [])?.1.first?.members, [ids[2], ids[1]])
    }

    func testSnapThresholds() {
        XCTAssertEqual(BrowserSplit.snapped(0.49), 0.5)
        XCTAssertEqual(BrowserSplit.snapped(0.32), 1.0 / 3)
        XCTAssertEqual(BrowserSplit.snapped(0.68), 2.0 / 3)
        XCTAssertEqual(BrowserSplit.snapped(0.61), 0.61)
    }
}
