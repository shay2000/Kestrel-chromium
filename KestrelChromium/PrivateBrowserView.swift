import CefKit
import CefSwiftUI
import SwiftUI

enum PrivateNavigation {
    static func allowed(_ url: URL?) -> Bool {
        guard let url, let scheme = url.scheme?.lowercased() else { return false }
        return ["https", "http"].contains(scheme) && url.host?.isEmpty == false &&
            url.user == nil && url.password == nil
    }

    static func destination(_ input: String, searchEngine: SearchEngine) -> URL? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // Never send an unsupported scheme or a file path to a search provider.
        guard !["/", "~/", "./", "../", "\\"].contains(where: value.hasPrefix),
              !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        if let scheme = URLNormalisation.schemePrefix(in: value)?.lowercased() {
            let direct = ["http", "https"].contains(scheme)
                ? URLNormalisation.explicitHTTPURL(from: value)
                : URLNormalisation.hostLikeURL(from: value)
            return allowed(direct) ? direct : nil
        }
        let url = URLNormalisation.destinationURL(from: value, searchEngine: searchEngine)
        return allowed(url) ? url : nil
    }
}

/// One owner per window. No TabStore, history, favicons, agent or restoration.
@MainActor
final class IncognitoSession: ObservableObject {
    struct Page: Identifiable {
        let id = UUID()
        let model: CefWebViewModel

        @MainActor init(profile: CefProfile) {
            var options = CefBrowserOptions()
            options.runtimeStyle = .alloy
            options.profile = profile
            model = CefWebViewModel(options: options)
            model.onWindowOpen = { _ in .deny }
            model.onDownloadDecision = { _, _ in .deny }
            model.onConfigureContextMenu = { menu, _ in menu.clear() }
        }

        @MainActor var address: String {
            PrivateNavigation.allowed(model.url) ? model.url?.absoluteString ?? "" : ""
        }

        @MainActor var label: String {
            guard !address.isEmpty else { return "New Tab" }
            return model.title.isEmpty ? model.url?.host ?? "Incognito" : model.title
        }
    }

    private(set) var profile: CefProfile?
    @Published private(set) var pages: [Page]
    @Published private(set) var selectedID: UUID
    @Published var showSidebar = true
    @Published var focusRequest = UUID()

    init() {
        let context = CefProfile.incognito()
        let first = Page(profile: context)
        profile = context
        pages = [first]
        selectedID = first.id
    }

    var selected: Page? { pages.first { $0.id == selectedID } }

    func newTab() {
        guard let profile else { return }
        let page = Page(profile: profile)
        pages.append(page)
        selectedID = page.id
    }

    func select(_ id: UUID) {
        guard pages.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    func step(_ delta: Int) {
        guard let index = pages.firstIndex(where: { $0.id == selectedID }) else { return }
        selectedID = pages[(index + pages.count + delta) % pages.count].id
    }

    /// The last tab belongs to the window until AppKit actually closes it.
    func close(_ id: UUID, last: () -> Void) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        guard pages.count > 1 else { last(); return }
        if selectedID == id { selectedID = pages[index + 1 < pages.count ? index + 1 : index - 1].id }
        // Alloy sends performClose: to the enclosing NSWindow when its native
        // view is still attached. Tear down only the outgoing child first.
        pages[index].model.browser?.nativeView?.removeFromSuperview()
        pages.remove(at: index)
    }

    func end() {
        // SwiftUI may retain the scene after AppKit closes the window. The
        // outgoing page hosts keep their own references through CEF teardown.
        profile = nil
        pages.removeAll()
    }
}

struct PrivateBrowserView: View {
    let searchEngine: SearchEngine
    @StateObject private var session = IncognitoSession()
    @State private var address = ""
    @State private var invalidAddress = false
    @State private var details = false
    @State private var isolated = false
    @FocusState private var editing: Bool
    @Environment(\.dismiss) private var dismiss
    private let accent = Color(red: 0.76, green: 0.70, blue: 1)

    private func focusAddress() {
        editing = true
        DispatchQueue.main.async {
            guard BrowserWindowFocus.privateWindowActive,
                  let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor else { return }
            editor.selectAll(nil)
        }
    }

