import Foundation

/// A page can reload at the same URL or briefly regain focus while the
/// renderer answers an asynchronous safety probe.
struct TabSleepSnapshot: Equatable {
    let document: UUID
    let lastUsed: Date?
    let automaticDelay: Int?

    func isCurrent(document: UUID?, lastUsed: Date?, delay: Int) -> Bool {
        guard document == self.document, lastUsed == self.lastUsed else { return false }
        guard let automaticDelay else { return true }
        return automaticDelay > 0 && automaticDelay == delay
    }
}

enum PowerMode: String, CaseIterable, Identifiable {
    case automatic, pluggedIn, battery, ultra
    var id: Self { self }
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .pluggedIn: "Plugged In"
        case .battery: "Battery"
        case .ultra: "Ultra Low Power"
        }
    }

    func resolved(onBattery: Bool, lowPower: Bool) -> Self {
        guard self == .automatic else { return self }
        return onBattery ? (lowPower ? .ultra : .battery) : .pluggedIn
    }

    static let followMode = -2
    func sleepDelay(_ preference: Int) -> Int {
        guard preference == Self.followMode else { return max(0, preference) }
        return self == .ultra ? 2 : self == .battery ? 10 : 0
    }

    func panelRate(_ maximum: Int) -> Int {
        self == .ultra ? min(maximum, 30) : maximum
    }

    // Let the system pace gentle motion. Request peak only during brisk
    // scrolling, with a short hold to bridge gaps between wheel events.
    func scrollBoostDuration(maximum: Int, pointsPerSecond: Double) -> TimeInterval {
        guard maximum > 60, self != .ultra else { return 0 }
        let saving = self == .battery
        guard pointsPerSecond >= (saving ? 600 : 300) else { return 0 }
        return saving ? 0.08 : 0.14
    }

    var extensionSeconds: Int { self == .ultra ? 10 : self == .battery ? 5 : 2 }
    var suggestionDelay: UInt64 { self == .ultra ? 400_000_000 : self == .battery ? 220_000_000 : 120_000_000 }
    func mediaSeconds(active: Bool) -> Int {
        active ? 2 : (self == .ultra ? 6 : self == .battery ? 4 : 2)
    }
}

#if canImport(CefKit) && canImport(AppKit)
import AppKit
import CefKit
import IOKit.ps
import SwiftUI

/// One source monitor per browser process. All windows share the profile.
@MainActor
final class KestrelPower: ObservableObject {
    static let shared = KestrelPower()
    private let defaults = BrowserProfile.defaults
    private let selectionKey = "kestrel.power.mode"
    private let restoreKey = "kestrel.power.previousChromiumSaver"
    private var source: CFRunLoopSource?
    private var observer: NSObjectProtocol?
    @Published private(set) var effective: PowerMode = .pluggedIn
    @Published private(set) var saverApplied = false
    @Published var selection: PowerMode = .automatic {
        didSet {
            defaults.set(selection.rawValue, forKey: selectionKey)
            refresh()
        }
    }

    private init() {
        selection = PowerMode(rawValue: defaults.string(forKey: selectionKey) ?? "") ?? .automatic
        if let monitor = IOPSNotificationCreateRunLoopSource({ _ in
            Task { @MainActor in KestrelPower.shared.refresh() }
        }, nil)?.takeRetainedValue() {
            source = monitor
            CFRunLoopAddSource(CFRunLoopGetMain(), monitor, .commonModes)
        }
        observer = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange,
                                                           object: nil, queue: .main) { _ in
            Task { @MainActor in KestrelPower.shared.refresh() }
        }
        refresh()
    }

    func refresh() {
        let source = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
        let kind = IOPSGetProvidingPowerSourceType(source)?.takeUnretainedValue() as String?
        let mode = selection.resolved(onBattery: kind == kIOPSBatteryPowerValue,
                                      lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        if effective != mode { effective = mode }
        let applied = applySaver(mode == .ultra)
        if saverApplied != applied { saverApplied = applied }
        if CommandLine.arguments.contains("--kestrel-desktop-audit") {
            let line = "KESTREL_POWER choice=\(selection.rawValue) effective=\(mode.rawValue) saver=\(applied)\n"
            try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
        }
    }

    private func applySaver(_ enabled: Bool) -> Bool {
        // Restore only a value we set, including after a restart. Do not
        // overwrite an external preference change or bypass managed policy.
        guard enabled || defaults.object(forKey: restoreKey) != nil,
              let current = CefRuntime.shared.batterySaverState() else { return false }
        if enabled {
            if current == 3 { return true }
            guard (0...2).contains(current) else { return false }
            defaults.set(Int(current), forKey: restoreKey)
            return CefRuntime.shared.batterySaverState(setting: 3) == 3
        }
        if current == 3, let previous = defaults.object(forKey: restoreKey) as? Int,
           (0...2).contains(previous),
           CefRuntime.shared.batterySaverState(setting: Int32(previous)) != Int32(previous) { return true }
        defaults.removeObject(forKey: restoreKey)
        return false
    }
}

struct PowerModeMenu: View {
    @ObservedObject private var power = KestrelPower.shared
    var body: some View {
        Menu("Power Mode") {
            ForEach(PowerMode.allCases) { choice in
                Button { power.selection = choice } label: {
                    if choice == power.selection { Label(choice.title, systemImage: "checkmark") }
                    else { Text(choice.title) }
                }
            }
        }
    }
}
#endif
