#if canImport(SwiftUI)
import SwiftUI
import AppKit

enum BrowserCommand: String, CaseIterable, Identifiable {
    case newTab, closeTab, reopenTab, nextTab, previousTab, toggleSidebar
    case splitLeft, splitRight, separateSplit, equalSplit
    case focusAddress, find, reload, back, forward, zoomIn, zoomOut, actualSize
    case searchTabs, savePage, printPage, openDefaultBrowser, assistant, assistantPage, clearConversation
    case tab1, tab2, tab3, tab4, tab5, tab6, tab7, tab8, tab9

    var id: String { rawValue }
    var title: String {
        switch self {
        case .newTab: "New Tab / search bar"
        case .closeTab: "Close tab"
        case .reopenTab: "Reopen closed tab"
        case .nextTab: "Next tab"
        case .previousTab: "Previous tab"
        case .toggleSidebar: "Show or hide tab sidebar"
        case .splitLeft: "Move tab / search to left split"
        case .splitRight: "Move tab / search to right split"
        case .separateSplit: "Separate split view"
        case .equalSplit: "Equal split widths"
        case .focusAddress: "Focus address bar"
        case .searchTabs: "Search tabs"
        case .savePage: "Save page as"
        case .printPage: "Print page"
        case .find: "Find on page"
        case .reload: "Reload page"
        case .back: "Go back"
        case .forward: "Go forward"
        case .zoomIn: "Zoom in"
        case .zoomOut: "Zoom out"
        case .actualSize: "Actual size"
        case .openDefaultBrowser: "Open page in default browser"
        case .assistant: "Show or hide Assistant"
        case .assistantPage: "Open Assistant page"
        case .clearConversation: "Clear conversation"
        case .tab9: "Select last tab"
        default: "Select tab \(rawValue.suffix(1))"
        }
    }

    var defaultShortcut: AssistantSidebarShortcut? {
        let key: String
        var modifiers = ["command", "control"]
        switch self {
        case .newTab: key = "t"; modifiers = ["command"]
        case .closeTab: key = "w"; modifiers = ["command"]
        case .reopenTab: key = "t"; modifiers = ["command", "shift"]
        case .nextTab: key = "\u{f703}"; modifiers.append("option")
        case .previousTab: key = "\u{f702}"; modifiers.append("option")
        case .toggleSidebar: key = "s"
        case .splitLeft: key = "\u{f702}"; modifiers = ["command"]
        case .splitRight: key = "\u{f703}"; modifiers = ["command"]
        case .focusAddress: key = "l"
        case .searchTabs: key = "a"; modifiers = ["command", "shift"]
        case .savePage: key = "s"; modifiers = ["command"]
        case .printPage: key = "p"; modifiers = ["command"]
        case .find: key = "f"; modifiers = ["command"]
        case .reload: key = "r"; modifiers = ["command"]
        case .back: key = "["; modifiers = ["command"]
        case .forward: key = "]"; modifiers = ["command"]
        case .zoomIn: key = "+"
        case .zoomOut: key = "-"
        case .actualSize: key = "0"
        case .openDefaultBrowser: key = "o"; modifiers = ["command", "shift"]
        case .assistant: return .default
        case .separateSplit, .equalSplit, .assistantPage, .clearConversation: return nil
        default: key = String(rawValue.suffix(1))
        }
        return AssistantSidebarShortcut(key: key, modifiers: modifiers)
    }
}

extension AppSettings {
    func shortcut(for command: BrowserCommand) -> AssistantSidebarShortcut? {
        if command == .assistant { return assistantSidebarShortcut }
        if let saved = browserShortcuts[command.rawValue] { return saved }
        guard let fallback = command.defaultShortcut else { return nil }
        // Keep an existing customised Assistant binding working during migration.
        guard !fallback.matches(assistantSidebarShortcut),
              !browserShortcuts.values.contains(where: { $0.matches(fallback) }) else { return nil }
        return fallback
    }

    func allowsExtensionAction(key: String) -> Bool {
        // Reader, Log Out and the Stickies service are outside BrowserCommand.
        guard !["r", "q", "y"].contains(key.lowercased()) else { return false }
        let binding = AssistantSidebarShortcut(key: key, modifiers: ["command", "shift"])
        return shortcutError(binding, for: nil) == nil
    }

