#if canImport(CefSwiftUI)
import XCTest
@testable import KestrelWebKit

final class BrowserWindowsTests: XCTestCase {
    @MainActor
    func testFocusWithoutBrowserWindows() {
        // The isolated client suite starts before AppKit has created NSApp.
        XCTAssertFalse(BrowserWindowFocus.privateWindowActive)
        XCTAssertNil(BrowserWindowFocus.keyboardOwner)
    }

    @MainActor
    func testIncognitoSessionIsPerWindowAndNeverReopensClosedTabs() throws {
        let first = IncognitoSession()
        let other = IncognitoSession()
        let original = try XCTUnwrap(first.selected)
        XCTAssertFalse(first.profile === other.profile)
        first.newTab()
        let added = try XCTUnwrap(first.selected)
        XCTAssertNotEqual(original.id, added.id)
        XCTAssertTrue(original.model.options.profile === first.profile)
        XCTAssertTrue(added.model.options.profile === first.profile)
        XCTAssertFalse(original.model === added.model)
        first.step(1)
        XCTAssertEqual(first.selectedID, original.id)
        first.step(-1)
        XCTAssertEqual(first.selectedID, added.id)
        first.select(other.selectedID)
        XCTAssertEqual(first.selectedID, added.id)
        first.close(added.id) { XCTFail("Other page is still open") }
        XCTAssertEqual(first.selectedID, original.id)
        first.select(added.id)
        XCTAssertEqual(first.selectedID, original.id)
        var closed = false
        first.close(original.id) { closed = true }
        XCTAssertTrue(closed)
        first.end()
        XCTAssertNil(first.profile)
        first.newTab()
        XCTAssertNil(first.selected)
        XCTAssertTrue(first.pages.isEmpty)
        XCTAssertEqual(other.pages.count, 1)
    }

    func testPrivateNavigationDoesNotSearchForDisallowedAddresses() {
        for address in ["file:///tmp/document", "/tmp/document", "~/Downloads/page.html",
                        "./private", "../private", "\\server\\name", "path\nsecret",
                        "data:text/html,hello", "javascript:alert(1)", "chrome://history", "mailto:person@example.org",
                        "https://person:secret@example.org", "https://", ""] {
            XCTAssertNil(PrivateNavigation.destination(address, searchEngine: .default), address)
        }
        XCTAssertEqual(PrivateNavigation.destination("localhost:8080/path", searchEngine: .default)?.port, 8080)
        XCTAssertEqual(PrivateNavigation.destination("example.org", searchEngine: .default)?.host, "example.org")
        XCTAssertEqual(PrivateNavigation.destination("garden path", searchEngine: .google),
                       SearchEngine.google.searchURL(for: "garden path"))
    }

