#if canImport(CefSwiftUI)
import XCTest
@testable import KestrelWebKit

final class DiagnosticReportTests: XCTestCase {
    @MainActor
    func testPartialReportIsBoundedAndCannotReplaceAnExistingFile() throws {
        var display = DiagnosticDisplay(screen: nil, browserFullScreen: true)
        display.summarise([0, .infinity, .nan, -2, 4, 12, 16, 20, 56])
        XCTAssertEqual(display.intervalCount, 5)
        XCTAssertEqual(display.medianMS, 16)
        XCTAssertEqual(display.p95MS, 56)
        XCTAssertEqual(display.worstMS, 56)
        let report = DiagnosticReport(mode: .quick, outcome: .stopped, duration: 1.5, display: display,
                                      samples: [], trace: .init(), browser: .init())
        XCTAssertTrue(report.checks.contains { $0.id == "browser" && $0.status == .incomplete })
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: directory) }
        let id = UUID()
        let file = try report.saveNew(in: directory, id: id)
        XCTAssertEqual(file.lastPathComponent, "Kestrel-Diagnostics-\(id.uuidString).json")
        let bytes = try Data(contentsOf: file)
        XCTAssertEqual(bytes, try report.encoded())
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains(directory.path))
        let attributes = try fm.attributesOfItem(atPath: file.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertThrowsError(try report.saveNew(in: directory, id: id))
        XCTAssertEqual(bytes, try Data(contentsOf: file))
        let link = directory.appendingPathComponent("Kestrel-Diagnostics-\(UUID().uuidString).json")
        try fm.createSymbolicLink(at: link, withDestinationURL: file)
        let linkedID = try XCTUnwrap(UUID(uuidString: String(link.deletingPathExtension().lastPathComponent.suffix(36))))
        XCTAssertThrowsError(try report.saveNew(in: directory, id: linkedID))
        XCTAssertEqual(bytes, try Data(contentsOf: file))
        try report.saveCopy(to: link)
        XCTAssertEqual(try Data(contentsOf: link), bytes)
        let copy = try fm.attributesOfItem(atPath: link.path)
        XCTAssertEqual(copy[.type] as? FileAttributeType, .typeRegular)
        XCTAssertEqual((copy[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let folder = directory.appendingPathComponent("existing")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        XCTAssertThrowsError(try report.saveCopy(to: folder))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: directory.path).count, 3)
    }

    @MainActor
    func testGuidedLoadsRequireRequestAndReuseEvidence() {
        let display = DiagnosticDisplay(screen: nil, browserFullScreen: false)
        var trace = DiagnosticTraceReport()
        func status() -> DiagnosticCheck.Status? {
            DiagnosticReport(mode: .full, outcome: .completed, duration: 1920,
                             display: display, samples: [], trace: trace, browser: .init())
                .checks.first { $0.id == "tabs" }?.status
        }
        trace.selections = Array(repeating: .init(kind: .cold, offsetMS: 100, createEndMS: 2), count: 2)
        trace.selections += Array(repeating: .init(kind: .warm, offsetMS: 800, reuseMS: 3), count: 6)
        XCTAssertEqual(status(), .incomplete)
        trace.selections[0].requestMS = 12
        trace.selections[1].requestMS = 12
        XCTAssertEqual(status(), .recorded)
        trace.selections[2].reuseMS = nil
        XCTAssertEqual(status(), .incomplete)
    }

    @MainActor
    func testLocalProbeSnapshotUsesOnlyTypedBoundedValues() throws {
        let state = try XCTUnwrap(DiagnosticBrowser.Snapshot.parse(
            #"kd:{"ready":true,"rtc":"timedOut","fps":112.5,"webM":true,"mp4":false,"sequence":2}"#))
        XCTAssertEqual(state.sequence, 2)
        XCTAssertEqual(state.rtc, .timedOut)
        XCTAssertEqual(state.webM, true)
        XCTAssertEqual(state.mp4, false)
        XCTAssertEqual(state.fps, 112.5)
        for value in [#"{"ready":true}"#, #"kd:{"ready":false}"#, #"kd:{"ready":true,"rtc":"arbitrary"}"#,
                      #"kd:{"ready":true,"fps":"59"}"#, #"kd:{"ready":true}"# + String(repeating: " ", count: 256)] {
            XCTAssertNil(DiagnosticBrowser.Snapshot.parse(value))
        }
    }

    @MainActor
    func testReportOnlyContainsApprovedTopLevelFieldsAndNoSyntheticTabTrace() throws {
        let display = DiagnosticDisplay(screen: nil, browserFullScreen: false)
        let browser = DiagnosticBrowser.Results(creationMS: [90, 105], probeReadyMS: [220, 221], switchMS: [12,13,12,18,11,13],
                                                attemptedSwitches: 6, pageFPS: 60, rtc: .timedOut)
        let report = DiagnosticReport(mode: .full, outcome: .completed, duration: 1920,
                                      display: display, samples: [], trace: .init(), browser: browser)
        XCTAssertEqual(report.batteryStartSeconds, 120)
        XCTAssertEqual(DiagnosticMode.full.seconds - Int(report.batteryStartSeconds), 1800)
        let states = Dictionary(uniqueKeysWithValues: report.checks.map { ($0.id, $0.status) })
        XCTAssertEqual(states["tabs"], .unavailable)
        XCTAssertEqual(states["browser"], .recorded)
        XCTAssertEqual(states["webRTC"], .attention)
        XCTAssertEqual(states["transitions"], .incomplete)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: report.encoded()) as? [String: Any])
        let allowed: Set<String> = ["schemaVersion", "appVersion", "macOS", "revision", "chromium", "memoryGiB",
                                    "logicalCores", "mode", "outcome", "durationSeconds", "powerSamples", "powerSummary",
                                    "trace", "display", "browser", "checks", "batteryStartSeconds"]
        XCTAssertTrue(Set(payload.keys).isSubset(of: allowed))
    }
}
#endif
