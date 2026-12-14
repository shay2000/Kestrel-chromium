import Foundation

/// Only navigation destinations and layout are restored. Pins belong to
/// PinnedTabArchive. Never serialise web views, titles, forms or chat state.
struct BrowserSession: Codable {
    static let key = "kestrel.tabs.session.v1"
    static let limit = 200
    static let byteLimit = 512 * 1024

    struct Page: Codable {
        let id: UUID
        let address: String
        var group: TabGroup? = nil
    }
    struct Pair: Codable {
        let left: UUID
        let right: UUID
        let fraction: Double
        var stacked: Bool? = nil
        var third: UUID? = nil
    }
    let pages: [Page]
    let selected: UUID?
    let pairs: [Pair]
    let sidebar: Bool

    private static func destination(_ address: String) -> URL? {
        guard address.utf8.count <= 2048,
              let url = URL(string: address),
              ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host?.lowercased(), !host.isEmpty,
              host != "localhost", !host.hasSuffix(".localhost"),
              !host.hasPrefix("127."), host != "[::1]",
              url.user == nil, url.password == nil,
              url.fragment == nil, url.query == nil,
              !url.path.lowercased().contains("/mcp/") else { return nil }
        return url
    }

    static func encode(collection: TabCollection, splits: [BrowserSplit], sidebar: Bool,
                       preview: UUID?) -> Data? {
        let selected = collection.selectedID
        let activeSplit = selected.flatMap { id in splits.first { $0.members.contains(id) } }
        let priority = Set(activeSplit?.members ?? selected.map { [$0] } ?? [])
        let candidates = collection.tabs.filter {
            !$0.isPinned && !$0.isAssistant && $0.id != preview && destination($0.urlString) != nil
        }
        let reserved = candidates.filter { priority.contains($0.id) }.count
        let pins = collection.pinnedTabs.map(\.id)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]

        // Reserve space for the focused split, then fill in rail order. Always
        // recompute references after trimming so a split never points off disk.
        func snapshot(_ count: Int) -> Data? {
            var remaining = count - reserved
            var pages = [Page]()
            for tab in candidates {
                if !priority.contains(tab.id) {
                    guard remaining > 0 else { continue }
                    remaining -= 1
                }
                pages.append(Page(id: tab.id, address: tab.urlString, group: tab.group))
            }
            let valid = Set(pages.map(\.id) + pins)
            let pairs = splits.filter { valid.contains($0.leftTabID) && valid.contains($0.rightTabID) }
                .map { Pair(left: $0.leftTabID, right: $0.rightTabID, fraction: $0.leadingFraction,
                            stacked: $0.stacked, third: $0.thirdTabID.flatMap { valid.contains($0) ? $0 : nil }) }
            let focus = selected.flatMap { valid.contains($0) ? $0 : nil }
            guard !pages.isEmpty || focus != nil || !pairs.isEmpty else { return nil }
            let archive = Self(pages: pages, selected: focus, pairs: pairs, sidebar: sidebar)
            guard let data = try? encoder.encode(archive), data.count <= byteLimit else { return nil }
            return data
        }

        let full = min(limit, candidates.count)
        if let data = snapshot(full) { return data }
        // An unusually large group name or JSON escape expansion can exhaust
        // the byte budget before the page limit. Keep the largest fitting set.
        var lower = max(1, reserved), upper = full - 1
        var best: Data?
        while lower <= upper {
            let count = (lower + upper) / 2
            if let data = snapshot(count) {
                best = data
                lower = count + 1
            } else {
                upper = count - 1
            }
        }
        return best
    }

    static func restore(_ data: Data?, pins: [BrowserTab]) -> (TabCollection, [BrowserSplit], Bool)? {
        guard let data, data.count <= byteLimit,
              let session = try? JSONDecoder().decode(Self.self, from: data),
              session.pages.count <= limit, session.pairs.count <= (limit + pins.count) / 2 else { return nil }
        var tabs = pins
        var ids = Set(pins.map(\.id))
        for page in session.pages {
            guard let url = destination(page.address), ids.insert(page.id).inserted else { continue }
            var tab = BrowserTab(id: page.id, title: url.host ?? "Tab", urlString: url.absoluteString)
            if let group = page.group {
                tab.group = TabGroup(id: group.id, name: group.name, collapsed: group.collapsed)
            }
            tabs.append(tab)
        }
        guard let selected = session.selected.flatMap({ ids.contains($0) ? $0 : nil })
                ?? tabs.first(where: { !$0.isPinned })?.id else { return nil }
        var occupied = Set<UUID>()
        var splits: [BrowserSplit] = []
        for pair in session.pairs {
            guard pair.left != pair.right, ids.contains(pair.left), ids.contains(pair.right),
                  !occupied.contains(pair.left), !occupied.contains(pair.right) else { continue }
            var split = BrowserSplit(leftTabID: pair.left, rightTabID: pair.right)
            split.resize(to: pair.fraction)
            split.stacked = pair.stacked ?? false
            if let id = pair.third, ids.contains(id), !occupied.contains(id) { split.addThird(id) }
            splits.append(split)
            occupied.formUnion(split.members)
        }
        var collection = TabCollection(tabs: tabs, selectedID: selected)
        for id in occupied { collection.leaveGroup(id) }
        collection.coalesceGroups()
        return (collection, splits, session.sidebar)
    }
}
