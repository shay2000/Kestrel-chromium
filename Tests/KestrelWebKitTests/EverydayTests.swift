#if canImport(CefSwiftUI)
import SQLite3
import XCTest
@testable import KestrelWebKit

final class EverydayTests: XCTestCase {
    @MainActor
    func testRendererTerminationInvalidatesPendingDocumentApprovals() {
        let browser = BrowserStore()
        let original = browser.documentID
        browser.reportRendererTermination()
        XCTAssertNotEqual(original, browser.documentID)
        XCTAssertNotNil(browser.navigationFailure)
    }

    @MainActor
    func testOnlyDirectUserActionsOpenOtherApps() throws {
        var calls = [URL]()
        let tabs = TabStore(openExternalURL: { calls.append($0); return true })
        for address in ["mailto:user@example.org", "tel:123", "sms:123", "maps://?q=station"] {
            let link = try XCTUnwrap(URL(string: address))
            XCTAssertFalse(tabs.openExternalNavigation(link, userGesture: false, isRedirect: false))
            XCTAssertFalse(tabs.openExternalNavigation(link, userGesture: true, isRedirect: true))
            XCTAssertTrue(tabs.openExternalNavigation(link, userGesture: true, isRedirect: false))
            XCTAssertEqual(calls.last, link)
        }
        for address in ["https://example.org", "file:///tmp/example", "custom://open", "maps://user:secret@example.org"] {
            let link = try XCTUnwrap(URL(string: address))
            XCTAssertFalse(tabs.openExternalNavigation(link, userGesture: true, isRedirect: false))
        }
        XCTAssertEqual(calls.count, 4)
    }

    func testSiteDetailsOnlyReceiveOrigin() throws {
        for (address, expected) in [
            ("https://example.org:443/a?key=private#b", "https://example.org"),
            ("HTTPS://example.org:8443/private?value=x", "https://example.org:8443"),
            ("http://localhost:8080/login", "http://localhost:8080"),
            ("https://[::1]:8080/path", "https://[::1]:8080")
        ] {
            let link = try XCTUnwrap(SiteTools.settingsURL(for: XCTUnwrap(URL(string: address))))
            XCTAssertEqual(SiteTools.origin(for: try XCTUnwrap(URL(string: address))), expected)
            XCTAssertEqual(link.host, "settings")
            XCTAssertEqual(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
                           [URLQueryItem(name: "site", value: expected)])
        }
        for unsafe in ["file:///tmp/example", "https://user:pass@example.org/", "chrome://settings"] {
            XCTAssertNil(SiteTools.settingsURL(for: try XCTUnwrap(URL(string: unsafe))))
        }
    }

    func testZoomStepsRoundTripAndClamp() {
        let larger = SiteTools.nextZoom(from: 0, larger: true)
        XCTAssertEqual(pow(1.2, larger), 1.1, accuracy: 0.001)
        XCTAssertEqual(SiteTools.nextZoom(from: larger, larger: false), 0)
        XCTAssertEqual(pow(1.2, SiteTools.nextZoom(from: 20, larger: true)), 5, accuracy: 0.001)
        XCTAssertEqual(pow(1.2, SiteTools.nextZoom(from: -20, larger: false)), 0.25, accuracy: 0.001)
    }

    func testHistoryFiltersLocalDayAndDomainWithoutWriting() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let today = Calendar.current.startOfDay(for: Date())
        let start = Int64((today.timeIntervalSince1970 + 11644473600) * 1e6)
        let sql = """
        CREATE TABLE urls(id INTEGER, url TEXT, title TEXT, hidden INTEGER);
        CREATE TABLE visits(id INTEGER, url INTEGER, visit_time INTEGER);
        INSERT INTO urls VALUES (1,'https://example.org/private','Flowers',0),
          (2,'https://example.org/hidden','Hidden',1),(3,'file:///tmp/document','Local',0);
        INSERT INTO visits VALUES (1,1,\(start - 1)),(2,1,\(start)),(3,2,\(start)),(4,3,\(start)),(5,1,\(start + 1));
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        for term in ["", "EXAMPLE", "flower"] {
            XCTAssertEqual(HistoryVisit.forDay(today, query: term, file: file).map(\.id), [5, 2])
        }
        XCTAssertTrue(HistoryVisit.forDay(today, query: "private", file: file).isEmpty)
    }

    @MainActor
    func testTabSearchDistinguishesSharedPinsInTwoWindows() throws {
        let primary = TabStore()
        let windows = BrowserWindows(first: primary, settings: AppSettings())
        _ = windows.claim()
        _ = try XCTUnwrap(primary.addPinnedTab(title: "Inbox", address: "https://mail.example.org/"))
        _ = windows.claim()
        let hits = windows.destinations().filter { $0.matches("MAIL.example") }
        XCTAssertEqual(Set(hits.map(\.id)).count, 2)
        XCTAssertEqual(hits.filter { $0.matches("Window 2") }.count, 1)
        primary.saveWorkspace(BrowserWorkspace(id: UUID(), name: "Studies", tint: .teal))
        XCTAssertEqual(primary.currentWorkspace.name, "Studies")
        let parked = try XCTUnwrap(windows.destinations().first { $0.number == 1 && $0.matches("mail.example") })
        XCTAssertTrue(windows.activate(parked))
        XCTAssertEqual(primary.workspaceID, BrowserWorkspace.primary.id)
        XCTAssertEqual(primary.selectedID, parked.tab.id)
    }
}
#endif
