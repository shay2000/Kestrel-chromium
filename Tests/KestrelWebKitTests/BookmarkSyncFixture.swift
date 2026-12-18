import CryptoKit
import Foundation

// Disposable test vault only. The simulated channel supplies the caller's
// authenticated identity. The relay never receives a decryption key.
enum SyncFailure: Error { case denied, offline, stale, invalid, pending }

struct SyncGeneration: Equatable, Codable {
    let vault: UUID
    let number: Int

    func context(_ purpose: String) -> Data {
        Data("bookmarks/1/\(vault)/\(number)/\(purpose)".utf8)
    }
}

struct SyncPacket: Codable, Equatable {
    let id: UUID
    let sender: UUID
    var record: UUID
    var generation: SyncGeneration
    var ciphertext: Data

    private var context: Data { generation.context("edit/\(sender)/\(record)/\(id)") }

    init(_ edit: BookmarkReplica.Change, sender: UUID, generation: SyncGeneration, key: SymmetricKey) throws {
        id = UUID()
        self.sender = sender
        record = edit.record
        self.generation = generation
        ciphertext = Data()
        ciphertext = try AES.GCM.seal(JSONEncoder().encode(edit), using: key, authenticating: context).combined!
    }

    func open(_ key: SymmetricKey) throws -> BookmarkReplica.Change {
        let bytes = try AES.GCM.open(AES.GCM.SealedBox(combined: ciphertext), using: key, authenticating: context)
        let edit = try JSONDecoder().decode(BookmarkReplica.Change.self, from: bytes)
        guard edit.record == record, edit.version[sender] != nil else { throw SyncFailure.invalid }
        return edit
    }
}

final class BookmarkRelay {
    private(set) var generation = SyncGeneration(vault: UUID(), number: 1)
    private(set) var packets: [SyncPacket] = []
    private var members: Set<UUID>
    private var acknowledgements: [UUID: Set<UUID>] = [:]
    private(set) var requests = 0
    var offline: Set<UUID> = []

    init(_ members: Set<UUID>) { self.members = members }

    private func check(_ caller: UUID, _ version: SyncGeneration) throws {
        requests += 1
        guard members.contains(caller) else { throw SyncFailure.denied }
        guard version == generation else { throw SyncFailure.stale }
        guard !offline.contains(caller) else { throw SyncFailure.offline }
    }

    func send(_ packet: SyncPacket, from caller: UUID) throws {
        try check(caller, packet.generation)
        guard packet.sender == caller else { throw SyncFailure.denied }
        if let previous = packets.first(where: { $0.id == packet.id }) {
            guard previous == packet else { throw SyncFailure.invalid }
            return // Lost acknowledgement. The durable packet is byte-identical.
        }
        packets.append(packet)
    }

    func download(for caller: UUID, generation: SyncGeneration) throws -> [SyncPacket] {
        try check(caller, generation)
        return packets
    }

    func acknowledge(_ ids: Set<UUID>, from caller: UUID, generation: SyncGeneration) throws {
        try check(caller, generation)
        acknowledgements[caller] = ids
    }

    func revoke(_ device: UUID) { members.remove(device) }

    // The fixture pauses writers at this barrier. A new edit invalidates
    // earlier acknowledgements because their sets lack its packet ID.
    func advance(to checkpoint: BookmarkCheckpoint) throws {
        let next = checkpoint.generation
        guard next.vault == generation.vault, next.number == generation.number + 1 else { throw SyncFailure.stale }
        let ids = Set(packets.map(\.id))
        guard checkpoint.covered == ids, !members.isEmpty, members.allSatisfy({ acknowledgements[$0] == ids }) else { throw SyncFailure.pending }
        generation = next
        packets.removeAll()
        acknowledgements.removeAll()
    }
}

struct BookmarkDisk {
    let file: URL
    let key: SymmetricKey
    let device: UUID
    let vault: UUID
    private var context: Data { Data("local/1/\(vault)/\(device)".utf8) }

    func save(_ state: BookmarkDevice.State) throws {
        let box = try AES.GCM.seal(JSONEncoder().encode(state), using: key, authenticating: context)
        try box.combined!.write(to: file, options: .atomic)
    }

    func load() throws -> BookmarkDevice.State {
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: file))
        let bytes = try AES.GCM.open(box, using: key, authenticating: context)
        return try JSONDecoder().decode(BookmarkDevice.State.self, from: bytes)
    }
}

