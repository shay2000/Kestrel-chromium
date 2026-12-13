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

    static let consentKey = "kestrel.extensions.consent.enabled"
    static let consentID = "mdjildafknihdffpkfmmpnpoiajfjnjd"
    static let launch = load("uBOLite", id: storeID, enabled: requested(BrowserProfile.defaults))
    static let consent = load("Consent-O-Matic", id: consentID,
                              enabled: BrowserProfile.defaults.bool(forKey: consentKey))
    static var directories: [URL] { [launch.directory, consent.directory].compactMap { $0 } }

    private static func load(_ resource: String, id: String, enabled: Bool) -> State {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let source = Bundle.main.resourceURL?.appendingPathComponent(resource) else { return .unavailable }
        let root = BrowserProfile.chromiumRoot(support)
        return prepare(source: source, root: root, enabled: enabled, id: id)
    }

    static func prepare(source: URL, root: URL, enabled: Bool, id: String = storeID) -> State {
        let fm = FileManager.default
        let existing = root.appendingPathComponent("Default/Extensions/" + id)
        if fm.fileExists(atPath: existing.path) { return .managed }
        guard enabled else { return .off }
        let directory = root.deletingLastPathComponent().appendingPathComponent(id == consentID ? "Bundled-Consent" : "Bundled-uBOLite")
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
