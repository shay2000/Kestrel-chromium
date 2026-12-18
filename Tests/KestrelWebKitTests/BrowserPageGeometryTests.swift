import XCTest
@testable import KestrelWebKit

final class BrowserPageGeometryTests: XCTestCase {
    func testPanelMotionSamplesPresentationTimeAcrossDisplays() {
        let motion = PanelMotion(start: 0, end: 1)
        for hz in [60, 90, 120, 144, 240] {
            let frames = (0...Int(ceil(0.18 * Double(hz)))).map { motion.position(after: Double($0) / Double(hz)) }
            XCTAssertEqual(frames.first, 0)
            XCTAssertEqual(frames.last, 1)
            XCTAssertEqual(frames, frames.sorted())
            XCTAssertEqual(Set(frames).count, frames.count)
        }
        XCTAssertEqual(motion.position(after: 0.09), 0.75, accuracy: 0.0001)
        XCTAssertEqual(motion.position(after: 0.5), 1)
    }

    func testPanelReversalStartsAtVisibleWidthAndStopsAtTarget() {
        let reverse = PanelMotion(start: 0.5, end: 0)
        XCTAssertEqual(reverse.position(after: -0.01), 0.5)
        XCTAssertEqual(reverse.position(after: 0.045), 0.125, accuracy: 0.0001)
        XCTAssertEqual(reverse.position(after: 0.09), 0)
        XCTAssertEqual(PanelMotion(start: 1, end: 1).position(after: 0), 1)
    }

    func testPanelReversalsInBothDirectionsWithChangingWidth() {
        for progress: CGFloat in [0.25, 0.5, 0.9] {
            for target: CGFloat in [0, 1] {
                let reverse = PanelMotion(start: progress, end: target)
                XCTAssertEqual(reverse.position(after: 0) * 190, progress * 190)
                let halfway = reverse.position(after: 0.09 * Double(abs(target - progress)))
                XCTAssertEqual(halfway * 280, (progress + 0.75 * (target - progress)) * 280, accuracy: 0.001)
                XCTAssertEqual(reverse.position(after: 0.18) * 280, target * 280)
            }
        }
    }

    func testSnapshotsExcludeTheNativeHeaderInEitherViewOrientation() {
        let bounds = CGRect(x: 10, y: 20, width: 700, height: 400)
        XCTAssertEqual(BrowserPageGeometry.contentRect(in: bounds, headerHeight: 40, isFlipped: false),
                       CGRect(x: 10, y: 20, width: 700, height: 360))
        XCTAssertEqual(BrowserPageGeometry.contentRect(in: bounds, headerHeight: 40, isFlipped: true),
                       CGRect(x: 10, y: 60, width: 700, height: 360))
    }
    func testHeaderCropNeverExpandsAViewportOrProducesNegativeHeight() {
        let bounds = CGRect(x: 5, y: 8, width: 700, height: 25)
        XCTAssertEqual(BrowserPageGeometry.contentRect(in: bounds, headerHeight: -10, isFlipped: false), bounds)
        XCTAssertEqual(BrowserPageGeometry.contentRect(in: bounds, headerHeight: 40, isFlipped: false).height, 0)
        XCTAssertEqual(BrowserPageGeometry.contentRect(in: bounds, headerHeight: 40, isFlipped: true).height, 0)
    }
    func testFractionalPageCoversTheToolbarJoinAtBothDisplayScales() {
        let host = CGRect(x: 100.23, y: -30.61, width: 800.3, height: 600.2)
        for scale in [CGFloat(1), 2] {
            let result = BrowserPageGeometry.coveringFrame(host, scale: scale)
            XCTAssertLessThanOrEqual(result.minX, host.minX)
            XCTAssertLessThanOrEqual(result.minY, host.minY)
            XCTAssertGreaterThanOrEqual(result.maxX, host.maxX)
            XCTAssertGreaterThanOrEqual(result.maxY, host.maxY)
            XCTAssertEqual(result.maxY * scale, (result.maxY * scale).rounded())
            XCTAssertLessThan(result.maxY - host.maxY, 1 / scale)
        }
    }
    func testIntegralFramesDoNotAddAnInsetOrBorder() {
        let host = CGRect(x: 10, y: 20, width: 700, height: 400)
        XCTAssertEqual(BrowserPageGeometry.coveringFrame(host, scale: 2), host)
    }
}

#if canImport(CefSwiftUI)
import SwiftUI

final class RailIconCacheTests: XCTestCase {
    @MainActor
    func testNewOverlayGetsExactIconUntilExpiry() throws {
        let cache = RailIconCache()
        let url = try XCTUnwrap(URL(string: "https://example.org/favicon.ico"))
        cache.store(Image(systemName: "star.fill"), for: url, now: 50)
        let loaded = try XCTUnwrap(cache.lookup(url, now: 51))
        XCTAssertTrue(cache.lookup(url, now: 649) === loaded)
        XCTAssertNil(cache.lookup(url, now: 650))
        XCTAssertNil(cache.lookup(url.appendingPathComponent("other"), now: 51))
    }
}
#endif