final class BookmarkDevice {
    struct State: Codable {
        var replica: BookmarkReplica
        var generation: SyncGeneration
        var pending: [SyncPacket] = []
        var seen: Set<UUID> = []
        var enabled = true
        var retryAt: Int = 0
        var delay = 1
    }

    let disk: BookmarkDisk
    private(set) var state: State
    var id: UUID { disk.device }

    init(_ disk: BookmarkDisk, generation: SyncGeneration) throws {
        self.disk = disk
        guard disk.vault == generation.vault else { throw SyncFailure.invalid }
        if FileManager.default.fileExists(atPath: disk.file.path) {
            state = try disk.load()
        } else {
            // A new store must install the current baseline before reading deltas.
            let initial = generation.number == 1 ? generation : SyncGeneration(vault: disk.vault, number: 0)
            state = State(replica: BookmarkReplica(disk.device), generation: initial)
            try disk.save(state)
        }
    }

    private func commit(_ next: State) throws {
        try disk.save(next)
        state = next
    }

    func edit(_ record: UUID, _ field: BookmarkReplica.Field, _ value: String, key: SymmetricKey) throws {
        var next = state
        guard next.generation.number > 0 else { throw SyncFailure.stale }
        let change = next.replica.write(record, field, value)
        if next.enabled {
            next.pending.append(try SyncPacket(change, sender: id, generation: next.generation, key: key))
        }
        try commit(next)
    }

    func disable() throws {
        var next = state
        next.enabled = false
        next.pending.removeAll()
        try commit(next)
    }

    func ingest(_ packets: [SyncPacket], key: SymmetricKey) throws {
        guard state.enabled else { throw SyncFailure.denied }
        var next = state
        for packet in packets {
            guard packet.generation == next.generation else { throw SyncFailure.stale }
            let change = try packet.open(key)
            if next.seen.insert(packet.id).inserted { next.replica.receive([change]) }
        }
        try commit(next)
    }

    func sync(_ relay: BookmarkRelay, key: SymmetricKey, now: Int = 0) throws {
        guard state.enabled, now >= state.retryAt else { return }
        do {
            for packet in state.pending { try relay.send(packet, from: id) }
            try ingest(relay.download(for: id, generation: state.generation), key: key)
            var next = state
            next.pending.removeAll()
            next.retryAt = 0
            next.delay = 1
            try commit(next)
            try relay.acknowledge(state.seen, from: id, generation: state.generation)
        } catch SyncFailure.offline {
            var next = state
            next.retryAt = now + next.delay
            next.delay = min(60, next.delay * 2)
            try commit(next)
            throw SyncFailure.offline
        }
    }
}

// Only an authenticated, current checkpoint may replace a clean or fully
// synchronised store. An offline device with edits needs explicit reconciliation.
struct BookmarkCheckpoint {
    let generation: SyncGeneration
    let covered: Set<UUID>
    let wrappedKey: Data
    var sealedReplica: Data

    init(_ state: BookmarkDevice.State, rotated: SymmetricKey, recovery: SymmetricKey) throws {
        guard state.enabled, state.pending.isEmpty else { throw SyncFailure.pending }
        let source = state.generation
        covered = state.seen
        let next = SyncGeneration(vault: source.vault, number: source.number + 1)
        generation = next
        var snapshot = state.replica
        snapshot.compactDeletions()
        sealedReplica = try AES.GCM.seal(JSONEncoder().encode(snapshot), using: rotated,
                                         authenticating: next.context("baseline")).combined!
        wrappedKey = try rotated.withUnsafeBytes {
            try AES.GCM.seal(Data($0), using: recovery, authenticating: next.context("recovery")).combined!
        }
    }

    func recover(using recovery: SymmetricKey) throws -> SymmetricKey {
        let clear = try AES.GCM.open(AES.GCM.SealedBox(combined: wrappedKey), using: recovery,
                                     authenticating: generation.context("recovery"))
        return SymmetricKey(data: clear)
    }
}

extension BookmarkDevice {
    func install(_ checkpoint: BookmarkCheckpoint, current: SyncGeneration, key: SymmetricKey) throws {
        guard state.enabled, state.pending.isEmpty else { throw SyncFailure.pending }
        guard current == checkpoint.generation, current.vault == disk.vault,
              state.generation.number < current.number else { throw SyncFailure.stale }
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined: checkpoint.sealedReplica), using: key,
                                    authenticating: current.context("baseline"))
        let snapshot = try JSONDecoder().decode(BookmarkReplica.self, from: data)
        try commit(State(replica: snapshot.installed(on: id), generation: current))
    }
}
