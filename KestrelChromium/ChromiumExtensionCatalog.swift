import Foundation

/// Chromium owns badge state. Never reuse a native control's value on another tab.
struct PinnedExtensionAction: Equatable {
    let id: String
    let tabID: UUID
    let artwork: CGPoint? // centre measured from the top trailing corner
    private let badge: String?

    init(id: String, tabID: UUID, nativeValue: String?, artwork: CGPoint? = nil) {
        self.artwork = artwork
        self.id = id
        self.tabID = tabID
        // Some native buttons expose no value. Do not parse a localised
        // tooltip or display a long status string as a toolbar badge.
        badge = nativeValue.flatMap { value in
            guard (1...4).contains(value.count), value.utf8.count <= 16,
                  value.unicodeScalars.allSatisfy({
                      CharacterSet.alphanumerics.contains($0) || "+!?%".unicodeScalars.contains($0)
                  }) else { return nil }
            return value
        }
    }

    func badgeText(on tab: UUID) -> String? { tab == tabID ? badge : nil }
}

/// The CEF toolbar sits directly underneath the SwiftUI header. Only expose
/// the centre of a matched action in that same tab's 40-point toolbar.
struct ExtensionToolbarLayout {
    let actions: [PinnedExtensionAction]
    let trailing: CGFloat
    let spacing: CGFloat
    let centres: [CGPoint]

    init(pinned: [PinnedExtensionAction], tab: UUID, limit: Int, compact: Bool, split: Bool) {
        let selected = pinned.filter { $0.tabID == tab }
        let ordered = selected.sorted { ($0.artwork?.x ?? 0) < ($1.artwork?.x ?? 0) }
        let visible = Array(ordered.prefix(limit).reversed())
        let points = visible.compactMap(\.artwork)
        let distance = points.count == 2 ? points[0].x - points[1].x : 30
        let reserved: CGFloat = 17 + (compact ? 30 : 100) + (split ? 31 : 0)
        let end = (points.last?.x ?? 0) - reserved
        if !points.isEmpty, points.count == visible.count, (2...132).contains(end),
           (30...42).contains(distance), points.allSatisfy({ (12...28).contains($0.y) }) {
            actions = visible
            centres = points
            trailing = end
            spacing = distance - 26
        } else {
            actions = Array(pinned.prefix(limit))
            centres = []
            trailing = 7
            spacing = 4
        }
    }
}

struct ChromiumExtensionDescriptor: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let version: String
    let directory: URL
    let iconURL: URL?
    let hasAction: Bool
    let serviceWorker: Bool
    let commandShiftKey: String?
    let nativeMessaging: NativeMessaging

    enum NativeMessaging: String {
        case none, optional, required
    }
}

/// Reads only installed-extension metadata in Kestrel's own profile and
/// explicitly approved import folders. Never writes Chrome preferences.
enum ChromiumExtensionCatalog {
    enum ReadError: Error { case unreadablePreferences }

    struct PreferenceFileVersion: Equatable, Sendable {
        let inode: UInt64
        let size: UInt64
        let modified: Date
    }

    private static func preferenceFiles(in profile: URL) -> [URL] {
        ["Preferences", "Secure Preferences"].map { profile.appendingPathComponent($0) }
    }

    /// Missing files are part of the version. An unreadable or unexpected
    /// filesystem entry disables caching and goes through the normal reader.
    static func preferenceVersion(in profile: URL) -> [PreferenceFileVersion?]? {
        var versions = [PreferenceFileVersion?]()
        for file in preferenceFiles(in: profile) {
            do {
                let info = try FileManager.default.attributesOfItem(atPath: file.path)
                guard info[.type] as? FileAttributeType == .typeRegular,
                      let inode = info[.systemFileNumber] as? NSNumber,
                      let size = info[.size] as? NSNumber,
                      let modified = info[.modificationDate] as? Date else { return nil }
                versions.append(PreferenceFileVersion(inode: inode.uint64Value, size: size.uint64Value, modified: modified))
            } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
                [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) {
                versions.append(nil)
            } catch {
                return nil
            }
        }
        return versions
    }

