#if canImport(CefSwiftUI)
import SwiftUI
import AppKit
import CefKit
import NaturalLanguage
import Translation

struct ReaderDocument: Identifiable {
    let id: UUID
    let title: String
    let paragraphs: [String]
    var translate = false
    // Only visible, top-level article prose. Never unhide text, inspect
    // child frames or send the document to a provider.
    static func extract(translate: Bool) -> String {
        #"""
    (() => {
      const root = \#(translate ? "document.body" : "null") || document.querySelector('article') || document.querySelector('main,[role="main"]');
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
}

struct ReadingSheet: View {
    let document: ReaderDocument
    @Environment(\.dismiss) private var dismiss
    @AppStorage("reader.size", store: BrowserProfile.defaults) private var size = 18.0
    @AppStorage("reader.serif", store: BrowserProfile.defaults) private var serif = true
    @AppStorage("reader.spacing", store: BrowserProfile.defaults) private var spacing = 0.3
    @AppStorage("reader.theme", store: BrowserProfile.defaults) private var theme = "System"
    @State private var translated: [String]?
    private var font: Font.Design { serif ? .serif : .default }
    private var scheme: ColorScheme? { theme == "System" ? nil : theme == "Dark" ? .dark : .light }

    var body: some View {
        let paragraphs = translated ?? document.paragraphs
        VStack(spacing: 0) {
            HStack {
                Label("Reader", systemImage: "book")
                Spacer()
                Button("A−") { size -= 2 }.disabled(size <= 14).accessibilityLabel("Smaller type")
                Text("\(Int(size)) pt").monospacedDigit()
                Button("A+") { size += 2 }.disabled(size >= 28).accessibilityLabel("Larger type")
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(14)
            HStack {
                Picker("Font", selection: $serif) {
                    Text("Serif").tag(true)
                    Text("Sans serif").tag(false)
                }
                Picker("Spacing", selection: $spacing) {
                    Text("Tight").tag(0.15)
                    Text("Normal").tag(0.3)
                    Text("Relaxed").tag(0.5)
                }
                Picker("Theme", selection: $theme) {
                    ForEach(["System", "Light", "Sepia", "Dark"], id: \.self) { Text($0) }
                }
            }.padding(.horizontal, 14).padding(.bottom, 12)
            if document.translate, !paragraphs.isEmpty, #available(macOS 15, *) {
                TranslationControls(lines: document.paragraphs, translated: $translated)
                    .padding(.horizontal, 14).padding(.bottom, 12)
            }
            Divider()
            if paragraphs.isEmpty {
                ContentUnavailableView("No readable article", systemImage: "doc.text",
                    description: Text("Reader needs accessible text in the main article on this page."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        Text(document.title).font(.system(size: size + 9, weight: .bold, design: font))
                        ForEach(paragraphs.indices, id: \.self) { i in
                            Text(paragraphs[i]).font(.system(size: size, design: font)).lineSpacing(size * spacing)
                        }
                    }.textSelection(.enabled).padding(32)
                }
            }
        }.frame(minWidth: 540, idealWidth: 630, maxWidth: 720, minHeight: 340, idealHeight: 550, maxHeight: 760)
            .background(theme == "Sepia" ? Color(red: 0.98, green: 0.94, blue: 0.84) : Color(nsColor: .windowBackgroundColor))
            .preferredColorScheme(scheme)
    }
}

@available(macOS 15, *)
private struct TranslationControls: View {
    let lines: [String]
    @Binding var translated: [String]?
    @State private var configuration: TranslationSession.Configuration?
    @State private var source = ""
    @State private var target = Locale.current.language.languageCode?.identifier ?? "en"
    @State private var languages = [String]()
    @State private var message = ""

    private func name(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(source.isEmpty ? "Detect language" : name(source)).lineLimit(1)
                Picker("to", selection: $target) {
                    ForEach(languages.isEmpty ? [target] : languages, id: \.self) { Text(name($0)) }
                }.disabled(configuration != nil || translated != nil)
                if translated != nil {
                    Button("Show Original") { translated = nil }
                } else {
                    Button(configuration == nil ? "Translate" : "Translating…") {
                        message = ""
                        configuration = .init(source: source.isEmpty ? nil : Locale.Language(identifier: source),
                                              target: Locale.Language(identifier: target))
                    }.disabled(source == target || configuration != nil || languages.isEmpty)
                }
            }
            Text(message.isEmpty ? "Translate readable text on this Mac. macOS may request a language download." : message)
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .task {
            let sample = lines.prefix(20).joined(separator: " ")
            source = NLLanguageRecognizer.dominantLanguage(for: sample)?.rawValue ?? ""
            let available = await LanguageAvailability().supportedLanguages
            let codes = Set(available.compactMap { $0.minimalIdentifier })
            languages = codes.sorted { name($0) < name($1) }
            if !codes.contains(target) || source == target {
                target = languages.first(where: { $0 != source && $0 == "en" })
                    ?? languages.first(where: { $0 != source }) ?? target
            }
        }
        .translationTask(configuration) { session in
            defer { configuration = nil }
            do {
                var output = [String]()
                for line in lines {
                    try Task.checkCancellation()
                    let response = try await session.translate(line)
                    output.append(response.targetText)
                }
                translated = output
            } catch {
                message = "Translation unavailable. Check downloaded languages or choose another language."
            }
        }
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
    func showReader(translate: Bool = false) {
        guard let context = actionContext(for: selectedID), compactPage?.id != selectedID else { return }
        let title = selectedTab?.displayTitle ?? "Reader"
        Task { @MainActor in
            let script = ReaderDocument.extract(translate: translate)
            let lines = await CefScriptRunner.shared.evaluate(script,
                in: webView(for: context.tabID), tabID: context.tabID) as? [String] ?? []
            guard selectedID == context.tabID, actionContext(for: selectedID) == context else { return }
            reader = ReaderDocument(id: selectedID, title: title, paragraphs: lines, translate: translate)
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
