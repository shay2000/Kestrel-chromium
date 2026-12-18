import CryptoKit
import Foundation
import XCTest

/// Executable design checks only. No app target, network, Keychain or real bookmarks.
/// The fixture assumes an authenticated device channel. A group key alone
/// cannot establish which enrolled device made a write.
struct BookmarkReplica: Codable {
    enum Field: String, Codable { case title, address, tags, position, deleted }
    struct Change: Codable, Equatable {
        let record: UUID
        let field: Field
        let value: String
        let version: [UUID: Int]

        func succeeds(_ old: Change) -> Bool {
            version != old.version && old.version.allSatisfy { version[$0.key, default: 0] >= $0.value }
        }
    }

    let device: UUID
    private(set) var clock: [UUID: Int] = [:]
    private(set) var changes: [Change] = []

    init(_ device: UUID = UUID()) { self.device = device }

    func installed(on device: UUID) -> BookmarkReplica {
        var copy = BookmarkReplica(device)
        copy.clock = clock
        copy.changes = changes
        return copy
    }

    @discardableResult
    mutating func write(_ record: UUID, _ field: Field, _ value: String) -> Change {
        clock[device, default: 0] += 1
        let change = Change(record: record, field: field, value: value, version: clock)
        receive([change])
        return change
    }

    mutating func receive(_ batch: [Change]) {
        for edit in batch {
            clock.merge(edit.version, uniquingKeysWith: max)
            let same: (Change) -> Bool = { $0.record == edit.record && $0.field == edit.field }
            guard !changes.contains(where: { same($0) && ($0 == edit || $0.succeeds(edit)) }) else { continue }
            changes.removeAll { same($0) && edit.succeeds($0) }
            changes.append(edit)
        }
    }

    // Only at a fully acknowledged generation boundary. Retain the causal clock.
    mutating func compactDeletions() {
        let deleted = Set(changes.filter { $0.field == .deleted && $0.value == "yes" }.map(\.record))
        let confirmed = deleted.filter { !needsRestoreDecision($0) }
        changes.removeAll { confirmed.contains($0.record) }
    }

    func values(_ record: UUID, _ field: Field) -> [String] {
        changes.filter { $0.record == record && $0.field == field }.map(\.value).sorted()
    }

    func needsRestoreDecision(_ id: UUID) -> Bool {
        let writes = changes.filter { $0.record == id && $0.field != .deleted }
        let markers = changes.filter { $0.record == id && $0.field == .deleted }
        if Set(markers.map(\.value)).count > 1 { return true }
        return markers.contains { mark in
            mark.record == id && mark.field == .deleted && mark.value == "yes" &&
                writes.contains { !mark.succeeds($0) }
        }
    }
}

final class BookmarkSyncModelTests: XCTestCase {
    func testReconnectInEitherOrderPreservesIndependentEditsAndConflicts() throws {
        let first = UUID(), second = UUID()
        var a = BookmarkReplica(), b = BookmarkReplica(), offline = BookmarkReplica()
        a.write(first, .title, "Station")
        a.write(first, .address, "https://example.org/old")
        a.write(second, .title, "Hill")
        b.receive(a.changes)
        offline.receive(a.changes)
        let stale = offline.changes
        a.write(first, .title, "Central")
        a.write(second, .deleted, "yes")
        b.write(first, .address, "https://example.org/new")
        b.write(first, .position, "2")
        offline.write(first, .title, "Terminus")
        offline.write(second, .title, "Hilltop")

        for batches in [[a.changes, b.changes, offline.changes], [offline.changes, b.changes, a.changes]] {
            var merged = BookmarkReplica()
            for edits in batches + batches + [stale] { merged.receive(edits) }
            XCTAssertEqual(merged.values(first, .title), ["Central", "Terminus"])
            XCTAssertEqual(merged.values(first, .position), ["2"])
            XCTAssertEqual(merged.values(first, .address), ["https://example.org/new"])
            XCTAssertEqual(merged.values(second, .deleted), ["yes"])
            XCTAssertTrue(merged.needsRestoreDecision(second))
            merged.write(first, .title, "Central Station")
            merged.write(second, .deleted, "yes") // User explicitly confirms deletion.
            merged.receive(offline.changes)
            XCTAssertEqual(merged.values(first, .title), ["Central Station"])
            XCTAssertFalse(merged.needsRestoreDecision(second))
            XCTAssertEqual(merged.values(second, .deleted), ["yes"])
        }
    }

    func testRecoveryRotationAndFailedImportAreAtomic() throws {
        let recovery = SymmetricKey(size: .bits256)
        let old = SymmetricKey(size: .bits256)
        let rotated = SymmetricKey(size: .bits256)
        let vault = UUID().uuidString
        let epoch = Data((vault + "/2").utf8)
        let previous = Data((vault + "/1").utf8)
        let wrapped = try rotated.withUnsafeBytes {
            try AES.GCM.seal(Data($0), using: recovery, authenticating: epoch)
        }
        let recovered = SymmetricKey(data: try AES.GCM.open(wrapped, using: recovery, authenticating: epoch))
        XCTAssertThrowsError(try AES.GCM.open(wrapped, using: old, authenticating: epoch))
        XCTAssertThrowsError(try AES.GCM.open(wrapped, using: recovery, authenticating: previous))

        let id = UUID()
        var source = BookmarkReplica(), restored = BookmarkReplica()
        source.write(id, .title, "Orchard")
        let data = try JSONEncoder().encode(source.changes)
        let sealed = try AES.GCM.seal(data, using: rotated, authenticating: epoch)
        XCTAssertThrowsError(try AES.GCM.open(sealed, using: old, authenticating: epoch))
        func ingest(_ box: AES.GCM.SealedBox) throws {
            let clear = try AES.GCM.open(box, using: recovered, authenticating: epoch)
            let batch = try JSONDecoder().decode([BookmarkReplica.Change].self, from: clear)
            restored.receive(batch)
        }
        let stale = try AES.GCM.seal(data, using: old, authenticating: previous)
        XCTAssertThrowsError(try ingest(stale))
        var bytes = try XCTUnwrap(sealed.combined)
        bytes[bytes.startIndex] ^= 1
        XCTAssertThrowsError(try ingest(AES.GCM.SealedBox(combined: bytes)))
        let incomplete = try AES.GCM.seal(Data(data.dropLast()), using: rotated, authenticating: epoch)
        XCTAssertThrowsError(try ingest(incomplete))
        XCTAssertTrue(restored.changes.isEmpty)
        try ingest(sealed)
        XCTAssertEqual(restored.values(id, .title), ["Orchard"])
    }
}
