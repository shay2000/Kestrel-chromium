#if canImport(CefSwiftUI)
import CefKit
import SwiftUI

/// One tab graph per SwiftUI scene. Only the launch window owns the
/// on-disk session. Closed windows are a bounded, in-memory undo stack.
@MainActor
final class BrowserWindows: ObservableObject {
    var onActivePageChange: (() -> Void)?
    @Published private(set) var active: TabStore {
        didSet {
            if oldValue !== active {
                oldValue.invalidateExtensionAction()
                onActivePageChange?()
            }
        }
    }
    @Published private(set) var closed: [TabStore] = []
    private var pending: [TabStore]
    @Published private var live: [TabStore] = []
    private var draining: [TabStore] = []
    private let pinDefaults: UserDefaults?
    private let settings: AppSettings
    private weak var background: TabStore?

    init(first: TabStore, settings: AppSettings) {
        pinDefaults = first.pinArchiveDefaults
        self.settings = settings
        active = first
        pending = [first]
    }

    func claim() -> TabStore {
        let store: TabStore
        if !pending.isEmpty {
            store = pending.removeFirst()
        } else {
            // The last document may still be draining. Its empty stand-in has
            // no pins and must never become the source for a fresh document.
            if live.isEmpty {
                store = TabStore(searchEngine: settings.searchEngine, replacementPinDefaults: pinDefaults)
            } else {
                store = TabStore(searchEngine: settings.searchEngine, windowPins: active.collection.pinnedTabs)
            }
            store.personalProfileProvider = { [weak settings] in settings?.personalProfile ?? PersonalProfile() }
        }
        if live.isEmpty { active = store }
        live.append(store)
        store.onSelectionChange = { [weak self, weak store] in
            guard let self, let store, self.active === store else { return }
            self.onActivePageChange?()
        }
        store.onDocumentFocus = { [weak self, weak store] in
            guard let self, let store, self.live.contains(where: { $0 === store }) else { return }
            if self.active !== store { self.active = store }
        }
        store.startMediaObservation(settings)
        return store
    }

    struct MoveDestination: Identifiable {
        let id: UUID
        let number: Int
    }

    var moveDestinations: [MoveDestination] {
        live.enumerated().compactMap { index, store in
            store === active ? nil : MoveDestination(id: store.windowID, number: index + 1)
        }
    }

    @discardableResult
    func movePage(_ id: UUID, from source: TabStore, to destination: MoveDestination) -> Bool {
        guard source === active, source.collection.selectedID == id,
              let target = live.first(where: { $0.windowID == destination.id }),
              source.moveSelectedPage(to: target) else { return false }
        active = target
        target.documentWindow?.deminiaturize(nil)
        target.documentWindow?.makeKeyAndOrderFront(nil)
        return true
    }

    func destinations() -> [TabDestination] {
        var results: [TabDestination] = []
        for (index, store) in live.enumerated() {
            for space in store.workspaces {
                for tab in store.tabsInWorkspace(space.id) {
                    results.append(TabDestination(owner: store.windowID, number: index + 1,
                                                  workspace: space, tab: tab))
                }
            }
            for tab in store.recentlyClosedTabs.reversed() {
                results.append(TabDestination(owner: store.windowID, number: index + 1,
                                              workspace: nil, tab: tab))
            }
        }
        return results
    }

    func activate(_ item: TabDestination) -> Bool {
        guard let store = live.first(where: { $0.windowID == item.owner }),
              store.previewID == nil else { return false }
        if let space = item.workspace {
            guard store.tabsInWorkspace(space.id).contains(where: { $0.id == item.tab.id }) else { return false }
            if store.workspaceID != space.id { store.switchWorkspace(space.id) }
            guard store.workspaceID == space.id else { return false }
            store.dismissNewTabSearch()
            store.select(id: item.tab.id)
        } else {
            guard store.recentlyClosedTabs.contains(where: { $0.id == item.tab.id }) else { return false }
            store.reopenClosedTab(id: item.tab.id)
        }
        DispatchQueue.main.async { [weak store] in
            guard let store else { return }
            let window = store.compactPage?.id == item.tab.id ? store.compactPage?.window : store.documentWindow
            if window?.isMiniaturized == true { window?.deminiaturize(nil) }
            window?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func bindBackground(_ id: UUID?) {
        background?.backgroundAgentTabID = nil
        background?.clearProfileFill()
        background = id.flatMap { target in live.first { $0.tabs.contains { $0.id == target } } }
        background?.backgroundAgentTabID = id
    }

    var agentStore: TabStore { background ?? active }

    func reopen(_ show: () -> Void) {
        guard let store = closed.popLast() else { return }
        pending.append(store)
        show()
    }

    func close(_ store: TabStore, recover: @escaping () -> Void) {
        guard !CefRuntime.shared.isTerminationRequested, live.contains(where: { $0 === store }) else { return }
        live.removeAll { $0 === store }
        if active === store { active = live.last ?? TabStore() }
        draining.append(store)
        store.releaseWindowPages { [weak self, weak store] approved in
            guard let self, let store else { return }
            self.draining.removeAll { $0 === store }
            if approved {
                self.closed = Array((self.closed + [store]).suffix(5))
            } else {
                self.pending.append(store)
                recover()
            }
        }
    }
}

struct BrowserDocument: View {
    let windows: BrowserWindows
    let chat: AIChatStore
    let settings: AppSettings
    @StateObject private var tabs: TabStore
    @Environment(\.openWindow) private var openWindow

    init(windows: BrowserWindows, chat: AIChatStore, settings: AppSettings) {
        self.windows = windows
        self.chat = chat
        self.settings = settings
        _tabs = StateObject(wrappedValue: windows.claim())
    }

    var body: some View {
        ContentView(tabs: tabs, chat: chat, settings: settings)
            .sheet(item: $tabs.library) { mode in
                BrowserLibrary(windows: windows, tabs: tabs, mode: mode)
            }
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            .onOpenURL { tabs.open(url: $0) }
            .onAppear {
                tabs.onWindowClose = { [weak tabs, weak windows, openWindow] in
                    guard let tabs else { return }
                    windows?.close(tabs) { openWindow(id: "browser") }
                }
            }
    }
}
#endif
