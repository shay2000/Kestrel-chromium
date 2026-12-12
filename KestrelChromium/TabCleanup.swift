import Foundation

/// Batch operations only offer ordinary web tabs. Keep a selected or pinned
/// copy when deciding which exact URL duplicates may be removed.
enum TabCleanup: String, CaseIterable, Identifiable {
    case duplicates = "Duplicates"
    case inactive = "Inactive for 24 hours"
    case above = "Above this tab"
    case below = "Below this tab"
    case others = "Other tabs"

    var id: Self { self }

    func candidates(in tabs: [BrowserTab], keeping anchor: UUID, protected: Set<UUID>,
                    lastUsed: [UUID: Date], now: Date = Date()) -> [BrowserTab] {
        guard let index = tabs.firstIndex(where: { $0.id == anchor }) else { return [] }
        var seen = Set(tabs.filter { $0.id == anchor || $0.isPinned || protected.contains($0.id) }
            .map(\.urlString))
        var result: [BrowserTab] = []
        for (i, tab) in tabs.enumerated() {
            guard !tab.isPinned, !tab.isAssistant, tab.id != anchor, !protected.contains(tab.id),
                  let url = URL(string: tab.urlString), url.host != nil,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { continue }
            switch self {
            case .duplicates: guard !seen.insert(tab.urlString).inserted else { continue }
            case .inactive: guard now.timeIntervalSince(lastUsed[tab.id] ?? tab.createdAt) >= 86400 else { continue }
            case .above: guard i < index else { continue }
            case .below: guard i > index else { continue }
            case .others: break
            }
            result.append(tab)
        }
        return result
    }
}
