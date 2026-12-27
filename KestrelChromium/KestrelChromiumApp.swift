#if canImport(SwiftUI) && canImport(CefSwiftUI)

import CefSwiftUI
import SwiftUI
import ObjectiveC

@main
struct KestrelChromiumApp: CefSwiftApp {
    /// Disposable desktop launches must never reach the user's Keychain.
    private static let auditLaunch = CommandLine.arguments.contains("--kestrel-desktop-audit")
        || CommandLine.arguments.contains("--use-mock-keychain")

    @StateObject private var settings: AppSettings
    @StateObject private var windows: BrowserWindows
    @StateObject private var chat: AIChatStore
    @StateObject private var mcpServer: KestrelMCPServer
    @StateObject private var branding: KestrelBranding
    @StateObject private var updater: KestrelUpdater

    static var cefConfiguration: CefConfiguration {
        var configuration = CefConfiguration()
        if BrowserProfile.activeID != nil {
            let root = BrowserProfile.chromiumRoot(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
            configuration.rootCachePath = root
            configuration.cachePath = root
        }
        configuration.noSandbox = false
        // Keep enterprise preferences separate from Kestrel UI defaults and Google Chrome.
        configuration.chromePolicyID = "com.shayprasad.Kestrel.policy"
        if Self.auditLaunch { configuration.safeStorage = .mockKeychain }
        configuration.windowlessRenderingEnabled = false
        configuration.defaultRuntimeStyle = .chrome
        // Match WebKit's page-first chrome without changing macOS scrollbar preferences.
        configuration.extraCommandLineSwitches.updateValue(nil, forKey: "hide-scrollbars")
        // Chrome’s preview can stall in an embedded child window. Use the macOS print panel.
        configuration.extraCommandLineSwitches.updateValue(nil, forKey: "disable-print-preview")
        // Retain the pinned Chromium engine identity and matching client hints.
        configuration.extraCommandLineSwitches.merge(BrowserExtensionHost.commandLineSwitches()) { _, new in new }
        return configuration
    }

    @MainActor
    init() {
        BrowserExtensionHost.removeSupersededOnLaunch()
        CefScriptRunner.shared.installBridge()
        CefPasskeyHandoff.shared.installBridge()
        let importedLegacyChats = BrowserProfile.activeID == nil && LegacyAssistantArchiveMigration.importIfNeeded(
            defaults: .standard,
            from: LegacyAssistantArchiveMigration.preferencesURL(accountHome: FileManager.default.homeDirectoryForCurrentUser)
        )
        let settings = AppSettings(defaults: BrowserProfile.defaults)
        settings.seedDefaultBookmarksIfNeeded()
        if Self.auditLaunch { settings.agentMCP.isEnabled = false }
        let tabs = TabStore(
            searchEngine: settings.searchEngine,
            pinnedTabsDefaults: BrowserProfile.defaults
        )
        let windows = BrowserWindows(first: tabs, settings: settings)
        CefRuntime.shared.onChromeUIBrowserCreated = { [weak windows] browser in
            windows?.active.routeChromeUIBrowser(browser)
        }
        let chat = AIChatStore()
        ChromiumInstalledExtensions.shared.nativePinnedActions = { [weak windows] installed in
            windows?.active.pinnedExtensionActions(installed) ?? []
        }
        let mcpServer = KestrelMCPServer(credentialService: KestrelMCPServer.tokenService + BrowserProfile.suffix)
        let updater = KestrelUpdater()

        chat.settingsProvider = { [weak settings] in
            (settings?.ai ?? .default, settings?.secrets ?? Secrets.defaultProvider())
        }
        chat.savedConversationsProvider = { [weak settings] in
            settings?.assistantConversations ?? []
        }
        chat.savedConversationsWriter = { [weak settings] conversations in
            settings?.assistantConversations = conversations
        }
        chat.loadSavedConversations()
        if CommandLine.arguments.contains("--kestrel-desktop-audit") {
            let domain = Bundle.main.bundleIdentifier ?? "com.shayprasad.Kestrel"
            let data = BrowserProfile.defaults.data(forKey: "kestrel.assistant.conversations.v1")
            let decoded = data.flatMap { try? JSONDecoder().decode([AssistantConversation].self, from: $0) }
            let line = "KESTREL_DESKTOP archive settings=\(settings.assistantConversations.count) chat=\(chat.savedConversations.count) domain=\(decoded?.count ?? -1) bytes=\(data?.count ?? 0) bundle=\(Bundle.main.bundleIdentifier ?? "nil") home=\(NSHomeDirectory()) keys=\(BrowserProfile.defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("kestrel.") }.count) migrated=\(importedLegacyChats)\n"
            try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
            var eventCount = 0
            _ = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
                if event.type == .keyDown, event.keyCode == 90,
                   event.modifierFlags.intersection([.command, .control, .option, .shift]) == [.command, .control, .option] {
                    // Failure-only CI probe: invoke the real bound AppKit
                    // menu item. The harness retains the failed user attempt.
                    RunLoop.main.perform(inModes: [.default]) {
                        MainActor.assumeIsolated {
                            let menu = NSApp.mainMenu?.items.first(where: { $0.title == "Navigate" || $0.submenu?.title == "Navigate" })?.submenu
                            if let menu, let index = menu.items.firstIndex(where: { $0.title == "Site Permissions & Browser Settings…" }) {
                                try? FileHandle.standardError.write(contentsOf: Data("KESTREL_DESKTOP nativeMenuProbe invoking\n".utf8))
                                menu.performActionForItem(at: index)
                            }
                        }
                    }
                    return nil
                }
                let chord = event.type == .keyDown && !event.modifierFlags.intersection([.command, .option, .control]).isEmpty
                if eventCount < 160 && (chord || event.type == .leftMouseDown) {
                    eventCount += 1
                    let root = event.window?.contentView
                    let hit = event.type == .leftMouseDown ? root?.hitTest(root?.convert(event.locationInWindow, from: nil) ?? .zero) : nil
                    let responder = event.window?.firstResponder
                    let trace = "KESTREL_DESKTOP event type=\(event.type.rawValue) code=\(event.type == .keyDown ? Int(event.keyCode) : -1) flags=\(event.modifierFlags.rawValue) responder=\(responder.map { String(describing: type(of: $0)) } ?? "nil") hit=\(hit.map { String(describing: type(of: $0)) } ?? "nil")\n"
                    try? FileHandle.standardError.write(contentsOf: Data(trace.utf8))
                }
                return event
            }
            for delay in [2.0, 5.0, 10.0, 20.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    let focus = "KESTREL_DESKTOP focus active=\(NSApp.isActive) key=\(NSApp.keyWindow?.windowNumber ?? -1) main=\(NSApp.mainWindow?.windowNumber ?? -1) owner=\(BrowserWindowFocus.keyboardOwner?.windowNumber ?? -1) parent=\(NSApp.keyWindow?.parent?.windowNumber ?? -1) modal=\(NSApp.modalWindow != nil) fields=\(AddressTextField.Field.fields.allObjects.count) editors=\(AddressTextField.Field.fields.allObjects.filter { $0.currentEditor() != nil }.count) accepting=\(CefRuntime.shared.isAcceptingBrowsers)\n"
                    try? FileHandle.standardError.write(contentsOf: Data(focus.utf8))
                    if delay == 5.0 {
                        let owner = BrowserWindowFocus.keyboardOwner
                        let root = owner?.contentView
                        let description = "KESTREL_DESKTOP root class=\(root.map { String(describing: type(of: $0)) } ?? "nil") accepts=\(root?.acceptsFirstResponder ?? false)\n"
                        try? FileHandle.standardError.write(contentsOf: Data(description.utf8))
                        for name in ["Navigate", "Tabs"] {
                            let items = NSApp.mainMenu?.items.first(where: { $0.title == name || $0.submenu?.title == name })?.submenu?.items ?? []
                            for item in items where ["Site Permissions & Browser Settings…", "Browsing History…", "Downloads…", "Move Tab to Right Split"].contains(item.title) {
                                let target = item.target.map { object -> String in
                                    let targetClass: AnyClass = Swift.type(of: object)
                                    let origin = class_getImageName(targetClass).map { String(cString: $0) } ?? "nil"
                                    return "\(NSStringFromClass(targetClass))@\(origin)"
                                } ?? "nil"
                                let trace = "KESTREL_DESKTOP menu group=\(name) title=\(item.title) enabled=\(item.isEnabled) action=\(item.action.map(NSStringFromSelector) ?? "nil") target=\(target)\n"
                                try? FileHandle.standardError.write(contentsOf: Data(trace.utf8))
                            }
                        }
                    }
                }
            }
        }
        chat.localTitleGenerator = { prompt, answer in
            // The chat store already falls back to a short prompt title.
            // Never interrupt a reply or change the user-selected provider.
            guard KestrelPower.shared.effective == .pluggedIn else { return nil }
            return await AppleLocalModelProvider.generateConversationTitle(prompt: prompt, answer: answer)
        }
        chat.autoApproveSafeBrowsingProvider = { [weak settings] in
            settings?.autoApproveSafeBrowsing ?? false
        }
        tabs.personalProfileProvider = { [weak settings] in settings?.personalProfile ?? PersonalProfile() }
        chat.profileFieldAvailabilityProvider = { [weak settings] in Array(settings?.personalProfile.formValues.keys ?? Dictionary<String,String>().keys).sorted() }
        chat.profileFillPreviewProvider = { [weak windows] context in await windows?.agentStore.prepareProfileFill(context) }
        chat.backgroundTaskBinding = { [weak windows] id in
            windows?.bindBackground(id)
        }
        chat.currentBrowserContextProvider = { [weak windows, weak chat] in
            if let id = chat?.backgroundTaskTabID { return windows?.agentStore.actionContext(for: id) }
            return windows?.agentStore.currentActionContext
        }
        chat.checkoutHandoffProvider = { [weak windows] context in
            return await windows?.agentStore.requiresCheckoutHandoff(context) ?? true
        }
        chat.pageContextProvider = { [weak windows] context, mode, limit, question in
            guard let tabs = windows?.agentStore else {
                return nil
            }
            guard let context else { return nil }
            return await tabs.capturePageContext(for: context, limit: limit, includeControls: mode == .operatorMode, query: question)
        }
        chat.pageImageProvider = { [weak windows] context in
            await windows?.agentStore.captureAgentPageImage(for: context)
        }
        chat.searchEngineProvider = { [weak windows] in
            windows?.agentStore.searchEngine ?? .default
        }
        let exaSearch: @MainActor (String, Int) async throws -> WebSearchOutcome? = { [weak settings] query, limit in
            guard let settings, settings.exaSearchEnabled else { return nil }
            let key = try await ExaCredentialResolver.resolve(from: settings.secrets)
            return try await ExaSearchProvider(apiKey: key).search(query: query, limit: limit)
        }
        chat.agenticWebSearchContextProvider = exaSearch
        chat.webSearchContextProvider = { [weak windows] query, mode, limit in
            // Exa is opt-in and replaces the browser search only for ordinary
            // web research. Image search is still a browser task. A missing key
            // or a failed request is reported as itself; Kestrel never silently
            // falls back to another search service.
            if mode == .web, let outcome = try await exaSearch(query, limit) {
                return outcome
            }
            guard let tabs = windows?.agentStore else { return .empty }
            // A browser-scraped results page has no structured result list, so
            // it grounds the answer without producing clickable cards.
            return WebSearchOutcome(context: await tabs.searchAndCapture(query: query, mode: mode, limit: limit))
        }
        chat.openExternalURL = { [weak windows] url in
            guard let tabs = windows?.agentStore else { return }
            // A citation loads in a background tab: the page is ready to read
            // from the tab rail, but clicking a source does not switch the
            // window away from the chat or drag the browser chrome over it.
            _ = tabs.newTab(urlString: url.absoluteString, select: false)
        }
        chat.userContextProvider = { [weak settings] in
            guard let settings, settings.shareRegionWithAssistant else { return nil }
            return AssistantUserContext.description()
        }
        chat.regionNameProvider = { [weak settings] in
            guard let settings, settings.shareRegionWithAssistant else { return nil }
            return AssistantUserContext.regionName()
        }
        chat.actionExecutor = { [weak windows, weak chat] action, context in
            guard let tabs = windows?.agentStore, let chat else {
                return ActionResult(kind: action.kind, status: .failed, summary: action.summary, detail: "No browser is attached.")
            }
            return await tabs.perform(action, for: context, requiresProductOptionGroup: chat.requiresVerifiedProductOptionGroup)
        }

