#if canImport(SwiftUI) && canImport(CefSwiftUI)
import SwiftUI

/// Local, request-only metadata. Never pass tool arguments or response text
/// into the timeline. Each app launch starts with an empty history.
@MainActor
final class MCPActivity: ObservableObject {
    enum State: String, Equatable {
        case received, running, succeeded, failed, declined, cancelled, skipped
        case waiting = "waiting_for_approval"

        var active: Bool { self == .received || self == .running || self == .waiting }
        var label: String { self == .waiting ? "Awaiting approval" : rawValue.capitalized }
    }

    struct Event: Identifiable {
        let id = UUID()
        let state: State
        let time = Date()
    }

    struct Entry: Identifiable {
        let id = UUID()
        let title: String
        let client: MCPClientSetup?
        let start = Date()
        var actionID: UUID?
        var events = [Event(state: .received)]
        var state: State { events.last?.state ?? .received }
        var elapsed: TimeInterval { max(0, (events.last?.time ?? start).timeIntervalSince(start)) }
    }

    @Published private(set) var entries: [Entry] = []

    @discardableResult
    func begin(_ call: KestrelMCPToolCall, client: MCPClientSetup? = nil) -> UUID {
        let title: String
        switch call.name {
        case "kestrel_get_active_tab": title = "Read tab details"
        case "kestrel_read_active_page": title = "Read page text"
        case "kestrel_get_action_status": title = "Check action status"
        case "kestrel_request_browser_action":
            switch call.action {
            case "open_url": title = "Open address"
            case "find_text": title = "Find text"
            case "click_text": title = "Click control"
            case "go_back": title = "Go back"
            case "go_forward": title = "Go forward"
            case "stop": title = "Stop loading"
            case "reload": title = "Reload page"
            default: title = "Unknown browser action"
            }
        default: title = "Unknown tool"
        }
        let entry = Entry(title: title, client: client)
        if entries.count >= 16 {
            // Frequent polling must not evict the action it is checking.
            entries.remove(at: entries.lastIndex { !$0.state.active } ?? entries.count - 1)
        }
        entries.insert(entry, at: 0)
        return entry.id
    }

    func finish(_ id: UUID, error: Bool, actionID: UUID?) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].state == .received else { return }
        var entry = entries[index]
        entry.actionID = error ? nil : actionID
        entry.events.append(Event(state: error ? .failed : (actionID == nil ? .succeeded : .waiting)))
        entries[index] = entry
    }

    func update(_ actionID: UUID, status: String) {
        guard let state = State(rawValue: status), state != .received, state != .waiting,
              let index = entries.firstIndex(where: { $0.actionID == actionID }),
              entries[index].state.active, entries[index].state != state else { return }
        entries[index].events.append(Event(state: state))
    }

    func clear() { entries.removeAll() }

    func matches(_ entry: Entry, query: String) -> Bool {
        let labels = [entry.title, entry.client?.rawValue ?? ""] + entry.events.map { $0.state.label }
        return query.split(whereSeparator: { $0.isWhitespace }).allSatisfy { term in
            labels.contains { $0.localizedCaseInsensitiveContains(String(term)) }
        }
    }
}

struct MCPActivityView: View {
    @ObservedObject var activity: MCPActivity
    @State private var query = ""
    @State private var filter = Filter.all
    @State private var client: MCPClientSetup?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Filter: String, CaseIterable {
        case all = "All", active = "Active", done = "Succeeded", stopped = "Other outcomes"
        func matches(_ state: MCPActivity.State) -> Bool {
            switch self {
            case .all: true
            case .active: state.active
            case .done: state == .succeeded
            case .stopped: !state.active && state != .succeeded
            }
        }
    }

    private var results: [MCPActivity.Entry] {
        activity.entries.filter { entry in
            (client == nil || entry.client == client) && filter.matches(entry.state) && activity.matches(entry, query: query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The last 16 tool calls this launch. Only setup labels, action names, timing and outcomes are shown. Clearing the list leaves pending approvals unchanged.")
                .font(.callout).foregroundStyle(.secondary)
            if activity.entries.isEmpty {
                Label("No MCP calls yet", systemImage: "clock")
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    TextField("Search activity", text: $query)
                    Picker("Status", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                    }.labelsHidden().fixedSize()
                    Button("Clear") { activity.clear(); query = ""; filter = .all; client = nil }
                }
                Picker("Client", selection: $client) {
                    Text("All clients").tag(nil as MCPClientSetup?)
                    ForEach(MCPClientSetup.allCases) { item in
                        Text(item.rawValue).tag(Optional(item))
                    }
                }.fixedSize()
                if results.isEmpty { Text("No matching calls").foregroundStyle(.secondary) }
                ForEach(results) { entry in
                    Divider()
                    DisclosureGroup {
                        ForEach(entry.events) { event in
                            HStack {
                                Text(event.state.label)
                                Spacer()
                                Text(event.time, style: .time).monospacedDigit()
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                    } label: {
                        HStack {
                            Text([entry.client?.rawValue, entry.title].compactMap { $0 }.joined(separator: " · "))
                            Spacer()
                            Text(entry.state.label)
                                .foregroundStyle(entry.state.active ? Color.accentColor : Color.secondary)
                            if !entry.state.active {
                                Text(String(format: "%.2f s", entry.elapsed)).monospacedDigit()
                            }
                        }.font(.callout)
                    }
                    .transition(reduceMotion ? .identity : .opacity)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: activity.entries.first?.id)
    }
}
#endif
