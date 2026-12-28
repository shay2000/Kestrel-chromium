#if canImport(SwiftUI) && canImport(CefSwiftUI)

import SwiftUI

/// The app's menu contributions. The Extensions menu is only built when the
/// setting is on: Kestrel never reaches into the global menu bar, it simply
/// chooses whether to contribute a command menu.
struct KestrelCommands: Commands {
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var windows: BrowserWindows
    @ObservedObject var tabs: TabStore
    @ObservedObject var chat: AIChatStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: KestrelUpdater
    @ObservedObject private var extensionCatalogue = ChromiumInstalledExtensions.shared

    @FocusedValue(\.isBrowserWindow) private var browserFocus

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Private Window") { openWindow(id: "private") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .help("Browse in a separate, temporary session")
        }
        // Private windows opt out of every command targeting the last ordinary document.
        if browserFocus != false {
            documentCommands
            CommandMenu("Debug") {
                Button("Mac Diagnostics…") { MacDiagnostics.shared.show(from: tabs.documentWindow) }
                    .disabled(BrowserWindowFocus.hasPrivateWindow)
                    .help("Run local performance and power checks with all private windows closed")
            }
        }
    }

    @CommandsBuilder private var documentCommands: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Kestrel") { KestrelBranding.showAboutPanel() }
            Button("Check for Updates…", action: updater.checkForUpdates)
                .disabled(!updater.canCheckForUpdates)
        }

        CommandGroup(replacing: .printItem) {
            Button("Save Page As…") { tabs.selectedBrowser.savePage() }
                .kestrelShortcut(.savePage, settings: settings)
                .disabled(tabs.pageURL(for: tabs.selectedID) == nil)
            Button("Print…") { tabs.selectedBrowser.printPage() }
                .kestrelShortcut(.printPage, settings: settings)
                .disabled(tabs.pageURL(for: tabs.selectedID) == nil)
            Button("PDF Settings…") { tabs.openChromiumPage("chrome://settings/content/pdfDocuments") }
        }

        CommandGroup(after: .newItem) {
            Button("New Tab") {
                withAnimation(.snappy(duration: 0.20)) { tabs.newTabCommand() }
            }
            .help("Open the New Tab dashboard for a website, search or AI question")
            .kestrelShortcut(.newTab, settings: settings)
            Button("Close Tab") {
                withAnimation(.snappy(duration: 0.20)) { tabs.closeSelectedTab() }
            }
            .help("Close the selected tab")
            .kestrelShortcut(.closeTab, settings: settings)
            Button("Reopen Closed Tab") {
                withAnimation(.snappy(duration: 0.20)) { tabs.reopenClosedTab() }
            }
            .help("Restore the most recently closed tab")
            .kestrelShortcut(.reopenTab, settings: settings)
            .disabled(tabs.recentlyClosedTabs.isEmpty)
            Button("Reopen Closed Window") { windows.reopen { openWindow(id: "browser") } }
                .disabled(windows.closed.isEmpty)
            if !tabs.recentlyClosedTabs.isEmpty {
                Menu("Recently Closed") {
                    ForEach(Array(tabs.recentlyClosedTabs.reversed())) { page in
                        let time = tabs.closedAt[page.id]?.formatted(date: .omitted, time: .shortened) ?? ""
                        Button { tabs.reopenClosedTab(id: page.id) } label: {
                            Label {
                                Text("\(page.displayTitle.prefix(52))   \(time)")
                            } icon: {
                                PageFaviconView(tab: page, isSelected: false, drawsTile: false)
                            }
                        }
                    }
                }
            }
        }

        CommandMenu("Tabs") {
            Button("Search Tabs…") { tabs.library = .tabs }
                .kestrelShortcut(.searchTabs, settings: settings)
            Button("Next Tab") { tabs.selectNext() }
                .help("Select the next tab")
                .kestrelShortcut(.nextTab, settings: settings)
            Button("Previous Tab") { tabs.selectPrevious() }
                .help("Select the previous tab")
                .kestrelShortcut(.previousTab, settings: settings)
            Menu("Select Tab") {
                ForEach(1...9, id: \.self) { index in
                    Button(index == 9 ? "Last Tab" : "Select Tab \(index)") {
                        if index == 9 {
                            tabs.selectLastTab()
                        } else {
                            tabs.selectTab(atOneBasedIndex: index)
                        }
                    }
                    .help(index == 9 ? "Select the last tab" : "Select tab \(index)")
                    .kestrelShortcut(BrowserCommand(rawValue: "tab\(index)")!, settings: settings)
                    .disabled(tabs.tabs.count < (index == 9 ? 1 : index))
                }
            }
            Divider()
            ProfileMenu(tabs: tabs)
            if !windows.moveDestinations.isEmpty, let id = tabs.collection.selectedID {
                Menu("Move Tab to Window") {
                    ForEach(windows.moveDestinations) { destination in
                        Button("Window \(destination.number)") {
                            if !windows.movePage(id, from: tabs, to: destination) { NSSound.beep() }
                        }
                    }
                }.disabled(!tabs.canMoveSelectedPage)
            }
            Menu("Workspaces") { WorkspaceActions(tabs: tabs) }.disabled(!tabs.canSwitchWorkspace)
            Button("Group with Neighbour…") {
                if let target = tabs.neighbourForGroup(tabs.selectedID) { tabs.groupTab(tabs.selectedID, with: target) }
            }
            .keyboardShortcut("g", modifiers: [.command, .option])
            .disabled(tabs.neighbourForGroup(tabs.selectedID) == nil)
            if let group = tabs.selectedTab?.group {
                Button("Ungroup Tabs") { tabs.ungroup(group.id) }
            }
            if let tab = tabs.selectedTab {
                Button(tab.isPinned ? "Unpin Tab" : "Pin Tab") {
                    tabs.setPinned(!tab.isPinned, for: tab.id)
                }
                .disabled(!tab.isPinned && (!tab.canPin || tabs.collection.pinnedTabs.count >= PinnedTabArchive.maximumCount))
            }
            PowerModeMenu()
            Button("Sleep Inactive Tabs") { tabs.sleepInactiveTabs() }
            Button("Clean Up Tabs…") { tabs.requestCleanup(for: tabs.selectedID) }
                .disabled(tabs.cleanupInProgress)
            if tabs.canUndoCleanup {
                Button("Undo Cleanup") { tabs.undoCleanup() }
            }
            Button(tabs.isSidebarVisible ? "Hide Tab Sidebar" : "Show Tab Sidebar") {
                withAnimation(.snappy(duration: 0.22)) { tabs.isSidebarVisible.toggle() }
            }
            .help(tabs.isSidebarVisible ? "Hide the tab list" : "Show the tab list")
            // ⌘S belongs to the browser's Save Page action. Keep the
            // Kestrel-only sidebar toggle on a chord Chrome does not use.
            .kestrelShortcut(.toggleSidebar, settings: settings)
            Button("Move Tab to Left Split") { splitAction(on: .left) }
                .help("Place the selected tab in the left side of a split view")
                .kestrelShortcut(.splitLeft, settings: settings)
            Button("Move Tab to Right Split") { splitAction(on: .right) }
                .help("Place the selected tab in the right side of a split view")
                .kestrelShortcut(.splitRight, settings: settings)
            Button(tabs.split?.stacked == true ? "Side by Side" : "Stack Panes") { tabs.toggleStack() }
                .disabled(tabs.split == nil)
            if !tabs.thirdCandidates.isEmpty {
                Menu("Add Third Pane") {
                    let choices = tabs.thirdCandidates
                    ForEach(choices.prefix(10)) { tab in
                        Button(tab.displayTitle) { tabs.addThirdPane(tab.id) }
                    }
                    ForEach(Array(stride(from: 10, to: choices.count, by: 20)), id: \.self) { start in
                        let end = min(choices.count, start + 20)
                        Menu("Tabs \(start + 1)–\(end)") {
                            ForEach(choices[start..<end]) { tab in
                                Button(tab.displayTitle) { tabs.addThirdPane(tab.id) }
                            }
                        }
                    }
                }
            }
            Button("Focus Next Pane") { tabs.focusNextPane() }
                .keyboardShortcut("]", modifiers: [.command, .option])
                .disabled(tabs.split == nil)
            Button(tabs.compactPage == nil ? "Move to Compact Window" : "Return Compact Page") {
                tabs.toggleCompactPage()
            }.disabled(tabs.compactPage == nil && (tabs.split != nil || !tabs.canSwitchWorkspace || tabs.actionContext(for: tabs.selectedID) == nil))
            Button("Separate Split View") {
                tabs.separateSplit(containing: tabs.selectedID)
            }
            .help("Turn the selected pane back into a regular tab")
            .kestrelShortcut(.separateSplit, settings: settings)
            .disabled(tabs.split == nil)
            Button("Equal Split Widths") { tabs.resizeSplit(to: 0.5) }
                .help("Give both split-view panes equal width")
                .kestrelShortcut(.equalSplit, settings: settings)
                .disabled(tabs.split == nil)
        }

        CommandMenu("Navigate") {
            if let playback = tabs.playback, playback.id == tabs.selectedID,
               playback.document == tabs.selectedBrowser.documentID {
                Menu("Playback") {
                    Button("Play or Pause") { tabs.controlPlayback(.toggle) }
                    Button("Back 10 Seconds") { tabs.controlPlayback(.backward) }.disabled(!playback.seekable)
                    Button("Forward 10 Seconds") { tabs.controlPlayback(.forward) }.disabled(!playback.seekable)
                }
            }
            Button("Focus Address Bar") { tabs.requestAddressFieldFocus() }
                .help("Move the keyboard focus to the address and search field")
                .kestrelShortcut(.focusAddress, settings: settings)
            Button("Find on Page") { tabs.requestFindInPage() }
                .help("Find text in the current web page")
                .kestrelShortcut(.find, settings: settings)
                .disabled(tabs.isAssistantTab(tabs.selectedID) || tabs.selectedTabHasNoPage)
            Button("Reader Mode") { tabs.showReader() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(tabs.actionContext(for: tabs.selectedID) == nil || tabs.compactPage?.id == tabs.selectedID)
            if #available(macOS 15, *) {
                Button("Translate Page…") { tabs.showReader(translate: true) }
                    .disabled(tabs.actionContext(for: tabs.selectedID) == nil || tabs.compactPage?.id == tabs.selectedID)
            }
            Button("Reload Page") { tabs.selectedBrowser.reload() }
                .help("Reload the current web page")
                .kestrelShortcut(.reload, settings: settings)
                .disabled(tabs.isAssistantTab(tabs.selectedID) || tabs.selectedTabHasNoPage)
            Button("Go Back") { tabs.selectedBrowser.goBack() }
                .kestrelShortcut(.back, settings: settings)
                .help("Return to the previous page in this tab")
                .disabled(!tabs.selectedBrowser.canGoBack)
            Button("Go Forward") { tabs.selectedBrowser.goForward() }
                .kestrelShortcut(.forward, settings: settings)
                .help("Move to the next page in this tab")
                .disabled(!tabs.selectedBrowser.canGoForward)
            Divider()
            Button("Zoom In") { tabs.selectedBrowser.changePageZoom(by: 0.1) }
                .help("Make the current web page larger")
                .kestrelShortcut(.zoomIn, settings: settings)
            Button("Zoom Out") { tabs.selectedBrowser.changePageZoom(by: -0.1) }
                .help("Make the current web page smaller")
                .kestrelShortcut(.zoomOut, settings: settings)
            Button("Actual Size") { tabs.selectedBrowser.resetPageZoom() }
                .help("Reset the current web page to its default size")
                .kestrelShortcut(.actualSize, settings: settings)
            Divider()
            Button("Saved Zoom Levels…") { tabs.openChromiumPage("chrome://settings/content/zoomLevels") }
            Button("Site Permissions & Browser Settings…") {
                tabs.openChromiumPage("chrome://settings/content")
            }
            Button("History by Date…") { tabs.library = .history }
            Button("Browsing History…") {
                tabs.openChromiumPage("chrome://history")
            }
            Button("Downloads…") {
                tabs.openChromiumPage("chrome://downloads")
            }
        }

        CommandGroup(after: .newItem) {
            // Explicitly opens the current page outside Kestrel. Chromium
            // handles WebAuthn in-app; the command remains available as a
            // user-controlled fallback for sites or authenticators that fail.
            Button("Open Page in Default Browser") {
                _ = tabs.openSelectedPageInDefaultBrowser()
            }
            .kestrelShortcut(.openDefaultBrowser, settings: settings)
            .disabled(tabs.pageURL(for: tabs.selectedID) == nil)
            .help("Open this page in your default browser, where macOS Passwords and passkeys are available.")
        }

        CommandMenu("Assistant") {
            Button(chat.isSidebarVisible ? "Hide Assistant" : "Show Assistant") {
                withAnimation(.snappy(duration: 0.22)) { AssistantChatLauncher.toggle(tabs: tabs, chat: chat) }
            }
            .help(chat.isSidebarVisible ? "Hide the Assistant sidebar beside the current page" : "Show the Assistant sidebar beside the current page")
            .kestrelShortcut(.assistant, settings: settings)

            Button("Open Assistant Page") {
                withAnimation(.snappy(duration: 0.22)) {
                    AssistantChatLauncher.showCurrent(tabs: tabs, chat: chat)
                }
            }
            .help("Open the Assistant as a full page")
            .kestrelShortcut(.assistantPage, settings: settings)

            Button("Clear Conversation") { chat.clearConversation() }
                .help("Remove the messages from the current conversation")
                .kestrelShortcut(.clearConversation, settings: settings)
                .disabled(chat.items.isEmpty)
            Divider()
            AssistantChatMenuItems(chat: chat) { conversationID in
                withAnimation(.snappy(duration: 0.22)) {
                    AssistantChatLauncher.open(conversationID, tabs: tabs, chat: chat)
                }
            }
        }

        if settings.extensions.menuBarVisible {
            CommandMenu("Extensions") {
                if BundledBlocker.launch == .managed {
                    Button("Manage uBlock Origin Lite…") { tabs.openChromiumExtensions() }
                } else {
                    Toggle("Built-in Ad Blocking (Restart Required)", isOn: $settings.bundledBlockerEnabled)
                }
                Divider()
                Button("Show Extensions") { tabs.showExtensionMenu(for: tabs.selectedID) }
                    .disabled(!tabs.canShowExtensionActions(for: tabs.selectedID))
                Button("Manage Extensions…") { tabs.openChromiumExtensions() }
                Button("Extension Keyboard Shortcuts…") { tabs.openChromiumPage("chrome://extensions/shortcuts") }
                Button("Open Chrome Web Store…") { _ = tabs.newTab(urlString: "https://chromewebstore.google.com/category/extensions") }
                    .help("Browse and install extensions from the Chrome Web Store")
                Button("Extension Settings and Imports…") {
                    settings.showExtensionSettings = true
                    openSettings()
                }
                // Dynamic action discovery must not move the fixed commands
                // under a pointer while the menu is tracking.
                if !extensionCatalogue.actions.isEmpty { Divider() }
                ForEach(extensionCatalogue.actions) { item in
                    Button(item.name) { tabs.showExtensionAction(item.id) }
                        .disabled(!tabs.canShowExtensionActions(for: tabs.selectedID))
                }
            }
        }
    }

    private func splitAction(on side: BrowserSplitSide) {
        withAnimation(.snappy(duration: 0.24)) {
            tabs.performSplitCommand(on: side, settings: settings)
        }
    }
}

#endif
