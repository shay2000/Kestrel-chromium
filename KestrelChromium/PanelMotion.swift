import Foundation

/// Sample the transition at presentation time. Late callbacks skip stale
/// positions and reversals start at the last rendered width.
struct PanelMotion {
    let start: CGFloat
    let end: CGFloat

    func position(after elapsed: TimeInterval) -> CGFloat {
        let duration = 0.18 * Double(abs(end - start))
        guard duration > 0, elapsed < duration else { return end }
        let t = CGFloat(max(0, elapsed) / duration)
        return start + (end - start) * t * (2 - t)
    }
}

#if canImport(AppKit) && canImport(SwiftUI)
import AppKit
import QuartzCore
import SwiftUI

/// NSWindow keeps the link tied to the correct display even when the
/// collapsed panel has zero width. No running link while the panel is idle.
struct PanelFrameClock: NSViewRepresentable {
    let target: CGFloat
    let kind: DiagnosticTraceReport.Panel.Kind
    @Binding var progress: CGFloat

    func makeNSView(context: Context) -> ClockView { ClockView() }

    func updateNSView(_ view: ClockView, context: Context) {
        view.kind = kind
        view.configure(target: target, progress: $progress)
    }

    static func dismantleNSView(_ view: ClockView, coordinator: ()) {
        view.stop()
    }

    final class ClockView: NSView {
        var kind: DiagnosticTraceReport.Panel.Kind = .tabs
        private var trace: DiagnosticTrace.Token?
        private var link: CADisplayLink?
        private var progress: Binding<CGFloat>?
        private var motion = PanelMotion(start: 0, end: 0)
        private var began: CFTimeInterval?
        private let auditing = CommandLine.arguments.contains("--kestrel-motion-audit")
        private var deliveries: [(time: CFTimeInterval, period: CFTimeInterval)] = []

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            if let progress { configure(target: motion.end, progress: progress) }
        }

        func configure(target: CGFloat, progress: Binding<CGFloat>) {
            self.progress = progress
            if link != nil, target == motion.end { return }
            stop()
            motion = PanelMotion(start: progress.wrappedValue, end: target)
            guard let window, motion.start != target else { return }
            let clock = window.displayLink(target: self, selector: #selector(tick(_:)))
            requestRefreshRate(clock)
            trace = DiagnosticTrace.shared.beginPanel(kind, opening: target > motion.start)
            self.link = clock
            clock.add(to: .main, forMode: .common)
        }

        private func requestRefreshRate(_ clock: CADisplayLink) {
            guard let hz = window?.screen?.maximumFramesPerSecond, hz > 0 else { return }
            let peak = Float(KestrelPower.shared.effective.panelRate(hz))
            let floor = min(30, peak)
            if clock.preferredFrameRateRange.maximum != peak || clock.preferredFrameRateRange.minimum != floor {
                clock.preferredFrameRateRange = CAFrameRateRange(minimum: floor,
                    maximum: peak, preferred: peak)
            }
        }

        @objc private func tick(_ clock: CADisplayLink) {
            guard clock === link, let progress else { return }
            requestRefreshRate(clock)
            if auditing { deliveries.append((CACurrentMediaTime(), clock.targetTimestamp - clock.timestamp)) }
            let start = began ?? clock.timestamp
            began = start
            let value = motion.position(after: clock.targetTimestamp - start)
            if let trace { DiagnosticTrace.shared.tick(trace, completed: value == motion.end) }
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { progress.wrappedValue = value }
            if value == motion.end { stop() }
        }

        func stop() {
            trace = nil
            link?.invalidate()
            link = nil
            began = nil
            if auditing && !deliveries.isEmpty {
                let gaps = zip(deliveries, deliveries.dropFirst()).map { earlier, later in
                    ((later.time - earlier.time) * 100_000).rounded() / 100
                }
                let periods = deliveries.dropLast().map { ($0.period * 100_000).rounded() / 100 }
                let line = "KESTREL_PANEL target=\(motion.end) ticks=\(deliveries.count) gaps_ms=\(gaps) periods_ms=\(periods)\n"
                deliveries.removeAll(keepingCapacity: true)
                try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
            }
        }
    }
}
#endif