        chat.externalActionDidChange = { [weak mcpServer] id, status in
            mcpServer?.activity.update(id, status: status)
        }
        let control = mcpServer.control
        windows.onActivePageChange = { [weak control] in
            control?.revokeOnSelectionChange()
        }
        control.current = { [weak windows] in
            guard BrowserProfile.activeID == nil, !BrowserWindowFocus.privateWindowActive, let tabs = windows?.active,
                  let context = tabs.currentActionContext, !tabs.selectedBrowser.isLoading,
                  tabs.selectedBrowser.navigationFailure == nil else { return nil }
            return MCPControl.Page(context: context, document: tabs.selectedBrowser.documentID)
        }
        control.cancel = { [weak chat] in chat?.cancelExternalControl() }
        chat.externalApprovalAllowed = { false }
        mcpServer.configure(
            settingsProvider: { [weak settings] in settings?.agentMCP ?? .default },
            toolHandler: { [weak settings, weak windows, weak chat, weak control] call in
                guard let settings, let tabs = windows?.active, let chat else {
                    return KestrelMCPToolReply(text: "Kestrel is not ready to handle this request.", isError: true)
                }

                switch call.name {
                case "kestrel_get_active_tab":
                    guard settings.agentMCP.sharesActiveTabMetadata else {
                        return KestrelMCPToolReply(text: "Active-tab metadata sharing is disabled in Kestrel Settings.", isError: true)
                    }
                    guard let context = tabs.currentActionContext else {
                        return KestrelMCPToolReply(text: "There is no active browser tab.", isError: true)
                    }
                    let title = Redaction.redacted(tabs.selectedBrowser.pageTitle)
                    let url = PageContextBuilder.safeURLString(URL(string: context.pageURL))
                    return KestrelMCPToolReply(text: "Title: \(title)\nURL: \(url)")

                case "kestrel_read_active_page":
                    guard settings.agentMCP.allowsPageReads else {
                        return KestrelMCPToolReply(text: "Page-text sharing is disabled in Kestrel Settings.", isError: true)
                    }
                    guard let context = tabs.currentActionContext,
                          let page = await tabs.capturePageContext(
                            for: context,
                            limit: call.maxCharacters ?? PageContextBuilder.defaultCharacterLimit
                          ) else {
                        return KestrelMCPToolReply(text: "The active page changed or could not be read. Try again on the current page.", isError: true)
                    }
                    let payload: [String: Any] = [
                        "title": page.title,
                        "url": page.url,
                        "text": page.textSnapshot,
                        "truncated": page.wasTruncated
                    ]
                    guard let data = try? JSONSerialization.data(withJSONObject: payload),
                          let text = String(data: data, encoding: .utf8) else {
                        return KestrelMCPToolReply(text: "The page result could not be encoded.", isError: true)
                    }
                    return KestrelMCPToolReply(text: text)

                case "kestrel_get_action_status":
                    guard let rawID = call.requestID, let id = UUID(uuidString: rawID),
                          let status = chat.externalActionStatus(id) else {
                        return KestrelMCPToolReply(text: "Unknown or expired action requestID. Only the last 16 requests in this app session are retained.", isError: true)
                    }
                    return KestrelMCPToolReply(text: "Action \(id.uuidString): \(status). This status contains no page evidence.")

                case "kestrel_request_browser_action":
                    guard let rawAction = call.action else {
                        return KestrelMCPToolReply(text: "An allow-listed action name is required.", isError: true)
                    }
                    var value: [String: Any] = ["action": rawAction]
                    if let url = call.url { value["url"] = url }
                    if let query = call.query { value["query"] = query }
                    do {
                        let action = try BrowserActionDecoder.decode(jsonObject: value)
                        guard !action.isReadOnly else {
                            return KestrelMCPToolReply(text: "Page reads use the separate permission-gated read tool.", isError: true)
                        }
                        guard let control, let page = control.current?(), control.valid else {
                            return KestrelMCPToolReply(text: "There is no active browser tab.", isError: true)
                        }
                        let approvalCheck = control.approvalCheck(for: page)
                        guard let proposalID = chat.requestExternalAction(action, context: page.context) else {
                            return KestrelMCPToolReply(text: "Another action is already waiting for approval in Kestrel.", isError: true)
                        }
                        chat.externalApprovalAllowed = approvalCheck
                        return KestrelMCPToolReply(text: "requestID: \(proposalID.uuidString)\nStatus: waiting_for_approval. Nothing will run until the user approves it in Kestrel. Pause for the user, then check kestrel_get_action_status; do not repeat this request or claim success yet.", actionID: proposalID)
                    } catch let error as BrowserActionDecoder.DecodingError {
                        return KestrelMCPToolReply(text: error.reason, isError: true)
                    } catch {
                        return KestrelMCPToolReply(text: "The requested browser action was not valid.", isError: true)
                    }

                default:
                    return KestrelMCPToolReply(text: "That Kestrel MCP tool is not available.", isError: true)
                }
            }
        )

