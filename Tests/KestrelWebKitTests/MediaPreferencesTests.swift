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
                    XCTAssertEqual(original.sleepMinutes, PowerMode.followMode)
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
        for value in [0, PowerMode.followMode] {
            let settings = AppSettings(defaults: defaults)
            settings.sleepMinutes = value
            XCTAssertEqual(AppSettings(defaults: defaults).sleepMinutes, value)
        }
        defaults.set(-1, forKey: "kestrel.tabs.sleepMinutes")
        XCTAssertEqual(AppSettings(defaults: defaults).sleepMinutes, 0)
    }

    func testPreferenceChangeCancelsMatchingAttemptInFlight() {
        var gate = AutomaticVideoGate()
        let tabAttempt = gate.begin(reason: .tab)
        XCTAssertTrue(gate.matches(tabAttempt, preferenceEnabled: true))
        XCTAssertEqual(gate.reason, .tab)

        // Turning off the other trigger must not disturb an in-flight attempt.
        XCTAssertFalse(gate.preferenceChanged(tab: true, window: false))
        XCTAssertTrue(gate.matches(tabAttempt, preferenceEnabled: true))

        // Turning off the matching trigger cancels the attempt and rotates the
        // generation, so re-enabling the preference cannot revive it.
        XCTAssertTrue(gate.preferenceChanged(tab: false, window: true))
        XCTAssertNil(gate.reason)
        XCTAssertFalse(gate.matches(tabAttempt, preferenceEnabled: true))

        let windowAttempt = gate.begin(reason: .window)
        XCTAssertTrue(gate.matches(windowAttempt, preferenceEnabled: true))
        XCTAssertFalse(gate.preferenceChanged(tab: false, window: true))
        XCTAssertTrue(gate.matches(windowAttempt, preferenceEnabled: true))
        XCTAssertTrue(gate.preferenceChanged(tab: false, window: false))
        XCTAssertNil(gate.reason)
        XCTAssertFalse(gate.matches(windowAttempt, preferenceEnabled: true))

        let cancelled = gate.begin(reason: .tab)
        gate.cancel()
        XCTAssertFalse(gate.matches(cancelled, preferenceEnabled: true))
        XCTAssertNil(gate.reason)
    }

    func testPreferenceDisablingDuringActivePlayerStopsOnlyItsReason() {
        var gate = AutomaticVideoGate()
        _ = gate.begin(reason: .window)
        XCTAssertFalse(gate.preferenceChanged(tab: false, window: true))
        XCTAssertEqual(gate.reason, .window)
        XCTAssertTrue(gate.preferenceChanged(tab: false, window: false))
        XCTAssertNil(gate.reason)

        _ = gate.begin(reason: .tab)
        XCTAssertFalse(gate.preferenceChanged(tab: true, window: false))
        XCTAssertEqual(gate.reason, .tab)
        XCTAssertTrue(gate.preferenceChanged(tab: false, window: false))
        XCTAssertNil(gate.reason)
    }
}
#endif
