#if canImport(CefKit)
import CefKit
import XCTest
@testable import KestrelWebKit

final class DownloadShelfTests: XCTestCase {
    @MainActor
    func testInterruptionAndDeletedFile() throws {
        let shelf = DownloadShelf()
        let tab = UUID()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var transfer = CefDownload(id: 1, url: nil, receivedBytes: 10, totalBytes: 100,
                                   isComplete: false, isCanceled: false, fullPath: file)
        shelf.update(transfer, tab: tab)
        XCTAssertTrue(try XCTUnwrap(shelf.entries.first).status.hasSuffix("10%"))
        transfer.isInterrupted = true
        shelf.update(transfer, tab: tab)
        XCTAssertEqual(shelf.entries.first?.action, "Retry")
        XCTAssertEqual(shelf.protectedTabs, [tab])
        transfer.isCanceled = true
        shelf.update(transfer, tab: tab)
        XCTAssertFalse(try XCTUnwrap(shelf.entries.first).canRestart)
        shelf.update(transfer, tab: tab, direct: true)
        XCTAssertTrue(try XCTUnwrap(shelf.entries.first).canRestart)
        shelf.removeInterrupted(transfer.id)
        XCTAssertTrue(shelf.entries.isEmpty)
        transfer.isCanceled = false
        transfer.isInterrupted = false
        transfer.isComplete = true
        try Data().write(to: file)
        shelf.update(transfer, tab: tab)
        XCTAssertEqual(shelf.entries.first?.file, file)
        try FileManager.default.removeItem(at: file)
        XCTAssertNil(shelf.entries.first?.file)
        XCTAssertEqual(shelf.entries.first?.status, "File unavailable")
        XCTAssertTrue(shelf.protectedTabs.isEmpty)
    }

    @MainActor
    func testPauseCompletionAndBoundedHistory() {
        let shelf = DownloadShelf()
        let first = UUID(), second = UUID()
        func transfer(_ id: UInt32, complete: Bool = false) -> CefDownload {
            CefDownload(id: id, url: nil, receivedBytes: 10, totalBytes: 0,
                        isComplete: complete, isCanceled: false, fullPath: nil)
        }
        shelf.update(transfer(1), tab: first)
        var paused = transfer(1)
        paused.isPaused = true
        shelf.update(paused, tab: first)
        XCTAssertEqual(shelf.entries.first?.status, "Paused")
        XCTAssertEqual(shelf.entries.count, 1)
        shelf.update(transfer(2), tab: second)
        XCTAssertEqual(shelf.protectedTabs, [first, second])
        for i in 2...31 { shelf.update(transfer(UInt32(i), complete: true), tab: second) }
        XCTAssertEqual(shelf.protectedTabs, [first])
        XCTAssertEqual(shelf.entries.count, 21)
        XCTAssertEqual(shelf.entries.first?.status, "File unavailable")
        shelf.clearFinished()
        XCTAssertEqual(shelf.entries.count, 1)
        shelf.detach(first)
        XCTAssertTrue(shelf.entries.isEmpty)
    }
}
#endif
