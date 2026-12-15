import XCTest
@testable import KestrelWebKit
#if canImport(SQLite3)
import SQLite3
#endif

final class LocalSearchTests: XCTestCase {
    func testOnlyLocalArithmeticAndCommands() {
        for query in [">", " > work", "= 2 * (7+3)", "45+5", "= bad"] {
            XCTAssertNil(SearchSuggestions.endpoint(for: query))
            XCTAssertNil(URLNormalisation.destinationURL(from: query))
        }
        XCTAssertEqual(LocalSearch.calculate("= (12 + 3) * 4"), "60")
        XCTAssertEqual(LocalSearch.calculate("= -2 + 3 / 2"), "-0.5")
        for input in ["5/0", "1 2", "eval()", "1.2.3", "2+", "(5", String(repeating: "-", count: 150)] {
            XCTAssertNil(LocalSearch.calculate(input))
        }
        XCTAssertEqual(LocalSearch.matches("> home", workspaces: [.primary]).first?.action, .workspace(BrowserWorkspace.primary.id))
    }

    func testLateSearchRepliesAndEngineChanges() {
        let page = BrowserBookmark(title: "Map", urlString: "https://example.org/")
        var response = SearchResponse(key: "google:map", visits: [page])
        response.accept(["map route"], for: "google:map")
        response.accept(["old result"], for: "google:ma")
        XCTAssertEqual(response.remote(for: "google:map"), ["map route"])
        XCTAssertTrue(response.remote(for: "bing:map").isEmpty)
        XCTAssertTrue(response.history(for: "google:maps").isEmpty)
        response = SearchResponse()
        response.accept(["late"], for: "google:map")
        XCTAssertTrue(response.remote(for: "google:map").isEmpty)
    }

    func testCleanLinkPreservesEncodingAndSignature() throws {
        let original = try XCTUnwrap(URL(string: "https://example.org/a?x=a%2Bb&utm_medium=a&x=b+z&fbclid=123#heading"))
        XCTAssertEqual(LocalSearch.clean(original).absoluteString, "https://example.org/a?x=a%2Bb&x=b+z#heading")
        for key in ["sig","X-Amz-Signature","token","%73ignature","X-Goog-Credential","Expires"] {
            let signed = try XCTUnwrap(URL(string: "https://example.org/a?utm_source=abc&" + key + "=123"))
            XCTAssertEqual(LocalSearch.clean(signed), signed)
        }
    }

    @MainActor
    func testEditingBookmarkRejectsDuplicatesAndKeepsIdentity() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        var page = BrowserBookmark(title: "Old", urlString: "https://a.example/", faviconURL: "https://a.example/icon")
        _ = settings.importBookmarks([page, BrowserBookmark(title: "B", urlString: "https://b.example/")])
        for invalid in ["https://B.example:443/#fragment", "file:///tmp/demo", "https://name@site.example"] {
            page.urlString = invalid
            XCTAssertFalse(settings.editBookmark(page, tags: "invalid"))
        }
        page.urlString = "https://new.example/"
        page.title = " New "
        XCTAssertTrue(settings.editBookmark(page, tags: "Maps, maps, route"))
        let saved = try XCTUnwrap(AppSettings(defaults: defaults).bookmarks.first { $0.id == page.id })
        XCTAssertEqual(saved.title, "New")
        XCTAssertEqual(saved.urlString, page.urlString)
        XCTAssertEqual(saved.tags, ["Maps", "route"])
        XCTAssertNil(saved.faviconURL)
        settings.removeBookmark(id: page.id)
        XCTAssertFalse(settings.editBookmark(page, tags: ""))
    }

    @MainActor
    func testTagsAndDuplicateHistory() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let saved = BrowserBookmark(title: "Map", urlString: "https://example.org/")
        _ = settings.importBookmarks([saved])
        settings.tagBookmark(saved.id, text: "Route, Travel, travel")
        let bookmark = try XCTUnwrap(AppSettings(defaults: defaults).bookmarks.first)
        XCTAssertEqual(bookmark.tags, ["Route", "Travel"])
        let visit = BrowserBookmark(title: "Travel guide", urlString: "https://example.com/guide")
        let rows = SuggestionRows(query: "travel", capacity: 5, bookmarks: [bookmark], recent: [],
                                  tabs: [], remote: [], history: [visit,visit])
        XCTAssertEqual(rows.bookmarks, [bookmark])
        XCTAssertEqual(rows.history, [visit])
        XCTAssertEqual(rows.localCount, 2)
    }

    #if canImport(SQLite3)
    func testReadOnlyHistoryReflectsDeletion() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(path.path, &db), SQLITE_OK)
        defer { sqlite3_close(db); try? FileManager.default.removeItem(at: path) }
        let sql = """
        CREATE TABLE urls(url TEXT,title TEXT,hidden INTEGER,last_visit_time INTEGER);
        INSERT INTO urls VALUES ('https://example.com/','Birds',0,1),
        ('https://example.com/?secret=1','Birds',0,2),('https://example.com/hidden','Birds',1,3);
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        XCTAssertEqual(ProfileHistory.search("birds", path: path).map(\.urlString), ["https://example.com/"])
        XCTAssertEqual(sqlite3_exec(db, "DELETE FROM urls", nil, nil, nil), SQLITE_OK)
        XCTAssertTrue(ProfileHistory.search("birds", path: path).isEmpty)
    }
    #endif
}