    func shortcutError(_ shortcut: AssistantSidebarShortcut, for command: BrowserCommand?) -> String? {
        guard shortcut.isValid else { return "Include Command, Option or Control with one key." }
        let flags = Set(shortcut.modifiers)
        if flags == ["command"], ["q", "h", "m", "n", ",", "x", "c", "v", "a", "z", "b", "i", "u", "\r"].contains(shortcut.key.lowercased()) {
            return "That shortcut is used by a standard macOS or text-editing command."
        }
        if (flags == ["command", "control"] && shortcut.key.lowercased() == "f")
            || (flags == ["command", "shift"] && ["z", "n", "v"].contains(shortcut.key.lowercased()))
            || (flags == ["command", "option"] && ["h", "m", "c", "v"].contains(shortcut.key.lowercased()))
            || (flags == ["command", "option", "shift"] && shortcut.key.lowercased() == "v") {
            return "That shortcut is used by a standard macOS or text-editing command."
        }
        if let other = BrowserCommand.allCases.first(where: { $0 != command && self.shortcut(for: $0)?.matches(shortcut) == true }) {
            return "Already used by \(other.title). Choose another shortcut or change that action first."
        }
        return nil
    }

    @discardableResult
    func setShortcut(_ shortcut: AssistantSidebarShortcut, for command: BrowserCommand) -> String? {
        if let error = shortcutError(shortcut, for: command) { return error }
        if command == .assistant { assistantSidebarShortcut = shortcut }
        else { browserShortcuts[command.rawValue] = shortcut }
        return nil
    }

    func resetShortcut(_ command: BrowserCommand) -> String? {
        if let value = command.defaultShortcut, let error = shortcutError(value, for: command) { return error }
        if command == .assistant { assistantSidebarShortcut = .default }
        else { browserShortcuts.removeValue(forKey: command.rawValue) }
        return nil
    }
}

extension TabStore {
    func performSplitCommand(on side: BrowserSplitSide, settings: AppSettings) {
        let query = newTabSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if isNewTabSearchPresented, !query.isEmpty {
            settings.recordSearch(query)
            _ = openSearchInSplit(query, on: side)
        } else {
            placeSelectedTab(on: side)
        }
    }
}

private struct BrowserWindowFocusKey: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var isBrowserWindow: Bool? {
        get { self[BrowserWindowFocusKey.self] }
        set { self[BrowserWindowFocusKey.self] = newValue }
    }
}

private struct BrowserShortcutModifier: ViewModifier {
    @FocusedValue(\.isBrowserWindow) private var isBrowserWindow
    let command: BrowserCommand
    @ObservedObject var settings: AppSettings

    func body(content: Content) -> some View {
        let value = settings.shortcut(for: command)
        content
            .keyboardShortcut(settings.isCapturingShortcut || !(isBrowserWindow == true || BrowserWindowFocus.keyboardOwner != nil) ? nil : value.map {
                KeyboardShortcut($0.keyEquivalent, modifiers: $0.eventModifiers)
            })
            .disabled(!(isBrowserWindow == true || BrowserWindowFocus.keyboardOwner != nil))
    }
}

extension View {
    func kestrelShortcut(_ command: BrowserCommand, settings: AppSettings) -> some View {
        modifier(BrowserShortcutModifier(command: command, settings: settings))
    }
}

/// Route browser bindings that AppKit or Chromium can consume ahead of
/// SwiftUI's menu shortcuts. Scope them to the owning browser document.
struct BrowserWindowShortcuts: NSViewRepresentable {
    let tabs: TabStore
    let chat: AIChatStore
    let settings: AppSettings

    func makeNSView(context: Context) -> ShortcutView {
        ShortcutView(tabs: tabs, chat: chat, settings: settings)
    }

    func updateNSView(_ view: ShortcutView, context: Context) {}

    static func dismantleNSView(_ view: ShortcutView, coordinator: ()) {
        view.removeMonitor()
    }

    final class ShortcutView: NSView {
        #if canImport(CefSwiftUI)
        private static let commands: [BrowserCommand] = [
            .closeTab, .splitLeft, .splitRight, .focusAddress, .assistant, .assistantPage, .back, .forward, .find, .reload, .savePage
        ]
        #else
        private static let commands: [BrowserCommand] = [.closeTab, .splitLeft, .splitRight, .focusAddress]
        #endif

        private let tabs: TabStore
        private let chat: AIChatStore
        private let settings: AppSettings
        private var monitor: Any?

