#if canImport(CefSwiftUI)
import AppKit
import Darwin

enum DiagnosticMode: String, Codable, CaseIterable {
    case quick, live, battery, full
    var batteryStart: Double { self == .full ? 120 : 0 }
    var seconds: Int {
        switch self {
        case .quick: 25
        case .live: 120
        case .battery: 1800
        case .full: 1920
        }
    }
    var title: String {
        switch self {
        case .quick: "Quick · 25 sec"
        case .live: "Live · 2 min"
        case .battery: "Battery · 30 min"
        case .full: "Full · 32 min"
        }
    }
    var guide: String {
        switch self {
        case .quick: "Keep this window visible. Two temporary local pages test switching, panel motion, video formats and a local WebRTC connection."
        case .live: "After the quick checks, open two restored tabs you haven’t visited since launch. Switch between loaded tabs six times and toggle both sidebars. Leave 15 seconds between power changes."
        case .full: "Start plugged in with Tabs → Power Mode → Automatic and macOS Low Power Mode off. Keep two restored tabs unopened. Follow the prompts for two minutes, then browse on battery for 30 minutes. One file covers all stages."
        case .battery: "Unplug before Run. Keep brightness and workload steady and the Mac awake. Use one power mode per run. Estimating whole-Mac power requires at least 15 minutes and 2% discharge."
        }
    }
}

struct DiagnosticDisplay: Codable {
    let maximumFPS: Int
    let scale: Double
    let widthPoints: Int
    let heightPoints: Int
    let reduceMotion: Bool
    let browserFullScreen: Bool
    var intervalCount = 0
    var medianMS: Double?
    var p95MS: Double?
    var worstMS: Double?
    var screenChanged = false

    @MainActor init(screen: NSScreen?, browserFullScreen: Bool) {
        maximumFPS = screen?.maximumFramesPerSecond ?? 0
        scale = Double(screen?.backingScaleFactor ?? 0)
        widthPoints = Int(screen?.frame.width ?? 0)
        heightPoints = Int(screen?.frame.height ?? 0)
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        self.browserFullScreen = browserFullScreen
    }

    mutating func summarise(_ intervals: [Double]) {
        let values = intervals.filter { $0.isFinite && $0 > 0 }.sorted()
        intervalCount = values.count
        guard !values.isEmpty else { return }
        medianMS = values[(values.count - 1) / 2]
        p95MS = values[Int(ceil(Double(values.count) * 0.95)) - 1]
        worstMS = values.last
    }
}

struct DiagnosticCheck: Codable, Identifiable {
    enum Status: String, Codable { case recorded, unavailable, incomplete, attention }
    let id: String
    let status: Status
    let detail: String

    init(_ id: String, _ status: Status, _ detail: String) {
        self.id = id
        self.status = status
        self.detail = detail
    }
}

/// Export only the explicit value types below. Never serialise a browser,
/// accessibility tree, diagnostic console, raw device registry or user settings.
struct DiagnosticReport: Encodable {
    enum Outcome: String, Codable { case completed, stopped }
    let schemaVersion = 1
    let appVersion: String
    let revision: String?
    let chromium: String?
    let macOS: String
    let logicalCores: Int
    let memoryGiB: Int
    let mode: DiagnosticMode
    let outcome: Outcome
    let durationSeconds: Double
    let display: DiagnosticDisplay
    let powerSamples: [DiagnosticPower]
    let batteryStartSeconds: Double
    let powerSummary: DiagnosticPowerSummary
    let trace: DiagnosticTraceReport
    let browser: DiagnosticBrowser.Results
    let checks: [DiagnosticCheck]

