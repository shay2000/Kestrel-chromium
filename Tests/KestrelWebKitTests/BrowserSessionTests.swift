import Foundation
import XCTest
@testable import KestrelWebKit

final class BrowserSessionTests: XCTestCase {
    func testOrderFocusPinsAndDivider() throws {
        let pin = BrowserTab(urlString: "https://pin.example", isPinned: true)
        let first = BrowserTab(urlString: "https://example.org/1")
        let second = BrowserTab(urlString: "https://example.org/2")
        var pair = BrowserSplit(leftTabID: pin.id, rightTabID: second.id)
        pair.resize(to: 0.63)
        let data = BrowserSession.encode(collection: TabCollection(tabs: [pin, first, second], selectedID: second.id),
                                         splits: [pair], sidebar: false, preview: nil)
        let (tabs, splits, sidebar) = try XCTUnwrap(BrowserSession.restore(data, pins: [pin]))
        XCTAssertEqual(tabs.tabs.map(\.id), [pin.id, first.id, second.id])
        XCTAssertEqual(tabs.selectedID, second.id)
        XCTAssertEqual(splits.first?.leadingFraction, 0.63)
        XCTAssertEqual(splits.first?.leftTabID, pin.id)
        XCTAssertFalse(sidebar)
        XCTAssertTrue(try XCTUnwrap(BrowserSession.restore(data, pins: [])).1.isEmpty)
    }

    func testExcludesTransientAndSensitivePages() throws {
        let keep = BrowserTab(title: "secret title", urlString: "https://example.org/article")
        let preview = BrowserTab(urlString: "https://preview.example")
        let exclude = ["file:///local", "chrome://history", "https://user:secret@example.org",
                       "https://example.org/?token=secret", "https://example.org/#secret",
                       "http://127.0.0.1:52768/mcp/secret/mcp", "javascript:alert(1)"]
        let tabs = [keep, preview, BrowserTab(isAssistant: true)] + exclude.map { BrowserTab(urlString: $0) }
        let data = try XCTUnwrap(BrowserSession.encode(collection: TabCollection(tabs: tabs),
                                                       splits: [], sidebar: true, preview: preview.id))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("secret"))
        XCTAssertEqual(BrowserSession.restore(data, pins: [])?.0.tabs.map(\.id), [keep.id])
    }

    func testRejectsCorruptAndOverlappingRecords() throws {
        XCTAssertNil(BrowserSession.restore(Data("invalid".utf8), pins: []))
        XCTAssertNil(BrowserSession.restore(Data(count: BrowserSession.byteLimit + 1), pins: []))
        let a = BrowserSession.Page(id: UUID(), address: "https://a.example")
        let b = BrowserSession.Page(id: UUID(), address: "https://b.example")
        let bad = BrowserSession.Page(id: UUID(), address: "file:///private")
        let archive = BrowserSession(pages: [a, a, b, bad], selected: bad.id, pairs: [
            .init(left: a.id, right: a.id, fraction: 0.2), .init(left: a.id, right: b.id, fraction: 2),
            .init(left: b.id, right: a.id, fraction: 0.4)], sidebar: true)
        let result = try XCTUnwrap(BrowserSession.restore(try JSONEncoder().encode(archive), pins: []))
        XCTAssertEqual(result.0.tabs.count, 2)
        XCTAssertEqual(result.1.count, 1)
        XCTAssertEqual(result.1.first?.leadingFraction, 0.8)
    }

    #if canImport(CefSwiftUI)
    @MainActor
    func testPreferenceRelaunchExternalAddressAndOptOut() throws {
        let name = "SessionTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        let store = TabStore(initialAddress: "https://example.org/original", pinnedTabsDefaults: defaults)
        store.observeSessionPreference(settings)
        XCTAssertNil(defaults.data(forKey: BrowserSession.key))
        settings.restoreSession = true
        let restored = TabStore(pinnedTabsDefaults: defaults)
        XCTAssertEqual(restored.selectedID, store.selectedID)
        XCTAssertFalse(restored.isNewTabSearchPresented)
        let incoming = TabStore(initialAddress: "https://incoming.example", pinnedTabsDefaults: defaults)
        XCTAssertEqual(incoming.collection.unpinnedTabs.count, 2)
        XCTAssertEqual(incoming.selectedTab?.urlString, "https://incoming.example")
        settings.restoreSession = false
        store.flushSession()
        XCTAssertNil(defaults.data(forKey: BrowserSession.key))
        XCTAssertTrue(TabStore(pinnedTabsDefaults: defaults).isNewTabSearchPresented)
    }
    #endif
}
