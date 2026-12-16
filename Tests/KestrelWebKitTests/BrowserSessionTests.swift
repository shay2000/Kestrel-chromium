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

    func testOverflowKeepsActiveSplitInRailOrderAndExcludesPrivatePages() throws {
        let tabs = (0..<210).map { BrowserTab(urlString: "https://example.org/\($0)") }
        var split = BrowserSplit(leftTabID: tabs[209].id, rightTabID: tabs[206].id)
        split.addThird(tabs[207].id)
        let hidden = BrowserTab(urlString: "https://example.org/?token=private")
        let data = try XCTUnwrap(BrowserSession.encode(
            collection: TabCollection(tabs: [hidden] + tabs, selectedID: tabs[209].id),
            splits: [split], sidebar: false, preview: tabs[0].id))
        let (restored, splits, sidebar) = try XCTUnwrap(BrowserSession.restore(data, pins: []))
        XCTAssertEqual(restored.tabs.count, BrowserSession.limit)
        XCTAssertEqual(restored.tabs.first?.id, tabs[1].id)
        XCTAssertEqual(restored.tabs.suffix(3).map(\.id), [tabs[206].id, tabs[207].id, tabs[209].id])
        XCTAssertEqual(splits.first?.members, split.members)
        XCTAssertEqual(restored.selectedID, tabs[209].id)
        XCTAssertFalse(sidebar)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("private"))
    }

    func testByteBudgetKeepsSelectionInsteadOfLosingEntireSession() throws {
        let group = TabGroup(name: String(repeating: "👩🏽‍💻", count: 48))
        let tabs = (0..<200).map { i -> BrowserTab in
            var tab = BrowserTab(urlString: "https://example.org/\(i)/" + String(repeating: "a", count: 2000))
            tab.group = group
            return tab
        }
        let data = try XCTUnwrap(BrowserSession.encode(
            collection: TabCollection(tabs: tabs, selectedID: tabs.last?.id),
            splits: [], sidebar: true, preview: nil))
        XCTAssertLessThanOrEqual(data.count, BrowserSession.byteLimit)
        let restored = try XCTUnwrap(BrowserSession.restore(data, pins: []))
        XCTAssertGreaterThan(restored.0.tabs.count, 100)
        XCTAssertLessThan(restored.0.tabs.count, 200)
        XCTAssertEqual(restored.0.selectedID, tabs.last?.id)
    }

    func testSessionBoundaryCountsAndMissingSplitMember() throws {
        for count in [1, 199, 200, 201] {
            let tabs = (0..<count).map { BrowserTab(urlString: "https://example.org/\($0)") }
            let selected = tabs[min(count, BrowserSession.limit) - 1].id
            let data = try XCTUnwrap(BrowserSession.encode(
                collection: TabCollection(tabs: tabs, selectedID: selected),
                splits: [], sidebar: true, preview: nil))
            let restored = try XCTUnwrap(BrowserSession.restore(data, pins: []))
            XCTAssertEqual(restored.0.tabs.count, min(count, BrowserSession.limit))
            XCTAssertEqual(restored.0.selectedID, selected)
        }
        XCTAssertNil(BrowserSession.encode(collection: TabCollection(), splits: [], sidebar: true, preview: nil))
        let a = BrowserSession.Page(id: UUID(), address: "https://a.example")
        let b = BrowserSession.Page(id: UUID(), address: "https://b.example")
        let archive = BrowserSession(pages: [a, b], selected: a.id,
                                     pairs: [.init(left: a.id, right: UUID(), fraction: 0.5)], sidebar: true)
        let restored = try XCTUnwrap(BrowserSession.restore(try JSONEncoder().encode(archive), pins: []))
        XCTAssertEqual(restored.0.tabs.count, 2)
        XCTAssertTrue(restored.1.isEmpty, "A split with a missing member must not be restored")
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