        if settings.agentMCP.isEnabled { mcpServer.start(allowKeychainInteraction: false) }

        _settings = StateObject(wrappedValue: settings)
        _windows = StateObject(wrappedValue: windows)
        _chat = StateObject(wrappedValue: chat)
        _mcpServer = StateObject(wrappedValue: mcpServer)
        _branding = StateObject(wrappedValue: KestrelBranding(settings: settings))
        _updater = StateObject(wrappedValue: updater)
    }

    var body: some Scene {
        WindowGroup("Kestrel", id: "browser") {
            BrowserDocument(windows: windows, chat: chat, settings: settings)
                .environmentObject(mcpServer.control)
                .onAppear {
                    KestrelPower.shared.refresh()
                    ScrollRefresh.shared.install()
                }
                .frame(minWidth: 700, minHeight: 520)
                .preferredColorScheme(branding.colorScheme)
                .animation(.easeInOut(duration: 0.22), value: settings.appearanceMode)

        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1_200, height: 800)
        .commands {
            KestrelCommands(windows: windows, tabs: windows.active, chat: chat, settings: settings, updater: updater)
        }

        WindowGroup("Private Browsing", id: "private") {
            PrivateBrowserView(searchEngine: settings.searchEngine)
                .preferredColorScheme(.dark)
                .focusedSceneValue(\.isBrowserWindow, false)
                .onAppear { mcpServer.control.revokeForPrivateWindow() }
                .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                    if BrowserWindowFocus.privateWindowActive { mcpServer.control.revokeForPrivateWindow() }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commandsRemoved()
        .handlesExternalEvents(matching: [])
        .defaultSize(width: 1000, height: 700)

        Settings {
            SettingsView(settings: settings, mcpServer: mcpServer, windows: windows)
                .preferredColorScheme(branding.colorScheme)
        }
    }
}

#else

import Foundation

@main
struct KestrelChromiumUnavailable {
    static func main() {
        print("Kestrel Chromium requires macOS and its bundled Chromium runtime.")
    }
}

#endif