    @MainActor
    func testMoveKeepsModelSeparatesSplitAndRejectsClosedDestination() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pages = ["left", "right"].map { BrowserTab(urlString: "https://example.org/" + $0) }
        let pair = BrowserSplit(leftTabID: pages[0].id, rightTabID: pages[1].id)
        defaults.set(true, forKey: AppSettings.restoreKey)
        defaults.set(BrowserSession.encode(collection: TabCollection(tabs: pages), splits: [pair],
                                           sidebar: true, preview: nil), forKey: BrowserSession.key)
        let source = TabStore(pinnedTabsDefaults: defaults)
        let windows = BrowserWindows(first: source, settings: AppSettings(defaults: defaults))
        _ = windows.claim()
        let target = windows.claim()
        let destination = try XCTUnwrap(windows.moveDestinations.first)
        let id = source.selectedID
        let model = source.webView(for: id)
        let original = source.beginExtensionAction(for: id)
        XCTAssertTrue(original())
        source.browser(for: id).invalidateDocument()
        XCTAssertFalse(original(), "A same-URL reload replaced the document")
        let pending = source.beginExtensionAction(for: id)
        XCTAssertTrue(pending())
        XCTAssertFalse(windows.movePage(UUID(), from: source, to: destination))
        XCTAssertTrue(pending())
        XCTAssertEqual(source.split?.members, pair.members)
        XCTAssertTrue(windows.movePage(id, from: source, to: destination))
        XCTAssertNil(source.split)
        XCTAssertTrue(source.recentlyClosedTabs.isEmpty)
        XCTAssertTrue(target.webView(for: id) === model)
        XCTAssertFalse(pending())
        let transferred = target.beginExtensionAction(for: id)
        XCTAssertTrue(transferred())
        XCTAssertTrue(windows.movePage(id, from: target, to: try XCTUnwrap(windows.moveDestinations.first)))
        XCTAssertTrue(source.webView(for: id) === model)
        XCTAssertFalse(pending(), "Round trip must not revive a queued press")
        XCTAssertFalse(transferred())
        let returned = source.beginExtensionAction(for: id)
        XCTAssertTrue(returned())
        source.select(id: try XCTUnwrap(pages.first { $0.id != id }).id)
        source.select(id: id)
        XCTAssertFalse(returned())
        windows.close(target) {}
        XCTAssertFalse(windows.movePage(id, from: source, to: destination))
        XCTAssertEqual(source.selectedID, id)
        let replacement = windows.claim()
        let current = try XCTUnwrap(windows.moveDestinations.first)
        XCTAssertEqual(destination.number, current.number)
        XCTAssertNotEqual(destination.id, current.id)
        XCTAssertFalse(windows.movePage(id, from: source, to: destination))
        XCTAssertFalse(replacement.tabs.contains { $0.id == id })
        XCTAssertTrue(source.webView(for: id) === model)
        source.setPinned(true, for: id)
        XCTAssertFalse(windows.movePage(id, from: source, to: current))
        XCTAssertFalse(source.canMoveSelectedPage)
    }

    @MainActor
    func testSeparateSelectionBackgroundBindingAndWindowUndo() throws {
        let suite = "WindowUndo-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let pages = ["left", "right"].map { BrowserTab(urlString: "https://example.org/" + $0) }
        let pair = BrowserSplit(leftTabID: pages[0].id, rightTabID: pages[1].id)
        defaults.set(true, forKey: AppSettings.restoreKey)
        defaults.set(BrowserSession.encode(collection: TabCollection(tabs: pages), splits: [pair],
                                           sidebar: true, preview: nil), forKey: BrowserSession.key)
        let primary = TabStore(pinnedTabsDefaults: defaults)
        let windows = BrowserWindows(first: primary, settings: AppSettings())
        XCTAssertTrue(windows.claim() === primary)
        let first = primary.selectedID
        let split = primary.split
        XCTAssertNotNil(split)
        windows.bindBackground(first)
        let second = windows.claim()
        second.documentActivityChanged(true)
        XCTAssertTrue(windows.active === second)
        XCTAssertTrue(windows.agentStore === primary)
        XCTAssertNotEqual(second.selectedID, first)
        XCTAssertNil(second.split)
        let saved = second.selectedID
        _ = second.browser(for: saved)
        let pending = second.beginExtensionAction(for: saved)
        XCTAssertTrue(pending())
        windows.close(second) { XCTFail("Empty document should close") }
        XCTAssertTrue(windows.active === primary)
        XCTAssertEqual(primary.split, split)
        XCTAssertFalse(pending())
        windows.reopen { XCTAssertEqual(windows.claim().selectedID, saved) }
        XCTAssertFalse(pending(), "Reopening a logical tab must not revive a pending popup")
        XCTAssertTrue(windows.closed.isEmpty)
        windows.bindBackground(nil)
    }

    @MainActor
    func testLastWindowReplacementKeepsProfilePinsWithoutReopeningPages() throws {
        let suite = "WindowPins-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(PinnedTabArchive.encode([]), forKey: PinnedTabArchive.key)
        let primary = TabStore(pinnedTabsDefaults: defaults)
        let windows = BrowserWindows(first: primary, settings: AppSettings())
        _ = windows.claim()
        let a = try XCTUnwrap(primary.addPinnedTab(title: "A", address: "https://example.org/a"))
        let b = try XCTUnwrap(primary.addPinnedTab(title: "B", address: "https://example.org/b"))
        primary.renameTab(id: b, to: "Inbox")
        XCTAssertTrue(primary.moveTab(id: b, to: a))
        windows.close(primary) { XCTFail("Unexpected cancellation") }

        let fresh = windows.claim()
        XCTAssertTrue(windows.active === fresh)
        XCTAssertNotEqual(fresh.selectedID, primary.selectedID)
        XCTAssertEqual(fresh.collection.unpinnedTabs.count, 1)
        XCTAssertEqual(fresh.collection.pinnedTabs.map(\.displayTitle), ["Inbox", "A"])
        fresh.setPinned(false, for: a)
        XCTAssertEqual(TabStore(pinnedTabsDefaults: defaults).collection.pinnedTabs.map(\.id), [b])
        fresh.setPinned(false, for: b)
        windows.close(fresh) { XCTFail("Unexpected cancellation") }
        XCTAssertTrue(windows.claim().collection.pinnedTabs.isEmpty)
        XCTAssertTrue(TabStore(pinnedTabsDefaults: defaults).collection.pinnedTabs.isEmpty)
    }

    @MainActor
    func testClosedWindowsEvictOldestAndEmptyUndoIsInert() {
        let windows = BrowserWindows(first: TabStore(), settings: AppSettings())
        _ = windows.claim()
        windows.reopen { XCTFail("Nothing to reopen") }
        for _ in 0..<7 { windows.close(windows.claim()) { XCTFail("Unexpected cancellation") } }
        XCTAssertEqual(windows.closed.count, 5)
    }
}
#endif
