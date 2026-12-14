import Foundation
import NaturalLanguage
import SwiftUI

/// A local index over labels only. Deliberately has no page reader or provider.
enum TopicReview {
    struct Scope: Identifiable {
        let id = UUID()
        let group: TabGroup?
    }
    struct Page: Identifiable, Equatable, Sendable {
        let id: UUID
        let title: String
        let host: String
    }

    static func pages(_ tabs: [BrowserTab], group: UUID?, excluding: Set<UUID>) -> [Page] {
        tabs.compactMap { tab in
            guard !tab.isAssistant, !excluding.contains(tab.id), group == nil || tab.group?.id == group,
                  let url = URLNormalisation.explicitHTTPURL(from: tab.urlString),
                  url.user == nil, url.password == nil, let host = url.host,
                  !url.path.lowercased().contains("/mcp/") else { return nil }
            let label = tab.displayTitle
            let title = label.contains("://") || label.contains("?") ? host : String(label.prefix(160))
            return Page(id: tab.id, title: Redaction.redacted(title), host: host)
        }
    }

    private static func terms(_ text: String) -> Set<String> {
        let ignored: Set<String> = ["and", "the", "for", "with", "from", "your", "how", "www", "com", "this"]
        return Set(text.lowercased().split { !$0.isLetter }.filter { $0.count > 2 }.map(String.init)).subtracting(ignored)
    }

    static func summary(_ pages: [Page]) -> String {
        guard !pages.isEmpty else { return "No included web pages" }
        let sites = Set(pages.map(\.host)).count
        let counts = pages.flatMap { terms($0.title) }.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        let topics = counts.keys.sorted {
            counts[$0] == counts[$1] ? $0 < $1 : counts[$0, default: 0] > counts[$1, default: 0]
        }.prefix(4)
        let prefix = "\(pages.count) " + (pages.count == 1 ? "page" : "pages") + " across \(sites) " + (sites == 1 ? "site" : "sites")
        return topics.isEmpty ? prefix : prefix + " · " + topics.joined(separator: ", ")
    }

    static func ranked(_ pages: [Page], query: String, similarity: (String, String) -> Double?) -> [UUID] {
        let query = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        guard !query.isEmpty else { return pages.map(\.id) }
        let keywords = terms(query)
        var scores = [(Int, Double)]()
        for (index, page) in pages.enumerated() {
            let label = page.title + " " + page.host
            if label.localizedCaseInsensitiveContains(query) {
                scores.append((index, 3))
            } else if !keywords.isDisjoint(with: terms(label)) {
                scores.append((index, 2))
            } else if query.count >= 3, let score = similarity(query, page.title), score.isFinite, score >= 0.55 {
                scores.append((index, min(score, 1)))
            }
        }
        scores.sort { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        return scores.map { pages[$0.0].id }
    }
}

private actor TopicLookup {
    static let shared = TopicLookup()
    private lazy var embedding = NLEmbedding.sentenceEmbedding(for: .english)

    func matches(_ pages: [TopicReview.Page], query: String) -> ([UUID], Bool) {
        let model = embedding
        var checked = 0
        let ids = TopicReview.ranked(pages, query: query) { phrase, title in
            guard !Task.isCancelled, let model, checked < 200 else { return nil }
            checked += 1
            return 1 - model.distance(between: phrase, and: title)
        }
        return (ids, model != nil)
    }
}

struct TopicReviewSheet: View {
    @ObservedObject var tabs: TabStore
    let scope: TopicReview.Scope
    @Environment(\.dismiss) private var dismiss
    @State private var excluded = Set<UUID>()
    @State private var selected: [UUID: String] = [:]
    @State private var query = ""
    @State private var matches = [UUID]()
    @State private var semantic = false
    @State private var cleanup = false

    private struct Search: Equatable {
        let pages: [TopicReview.Page]
        let query: String
    }

    var body: some View {
        let all = TopicReview.pages(tabs.tabs, group: scope.group?.id, excluding: Set([tabs.previewID].compactMap { $0 }))
        let included = all.filter { !excluded.contains($0.id) }
        let lookup = Search(pages: included, query: query)
        let index = Dictionary(uniqueKeysWithValues: included.map { ($0.id, $0) })
        let duplicates = Set(tabs.cleanupCandidates(.duplicates, keeping: tabs.selectedID).map(\.id))
        let inactive = Set(tabs.cleanupCandidates(.inactive, keeping: tabs.selectedID).map(\.id))
        let suggestions = tabs.tabs.filter { index[$0.id] != nil && (duplicates.contains($0.id) || inactive.contains($0.id)) }
        let approved = suggestions.filter { selected[$0.id] == $0.urlString }
        VStack(alignment: .leading, spacing: 12) {
            Text(scope.group?.name ?? "Workspace tabs").font(.title2.bold()).lineLimit(1)
            Text(TopicReview.summary(included)).lineLimit(2)
            Text("Only titles and sites are used on this Mac. No page content or prompts go to a provider.")
                .font(.callout).foregroundStyle(.secondary)
            Picker("Review", selection: $cleanup) {
                Text("Find tabs").tag(false)
                Text("Suggested cleanup (\(suggestions.count))").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if cleanup {
                List(suggestions) { tab in
                    Toggle(isOn: Binding(get: { selected[tab.id] == tab.urlString },
                        set: { selected[tab.id] = $0 ? tab.urlString : nil })) {
                        Text(index[tab.id]?.title ?? "").lineLimit(1)
                        Text(duplicates.contains(tab.id) ? "Duplicate address" : "Inactive for 24 hours").font(KestrelTypography.chromeDetail)
                    }
                }
                .overlay { if suggestions.isEmpty { Text("No cleanup suggestions") } }
                Text("Review up to 20. Undo Cleanup restores addresses in the Tabs menu.").font(KestrelTypography.chromeDetail)
            } else {
                TextField(semantic ? "Find by title, site or related meaning" : "Find by title or site", text: $query)
                    .textFieldStyle(.roundedBorder)
                List(query.isEmpty ? all : matches.compactMap { index[$0] }) { page in
                    HStack {
                        Toggle("Include", isOn: Binding(get: { !excluded.contains(page.id) },
                            set: { enabled in
                                if enabled { excluded.remove(page.id) } else { excluded.insert(page.id); selected[page.id] = nil }
                            })).labelsHidden().accessibilityLabel("Include " + page.title)
                        Button {
                            dismiss()
                            tabs.select(id: page.id)
                        } label: {
                            VStack(alignment: .leading) {
                                Text(page.title).lineLimit(1)
                                Text(page.host).foregroundStyle(ChromeInk.supporting).font(KestrelTypography.chromeDetail)
                            }
                        }.buttonStyle(.plain)
                    }
                }
                Text("Uncheck a page to exclude it from this review. Clear the search to see all pages.").font(KestrelTypography.chromeDetail)
            }
            HStack {
                if tabs.canUndoCleanup { Button("Undo Cleanup") { tabs.undoCleanup() } }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                if cleanup {
                    Button("Close selected (\(approved.count))") {
                        dismiss()
                        tabs.cleanUp(approved)
                    }.disabled(approved.isEmpty || approved.count > 20 || tabs.cleanupInProgress)
                }
            }
        }
        .padding(20).frame(width: 520, height: 460)
        .task(id: lookup) {
            matches = []
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 160_000_000) }
            guard !Task.isCancelled else { return }
            let result = await TopicLookup.shared.matches(lookup.pages, query: lookup.query)
            guard !Task.isCancelled else { return }
            (matches, semantic) = result
        }
    }
}
