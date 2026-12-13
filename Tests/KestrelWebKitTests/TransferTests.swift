import XCTest
@testable import KestrelWebKit

final class TransferTests: XCTestCase {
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

    func testReadOnlyExportAndCorruption() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("{".utf8).write(to: file)
        XCTAssertThrowsError(try BrowserTransfer.read(file))
        let data = Data(#"{"Browser History":[{"title":"Trees","url":"https://example.org/trees"}]}"#.utf8)
        try data.write(to: file)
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
