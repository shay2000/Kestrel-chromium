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
        guard !value.hasPrefix("/"), !value.hasPrefix("~/") else { return nil }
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

/// Each window owns one memory-only context. Never hand the address to the
/// ordinary tab store, suggestion sources, workspace archive or agent.
struct PrivateBrowserView: View {
    let searchEngine: SearchEngine
    @State private var model = makeModel()
    @State private var address = ""
    @State private var ready = false
    @State private var invalidAddress = false
    @FocusState private var editing: Bool
    @Environment(\.dismiss) private var dismiss

    private static func makeModel() -> CefWebViewModel {
        var options = CefBrowserOptions()
        options.runtimeStyle = .alloy
        options.profile = CefProfile.incognito()
        let model = CefWebViewModel(options: options)
        model.onWindowOpen = { _ in .deny }
        model.onDownloadDecision = { _, _ in .deny }
        model.onConfigureContextMenu = { menu, _ in menu.clear() }
        return model
    }

    private func focusAddress() {
        editing = true
        DispatchQueue.main.async {
            guard BrowserWindowFocus.privateWindowActive,
                  let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor else { return }
            editor.selectAll(nil)
        }
    }

    private func submit() {
        guard ready, let profile = model.options.profile,
              model.browser?.usesPrivateProfile(profile) == true else {
            ready = false
            return
        }
        guard let url = PrivateNavigation.destination(address, searchEngine: searchEngine) else {
            invalidAddress = true
            return
        }
        invalidAddress = false
        editing = false
        // Leave the field editor's submit callback before CEF can dispatch
        // native focus or navigation callbacks. Let the delegate mirror the URL.
        DispatchQueue.main.async { [weak model] in
            guard let browser = model?.browser, browser.usesPrivateProfile(profile) else { return }
            browser.load(url)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: focusAddress) {
                    Label("Private", systemImage: "hand.raised.fill").labelStyle(.titleAndIcon).foregroundStyle(.purple)
                }.buttonStyle(.plain).keyboardShortcut("l").help("Focus private address")
                    .accessibilityLabel("Focus private address")
                Button("Back", systemImage: "chevron.left", action: model.goBack).disabled(!model.canGoBack)
                    .keyboardShortcut("[")
                Button("Forward", systemImage: "chevron.right", action: model.goForward).disabled(!model.canGoForward)
                    .keyboardShortcut("]")
                Button("Reload", systemImage: "arrow.clockwise", action: model.reload)
                    .keyboardShortcut("r")
                TextField("Search or enter a website", text: $address)
                    .textFieldStyle(.roundedBorder).focused($editing)
                    .disableAutocorrection(true).onSubmit(submit)
                    .onChange(of: address) { invalidAddress = false }
                    .onExitCommand {
                        address = PrivateNavigation.allowed(model.url) ? model.url?.absoluteString ?? "" : ""
                        editing = false
                        invalidAddress = false
                    }
                    .privacySensitive()
                    .disabled(!ready)
                Button("Close Private Window", systemImage: "xmark", action: { dismiss() })
            }
            .labelStyle(.iconOnly).padding(10)
            if invalidAddress {
                Text("Enter a search or an HTTP or HTTPS address without credentials.")
                    .font(.callout).foregroundStyle(.secondary).padding(.bottom, 8)
            }
            Divider()
            CefWebView(model: model)
                .overlay {
                    if model.url == nil || model.url?.absoluteString == "about:blank" {
                        ContentUnavailableView(ready ? "Private Browsing" : "Waiting for an isolated session",
                            systemImage: "hand.raised",
                            description: Text("This window has its own temporary cookies and site data. Websites and your network can still see your activity. Downloads and pop-ups are disabled."))
                    }
                }
        }
        .frame(minWidth: 620, minHeight: 420)
        .background(PrivateWindowMarker().frame(width: 0, height: 0))
        .onChange(of: model.browser?.id, initial: true) {
            ready = false
            guard let browser = model.browser, let profile = model.options.profile,
                  browser.usesPrivateProfile(profile) else { return }
            browser.onBeforeMainFrameNavigation = { url, _ in !PrivateNavigation.allowed(url) }
            ready = true
            editing = true
        }
        .onChange(of: model.url) {
            if !editing, PrivateNavigation.allowed(model.url) { address = model.url?.absoluteString ?? "" }
        }
    }
}

/// Exclude the entire private scene from AppKit restoration, including
/// the address field's editor state. The ordinary window registry stays separate.
private struct PrivateWindowMarker: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { BrowserWindowFocus.registerPrivate(window) }
        }
    }
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}
}