    private func submit() {
        guard let page = session.selected, isolated else { return }
        guard let url = PrivateNavigation.destination(address, searchEngine: searchEngine) else {
            invalidAddress = true
            return
        }
        editing = false
        invalidAddress = false
        let id = page.id
        DispatchQueue.main.async { [weak session] in
            guard let session, session.selectedID == id, let profile = session.profile,
                  let browser = session.selected?.model.browser, browser.usesPrivateProfile(profile) else { return }
            browser.load(url)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 6) {
            TextField("Search or enter a website", text: $address)
                .textFieldStyle(.plain).font(KestrelTypography.addressField)
                .focused($editing).disableAutocorrection(true).privacySensitive()
                .onSubmit(submit)
                .onChange(of: address) { invalidAddress = false }
                .onExitCommand {
                    address = session.selected?.address ?? ""
                    editing = false
                    invalidAddress = false
                }
                .padding(.horizontal, 10).frame(height: 34)
                .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(editing ? accent : .clear))
                .disabled(!isolated || session.selected?.model.browser == nil)
            if invalidAddress {
                Text("Enter a search or a web address without credentials.").font(.caption)
            }
            Button(action: session.newTab) {
                Label("New Tab", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle())
            }
            .accessibilityLabel("New Incognito Tab")
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(session.pages) { page in
                            let active = session.selectedID == page.id
                            HStack(spacing: 4) {
                                Button { session.select(page.id) } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: page.address.isEmpty ? "eyeglasses" : "globe")
                                            .foregroundStyle(active ? accent : Color.secondary)
                                        Text(verbatim: page.label).lineLimit(1).privacySensitive()
                                        Spacer(minLength: 0)
                                    }.contentShape(Rectangle())
                                }.accessibilityAddTraits(active ? .isSelected : [])
                                Button {
                                    session.close(page.id) { dismiss() }
                                } label: {
                                    Image(systemName: "xmark").font(.caption).frame(width: 22, height: 26)
                                }.accessibilityLabel("Close Incognito Tab")
                            }
                            .padding(.leading, 10).padding(.trailing, 4).frame(height: 34)
                            .background(active ? accent.opacity(0.17) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .id(page.id)
                        }
                    }
                }.onChange(of: session.selectedID) { proxy.scrollTo(session.selectedID) }
            }
        }
        .font(KestrelTypography.chromeLabel).padding(10).frame(width: 218)
        .background(Color(red: 0.095, green: 0.093, blue: 0.135))
    }

    private func toolbar(_ page: IncognitoSession.Page) -> some View {
        HStack(spacing: 4) {
            Button("Toggle sidebar", systemImage: "sidebar.left") { session.showSidebar.toggle() }
            Button("Go back", systemImage: "chevron.left", action: page.model.goBack)
                .disabled(!page.model.canGoBack).keyboardShortcut("[")
            Button("Go forward", systemImage: "chevron.right", action: page.model.goForward)
                .disabled(!page.model.canGoForward).keyboardShortcut("]")
            Button(page.model.isLoading ? "Stop loading" : "Reload",
                   systemImage: page.model.isLoading ? "xmark" : "arrow.clockwise") {
                if page.model.isLoading { page.model.stopLoading() } else { page.model.reload() }
            }.keyboardShortcut("r")
            Spacer(minLength: 4)
            if !session.showSidebar {
                Button(page.model.url?.host ?? "Search or enter a website") {
                    session.showSidebar = true
                    session.focusRequest = UUID()
                }.labelStyle(.automatic).lineLimit(1).privacySensitive()
                Spacer(minLength: 4)
            }
            Button { details.toggle() } label: {
                Label("Incognito", systemImage: "eyeglasses")
                    .labelStyle(.titleAndIcon).font(KestrelTypography.chromeLabel.weight(.medium))
                    .foregroundStyle(accent).padding(.horizontal, 10).frame(height: 28)
                    .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 7))
            }
            .popover(isPresented: $details) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Incognito").font(.headline)
                    Text("Tabs share temporary site data only in this window. Close the window to end the session. Kestrel keeps these pages out of history, suggestions and session restore.")
                    Text("Assistant, extensions, downloads and pop-ups are unavailable. Websites, search providers and your network can still see activity.").foregroundStyle(.secondary)
                    Button("Close Incognito Window") { details = false; dismiss() }.buttonStyle(.bordered)
                }.fixedSize(horizontal: false, vertical: true).frame(width: 280).padding()
            }
        }
        .labelStyle(.iconOnly).font(.system(size: 14, weight: .medium))
        .buttonStyle(PrivateToolbarButton()).padding(.horizontal, 8).frame(height: 44)
    }

    var body: some View {
        HStack(spacing: 0) {
            if session.showSidebar { sidebar }
            VStack(spacing: 0) {
                if let page = session.selected { toolbar(page) }
                ZStack {
                    if isolated, let profile = session.profile {
                        ForEach(session.pages) { page in
                            PrivatePage(page: page, profile: profile,
                                        active: page.id == session.selectedID)
                        }
                    } else {
                        ContentUnavailableView("Waiting for an isolated session", systemImage: "lock")
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .buttonStyle(.plain)
        .background(Color(red: 0.065, green: 0.065, blue: 0.093))
        .frame(minWidth: 700, minHeight: 520)
        .background(PrivateWindowMarker(session: session).frame(width: 0, height: 0))
        .onAppear { isolated = CefRuntime.shared.isAcceptingBrowsers && session.profile?.hasMemoryOnlyContext == true }
        .onChange(of: session.selectedID) {
            editing = false
            invalidAddress = false
            address = session.selected?.address ?? ""
            if address.isEmpty { focusAddress() }
        }
        .onChange(of: session.selected?.model.browser?.id) {
            if session.selected?.address.isEmpty == true { focusAddress() }
        }
        .onChange(of: session.focusRequest) { focusAddress() }
        .onChange(of: session.selected?.address) {
            if !editing || session.pages.isEmpty { address = session.selected?.address ?? "" }
        }
    }
}

private struct PrivateToolbarButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(minWidth: 30, minHeight: 30)
            .contentShape(Rectangle()).opacity(configuration.isPressed ? 0.55 : 1)
    }
}

private struct PrivatePage: View {
    let page: IncognitoSession.Page
    let profile: CefProfile
    let active: Bool
    @State private var ready = false

    var body: some View {
        CefWebView(model: page.model)
            .onChange(of: page.model.browser?.id, initial: true) {
                ready = false
                guard let browser = page.model.browser, browser.usesPrivateProfile(profile) else { return }
                browser.onBeforeMainFrameNavigation = { url, _ in !PrivateNavigation.allowed(url) }
                browser.nativeView?.isHidden = !active
                ready = true
            }
            .onChange(of: active) { page.model.browser?.nativeView?.isHidden = !active }
            .overlay {
                if page.address.isEmpty {
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.115, green: 0.105, blue: 0.165),
                                                Color(red: 0.065, green: 0.065, blue: 0.093)],
                                       startPoint: .top, endPoint: .bottom)
                        VStack(spacing: 14) {
                            Image(systemName: "eyeglasses")
                                .font(.system(size: 44, weight: .light))
                                .foregroundStyle(Color(red: 0.76, green: 0.70, blue: 1))
                                .accessibilityHidden(true)
                            Text(ready ? "Private Browsing" : "Waiting for an isolated session")
                                .font(.system(size: 24, weight: .semibold))
                            Text("Tabs in this window share temporary site data. Close the window to clear it.")
                                .font(.system(size: 15)).foregroundStyle(.primary.opacity(0.85))
                            Text("Websites and your network can still see your activity.")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.center).frame(maxWidth: 380).padding(30)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .opacity(active ? 1 : 0).allowsHitTesting(active).accessibilityHidden(!active)
    }
}

