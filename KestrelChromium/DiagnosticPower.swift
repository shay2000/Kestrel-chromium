import Foundation
#if os(macOS) && canImport(CefKit)
import Darwin
import IOKit
import IOKit.ps
#endif

struct DiagnosticBatteryEstimate: Codable {
    let scope: String
    let energyWh: Double
    let durationSeconds: Double
    let averageWatts: Double
    let chargePercentPerHour: Double
    let remainingHoursAtThisRate: Double
}

struct DiagnosticPowerSummary: Codable {
    let sampleCount: Int
    let durationSeconds: Double
    let observedModes: [String]
    let automaticStates: [String]
    let sourceChanges: Int
    let lowPowerChanges: Int
    let effectiveModeChanges: Int
    let checkedSamples: Int
    let modeMismatchCount: Int
    let saverMismatchCount: Int
    let averageAppCPUPercent: Double?
    let peakResidentBytes: UInt64?
    let battery: DiagnosticBatteryEstimate?
    let batteryUnavailableReason: String?

    var message: String {
        guard sampleCount > 0 else { return "Waiting for the first power sample." }
        let modes = observedModes.map { PowerMode(rawValue: $0)?.title ?? $0 }.joined(separator: ", ")
        var parts = ["Observed modes include \(modes)."]
        if checkedSamples > 0 {
            parts.append("\(checkedSamples) settled samples, \(modeMismatchCount) mode mismatches and \(saverMismatchCount) saver mismatches.")
        } else {
            parts.append("No settled mode checks yet.")
        }
        if let averageAppCPUPercent {
            parts.append(String(format: "Kestrel main process averaged %.1f%% CPU.", averageAppCPUPercent))
        }
        if let battery {
            parts.append(String(format: "The whole Mac averaged %.2f W. At this rate, %.1f hours remain.",
                                battery.averageWatts, battery.remainingHoursAtThisRate))
        } else if let batteryUnavailableReason {
            parts.append(batteryUnavailableReason)
        }
        return parts.joined(separator: " ")
    }
}

/// Only numeric telemetry, known mode names and elapsed time. Never retain
/// the battery registry, device identifiers, foreground application or URLs.
struct DiagnosticPower: Codable {
    let elapsed: Double
    let selectedMode: String
    let effectiveMode: String
    let saverApplied: Bool
    let onBattery: Bool?
    let lowPower: Bool
    let thermalState: String
    let externalConnected: Bool?
    let isCharging: Bool?
    let chargeMAh: Int?
    let capacityMAh: Int?
    let voltageMV: Int?
    // Cumulative CPU for this process only. One busy core is 100%.
    let appCPUSeconds: Double?
    let residentBytes: UInt64?

    #if os(macOS) && canImport(CefKit)
    @MainActor static func capture(elapsed: Double) -> DiagnosticPower {
        let mode = KestrelPower.shared
        let info = ProcessInfo.processInfo
        let source = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let kind = IOPSGetProvidingPowerSourceType(source)?.takeUnretainedValue() as String?
        let battery = readBattery()
        let thermal: String
        switch info.thermalState {
        case .nominal: thermal = "nominal"
        case .fair: thermal = "fair"
        case .serious: thermal = "serious"
        case .critical: thermal = "critical"
        @unknown default: thermal = "unknown"
        }
        let usage = processUsage()
        return DiagnosticPower(elapsed: elapsed, selectedMode: mode.selection.rawValue,
                               effectiveMode: mode.effective.rawValue, saverApplied: mode.saverApplied,
                               onBattery: kind == kIOPSBatteryPowerValue ? true : (kind == kIOPSACPowerValue ? false : nil),
                               lowPower: info.isLowPowerModeEnabled, thermalState: thermal,
                               externalConnected: battery?.externalConnected, isCharging: battery?.isCharging,
                               chargeMAh: battery?.charge, capacityMAh: battery?.capacity, voltageMV: battery?.voltage,
                               appCPUSeconds: usage?.seconds, residentBytes: usage?.bytes)
    }

    private struct Reading {
        let externalConnected: Bool?
        let isCharging: Bool?
        let charge: Int?
        let capacity: Int?
        let voltage: Int?
    }

    private static func readBattery() -> Reading? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        let battery = IOIteratorNext(iterator)
        guard battery != 0 else { return nil }
        defer { IOObjectRelease(battery) }
        let other = IOIteratorNext(iterator)
        guard other == 0 else {
            IOObjectRelease(other)
            return nil
        }
        func value(_ key: String) -> NSNumber? {
            IORegistryEntryCreateCFProperty(battery, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? NSNumber
        }
        func flag(_ key: String) -> Bool? {
            guard let n = value(key), CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        }
        func integer(_ key: String) -> Int? {
            guard let n = value(key), CFGetTypeID(n) == CFNumberGetTypeID(),
                  !["f", "d"].contains(String(cString: n.objCType)) else { return nil }
            return n.intValue
        }
        return Reading(externalConnected: flag("ExternalConnected"), isCharging: flag("IsCharging"),
                       charge: integer("AppleRawCurrentCapacity"), capacity: integer("AppleRawMaxCapacity"),
                       voltage: integer("Voltage"))
    }