    static func read(profile: URL, approvedDirectories: [URL] = [], languages: [String] = Locale.preferredLanguages) throws -> [ChromiumExtensionDescriptor] {
        let files = preferenceFiles(in: profile)
        var settings: [String: Any] = [:]
        var commands: [String: Any] = [:]
        var found = false
        for file in files where FileManager.default.fileExists(atPath: file.path) {
            found = true
            guard let document = json(file, limit: 32 * 1024 * 1024) else { throw ReadError.unreadablePreferences }
            if let bindings = (document["extensions"] as? [String: Any])?["commands"] as? [String: Any] {
                commands.merge(bindings) { _, newer in newer }
            }
            if let values = (document["extensions"] as? [String: Any])?["settings"] as? [String: Any] {
                settings.merge(values) { _, newer in newer }
            }
        }
        guard found else { return [] }
        // Only Chromium's active local bindings count. A manifest suggestion
        // can be unassigned, remapped, global or owned by another extension.
        var keys: [String: [String]] = [:]
        let prefix = "mac:Command+Shift+"
        for (binding, value) in commands where binding.hasPrefix(prefix) {
            let key = binding.dropFirst(prefix.count)
            guard key.utf8.count == 1, let byte = key.utf8.first, (65...90).contains(byte),
                  let command = value as? [String: Any],
                  command["command_name"] as? String == "_execute_action",
                  command["global"] as? Bool == false,
                  let id = command["extension"] as? String, validID(id) else { continue }
            keys[id, default: []].append(key.lowercased())
        }
        let managed = profile.appendingPathComponent("Extensions", isDirectory: true).resolvingSymlinksInPath()
        let approved = Set(approvedDirectories.map { $0.standardizedFileURL.resolvingSymlinksInPath().path })
        return settings.keys.sorted().prefix(512).compactMap { id in
            guard validID(id), let value = settings[id] as? [String: Any], enabled(value),
                  let path = value["path"] as? String, path.utf8.count <= 4096 else { return nil }
            let directory = (path.hasPrefix("/") ? URL(fileURLWithPath: path) : managed.appendingPathComponent(path))
                .standardizedFileURL.resolvingSymlinksInPath()
            let ownID = managed.appendingPathComponent(id, isDirectory: true).path + "/"
            guard directory.path.hasPrefix(ownID) || approved.contains(directory.path),
                  let manifest = json(directory.appendingPathComponent("manifest.json"), limit: 1024 * 1024),
                  let rawName = manifest["name"] as? String,
                  let version = manifest["version"] as? String else { return nil }
            let runtimeName = (value["manifest"] as? [String: Any])?["name"] as? String
            let name = localized(runtimeName ?? rawName, defaultLocale: manifest["default_locale"] as? String, directory: directory, languages: languages)
            guard !name.isEmpty, name.utf8.count <= 1024, version.utf8.count <= 128 else { return nil }
            let action = manifest["action"] as? [String: Any] ?? manifest["browser_action"] as? [String: Any]
            let worker = (manifest["background"] as? [String: Any])?["service_worker"] as? String
            let required = (manifest["permissions"] as? [String])?.contains("nativeMessaging") == true
            let optional = (manifest["optional_permissions"] as? [String])?.contains("nativeMessaging") == true
            return ChromiumExtensionDescriptor(id: id, name: name, version: version, directory: directory,
                iconURL: icon(action?["default_icon"] ?? manifest["icons"], directory: directory),
                hasAction: action != nil, serviceWorker: worker?.isEmpty == false,
                commandShiftKey: action != nil && keys[id]?.count == 1 ? keys[id]?.first : nil,
                nativeMessaging: required ? .required : (optional ? .optional : .none))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func validID(_ id: String) -> Bool {
        id.utf8.count == 32 && id.utf8.allSatisfy { (97...112).contains($0) }
    }

    private static func enabled(_ value: [String: Any]) -> Bool {
        if let state = value["state"] as? Int, state != 1 { return false }
        if let reasons = value["disable_reasons"] as? Int { return reasons == 0 }
        if let reasons = value["disable_reasons"] as? [Int] { return reasons.allSatisfy { $0 == 0 } }
        return true
    }

    private static func json(_ url: URL, limit: Int) -> [String: Any]? {
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize, size <= limit,
              let data = try? Data(contentsOf: url), data.count <= limit else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func localized(_ value: String, defaultLocale: String?, directory: URL, languages: [String] = Locale.preferredLanguages) -> String {
        guard value.hasPrefix("__MSG_"), value.hasSuffix("__") else { return value }
        let key = String(value.dropFirst(6).dropLast(2))
        let candidates = languages.flatMap { language -> [String] in
            let normalized = language.replacingOccurrences(of: "-", with: "_")
            return [normalized, String(normalized.split(separator: "_").first ?? "")]
        } + [defaultLocale ?? "en"]
        for locale in candidates where !locale.isEmpty && locale.utf8.count <= 40 && locale.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 95 }) {
            let file = directory.appendingPathComponent("_locales/\(locale)/messages.json")
            guard file.resolvingSymlinksInPath().path.hasPrefix(directory.path + "/"),
                  let messages = json(file, limit: 1024 * 1024),
                  let entry = messages.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })?.value as? [String: Any],
                  let text = entry["message"] as? String else { continue }
            return text
        }
        return value
    }

    private static func icon(_ value: Any?, directory: URL) -> URL? {
        let path: String?
        if let string = value as? String { path = string }
        else if let icons = value as? [String: String] {
            path = icons.compactMap { key, value -> (Int, String)? in
                guard let size = Int(key), size > 0, size <= 1024 else { return nil }
                return (abs(size - 32), value)
            }.sorted { $0.0 < $1.0 }.first?.1
        } else { path = nil }
        guard let path, !path.hasPrefix("/"), path.utf8.count <= 4096 else { return nil }
        let file = directory.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
        guard file.path.hasPrefix(directory.path + "/"), ["png", "jpg", "jpeg", "webp", "ico", "icns"].contains(file.pathExtension.lowercased()),
              let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size <= 1024 * 1024 else { return nil }
        return file
    }
}
