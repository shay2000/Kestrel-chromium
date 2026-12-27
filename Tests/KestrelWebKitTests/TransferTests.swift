import Darwin
import XCTest
@testable import KestrelWebKit

final class TransferTests: XCTestCase {
    func testPortableFoldersAndEscapedText() throws {
        let root = "A & <B> &#65;"
        var items = [BrowserBookmark]()
        for (index, path) in [[root], [root, "鉄道"], [root], ["Other"], []].enumerated() {
            items.append(BrowserBookmark(title: "<script>'\"&#65; &amp;", urlString: "https://example.org/\(index)&x", folders: path))
        }
        items[0].tags = ["JSON only"]
        let hidden = BrowserBookmark(title: "secret", urlString: "https://example.org/?secret", folders: ["private"])
        for html in [false, true] {
            let file = try BrowserTransfer.exportBookmarks(items + [hidden], html: html)
            XCTAssertEqual(file.skipped, 1)
            let text = String(decoding: file.data, as: UTF8.self)
            XCTAssertFalse(text.contains("private"))
            if html {
                XCTAssertTrue(text.hasPrefix("<!DOCTYPE NETSCAPE-Bookmark-file-1>"))
                XCTAssertFalse(text.contains("<script>"))
                XCTAssertFalse(text.contains("JSON only"))
            }
            let parsed = try BrowserTransfer.parse(file.data, filename: html ? "export.html" : "export.json")
            let pages = try XCTUnwrap(parsed.pages[.bookmarks])
            XCTAssertEqual(pages.map(\.folders), items.map(\.folders))
            XCTAssertEqual(pages.map(\.title), items.map(\.title))
            XCTAssertEqual(pages.map(\.urlString), items.map(\.urlString))
            XCTAssertEqual(pages.first?.tags, html ? nil : ["JSON only"])
        }
    }

    func testThirdPartyFolderImport() throws {
        let chrome = #"{"roots":{"bookmark_bar":{"children":[{"name":"Rail","children":[{"type":"url","name":"Trip","url":"https://example.org/"}]}]}}}"#
        let safari: [String: Any] = ["Children": [["Title": "Rail", "Children": [
            ["WebBookmarkType": "WebBookmarkTypeLeaf", "URIDictionary": ["title": "Trip"], "URLString": "https://example.org/"]
        ]]]]
        let plist = try PropertyListSerialization.data(fromPropertyList: safari, format: .binary, options: 0)
        for (data, name) in [(Data(chrome.utf8), "Bookmarks"), (plist, "Bookmarks.plist")] {
            let parsed = try BrowserTransfer.parse(data, filename: name)
            XCTAssertEqual(parsed.pages[.bookmarks]?.first?.folders, ["Rail"])
            XCTAssertEqual(parsed.pages[.bookmarks]?.first?.title, "Trip")
        }
        XCTAssertEqual(BrowserBookmark.folderPath(Array(repeating: "A", count: 100))?.count, 16)
    }

