import Foundation
import XCTest
@testable import KestrelWebKit

final class BundledBlockerTests: XCTestCase {
    #if canImport(CryptoKit)
    func testUnpackedIDMatchesObservedChromiumWorker() {
        let url = URL(fileURLWithPath: "/Users/runner/Library/Application Support/com.shayprasad.Kestrel/Bundled-uBOLite")
        XCTAssertEqual(BundledBlocker.unpackedID(for: url), "alafcbppclinhiohcigojiedjmiodedh")
    }
    #endif

    func testProfileDefaultAndOptOut() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertTrue(BundledBlocker.requested(defaults))
        defaults.set(false, forKey: BundledBlocker.key)
        XCTAssertFalse(BundledBlocker.requested(defaults))
        defaults.set(true, forKey: BundledBlocker.key)
        XCTAssertTrue(BundledBlocker.requested(defaults))
    }

    #if canImport(SwiftUI)
    @MainActor
    func testCookieChoicesAreOptInAndIndependent() async {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        XCTAssertFalse(settings.consentEnabled)
        settings.consentEnabled = true
        settings.bundledBlockerEnabled = false
        let restored = AppSettings(defaults: defaults)
        XCTAssertTrue(restored.consentEnabled)
        XCTAssertFalse(restored.bundledBlockerEnabled)
        restored.consentEnabled = false
        XCTAssertFalse(defaults.bool(forKey: BundledBlocker.consentKey))
    }

    #endif

    func testStableProfilePathRefreshAndStorePriority() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: base) }
        let root = base.appendingPathComponent("Personal/CefSwift", isDirectory: true)
        let source = base.appendingPathComponent("resources")
        func prepare(_ enabled: Bool) -> BundledBlocker.State {
            BundledBlocker.prepare(source: source, root: root, enabled: enabled)
        }
        XCTAssertEqual(prepare(false), .off)
        XCTAssertEqual(prepare(true), .unavailable)
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        let manifest = source.appendingPathComponent("manifest.json")
        try Data("first".utf8).write(to: manifest)
        let copy = try XCTUnwrap(prepare(true).directory)
        XCTAssertEqual(copy.deletingLastPathComponent().path, root.deletingLastPathComponent().path)
        try Data("updated".utf8).write(to: manifest)
        XCTAssertEqual(prepare(true).directory, copy)
        XCTAssertEqual(try Data(contentsOf: copy.appendingPathComponent("manifest.json")), Data("updated".utf8))
        XCTAssertEqual(prepare(false), .off)
        try fm.createDirectory(at: root.appendingPathComponent("Default/Extensions/" + BundledBlocker.storeID),
                               withIntermediateDirectories: true)
        XCTAssertEqual(prepare(true), .managed)
        let consent = BundledBlocker.prepare(source: source, root: root, enabled: true, id: BundledBlocker.consentID)
        XCTAssertNotNil(consent.directory)
        XCTAssertNotEqual(consent.directory, copy)
        XCTAssertEqual(BundledBlocker.prepare(source: source, root: root, enabled: false, id: BundledBlocker.consentID), .off)
    }
}
