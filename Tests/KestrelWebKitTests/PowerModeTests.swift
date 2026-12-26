import XCTest
@testable import KestrelWebKit

final class PowerModeTests: XCTestCase {
    func testSleepRequiresTheSameIdleDocumentAcrossAsyncChecks() {
        let document = UUID()
        let used = Date(timeIntervalSince1970: 100)
        let automatic = TabSleepSnapshot(document: document, lastUsed: used, automaticDelay: 2)
        XCTAssertTrue(automatic.isCurrent(document: document, lastUsed: used, delay: 2))
        XCTAssertFalse(automatic.isCurrent(document: UUID(), lastUsed: used, delay: 2))
        XCTAssertFalse(automatic.isCurrent(document: nil, lastUsed: used, delay: 2))
        XCTAssertFalse(automatic.isCurrent(document: document, lastUsed: used.addingTimeInterval(1), delay: 2))
        XCTAssertFalse(automatic.isCurrent(document: document, lastUsed: used, delay: 10))
        let manual = TabSleepSnapshot(document: document, lastUsed: nil, automaticDelay: nil)
        XCTAssertTrue(manual.isCurrent(document: document, lastUsed: nil, delay: 0))
        XCTAssertFalse(manual.isCurrent(document: document, lastUsed: used, delay: 0))
    }

    func testAutomaticFollowsSourceAndSystemSaver() {
        XCTAssertEqual(PowerMode.automatic.resolved(onBattery: false, lowPower: false), .pluggedIn)
        XCTAssertEqual(PowerMode.automatic.resolved(onBattery: false, lowPower: true), .pluggedIn)
        XCTAssertEqual(PowerMode.automatic.resolved(onBattery: true, lowPower: false), .battery)
        XCTAssertEqual(PowerMode.automatic.resolved(onBattery: true, lowPower: true), .ultra)
        for mode in [PowerMode.pluggedIn, .battery, .ultra] {
            XCTAssertEqual(mode.resolved(onBattery: true, lowPower: true), mode)
            XCTAssertEqual(mode.resolved(onBattery: false, lowPower: false), mode)
        }
    }

    func testScrollBoostRespectsDisplaySpeedAndPower() {
        for mode in [PowerMode.pluggedIn, .battery, .ultra] {
            XCTAssertEqual(mode.scrollBoostDuration(maximum: 60, pointsPerSecond: 2000), 0)
            XCTAssertEqual(mode.scrollBoostDuration(maximum: 120, pointsPerSecond: 100), 0)
        }
        XCTAssertEqual(PowerMode.ultra.scrollBoostDuration(maximum: 120, pointsPerSecond: 2000), 0)
        XCTAssertEqual(PowerMode.battery.scrollBoostDuration(maximum: 120, pointsPerSecond: 450), 0)
        let battery = PowerMode.battery.scrollBoostDuration(maximum: 120, pointsPerSecond: 1200)
        XCTAssertGreaterThan(battery, 0)
        XCTAssertLessThan(battery, PowerMode.pluggedIn.scrollBoostDuration(maximum: 120, pointsPerSecond: 450))
    }

    func testLimitsAndExplicitOverrides() {
        let modes = [PowerMode.pluggedIn, .battery, .ultra]
        XCTAssertEqual(modes.map { $0.panelRate(120) }, [120, 120, 30])
        XCTAssertEqual(modes.map { $0.panelRate(24) }, [24, 24, 24])
        XCTAssertEqual(modes.map { $0.sleepDelay(PowerMode.followMode) }, [0, 10, 2])
        XCTAssertEqual(modes.map { $0.mediaSeconds(active: false) }, [2, 4, 6])
        XCTAssertEqual(modes.map { $0.mediaSeconds(active: true) }, [2, 2, 2])
        XCTAssertEqual(modes.map(\.extensionSeconds), [2, 5, 10])
        for delay in [0, 15, 30, 60] {
            XCTAssertTrue(modes.allSatisfy { $0.sleepDelay(delay) == delay })
        }
    }
}
