import Foundation
import XCTest
@testable import KestrelWebKit

final class ChromiumExtensionCatalogTests: XCTestCase {
    func testNativeBadgeRequiresMatchingTabAndShortPlainValue() {
        let tab = UUID()
        let item = PinnedExtensionAction(id: "fixture", tabID: tab, nativeValue: "99+")
        XCTAssertEqual(item.badgeText(on: tab), "99+")
        XCTAssertNil(item.badgeText(on: UUID()))
        for value in [nil, "", "status", "1\n2", "A B", "\u{202E}12"] as [String?] {
            XCTAssertNil(PinnedExtensionAction(id: "fixture", tabID: tab, nativeValue: value).badgeText(on: tab))
        }
    }

    func testNativeArtworkFollowsChromeOrderAndLeavesSpaceForAssistant() {
        let tab = UUID()
        func action(_ id: String, _ x: CGFloat) -> PinnedExtensionAction {
            PinnedExtensionAction(id: id, tabID: tab, nativeValue: nil, artwork: CGPoint(x: x, y: 17))
        }
        let items = [action("right", 149), action("overflow", 221), action("left", 185)]
        let layout = ExtensionToolbarLayout(pinned: items, tab: tab, limit: 2, compact: false, split: false)
        XCTAssertEqual(layout.actions.map(\.id), ["left", "right"])
        XCTAssertEqual(layout.centres.map(\.x), [185, 149])
        XCTAssertEqual(layout.spacing, 10)
        XCTAssertEqual(layout.trailing + 100 + 4 + 13, 149)
        let compact = ExtensionToolbarLayout(pinned: items, tab: tab, limit: 1, compact: true, split: true)
        XCTAssertEqual(compact.actions.map(\.id), ["right"])
        XCTAssertEqual(compact.trailing + 31 + 30 + 4 + 13, 149)
    }

    func testNativeArtworkRejectsStaleOrUnusableFrames() {
        let tab = UUID()
        func layout(_ points: [CGPoint?], selected: UUID? = nil, limit: Int = 2) -> ExtensionToolbarLayout {
            let items = points.enumerated().map { index, point in
                PinnedExtensionAction(id: String(index), tabID: tab, nativeValue: nil, artwork: point)
            }
            return ExtensionToolbarLayout(pinned: items, tab: selected ?? tab, limit: limit, compact: false, split: false)
        }
        let centre = CGPoint(x: 149, y: 17)
        XCTAssertTrue(layout([centre], selected: UUID()).centres.isEmpty)
        XCTAssertTrue(layout([centre], limit: 0).actions.isEmpty)
        XCTAssertTrue(layout([nil]).centres.isEmpty)
        XCTAssertTrue(layout([CGPoint(x: 149, y: 42)]).centres.isEmpty)
        XCTAssertTrue(layout([CGPoint(x: 30, y: 20)]).centres.isEmpty)
        XCTAssertTrue(layout([centre, centre]).centres.isEmpty)
        XCTAssertTrue(layout([centre, CGPoint(x: 250, y: 17)]).centres.isEmpty)
    }

