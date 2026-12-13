import Foundation

/// A separate, profile-local unpacked extension. Chromium writes indexed
/// rules into _metadata, so never load it inside the signed application.
enum BundledBlocker {
    static let key = "kestrel.extensions.ubol.enabled"
    static let storeID = "ddkjiahejlhfcafbddmgiahcphecmpfh"
    static func requested(_ defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) == nil || defaults.bool(forKey: key)
    }

    enum State: Equatable {
        case off, managed, unavailable, loaded(URL)
        var directory: URL? {
            if case .loaded(let url) = self { return url }
            return nil
        }
    }

    static let launch: State = {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let source = Bundle.main.resourceURL?.appendingPathComponent("uBOLite") else { return .unavailable }
        let root = BrowserProfile.chromiumRoot(support)
        return prepare(source: source, root: root, enabled: requested(BrowserProfile.defaults))
    }()

    static func prepare(source: URL, root: URL, enabled: Bool) -> State {
        let fm = FileManager.default
        let existing = root.appendingPathComponent("Default/Extensions/" + storeID)
        if fm.fileExists(atPath: existing.path) { return .managed }
        guard enabled else { return .off }
        let directory = root.deletingLastPathComponent().appendingPathComponent("Bundled-uBOLite")
        guard !directory.path.contains(","),
              fm.fileExists(atPath: source.appendingPathComponent("manifest.json").path) else { return .unavailable }
        do {
            try fm.createDirectory(at: directory.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Keep the unpacked ID stable across updates and restarts. Replace
            // only our own copy, never the Store directory or extension data.
            let staging = directory.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
            defer { try? fm.removeItem(at: staging) }
            try fm.copyItem(at: source, to: staging)
            if fm.fileExists(atPath: directory.path) {
                _ = try fm.replaceItemAt(directory, withItemAt: staging)
            } else {
                try fm.moveItem(at: staging, to: directory)
            }
            return .loaded(directory)
        } catch { return .unavailable }
    }
}
