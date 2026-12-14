#if canImport(CefSwiftUI)
import SwiftUI
import SQLite3

enum LibraryMode: String, Identifiable {
    case tabs, history
    var id: String { rawValue }
}

struct TabDestination: Identifiable {
    let owner: ObjectIdentifier
    let number: Int
    let workspace: BrowserWorkspace?
    let tab: BrowserTab
    var id: String { "\(owner)-\(tab.id)" }
    var location: String { "Window \(number) · " + (workspace?.name ?? "Recently closed") }
    func matches(_ text: String) -> Bool {
        text.isEmpty || [tab.displayTitle, tab.urlString, location].contains { $0.localizedCaseInsensitiveContains(text) }
    }
}

struct HistoryVisit: Identifiable, Sendable {
    let id: Int64
    let title: String
    let url: URL
    let time: Date

    static func forDay(_ date: Date, query: String, file: URL? = nil) -> [Self] {
        guard let day = Calendar.current.dateInterval(of: .day, for: date),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return [] }
        let path = file ?? BrowserProfile.chromiumRoot(support).appendingPathComponent("Default/History")
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(path.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        let sql = """
        SELECT v.id,u.url,u.title,v.visit_time FROM visits v JOIN urls u ON v.url=u.id
        WHERE u.hidden=0 AND v.visit_time>=? AND v.visit_time<? ORDER BY v.visit_time DESC
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        let epoch = 11644473600.0
        for (index, boundary) in [day.start, day.end].enumerated() {
            sqlite3_bind_int64(stmt, Int32(index + 1), Int64((boundary.timeIntervalSince1970 + epoch) * 1e6))
        }
        var rows: [Self] = []
        while !Task.isCancelled, rows.count < 500, sqlite3_step(stmt) == SQLITE_ROW {
            guard sqlite3_column_bytes(stmt, 1) <= 8192, sqlite3_column_bytes(stmt, 2) <= 4096,
                  let raw = sqlite3_column_text(stmt, 1), let label = sqlite3_column_text(stmt, 2),
                  let url = URLNormalisation.explicitHTTPURL(from: String(cString: raw)),
                  url.user == nil, url.password == nil, !url.path.lowercased().contains("/mcp/") else { continue }
            let title = String(cString: label)
            guard query.isEmpty || title.localizedCaseInsensitiveContains(query)
                || (url.host ?? "").localizedCaseInsensitiveContains(query) else { continue }
            let time = Date(timeIntervalSince1970: Double(sqlite3_column_int64(stmt, 3)) / 1e6 - epoch)
            rows.append(Self(id: sqlite3_column_int64(stmt, 0), title: title, url: url, time: time))
        }
        return rows
    }
}

struct BrowserLibrary: View {
    let windows: BrowserWindows
    let tabs: TabStore
    let mode: LibraryMode
    @State private var query = ""
    @State private var day = Date()
    @State private var visits: [HistoryVisit] = []
    @State private var candidates: [TabDestination] = []
    @State private var error: String?
    @State private var cursor = 0
    @State private var loading = false
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss
    private var matches: [TabDestination] { candidates.filter { $0.matches(query) } }

    private func move(_ delta: Int) -> KeyPress.Result {
        let count = mode == .tabs ? matches.count : visits.count
        guard count > 0 else { return .ignored }
        cursor = min(count - 1, max(0, cursor + delta))
        return .handled
    }

    private func open(_ visit: HistoryVisit) {
        dismiss()
        tabs.open(url: visit.url)
    }

    var body: some View {
        let choices = matches
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(mode == .tabs ? "Search tabs" : "History by date").font(.title2.bold())
                Spacer()
                if mode == .history {
                    DatePicker("Date", selection: $day, in: ...Date(), displayedComponents: .date)
                        .fixedSize()
                }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField(mode == .tabs ? "Title, address or workspace" : "Title or domain", text: $query)
                .focused($focused).textFieldStyle(.roundedBorder)
                .onChange(of: query) { cursor = 0; error = nil }
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(.upArrow) { move(-1) }
                .onSubmit {
                    if mode == .tabs, choices.indices.contains(cursor) { select(choices[cursor]) }
                    if mode == .history, visits.indices.contains(cursor) { open(visits[cursor]) }
                }
            if let error { Text(error).foregroundStyle(ChromeInk.warning) }
            if mode == .tabs {
                ScrollViewReader { proxy in
                    List(choices) { item in
                        Button { select(item) } label: {
                            row(item.tab.displayTitle, detail: item.location, site: URL(string: item.tab.urlString)?.host)
                        }.buttonStyle(.plain)
                            .listRowBackground(highlight(choices.indices.contains(cursor) && item.id == choices[cursor].id))
                    }.overlay { if choices.isEmpty { Text("No matching tabs") } }
                        .onChange(of: cursor) { if choices.indices.contains(cursor) { proxy.scrollTo(choices[cursor].id) } }
                }
            } else {
                ScrollViewReader { proxy in
                    List(visits) { visit in
                        Button { open(visit) } label: {
                            row(visit.title, detail: visit.time.formatted(date: .omitted, time: .shortened), site: visit.url.host)
                        }.buttonStyle(.plain)
                            .listRowBackground(highlight(visits.indices.contains(cursor) && visit.id == visits[cursor].id))
                    }.overlay {
                        if loading { ProgressView().controlSize(.small) }
                        else if visits.isEmpty { Text("No matching visits") }
                    }.onChange(of: cursor) { if visits.indices.contains(cursor) { proxy.scrollTo(visits[cursor].id) } }
                }
                HStack {
                    Text("Up to 500 visits from this profile.").font(KestrelTypography.chromeDetail)
                    Spacer()
                    Button("Manage or delete visits…") {
                        dismiss()
                        tabs.openChromiumPage("chrome://history")
                    }
                }
            }
        }
        .padding(18).frame(width: 550, height: 420)
        .onAppear { focused = true; if mode == .tabs { candidates = windows.destinations() } }
        .task(id: Search(day: day, query: query)) {
            guard mode == .history else { return }
            loading = true
            cursor = 0
            visits = []
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .userInitiated) { [day, query] in
                HistoryVisit.forDay(day, query: query)
            }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if !Task.isCancelled { visits = result; loading = false }
        }
    }

    private struct Search: Equatable { let day: Date; let query: String }

    private func highlight(_ selected: Bool) -> Color {
        selected && focused ? Color.accentColor.opacity(0.16) : .clear
    }

    private func row(_ title: String, detail: String, site: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.isEmpty ? site ?? "New Tab" : title).font(KestrelTypography.chromeLabel)
            Text([detail, site].compactMap { $0 }.joined(separator: " · "))
                .font(KestrelTypography.chromeDetail).foregroundStyle(ChromeInk.supporting)
        }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3).contentShape(Rectangle())
    }

    private func select(_ item: TabDestination) {
        guard windows.activate(item) else {
            candidates = windows.destinations()
            error = "This tab is unavailable. Close any open preview and try again."
            return
        }
        dismiss()
    }
}
#endif
