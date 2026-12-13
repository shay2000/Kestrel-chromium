#if canImport(CefSwiftUI)
import SwiftUI

extension BrowserWorkspace.Tint {
    var color: Color {
        switch self {
        case .blue: .blue
        case .teal: .teal
        case .orange: .orange
        case .purple: .purple
        case .pink: .pink
        case .green: .green
        }
    }
}

struct WorkspaceActions: View {
    @ObservedObject var tabs: TabStore
    var body: some View {
        ForEach(tabs.workspaces) { item in
            Button { tabs.switchWorkspace(item.id) } label: {
                Label(item.name, systemImage: item.id == tabs.workspaceID ? "checkmark.circle.fill" : "circle.fill")
                    .foregroundStyle(item.tint.color)
            }
        }
        Divider()
        Button("Next Workspace") { tabs.nextWorkspace(1) }
            .keyboardShortcut("]", modifiers: [.option, .command, .shift])
            .disabled(tabs.workspaces.count < 2)
        Button("Previous Workspace") { tabs.nextWorkspace(-1) }
            .keyboardShortcut("[", modifiers: [.option, .command, .shift])
            .disabled(tabs.workspaces.count < 2)
        Divider()
        Button("New Workspace…") {
            let tints = BrowserWorkspace.Tint.allCases
            tabs.workspaceEditor = BrowserWorkspace(id: UUID(), name: "", tint: tints[tabs.workspaces.count % tints.count])
        }.disabled(tabs.workspaces.count >= BrowserWorkspace.limit)
        Button("Edit Workspace…") { tabs.workspaceEditor = tabs.currentWorkspace }
        if tabs.workspaceID != BrowserWorkspace.primary.id {
            Button("Remove Empty Workspace", role: .destructive) { tabs.removeEmptyWorkspace() }
                .disabled(tabs.tabs.contains { $0.isPinned || $0.isAssistant || !$0.urlString.isEmpty })
        }
    }
}

struct WorkspacePicker: View {
    @ObservedObject var tabs: TabStore
    let compact: Bool

    var body: some View {
        Menu {
            WorkspaceActions(tabs: tabs)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "square.stack.3d.up.fill").foregroundStyle(tabs.currentWorkspace.tint.color)
                if !compact {
                    Text(tabs.currentWorkspace.name).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .font(KestrelTypography.chromeLabel.weight(.medium))
            .padding(.horizontal, 9).frame(maxWidth: .infinity, minHeight: 30)
            .background(tabs.currentWorkspace.tint.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .disabled(!tabs.canSwitchWorkspace)
        .accessibilityLabel("Workspace: " + tabs.currentWorkspace.name)
        .padding(.horizontal, 6)
        .sheet(item: $tabs.workspaceEditor) { item in
            WorkspaceEditor(tabs: tabs, draft: item)
        }
    }
}

private struct WorkspaceEditor: View {
    @ObservedObject var tabs: TabStore
    @State var draft: BrowserWorkspace
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tabs.workspaces.contains { $0.id == draft.id } ? "Edit workspace" : "New workspace")
                .font(.title2.bold())
            TextField("Workspace name", text: $draft.name)
                .focused($focused)
                .onChange(of: draft.name) { _, value in draft.name = String(value.prefix(36)) }
            HStack(spacing: 13) {
                ForEach(BrowserWorkspace.Tint.allCases, id: \.self) { tint in
                    Button { draft.tint = tint } label: {
                        Circle().fill(tint.color).frame(width: 26, height: 26)
                            .overlay { if tint == draft.tint { Image(systemName: "checkmark").foregroundStyle(.white) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tint.rawValue.capitalized)
                    .accessibilityAddTraits(tint == draft.tint ? [.isSelected] : [])
                }
            }
            Text("Workspaces share website logins and extensions. Enable Restore web tabs in General to keep eligible pages after quitting.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { tabs.saveWorkspace(draft); dismiss() }.keyboardShortcut(.defaultAction)
                    .disabled(draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !tabs.canSwitchWorkspace)
            }
        }
        .padding(22).frame(width: 366).onAppear { focused = true }
    }
}
#endif
