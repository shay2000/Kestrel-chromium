#if canImport(AppKit) && canImport(CefKit)
import AppKit
import Combine
import Foundation

/// Metadata for Kestrel's own Chromium profile. Chromium owns installation,
/// permissions and action execution; this catalogue only supplies shortcut labels.
@MainActor
final class ChromiumInstalledExtensions: ObservableObject {
    static let shared = ChromiumInstalledExtensions()
    @Published private(set) var installed: [ChromiumExtensionDescriptor] = []
    @Published private(set) var readFailed = false
    @Published private(set) var pinnedActions: [PinnedExtensionAction] = []
    var nativePinnedActions: @MainActor ([ChromiumExtensionDescriptor]) -> [PinnedExtensionAction] = { _ in [] }
    var actions: [ChromiumExtensionDescriptor] { installed.filter(\.hasAction) }
    private var polling: Task<Void, Never>?
    private var lastRead: (version: [ChromiumExtensionCatalog.PreferenceFileVersion?], at: ContinuousClock.Instant)?

    private init() {
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: .seconds(KestrelPower.shared.effective.extensionSeconds), tolerance: .milliseconds(200))
            }
        }
    }

    func refresh() async {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let profile = BrowserProfile.chromiumRoot(support).appendingPathComponent("Default", isDirectory: true)
        let approved = BrowserExtensionHost.enabledPaths().map { URL(fileURLWithPath: $0) }
        let directories = approved + BundledBlocker.directories
        let now = ContinuousClock.now
        // Re-read periodically even if preferences are unchanged. Installed
        // manifests, locales and icons can change independently of Chromium.
        let cachedVersion = approved.isEmpty && lastRead.map { now - $0.at < .seconds(30) } == true
            ? lastRead?.version : nil
        let update = await Task.detached(priority: .utility) { () -> (
            Result<[ChromiumExtensionDescriptor], Error>, [ChromiumExtensionCatalog.PreferenceFileVersion?]?
        )? in
            let version = approved.isEmpty ? ChromiumExtensionCatalog.preferenceVersion(in: profile) : nil
            guard version == nil || version != cachedVersion else { return nil }
            return (Result { try ChromiumExtensionCatalog.read(profile: profile, approvedDirectories: directories) }, version)
        }.value
        if let (result, version) = update {
            switch result {
            case .success(let values):
                lastRead = version.map { ($0, now) }
                if installed != values { installed = values }
                if readFailed { readFailed = false }
            case .failure:
                // A partially written preference file must not leave stale actions live.
                lastRead = nil
                if !installed.isEmpty { installed = [] }
                if !readFailed { readFailed = true }
            }
        }
        refreshPins()
    }

    func refreshPins() {
        let visibleActions = actions
        let pinned = visibleActions.isEmpty ? [] : nativePinnedActions(visibleActions)
        if pinnedActions != pinned { pinnedActions = pinned }
    }
}
#endif
