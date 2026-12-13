#if canImport(CefSwiftUI)
import SwiftUI
import AppKit
import CefKit

struct ReaderDocument: Identifiable {
    let id: UUID
    let title: String
    let paragraphs: [String]
    // Only visible, top-level article prose. Never unhide text, inspect
    // child frames or send the document to a provider.
    static let extract = #"""
    (() => {
      const root = document.querySelector('article') || document.querySelector('main,[role="main"]');
      if (!root || !root.getClientRects().length) return [];
      let budget = 60000;
      const out = [];
      for (const node of Array.from(root.querySelectorAll('p,h2,h3,blockquote > p,li')).slice(0,600)) {
        if (!budget || out.length >= 220) break;
        if (node.closest('form,nav,aside,footer,header,dialog,[hidden],[inert],[contenteditable],[aria-hidden="true"]') ||
            node.querySelector('p,input,textarea,select,[contenteditable]') ||
            !node.checkVisibility({opacityProperty:true,visibilityProperty:true}) ||
            !node.getClientRects().length) continue;
        const text = node.innerText.trim().slice(0,budget);
        if (text) { out.push(text); budget -= text.length; }
      }
      return out;
    })()
    """#
}

struct ReadingSheet: View {
    let document: ReaderDocument
    @Environment(\.dismiss) private var dismiss
    @State private var size = 18.0
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Reader", systemImage: "book")
                Spacer()
                Button("A−") { size -= 2 }.disabled(size <= 14).accessibilityLabel("Smaller type")
                Button("A+") { size += 2 }.disabled(size >= 28).accessibilityLabel("Larger type")
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(14)
            Divider()
            if document.paragraphs.isEmpty {
                ContentUnavailableView("No readable article", systemImage: "doc.text",
                    description: Text("Reader needs accessible text in the main article on this page."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        Text(document.title).font(.system(size: size + 9, weight: .bold, design: .serif))
                        ForEach(document.paragraphs.indices, id: \.self) { i in
                            Text(document.paragraphs[i]).font(.system(size: size, design: .serif)).lineSpacing(size * 0.3)
                        }
                    }.textSelection(.enabled).padding(32)
                }
            }
        }.frame(minWidth: 420, idealWidth: 610, maxWidth: 720, minHeight: 340, idealHeight: 550, maxHeight: 760)
    }
}

/// A separate window borrows the existing browser. Closing it returns the same
/// CEF instance to the document without navigating or recreating the renderer.
@MainActor
final class CompactPage: NSObject, NSWindowDelegate {
    weak var tabs: TabStore?
    let id: UUID
    let window: NSWindow

    init(tabs: TabStore, id: UUID) {
        self.tabs = tabs
        self.id = id
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 450, height: 530),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.title = "Compact · " + (tabs.selectedTab?.displayTitle ?? "Kestrel")
        window.minSize = NSSize(width: 320, height: 260)
        window.delegate = self
        window.center()
    }

    func show() {
        guard let tabs, tabs.compactPage === self else { return }
        let page = BrowserView(browserID: id, browserGeneration: tabs.pageGeneration(for: id),
            makeChromeBrowser: { [weak tabs] in tabs?.chromeBrowser(for: self.id) },
            pageOverlay: AnyView(EmptyView()), isOverlayVisible: false)
        window.contentView = NSHostingView(rootView: page)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window.contentView = nil
        tabs?.compactPage = nil
    }
}

extension TabStore {
    func showReader() {
        guard let context = actionContext(for: selectedID), compactPage?.id != selectedID else { return }
        let title = selectedTab?.displayTitle ?? "Reader"
        Task { @MainActor in
            let lines = await CefScriptRunner.shared.evaluate(ReaderDocument.extract,
                in: webView(for: context.tabID), tabID: context.tabID) as? [String] ?? []
            guard selectedID == context.tabID, actionContext(for: selectedID) == context else { return }
            reader = ReaderDocument(id: selectedID, title: title, paragraphs: lines)
        }
    }

    func toggleCompactPage() {
        if let compactPage { compactPage.window.close(); return }
        guard canSwitchWorkspace, split == nil, actionContext(for: selectedID) != nil else { return }
        let page = CompactPage(tabs: self, id: selectedID)
        compactPage = page
        DispatchQueue.main.async { [weak page] in page?.show() }
    }
}
#endif
