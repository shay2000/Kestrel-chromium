import Foundation

/// The wire format contains only relative millisecond timings, counts and
/// fixed categories. No page, tab, profile, clock or window identifiers.
struct DiagnosticTraceReport: Codable {
    struct Selection: Codable {
        enum Kind: String, Codable { case cold, warm }
        let kind: Kind
        let offsetMS: Double
        var createStartMS: Double?
        var createEndMS: Double?
        var requestMS: Double?
        var loadingMS: Double?
        var readyMS: Double?
        var failedMS: Double?
        var reuseMS: Double?
    }

    struct Panel: Codable {
        enum Kind: String, Codable { case tabs, assistant, sampleLeft, sampleRight }
        let kind: Kind
        let offsetMS: Double
        let opening: Bool
        var ticks = 0
        var durationMS = 0.0
        var maxGapMS = 0.0
        var intervalsMS: [Double] = []
        var completed = false
    }

    var selections: [Selection] = []
    var panels: [Panel] = []
    var dropped = 0

    var coldRequests: Int {
        selections.filter { $0.kind == .cold && $0.createEndMS != nil && $0.requestMS != nil }.count
    }
    var warmSwitches: Int {
        selections.filter { $0.kind == .warm && $0.reuseMS != nil }.count
    }
    var tabProgress: String {
        "\(coldRequests) of 2 first requests · \(warmSwitches) of 6 warm switches"
    }

    var message: String {
        let cold = selections.filter { $0.kind == .cold }
        let warm = selections.count - cold.count
        let frames = panels.reduce(0) { $0 + $1.ticks }
        let gap = panels.map(\.maxGapMS).max() ?? 0
        var lines = [
            "Tab selections   \(cold.count) cold, \(warm) warm",
            "Panel motion   \(panels.count) transitions, \(frames) callbacks, longest gap \(gap) ms"
        ]
        if let sample = cold.last {
            func time(_ value: Double?) -> String { value.map { "\($0) ms" } ?? "—" }
            lines.append("Latest cold selection   Created \(time(sample.createEndMS)), request \(time(sample.requestMS)), ready \(time(sample.readyMS))")
        }
        if dropped > 0 { lines.append("Sample limit reached. Omitted \(dropped) samples.") }
        return lines.joined(separator: "\n")
    }
}

/// Only ordinary TabStore and SlidingChrome instances issue samples. Tokens
/// are local to their source and invalidate on stop, restart or reselection.
@MainActor
final class DiagnosticTrace {
    static let shared = DiagnosticTrace()
    static let limit = 64
    private(set) var isRecording = false
    private var origin: TimeInterval = 0
    private var generation: UInt64 = 0
    private var report = DiagnosticTraceReport()
    private let now: () -> TimeInterval

    struct Token: Equatable {
        fileprivate let generation: UInt64
        fileprivate let index: Int
        fileprivate let start: TimeInterval
    }

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.now = now
    }

    func reset() {
        generation &+= 1
        report = DiagnosticTraceReport()
        isRecording = false
    }

    func start() {
        reset()
        origin = now()
        isRecording = true
    }

    func stop() { isRecording = false }
    func snapshot() -> DiagnosticTraceReport { report }

    private var enabled: Bool {
        guard isRecording else { return false }
        #if canImport(AppKit)
        return !BrowserWindowFocus.privateWindowActive
        #else
        return true
        #endif
    }

    private func begin(_ index: Int) -> Token? {
        guard enabled else { return nil }
        guard index < Self.limit else { report.dropped += 1; return nil }
        return Token(generation: generation, index: index, start: now())
    }

    private func elapsed(_ token: Token) -> Double {
        (max(0, now() - token.start) * 100_000).rounded() / 100
    }

    private func offset(_ token: Token) -> Double {
        (max(0, token.start - origin) * 100_000).rounded() / 100
    }

    func select(warm: Bool) -> Token? {
        guard let token = begin(report.selections.count) else { return nil }
        report.selections.append(.init(kind: warm ? .warm : .cold, offsetMS: offset(token)))
        return token
    }

    enum Stage { case createStart, createEnd, request, loading, ready, failed, reuse }

    func mark(_ stage: Stage, for token: Token) {
        guard enabled, generation == token.generation, report.selections.indices.contains(token.index) else { return }
        var sample = report.selections[token.index]
        guard sample.readyMS == nil, sample.failedMS == nil, sample.reuseMS == nil else { return }
        if sample.kind == .warm {
            guard stage == .reuse else { return }
            sample.reuseMS = elapsed(token)
        } else {
            let time = elapsed(token)
            switch stage {
            case .createStart: sample.createStartMS = sample.createStartMS ?? time
            case .createEnd: sample.createEndMS = sample.createEndMS ?? time
            case .request: sample.requestMS = sample.requestMS ?? time
            case .loading: sample.loadingMS = sample.loadingMS ?? time
            case .ready, .failed:
                guard sample.loadingMS != nil || sample.requestMS != nil else { return }
                if stage == .ready { sample.readyMS = time } else { sample.failedMS = time }
            case .reuse: return
            }
        }
        report.selections[token.index] = sample
    }

    func beginPanel(_ kind: DiagnosticTraceReport.Panel.Kind, opening: Bool) -> Token? {
        guard let token = begin(report.panels.count) else { return nil }
        report.panels.append(.init(kind: kind, offsetMS: offset(token), opening: opening))
        return token
    }

    /// These are actual display-link callback gaps, not presented frames.
    func tick(_ token: Token, completed: Bool) {
        let i = token.index
        guard enabled, generation == token.generation, report.panels.indices.contains(i),
              !report.panels[i].completed else { return }
        let time = elapsed(token)
        if report.panels[i].ticks > 0 {
            let gap = ((time - report.panels[i].durationMS) * 100).rounded() / 100
            if report.panels[i].intervalsMS.count < Self.limit {
                report.panels[i].intervalsMS.append(gap)
            } else { report.dropped += 1 }
            report.panels[i].maxGapMS = max(report.panels[i].maxGapMS, gap)
        }
        report.panels[i].ticks += 1
        report.panels[i].durationMS = time
        report.panels[i].completed = completed
    }
}
