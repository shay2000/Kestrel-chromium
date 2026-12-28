import XCTest
@testable import KestrelWebKit

final class DiagnosticTraceTests: XCTestCase {
    @MainActor
    func testRelativeSelectionTimingsAndSessionBoundary() throws {
        var now = 12345.0
        let trace = DiagnosticTrace(now: { now })
        XCTAssertNil(trace.select(warm: false))
        trace.start()
        let cold = try XCTUnwrap(trace.select(warm: false))
        now += 0.005
        trace.mark(.createStart, for: cold)
        now += 0.040
        trace.mark(.createEnd, for: cold)
        trace.mark(.ready, for: cold) // A spurious idle callback is not a load.
        XCTAssertNil(trace.snapshot().selections.first?.readyMS)
        now += 0.004
        trace.mark(.request, for: cold)
        now += 0.010
        trace.mark(.request, for: cold)
        trace.mark(.loading, for: cold)
        now += 0.100
        trace.mark(.ready, for: cold)
        trace.mark(.failed, for: cold)
        let warm = try XCTUnwrap(trace.select(warm: true))
        trace.mark(.request, for: warm)
        now += 0.003
        trace.mark(.reuse, for: warm)
        let samples = trace.snapshot().selections
        XCTAssertEqual(samples.map(\.kind), [.cold, .warm])
        XCTAssertEqual(samples.map(\.offsetMS), [0, 159])
        XCTAssertEqual(samples[0].createStartMS, 5)
        XCTAssertEqual(samples[0].createEndMS, 45)
        XCTAssertEqual(samples[0].requestMS, 49)
        XCTAssertEqual(samples[0].loadingMS, 59)
        XCTAssertEqual(samples[0].readyMS, 159)
        XCTAssertNil(samples[0].failedMS)
        XCTAssertEqual(samples[1].reuseMS, 3)
        XCTAssertNil(samples[1].requestMS)
        let data = try JSONEncoder().encode(trace.snapshot())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["selections", "panels", "dropped"])
        let rows = try XCTUnwrap(object["selections"] as? [[String: Any]])
        XCTAssertEqual(Set(rows[0].keys), ["kind", "offsetMS", "createStartMS", "createEndMS", "requestMS", "loadingMS", "readyMS"])
        XCTAssertEqual(Set(rows[1].keys), ["kind", "offsetMS", "reuseMS"])

        trace.stop()
        XCTAssertNil(trace.select(warm: true))
        XCTAssertEqual(trace.snapshot().selections.count, 2)
        trace.start()
        let fresh = try XCTUnwrap(trace.select(warm: false))
        trace.mark(.request, for: cold)
        XCTAssertNil(trace.snapshot().selections.first?.requestMS)
        trace.mark(.request, for: fresh)
        trace.mark(.failed, for: fresh)
        trace.mark(.ready, for: fresh)
        XCTAssertNil(trace.snapshot().selections.first?.readyMS)
        XCTAssertNotNil(trace.snapshot().selections.first?.failedMS)
    }

    @MainActor
    func testPanelIntervalsExcludeIdleTimeAndRespectLimits() throws {
        var now = 0.0
        let trace = DiagnosticTrace(now: { now })
        XCTAssertNil(trace.beginPanel(.tabs, opening: true))
        trace.start()
        let token = try XCTUnwrap(trace.beginPanel(.tabs, opening: true))
        for time in [0.01, 0.02, 0.08] {
            now = time
            trace.tick(token, completed: time == 0.08)
        }
        now = 1
        trace.tick(token, completed: false)
        let panel = try XCTUnwrap(trace.snapshot().panels.first)
        XCTAssertEqual(panel.ticks, 3)
        XCTAssertEqual(panel.durationMS, 80)
        XCTAssertEqual(panel.intervalsMS, [10, 60])
        XCTAssertEqual(panel.maxGapMS, 60)
        XCTAssertTrue(panel.completed)

        let next = try XCTUnwrap(trace.beginPanel(.assistant, opening: false))
        for _ in 0..<(DiagnosticTrace.limit + 2) {
            now += 0.01
            trace.tick(next, completed: false)
            _ = trace.select(warm: true)
            _ = trace.beginPanel(.tabs, opening: true)
        }
        trace.stop()
        trace.tick(next, completed: true)
        let report = trace.snapshot()
        XCTAssertEqual(report.panels.count, DiagnosticTrace.limit)
        XCTAssertEqual(report.selections.count, DiagnosticTrace.limit)
        XCTAssertEqual(report.panels[1].intervalsMS.count, DiagnosticTrace.limit)
        XCTAssertFalse(report.panels[1].completed)
        XCTAssertEqual(report.dropped, 7)
        XCTAssertFalse(report.message.isEmpty)
        trace.reset()
        XCTAssertTrue(trace.snapshot().panels.isEmpty)
        XCTAssertTrue(trace.snapshot().selections.isEmpty)
        XCTAssertFalse(trace.isRecording)
        XCTAssertEqual(trace.snapshot().dropped, 0)
    }
}
