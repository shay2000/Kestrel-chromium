#if canImport(CefSwiftUI)
import AppKit
import CefSwiftUI
import SwiftUI

struct MacDiagnosticsView: View {
    @ObservedObject var model: MacDiagnostics

    private var heading: String {
        if model.running { return model.browser == nil ? "Recording this Mac" : "Testing local pages" }
        if let report = model.report {
            if model.saveFailed { return "Choose a save location" }
            return report.outcome == .stopped ? "Partial report saved" : "Report saved"
        }
        return "Check this Mac"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg.rectangle")
                    .font(.system(size: 32, weight: .medium)).foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(heading).font(.title2.bold())
                    Text("Kestrel performance and power").foregroundStyle(.secondary)
                }
                Spacer()
                if model.running {
                    Text(Duration.seconds(max(0, model.mode.seconds - model.elapsed))
                        .formatted(.time(pattern: .minuteSecond)))
                        .font(.title2.monospacedDigit()).accessibilityLabel("Time remaining")
                }
            }
            Picker("Test duration", selection: $model.mode) {
                ForEach(DiagnosticMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented).labelsHidden().disabled(model.running)
            if let report = model.report {
                results(report)
            } else if model.running {
                running
            } else {
                overview
            }
            Divider()
            controls
        }
        .padding(24)
        .frame(minWidth: 550, maxWidth: .infinity, minHeight: 498, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(model.mode.guide).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 14) {
                Label("Display refresh, panel movement and tab switching", systemImage: "display")
                Label("Chromium, media support and local WebRTC", systemImage: "rectangle.connected.to.line.below")
                Label("Power source, CPU, memory, temperature state and battery", systemImage: "battery.75percent")
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 10))
            Spacer(minLength: 0)
            Label {
                Text("Reports include system details and timings. They exclude page content, addresses, screenshots and account details. Nothing is uploaded. Opening Incognito cancels the run.")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: { Image(systemName: "lock") }
            .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var running: some View {
        VStack(alignment: .leading, spacing: 14) {
            ProgressView(value: Double(model.elapsed), total: Double(model.mode.seconds))
            if let remaining = model.nextPrompt {
                Text("Next step in \(remaining) sec").monospacedDigit().fontWeight(.medium)
            }
            if let browser = model.browser {
                DiagnosticSurface(browser: browser, step: model.motionStep)
                Text("Keep this window visible. Your tabs and power settings stay as they are.")
                    .foregroundStyle(.secondary)
            } else {
                Text(model.instructions).font(.body).fixedSize(horizontal: false, vertical: true)
                Label(model.observedPower, systemImage: "bolt.fill").foregroundStyle(.secondary)
                if model.mode == .live || model.mode == .full {
                    Label(DiagnosticTrace.shared.snapshot().tabProgress, systemImage: "square.on.square")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Label("Use Kestrel normally. Keep this window open while recording.", systemImage: "timer")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func results(_ report: DiagnosticReport) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if model.saveFailed {
                    Text("Couldn’t write the file. Choose Save As before closing this window.")
                        .foregroundStyle(.orange)
                } else if let file = model.file {
                    Text(file.lastPathComponent).font(.callout).textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }
                ForEach(report.checks) { check in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        status(check.status)
                        Text(check.id == "webRTC" ? "WebRTC" : check.id.capitalized)
                            .fontWeight(.medium).frame(width: 76, alignment: .leading)
                        Text(check.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
    }

    private func status(_ value: DiagnosticCheck.Status) -> some View {
        let symbol = value == .recorded ? "checkmark.circle.fill" :
            (value == .attention ? "exclamationmark.triangle.fill" : "minus.circle")
        let tint: Color = value == .recorded ? .green : (value == .attention ? .orange : .secondary)
        return Image(systemName: symbol).foregroundStyle(tint)
            .accessibilityLabel(value.rawValue.capitalized)
    }

    private var controls: some View {
        HStack {
            if model.running {
                Button("Cancel") { model.discard() }.keyboardShortcut(.cancelAction)
                Spacer()
                Text("Stop saves a partial report.").foregroundStyle(.secondary).font(.callout)
                Button("Stop") { model.finish(.stopped) }
            } else {
                if let file = model.file {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                }
                if model.report != nil {
                    Button("Save As…") { model.saveAs() }
                } else {
                    Text("Saves one JSON file in Downloads.").foregroundStyle(.secondary).font(.callout)
                }
                Spacer()
                Button(model.report == nil ? "Run" : "Run Again") { model.run() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
    }
}

private struct DiagnosticSurface: View {
    @ObservedObject var browser: DiagnosticBrowser
    let step: Int
    @State private var left: CGFloat = 0
    @State private var right: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            bar(progress: left, icon: "sidebar.left")
            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                ForEach(Array(browser.pages.enumerated()), id: \.element.id) { index, page in
                    CefWebView(model: page.model)
                        .onChange(of: page.model.browser?.id, initial: true) { browser.didAttach(at: index) }
                        .onChange(of: page.model.title) { _, value in browser.receive(value, from: index) }
                        .opacity(index == browser.selected ? 1 : 0)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            bar(progress: right, icon: "sidebar.right")
        }
        .background(PanelFrameClock(target: step % 4 == 1 ? 1 : 0, kind: .sampleLeft, progress: $left))
        .background(PanelFrameClock(target: step % 4 == 3 ? 1 : 0, kind: .sampleRight, progress: $right))
        .accessibilityElement(children: .ignore).accessibilityLabel("Temporary Chromium pages")
    }

    private func bar(progress: CGFloat, icon: String) -> some View {
        Image(systemName: icon).font(.title2).foregroundStyle(.secondary)
            .frame(width: 72 * progress).frame(maxHeight: .infinity)
            .background(.background).clipped()
    }
}
#endif
