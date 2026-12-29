import Foundation

struct BrowserWorkspace: Codable, Identifiable, Equatable, Sendable {
    enum Tint: String, CaseIterable, Codable, Sendable {
        case blue, teal, orange, purple, pink, green
    }
    let id: UUID
    var name: String
    var tint: Tint
    static let primary = BrowserWorkspace(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                                          name: "Home", tint: .blue)
    static let limit = 12
    static let key = "kestrel.workspaces.v1"
}

/// One horizontal gesture advances at most one page. Ignore momentum in
/// the AppKit adapter and lock vertical scrolls until the next gesture.
struct WorkspaceSwipe {
    private var x = 0.0
    private var y = 0.0
    private var finished = false

    mutating func step(dx: Double, dy: Double) -> Int? {
        guard !finished else { return nil }
        x += dx
        y += dy
        if abs(y) >= 10 && abs(y) >= abs(x) { finished = true }
        guard !finished, abs(x) >= 32, abs(x) > 1.5 * abs(y) else { return nil }
        finished = true
        return x < 0 ? 1 : -1
    }

    static func dots(count: Int, selected: Int, capacity: Int) -> Range<Int> {
        let size = min(count, capacity)
        let start = min(max(selected - size / 2, 0), count - size)
        return start..<(start + size)
    }
}

struct WorkspacePages {
    var collection = TabCollection(tabs: [BrowserTab()])
    var splits: [BrowserSplit] = []
    var sidebar = true
}

/// Only workspace preferences and explicit pins survive opting out of
/// session restore. The primary window retains the old 1.0.5 archive format.
struct WorkspaceArchive: Codable {
    struct Entry: Codable {
        let workspace: BrowserWorkspace
        let pins: Data?
        let session: Data?
    }

    let selected: UUID
    let entries: [Entry]
    static let limit = 14 * 1024 * 1024

    static func encode(_ workspaces: [BrowserWorkspace], selected: UUID,
                       pages: [UUID: WorkspacePages], restore: Bool, preview: UUID? = nil) -> Data? {
        guard workspaces.count <= BrowserWorkspace.limit else { return nil }
        let entries = workspaces.map { workspace -> Entry in
            guard workspace.id != BrowserWorkspace.primary.id, let state = pages[workspace.id] else {
                return Entry(workspace: workspace, pins: nil, session: nil)
            }
            let pins = PinnedTabArchive.encode(state.collection.tabs)
            let session = restore ? BrowserSession.encode(collection: state.collection, splits: state.splits,
                                                          sidebar: state.sidebar, preview: preview) : nil
            return Entry(workspace: workspace, pins: pins, session: session)
        }
        let archive = Self(selected: selected, entries: entries)
        // flushSession compares encoded bytes before writing to UserDefaults.
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(archive), data.count <= limit else { return nil }
        return data
    }

    static func decode(_ data: Data?, home: WorkspacePages, restore: Bool)
        -> ([BrowserWorkspace], UUID, [UUID: WorkspacePages])? {
        guard let data, data.count <= limit,
              let archive = try? JSONDecoder().decode(Self.self, from: data),
              archive.entries.first?.workspace.id == BrowserWorkspace.primary.id,
              archive.entries.count <= BrowserWorkspace.limit else { return nil }
        var pages = [BrowserWorkspace.primary.id: home]
        var known = Set(home.collection.tabs.map(\.id))
        var spaces: [BrowserWorkspace] = []
        for entry in archive.entries {
            let workspace = entry.workspace
            guard !workspace.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  workspace.name.count <= 36, !spaces.contains(where: { $0.id == workspace.id }) else { return nil }
            spaces.append(workspace)
            if workspace.id == BrowserWorkspace.primary.id { continue }
            let pins = PinnedTabArchive.decode(entry.pins)
            let state: WorkspacePages
            if restore, let saved = BrowserSession.restore(entry.session, pins: pins) {
                state = WorkspacePages(collection: saved.0, splits: saved.1, sidebar: saved.2)
            } else {
                let blank = BrowserTab()
                state = WorkspacePages(collection: TabCollection(tabs: pins + [blank], selectedID: blank.id))
            }
            for tab in state.collection.tabs where !known.insert(tab.id).inserted { return nil }
            pages[workspace.id] = state
        }
        guard pages[archive.selected] != nil else { return nil }
        return (spaces, archive.selected, pages)
    }
}