        init(tabs: TabStore, chat: AIChatStore, settings: AppSettings) {
            self.tabs = tabs
            self.chat = chat
            self.settings = settings
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, !self.settings.isCapturingShortcut else { return event }
                // Quit belongs to the application, including extension
                // popups. Chrome's renderer can otherwise consume Command-Q
                // without entering CEFApplication's normal termination flow.
                if NSApp.isActive, NSApp.modalWindow == nil,
                   NSApp.keyWindow?.sheetParent == nil, NSApp.keyWindow?.attachedSheet == nil,
                   event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
                   event.charactersIgnoringModifiers?.lowercased() == "q" {
                    NSApp.terminate(nil)
                    return nil
                }
                if let editor = NSApp.keyWindow?.firstResponder as? NSTextView,
                   editor.hasMarkedText(), [36, 53, 76].contains(event.keyCode) { return event }
                #if canImport(CefSwiftUI)
                if self.tabs.previewID != nil, NSApp.modalWindow == nil, window.attachedSheet == nil,
                   BrowserWindowFocus.keyboardOwner === window || self.tabs.previewOwnsKeyWindow(in: window) {
                    let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
                    if (event.keyCode == 53 && flags.isEmpty) || self.settings.shortcut(for: .closeTab)?.matches(event: event) == true {
                        self.tabs.dismissPreview()
                        return nil
                    }
                    if event.keyCode == 36 && flags == .command {
                        self.tabs.promotePreview()
                        return nil
                    }
                }
                #endif
                guard BrowserWindowFocus.keyboardOwner === window, window.attachedSheet == nil else { return event }
                #if canImport(CefSwiftUI)
                // Chromium already handles page events. Bridge only an ordinary
                // address field editor, leaving composition and browser commands alone.
                if event.modifierFlags.intersection([.command, .option, .control, .shift]) == [.command, .shift],
                   let editor = window.firstResponder as? NSTextView, !editor.hasMarkedText(),
                   AddressTextField.Field.fields.allObjects.contains(where: {
                       $0.window === window && $0.focusTarget != nil && $0.currentEditor() === editor
                   }),
                   let key = event.charactersIgnoringModifiers?.lowercased(),
                   self.settings.allowsExtensionAction(key: key),
                   let id = self.tabs.extensionActionID(forKey: key) {
                    if !event.isARepeat { self.tabs.showExtensionAction(id) }
                    return nil
                }
                #endif
                guard let command = Self.commands.first(where: { command in
                    guard let shortcut = self.settings.shortcut(for: command) else { return false }
                    return shortcut.matches(event: event)
                }) else { return event }
                switch command {
                case .back:
                    guard self.tabs.selectedBrowser.canGoBack else { return event }
                    self.tabs.selectedBrowser.goBack()
                case .forward:
                    guard self.tabs.selectedBrowser.canGoForward else { return event }
                    self.tabs.selectedBrowser.goForward()
                case .closeTab: self.tabs.closeSelectedTab()
                case .splitLeft: self.tabs.performSplitCommand(on: .left, settings: self.settings)
                case .splitRight: self.tabs.performSplitCommand(on: .right, settings: self.settings)
                case .focusAddress: self.tabs.requestAddressFieldFocus()
                #if canImport(CefSwiftUI)
                case .find: self.tabs.requestFindInPage()
                case .reload:
                    guard !self.tabs.isAssistantTab(self.tabs.selectedID), !self.tabs.selectedTabHasNoPage else { return event }
                    if !event.isARepeat { self.tabs.selectedBrowser.reload() }
                case .savePage:
                    guard self.tabs.pageURL(for: self.tabs.selectedID) != nil else { return event }
                    if !event.isARepeat { self.tabs.selectedBrowser.savePage() }
                #endif
                case .assistant:
                    // The renderer can keep keyboard focus when a file
                    // picker closes over the Assistant sidebar.
                    withAnimation(.snappy(duration: 0.22)) {
                        AssistantChatLauncher.toggle(tabs: self.tabs, chat: self.chat)
                    }
                case .assistantPage:
                    withAnimation(.snappy(duration: 0.22)) {
                        AssistantChatLauncher.showCurrent(tabs: self.tabs, chat: self.chat)
                    }
                default: return event
                }
                return nil
            }
        }

        func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}

extension AssistantSidebarShortcut {
    func matches(event: NSEvent) -> Bool {
        let actualKey: String
        switch event.keyCode {
        case 123: actualKey = "\u{f702}"
        case 124: actualKey = "\u{f703}"
        default: actualKey = event.charactersIgnoringModifiers?.lowercased() ?? ""
        }
        guard actualKey == key.lowercased() else { return false }
        var expected: NSEvent.ModifierFlags = []
        for modifier in modifiers {
            switch modifier {
            case "command": expected.insert(.command)
            case "option": expected.insert(.option)
            case "control": expected.insert(.control)
            case "shift": expected.insert(.shift)
            default: return false
            }
        }
        return event.modifierFlags.intersection([.command, .option, .control, .shift]) == expected
    }
}
#endif
