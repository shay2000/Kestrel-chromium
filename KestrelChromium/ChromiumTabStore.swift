#if canImport(SwiftUI) && canImport(CefSwiftUI)

import CefKit
import CefSwiftUI
import Combine
import Foundation
import Observation

#if canImport(AppKit)
import AppKit
#endif

/// Owns the tab row and, lazily, the web view behind each tab.
///
/// A tab starts as data in `TabCollection`. Its `BrowserStore` and CEF browser
/// are created only the first time the tab is shown, so restoring or opening
/// many tabs stays cheap. Once created, a web view is kept alive even when the
/// tab is not selected, which is what makes switching preserve the page, its
/// scroll position and its form state.
@MainActor
final class TabStore: ObservableObject {
    // A menu or search result can outlive its document. A new window may
    // reuse both the number and the old store's memory address.
    let windowID = UUID()
    private var selectionTrace: DiagnosticTrace.Token?

    @Published private(set) var collection = TabCollection() {
        didSet {
            scheduleSessionSave()
            // The floating search belongs to the tab that opened it. Changing
            // tabs or split focus must not carry it over another live page.
            if collection.selectedID != oldValue.selectedID {
                selectionTrace = nil
                if DiagnosticTrace.shared.isRecording, let tab = collection.selectedTab,
                   !tab.isAssistant, !tab.urlString.isEmpty {
                    selectionTrace = DiagnosticTrace.shared.select(warm: chromeBrowsers[tab.id]?.isWindowAlive == true)
                }
                invalidateExtensionAction()
                // Leaving the source keeps any unfinished preview as a normal tab.
                if playback != nil { playback = nil }
                onSelectionChange?()
                selectionChanged(from: oldValue.selectedID)
                if previewID != nil { previewID = nil }
                dismissNewTabSearch()
            }
        }
    }
    @Published private(set) var splits: [BrowserSplit] = [] { didSet { scheduleSessionSave() } }
    /// Selecting another tab hides the pair without dissolving it.
    var split: BrowserSplit? { split(containing: selectedID) }

    func split(containing tabID: UUID) -> BrowserSplit? {
        splits.first { $0.side(containing: tabID) != nil }
    }

    private func saveSplit(_ split: BrowserSplit) {
        for id in split.members { collection.leaveGroup(id) }
        let index = splits.firstIndex { $0.id == split.id } ?? splits.count
        splits.removeAll {
            $0.id == split.id || !Set($0.members).isDisjoint(with: split.members)
        }
        splits.insert(split, at: min(index, splits.count))
        for id in split.members { wake(id) }
    }

    func separateSplit(containing tabID: UUID) {
        splits.removeAll { $0.side(containing: tabID) != nil }
    }

    func toggleStack() {
        guard let split, let i = splits.firstIndex(where: { $0.id == split.id }) else { return }
        splits[i].stacked.toggle()
    }

    var thirdCandidates: [BrowserTab] {
        guard let split, split.thirdTabID == nil else { return [] }
        return tabs.filter { !$0.isAssistant && !$0.isPinned && $0.id != previewID && $0.id != compactPage?.id
            && self.split(containing: $0.id) == nil && !$0.urlString.isEmpty }
            .sorted { (lastUsed[$0.id] ?? $0.createdAt) > (lastUsed[$1.id] ?? $1.createdAt) }
    }

    func addThirdPane(_ id: UUID) {
        guard var split, thirdCandidates.contains(where: { $0.id == id }) else { return }
        split.addThird(id)
        saveSplit(split)
        select(id: id)
    }

    func focusNextPane() {
        guard let ids = split?.members, let i = ids.firstIndex(of: selectedID) else { return }
        select(id: ids[(i+1) % ids.count])
        focusSelectedPage()
    }

    /// The SwiftUI sheet belongs to the document. Its Chromium child must
    /// become key before the renderer can receive normal keyboard events.
    func focusSelectedPage() {
        let id = selectedID
        Task { @MainActor [weak self] in
            for _ in 0..<10 {
                try? await Task.sleep(nanoseconds: 30_000_000)
                guard let self, self.selectedID == id, self.reader == nil, NSApp.isActive,
                      let chrome = self.chromeBrowsers[id], let page = chrome.nsWindow,
                      let owner = page.parent, page.isVisible, owner.isVisible else { return }
                if owner.attachedSheet != nil || NSApp.modalWindow != nil { continue }
                guard NSApp.keyWindow == nil || NSApp.keyWindow === owner ||
                      NSApp.keyWindow?.parent === owner else { return }
                page.makeKey()
                owner.makeMain()
                chrome.browser.setFocus(true)
                return
            }
        }
    }

    func resizeSplit(to fraction: Double) {
        let id = selectedID
        guard let index = splits.firstIndex(where: { $0.side(containing: id) != nil }) else { return }
        var resized = splits[index]
        resized.resize(to: fraction)
        guard resized.leadingFraction != splits[index].leadingFraction else { return }
        splits[index] = resized
    }

    func pairTabs(left leftID: UUID, right rightID: UUID) {
        guard leftID != rightID,
              tabs.contains(where: { $0.id == leftID }),
              tabs.contains(where: { $0.id == rightID }) else { return }
        saveSplit(BrowserSplit(leftTabID: leftID, rightTabID: rightID))
        select(id: leftID)
        dismissNewTabSearch()
    }
    @Published var isSidebarVisible = true { didSet { scheduleSessionSave() } }
    @Published private(set) var isNewTabSearchPresented = false
    @Published var newTabSearchQuery = ""
    @Published private(set) var addressFieldFocusRequest = UUID()
    @Published private(set) var findInPageRequest = UUID()
    @Published var searchEngine: SearchEngine {
        didSet {
            for store in browserStores.values {
                store.searchEngine = searchEngine
            }
        }
    }

    // All transitions run on the main actor. A page is visible if either
    // split pane owns it, irrespective of which address field has focus.
    @Published private(set) var audibleIDs = Set<UUID>()
    @Published private(set) var sleepingIDs = Set<UUID>()
    @Published private(set) var automaticVideoID: UUID?
    private var observedVideo = Set<UUID>()
    private var observedDocuments: [UUID: UUID] = [:]
    private var installingObservers: [UUID: UUID] = [:]
    private var videoGate = AutomaticVideoGate()
    private var attemptingVideo: UUID?
    private var documentActive = true
    private var mediaTask: Task<Void, Never>?
    private var preferenceObserver: AnyCancellable?
    private var freezing = Set<UUID>()
    private var lastSleepSweep = Date.distantPast
    private weak var preferences: AppSettings?

    var visibleIDs: Set<UUID> {
        guard let id = collection.selectedID else { return [] }
        var visible = Set(split(containing: id)?.members ?? [id])
        if let compactPage { visible.insert(compactPage.id) }
        return visible
    }

    var onSelectionChange: (() -> Void)?
    var onDocumentFocus: (() -> Void)?
    var onWindowClose: (() -> Void)?
    private var windowRelease: ((Bool) -> Void)?

    func releaseWindowPages(_ completion: @escaping (Bool) -> Void) {
        invalidateExtensionAction()
        compactPage?.window.close()
        stopAutomaticVideo()
        documentActive = false
        mediaTask?.cancel()
        windowRelease = completion
        releaseNextPage()
    }

    private func releaseNextPage() {
        guard let finish = windowRelease else { return }
        guard downloads.protectedTabs.isEmpty, pendingPageCloses.isEmpty,
              backgroundAgentTabID == nil, !cleanupInProgress else {
            windowRelease = nil
            finish(false)
            return
        }
        guard let id = chromeBrowsers.keys.first else {
            windowRelease = nil
            audibleIDs.removeAll()
            sleepingIDs.removeAll()
            finish(true)
            return
        }
        requestPageClose(for: id) { [weak self] in
            self?.discardPage(for: id)
            self?.advancePageGeneration(for: id)
            self?.releaseNextPage()
        }
    }

