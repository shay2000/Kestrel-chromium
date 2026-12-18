import CryptoKit
import Foundation
import XCTest

extension BookmarkSyncModelTests {
    private func withDevices(_ body: (BookmarkRelay, SymmetricKey, BookmarkDevice, BookmarkDevice, BookmarkDevice) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let ids = [UUID(), UUID(), UUID()]
        let relay = BookmarkRelay(Set(ids))
        let stores = try ids.map { id in
            try BookmarkDevice(BookmarkDisk(file: root.appendingPathComponent(id.uuidString),
                                            key: SymmetricKey(size: .bits256), device: id,
                                            vault: relay.generation.vault), generation: relay.generation)
        }
        try body(relay, SymmetricKey(size: .bits256), stores[0], stores[1], stores[2])
    }

    func testQuitBeforeSendAndAfterDeliveryRetriesOnlyOneOperation() throws {
        try withDevices { relay, key, a, b, _ in
            let id = UUID()
            let title = "Synthetic offline station"
            try a.edit(id, .title, title, key: key)
            XCTAssertNil(try Data(contentsOf: a.disk.file).range(of: Data(title.utf8)))
            let staged = try BookmarkDevice(a.disk, generation: relay.generation)
            XCTAssertEqual(staged.state.replica.values(id, .title), [title])
            let packet = try XCTUnwrap(staged.state.pending.first)
            try relay.send(packet, from: staged.id)
            let restarted = try BookmarkDevice(a.disk, generation: relay.generation)
            try restarted.sync(relay, key: key)
            XCTAssertEqual(relay.packets, [packet])
            XCTAssertTrue(try a.disk.load().pending.isEmpty)
            try b.sync(relay, key: key)
            try b.sync(relay, key: key)
            XCTAssertEqual(b.state.replica.values(id, .title), [title])
            XCTAssertEqual(b.state.replica.clock[a.id], 1)
        }
    }

    func testOfflineBackoffSurvivesRestartAndDisablingStopsTraffic() throws {
        try withDevices { relay, key, a, _, _ in
            let id = UUID()
            try a.edit(id, .title, "Lake", key: key)
            relay.offline.insert(a.id)
            var device = a
            var now = 0
            for delay in [1, 2, 4, 8, 16, 32, 60, 60] {
                XCTAssertThrowsError(try device.sync(relay, key: key, now: now))
                device = try BookmarkDevice(a.disk, generation: relay.generation)
                XCTAssertEqual(device.state.retryAt, now + delay)
                XCTAssertEqual(device.state.pending.count, 1)
                let requests = relay.requests
                try device.sync(relay, key: key, now: now + delay - 1)
                XCTAssertEqual(relay.requests, requests)
                now += delay
            }
            relay.offline.remove(a.id)
            try device.sync(relay, key: key, now: now)
            XCTAssertEqual(device.state.delay, 1)
            try device.edit(id, .tags, "local", key: key)
            try device.disable()
            let requests = relay.requests
            let local = try BookmarkDevice(a.disk, generation: relay.generation)
            try local.edit(id, .title, "Lake walk", key: key)
            try local.sync(relay, key: key, now: now + 60)
            XCTAssertEqual(relay.requests, requests)
            XCTAssertTrue(local.state.pending.isEmpty)
            XCTAssertEqual(local.state.replica.values(id, .tags), ["local"])
            XCTAssertEqual(local.state.replica.values(id, .title), ["Lake walk"])
        }
    }

    func testPartitionAndConcurrentDeletionInBothDeliveryOrders() throws {
        for reverse in [false, true] {
            try withDevices { relay, key, a, b, c in
                let id = UUID()
                try a.edit(id, .title, "Old", key: key)
                for peer in [a, b, c] { try peer.sync(relay, key: key) }
                relay.offline = [b.id, c.id]
                try a.edit(id, .title, "Station", key: key)
                try a.sync(relay, key: key)
                try b.edit(id, .tags, "rail", key: key)
                try b.edit(id, .position, "2", key: key)
                try c.edit(id, .title, "Central", key: key)
                try c.edit(id, .deleted, "yes", key: key)
                for peer in [b, c] { XCTAssertThrowsError(try peer.sync(relay, key: key)) }
                relay.offline = []
                for peer in (reverse ? [c, b] : [b, c]) { try peer.sync(relay, key: key, now: 1) }
                for peer in [a, b, c] {
                    try peer.sync(relay, key: key, now: 1)
                    let model = try peer.disk.load().replica
                    XCTAssertEqual(model.values(id, .title), ["Central", "Station"])
                    XCTAssertEqual(model.values(id, .tags), ["rail"])
                    XCTAssertEqual(model.values(id, .position), ["2"])
                    XCTAssertTrue(model.needsRestoreDecision(id))
                }
                try a.edit(id, .deleted, "no", key: key)
                try a.edit(id, .title, "Central Station", key: key)
                for peer in [a, b, c] {
                    try peer.sync(relay, key: key)
                    XCTAssertFalse(peer.state.replica.needsRestoreDecision(id))
                    XCTAssertEqual(peer.state.replica.values(id, .title), ["Central Station"])
                }
            }
        }
    }

