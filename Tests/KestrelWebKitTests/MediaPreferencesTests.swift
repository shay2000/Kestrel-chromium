#if canImport(CefSwiftUI)
import XCTest
@testable import KestrelWebKit

final class MediaPreferencesTests: XCTestCase {
    @MainActor
    func testIndependentTriggersAndSleepDefault() throws {
        let name = "TestVideo-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        for tab in [false, true] {
            for window in [false, true] {
                let original = AppSettings(defaults: defaults)
                if !tab && !window {
                    XCTAssertFalse(original.pipOnTab)
                    XCTAssertFalse(original.pipOnWindow)
                    XCTAssertEqual(original.sleepMinutes, 0)
                }
                original.pipOnTab = tab
                original.pipOnWindow = window
                original.sleepMinutes = 30
                let restored = AppSettings(defaults: defaults)
                XCTAssertEqual(restored.pipOnTab, tab)
                XCTAssertEqual(restored.pipOnWindow, window)
                XCTAssertEqual(restored.sleepMinutes, 30)
            }
        }
        defaults.set(-1, forKey: "kestrel.tabs.sleepMinutes")
        XCTAssertEqual(AppSettings(defaults: defaults).sleepMinutes, 0)
    }
}
#endif
