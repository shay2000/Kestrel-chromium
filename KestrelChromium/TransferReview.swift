import SwiftUI

@MainActor
struct TransferReceipt {
    let store: TabStore
    let workspace: UUID
    let bookmarks: [BrowserBookmark]
    let history: [BrowserBookmark]
    let tabs: [BrowserTab]

    var count: Int { bookmarks.count + history.count + tabs.count }

    func undo(settings: AppSettings) -> String {
        settings.undoLinks(bookmarks, history: history)
        let removed = store.undoTransfer(tabs)
        return "Reversed the import. Opened or changed items were kept. Removed \(removed) tabs."
    }
}

struct TransferReview: View {
    let source: BrowserTransfer
    @ObservedObject var settings: AppSettings
    @ObservedObject var store: TabStore
    let complete: (TransferReceipt) -> Void
    @State private var selected: Set<BrowserTransfer.Field> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let plan = source.review(bookmarks: settings.bookmarks, history: settings.importedHistory,
                                 tabs: store.tabs, selected: selected)
        VStack(alignment: .leading, spacing: 14) {
            Text("Review import").font(.title2.bold())
            Text("Choose what to add. Tabs stay in the background. History links appear in local suggestions only.")
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(BrowserTransfer.Field.allCases, id: \.self) { field in
                        let pages = plan.pages[field] ?? []
                        let duplicates = plan.conflicts[field] ?? 0
                        Toggle("\(field.label) · \(pages.count) new · \(duplicates) duplicate\(duplicates == 1 ? "" : "s")", isOn: Binding(
                            get: { selected.contains(field) },
                            set: { enabled in
                                if enabled { selected.insert(field) } else { selected.remove(field) }
                            }))
                            .disabled(pages.isEmpty && !selected.contains(field))
                        if !pages.isEmpty {
                            DisclosureGroup("Preview \(field.label.lowercased())") {
                                LazyVStack(alignment: .leading) {
                                    ForEach(pages) { page in
                                        Text(verbatim: page.urlString).lineLimit(1).truncationMode(.middle)
                                    }
                                }.font(KestrelTypography.chromeDetail)
                            }
                        }
                    }
                }.padding(4)
            }.frame(height: 186)
            Text("\(plan.excluded) excluded by safety or capacity limits. Passwords and cookies are unsupported. Undo is available in General for the latest import during this session.")
                .foregroundStyle(.secondary).font(.callout)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Import selected") {
                    func links(_ field: BrowserTransfer.Field) -> [BrowserBookmark] {
                        selected.contains(field) ? plan.pages[field] ?? [] : []
                    }
                    let receipt = TransferReceipt(store: store, workspace: store.workspaceID,
                        bookmarks: links(.bookmarks), history: links(.history),
                        tabs: BrowserTransfer.tabs(links(.pins), pinned: true) + BrowserTransfer.tabs(links(.tabs), pinned: false))
                    settings.importBookmarks(receipt.bookmarks)
                    settings.addHistoryLinks(receipt.history)
                    store.applyTransfer(receipt.tabs)
                    complete(receipt)
                    dismiss()
                }.disabled(!selected.contains { plan.pages[$0]?.isEmpty == false })
            }
        }.padding(24).frame(width: 470)
    }
}