/// Keep shortcuts local to the owning window, including when CEF has focus.
private struct PrivateWindowMarker: NSViewRepresentable {
    let session: IncognitoSession
    final class Marker: NSView {
        weak var session: IncognitoSession?
        private var monitor: Any?

        func detach() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard let window else { return }
            BrowserWindowFocus.registerPrivate(window)
            window.tabbingMode = .disallowed
            NotificationCenter.default.addObserver(self, selector: #selector(closing),
                name: NSWindow.willCloseNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(beginEditing(_:)),
                name: NSText.didBeginEditingNotification, object: nil)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) == true ? nil : event
            }
        }

        @objc private func closing() {
            session?.end()
            detach()
        }

        @objc private func beginEditing(_ note: Notification) {
            guard let editor = note.object as? NSTextView, editor.isFieldEditor,
                  editor.window === window else { return }
            editor.isAutomaticTextCompletionEnabled = false
            editor.isAutomaticSpellingCorrectionEnabled = false
            editor.isContinuousSpellCheckingEnabled = false
            editor.isAutomaticTextReplacementEnabled = false
            if #available(macOS 15.0, *) { editor.writingToolsBehavior = .none }
        }

        private func handle(_ event: NSEvent) -> Bool {
            guard let window, let session, NSApp.keyWindow === window,
                  window.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
            let modifiers = event.modifierFlags.intersection([.command, .control, .shift, .option])
            // Private scenes remove the ordinary document commands. Keep
            // native full screen available in both the field editor and CEF.
            if modifiers == [.command, .control], event.keyCode == 3 {
                if !event.isARepeat { window.toggleFullScreen(nil) }
                return true
            }
            if modifiers == .command {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "t": session.newTab()
                case "w": session.close(session.selectedID) { window.performClose(nil) }
                case "l":
                    session.showSidebar = true
                    session.focusRequest = UUID()
                case "1","2","3","4","5","6","7","8","9":
                    guard let digit = Int(event.charactersIgnoringModifiers ?? "") else { return false }
                    let index = digit == 9 ? session.pages.count - 1 : digit - 1
                    if session.pages.indices.contains(index) { session.select(session.pages[index].id) }
                default: return false
                }
                return true
            }
            if event.keyCode == 48, modifiers == .control || modifiers == [.control, .shift] {
                session.step(modifiers.contains(.shift) ? -1 : 1)
                return true
            }
            if modifiers == [.command, .control, .option], [123, 124].contains(event.keyCode) {
                session.step(event.keyCode == 123 ? -1 : 1)
                return true
            }
            return false
        }
    }
    func makeNSView(context: Context) -> Marker {
        let view = Marker()
        view.session = session
        return view
    }
    func updateNSView(_ view: Marker, context: Context) {}
    static func dismantleNSView(_ view: Marker, coordinator: ()) { view.detach() }
}