    private static func processUsage() -> (seconds: Double, bytes: UInt64)? {
        var usage = rusage_info_v6()
        let status = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
            }
        }
        var timebase = mach_timebase_info_data_t()
        guard status == 0, mach_timebase_info(&timebase) == KERN_SUCCESS, timebase.denom > 0 else { return nil }
        let ticks = Double(usage.ri_user_time) + Double(usage.ri_system_time)
        let seconds = ticks * Double(timebase.numer) / Double(timebase.denom) / 1e9
        return (seconds, usage.ri_resident_size)
    }
    #endif

    static func summary(_ samples: [DiagnosticPower], batteryStart: Double = 0) -> DiagnosticPowerSummary {
        var automatic = [String]()
        var modes: [String] = []
        var sources = 0, lowPower = 0, transitions = 0, checked = 0, mismatches = 0, saver = 0
        var previous: DiagnosticPower?
        var settledSince = samples.first?.elapsed ?? 0
        for sample in samples {
            if !modes.contains(sample.effectiveMode) { modes.append(sample.effectiveMode) }
            if let previous {
                if previous.effectiveMode != sample.effectiveMode { transitions += 1 }
                if previous.onBattery != nil, sample.onBattery != nil, previous.onBattery != sample.onBattery {
                    sources += 1
                }
                if previous.lowPower != sample.lowPower { lowPower += 1 }
                let interval = sample.elapsed - previous.elapsed
                if previous.selectedMode != sample.selectedMode || previous.onBattery != sample.onBattery ||
                    previous.lowPower != sample.lowPower || interval <= 0 || interval > 45 {
                    settledSince = sample.elapsed
                }
            }
            previous = sample
            // Give asynchronous notifications two normal sample intervals.
            guard sample.elapsed - settledSince >= 10,
                  let selection = PowerMode(rawValue: sample.selectedMode),
                  let effective = PowerMode(rawValue: sample.effectiveMode),
                  selection != .automatic || sample.onBattery != nil else { continue }
            checked += 1
            let expected = selection.resolved(onBattery: sample.onBattery ?? false, lowPower: sample.lowPower)
            if selection == .automatic, effective == expected, sample.saverApplied == (effective == .ultra),
               !automatic.contains(effective.rawValue) {
                automatic.append(effective.rawValue)
            }
            if effective != expected { mismatches += 1 }
            if sample.saverApplied != (effective == .ultra) { saver += 1 }
        }
        let duration = max(0, (samples.last?.elapsed ?? 0) - (samples.first?.elapsed ?? 0))
        var cpu: Double?
        if duration > 0, let start = samples.first?.appCPUSeconds, let end = samples.last?.appCPUSeconds,
           end >= start {
            cpu = (end - start) / duration * 100
        }
        // Full includes an explicit AC/battery transition exercise. Only the
        // independent final phase is eligible for the discharge estimate.
        let result = discharge(samples.filter { $0.elapsed >= batteryStart })
        return DiagnosticPowerSummary(sampleCount: samples.count, durationSeconds: duration, observedModes: modes, automaticStates: automatic,
                                      sourceChanges: sources, lowPowerChanges: lowPower, effectiveModeChanges: transitions,
                                      checkedSamples: checked, modeMismatchCount: mismatches, saverMismatchCount: saver,
                                      averageAppCPUPercent: cpu, peakResidentBytes: samples.compactMap(\.residentBytes).max(),
                                      battery: result.estimate, batteryUnavailableReason: result.reason)
    }

    // Keep in step with scripts/measure-battery-macos.py. Never infer mAh
    // from percentages or attribute a system discharge rate to the app.
    private static func discharge(_ samples: [DiagnosticPower]) -> (estimate: DiagnosticBatteryEstimate?, reason: String?) {
        guard let first = samples.first, let last = samples.last else { return (nil, "No battery samples.") }
        var baseline = 0, initial = 0, remaining = 0, previousVoltage = 0
        var energyWh = 0.0
        var previousTime: Double?
        for sample in samples {
            guard sample.onBattery == true, sample.externalConnected == false, sample.isCharging == false else {
                return (nil, "A power estimate requires a Mac running on battery throughout.")
            }
            guard let charge = sample.chargeMAh, let full = sample.capacityMAh, let voltage = sample.voltageMV,
                  (500...30000).contains(full), (1...full).contains(charge), (3000...30000).contains(voltage) else {
                return (nil, "Valid raw battery capacity and voltage are unavailable.")
            }
            if let previousTime {
                let interval = sample.elapsed - previousTime
                guard interval > 0, interval <= 45, charge <= remaining,
                      abs(full - baseline) * 100 <= baseline else {
                    return (nil, "A sampling gap, charge increase or battery recalibration invalidated this estimate.")
                }
                energyWh += Double(remaining - charge) * Double(previousVoltage + voltage) / 2e6
            } else {
                initial = charge
                baseline = full
            }
            remaining = charge
            previousVoltage = voltage
            previousTime = sample.elapsed
        }
        let duration = last.elapsed - first.elapsed
        let used = initial - remaining
        guard duration >= 900, used * 100 >= baseline * 2 else {
            return (nil, "A power estimate needs at least 15 minutes and 2% discharge.")
        }
        let hours = duration / 3600
        return (DiagnosticBatteryEstimate(scope: "Whole Mac including the display and other apps",
                                          energyWh: energyWh, durationSeconds: duration, averageWatts: energyWh / hours,
                                          chargePercentPerHour: Double(used) * 100 / Double(baseline) / hours,
                                          remainingHoursAtThisRate: hours * Double(remaining) / Double(used)), nil)
    }
}
