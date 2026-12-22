import XCTest
@testable import KestrelWebKit

final class PowerModeTests: XCTestCase {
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

    func testLimitsAndExplicitOverrides() {
        let modes = [PowerMode.pluggedIn, .battery, .ultra]
        XCTAssertEqual(modes.map { $0.panelRate(120) }, [120, 60, 30])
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