    func testInvalidBatchDoesNotPartiallyApplyOrReplaceTheStore() throws {
        try withDevices { relay, key, a, b, _ in
            let id = UUID()
            try a.edit(id, .title, "Station", key: key)
            try a.edit(id, .tags, "travel", key: key)
            try a.sync(relay, key: key)
            let initial = try Data(contentsOf: b.disk.file)
            let first = relay.packets[0]
            var last = relay.packets[1]
            last.record = UUID()
            XCTAssertThrowsError(try b.ingest([first, last], key: key))
            last = relay.packets[1]
            last.ciphertext[0] ^= 1
            XCTAssertThrowsError(try b.ingest([first, last], key: key))
            XCTAssertThrowsError(try relay.send(last, from: a.id))
            XCTAssertThrowsError(try relay.send(first, from: b.id))
            XCTAssertThrowsError(try b.ingest([first], key: SymmetricKey(size: .bits256)))
            XCTAssertTrue(b.state.replica.changes.isEmpty)
            XCTAssertEqual(try Data(contentsOf: b.disk.file), initial)
            let wrong = BookmarkDisk(file: b.disk.file, key: SymmetricKey(size: .bits256),
                                     device: b.id, vault: relay.generation.vault)
            XCTAssertThrowsError(try BookmarkDevice(wrong, generation: relay.generation))
            XCTAssertEqual(try Data(contentsOf: b.disk.file), initial)
        }
    }

    func testRevocationCompactionRecoveryAndStaleDevice() throws {
        try withDevices { relay, old, a, b, c in
            let deleted = UUID(), kept = UUID()
            let rotated = SymmetricKey(size: .bits256)
            let recovery = SymmetricKey(size: .bits256)
            try a.edit(deleted, .title, "Hill", key: old)
            try a.edit(kept, .title, "Orchard", key: old)
            for peer in [a, b, c] { try peer.sync(relay, key: old) }
            let stale = relay.packets[0]
            try b.edit(deleted, .title, "Hilltop", key: old)
            try a.edit(deleted, .deleted, "yes", key: old)
            try a.sync(relay, key: old)
            let checkpoint = try BookmarkCheckpoint(a.state, rotated: rotated, recovery: recovery)
            relay.revoke(b.id)
            XCTAssertThrowsError(try relay.advance(to: checkpoint))
            XCTAssertEqual(relay.generation.number, 1)
            try c.sync(relay, key: old)
            try relay.advance(to: checkpoint)
            XCTAssertThrowsError(try b.sync(relay, key: old))
            XCTAssertThrowsError(try relay.download(for: b.id, generation: relay.generation))
            XCTAssertThrowsError(try c.sync(relay, key: old))
            XCTAssertThrowsError(try relay.send(stale, from: a.id))
            XCTAssertThrowsError(try checkpoint.recover(using: old))
            let recovered = try checkpoint.recover(using: recovery)
            let cleanDisk = BookmarkDisk(file: a.disk.file.deletingLastPathComponent().appendingPathComponent("clean"),
                                         key: SymmetricKey(size: .bits256), device: UUID(), vault: relay.generation.vault)
            let clean = try BookmarkDevice(cleanDisk, generation: relay.generation)
            XCTAssertThrowsError(try clean.edit(kept, .title, "Too early", key: recovered))
            var broken = checkpoint
            broken.sealedReplica[0] ^= 1
            XCTAssertThrowsError(try clean.install(broken, current: relay.generation, key: recovered))
            XCTAssertTrue(try cleanDisk.load().replica.changes.isEmpty)
            try clean.install(checkpoint, current: relay.generation, key: recovered)
            XCTAssertEqual(clean.state.replica.values(kept, .title), ["Orchard"])
            XCTAssertTrue(clean.state.replica.values(deleted, .title).isEmpty)
            XCTAssertThrowsError(try clean.install(checkpoint, current: relay.generation, key: recovered))
            for peer in [a, c] {
                try peer.install(checkpoint, current: relay.generation, key: rotated)
                XCTAssertThrowsError(try peer.ingest([stale], key: old))
                XCTAssertTrue(peer.state.replica.changes.allSatisfy { $0.record != deleted })
            }
            try a.edit(kept, .title, "Grove", key: rotated)
            try a.sync(relay, key: rotated)
            let update = try XCTUnwrap(relay.packets.first)
            XCTAssertThrowsError(try update.open(old))
            XCTAssertThrowsError(try relay.send(update, from: b.id))
            try c.sync(relay, key: rotated)
            XCTAssertEqual(c.state.replica.values(kept, .title), ["Grove"])
            XCTAssertEqual(b.state.replica.values(kept, .title), ["Orchard"])
        }
    }
}