    func testEnabledStoreActionUsesLocalizedNameAndSafeIcon() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = String(repeating: "a", count: 32)
        let directory = root.appendingPathComponent("Extensions/\(id)/1.2_0")
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("_locales/en"), withIntermediateDirectories: true)
        try write(["name":"__MSG_name__", "version":"1.2", "default_locale":"en", "action":["default_icon":["32":"icon.png"]]], to: directory.appendingPathComponent("manifest.json"))
        try write(["name":["message":"Real installed action"]], to: directory.appendingPathComponent("_locales/en/messages.json"))
        try Data([0,1,2]).write(to: directory.appendingPathComponent("icon.png"))
        try write(["extensions":["settings":[id:["state":1,"disable_reasons":[],"path":"\(id)/1.2_0"]]]], to: root.appendingPathComponent("Preferences"))
        let result = try ChromiumExtensionCatalog.read(profile: root, languages: ["en-GB"])
        XCTAssertEqual(result.map(\.id), [id])
        XCTAssertEqual(result.first?.name, "Real installed action")
        XCTAssertEqual(result.first?.iconURL?.lastPathComponent, "icon.png")
        XCTAssertEqual(result.first?.hasAction, true)
    }

    func testOnlyAssignedLocalActionKeysReachTheEditor() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = String(repeating: "a", count: 32)
        let directory = root.appendingPathComponent("Extensions/\(id)/1_0")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(["name":"Test", "version":"1", "action":[:]], to: directory.appendingPathComponent("manifest.json"))
        let settings = [id:["path":"\(id)/1_0"]]
        try write(["extensions":["settings":settings]], to: root.appendingPathComponent("Preferences"))
        let installed = try ChromiumExtensionCatalog.read(profile: root)
        var assigned = "mac:Command+Shift+K"
        func action(_ key: String, global: Bool = false, command: String = "_execute_action", owner: String? = nil) -> String? {
            ChromiumExtensionCatalog.localActionID(key: key, installed: installed) { binding in
                binding == assigned ? (owner ?? id, command, global) : nil
            }
        }
        XCTAssertEqual(action("k"), id)
        XCTAssertNil(action("k", global: true))
        XCTAssertNil(action("k", command: "other"))
        XCTAssertNil(action("k", owner: String(repeating: "b", count: 32)))
        assigned = "mac:Command+Shift+J"
        XCTAssertNil(action("k"))
        XCTAssertEqual(action("j"), id)
        assigned = "mac:Command+Shift+KK"
        XCTAssertNil(action("kk"))
        assigned = "linux:Command+Shift+K"
        XCTAssertNil(action("k"))
        assigned = ""
        XCTAssertNil(action("j"))
    }

    func testWorkerOnlyExtensionDistinguishesOptionalFromRequiredNativeMessaging() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = String(repeating: "a", count: 32)
        let directory = root.appendingPathComponent("Extensions/\(id)/1_0")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(["extensions":["settings":[id:["state":1,"path":"\(id)/1_0"]]]], to: root.appendingPathComponent("Preferences"))
        for key in ["permissions", "optional_permissions"] {
            try write(["name":"Companion","version":"1","background":["service_worker":"worker.js"],
                       key:["nativeMessaging"]], to: directory.appendingPathComponent("manifest.json"))
            let item = try XCTUnwrap(ChromiumExtensionCatalog.read(profile: root).first)
            XCTAssertTrue(item.serviceWorker)
            XCTAssertFalse(item.hasAction)
            XCTAssertEqual(item.nativeMessaging, key == "permissions" ? .required : .optional)
        }
    }

    func testDisabledAndEscapingEntriesCannotBecomeShortcuts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let id = String(repeating: "b", count: 32)
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try write(["name":"Outside profile", "version":"1", "action":[:]], to: outside.appendingPathComponent("manifest.json"))
        try write(["extensions":["settings":[id:["state":1,"path":outside.path]]]], to: root.appendingPathComponent("Preferences"))
        XCTAssertTrue(try ChromiumExtensionCatalog.read(profile: root).isEmpty)
        XCTAssertEqual(try ChromiumExtensionCatalog.read(profile: root, approvedDirectories: [outside]).count, 1)
        try write(["extensions":["settings":[id:["state":1,"disable_reasons":[2],"path":outside.path]]]], to: root.appendingPathComponent("Preferences"))
        XCTAssertTrue(try ChromiumExtensionCatalog.read(profile: root, approvedDirectories: [outside]).isEmpty)
    }

    func testSecurePreferencesDoNotSilentlyReenableDisabledEntry() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let id = String(repeating: "c", count: 32)
        try write(["extensions":["settings":[id:["state":1,"path":"\(id)/1_0"]]]], to: root.appendingPathComponent("Preferences"))
        try write(["extensions":["settings":[id:["state":0,"path":"\(id)/1_0"]]]], to: root.appendingPathComponent("Secure Preferences"))
        XCTAssertTrue(try ChromiumExtensionCatalog.read(profile: root).isEmpty)
    }

    func testRuntimeLocalisedNameMatchesTheNativeActionMenu() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = String(repeating: "d", count: 32)
        let directory = root.appendingPathComponent("Extensions/\(id)/1_0")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(["name":"English package name", "version":"1", "action":[:]], to: directory.appendingPathComponent("manifest.json"))
        try write(["extensions":["settings":[id:["state":1,"path":"\(id)/1_0","manifest":["name":"Nom du moteur"]]]]], to: root.appendingPathComponent("Preferences"))
        XCTAssertEqual(try ChromiumExtensionCatalog.read(profile: root, languages: ["en-GB"]).first?.name, "Nom du moteur")
    }

    func testPreferenceVersionChangesOnCreationReplacementAndRemoval() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let missing = try XCTUnwrap(ChromiumExtensionCatalog.preferenceVersion(in: root))
        let file = root.appendingPathComponent("Secure Preferences")
        try Data("aa".utf8).write(to: file)
        let original = try XCTUnwrap(ChromiumExtensionCatalog.preferenceVersion(in: root))
        XCTAssertNotEqual(original, missing)
        XCTAssertEqual(original, ChromiumExtensionCatalog.preferenceVersion(in: root))
        try Data("bb".utf8).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: try XCTUnwrap(original[1]?.modified)], ofItemAtPath: file.path)
        XCTAssertNotEqual(original, ChromiumExtensionCatalog.preferenceVersion(in: root))
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(missing, ChromiumExtensionCatalog.preferenceVersion(in: root))
    }

    private func write(_ value: [String:Any], to file: URL) throws {
        try JSONSerialization.data(withJSONObject: value).write(to: file)
    }
}