    func startMediaObservation(_ settings: AppSettings) {
        preferences = settings
        MediaTrace.log("startMediaObservation", result: "started",
                       extra: ["tab_pref": settings.pipOnTab ? "1" : "0",
                               "window_pref": settings.pipOnWindow ? "1" : "0",
                               "sleep_minutes": String(settings.sleepMinutes)])
        var previousMinutes = settings.sleepMinutes
        preferenceObserver = settings.$pipOnTab.combineLatest(settings.$pipOnWindow, settings.$sleepMinutes)
            .sink { [weak self] tab, window, minutes in
                guard let self else { return }
                MediaTrace.log("preferenceChanged", result: "updated",
                               extra: ["tab_pref": tab ? "1" : "0",
                                       "window_pref": window ? "1" : "0",
                                       "sleep_minutes": String(minutes)])
                if self.videoGate.preferenceChanged(tab: tab, window: window) {
                    self.stopAutomaticVideo()
                }
                if !tab {
                    self.observedVideo.removeAll()
                    let observed = Set(self.observedDocuments.keys).union(self.installingObservers.keys)
                    for id in observed {
                        if let browser = self.chromeBrowsers[id]?.browser {
                            Task { await browser.stopPlaybackObserver() }
                        }
                    }
                    self.observedDocuments.removeAll()
                    self.installingObservers.removeAll()
                } else if self.preferences?.pipOnTab == true {
                    for id in self.visibleIDs { self.installMediaObserver(for: id) }
                }
                if previousMinutes != 0 && minutes == 0 { self.sleepingIDs.forEach { self.wake($0) } }
                previousMinutes = minutes
            }
        mediaTask?.cancel()
        mediaTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let seconds = self?.mediaInterval ?? 2
                try? await Task.sleep(for: .seconds(seconds), tolerance: .milliseconds(100))
                guard self != nil, !Task.isCancelled else { return }
                await self?.sampleMedia()
            }
        }
    }

    func documentActivityChanged(_ active: Bool) {
        if active { onDocumentFocus?() }
        guard documentActive != active else { return }
        documentActive = active
        MediaTrace.log("documentActivityChanged", visible: active, result: active ? "active" : "inactive")
        if active {
            if videoGate.reason == .window || (automaticVideoID ?? attemptingVideo).map(visibleIDs.contains) == true {
                stopAutomaticVideo()
            }
            for id in visibleIDs { installMediaObserver(for: id) }
        } else if let id = collection.selectedID {
            requestAutomaticVideo(id, reason: .window)
        }
    }

    private func selectionChanged(from previous: UUID?) {
        MediaTrace.log("selectionChanged", visible: documentActive,
                       result: previous.map { visibleIDs.contains($0) ? "previous_visible" : "previous_left" } ?? "no_previous",
                       extra: ["document_active": documentActive ? "1" : "0"])
        if let group = selectedTab?.group, group.collapsed { collection.editGroup(group.id, collapsed: false) }
        for id in visibleIDs {
            lastUsed[id] = Date()
            wake(id)
        }
        for id in visibleIDs { installMediaObserver(for: id) }
        if let id = automaticVideoID ?? attemptingVideo, visibleIDs.contains(id), documentActive {
            stopAutomaticVideo()
        }
        guard let previous, !visibleIDs.contains(previous), documentActive,
              tabs.contains(where: { $0.id == previous }) else { return }
        lastUsed[previous] = Date()
        requestAutomaticVideo(previous, reason: .tab)
    }

    private func requestAutomaticVideo(_ id: UUID, reason: VideoSwitch) {
        let visible = documentActive && visibleIDs.contains(id)
        let attemptCase = MediaTrace.newCase()
        func deny(_ why: String) {
            MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason, visible: visible,
                           result: "denied_\(why)")
        }
        guard compactPage?.id != id else { return deny("compact") }
        guard let preferences else { return deny("no_preferences") }
        guard reason == .tab ? preferences.pipOnTab : preferences.pipOnWindow else { return deny("preference_off") }
        guard automaticVideoID == nil, attemptingVideo == nil else { return deny("busy") }
        guard pendingPageCloses[id] == nil else { return deny("closing") }
        guard let browser = chromeBrowsers[id]?.browser, let model = webViews[id] else { return deny("no_browser") }
        guard !sleepingIDs.contains(id) else { return deny("sleeping") }
        guard !CefRuntime.shared.isTerminationRequested else { return deny("terminating") }
        let generation = videoGate.begin(reason: reason)
        attemptingVideo = id
        MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason, visible: visible,
                       generationMatch: true, result: "attempt_started")
        Task { @MainActor [weak self, weak browser] in
            // Ignore a temporary loss of focus during window attachment.
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard let self else { return }
            defer {
                if self.videoGate.generation == generation {
                    self.attemptingVideo = nil
                    if self.automaticVideoID == nil { self.videoGate.clearReason() }
                }
            }
            guard let browser, self.videoGate.matches(generation, preferenceEnabled: true) else {
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: false, result: "stale_before_probe")
                return
            }
            guard self.chromeBrowsers[id]?.browser === browser else {
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: true, result: "stale_browser_before_probe")
                return
            }
            MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                           visible: self.documentActive && self.visibleIDs.contains(id),
                           generationMatch: true, result: "probe_begin")
            guard let state = await self.mediaState(id, model) else {
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: self.videoGate.matches(generation, preferenceEnabled: true),
                               result: "probe_failed")
                return
            }
            let generationMatches = self.videoGate.matches(generation, preferenceEnabled: true)
            let document = self.browserStores[id]?.documentID
            let observerCurrent = document != nil && self.observedDocuments[id] == document
            MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                           visible: self.documentActive && self.visibleIDs.contains(id),
                           generationMatch: generationMatches, result: "probed",
                           extra: ["video": state["video"] == true ? "1" : "0",
                                   "pip": state["pip"] == true ? "1" : "0",
                                   "sound": state["sound"] == true ? "1" : "0",
                                   "observed": self.observedVideo.contains(id) ? "1" : "0",
                                   "observer": observerCurrent ? "1" : "0"])
            guard self.chromeBrowsers[id]?.browser === browser else {
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: generationMatches, result: "stale_browser_after_probe")
                return
            }
            guard generationMatches else {
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: false, result: "stale_after_probe")
                return
            }
            let remembered = reason == .tab && (self.observedVideo.contains(id) || observerCurrent)
            guard state["video"] == true || remembered else {
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: true, result: "not_playing")
                return
            }
            guard state["pip"] != true else {
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: true, result: "already_pip")
                return
            }
            if await browser.setAutomaticPictureInPicture(true) {
                guard self.videoGate.generation == generation else {
                    MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                                   visible: self.documentActive && self.visibleIDs.contains(id),
                                   generationMatch: false, result: "stale_after_entry")
                    _ = await browser.setAutomaticPictureInPicture(false)
                    return
                }
                self.automaticVideoID = id
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: true, result: "entered")
            } else {
                MediaTrace.log("requestAutomaticVideo", case: attemptCase, reason: reason,
                               visible: self.documentActive && self.visibleIDs.contains(id),
                               generationMatch: true, result: "entry_refused")
            }
        }
    }

    private func stopAutomaticVideo() {
        let wasActive = automaticVideoID != nil || attemptingVideo != nil || videoGate.reason != nil
        videoGate.cancel()
        attemptingVideo = nil
        if let id = automaticVideoID, let browser = chromeBrowsers[id]?.browser {
            Task { _ = await browser.setAutomaticPictureInPicture(false) }
        }
        automaticVideoID = nil
        if wasActive { MediaTrace.log("stopAutomaticVideo", result: "stopped") }
    }

    private func mediaState(_ id: UUID, _ model: CefWebViewModel,
                            script: String = TabMediaProbe.script) async -> [String: Bool]? {
        guard let scheme = model.url?.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
        return await CefScriptRunner.shared.evaluate(script, in: model, tabID: id,
                                                     timeoutNanoseconds: 900_000_000) as? [String: Bool]
    }

    struct Playback: Equatable {
        let id: UUID
        let document: UUID
        let seekable: Bool
    }
    @Published private(set) var playback: Playback?

    func controlPlayback(_ command: TabMediaProbe.Command) {
        guard let playback, playback.id == collection.selectedID,
              let model = webViews[playback.id], !selectedBrowser.isLoading,
              selectedBrowser.documentID == playback.document,
              command == .toggle || playback.seekable else { return }
        model.kestrelExecuteJavaScript(TabMediaProbe.command(command))
    }

    private var mediaInterval: Int {
        KestrelPower.shared.effective.mediaSeconds(active: playback != nil || automaticVideoID != nil
            || !audibleIDs.isEmpty || !observedVideo.isEmpty)
    }

    private var sleepDelay: Int {
        KestrelPower.shared.effective.sleepDelay(preferences?.sleepMinutes ?? 0)
    }

    private func sampleMedia() async {
        var targets = visibleIDs.union(audibleIDs)
        if let id = automaticVideoID { targets.insert(id) }
        for id in targets {
            let visibleAtStart = visibleIDs.contains(id)
            let automaticAtStart = automaticVideoID
            if visibleAtStart { installMediaObserver(for: id) }
            guard let model = webViews[id], !sleepingIDs.contains(id),
                  let document = browserStores[id]?.documentID else {
                MediaTrace.log("sampleMedia", visible: visibleAtStart, result: "skipped")
                continue
            }
            MediaTrace.log("sampleMedia", visible: visibleAtStart, result: "probe_begin")
            guard let state = await mediaState(id, model), webViews[id] === model,
                  browserStores[id]?.documentID == document else {
                MediaTrace.log("sampleMedia", visible: visibleIDs.contains(id), result: "probe_skipped")
                continue
            }
            MediaTrace.log("sampleMedia", visible: visibleIDs.contains(id), result: "probed",
                           extra: ["video": state["video"] == true ? "1" : "0",
                                   "sound": state["sound"] == true ? "1" : "0",
                                   "pip": state["pip"] == true ? "1" : "0",
                                   "observed": observedVideo.contains(id) ? "1" : "0"])
            if id == collection.selectedID && !selectedBrowser.isLoading {
                let next = state["controls"] == true
                    ? Playback(id: id, document: selectedBrowser.documentID, seekable: state["seekable"] == true)
                    : nil
                if playback != next { playback = next }
            }
            // Update audio state before any observer round trip so the tab
            // badge never waits on DevTools replies.
            if state["sound"] == true {
                if !audibleIDs.contains(id) { audibleIDs.insert(id) }
            } else if audibleIDs.contains(id) { audibleIDs.remove(id) }
            if visibleIDs.contains(id) && preferences?.pipOnTab == true {
                if state["video"] == true, let browser = chromeBrowsers[id]?.browser {
                    if !observedVideo.contains(id) {
                        let observed = await browser.observePlayingVideo()
                        MediaTrace.log("sampleMedia", visible: visibleIDs.contains(id),
                                       result: observed ? "observe_true" : "observe_false")
                        if observed {
                            observedVideo.insert(id)
                            if browserStores[id]?.documentID == document { observedDocuments[id] = document }
                        }
                    }
                } else {
                    observedVideo.remove(id)
                }
            }
            if automaticVideoID == id && state["pip"] == false {
                // A probe begun before automatic entry can report the pre-PiP
                // state. Only the owner that started this probe may clear it.
                if automaticAtStart == id {
                    automaticVideoID = nil
                    videoGate.clearReason()
                    MediaTrace.log("sampleMedia", visible: visibleIDs.contains(id), result: "automatic_video_ended")
                } else {
                    MediaTrace.log("sampleMedia", visible: visibleIDs.contains(id), result: "stale_automatic_end_ignored")
                }
            }
        }
        let minutes = sleepDelay
        guard minutes > 0,
              Date().timeIntervalSince(lastSleepSweep) > 30 else { return }
        lastSleepSweep = Date()
        // A restored tab without a live renderer has nothing to freeze.
        let live = Set(chromeBrowsers.keys)
        let cutoff = lastSleepSweep.addingTimeInterval(-Double(minutes) * 60)
        for tab in tabs where live.contains(tab.id) && (lastUsed[tab.id] ?? tab.createdAt) <= cutoff {
            guard !Task.isCancelled, sleepDelay == minutes else { return }
            await sleepPage(tab.id, automatic: true)
        }
    }

    /// Installs the lightweight playback observer once per eligible document
    /// while the tab is still visible, so a hide-time pause can be told apart
    /// from a deliberate pause before the next periodic probe runs.
    private func installMediaObserver(for id: UUID) {
        guard preferences?.pipOnTab == true, documentActive, visibleIDs.contains(id),
              let model = webViews[id], let browser = chromeBrowsers[id]?.browser,
              let document = browserStores[id]?.documentID,
              observedDocuments[id] != document, installingObservers[id] == nil,
              let scheme = model.url?.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return }
        let token = UUID()
        installingObservers[id] = token
        MediaTrace.log("installMediaObserver", visible: true, result: "begin")
        Task { @MainActor [weak self, weak browser] in
            guard let self else { return }
            defer { if self.installingObservers[id] == token { self.installingObservers[id] = nil } }
            guard let browser else { return }
            let installed = await browser.installPlaybackObserver()
            guard installed, self.installingObservers[id] == token,
                  self.preferences?.pipOnTab == true,
                  self.chromeBrowsers[id]?.browser === browser,
                  self.browserStores[id]?.documentID == document else {
                if installed { await browser.stopPlaybackObserver() }
                MediaTrace.log("installMediaObserver", visible: self.visibleIDs.contains(id), result: "discarded")
                return
            }
            self.observedDocuments[id] = document
            MediaTrace.log("installMediaObserver", visible: self.visibleIDs.contains(id), result: "installed")
        }
    }

    func pageDidStartLoading(_ browser: CefBrowser) {
        guard let id = chromeBrowsers.first(where: { $0.value.browser === browser })?.key else { return }
        if let selectionTrace, collection.selectedID == id {
            DiagnosticTrace.shared.mark(.loading, for: selectionTrace)
        }
        observedVideo.remove(id)
        observedDocuments.removeValue(forKey: id)
        installingObservers.removeValue(forKey: id)
    }

    func pageDidFinishLoading(_ browser: CefBrowser) {
        guard let id = chromeBrowsers.first(where: { $0.value.browser === browser })?.key else { return }
        if let selectionTrace, collection.selectedID == id {
            DiagnosticTrace.shared.mark(browserStores[id]?.navigationFailure == nil ? .ready : .failed, for: selectionTrace)
        }
        installMediaObserver(for: id)
    }

    func canSleep(_ id: UUID) -> Bool {
        !visibleIDs.contains(id) && !sleepingIDs.contains(id) && !audibleIDs.contains(id)
            && id != backgroundAgentTabID && id != previewID && id != automaticVideoID && id != attemptingVideo
            && !downloads.protectedTabs.contains(id) && pendingPageCloses[id] == nil
            && chromeBrowsers[id]?.isWindowAlive == true && browserStores[id]?.isLoading == false
            && tabs.contains(where: { $0.id == id && !$0.isPinned && !$0.isAssistant })
    }

    private func sleepSnapshot(_ id: UUID, automatic: Bool) -> TabSleepSnapshot? {
        guard canSleep(id), let document = browserStores[id]?.documentID else { return nil }
        return TabSleepSnapshot(document: document, lastUsed: lastUsed[id],
                                automaticDelay: automatic ? sleepDelay : nil)
    }

    func sleepInactiveTabs() {
        // A later tab can change while earlier tabs in this batch freeze.
        let candidates = tabs.compactMap { tab in
            sleepSnapshot(tab.id, automatic: false).map { (tab.id, $0) }
        }
        Task { @MainActor [weak self] in
            for (id, snapshot) in candidates { await self?.sleepPage(id, snapshot: snapshot) }
        }
    }

    func sleepPage(_ id: UUID, automatic: Bool = false) async {
        guard let snapshot = sleepSnapshot(id, automatic: automatic) else { return }
        await sleepPage(id, snapshot: snapshot)
    }

    private func sleepPage(_ id: UUID, snapshot: TabSleepSnapshot) async {
        guard let model = webViews[id], let browser = chromeBrowsers[id]?.browser,
              freezing.insert(id).inserted else { return }
        defer { freezing.remove(id) }
        let url = model.url
        func stillEligible() -> Bool {
            !Task.isCancelled && canSleep(id) && chromeBrowsers[id]?.browser === browser &&
                model.url == url && snapshot.isCurrent(document: browserStores[id]?.documentID,
                                                        lastUsed: lastUsed[id], delay: sleepDelay)
        }
        guard stillEligible(), let state = await mediaState(id, model, script: TabMediaProbe.sleepScript),
              state["safe"] == true, stillEligible() else { return }
        if await browser.setPageFrozen(true) {
            if stillEligible() {
                sleepingIDs.insert(id)
            } else {
                _ = await browser.setPageFrozen(false)
            }
        }
    }

    func wake(_ id: UUID) {
        guard sleepingIDs.contains(id), let browser = chromeBrowsers[id]?.browser else { return }
        lastUsed[id] = Date()
        sleepingIDs.remove(id)
        Task { @MainActor [weak self] in
            if !(await browser.setPageFrozen(false)), self?.chromeBrowsers[id]?.browser === browser {
                self?.sleepingIDs.insert(id)
            }
        }
    }

    @Published private(set) var workspaces = [BrowserWorkspace.primary]
    @Published private(set) var workspaceID = BrowserWorkspace.primary.id
    @Published var profiles = BrowserProfile.profiles
    @Published var creatingProfile = false
    @Published var reader: ReaderDocument?
    @Published var library: LibraryMode?
    weak var documentWindow: NSWindow?

    func tabsInWorkspace(_ id: UUID) -> [BrowserTab] {
        let pages = id == workspaceID ? tabs : parked[id]?.collection.tabs ?? []
        return pages.filter { $0.id != previewID }
    }
    @Published var compactPage: CompactPage?
    @Published var workspaceEditor: BrowserWorkspace?
    private var parked: [UUID: WorkspacePages] = [:]
    private var switchingWorkspace = false

    var currentWorkspace: BrowserWorkspace {
        workspaces.first { $0.id == workspaceID } ?? .primary
    }

    private var currentPages: WorkspacePages {
        WorkspacePages(collection: collection, splits: splits, sidebar: isSidebarVisible)
    }

    private func restoreWorkspaces() {
        guard let defaults = pinnedTabsDefaults,
              let saved = WorkspaceArchive.decode(defaults.data(forKey: BrowserWorkspace.key),
                home: currentPages, restore: defaults.bool(forKey: AppSettings.restoreKey)) else { return }
        workspaces = saved.0
        workspaceID = saved.1
        parked = saved.2
        guard let active = parked.removeValue(forKey: workspaceID) else { return }
        splits = active.splits
        collection = active.collection
        isSidebarVisible = active.sidebar
        isNewTabSearchPresented = selectedTab?.urlString.isEmpty == true
    }

    var canSwitchWorkspace: Bool {
        !cleanupInProgress && pendingPageCloses.isEmpty && backgroundAgentTabID == nil &&
        previewID == nil && compactPage == nil && !switchingWorkspace && windowRelease == nil
    }

    func saveWorkspace(_ draft: BrowserWorkspace) {
        var space = draft
        space.name = String(space.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(36))
        guard !space.name.isEmpty, canSwitchWorkspace else { return }
        if let index = workspaces.firstIndex(where: { $0.id == space.id }) {
            workspaces[index] = space
        } else {
            guard workspaces.count < BrowserWorkspace.limit else { return }
            parked[space.id] = WorkspacePages()
            workspaces.append(space)
            switchWorkspace(space.id)
        }
        flushSession()
    }

    func nextWorkspace(_ step: Int) {
        guard let index = workspaces.firstIndex(where: { $0.id == workspaceID }) else { return }
        let total = workspaces.count
        switchWorkspace(workspaces[(index + (step % total) + total) % total].id)
    }

    func switchWorkspace(_ id: UUID) {
        guard canSwitchWorkspace, id != workspaceID, let state = parked.removeValue(forKey: id) else { return }
        switchingWorkspace = true
        parked[workspaceID] = currentPages
        workspaceID = id
        cleanupClosed.removeAll()
        cleanupAnchor = nil
        clearProfileFill()
        splits = state.splits
        collection = state.collection
        isSidebarVisible = state.sidebar
        switchingWorkspace = false
        if selectedTabHasNoPage { presentNewTabSearch() }
        else { materialisePage(for: selectedID) }
        flushSession()
    }

    func moveToWorkspace(_ id: UUID, destination: UUID) {
        guard canSwitchWorkspace, destination != workspaceID, var state = parked[destination],
              var page = tabs.first(where: { $0.id == id }), !page.isAssistant,
              !page.isPinned, !downloads.protectedTabs.contains(id) else { return }
        page.group = nil
        separateSplit(containing: id)
        collection.close(id: id)
        if collection.isEmpty { collection.addTab(BrowserTab()) }
        if state.collection.tabs.count == 1, let blank = state.collection.selectedTab,
           blank.urlString.isEmpty, !blank.isAssistant, webViews[blank.id] == nil {
            state.collection.close(id: blank.id)
        }
        state.collection.addTab(page)
        parked[destination] = state
        switchWorkspace(destination)
    }

    var canMoveSelectedPage: Bool {
        guard canSwitchWorkspace, reader == nil, let page = collection.selectedTab,
              !page.isPinned, !page.isAssistant, !page.urlString.isEmpty else { return false }
        let id = page.id
        return !creatingChromePageIDs.contains(id) && !downloads.protectedTabs.contains(id) &&
            !retiringDownloads.contains(id) && automaticVideoID != id && attemptingVideo != id &&
            !sleepingIDs.contains(id) && chromeBrowsers[id]?.nsWindow?.attachedSheet == nil
    }

    /// Transfer ownership in one main-actor turn. Never close the renderer or
    /// enqueue a closed-tab record. The destination host adopts the CEF window.
    func moveSelectedPage(to target: TabStore) -> Bool {
        guard target !== self, canMoveSelectedPage, target.canSwitchWorkspace,
              target.reader == nil, var page = collection.selectedTab,
              !target.tabs.contains(where: { $0.id == page.id }),
              !target.parked.values.contains(where: { $0.collection.tabs.contains(where: { $0.id == page.id }) }),
              target.browserStores[page.id] == nil else { return false }
        let id = page.id
        page.group = nil
        separateSplit(containing: id)
        cancellables[id] = nil
        if let store = browserStores.removeValue(forKey: id) {
            target.browserStores[id] = store
            if let model = webViews.removeValue(forKey: id) {
                target.webViews[id] = model
                target.bindPageActions(model, id: id)
                if let chrome = chromeBrowsers.removeValue(forKey: id) {
                    let proxy = CefBrowserDelegateProxy(model: model, store: store, tabs: target)
                    target.browserDelegates[id] = proxy
                    chrome.browser.delegate = proxy
                    browserDelegates[id] = nil
                    target.chromeBrowsers[id] = chrome
                    target.bindPageClose(chrome, id: id)
                }
            }
        }
        target.externalCandidates[id] = externalCandidates.removeValue(forKey: id)
        if mutedIDs.remove(id) != nil { target.mutedIDs.insert(id) }
        if audibleIDs.remove(id) != nil { target.audibleIDs.insert(id) }
        observedVideo.remove(id)
        observedDocuments.removeValue(forKey: id)
        installingObservers.removeValue(forKey: id)
        lastUsed[id] = nil
        var remaining = collection
        remaining.close(id: id)
        if remaining.isEmpty { remaining.addTab(BrowserTab()) }
        collection = remaining
        target.dismissNewTabSearch()
        target.collection.addTab(page)
        if let store = target.browserStores[id] { target.observe(store, id: id) }
        flushSession()
        target.flushSession()
        return true
    }

    func removeEmptyWorkspace() {
        guard workspaceID != BrowserWorkspace.primary.id, canSwitchWorkspace,
              tabs.allSatisfy({ !$0.isPinned && !$0.isAssistant && $0.urlString.isEmpty && chromeBrowsers[$0.id] == nil }) else { return }
        let previous = workspaceID
        switchWorkspace(BrowserWorkspace.primary.id)
        guard workspaceID != previous else { return }
        for tab in parked[previous]?.collection.tabs ?? [] { discardPage(for: tab.id) }
        parked[previous] = nil
        workspaces.removeAll { $0.id == previous }
        flushSession()
    }

    private var sessionPreference: AnyCancellable?
    private var terminationObserver: AnyCancellable?
    private var pendingSessionSave: Task<Void, Never>?
    private var restoreEnabled = false

    func observeSessionPreference(_ settings: AppSettings) {
        startMediaObservation(settings)
        sessionPreference = settings.$restoreSession.removeDuplicates().sink { [weak self] enabled in
            guard let self else { return }
            self.restoreEnabled = enabled
            self.flushSession()
        }
        terminationObserver = NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.flushSession() }
    }

    private func scheduleSessionSave() {
        guard restoreEnabled, pendingSessionSave == nil else { return }
        // Coalesce changes during divider drags and page load. Read the final
        // state after the preview and selection transactions have completed.
        pendingSessionSave = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            self?.flushSession()
        }
    }

    func flushSession() {
        pendingSessionSave?.cancel()
        pendingSessionSave = nil
        guard let defaults = pinnedTabsDefaults else { return }
        var pages = parked
        pages[workspaceID] = currentPages
        if workspaces != [.primary] {
            if let data = WorkspaceArchive.encode(workspaces, selected: workspaceID,
                                                   pages: pages, restore: restoreEnabled, preview: previewID) {
                if defaults.data(forKey: BrowserWorkspace.key) != data {
                    defaults.set(data, forKey: BrowserWorkspace.key)
                }
            } else if !restoreEnabled { defaults.removeObject(forKey: BrowserWorkspace.key) }
        } else { defaults.removeObject(forKey: BrowserWorkspace.key) }
        guard restoreEnabled, let home = pages[BrowserWorkspace.primary.id],
              let data = BrowserSession.encode(collection: home.collection, splits: home.splits,
                                                sidebar: home.sidebar, preview: previewID) else {
            defaults.removeObject(forKey: BrowserSession.key)
            return
        }
        if defaults.data(forKey: BrowserSession.key) != data {
            defaults.set(data, forKey: BrowserSession.key)
        }
    }

    // A replacement window can save pins without taking over session and workspace writes.
    let pinArchiveDefaults: UserDefaults?
    private let pinnedTabsDefaults: UserDefaults?
    private var lastUsed: [UUID: Date] = [:]
    private(set) var closedAt: [UUID: Date] = [:]
    @Published private(set) var mutedIDs = Set<UUID>()
    @Published private(set) var cleanupAnchor: UUID?
    @Published private(set) var cleanupInProgress = false
    private var cleanupQueue: [BrowserTab] = []
    private var cleanupClosed = Set<UUID>()
    private var cleanupCurrent: UUID?
    let downloads = DownloadShelf()
    private var externalCandidates: [UUID: URL] = [:]
    private var retiringDownloads = Set<UUID>()

    // A response with Content-Disposition can leave a brand new target
    // displaying Chromium's initial empty document. Never retire a source
    // page, a redirected destination or a tab the user repurposed.
    private func finishExternalDownload(_ transfer: CefDownload, in id: UUID) {
        guard transfer.isComplete || transfer.isCanceled, !transfer.isInterrupted,
              let target = externalCandidates.removeValue(forKey: id),
              transfer.url == target, let model = webViews[id] else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            let blank = "location.href === 'about:blank' && !document.body?.hasChildNodes()"
            let empty = await CefScriptRunner.shared.evaluate(blank, in: model, tabID: id,
                    timeoutNanoseconds: 800_000_000) as? Bool
            guard let self, self.webViews[id] === model, self.split(containing: id) == nil,
                  let browser = self.chromeBrowsers[id]?.browser, !browser.isLoading,
                  empty == true || browser.hasNoCommittedDocument,
                  self.pendingPageCloses[id] == nil, !self.downloads.protectedTabs.contains(id),
                  id != self.backgroundAgentTabID, self.tabs.count > 1,
                  let tab = self.tabs.first(where: { $0.id == id }), !tab.isPinned,
                  ["", "about:blank", target.absoluteString].contains(tab.urlString) else { return }
            self.retiringDownloads.insert(id)
            self.closeTab(id: id)
        }
    }

    func retryDirectDownload(_ entry: DownloadShelf.Entry) {
        guard entry.canRestart, downloads.entries.contains(where: { $0.id == entry.id && $0.canRestart && $0.transfer.url == entry.transfer.url }),
              let url = entry.transfer.url else { return }
        // Only an explicit incoming GET can be repeated here. Chromium owns
        // retry decisions for authenticated forms, redirects and page requests.
        downloads.removeInterrupted(entry.id)
        if externalCandidates[entry.tabID] == url, let browser = chromeBrowsers[entry.tabID]?.browser,
           browser.hasNoCommittedDocument {
            browser.load(url)
        } else {
            _ = newTab(urlString: url.absoluteString, externalTarget: url)
        }
    }

    func controlDownload(_ entry: DownloadShelf.Entry, _ command: DownloadCommand) {
        guard entry.active, downloads.entries.contains(where: {
            $0.active && $0.id == entry.id && $0.tabID == entry.tabID
        }) else { return }
        chromeBrowsers[entry.tabID]?.browser.controlDownload(entry.transfer.id, command: command)
    }
    @Published private(set) var recentlyClosedTabs: [BrowserTab] = []
    @Published private var pageGenerations: [UUID: Int] = [:]

    private var browserStores: [UUID: BrowserStore] = [:]
    private var webViews: [UUID: CefWebViewModel] = [:]
    private var chromeBrowsers: [UUID: CefChromeBrowser] = [:]
    private var creatingChromePageIDs = Set<UUID>()
    private var deferredChromeHostIDs = Set<UUID>()
    private var extensionActionRequest = UUID()
    private var pendingPageCloses: [UUID: () -> Void] = [:]
    private var browserDelegates: [UUID: CefBrowserDelegateProxy] = [:]
    private var cancellables: [UUID: AnyCancellable] = [:]

    private let pauseMediaPlayback: @MainActor (CefWebViewModel) -> Void
    private let openExternalURL: @MainActor (URL) -> Bool

    init(
        initialAddress: String = "",
        searchEngine: SearchEngine = .default,
        pinnedTabsDefaults: UserDefaults? = nil,
        windowPins: [BrowserTab] = [],
        replacementPinDefaults: UserDefaults? = nil,
        pauseMediaPlayback: @escaping @MainActor (CefWebViewModel) -> Void = { model in
            model.kestrelBrowser?.isAudioMuted = true
        },
        openExternalURL: @escaping @MainActor (URL) -> Bool = { url in
            let workspace = NSWorkspace.shared
            guard let application = workspace.urlForApplication(toOpen: url),
                  application.standardizedFileURL != Bundle.main.bundleURL.standardizedFileURL,
                  Bundle(url: application)?.bundleIdentifier != "com.shayprasad.Kestrel",
                  Bundle(url: application)?.bundleIdentifier != Bundle.main.bundleIdentifier else { return false }
            return workspace.open(url)
        }
    ) {
        self.searchEngine = searchEngine
        self.pinnedTabsDefaults = pinnedTabsDefaults
        pinArchiveDefaults = pinnedTabsDefaults ?? replacementPinDefaults
        self.pauseMediaPlayback = pauseMediaPlayback
        self.openExternalURL = openExternalURL
        for pin in windowPins {
            guard let page = pin.pinnedPage else { continue }
            collection.addTab(BrowserTab(title: pin.displayTitle, urlString: page.urlString,
                faviconURL: page.faviconURL, isPinned: true), select: false)
        }
        if let savedPins = pinArchiveDefaults?.data(forKey: PinnedTabArchive.key) {
            for pin in PinnedTabArchive.decode(savedPins) {
                collection.addTab(pin, select: false)
            }
        } else if let pinnedTabsDefaults,
                  pinnedTabsDefaults.object(forKey: PinnedTabArchive.key) == nil {
            // Seed the pinned app row once. An encoded empty archive means the
            // user deliberately cleared it, so it is left alone on later runs.
            for bookmark in DefaultBrowserApps.bookmarks {
                collection.addTab(BrowserTab(
                    title: bookmark.title,
                    urlString: bookmark.urlString,
                    faviconURL: bookmark.faviconURL,
                    isPinned: true
                ), select: false)
            }
            savePins()
        }
        let isBlankLaunch = initialAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let defaults = pinnedTabsDefaults, defaults.bool(forKey: AppSettings.restoreKey),
           let restored = BrowserSession.restore(defaults.data(forKey: BrowserSession.key), pins: collection.pinnedTabs) {
            collection = restored.0
            splits = restored.1
            isSidebarVisible = restored.2
            restoreEnabled = true
        } else if isBlankLaunch || pinnedTabsDefaults?.data(forKey: BrowserWorkspace.key) != nil {
            collection.addTab(BrowserTab())
            isNewTabSearchPresented = true
        }
        // A URL handed to a cold launch belongs in the restored active workspace.
        restoreWorkspaces()
        if !isBlankLaunch {
            if collection.unpinnedTabs.count == 1, let blank = selectedTab,
               !blank.isPinned, !blank.isAssistant, blank.urlString.isEmpty {
                collection.close(id: blank.id)
            }
            collection.addTab(BrowserTab(urlString: initialAddress))
            isNewTabSearchPresented = false
        }
    }

    var tabs: [BrowserTab] { collection.tabs }
    var selectedTab: BrowserTab? { collection.selectedTab }

    func pageGeneration(for id: UUID) -> Int { pageGenerations[id, default: 0] }

    var selectedID: UUID {
        collection.selectedID ?? ensureFallbackTab()
    }

    /// The store and view for the selected tab. Accessing these is what makes
    /// the selected tab's page exist.
    var selectedBrowser: BrowserStore { browser(for: selectedID) }
    var selectedWebView: CefWebViewModel { webView(for: selectedID) }

    // MARK: - Tab commands

    /// The tab that carries the assistant conversation, if one is open.
    var assistantTabID: UUID? {
        collection.tabs.first { $0.isAssistant }?.id
    }

    func isAssistantTab(_ id: UUID) -> Bool {
        collection.tabs.first { $0.id == id }?.isAssistant ?? false
    }

    /// Shows the assistant as a page of its own, and returns its tab.
    ///
    /// One assistant tab is reused rather than one per conversation. The chat
    /// store holds a single live transcript, so a second assistant tab would be
    /// a second view of the same conversation — two rows in the rail that always
    /// say the same thing. Asking again brings the existing page forward.
    ///
    /// On the new tab page the tab is empty, so it is turned into the assistant
    /// page rather than left behind as a blank row beside the chat. On a real
    /// page the chat needs a tab of its own, because the page is still there and
    /// still wants to be read.
    @discardableResult
    func openAssistantTab() -> UUID {
        if let existing = assistantTabID {
            select(id: existing)
            return existing
        }

        if let selected = collection.selectedID,
           !isAssistantTab(selected),
           isBlank(selected) {
            // The empty tab's page is thrown away with it: a browser left
            // behind the chat would consume memory while its page has no UI.
            requestPageClose(for: selected) { [weak self] in
                self?.discardPage(for: selected)
                self?.collection.makeAssistant(id: selected)
            }
            return selected
        }

        let tab = BrowserTab(title: "Assistant", isAssistant: true)
        collection.addTab(tab)
        return tab.id
    }

    /// A tab that has never held a page: the new tab page, or one whose address
    /// was cleared.
    private func isBlank(_ id: UUID) -> Bool {
        let address = browser(for: id).addressText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.isEmpty else { return false }
        let stored = collection.tabs.first { $0.id == id }?.urlString
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return stored.isEmpty
    }

    /// Keep the tab, model and delegate alive while Chromium asks about unsaved work.
    private func requestPageClose(for id: UUID, completion: @escaping () -> Void) {
        guard pendingPageCloses[id] == nil else { return }
        wake(id)
        guard let chrome = chromeBrowsers[id], chrome.isWindowAlive else { completion(); return }
        pendingPageCloses[id] = completion
        chrome.browser.onCloseCancelled = { [weak self, weak chrome] in
            guard let self, let chrome, self.chromeBrowsers[id] === chrome else { return }
            self.pendingPageCloses[id] = nil
            self.retiringDownloads.remove(id)
            let cancelled = self.windowRelease
            self.windowRelease = nil
            cancelled?(false)
            if self.cleanupCurrent == id {
                self.cleanupQueue.removeAll()
                self.cleanupCurrent = nil
                self.cleanupInProgress = false
            }
        }
        chrome.close()
    }

    /// Releases app ownership only after confirmed native closure (or a browser-free tab).
    private func discardPage(for id: UUID) {
        if compactPage?.id == id { compactPage?.window.close() }
        if let model = webViews[id] {
            browserStores[id]?.stopLoading()
            model.kestrelDetach()
        }
        pendingPageCloses[id] = nil
        observedVideo.remove(id)
        observedDocuments.removeValue(forKey: id)
        installingObservers.removeValue(forKey: id)
        externalCandidates[id] = nil
        retiringDownloads.remove(id)
        downloads.detach(id)
        chromeBrowsers[id] = nil
        browserStores[id] = nil
        webViews[id] = nil
        browserDelegates[id] = nil
        cancellables[id] = nil
        CefPasskeyHandoff.shared.detach(tabID: id)
    }

    private func advancePageGeneration(for id: UUID) {
        pageGenerations[id, default: 0] &+= 1
    }

    /// Renames a tab without touching its address. Used to keep the rail label
    /// on the assistant tab following the conversation's own title.
    func setTitle(_ title: String, for id: UUID) {
        collection.update(id: id, title: title, urlString: nil, faviconURL: nil)
    }

    /// The tab whose page the assistant reads: whatever is selected.
    ///
    /// The assistant page has no page of its own and deliberately does **not**
    /// borrow the last real site. A chat opened as its own page is its own
    /// thing: it answers and searches from the question the user typed, not
    /// from a site they have already moved on from. Asking about a page is what
    /// the sidebar beside a webpage is for, and there the selected tab is that
    /// page.
    var contextTabID: UUID {
        selectedID
    }

    /// Touches a tab's page so selecting it is never blank.
    ///
    /// An assistant tab has no page. Building a browser for it would leave a
    /// page that the UI never displays.
    private func materialisePage(for id: UUID) {
        guard !isAssistantTab(id) else { return }
        let store = browser(for: id)
        _ = webView(for: id)
        if !store.addressText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = chromeBrowser(for: id)
        }
    }

    // Back the preview with a standard, initially unselected CEF tab. Promotion
    // changes only the host, preserving forms, history and extension state.
    @Published private(set) var previewID: UUID?

    func previewPage(_ input: String) {
        guard previewID == nil, CefRuntime.shared.isAcceptingBrowsers,
              let url = URLNormalisation.destinationURL(from: input, searchEngine: searchEngine),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host != nil else { return }
        let source = selectedID
        dismissNewTabSearch()
        let id = newTab(urlString: url.absoluteString, select: false)
        guard selectedID == source, source != id, tabs.contains(where: { $0.id == id }) else { return }
        previewID = id
    }

    func promotePreview() {
        guard let id = previewID, pendingPageCloses[id] == nil else { return }
        select(id: id)
    }

    func dismissPreview() {
        if let id = previewID { closeTab(id: id) }
    }

    func previewOwnsKeyWindow(in document: NSWindow) -> Bool {
        guard let id = previewID, let page = chromeBrowsers[id]?.nsWindow,
              page.isKeyWindow, page.attachedSheet == nil else { return false }
        return page.parent === document || page.parent?.parent === document
    }

    func presentNewTabSearch() {
        if previewID != nil { promotePreview() }
        if !newTabSearchQuery.isEmpty { newTabSearchQuery = "" }
        if !isNewTabSearchPresented { isNewTabSearchPresented = true }
    }

    func toggleNewTabSearch() {
        if isNewTabSearchPresented {
            dismissNewTabSearch()
        } else {
            presentNewTabSearch()
        }
    }

    /// The rail action opens a real blank tab and shows its New Tab dashboard.
    /// ⌘T remains a separate command that reveals the floating bar over a page.
    @discardableResult
    func openNewTabDashboard() -> UUID {
        let id = newTab()
        focusDashboardSearch()
        return id
    }

    /// True while the selected tab has no page of its own, which is when the new
    /// tab page is on screen.
    ///
    /// This is the authoritative answer. `isNewTabSearchPresented` only records
    /// whether the user *asked* for the overlay on top of a real page, so it is
    /// possible to have a tab with no page and no overlay — which used to leave
    /// the user looking at an empty pane with no search field. The view derives
    /// what to show from both, so the two can never disagree visibly.
    var selectedTabHasNoPage: Bool {
        // The assistant page has no address either, but it is not a new tab
        // page: the chat *is* the page there. Reporting it as "no page" would
        // drop the search field on top of the conversation.
        guard !isAssistantTab(selectedID) else { return false }
        return browser(for: selectedID).addressText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty
    }

    private func focusDashboardSearch() {
        presentNewTabSearch()
        // A blank tab can already be showing search while the bookmark shelf
        // owns the keyboard. SwiftUI won't fire onChange for true → true.
        // A newly mounted editor still takes focus in its onAppear.
        if let documentWindow {
            _ = AddressTextField.focus(.newTab, in: documentWindow)
        }
    }

    /// What the New Tab command does.
    ///
    /// On a real page it toggles the overlay, which is what ⌘T has always done
    /// and is safe because dismissing reveals the page underneath. On a tab that
    /// has no page it only ever presents: the overlay *is* the page there, so
    /// toggling it off would leave nothing on screen at all.
    ///
    /// On the assistant page it opens a real tab. The chat has no address to
    /// search from, so ⌘T there means "give me a page" rather than "put a search
    /// field over this conversation".
    func newTabCommand() {
        if isAssistantTab(selectedID) {
            _ = newTab()
            presentNewTabSearch()
        } else if selectedTabHasNoPage {
            focusDashboardSearch()
        } else {
            toggleNewTabSearch()
        }
    }

    func dismissNewTabSearch() {
        if isNewTabSearchPresented { isNewTabSearchPresented = false }
        if !newTabSearchQuery.isEmpty { newTabSearchQuery = "" }
    }

    @discardableResult
    func openNewTabSearch(_ input: String) -> UUID? {
        guard let destination = URLNormalisation.destinationURL(from: input, searchEngine: searchEngine) else {
            return nil
        }
        if split != nil, selectedTabHasNoPage {
            let id = selectedID
            browser(for: id).addressText = destination.absoluteString
            browser(for: id).submitAddress()
            dismissNewTabSearch()
            return id
        }
        dismissNewTabSearch()
        return newTab(urlString: destination.absoluteString)
    }

    /// Searches in the requested split pane. With no split, the current page
    /// remains in the opposite pane; with a split, only the requested pane is
    /// replaced. The new search tab becomes the active pane.
    @discardableResult
    func openSearchInSplit(_ input: String, on side: BrowserSplitSide) -> UUID? {
        guard let destination = URLNormalisation.destinationURL(from: input, searchEngine: searchEngine),
              collection.tabs.contains(where: { $0.id == selectedID }) else { return nil }

        let currentID = selectedID
        let searchTabID = newTab(urlString: destination.absoluteString, select: false)
        guard searchTabID != currentID else { return nil }

        if var currentSplit = split {
            currentSplit.place(searchTabID, on: side)
            saveSplit(currentSplit)
        } else {
            let leftID = side == .left ? searchTabID : currentID
            let rightID = side == .right ? searchTabID : currentID
            saveSplit(BrowserSplit(leftTabID: leftID, rightTabID: rightID))
        }

        collection.select(id: searchTabID)
        dismissNewTabSearch()
        return searchTabID
    }

    @discardableResult
    func newTab(urlString: String = "", select: Bool = true, externalTarget: URL? = nil) -> UUID {
        guard CefRuntime.shared.isAcceptingBrowsers else { return selectedID }
        let tab = BrowserTab(urlString: urlString)
        externalCandidates[tab.id] = externalTarget
        collection.addTab(tab, select: select)
        // Keep a page-backed tab alive even when it opens in the background:
        // citations, popups and read-only new-tab attachments may use it before
        // the user selects it. Blank dashboard tabs remain browser-free.
        _ = webView(for: tab.id)
        if !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = chromeBrowser(for: tab.id)
        }
        return tab.id
    }

    func closeTab(id: UUID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        requestPageClose(for: id) { [weak self] in self?.finishClosingTab(id: id) }
    }

    private func finishClosingTab(id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else {
            if let key = parked.first(where: { $0.value.collection.tabs.contains { $0.id == id } })?.key {
                parked[key]?.splits.removeAll { $0.side(containing: id) != nil }
                if parked[key]?.collection.tabs.first(where: { $0.id == id })?.isPinned == true {
                    parked[key]?.collection.resetPinnedPage(id: id)
                } else { parked[key]?.collection.close(id: id) }
                if parked[key]?.collection.isEmpty == true { parked[key]?.collection.addTab(BrowserTab()) }
                discardPage(for: id)
                scheduleSessionSave()
            }
            return
        }
        if automaticVideoID == id || attemptingVideo == id { stopAutomaticVideo() }
        audibleIDs.remove(id)
        sleepingIDs.remove(id)
        mutedIDs.remove(id)
        lastUsed[id] = nil
        if tab.isPinned {
            // Closing a favourite releases its page; removing it is explicit Unpin.
            let wasSelected = selectedID == id
            let otherPane = split(containing: id).flatMap { split in
                split.side(containing: id).map { split.tabID(for: $0.opposite) }
            }
            separateSplit(containing: id)
            discardPage(for: id)
            advancePageGeneration(for: id)
            collection.resetPinnedPage(id: id)
            if wasSelected {
                if let nextID = otherPane ?? collection.unpinnedTabs.first?.id {
                    select(id: nextID)
                } else {
                    _ = newTab()
                }
            }
            return
        }
        if previewID == id { previewID = nil }
        else if !retiringDownloads.contains(id) && !tab.isAssistant && !tab.urlString.isEmpty {
            closedAt[id] = Date()
            if cleanupCurrent == id { cleanupClosed.insert(id) }
            recentlyClosedTabs.append(tab)
            recentlyClosedTabs = Array(recentlyClosedTabs.suffix(20))
            let retained = Set(recentlyClosedTabs.map(\.id))
            closedAt = closedAt.filter { retained.contains($0.key) }
            cleanupClosed.formIntersection(retained)
        }
        let survivingSplitTabID: UUID? = split.flatMap { currentSplit in
            guard let side = currentSplit.side(containing: id) else { return nil }
            return currentSplit.tabID(for: side.opposite)
        }
        discardPage(for: id)
        separateSplit(containing: id)
        collection.close(id: id)
        pageGenerations[id] = nil
        if let survivingSplitTabID {
            if collection.tabs.contains(where: { $0.id == survivingSplitTabID }) {
                collection.select(id: survivingSplitTabID)
            }
        }
        if collection.isEmpty {
            _ = newTab()
            presentNewTabSearch()
        }
    }

    @Published var editingGroup: TabGroup?

    func canGroup(_ id: UUID) -> Bool {
        id != previewID && split(containing: id) == nil &&
            tabs.contains { $0.id == id && !$0.isPinned && !$0.isAssistant }
    }

    func neighbourForGroup(_ id: UUID) -> UUID? {
        guard canGroup(id), let i = tabs.firstIndex(where: { $0.id == id }) else { return nil }
        let own = tabs[i].group?.id
        let candidates = Array(tabs[..<i].reversed()) + Array(tabs.dropFirst(i + 1))
        return candidates.first { canGroup($0.id) && (own == nil || $0.group?.id != own) }?.id
    }

    func groupTab(_ id: UUID, with destination: UUID) {
        guard canGroup(id), canGroup(destination) else { return }
        let newGroup = tabs.first { $0.id == destination }?.group == nil
        if let group = collection.join(id, to: destination), newGroup { editingGroup = group }
    }

    func editGroup(_ id: UUID, name: String? = nil, collapsed: Bool? = nil) {
        collection.editGroup(id, name: name, collapsed: collapsed)
    }

    func ungroup(_ id: UUID) { collection.ungroup(id) }
    func removeFromGroup(_ id: UUID) { collection.leaveGroup(id) }

    func canCloseGroup(_ id: UUID) -> Bool {
        let pages = tabs.filter { $0.group?.id == id }
        let protected = downloads.protectedTabs.union(audibleIDs).union(pendingPageCloses.keys)
        return !cleanupInProgress && !pages.isEmpty && pages.count <= 20 && pages.allSatisfy {
            !protected.contains($0.id) && $0.id != backgroundAgentTabID && $0.id != automaticVideoID &&
            URLNormalisation.explicitHTTPURL(from: $0.urlString) != nil
        }
    }

    func closeGroup(_ id: UUID) {
        guard canCloseGroup(id) else { return }
        let approved = tabs.filter { $0.group?.id == id }
        if selectedTab?.group?.id == id {
            if let next = tabs.first(where: { $0.group?.id != id && !$0.isPinned }) { select(id: next.id) }
            else { _ = newTab() }
        }
        guard selectedTab?.group?.id != id else { return }
        cleanUp(approved)
    }

    func toggleMute(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }), !tab.isAssistant else { return }
        if mutedIDs.contains(id) { mutedIDs.remove(id) } else { mutedIDs.insert(id) }
        chromeBrowsers[id]?.browser.isAudioMuted = mutedIDs.contains(id)
    }

    func requestCleanup(for id: UUID?) {
        if !cleanupInProgress { cleanupAnchor = id }
    }

    func cleanupCandidates(_ mode: TabCleanup, keeping anchor: UUID) -> [BrowserTab] {
        var excluded = downloads.protectedTabs.union(pendingPageCloses.keys)
        excluded.formUnion(audibleIDs)
        if let id = backgroundAgentTabID { excluded.insert(id) }
        if let id = automaticVideoID { excluded.insert(id) }
        excluded.insert(selectedID)
        if let previewID { excluded.insert(previewID) }
        if let compactPage { excluded.insert(compactPage.id) }
        for split in splits { excluded.formUnion(split.members) }
        return mode.candidates(in: tabs, keeping: anchor, protected: excluded, lastUsed: lastUsed)
    }

    func cleanUp(_ approved: [BrowserTab]) {
        guard !cleanupInProgress, !approved.isEmpty, approved.count <= 20 else { return }
        cleanupAnchor = nil
        cleanupClosed.removeAll()
        cleanupQueue = approved
        cleanupInProgress = true
        closeNextApprovedTab()
    }

    private func closeNextApprovedTab() {
        cleanupCurrent = nil
        let eligible = cleanupCandidates(.others, keeping: selectedID)
        while !cleanupQueue.isEmpty {
            let tab = cleanupQueue.removeFirst()
            guard eligible.contains(where: { $0.id == tab.id && $0.urlString == tab.urlString }) else { continue }
            let id = tab.id
            cleanupCurrent = id
            requestPageClose(for: id) { [weak self] in
                self?.finishClosingTab(id: id)
                self?.closeNextApprovedTab()
            }
            return
        }
        cleanupInProgress = false
    }

    var canUndoCleanup: Bool { !cleanupInProgress && !cleanupClosed.isEmpty }

    func undoCleanup() {
        guard canUndoCleanup else { return }
        for tab in recentlyClosedTabs where cleanupClosed.contains(tab.id) {
            collection.addTab(tab, select: false)
            closedAt[tab.id] = nil
        }
        recentlyClosedTabs.removeAll { cleanupClosed.contains($0.id) }
        cleanupClosed.removeAll()
    }

    func closeSelectedTab() {
        if previewID != nil { dismissPreview(); return }
        closeTab(id: selectedID)
    }

    func select(id: UUID) {
        guard collection.tabs.contains(where: { $0.id == id }) else { return }
        if collection.selectedID != id { collection.select(id: id) }
        // Touch the page so selection is never blank.
        materialisePage(for: id)
    }

    func selectNext() {
        if collection.tabs.count > 1 { collection.selectNext() }
        materialisePage(for: selectedID)
    }

    func selectPrevious() {
        if collection.tabs.count > 1 { collection.selectPrevious() }
        materialisePage(for: selectedID)
    }

    func selectTab(atOneBasedIndex index: Int) {
        guard index > 0, collection.tabs.indices.contains(index - 1) else { return }
        select(id: collection.tabs[index - 1].id)
    }

    func selectLastTab() {
        guard let last = collection.tabs.last else { return }
        select(id: last.id)
    }

    func requestAddressFieldFocus() {
        let target: AddressFieldTarget = split != nil ? .pane(selectedID) : (selectedTabHasNoPage ? .newTab : .toolbar)
        if let owner = BrowserWindowFocus.keyboardOwner, AddressTextField.focus(target, in: owner) { return }
        addressFieldFocusRequest = UUID()
    }

    func requestFindInPage() {
        guard !isAssistantTab(selectedID), !selectedTabHasNoPage else { return }
        findInPageRequest = UUID()
    }

    func stopFinding(in id: UUID) {
        // Never recreate a store when its tab has just closed.
        browserStores[id]?.find("")
    }

    func findInSelectedPage(_ query: String, backwards: Bool = false) {
        guard !isAssistantTab(selectedID), !selectedTabHasNoPage else { return }
        selectedBrowser.find(query, backwards: backwards)
    }

    // MARK: - Hand-off to the system browser

    /// The live page address of a tab, when it names a real web page.
    ///
    /// Read from the live web view rather than the address bar: the address
    /// field also holds a half-typed query, which must never be handed to
    /// another application. A tab with no page, including the assistant page,
    /// has no address to hand off.
    func pageURL(for id: UUID) -> URL? {
        guard !isAssistantTab(id) else { return nil }
        let live = webViews[id]?.url?.absoluteString
        let stored = collection.tabs.first { $0.id == id }?.urlString
        guard let raw = live ?? stored else { return nil }
        return URLNormalisation.explicitHTTPURL(from: raw)
    }

    /// Hand a tab's page to the user's default browser.
    ///
    /// Local builds lack the managed browser capabilities, so a separate
    /// browser can be useful for sign-in. This is an explicit handoff. A failed launch leaves a retryable notice. Refuse to route
    /// back into Kestrel when it is itself the default browser.
    @discardableResult
    func openPageInDefaultBrowser(for id: UUID) -> Bool {
        guard tabs.contains(where: { $0.id == id }), !isAssistantTab(id) else { return false }
        let opened = pageURL(for: id).map(openExternalURL) ?? false
        browser(for: id).completeBrowserHandoff(opened: opened)
        return opened
    }

    @discardableResult
    func openSelectedPageInDefaultBrowser() -> Bool {
        openPageInDefaultBrowser(for: selectedID)
    }

    /// Places the selected tab in the requested pane. The first split keeps
    /// the current page on that side and creates a fresh tab in the other pane.
    /// Later placements replace a pane, or swap panes if the selected tab is
    /// already visible on the opposite side.
    func placeSelectedTab(on side: BrowserSplitSide) {
        let currentID = selectedID
        guard let currentTab = collection.tabs.first(where: { $0.id == currentID }) else { return }

        if var currentSplit = split {
            currentSplit.place(currentID, on: side)
            saveSplit(currentSplit)
        } else {
            let otherID = newTab(select: false)
            guard otherID != currentID else { return }
            let leftID = side == .left ? currentID : otherID
            let rightID = side == .right ? currentID : otherID
            saveSplit(BrowserSplit(leftTabID: leftID, rightTabID: rightID))
            _ = webView(for: otherID)
        }

        collection.select(id: currentTab.id)
        materialisePage(for: currentID)
    }

    func focusSplitPane(_ side: BrowserSplitSide) {
        guard let split else { return }
        let id = split.tabID(for: side)
        guard selectedID != id else { return }
        collection.select(id: id)
        materialisePage(for: id)
    }

    /// Reuse the blank dashboard for Launch Services links. Existing
    /// documents must survive external links and attachment downloads.
    func open(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return
        }
        dismissNewTabSearch()
        if !isBlank(selectedID) {
            _ = newTab(urlString: url.absoluteString, externalTarget: url)
            return
        }
        let id = selectedID
        let browser = browser(for: id)
        _ = webView(for: id)
        browser.addressText = url.absoluteString
        browser.submitAddress()
    }

    @Published var pinStorageFull = false

    private func fitsPinArchive(_ proposed: TabCollection) -> Bool {
        guard PinnedTabArchive.encode(proposed.pinnedTabs) != nil else {
            pinStorageFull = true
            return false
        }
        return true
    }

    func setPinned(_ pinned: Bool, for id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }), tab.isPinned != pinned else { return }
        if pinned {
            guard tab.canPin, collection.pinnedTabs.count < PinnedTabArchive.maximumCount else { return }
        }
        var proposed = collection
        proposed.setPinned(pinned, for: id)
        guard !pinned || fitsPinArchive(proposed) else { return }
        collection = proposed
        savePins()
    }

    @discardableResult
    func addPinnedTab(title: String, address: String) -> UUID? {
        guard collection.pinnedTabs.count < PinnedTabArchive.maximumCount,
              let url = URLNormalisation.explicitHTTPURL(from: address)
                ?? URLNormalisation.hostLikeURL(from: address) else { return nil }
        let name = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        let tab = BrowserTab(title: name.isEmpty ? (url.host ?? "Website") : name,
                             urlString: url.absoluteString, isPinned: true)
        guard tab.canPin else { return nil }
        var proposed = collection
        proposed.addTab(tab, select: false)
        guard fitsPinArchive(proposed) else { return nil }
        collection = proposed
        savePins()
        return tab.id
    }

    func renameTab(id: UUID, to title: String) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        var proposed = collection
        proposed.rename(id: id, to: title)
        guard !tab.isPinned || fitsPinArchive(proposed) else { return }
        collection = proposed
        if tab.isPinned { savePins() }
    }

    @discardableResult
    func moveTab(id: UUID, to targetID: UUID) -> Bool {
        let moved = collection.move(id: id, to: targetID)
        // A successful move stays within its group.
        if moved, tabs.contains(where: { $0.id == targetID && $0.isPinned }) { savePins() }
        return moved
    }

    func moveTab(id: UUID, by offset: Int) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        let group = tabs.filter { $0.isPinned == tab.isPinned }
        guard let index = group.firstIndex(where: { $0.id == id }),
              group.indices.contains(index + offset) else { return }
        moveTab(id: id, to: group[index + offset].id)
    }

    func resetPinnedTab(id: UUID) {
        guard tabs.contains(where: { $0.id == id && $0.isPinned }) else { return }
        requestPageClose(for: id) { [weak self] in
            guard let self else { return }
            self.discardPage(for: id)
            self.advancePageGeneration(for: id)
            self.collection.resetPinnedPage(id: id)
            self.select(id: id)
        }
    }

    func duplicateTab(id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }), !tab.isAssistant else { return }
        let duplicateID = newTab(urlString: tab.urlString)
        if let name = tab.customTitle { collection.rename(id: duplicateID, to: name) }
    }

    func reopenClosedTab(id: UUID? = nil) {
        guard let index = recentlyClosedTabs.lastIndex(where: { id == nil || $0.id == id }) else { return }
        let tab = recentlyClosedTabs.remove(at: index)
        closedAt[tab.id] = nil
        cleanupClosed.remove(tab.id)
        collection.addTab(tab)
        select(id: tab.id)
        dismissNewTabSearch()
    }

    func applyTransfer(_ additions: [BrowserTab]) {
        var updated = collection
        for page in additions { updated.addTab(page, select: false) }
        collection = updated
        savePins()
        flushSession()
    }

    func undoTransfer(_ additions: [BrowserTab]) -> Int {
        var updated = collection
        var removed = 0
        for page in additions where updated.tabs.contains(page) && page.id != selectedID
            && webViews[page.id] == nil && chromeBrowsers[page.id] == nil
            && !splits.contains(where: { $0.members.contains(page.id) }) {
            updated.close(id: page.id)
            removed += 1
        }
        collection = updated
        savePins()
        flushSession()
        return removed
    }

    private func savePins() {
        if workspaceID != BrowserWorkspace.primary.id { flushSession(); return }
        guard let pinArchiveDefaults, let data = PinnedTabArchive.encode(tabs) else { return }
        pinArchiveDefaults.set(data, forKey: PinnedTabArchive.key)
    }

    // MARK: - Lazily built pages

    func browser(for id: UUID) -> BrowserStore {
        if let existing = browserStores[id] { return existing }
        let store = BrowserStore(tab: collection.tabs.first { $0.id == id })
        store.searchEngine = searchEngine
        browserStores[id] = store
        // An assistant tab has no page, so nothing may write back to it: the
        // observer copies a page's title and address onto the tab, and an empty
        // store would relabel the rail row "New Tab" the moment anything asked
        // for the tab's browser — which the rail's own background does.
        if !isAssistantTab(id) {
            observe(store, id: id)
        }
        return store
    }

    func webView(for id: UUID) -> CefWebViewModel {
        if let existing = webViews[id] {
            return existing
        }
        let store = browser(for: id)
        var options = CefBrowserOptions()
        options.runtimeStyle = .chrome
        options.profile = .default
        let initialURL = URLNormalisation.destinationURL(from: store.addressText, searchEngine: searchEngine)
        let view = CefWebViewModel(url: initialURL, options: options)
        bindPageActions(view, id: id)
        webViews[id] = view
        store.attach(to: view, tabID: id)
        return view
    }

    private func bindPageActions(_ view: CefWebViewModel, id: UUID) {
        view.onDownloadProgress = { [weak self, weak view] download in
            guard let self, let view, self.webViews[id] === view else { return }
            let direct = self.externalCandidates[id].map { $0 == download.url } ?? false
            self.downloads.update(download, tab: id, direct: direct)
            self.finishExternalDownload(download, in: id)
        }
        view.onWindowOpen = { [weak self] request in
            guard let targetURL = request.targetURL,
                  let scheme = targetURL.scheme?.lowercased(), ["http", "https"].contains(scheme),
                  targetURL.host != nil else { return .deny }
            guard let self else { return .deny }
            let address = targetURL.absoluteString
            let select = request.disposition.prefersForeground
            // Window creation comes from CEF's popup callback. Defer building
            // the Chrome-runtime window until that callback has returned.
            Task { @MainActor [weak self] in
                _ = self?.newTab(urlString: address, select: select)
            }
            return .handled
        }
    }

    /// Read-only lookup for SwiftUI. Never create a window during rendering.
    func preparedBrowser(for id: UUID) -> CefChromeBrowser? {
        guard let browser = chromeBrowsers[id], browser.isWindowAlive else { return nil }
        return browser
    }

    /// Returns the persistent Chrome-runtime browser for a tab. The SwiftUI
    /// host may disappear while the user changes tabs; this CEF-owned browser
    /// stays alive so the page, history, forms and extension state survive.
    func chromeBrowser(for id: UUID) -> CefChromeBrowser? {
        let sample = collection.selectedID == id ? selectionTrace : nil
        if let existing = preparedBrowser(for: id) {
            if let sample { DiagnosticTrace.shared.mark(.reuse, for: sample) }
            return existing
        }
        guard CefRuntime.shared.isAcceptingBrowsers,
              collection.tabs.contains(where: { $0.id == id }), pendingPageCloses[id] == nil else { return nil }
        // Native CEF creation can service AppKit/SwiftUI reentrantly before it
        // returns. Reserve the tab before that call so another host cannot
        // create a second browser and overwrite the model's browser registry.
        guard creatingChromePageIDs.insert(id).inserted else {
            deferredChromeHostIDs.insert(id)
            if CommandLine.arguments.contains("--kestrel-desktop-audit") {
                try? FileHandle.standardError.write(contentsOf: Data("KESTREL_DESKTOP chromeCreate deferred tab=\(id)\n".utf8))
            }
            return nil
        }
        defer {
            creatingChromePageIDs.remove(id)
            // A reentrant SwiftUI task received nil. Retry it only after the
            // reserved browser is published, without replacing that browser.
            if deferredChromeHostIDs.remove(id) != nil, chromeBrowsers[id]?.isWindowAlive == true,
               collection.tabs.contains(where: { $0.id == id }) {
                advancePageGeneration(for: id)
            }
        }
        let model = webView(for: id)
        observedVideo.remove(id)
        observedDocuments.removeValue(forKey: id)
        installingObservers.removeValue(forKey: id)
        if CommandLine.arguments.contains("--kestrel-desktop-audit") {
            let trace = "KESTREL_DESKTOP chromeCreate begin tab=\(id) model=\(ObjectIdentifier(model)) tabs=\(tabs.count) existing=\(chromeBrowsers.count)\n"
            try? FileHandle.standardError.write(contentsOf: Data(trace.utf8))
        }
        var options = CefChromeBrowserOptions()
        options.isFrameless = true
        options.isResizable = false
        // Keep Chromium's genuine extension actions in this existing page
        // window, beneath Kestrel's native toolbar overlay.
        options.showsChromeToolbar = true
        options.chromeToolbarHeight = 40
        options.initialBounds = CGRect(x: -4096, y: -4096, width: 800, height: 600)
        let initialURL = model.url ?? URL(string: "about:blank")!
        if let sample { DiagnosticTrace.shared.mark(.createStart, for: sample) }
        let chrome = CefChromeBrowser.create(url: initialURL, options: options, delegate: model)
        if let sample, selectionTrace == sample, DiagnosticTrace.shared.isRecording {
            DiagnosticTrace.shared.mark(.createEnd, for: sample)
            // Observe only the first main-frame request. Leave navigation policy
            // with the normal delegate and never replace an existing handler.
            let browser = chrome.browser
            if browser.onBeforeMainFrameNavigation == nil {
                browser.onBeforeMainFrameNavigation = { [weak self, weak browser] _, _ in
                    browser?.onBeforeMainFrameNavigation = nil
                    if self?.selectionTrace == sample { DiagnosticTrace.shared.mark(.request, for: sample) }
                    return false
                }
            }
        }
        // The user can close the tab or quit in the nested AppKit loop. Do
        // not publish an orphan page into a removed/replaced model.
        guard CefRuntime.shared.isAcceptingBrowsers,
              collection.tabs.contains(where: { $0.id == id }), webViews[id] === model else {
            chrome.hide()
            DispatchQueue.main.async { chrome.close() }
            return nil
        }
        model.kestrelAttach(chrome.browser)
        let delegate = CefBrowserDelegateProxy(model: model, store: browser(for: id), tabs: self)
        chrome.browser.delegate = delegate
        browserDelegates[id] = delegate
        chrome.hide()
        chromeBrowsers[id] = chrome
        if mutedIDs.contains(id) { chrome.browser.isAudioMuted = true }
        if CommandLine.arguments.contains("--kestrel-desktop-audit") {
            let trace = "KESTREL_DESKTOP chromeCreate complete tab=\(id) browser=\(chrome.browser.id) window=\(chrome.nsWindow?.windowNumber ?? -1)\n"
            try? FileHandle.standardError.write(contentsOf: Data(trace.utf8))
        }
        bindPageClose(chrome, id: id)
        return chrome
    }

    private func bindPageClose(_ chrome: CefChromeBrowser, id: UUID) {
        chrome.onWindowDestroyed = { [weak self, weak chrome] in
            guard let self, let chrome, self.chromeBrowsers[id] === chrome else { return }
            let completion = self.pendingPageCloses.removeValue(forKey: id)
            self.chromeBrowsers[id] = nil
            self.observedVideo.remove(id)
            self.observedDocuments.removeValue(forKey: id)
            self.installingObservers.removeValue(forKey: id)
            if let completion { completion() }
            else if !CefRuntime.shared.isTerminationRequested { self.finishClosingTab(id: id) }
            else { self.discardPage(for: id); self.advancePageGeneration(for: id) }
        }
    }

    /// Chromium's post-install notification asks for a normal tabbed browser;
    /// CEF Views hosts are popup-style internally, so Chromium creates a second
    /// full Chrome window. Keep installation/profile state in the runtime, but
    /// dismiss its blank UI and show onboarding GET pages as Kestrel tabs.
    func routeChromeUIBrowser(_ browser: CefBrowser) {
        var resolved = false
        browser.onBeforeMainFrameNavigation = { [weak self, weak browser] url, method in
            guard !resolved else { return true }
            resolved = true
            let destination = ChromiumExtensionNavigation.destination(
                url, method: method, usesDefaultProfile: browser?.usesGlobalRequestContext == true
            )
            // Never destroy/create browsers while Chromium is adding a tab or
            // in OnBeforeBrowse. Cancel the original navigation first; it has
            // not loaded a form, account page or extension script to duplicate.
            DispatchQueue.main.async { [weak self, weak browser] in
                browser?.nativeView?.window?.orderOut(nil)
                if let destination, let self, CefRuntime.shared.isAcceptingBrowsers {
                    _ = self.newTab(urlString: destination.absoluteString)
                }
                browser?.close(force: false)
            }
            return true
        }
        DispatchQueue.main.async { [weak browser] in
            browser?.nativeView?.window?.orderOut(nil)
        }
    }

    /// Whether a live page exists for this tab.
    ///
    /// Exposed so the rule that an assistant tab never gets a browser can be
    /// checked directly. A stray page is invisible until it is quietly
    /// holding a Chromium browser open behind a chat.
    func hasLiveWebView(for id: UUID) -> Bool {
        webViews[id] != nil
    }

    /// An unsaved background form must be visible when it asks to stay open.
    func revealBrowser(_ browser: CefBrowser) {
        guard let entry = webViews.first(where: { $0.value.kestrelBrowser === browser }) else { return }
        select(id: entry.key)
    }

    /// Opens Chromium's built-in manager for the installed extensions.
    func openChromiumExtensions() {
        openChromiumPage("chrome://extensions")
    }

    func canShowExtensionActions(for id: UUID) -> Bool {
        guard !BrowserWindowFocus.privateWindowActive, windowRelease == nil,
              CefRuntime.shared.isAcceptingBrowsers, collection.tabs.contains(where: { $0.id == id }),
              pendingPageCloses[id] == nil, !isAssistantTab(id), let chrome = chromeBrowsers[id], chrome.isWindowAlive,
              let page = chrome.nsWindow else { return false }
        return page.isVisible && page.parent != nil
    }

    func extensionActionID(forKey key: String) -> String? {
        guard canShowExtensionActions(for: selectedID), let chrome = chromeBrowsers[selectedID] else { return nil }
        return ChromiumExtensionCatalog.localActionID(key: key, installed: ChromiumInstalledExtensions.shared.installed,
                                                      lookup: chrome.browser.extensionCommand)
    }

    func showExtensionMenu(for id: UUID, anchorLabel: String? = nil) {
        activateExtension(name: nil, for: id, anchorLabel: anchorLabel)
    }

    func showExtensionAction(_ id: String, for tabID: UUID? = nil, anchorLabel: String? = nil) {
        guard let action = ChromiumInstalledExtensions.shared.actions.first(where: { $0.id == id }) else { return }
        let names = ChromiumInstalledExtensions.shared.actions.filter { $0.name == action.name }
        activateExtension(name: names.count == 1 ? action.name : nil, for: tabID ?? selectedID,
                          anchorLabel: anchorLabel ?? "Open \(action.name) toolbar extension")
    }

    func pinnedExtensionActions(_ installed: [ChromiumExtensionDescriptor]) -> [PinnedExtensionAction] {
        guard canShowExtensionActions(for: selectedID), let chrome = chromeBrowsers[selectedID] else { return [] }
        return ChromiumExtensionActions.pinnedActions(in: chrome, tabID: selectedID, installed: installed)
    }

    func invalidateExtensionAction() {
        extensionActionRequest = UUID()
    }

    /// Chromium may take several run-loop turns to expose its action button.
    /// Returning to the same URL, pane or window must not revive an old press.
    func beginExtensionAction(for id: UUID) -> @MainActor () -> Bool {
        let request = UUID()
        extensionActionRequest = request
        guard let store = browserStores[id], collection.selectedID == id else { return { false } }
        let document = store.documentID
        let address = store.addressText
        return { [weak self, weak store] in
            guard let self, let store else { return false }
            return self.extensionActionRequest == request && self.collection.selectedID == id
                && self.browserStores[id] === store && store.documentID == document
                && store.addressText == address && self.pendingPageCloses[id] == nil
                && self.windowRelease == nil && !BrowserWindowFocus.privateWindowActive
        }
    }

    private func activateExtension(name: String?, for id: UUID, anchorLabel: String? = nil) {
        guard canShowExtensionActions(for: id), let chrome = chromeBrowsers[id] else { return }
        select(id: id)
        let current = beginExtensionAction(for: id)
        ChromiumExtensionActions.show(in: chrome, name: name, anchorLabel: anchorLabel) { [weak self, weak chrome] in
            guard let self, let chrome else { return false }
            return current() && self.chromeBrowsers[id] === chrome && CefRuntime.shared.isAcceptingBrowsers
        }
    }

    func openChromiumPage(_ address: String) {
        guard let url = URLNormalisation.chromiumInternalURL(from: address) else { return }
        if CommandLine.arguments.contains("--kestrel-desktop-audit") {
            let line = "KESTREL_DESKTOP internalPage received host=\(url.host ?? "nil") mode=\(RunLoop.current.currentMode?.rawValue ?? "nil") tabs=\(tabs.count)\n"
            try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
        }
        // CEF creates a native top-level view for a new page. Do that after
        // AppKit finishes menu tracking, rather than inside the menu callback.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let before = self.tabs.count
                _ = self.newTab(urlString: url.absoluteString)
                if CommandLine.arguments.contains("--kestrel-desktop-audit") {
                    let line = "KESTREL_DESKTOP internalPage applied before=\(before) after=\(self.tabs.count)\n"
                    try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
                }
            }
        }
    }

    static func externalLinkScheme(_ url: URL, userGesture: Bool, isRedirect: Bool) -> String? {
        guard userGesture, !isRedirect, url.user == nil, url.password == nil,
              let scheme = url.scheme?.lowercased(),
              ["mailto", "tel", "sms", "facetime", "maps", "itms-apps"].contains(scheme) else { return nil }
        return scheme
    }

    @discardableResult
    func openExternalNavigation(_ url: URL, userGesture: Bool, isRedirect: Bool) -> Bool {
        guard Self.externalLinkScheme(url, userGesture: userGesture, isRedirect: isRedirect) != nil else { return false }
        return openExternalURL(url)
    }

    /// The store for the selected tab, used to wire the AI sidebar to the page
    /// that is actually on screen.
    var currentOperator: BrowserOperator {
        BrowserOperator(webView: webView(for: selectedID), tabID: selectedID)
    }

    private var preparedProfileFill: ProfileFillPreview?
    var personalProfileProvider: @MainActor () -> PersonalProfile = { PersonalProfile() }

    func clearProfileFill() { preparedProfileFill = nil }

    func prepareProfileFill(_ context: BrowserActionContext) async -> ProfileFillPreview? {
        preparedProfileFill = nil
        guard isCurrent(context) else { return nil }
        let view = webView(for: context.tabID)
        let preview = await ProfileFormAdapter.prepare(webView: view, tabID: context.tabID,
                                                       context: context, profile: personalProfileProvider())
        guard isCurrent(context), !Task.isCancelled else { return nil }
        preparedProfileFill = preview
        return preview
    }

    var backgroundAgentTabID: UUID?
    func actionContext(for id: UUID) -> BrowserActionContext? {
        guard collection.tabs.contains(where: { $0.id == id }), !isAssistantTab(id) else { return nil }
        let address = browser(for: id).addressText
        guard URLNormalisation.explicitHTTPURL(from: address) != nil else { return nil }
        return BrowserActionContext(tabID: id, pageURL: address)
    }

    func requiresCheckoutHandoff(_ context: BrowserActionContext) async -> Bool {
        guard isCurrent(context) else { return true }
        if let url = URL(string: context.pageURL), url.path.range(of: #"(?i)(?:^|[/_.-])(checkout|payment)(?:[/_.-]|$)"#, options: .regularExpression) != nil { return true }
        let script = #"return Array.from(document.querySelectorAll('input[autocomplete^="cc-"], input[name*="cardnumber" i], input[name*="card-number" i], input[name*="card_number" i]')).slice(0, 100).some(el => { const r=el.getBoundingClientRect(); const s=getComputedStyle(el); return r.width>0 && r.height>0 && s.display!=='none' && s.visibility==='visible'; });"#
        let result = await CefScriptRunner.shared.evaluateBody(script, in: webView(for: context.tabID), tabID: context.tabID) as? Bool
        return result ?? true
    }

    var currentActionContext: BrowserActionContext? {
        let id = selectedID
        // The assistant page is not a page: it has no web view and nothing to
        // read. Returning nil keeps a question asked there from being answered
        // or searched against the last site the user was on.
        guard !isAssistantTab(id) else { return nil }
        let address = browser(for: id).addressText
        guard URLNormalisation.explicitHTTPURL(from: address) != nil else { return nil }
        return BrowserActionContext(tabID: id, pageURL: address)
    }

    func capturePageContext(for context: BrowserActionContext, limit: Int, includeControls: Bool = false, query: String? = nil) async -> PageContext? {
        guard !isAssistantTab(context.tabID) else { return nil }
        guard isCurrent(context), await browser(for: context.tabID).waitUntilReady(),
              isCurrent(context), !Task.isCancelled else { return nil }
        let pageContext = await BrowserOperator(webView: webView(for: context.tabID), tabID: context.tabID)
            .capturePageContext(limit: limit, includeControls: includeControls, query: query)
        guard isCurrent(context) else { return nil }
        return pageContext
    }

    /// One temporary viewport image; no files, cookies or profile data are read.
    /// All text-entry fields are masked. Password pages are omitted entirely.
    func captureAgentPageImage(for context: BrowserActionContext) async -> Data? {
        guard isCurrent(context), !Task.isCancelled else { return nil }
        let view = webView(for: context.tabID)
        guard !view.kestrelHasChromeOverlay else { return nil }
        let script = #"""
        if (document.querySelector('input[type="password"]')) { return null; }
        const fields = Array.from(document.querySelectorAll('input:not([type="radio"]):not([type="checkbox"]):not([type="button"]):not([type="submit"]), textarea, [contenteditable="true"]'));
        if (fields.length > 500) { return null; }
        return fields.map(el => {
            const r = el.getBoundingClientRect(); return {x:r.x,y:r.y,width:r.width,height:r.height};
        });
        """#
        guard let masks = await CefScriptRunner.shared.evaluateBody(script, in: view, tabID: context.tabID) as? [[String: Double]],
              isCurrent(context), !Task.isCancelled, !view.isLoading, !view.kestrelHasChromeOverlay,
              let nativeView = view.kestrelBrowser?.nativeView,
              nativeView.bounds.width > 0, nativeView.bounds.height > 0 else { return nil }
        let bounds = view.kestrelPageBounds
        guard !bounds.isNull, bounds.width > 0, bounds.height > 0 else { return nil }
        let representation = nativeView.bitmapImageRepForCachingDisplay(in: bounds)
        guard let representation else { return nil }
        nativeView.cacheDisplay(in: bounds, to: representation)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(representation)
        guard isCurrent(context), !Task.isCancelled, !view.isLoading, !view.kestrelHasChromeOverlay,
              let currentMasks = await CefScriptRunner.shared.evaluateBody(script, in: view, tabID: context.tabID) as? [[String: Double]],
              currentMasks == masks, view.kestrelPageBounds == bounds else { return nil }
        let output = NSImage(size: image.size)
        output.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: image.size))
        NSColor.windowBackgroundColor.setFill()
        let sx = image.size.width / bounds.width, sy = image.size.height / bounds.height
        for mask in masks {
            guard let x = mask["x"], let y = mask["y"], let w = mask["width"], let h = mask["height"],
                  x.isFinite, y.isFinite, w.isFinite, h.isFinite else { continue }
            NSRect(x: x * sx, y: image.size.height - (y + h) * sy, width: max(0, w * sx), height: max(0, h * sy)).fill()
        }
        output.unlockFocus()
        guard let tiff = output.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.6]),
              jpeg.count <= WorkBuddyInvocation.maximumImageBytes else { return nil }
        return jpeg
    }

    /// Opens an ordinary search in a fresh foreground tab, then returns only
    /// bounded visible result text. It never clicks a result or operates the
    /// searched page.
    func searchAndCapture(query: String, mode: WebSearchMode = .web, limit: Int) async -> PageContext? {
        guard let url = searchEngine.searchURL(for: query, mode: mode) else { return nil }
        let id = newTab(urlString: url.absoluteString)
        let store = browser(for: id)
        _ = chromeBrowser(for: id)

        guard await store.loadAndWait(for: url), collection.selectedID == id else { return nil }
        let context = BrowserActionContext(tabID: id, pageURL: store.addressText)
        return await capturePageContext(for: context, limit: limit)
    }

    /// Returns the title, address and bounded visible text of any open tab.
    ///
    /// `capturePageContext(for:)` deliberately refuses a tab that is not the
    /// active one, because it is the path a browser *action* takes. Connecting a
    /// tab from the new tab page is a read-only convenience and must work on
    /// background tabs, so it goes through the operator directly and never
    /// operates the page.
    func captureTabSnapshot(for id: UUID, limit: Int = NewTabAttachmentBuilder.maximumCharactersPerAttachment) async -> (title: String, url: String, text: String)? {
        guard let tab = collection.tabs.first(where: { $0.id == id }) else { return nil }
        let store = browser(for: id)
        guard URLNormalisation.explicitHTTPURL(from: store.addressText) != nil else { return nil }
        _ = chromeBrowser(for: id)
        guard await store.waitUntilReady() else { return nil }
        let context = await BrowserOperator(webView: webView(for: id), tabID: id)
            .capturePageContext(limit: limit)
        guard let context, !context.textSnapshot.isEmpty else { return nil }
        let title = tab.displayTitle
        return (
            title: title,
            url: store.addressText,
            text: context.textSnapshot
        )
    }

    func perform(_ action: BrowserAction, for context: BrowserActionContext?, requiresProductOptionGroup: Bool = false) async -> ActionResult {
        guard let context, isCurrent(context) else {
            return ActionResult(
                kind: action.kind,
                status: .skipped,
                summary: action.summary,
                detail: "The active tab or page changed before approval. Please ask again on the current page."
            )
        }

        let browser = browser(for: context.tabID)
        if case .fillProfile(let id) = action {
            let preview = preparedProfileFill
            preparedProfileFill = nil
            guard let preview, id == preview.id, preview.context == context else {
                return .skipped(action, reason: "The local form preview expired. Ask again to review current details.")
            }
            let filled = await ProfileFormAdapter.fill(webView: webView(for: context.tabID), tabID: context.tabID, preview: preview)
            return ActionResult(kind: .fillProfile, status: filled ? .succeeded : .failed,
                summary: filled ? "Filled the approved empty fields" : "Form filling stopped",
                detail: "Nothing was submitted by Kestrel. Review the form; changed controls may have left some fields unfilled.")
        }
        if case .openURL(let value) = action {
            guard let url = URLNormalisation.explicitHTTPURL(from: value)
                    ?? URLNormalisation.hostLikeURL(from: value) else {
                return ActionResult(
                    kind: action.kind,
                    status: .failed,
                    summary: action.summary,
                    detail: "The address was not a valid http or https URL."
                )
            }
            guard await browser.loadAndWait(for: url) else {
                return ActionResult(
                    kind: action.kind,
                    status: .failed,
                    summary: action.summary,
                    detail: "The page did not finish loading. You can stop the browser action at any time."
                )
            }
            return ActionResult(
                kind: action.kind,
                status: .succeeded,
                summary: "Opened \(url.absoluteString)",
                detail: nil
            )
        }

        if [.goBack, .goForward, .reload].contains(action.kind) {
            let completed = await browser.navigateAndWait(action)
            return ActionResult(kind: action.kind, status: completed ? .succeeded : .failed,
                                summary: action.summary,
                                detail: completed ? nil : "Navigation did not complete; no fresh page was confirmed.")
        }
        if case .stop = action {
            browser.stopLoading()
            return ActionResult(kind: action.kind, status: .succeeded, summary: action.summary, detail: nil)
        }
        let operatorForTab = BrowserOperator(
            webView: webView(for: context.tabID),
            tabID: context.tabID,
            requiresProductOptionGroup: requiresProductOptionGroup,
            canContinue: { [weak self] in self?.isCurrent(context) == true },
            cursorPresentation: { [weak browser] presentation in
                browser?.updateAgentCursorPresentation(presentation)
            }
        )
        let result = await operatorForTab.perform(action)
        guard !Task.isCancelled, actionContext(for: context.tabID) != nil, (contextTabID == context.tabID || backgroundAgentTabID == context.tabID) else {
            return .skipped(action, reason: "Stopped because the approved tab is no longer active.")
        }
        if result.status == .succeeded, action.kind == .clickText || action.kind == .searchPage {
            guard await browser.waitUntilReady() else {
                return ActionResult(kind: action.kind, status: .failed, summary: action.summary,
                                    detail: "The control was activated, but the destination did not finish loading.")
            }
        }
        return result
    }

    private func observe(_ store: BrowserStore, id: UUID) {
        let cancellable = store.$pageTitle
            .combineLatest(store.$addressText, store.$faviconURL)
            .removeDuplicates { previous, next in
                previous.0 == next.0 && previous.1 == next.1 && previous.2 == next.2
            }
            .sink { [weak self] title, address, faviconURL in
                guard let self else { return }
                guard let tab = self.tabs.first(where: { $0.id == id }) else {
                    guard let key = self.parked.first(where: { $0.value.collection.tabs.contains { $0.id == id } })?.key,
                          let old = self.parked[key]?.collection.tabs.first(where: { $0.id == id }) else { return }
                    self.parked[key]?.collection.update(id: id, title: title, urlString: address, faviconURL: faviconURL)
                    // Parked sessions persist destinations, never live titles or icons.
                    if old.urlString != address { self.scheduleSessionSave() }
                    return
                }
                guard tab.title != title || tab.urlString != address || tab.faviconURL != faviconURL else { return }
                self.collection.update(
                    id: id,
                    title: title,
                    urlString: address,
                    faviconURL: faviconURL
                )
            }
        cancellables[id] = cancellable
    }

    private func ensureFallbackTab() -> UUID {
        if let existing = collection.selectedID {
            return existing
        }
        let tab = collection.addTab(BrowserTab())
        return tab.id
    }

    private func isCurrent(_ context: BrowserActionContext) -> Bool {
        // Checked against the tab the assistant is reading rather than the
        // selected one: on the assistant page those differ by design, and
        // comparing against the chat's own tab would reject every read.
        guard collection.tabs.contains(where: { $0.id == context.tabID }), contextTabID == context.tabID || backgroundAgentTabID == context.tabID else { return false }
        return URLNormalisation.explicitHTTPURL(from: context.pageURL) != nil
            && browser(for: context.tabID).addressText == context.pageURL
    }
}

#endif
