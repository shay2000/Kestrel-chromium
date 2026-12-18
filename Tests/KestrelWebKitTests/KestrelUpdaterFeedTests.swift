#if canImport(Sparkle) && DEBUG
import Sparkle
import XCTest
@testable import KestrelWebKit

@MainActor
final class KestrelUpdaterFeedTests: XCTestCase {
    func testLoopbackFeedIsReturnedAndRetained() throws {
        let feed = "http://127.0.0.1:8765/appcast.xml"
        let updater = KestrelUpdater(testingFeedURLString: feed)
        let feedURL = try XCTUnwrap(updater.effectiveFeedURL)
        XCTAssertEqual(feedURL.absoluteString, feed)
        XCTAssertTrue(updater.effectiveFeedURL?.absoluteString == feed, "The delegate must stay retained for the updater's lifetime")
    }

    func testFeedOverrideDoesNotChangeSparkleStandardDefaultsKeys() throws {
        let feed = "http://127.0.0.1:8765/appcast.xml"
        let keys = [
            "SUFeedURL",
            "SUEnableAutomaticChecks",
            "SUAutomaticallyUpdate",
            "SUHasLaunchedBefore",
        ]
        let before = keys.reduce(into: [String: Any]()) { values, key in
            values[key] = UserDefaults.standard.object(forKey: key)
        }
        let updater = KestrelUpdater(testingFeedURLString: feed)
        XCTAssertEqual(updater.effectiveFeedURL?.absoluteString, feed)
        let after = keys.reduce(into: [String: Any]()) { values, key in
            values[key] = UserDefaults.standard.object(forKey: key)
        }
        XCTAssertTrue(NSDictionary(dictionary: after).isEqual(to: before))
    }

    func testNilFeedNeverFallsBackToLoopbackAndMatchesBundleWhenPresent() {
        let loopbackFeed = "http://127.0.0.1:8765/appcast.xml"
        let bundleFeed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        let updater = KestrelUpdater(testingFeedURLString: nil)
        XCTAssertNotEqual(updater.effectiveFeedURL?.absoluteString, loopbackFeed)
        if let bundleFeed {
            XCTAssertEqual(updater.effectiveFeedURL?.absoluteString, bundleFeed)
        }
    }
}

#endif