    init(mode: DiagnosticMode, outcome: Outcome, duration: Double, display: DiagnosticDisplay,
         samples: [DiagnosticPower], trace: DiagnosticTraceReport, browser: DiagnosticBrowser.Results) {
        let info = ProcessInfo.processInfo
        let os = info.operatingSystemVersion
        macOS = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        logicalCores = info.activeProcessorCount
        memoryGiB = Int(info.physicalMemory / 1_073_741_824)
        appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        revision = Bundle.main.object(forInfoDictionaryKey: "KestrelRevision") as? String
        chromium = Bundle.main.object(forInfoDictionaryKey: "KestrelChromiumVersion") as? String
        self.mode = mode
        self.outcome = outcome
        self.durationSeconds = duration
        self.display = display
        self.trace = trace
        self.browser = browser
        powerSamples = samples
        batteryStartSeconds = mode.batteryStart
        let power = DiagnosticPower.summary(samples, batteryStart: mode.batteryStart)
        powerSummary = power
        let missing: DiagnosticCheck.Status = outcome == .stopped ? .incomplete : .unavailable
        let hasMismatch = power.modeMismatchCount + power.saverMismatchCount > 0
        var rows: [DiagnosticCheck] = []
        if let median = display.medianMS, let tail = display.p95MS {
            rows.append(.init("display", display.screenChanged ? .attention : .recorded,
                              String(format: "%d Hz maximum · median %.1f ms · p95 %.1f ms", display.maximumFPS, median, tail)))
        } else {
            rows.append(.init("display", missing, "No display callbacks recorded"))
        }
        let timings = trace.panels.filter { $0.completed }
        let longest = timings.map(\.maxGapMS).max() ?? 0
        let motion = display.reduceMotion ? "Reduce Motion is on" : "No complete panel transitions"
        rows.append(.init("panels", timings.isEmpty ? missing : .recorded, timings.isEmpty ? motion :
            String(format: "%d transitions · longest callback gap %.1f ms", timings.count, longest)))
        let count = browser.probeReadyMS.count
        let complete = count == 2 && browser.switchMS.count == 6
        let browserStatus: DiagnosticCheck.Status = complete ? .recorded :
            (outcome == .stopped && !browser.rejectedContext ? .incomplete : .attention)
        rows.append(.init("browser", browserStatus, browser.rejectedContext ? "Temporary context unavailable" :
            "\(count)/2 local pages · \(browser.switchMS.count)/6 switches"))
        switch browser.rtc {
        case .connected: rows.append(.init("webRTC", .recorded, "Local data channel connected"))
        case .timedOut: rows.append(.init("webRTC", .attention, "Local data channel timed out"))
        default: rows.append(.init("webRTC", missing, "No local data channel result"))
        }
        let guided = mode == .full || mode == .live
        let created = trace.selections.filter { $0.kind == .cold && $0.createEndMS != nil }.count
        let enough = guided ? trace.coldRequests >= 2 && trace.warmSwitches >= 6 : created + trace.warmSwitches > 0
        let tabStatus: DiagnosticCheck.Status = trace.selections.isEmpty ? missing : enough ? .recorded : .incomplete
        let counts = guided ? trace.tabProgress : "\(created) created · \(trace.warmSwitches) warm switches"
        rows.append(.init("tabs", tabStatus, trace.selections.isEmpty ? "Use Live or Full and switch tabs to record" : counts))
        let powerStatus: DiagnosticCheck.Status = hasMismatch ? .attention : (power.checkedSamples > 0 ? .recorded : missing)
        rows.append(.init("power", powerStatus, hasMismatch ? "Power mode or saver mismatch" :
            "\(power.checkedSamples) settled checks · \(power.sourceChanges) source changes"))
        if guided {
            let observed = power.automaticStates
            let complete = Set(observed).isSuperset(of: ["pluggedIn", "battery", "ultra"]) && power.sourceChanges >= 2
            let modes = observed.compactMap { PowerMode(rawValue: $0)?.title }.joined(separator: ", ")
            let detail = observed.isEmpty ? "No settled Automatic readings" : "Automatic · " + modes
            rows.append(.init("transitions", hasMismatch ? .attention : complete ? .recorded : .incomplete, detail))
        }
        if let estimate = power.battery {
            rows.append(.init("battery", .recorded, String(format: "%.2f W average for the whole Mac", estimate.averageWatts)))
        } else {
            rows.append(.init("battery", missing, power.batteryUnavailableReason ?? "No estimate"))
        }
        checks = rows
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Only after the system save panel has confirmed the destination.
    /// Replace the directory entry atomically, preserving owner-only access.
    func saveCopy(to target: URL) throws {
        let temporary = try saveNew(in: target.deletingLastPathComponent())
        guard rename(temporary.path, target.path) == 0 else {
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// No overwrites or following a pre-existing symlink. Do not retain a
    /// partial report on write failure. Save As uses the native overwrite UI.
    func saveNew(in directory: URL, id: UUID = UUID()) throws -> URL {
        let data = try encoded()
        let file = directory.appendingPathComponent("Kestrel-Diagnostics-\(id.uuidString).json")
        let fd = open(file.path, O_CREAT | O_WRONLY | O_EXCL | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        return file
    }
}
#endif