    @MainActor
    func testBatchMoveRemovalUndoAndConcurrentEdit() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let pages = (1...3).map { BrowserBookmark(title: "B", urlString: "https://example.org/\($0)") }
        XCTAssertEqual(settings.importBookmarks(pages), 3)
        let original = settings.bookmarks
        let pair = [original[0], original[2]]
        XCTAssertNil(settings.changeBookmarks(pair, change: .move(Array(repeating: "A", count: 17))))
        let move = try XCTUnwrap(settings.changeBookmarks(pair, change: .move(["Travel", "Rail"])))
        XCTAssertEqual(settings.bookmarks.map(\.folders), [["Travel", "Rail"], nil, ["Travel", "Rail"]])
        XCTAssertEqual(AppSettings(defaults: defaults).bookmarks, settings.bookmarks)
        XCTAssertNil(settings.changeBookmarks(pair, change: .remove))
        XCTAssertTrue(settings.undoBookmarkChange(move))
        let remove = try XCTUnwrap(settings.changeBookmarks(pair, change: .remove))
        XCTAssertEqual(settings.bookmarks, [original[1]])
        XCTAssertTrue(settings.undoBookmarkChange(remove))
        XCTAssertEqual(settings.bookmarks, original)
        let second = try XCTUnwrap(settings.changeBookmarks(pair, change: .remove))
        settings.tagBookmark(original[1].id, text: "keep")
        XCTAssertFalse(settings.undoBookmarkChange(second))
        XCTAssertEqual(settings.bookmarks.first?.tags, ["keep"])
    }

    @MainActor
    func testSameNamedSiblingsRoundTripAndRemoveAllUndoStayInProfile() throws {
        let names = [UUID().uuidString, UUID().uuidString]
        let profiles = try names.map { name in try XCTUnwrap(UserDefaults(suiteName: name)) }
        defer { for (profile, name) in zip(profiles, names) { profile.removePersistentDomain(forName: name) } }
        let first = AppSettings(defaults: profiles[0])
        let second = AppSettings(defaults: profiles[1])
        let html = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <DL><p>
          <DT><H3>R&amp;D</H3><DL><p>
            <DT><H3>旅行</H3><DL><p><DT><A HREF="https://example.org/a">A</A></DL>
            <DT><H3>旅行</H3><DL><p><DT><A HREF="https://example.org/b">B</A>
            <DT><A HREF="https://example.org/c">C</A></DL>
          </DL>
          <DT><H3>Other</H3><DL><p>
            <DT><H3>旅行</H3><DL><p><DT><A HREF="https://example.org/d">D</A></DL>
          </DL>
        </DL>
        """
        let imported = try BrowserTransfer.parse(Data(html.utf8), filename: "Bookmarks.htm")
        XCTAssertEqual(first.importBookmarks(try XCTUnwrap(imported.pages[.bookmarks])), 4)
        let original = first.bookmarks
        XCTAssertEqual(original.map(\.title), ["A", "B", "C", "D"])
        XCTAssertEqual(original.map(\.folderOrdinals), [nil, [0, 1], [0, 1], nil])
        XCTAssertEqual(original.last?.folders, ["Other", "旅行"])
        let export = try BrowserTransfer.exportBookmarks(original)
        let portable = try BrowserTransfer.parse(export.data, filename: "Bookmarks.json")
        XCTAssertEqual(second.importBookmarks(try XCTUnwrap(portable.pages[.bookmarks])), 4)
        let reopened = AppSettings(defaults: profiles[1])
        XCTAssertEqual(reopened.bookmarks.map(\.folderOrdinals), original.map(\.folderOrdinals))
        for _ in 0..<2 {
            let output = try BrowserTransfer.exportBookmarks(reopened.bookmarks, html: true)
            let text = String(decoding: output.data, as: UTF8.self)
            XCTAssertEqual(text.components(separatedBy: "<H3>旅行</H3>").count - 1, 3)
            let source = try BrowserTransfer.parse(output.data, filename: "bookmarks.html")
            let pages = try XCTUnwrap(source.pages[.bookmarks])
            XCTAssertEqual(pages.map(\.folders), original.map(\.folders))
            XCTAssertEqual(pages.map(\.folderOrdinals), original.map(\.folderOrdinals))
            XCTAssertEqual(pages.map(\.title), original.map(\.title))
            XCTAssertEqual(reopened.importBookmarks(pages), 0)
        }
        let firstUndo = try XCTUnwrap(first.changeBookmarks(first.bookmarks, change: .remove))
        let secondUndo = try XCTUnwrap(reopened.changeBookmarks(reopened.bookmarks, change: .remove))
        XCTAssertTrue(first.bookmarks.isEmpty && reopened.bookmarks.isEmpty)
        XCTAssertFalse(reopened.undoBookmarkChange(firstUndo))
        XCTAssertFalse(first.undoBookmarkChange(secondUndo))
        XCTAssertTrue(first.undoBookmarkChange(firstUndo))
        XCTAssertEqual(first.bookmarks, original)
        XCTAssertTrue(reopened.bookmarks.isEmpty)
        XCTAssertTrue(reopened.undoBookmarkChange(secondUndo))
        let removeAgain = try XCTUnwrap(first.changeBookmarks(first.bookmarks, change: .remove))
        XCTAssertFalse(first.undoBookmarkChange(firstUndo))
        XCTAssertTrue(first.undoBookmarkChange(removeAgain))
    }

    func testHTMLImportIgnoresCommentedLinksAndQuotedAttributeLookalikes() throws {
        let markup = """
        <!-- <A HREF="https://example.org/comment">Comment</A> -->
        <A TITLE="Draft href='https://example.org/draft' >" HREF="https://example.org/real"
           DESCRIPTION="a > b">Real &amp; &#x41;</A>
        """
        let parsed = try BrowserTransfer.parse(Data(markup.utf8), filename: "test.html")
        XCTAssertEqual(parsed.pages[.bookmarks]?.map(\.urlString), ["https://example.org/real"])
        XCTAssertEqual(parsed.pages[.bookmarks]?.first?.title, "Real & A")
    }

    func testDeepTreesFailBeforeReturningPartialImports() throws {
        let depth = BrowserBookmark.maximumFolderDepth + 1
        let nested = String(repeating: "<H3>X</H3><DL>", count: depth)
        let link = #"<A HREF="https://example.org/a">A</A>"#
        let html = link + nested + link + String(repeating: "</DL>", count: depth)
        let portable: [String: Any] = ["kestrelLinks": 1, "bookmarks": [
            ["url": "https://example.org/a", "folders": Array(repeating: "X", count: depth)]
        ]]
        var node: [String: Any] = ["type": "url", "url": "https://example.org/a"]
        for _ in 0..<depth { node = ["type": "folder", "name": "X", "children": [node]] }
        let chrome = ["roots": ["other": ["children": [node]]]]
        let cases = [(Data(html.utf8), "test.htm"),
                     (try JSONSerialization.data(withJSONObject: portable), "test.json"),
                     (try JSONSerialization.data(withJSONObject: chrome), "Bookmarks")]
        for (data, name) in cases {
            XCTAssertThrowsError(try BrowserTransfer.parse(data, filename: name)) { error in
                XCTAssertEqual(error as? BrowserBookmarkImporter.ImportError, .folderDepth)
            }
        }
        for invalid in ["[]", "[-1]", "[0,1]"] {
            let input = """
            {"kestrelLinks":1,"bookmarks":[{"url":"https://example.org/a","folders":["X"],"folderOrdinals":\(invalid)}]}
            """
            XCTAssertThrowsError(try BrowserTransfer.parse(Data(input.utf8), filename: "bad.json"))
        }
    }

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
    func testImportWelcomeSurvivesStarterBookmarksAndRelaunch() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let fresh = AppSettings(defaults: defaults)
        fresh.seedDefaultBookmarksIfNeeded()
        XCTAssertEqual(fresh.welcome, "Import bookmarks")
        let first = try XCTUnwrap(fresh.bookmarks.first)
        fresh.removeBookmark(id: first.id)

        let reopened = AppSettings(defaults: defaults)
        reopened.seedDefaultBookmarksIfNeeded()
        XCTAssertFalse(reopened.isUpgrade)
        XCTAssertEqual(reopened.welcome, "Import bookmarks")
        XCTAssertEqual(reopened.bookmarks, fresh.bookmarks)
        reopened.dismissWelcome()
        XCTAssertNil(AppSettings(defaults: defaults).welcome)
    }

    @MainActor
    func testLegacyAndOlderStarterProfilesStillShowUpgrade() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(Data("[]".utf8), forKey: "kestrel.browser.bookmarks.v1")
        let legacy = AppSettings(defaults: defaults)
        legacy.seedDefaultBookmarksIfNeeded()
        XCTAssertTrue(legacy.isUpgrade)
        XCTAssertTrue(legacy.bookmarks.isEmpty)
        XCTAssertTrue(AppSettings(defaults: defaults).isUpgrade)

        defaults.set("1.0.7", forKey: "kestrel.pendingImportVersion")
        XCTAssertTrue(AppSettings(defaults: defaults).isUpgrade)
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
        XCTAssertTrue(upgrade.isUpgrade)
        XCTAssertNotNil(upgrade.welcome)
        upgrade.dismissWelcome()
        XCTAssertNil(AppSettings(defaults: defaults).welcome)
    }

    @MainActor
    func testPortableBookmarkRoundTripStagesRelaunchAndUndo() throws {
        let name = "BookmarkRoundTrip-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.toggleBookmark(title: "Existing", address: "https://example.org/existing", faviconURL: nil))
        let initial = settings.bookmarks
        XCTAssertEqual(initial.map(\.title), ["Existing"])

        let unicodeTitle = "Café ☕ 東京"
        let quotedTitle = "He said \"hello\" & <goodbye> — " + String(repeating: "long ", count: 40)
        let boundedTitle = String(quotedTitle.prefix(160))
        let longTag = String(repeating: "T", count: 36) + "TAILTAG"
        var first = BrowserBookmark(title: unicodeTitle, urlString: "https://example.org/cafe",
                                    faviconURL: "https://example.org/favicon-SECRET")
        first.tags = ["Travel", "東京", longTag, "t4", "t5", "t6", "t7", "t8", "t9", "t10", "t11", "t12"]
        var second = BrowserBookmark(title: quotedTitle, urlString: "https://example.org/guide")
        second.tags = ["Reading"]
        let duplicate = BrowserBookmark(title: "Duplicate", urlString: "https://EXAMPLE.org/cafe")
        let sensitive = [
            BrowserBookmark(title: "Query SECRET", urlString: "https://example.org/search?q=SECRET"),
            BrowserBookmark(title: "Fragment SECRET", urlString: "https://example.org/page#SECRET"),
            BrowserBookmark(title: "Credential SECRET", urlString: "https://user:SECRET@example.org/"),
            BrowserBookmark(title: "MCP SECRET", urlString: "https://example.org/mcp/SECRET")
        ]
        let items = [first, second, duplicate] + sensitive

        let export = try BrowserTransfer.exportBookmarks(items)
        XCTAssertEqual(export.skipped, sensitive.count)
        let bytes = String(decoding: export.data, as: UTF8.self)
        XCTAssertFalse(bytes.contains("SECRET"))
        XCTAssertFalse(bytes.contains(first.id.uuidString))
        XCTAssertFalse(bytes.contains("favicon"))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: export.data) as? [String: Any])
        XCTAssertEqual(root["kestrelLinks"] as? Int, 1)
        let rawLinks = try XCTUnwrap(root["bookmarks"] as? [[String: Any]])
        XCTAssertEqual(rawLinks.count, 3)
        XCTAssertTrue(rawLinks.allSatisfy { Set($0.keys).isSubset(of: ["url", "title", "tags"]) })
        XCTAssertEqual(rawLinks.map { $0["url"] as? String },
                       ["https://example.org/cafe", "https://example.org/guide", "https://EXAMPLE.org/cafe"])

        let source = try BrowserTransfer.parse(export.data, filename: "Kestrel Bookmarks.json")
        XCTAssertEqual(source.excluded, 0)
        XCTAssertEqual(settings.bookmarks, initial, "Parsing must not change the profile")
        let preview = source.review(bookmarks: settings.bookmarks, history: settings.importedHistory,
                                    tabs: [], selected: [.bookmarks])
        XCTAssertEqual(settings.bookmarks, initial, "Preview must not change the profile")
        XCTAssertEqual(preview.excluded, 0)
        XCTAssertEqual(preview.conflicts[.bookmarks], 1)
        let accepted = try XCTUnwrap(preview.pages[.bookmarks])
        XCTAssertEqual(accepted.map(\.urlString), ["https://example.org/cafe", "https://example.org/guide"])
        XCTAssertEqual(accepted.map(\.title), [unicodeTitle, boundedTitle])
        XCTAssertEqual(accepted[0].tags?.count, 10)
        XCTAssertEqual(accepted[0].tags?[0], "Travel")
        XCTAssertEqual(accepted[0].tags?[1], "東京")
        XCTAssertEqual(accepted[0].tags?[2], String(repeating: "T", count: 36))
        XCTAssertEqual(accepted[0].tags?.last, "t10")
        XCTAssertEqual(accepted[1].tags, ["Reading"])
        XCTAssertTrue(accepted.allSatisfy { $0.faviconURL == nil && $0.id != first.id && $0.id != second.id })

        // Cancel is leaving the review without importing.
        XCTAssertEqual(settings.bookmarks, initial)
        XCTAssertEqual(settings.importBookmarks(accepted), 2)
        let afterImport = settings.bookmarks
        XCTAssertEqual(afterImport.map(\.title), [unicodeTitle, boundedTitle, "Existing"])
        let relaunched = AppSettings(defaults: defaults)
        XCTAssertEqual(relaunched.bookmarks.map(\.title), [unicodeTitle, boundedTitle, "Existing"])
        XCTAssertEqual(relaunched.bookmarks.first?.tags, accepted[0].tags)
        XCTAssertEqual(relaunched.bookmarks[1].tags, ["Reading"])
        XCTAssertEqual(relaunched.importBookmarks(accepted), 0)
        XCTAssertEqual(relaunched.bookmarks.map(\.id), afterImport.map(\.id))
        let secondPreview = source.review(bookmarks: relaunched.bookmarks, history: relaunched.importedHistory,
                                          tabs: [], selected: [.bookmarks])
        XCTAssertEqual(secondPreview.conflicts[.bookmarks], 3)
        XCTAssertEqual(secondPreview.pages[.bookmarks], [])

        relaunched.undoLinks(accepted, history: [])
        XCTAssertEqual(relaunched.bookmarks, initial)
        XCTAssertEqual(AppSettings(defaults: defaults).bookmarks, initial)
    }

    @MainActor
    func testUndoKeepsEditedImportedBookmark() throws {
        let name = "BookmarkUndo-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.toggleBookmark(title: "Existing", address: "https://example.org/existing", faviconURL: nil))
        let imported = [BrowserBookmark(title: "A", urlString: "https://example.org/a"),
                        BrowserBookmark(title: "B", urlString: "https://example.org/b")]
        XCTAssertEqual(settings.importBookmarks(imported), 2)
        var edited = try XCTUnwrap(settings.bookmarks.first { $0.id == imported[0].id })
        edited.title = "Edited A"
        XCTAssertTrue(settings.editBookmark(edited, tags: "Edited, Later"))
        let savedEdit = try XCTUnwrap(settings.bookmarks.first { $0.id == imported[0].id })
        XCTAssertEqual(savedEdit.title, "Edited A")
        XCTAssertEqual(savedEdit.tags, ["Edited", "Later"])
        settings.undoLinks(imported, history: [])
        XCTAssertEqual(settings.bookmarks.count, 2)
        XCTAssertTrue(settings.bookmarks.contains { $0.id == imported[0].id && $0.title == "Edited A" })
        XCTAssertFalse(settings.bookmarks.contains { $0.id == imported[1].id })
        XCTAssertTrue(settings.bookmarks.contains { $0.title == "Existing" })
        XCTAssertEqual(AppSettings(defaults: defaults).bookmarks, settings.bookmarks)
    }

    func testBookmarkExportBoundsAndRecordLimits() throws {
        let longURL = "https://example.org/" + String(repeating: "a", count: 2048) + "TOO_LONG"
        XCTAssertGreaterThan(longURL.utf8.count, 2048)
        let longTitle = String(repeating: "N", count: 200) + "TAILTITLE"
        var tags = (1...12).map { "tag\($0)" }
        tags[0] = String(repeating: "G", count: 36) + "TAILTAG"
        var item = BrowserBookmark(title: longTitle, urlString: "https://example.org/bounded")
        item.tags = tags
        let export = try BrowserTransfer.exportBookmarks([item, BrowserBookmark(title: "Too long", urlString: longURL)])
        XCTAssertEqual(export.skipped, 1)
        let bytes = String(decoding: export.data, as: UTF8.self)
        XCTAssertFalse(bytes.contains("TOO_LONG"))
        XCTAssertFalse(bytes.contains("TAILTITLE"))
        XCTAssertFalse(bytes.contains("TAILTAG"))
        let source = try BrowserTransfer.parse(export.data, filename: "bounds.json")
        let restored = try XCTUnwrap(source.pages[.bookmarks]?.first)
        XCTAssertEqual(restored.title, String(longTitle.prefix(160)))
        XCTAssertEqual(restored.title.count, 160)
        XCTAssertEqual(restored.tags?.count, 10)
        XCTAssertEqual(restored.tags?.first, String(repeating: "G", count: 36))
        XCTAssertEqual(restored.tags?.last, "tag10")

        let tooMany = (0...BrowserBookmarkImporter.maximumBookmarks).map {
            BrowserBookmark(title: "B", urlString: "https://example.org/\($0)")
        }
        XCTAssertThrowsError(try BrowserTransfer.exportBookmarks(tooMany)) { error in
            XCTAssertEqual(error as? BrowserBookmarkImporter.ImportError, .fileTooLarge)
        }
        let oversized = Data(count: BrowserBookmarkImporter.maximumFileBytes + 1)
        XCTAssertThrowsError(try BrowserTransfer.parse(oversized, filename: "links.json")) { error in
            XCTAssertEqual(error as? BrowserBookmarkImporter.ImportError, .fileTooLarge)
        }
        let links = (0...BrowserBookmarkImporter.maximumBookmarks)
            .map { "{\"url\":\"https://example.org/\($0)\"}" }.joined(separator: ",")
        let manyRecords = Data("{\"kestrelLinks\":1,\"bookmarks\":[\(links)]}".utf8)
        XCTAssertLessThan(manyRecords.count, BrowserBookmarkImporter.maximumFileBytes)
        XCTAssertThrowsError(try BrowserTransfer.parse(manyRecords, filename: "links.json")) { error in
            XCTAssertEqual(error as? BrowserBookmarkImporter.ImportError, .fileTooLarge)
        }
    }

    @MainActor
    func testBookmarkImportRejectsInvalidInputsWithoutChangingProfile() throws {
        let name = "BookmarkInvalid-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.toggleBookmark(title: "Keep", address: "https://example.org/keep", faviconURL: nil))
        let initial = settings.bookmarks
        func expect(_ data: Data, _ filename: String, _ expected: BrowserBookmarkImporter.ImportError,
                    file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertThrowsError(try BrowserTransfer.parse(data, filename: filename), file: file, line: line) { error in
                XCTAssertEqual(error as? BrowserBookmarkImporter.ImportError, expected, file: file, line: line)
            }
        }
        expect(Data("{".utf8), "links.json", .malformedFile)
        expect(Data(#"{"kestrelLinks":1,"bookmarks":[{"url":"https://example.org/"#.utf8),
               "links.json", .malformedFile)
        expect(Data(#"{"kestrelLinks":2,"bookmarks":[{"url":"https://example.org/"}]}"#.utf8),
               "links.json", .unsupportedVersion)
        expect(Data(#"{"kestrelLinks":1,"bookmarks":[{"title":"Missing URL"}]}"#.utf8),
               "links.json", .malformedFile)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("BookmarkDir-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertThrowsError(try BrowserTransfer.read(directory)) { error in
            XCTAssertEqual(error as? BrowserBookmarkImporter.ImportError, .unsupportedFormat)
        }
        let oversized = directory.appendingPathComponent("oversized.json")
        try Data("{".utf8).write(to: oversized)
        let handle = try FileHandle(forWritingTo: oversized)
        try handle.truncate(atOffset: UInt64(BrowserBookmarkImporter.maximumFileBytes + 1))
        try handle.close()
        XCTAssertThrowsError(try BrowserTransfer.read(oversized)) { error in
            XCTAssertEqual(error as? BrowserBookmarkImporter.ImportError, .fileTooLarge)
        }
        let replaced = directory.appendingPathComponent("replaced.json")
        let valid = Data(#"{"kestrelLinks":1,"bookmarks":[{"url":"https://example.org/a"}]}"#.utf8)
        try valid.write(to: replaced)
        XCTAssertThrowsError(try BrowserTransfer.read(replaced, duringRead: {
            let writer = try? FileHandle(forWritingTo: replaced)
            _ = try? writer?.seekToEnd()
            try? writer?.write(contentsOf: Data(" ".utf8))
            try? writer?.close()
        })) { error in
            XCTAssertEqual(error as? BrowserBookmarkImporter.ImportError, .malformedFile)
        }
        let symlink = directory.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: replaced)
        XCTAssertThrowsError(try BrowserTransfer.read(symlink))
        XCTAssertEqual(settings.bookmarks, initial)
        XCTAssertEqual(AppSettings(defaults: defaults).bookmarks, initial)
    }
}
