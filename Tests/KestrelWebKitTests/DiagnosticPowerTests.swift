import XCTest
@testable import KestrelWebKit

final class DiagnosticPowerTests: XCTestCase {
    private func sample(_ time: Double, choice: PowerMode = .automatic, mode: PowerMode = .battery,
                        saver: Bool = false, battery: Bool? = true, low: Bool = false,
                        external: Bool? = false, charging: Bool? = false, charge: Int? = 5000,
                        full: Int? = 6000, voltage: Int? = 12000) -> DiagnosticPower {
        DiagnosticPower(elapsed: time, selectedMode: choice.rawValue, effectiveMode: mode.rawValue,
                        saverApplied: saver, onBattery: battery, lowPower: low, thermalState: "nominal",
                        externalConnected: external, isCharging: charging, chargeMAh: charge,
                        capacityMAh: full, voltageMV: voltage, appCPUSeconds: 12 + time / 4,
                        residentBytes: 4096 + UInt64(time))
    }

    private func trial(drop: Int = 10) -> [DiagnosticPower] {
        (0...30).map { sample(Double($0 * 30), charge: 5000 - drop * $0) }
    }

    func testWholeMacEstimateAndMainProcessCounters() throws {
        let samples = trial()
        let summary = DiagnosticPower.summary(samples)
        let estimate = try XCTUnwrap(summary.battery)
        XCTAssertNil(summary.batteryUnavailableReason)
        XCTAssertEqual(summary.durationSeconds, 900)
        XCTAssertEqual(estimate.energyWh, 3.6, accuracy: 0.0001)
        XCTAssertEqual(estimate.averageWatts, 14.4, accuracy: 0.0001)
        XCTAssertEqual(estimate.chargePercentPerHour, 20, accuracy: 0.0001)
        XCTAssertEqual(estimate.remainingHoursAtThisRate, 3.9167, accuracy: 0.0001)
        XCTAssertTrue(summary.message.contains("whole Mac"))
        XCTAssertEqual(summary.averageAppCPUPercent, 25)
        XCTAssertEqual(summary.peakResidentBytes, 4996)
        XCTAssertEqual(summary.modeMismatchCount, 0)
        let encoded = try JSONEncoder().encode(samples)
        let restored = try JSONDecoder().decode([DiagnosticPower].self, from: encoded)
        XCTAssertEqual(DiagnosticPower.summary(restored).message, summary.message)
        XCTAssertNoThrow(try JSONEncoder().encode(summary))
    }

    func testRejectsBadUnitsChargingClockGapsAndRecalibration() {
        let valid = trial()
        for invalid in [sample(300, battery: nil, charge: 4900), sample(300, battery: false, charge: 4900),
                        sample(300, external: true, charge: 4900), sample(300, external: nil, charge: 4900),
                        sample(300, charging: true, charge: 4900), sample(300, charging: nil, charge: 4900),
                        sample(300, charge: nil), sample(300, charge: 0),
                        sample(300, charge: 6001), sample(300, charge: 95, full: 100),
                        sample(300, charge: 4900, full: 6061), sample(300, charge: 4900, voltage: 2999),
                        sample(300, charge: 4900, voltage: nil), sample(300, charge: 4911),
                        sample(270, charge: 4900), sample(316, charge: 4900)] {
            var broken = valid
            broken[10] = invalid
            let summary = DiagnosticPower.summary(broken)
            XCTAssertNil(summary.battery)
            XCTAssertNotNil(summary.batteryUnavailableReason)
        }
        XCTAssertNil(DiagnosticPower.summary(Array(valid.dropLast())).battery)
        XCTAssertNil(DiagnosticPower.summary(trial(drop: 3)).battery)
        XCTAssertNotNil(DiagnosticPower.summary(trial(drop: 4)).battery)
        XCTAssertNil(DiagnosticPower.summary([]).averageAppCPUPercent)
        XCTAssertNil(DiagnosticPower.summary([sample(0)]).battery)
    }

    func testSourceAndSaverTransitionsAllowNotificationLag() {
        let samples = [
            sample(0, mode: .pluggedIn, battery: false),
            sample(10, mode: .pluggedIn, battery: false),
            sample(15, mode: .pluggedIn), // AC disconnected
            sample(20), sample(25),
            sample(30, low: true), // system saver enabled
            sample(35, mode: .ultra, saver: true, low: true),
            sample(40, mode: .ultra, saver: true, low: true),
            sample(45, choice: .pluggedIn, mode: .pluggedIn, low: true),
            sample(55, choice: .pluggedIn, mode: .pluggedIn, low: true)
        ]
        let summary = DiagnosticPower.summary(samples)
        XCTAssertEqual(summary.observedModes, ["pluggedIn", "battery", "ultra"])
        XCTAssertEqual(summary.automaticStates, ["pluggedIn", "battery", "ultra"])
        XCTAssertEqual(summary.effectiveModeChanges, 3)
        XCTAssertEqual(summary.sourceChanges, 1)
        XCTAssertEqual(summary.lowPowerChanges, 1)
        XCTAssertEqual(summary.checkedSamples, 4)
        XCTAssertEqual(summary.modeMismatchCount, 0)
        XCTAssertEqual(summary.saverMismatchCount, 0)
        XCTAssertNil(summary.battery)
    }

    func testFullRunDischargeExcludesOnlyTheScheduledTransitionPhase() throws {
        let prefix = [sample(0, mode: .pluggedIn, battery: false, external: true),
                      sample(30), sample(60, mode: .pluggedIn, battery: false, external: true)]
        var workload = (0...60).map { sample(120 + Double($0) * 30, charge: 5000 - 5 * $0) }
        XCTAssertNil(DiagnosticPower.summary(prefix + workload).battery)
        let result = DiagnosticPower.summary(prefix + workload, batteryStart: 120)
        XCTAssertEqual(try XCTUnwrap(result.battery).durationSeconds, 1800)
        XCTAssertEqual(result.sourceChanges, 3)
        XCTAssertEqual(result.automaticStates, ["battery"])
        workload[5] = sample(270, external: true)
        XCTAssertNil(DiagnosticPower.summary(prefix + workload, batteryStart: 120).battery)
    }

    func testSettledFailuresAndUnknownPowerSource() {
        let samples = [
            sample(0, low: true), sample(5, low: true), sample(10, low: true),
            sample(15, mode: .ultra, low: true), // saver was not applied
            sample(20, battery: nil), sample(30, battery: nil),
            sample(80, mode: .pluggedIn) // restart grace period after a sampling gap
        ]
        let summary = DiagnosticPower.summary(samples)
        XCTAssertEqual(summary.checkedSamples, 2)
        XCTAssertEqual(summary.modeMismatchCount, 1)
        XCTAssertEqual(summary.saverMismatchCount, 1)
        XCTAssertTrue(summary.automaticStates.isEmpty)
    }

    func testStuckPluggedInCannotCountTheRequestedBatteryStates() {
        let samples = [sample(0, mode: .pluggedIn, battery: false), sample(10, mode: .pluggedIn, battery: false),
                       sample(15, mode: .pluggedIn), sample(25, mode: .pluggedIn),
                       sample(30, mode: .pluggedIn, low: true), sample(40, mode: .pluggedIn, low: true),
                       sample(45, mode: .pluggedIn, battery: false)]
        let result = DiagnosticPower.summary(samples)
        XCTAssertEqual(result.modeMismatchCount, 2)
        XCTAssertEqual(result.sourceChanges, 2)
        XCTAssertEqual(result.automaticStates, ["pluggedIn"])
    }
}
