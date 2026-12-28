#if canImport(CefSwiftUI)
import AppKit
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class MacDiagnostics: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = MacDiagnostics()
    @Published var mode = DiagnosticMode.quick
    @Published private(set) var elapsed = 0
    @Published private(set) var browser: DiagnosticBrowser?
    @Published private(set) var motionStep = 0
    @Published private(set) var running = false
    @Published private(set) var report: DiagnosticReport?
    @Published private(set) var file: URL?
    @Published private(set) var saveFailed = false
    private var window: NSWindow?
    private weak var source: NSWindow?
    private var runTask: Task<Void, Never>?
    private var started: ContinuousClock.Instant?
    private var samples: [DiagnosticPower] = []
    var observedPower: String {
        guard let latest = samples.last else { return "Waiting for a power reading" }
        let source = latest.onBattery.map { $0 ? "Battery" : "External power" } ?? "Unknown source"
        let system = latest.lowPower ? "Low Power Mode on" : "Low Power Mode off"
        let active = PowerMode(rawValue: latest.effectiveMode)?.title ?? "Unknown"
        return "\(source) · \(system) · Kestrel \(active)"
    }

    var instructions: String {
        guard mode == .full else { return mode.guide }
        switch elapsed {
        case ..<45: return "Unplug the charger. Open two restored tabs you haven’t visited since launch. Switch between loaded tabs six times."
        case ..<65: return "Turn on Low Power Mode in macOS Battery settings. Try opening and closing the tab sidebar."
        case ..<85: return "Turn Low Power Mode back off. Toggle the Assistant sidebar and finish switching between loaded tabs."
        case ..<105: return "Reconnect the charger and leave it connected until the next prompt. Check the live power reading below."
        case ..<120: return "Unplug the charger again. Leave it disconnected for the rest of this run."
        default: return "Battery measurement is running. Use Kestrel normally and keep the Mac awake, unplugged and at a steady brightness."
        }
    }

    var nextPrompt: Int? {
        guard mode == .full else { return nil }
        return [25, 45, 65, 85, 105, 120].first { $0 > elapsed }.map { $0 - elapsed }
    }
    private var browserResults = DiagnosticBrowser.Results()
    private var display: DiagnosticDisplay?
    private var displayLink: CADisplayLink?
    private var lastFrame: CFTimeInterval?
    private var gaps: [Double] = []

    func show(from source: NSWindow?) {
        guard !BrowserWindowFocus.hasPrivateWindow else { return }
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        self.source = source
        let host = NSHostingController(rootView: MacDiagnosticsView(model: self))
        let panel = NSWindow(contentViewController: host)
        panel.title = "Mac Diagnostics"
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        panel.tabbingMode = .disallowed
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.setContentSize(NSSize(width: 610, height: 540))
        panel.contentMinSize = NSSize(width: 550, height: 498)
        panel.center()
        if let screen = source?.screen {
            let frame = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2))
        }
        panel.delegate = self
        window = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        discard()
        window = nil
        source = nil
    }

    func windowDidChangeScreen(_ notification: Notification) {
        if running { display?.screenChanged = true }
    }

    func cancelForPrivacy() {
        guard let window else { return }
        discard()
        window.attachedSheet.map { window.endSheet($0, returnCode: .cancel) }
        window.close()
    }

    func run() {
        guard !running, let window, !BrowserWindowFocus.hasPrivateWindow else { return }
        discard()
        display = DiagnosticDisplay(screen: window.screen, browserFullScreen: source?.styleMask.contains(.fullScreen) == true)
        running = true
        started = .now
        samples = [.capture(elapsed: 0)]
        DiagnosticTrace.shared.start()
        let link = window.displayLink(target: self, selector: #selector(frame(_:)))
        displayLink = link
        link.add(to: .main, forMode: .common)
        let probe = DiagnosticBrowser()
        browser = probe
        probe.begin()
        runTask = Task { @MainActor [weak self] in
            while !Task.isCancelled, let self, self.running {
                self.advance()
                // No animation or high-frequency polling during the passive portion.
                let delay = self.browser == nil ? 1_000 : 100
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
            }
        }
    }

    /// ContinuousClock includes time asleep, so a suspended Mac creates a
    /// sampling gap and cannot produce a falsely precise battery estimate.
    private var seconds: Double {
        guard let started else { return 0 }
        let parts = started.duration(to: .now).components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard running, link === displayLink, gaps.count < 4096 else { return }
        let now = CACurrentMediaTime()
        if let lastFrame { gaps.append(((now - lastFrame) * 100_000).rounded() / 100) }
        lastFrame = now
    }

    private func advance() {
        if BrowserWindowFocus.hasPrivateWindow { cancelForPrivacy(); return }
        let time = seconds
        if time >= Double(mode.seconds) { finish(.completed); return }
        if elapsed != Int(time) { elapsed = Int(time) }
        let previous = samples.last?.elapsed ?? 0
        if time - previous >= 5 || (previous < mode.batteryStart && time >= mode.batteryStart) {
            samples.append(.capture(elapsed: time))
        }
        guard let browser else { return }
        if time >= 25 { endQuickChecks(); return }
        let reduced = display?.reduceMotion == true
        browser.advance(elapsed: time, reduceMotion: reduced)
        // Ten complete open/close cycles on each edge of the test surface.
        // Never change a real tab, assistant, preference or workspace.
        if !reduced, time >= 4 {
            let step = min(40, Int((time - 4) / 0.46) + 1)
            if step != motionStep { motionStep = step }
        }
    }

    private func endQuickChecks() {
        displayLink?.invalidate()
        displayLink = nil
        lastFrame = nil
        if let browser {
            browserResults = browser.results
            browser.end()
            self.browser = nil
        }
    }

    func finish(_ outcome: DiagnosticReport.Outcome) {
        guard running, var display else { return }
        guard !BrowserWindowFocus.hasPrivateWindow else { cancelForPrivacy(); return }
        runTask?.cancel()
        runTask = nil
        let duration = seconds
        if duration > (samples.last?.elapsed ?? 0) { samples.append(.capture(elapsed: duration)) }
        DiagnosticTrace.shared.stop()
        endQuickChecks()
        display.summarise(gaps)
        let result = DiagnosticReport(mode: mode, outcome: outcome, duration: duration, display: display,
                                      samples: samples, trace: DiagnosticTrace.shared.snapshot(), browser: browserResults)
        running = false
        started = nil
        report = result
        DiagnosticTrace.shared.reset()
        do {
            let downloads = try FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: false)
            file = try result.saveNew(in: downloads)
        } catch {
            saveFailed = true
        }
    }

    func discard() {
        runTask?.cancel()
        runTask = nil
        running = false
        endQuickChecks()
        DiagnosticTrace.shared.reset()
        samples = []
        browserResults = .init()
        gaps = []
        display = nil
        motionStep = 0
        elapsed = 0
        started = nil
        report = nil
        saveFailed = false
        file = nil
    }

    func saveAs() {
        guard let report, let window, !BrowserWindowFocus.hasPrivateWindow else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Kestrel-Diagnostics.json"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let target = panel.url, let self, self.report != nil,
                  !BrowserWindowFocus.hasPrivateWindow else { return }
            do {
                try report.saveCopy(to: target)
                self.file = target
                self.saveFailed = false
            } catch { self.saveFailed = true }
        }
    }
}
#endif
