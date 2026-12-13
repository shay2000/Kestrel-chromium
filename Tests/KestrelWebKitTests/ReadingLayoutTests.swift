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

    func testThreePaneMinimumSizesAndNoOverlap() throws {
        var split = BrowserSplit(leftTabID: UUID(), rightTabID: UUID())
        split.addThird(UUID())
        for width in [340.0, 565, 700, 1200] {
            for stacked in [true, false] {
                for ratio in [0.2, 0.5, 0.8] {
                    split.stacked = stacked
                    split.resize(to: ratio)
                    let size = CGSize(width: width, height: 500)
                    let layout = SplitGeometry(split, size: size, gap: 6)
                    for id in split.members {
                        let rect = try XCTUnwrap(layout.frames[id])
                        XCTAssertGreaterThanOrEqual(rect.width, 280)
                        XCTAssertGreaterThanOrEqual(rect.height, 160)
                        XCTAssertTrue(CGRect(origin: .zero, size: size).contains(rect))
                        for (other, frame) in layout.frames where id != other {
                            XCTAssertFalse(frame.intersects(rect))
                        }
                    }
                }
            }
        }
    }

    func testSnapThresholds() {
        XCTAssertEqual(BrowserSplit.snapped(0.49), 0.5)
        XCTAssertEqual(BrowserSplit.snapped(0.32), 1.0 / 3)
        XCTAssertEqual(BrowserSplit.snapped(0.68), 2.0 / 3)
        XCTAssertEqual(BrowserSplit.snapped(0.61), 0.61)
    }
}
