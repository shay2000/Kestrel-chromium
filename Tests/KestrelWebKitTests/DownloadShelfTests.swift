#if canImport(CefKit)
import CefKit
import XCTest
@testable import KestrelWebKit

final class DownloadShelfTests: XCTestCase {
    @MainActor
    func testDestinationAvoidsExistingFilesSymlinksAndOtherWindows() throws {
        let pool = DownloadDestinations()
        let first = NSObject(), second = NSObject()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let existing = folder.appendingPathComponent("Café.txt")
        try Data([42]).write(to: existing)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Café (1).txt"),
                                                   withDestinationURL: folder.appendingPathComponent("missing"))
        XCTAssertEqual(pool.reserve("Café.txt", in: folder, owner: first, id: 1)?.lastPathComponent, "Café (2).txt")
        let alias = folder.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: folder)
        XCTAssertNil(pool.reserve("file", in: folder.appendingPathComponent("absent"), owner: second, id: 1))
        XCTAssertNil(pool.reserve("file", in: existing, owner: second, id: 1))
        let locked = folder.appendingPathComponent("locked")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o555])
        if getuid() != 0 {
            XCTAssertNil(pool.reserve("file", in: locked, owner: second, id: 1))
        }
        XCTAssertEqual(pool.reserve("Café.txt", in: alias, owner: second, id: 1)?.lastPathComponent, "Café (3).txt")
        pool.release(owner: first, id: 1)
        XCTAssertEqual(pool.reserve("Café.txt", in: folder, owner: second, id: 2)?.lastPathComponent, "Café (2).txt")
        XCTAssertEqual(try Data(contentsOf: existing), Data([42]))
        for name in ["", ".", "..", "../file", "/tmp/file", "a\0b"] {
            XCTAssertNil(pool.reserve(name, in: folder, owner: first, id: 3))
        }
    }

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
        var different = transfer
        different.url = URL(string: "https://example.org/unrelated")
        shelf.update(different, tab: tab, direct: true)
        XCTAssertFalse(try XCTUnwrap(shelf.entries.first).canRestart)
        shelf.update(transfer, tab: tab, direct: true)
        shelf.update(transfer, tab: tab)
        XCTAssertTrue(try XCTUnwrap(shelf.entries.first).canRestart)
        shelf.removeInterrupted(try XCTUnwrap(shelf.entries.first).id)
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
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertNil(shelf.entries.first?.file)
        try FileManager.default.removeItem(at: file)
        let other = file.appendingPathExtension("target")
        try Data().write(to: other)
        defer { try? FileManager.default.removeItem(at: other) }
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: other)
        XCTAssertNil(shelf.entries.first?.file)
        XCTAssertTrue(shelf.protectedTabs.isEmpty)
    }

    @MainActor
    func testOverlappingIDsAndLateProgress() {
        let shelf = DownloadShelf()
        let first = UUID(), second = UUID()
        var update = CefDownload(id: 9, url: nil, receivedBytes: 2, totalBytes: 5,
                                 isComplete: false, isCanceled: false, fullPath: nil)
        shelf.update(update, tab: first)
        shelf.update(update, tab: second)
        XCTAssertEqual(shelf.protectedTabs, [first, second])
        update.isComplete = true
        shelf.update(update, tab: first)
        update.isComplete = false
        shelf.update(update, tab: first)
        XCTAssertEqual(shelf.protectedTabs, [second])
        update.isCanceled = true
        shelf.update(update, tab: first)
        XCTAssertEqual(shelf.entries.first { $0.tabID == first }?.transfer.isComplete, true)
        shelf.clearFinished()
        XCTAssertEqual(shelf.entries.map(\.tabID), [second])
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
