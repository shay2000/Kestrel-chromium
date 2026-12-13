#if canImport(CefSwiftUI)
import CefKit
import SwiftUI

/// One tab graph per SwiftUI scene. Only the launch window owns the
/// on-disk session. Closed windows are a bounded, in-memory undo stack.
@MainActor
final class BrowserWindows: ObservableObject {
    @Published private(set) var active: TabStore
    @Published private(set) var closed: [TabStore] = []
    private var pending: [TabStore]
    private var live: [TabStore] = []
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
        store.onDocumentFocus = { [weak self, weak store] in
            guard let self, let store, self.live.contains(where: { $0 === store }) else { return }
            if self.active !== store { self.active = store }
        }
        store.startMediaObservation(settings)
        return store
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
