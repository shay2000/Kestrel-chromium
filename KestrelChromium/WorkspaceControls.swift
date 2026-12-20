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

private extension TabStore {
    func swipeWorkspace(_ step: Int) {
        guard canSwitchWorkspace, let current = workspaces.firstIndex(where: { $0.id == workspaceID }),
              workspaces.indices.contains(current + step) else { return }
        switchWorkspace(workspaces[current + step].id)
    }
}

struct WorkspacePicker: View {
    @ObservedObject var tabs: TabStore
    let width: CGFloat
    let reduceMotion: Bool
    @Environment(\.layoutDirection) private var direction
    @State private var hovered: UUID?

    var body: some View {
        let spaces = tabs.workspaces
        let selected = spaces.firstIndex { $0.id == tabs.workspaceID } ?? 0
        let compact = width < 100
        let pitch: CGFloat = compact ? 14 : 18
        let capacity = min(7, Int((width - (compact ? 8 : 52)) / pitch))
        let visible = WorkspaceSwipe.dots(count: spaces.count, selected: selected, capacity: capacity)
        VStack(spacing: 0) {
            if BrowserProfile.activeID != nil && width >= 150 {
                Text(BrowserProfile.label).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 0) {
                ForEach(visible, id: \.self) { index in
                    let item = spaces[index]
                    let active = selected == index
                    let edge = (index == visible.lowerBound && index > 0)
                        || (index == visible.upperBound - 1 && index < spaces.count - 1)
                    let size: CGFloat = active ? 9 : (edge ? 4 : 6)
                    Button { tabs.switchWorkspace(item.id) } label: {
                        Circle()
                            .fill(active ? item.tint.color : Color.primary.opacity(hovered == item.id ? 0.55 : 0.28))
                            .frame(width: size, height: size)
                            .frame(width: pitch, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in hovered = inside ? item.id : nil }
                    .contextMenu { WorkspaceActions(tabs: tabs) }
                    .help(item.name)
                    .accessibilityLabel("Workspace: " + item.name)
                    .accessibilityValue("\(index + 1) of \(spaces.count)")
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            // Keep the surrounding drag surface out of the first dot's AX frame.
            .accessibilityElement(children: .contain)
            .padding(.horizontal, 4)
            .background(Color.primary.opacity(0.055), in: Capsule())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: selected)
            .frame(maxWidth: .infinity, minHeight: 34)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 8).onEnded { value in
                var swipe = WorkspaceSwipe()
                if let step = swipe.step(dx: value.translation.width, dy: value.translation.height) {
                    tabs.swipeWorkspace(direction == .rightToLeft ? -step : step)
                }
            })
            .overlay(alignment: .trailing) {
                if !compact {
                    Menu { WorkspaceActions(tabs: tabs) } label: {
                        Image(systemName: "ellipsis").frame(width: 22, height: 26)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .fixedSize().padding(.trailing, 4)
                    .accessibilityLabel("Manage workspaces")
                    .help("Manage workspaces")
                }
            }
        }
        .disabled(!tabs.canSwitchWorkspace)
    }
}

/// Observe horizontal scrolling in this rail only. Keep ordinary vertical
/// scrolling, page navigation and tab drags with their existing responders.
struct WorkspaceSwipeSurface: NSViewRepresentable {
    let tabs: TabStore
    let enabled: Bool
    @Environment(\.layoutDirection) private var direction

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ view: Surface, context: Context) {
        view.tabs = enabled ? tabs : nil
        view.reversed = direction == .rightToLeft
    }
    static func dismantleNSView(_ view: Surface, coordinator: ()) { view.stop() }

    final class Surface: NSView {
        weak var tabs: TabStore?
        var reversed = false
        private var monitor: Any?
        private var swipe = WorkspaceSwipe()
        private var lastTime: TimeInterval = 0

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      let tabs = self.tabs, tabs.isSidebarVisible, tabs.workspaces.count > 1,
                      tabs.canSwitchWorkspace, window.attachedSheet == nil, NSApp.modalWindow == nil,
                      event.momentumPhase.isEmpty, event.modifierFlags.intersection([.shift, .control, .option, .command]).isEmpty,
                      self.visibleRect.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                if event.phase.contains(.began) || (event.phase.isEmpty && event.timestamp - self.lastTime > 0.25) {
                    self.swipe = WorkspaceSwipe()
                }
                self.lastTime = event.timestamp
                guard let step = self.swipe.step(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY) else { return event }
                tabs.swipeWorkspace(self.reversed ? -step : step)
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

struct WorkspaceEditor: View {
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
