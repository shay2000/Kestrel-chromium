#if canImport(AppKit) && canImport(CefKit)
import AppKit
import QuartzCore

/// A short-lived display hint. Chromium still owns page frames, scrolling
/// and inertia. Never synthesize input or change Chromium settings per wheel tick.
@MainActor
final class ScrollRefresh: NSObject {
    static let shared = ScrollRefresh()
    private var monitor: Any?
    private weak var owner: NSWindow?
    private var link: CADisplayLink?
    private var previous: TimeInterval = 0
    private var until: TimeInterval = 0
    private var mode = PowerMode.automatic

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.observe(event)
            return event
        }
    }

    private func observe(_ event: NSEvent) {
        guard let window = BrowserWindowFocus.keyboardOwner,
              let source = event.window, source === window || source.parent === window,
              let peak = window.screen?.maximumFramesPerSecond, peak > 60 else { return }
        if owner !== window {
            stop()
            owner = window
            previous = 0
        }
        let elapsed = event.timestamp - previous
        previous = event.timestamp
        let interval = elapsed > 0 && elapsed < 0.1 ? elapsed : 1.0 / 60
        let delta = max(abs(event.scrollingDeltaX), abs(event.scrollingDeltaY))
        let speed = Double(delta) * (event.hasPreciseScrollingDeltas ? 1 : 10) / interval
        let power = KestrelPower.shared.effective
        let hold = power.scrollBoostDuration(maximum: peak, pointsPerSecond: speed)
        guard hold > 0 else { return }
        until = CACurrentMediaTime() + hold
        mode = power
        guard link == nil else { return }
        let clock = window.displayLink(target: self, selector: #selector(tick(_:)))
        clock.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: Float(peak), preferred: Float(peak))
        link = clock
        clock.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ clock: CADisplayLink) {
        guard clock === link else { return }
        guard CACurrentMediaTime() < until, mode == KestrelPower.shared.effective,
              let owner, owner.isVisible, NSApp.isActive,
              owner.screen?.maximumFramesPerSecond == Int(clock.preferredFrameRateRange.maximum)
        else { stop(); return }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }
}
#endif
