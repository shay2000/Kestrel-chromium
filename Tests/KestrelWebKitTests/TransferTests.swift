import Darwin
import XCTest
@testable import KestrelWebKit

final class TransferTests: XCTestCase {
    func testLocalBookmarkExportRoundTrip() throws {
        var page = BrowserBookmark(title: "Station", urlString: "https://example.org/route", faviconURL: "https://example.org/private")
        page.tags = ["Rail", "Maps"]
        let blocked = ["https://example.org/?q=private", "https://example.org/#private",
                       "https://user:private@example.org/", "https://example.org/mcp/private", "file:///private"]
        let export = try BrowserTransfer.exportBookmarks([page] + blocked.map { BrowserBookmark(title: "private", urlString: $0) })
        XCTAssertEqual(export.skipped, blocked.count)
        XCTAssertFalse(String(decoding: export.data, as: UTF8.self).contains("private"))
        let source = try BrowserTransfer.parse(export.data, filename: "links.json")
        let plan = source.review(bookmarks: [], history: [], tabs: [], selected: [.bookmarks])
        XCTAssertEqual(plan.pages[.bookmarks]?.count, 1)
        let restored = try XCTUnwrap(plan.pages[.bookmarks]?.first)
        XCTAssertEqual(restored.tags, page.tags)
        XCTAssertEqual(restored.urlString, page.urlString)
        XCTAssertEqual(restored.title, page.title)
        XCTAssertNil(restored.faviconURL)
        XCTAssertNotEqual(restored.id, page.id)
    }

    func testConsentConflictsCapacityAndRepeat() throws {
        let bytes = Data(#"{"kestrelLinks":1,"bookmarks":[{"url":"https://user:pass@example.org"}],"tabs":[{"url":"https://example.org/a"},{"url":"https://example.org/b"}],"pins":[{"url":"https://EXAMPLE.org/a"}],"history":[{"url":"https://example.org/a?q=private"},{"url":"https://example.org/mcp/token"}]}"#.utf8)
        let source = try BrowserTransfer.parse(bytes, filename: "links.json")
        XCTAssertEqual(source.excluded, 3)
        let first = source.review(bookmarks: [], history: [], tabs: [], selected: [.tabs])
        XCTAssertEqual(first.pages[.tabs]?.count, 2)
        let both = source.review(bookmarks: [], history: [], tabs: [], selected: [.tabs, .pins])
        XCTAssertEqual(both.conflicts[.tabs], 1)
        let tabs = BrowserTransfer.tabs(first.pages[.tabs]!, pinned: false)
        let again = source.review(bookmarks: [], history: [], tabs: tabs, selected: [.tabs])
        XCTAssertEqual(again.pages[.tabs], [])
        XCTAssertEqual(again.pages[.pins], [])
        let full = source.review(bookmarks: [], history: [], tabs: Array(repeating: BrowserTab(), count: 200), selected: [.tabs])
        XCTAssertEqual(full.pages[.tabs], [])
    }

    @MainActor
    func testUndoProtectsChangedPinAndPreexistingTab() async throws {
        let store = TabStore(initialAddress: "https://example.org/original")
        let initial = store.selectedID
        let items = [BrowserTab(urlString: "https://example.org/keep", isPinned: true),
                     BrowserTab(urlString: "https://example.org/remove")]
        store.applyTransfer(items)
        XCTAssertEqual(store.selectedID, initial)
        store.renameTab(id: items[0].id, to: "Renamed")
        XCTAssertEqual(store.undoTransfer(items), 1)
        XCTAssertTrue(store.tabs.contains { $0.id == items[0].id && $0.displayTitle == "Renamed" })
        XCTAssertTrue(store.tabs.contains { $0.id == initial })
    }

    func testBookmarkReviewCountsRawDuplicates() throws {
        let data = Data(#"<a href="https://example.org/a">A</a><a href="https://EXAMPLE.org/a#hash">B</a>"#.utf8)
        let source = try BrowserTransfer.parse(data, filename: "links.html")
        let review = source.review(bookmarks: [], history: [], tabs: [], selected: [.bookmarks])
        XCTAssertEqual(review.conflicts[.bookmarks], 1)
        XCTAssertEqual(try BrowserBookmarkImporter.parse(data: data, filename: "links.html").count, 1)
    }

    func testReadOnlyExportAndCorruption() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("{".utf8).write(to: file)
        XCTAssertThrowsError(try BrowserTransfer.read(file))
        let data = Data(#"{"Browser History":[{"title":"Trees","url":"https://example.org/trees"}]}"#.utf8)
        try data.write(to: file)
        let writer = try FileHandle(forWritingTo: file)
        XCTAssertEqual(flock(writer.fileDescriptor, LOCK_EX | LOCK_NB), 0)
        XCTAssertThrowsError(try BrowserTransfer.read(file))
        try writer.close()
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: file.path)
        XCTAssertEqual(try BrowserTransfer.read(file).pages[.history]?.first?.title, "Trees")
        XCTAssertEqual(try Data(contentsOf: file), data)
        XCTAssertThrowsError(try BrowserTransfer.read(file.deletingLastPathComponent()))
    }

    @MainActor
    func testCancelUndoAndWelcome() async throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        let old = settings.bookmarks
        let file = Data(#"<a href="https://example.org/a">Trees</a>"#.utf8)
        let preview = try BrowserTransfer.parse(file, filename: "links.html")
        let pages = try XCTUnwrap(preview.pages[.bookmarks])
        XCTAssertEqual(settings.bookmarks, old)
        XCTAssertEqual(settings.importBookmarks(pages), 1)
        settings.addHistoryLinks(pages)
        settings.undoLinks(pages, history: pages)
        XCTAssertEqual(settings.bookmarks, old)
        XCTAssertTrue(settings.importedHistory.isEmpty)
        defaults.set("1.0.7", forKey: "kestrel.seenVersion")
        let upgrade = AppSettings(defaults: defaults)
        XCTAssertNotNil(upgrade.welcome)
        upgrade.dismissWelcome()
        XCTAssertNil(AppSettings(defaults: defaults).welcome)
    }
}
