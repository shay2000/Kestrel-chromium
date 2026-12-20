#if canImport(CefKit) && canImport(AppKit)

import AppKit
import Combine
import CryptoKit
import CefKit
import Foundation

struct InstalledChromiumExtension: Identifiable, Equatable {
    let path: String
    let displayName: String
    let version: String?
    let disabled: Bool
    var id: String { path }
}

/// Reviews and stages approved WebExtensions for CEF's Chrome runtime.
@MainActor
final class BrowserExtensionHost: ObservableObject {
    static let shared = BrowserExtensionHost()
    static let approvedPathsKey = "kestrel.chromium.approved-extension-paths.v1"

    static let disabledKey = "kestrel.extensions.disabled.v1"
    static let unavailableKey = "kestrel.extensions.unavailable.v1"
    private static let namesKey = "kestrel.extensions.approvedNames.v1"
    private static let retiredKey = "kestrel.extensions.superseded.v1"
    private static let signedKey = "kestrel.extensions.signed.v1"

    static func enabledPaths(defaults: UserDefaults = BrowserProfile.defaults) -> [String] {
        let disabled = Set(defaults.stringArray(forKey: disabledKey) ?? [])
        return approvedExtensionPaths(defaults: defaults).filter { !disabled.contains($0) }
    }

    func toggle(_ item: InstalledChromiumExtension) {
        let defaults = BrowserProfile.defaults
        var disabled = Set(defaults.stringArray(forKey: Self.disabledKey) ?? [])
        if item.disabled { disabled.remove(item.path) } else { disabled.insert(item.path) }
        defaults.set(Array(disabled), forKey: Self.disabledKey)
        refreshInstalled()
    }

    private static func previous(_ id: String?) -> String? {
        guard let id, let path = BrowserProfile.defaults.dictionary(forKey: signedKey)?[id] as? String,
              approvedExtensionPaths().contains(path) else { return nil }
        return path
    }

    static func changes(previous data: Data, current: Data) throws -> [String] {
        let old = try JSONDecoder().decode(ChromiumExtensionManifest.self, from: data)
        let next = try JSONDecoder().decode(ChromiumExtensionManifest.self, from: current)
        let before = Set(old.permissions + old.hostPermissions + old.contentScriptMatches)
        let after = Set(next.permissions + next.hostPermissions + next.contentScriptMatches)
        var notes = ["Replaces version " + (old.version ?? "unknown") + " on restart."]
        for change in after.subtracting(before).sorted() { notes.append("Added: " + change) }
        for change in before.subtracting(after).sorted() { notes.append("Removed: " + change) }
        for change in next.optionalAccess.subtracting(old.optionalAccess).sorted() {
            notes.append("New optional access: " + change)
        }
        for change in old.optionalAccess.subtracting(next.optionalAccess).sorted() {
            notes.append("Removed optional access: " + change)
        }
        return notes
    }

    private struct Staged {
        let replaces: String?
        let snapshotURL: URL
        let fingerprint: Data
        let preview: ExtensionInstallPreview
    }
    private var staged: [UUID: Staged] = [:]
    @Published private(set) var unavailable: [String] = []
    @Published private(set) var installed: [InstalledChromiumExtension] = []
    private init() {
        Self.removeAbandonedStaging()
        refreshInstalled()
    }

    static func approvedExtensionPaths(defaults: UserDefaults = BrowserProfile.defaults) -> [String] {
        let paths = defaults.stringArray(forKey: approvedPathsKey) ?? []
        guard !paths.isEmpty else { return [] }
        let prior = Set(defaults.stringArray(forKey: unavailableKey) ?? [])
        var missing = prior
        var seen = Set<String>()
        var existing = [String]()
        for path in paths where seen.insert(path).inserted {
            guard !prior.contains(path), path.hasPrefix("/"), !path.contains(","),
                  let directory = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  directory.isDirectory == true, directory.isSymbolicLink == false,
                  let file = try? URL(fileURLWithPath: path).appendingPathComponent("manifest.json")
                    .resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  file.isRegularFile == true, file.isSymbolicLink == false,
                  let size = file.fileSize, (1...1_000_000).contains(size) else {
                missing.insert(path)
                continue
            }
            existing.append(path)
        }
        // Record loss before revoking the path. A returned folder has not been
        // reviewed and must never re-enter Chromium's launch arguments.
        if missing != prior { defaults.set(missing.sorted(), forKey: unavailableKey) }
        if paths != existing { defaults.set(existing, forKey: approvedPathsKey) }
        return existing
    }

    static func forgetRegistration(_ path: String, defaults: UserDefaults) {
        for key in [approvedPathsKey, disabledKey, unavailableKey] {
            if let values = defaults.stringArray(forKey: key), values.contains(path) {
                defaults.set(values.filter { $0 != path }, forKey: key)
            }
        }
        if var names = defaults.dictionary(forKey: namesKey) as? [String: String] {
            names.removeValue(forKey: path)
            defaults.set(names, forKey: namesKey)
        }
        if let signed = defaults.dictionary(forKey: signedKey) as? [String: String] {
            defaults.set(signed.filter { $0.value != path }, forKey: signedKey)
        }
    }

    func unavailableName(_ path: String) -> String {
        let name = BrowserProfile.defaults.dictionary(forKey: Self.namesKey)?[path] as? String
        return name ?? "Extension " + String(URL(fileURLWithPath: path).lastPathComponent.prefix(8))
    }

    func forgetUnavailable(_ path: String) {
        guard unavailable.contains(path) else { return }
        Self.forgetRegistration(path, defaults: BrowserProfile.defaults)
        refreshInstalled()
    }

    static func commandLineSwitches(defaults: UserDefaults = BrowserProfile.defaults) -> [String: String?] {
        var paths = enabledPaths(defaults: defaults)
        paths += BundledBlocker.directories.map(\.path)
        return paths.isEmpty ? [:] : ["load-extension": paths.joined(separator: ",")]
    }

    func refreshInstalled() {
        installed = Self.approvedExtensionPaths().compactMap { path in
            let manifestURL = URL(fileURLWithPath: path).appendingPathComponent("manifest.json")
            let manifest = (try? Data(contentsOf: manifestURL)).flatMap {
                try? JSONDecoder().decode(ChromiumExtensionManifest.self, from: $0)
            }
            return InstalledChromiumExtension(path: path, displayName: manifest?.displayName(in: manifestURL.deletingLastPathComponent()) ?? "Unreadable extension",
                version: manifest?.version, disabled: (BrowserProfile.defaults.stringArray(forKey: Self.disabledKey) ?? []).contains(path))
        }
        unavailable = BrowserProfile.defaults.stringArray(forKey: Self.unavailableKey) ?? []
    }

    // Chromium may still read files from the previous version until restart.
    // Only remember the exact managed directory replaced by a signed update.
    private static func managedFolderNumber(_ folder: URL, root: URL) -> String? {
        guard UUID(uuidString: folder.lastPathComponent) != nil,
              folder.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
              (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == false,
              let attributes = try? FileManager.default.attributesOfItem(atPath: folder.path),
              attributes[.type] as? FileAttributeType == .typeDirectory,
              let number = attributes[.systemFileNumber] as? NSNumber else { return nil }
        return number.stringValue
    }

    static func removeSupersededOnLaunch() {
        let defaults = BrowserProfile.defaults
        guard let retired = defaults.dictionary(forKey: retiredKey) as? [String: String],
              !retired.isEmpty, let root = try? extensionRoot() else { return }
        let protected = Set((defaults.stringArray(forKey: approvedPathsKey) ?? [])
            + (defaults.stringArray(forKey: unavailableKey) ?? []))
        var retry = [String: String]()
        for (name, number) in retired {
            guard let id = UUID(uuidString: name), id.uuidString == name else { continue }
            let folder = root.appendingPathComponent(name, isDirectory: true)
            guard !protected.contains(folder.path),
                  managedFolderNumber(folder, root: root) == number else { continue }
            do { try FileManager.default.removeItem(at: folder) }
            catch { retry[name] = number }
        }
        if retry.isEmpty { defaults.removeObject(forKey: retiredKey) }
        else { defaults.set(retry, forKey: retiredKey) }
    }

    func removeInstalled(path: String) throws {
        let root = try Self.extensionRoot().standardizedFileURL.path + "/"
        let url = URL(fileURLWithPath: path).standardizedFileURL
        guard url.path.hasPrefix(root), UUID(uuidString: url.lastPathComponent) != nil else {
            throw BrowserExtensionHostError.invalidPackage("Kestrel cannot remove an extension outside its managed extension folder.")
        }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        Self.forgetRegistration(path, defaults: BrowserProfile.defaults)
        refreshInstalled()
    }

    func stage(url: URL) async -> ExtensionInstallResolution {
        var isDirectory: ObjCBool = false
        if let sourceValues = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
           sourceValues.isSymbolicLink == true {
            return .rejected(reason: "Choose the extension folder or package itself, not a symbolic link.")
        }
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .rejected(reason: "That file or folder could not be found.")
        }
        let kind = ExtensionPackageClassifier.kind(for: url, isDirectory: isDirectory.boolValue)
        guard ExtensionPackageDecision.forKind(kind).isLoadable else {
            return .rejected(reason: ExtensionSupport.unsupportedFormatRejectionReason)
        }
        var snapshotURL: URL?
        do {
            let snapshotID = UUID()
            let snapshot = try Self.stagingRoot().appendingPathComponent(snapshotID.uuidString, isDirectory: true)
            snapshotURL = snapshot
            try FileManager.default.createDirectory(at: snapshot, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            var signedExtensionID: String?
            if kind == .directory {
                try Self.copyDirectory(url, to: snapshot)
            } else {
                signedExtensionID = try Self.extractArchive(url, kind: kind, to: snapshot)
            }
            let data = try Self.readManifest(from: snapshot)
            guard data.count <= 1_000_000 else {
                throw BrowserExtensionHostError.invalidPackage("The extension manifest is too large to review.")
            }
            let manifest = try JSONDecoder().decode(ChromiumExtensionManifest.self, from: data)
            guard manifest.manifestVersion == 3 else {
                throw BrowserExtensionHostError.invalidPackage("This Chromium build accepts Manifest V3 extensions. Manifest V2 is no longer supported by current Chromium releases.")
            }
            let fingerprint = try Self.directoryFingerprint(at: snapshot)
            let old = Self.previous(signedExtensionID)
            let displayName = manifest.displayName(in: snapshot)
            var changes = try old.map { path in
                try Self.changes(previous: Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("manifest.json")), current: data)
            } ?? []
            // Names are useful for warnings only. Replacement requires the verified ID.
            if old == nil, installed.contains(where: {
                $0.displayName.caseInsensitiveCompare(displayName) == .orderedSame
            }) {
                changes.append("An installed extension has the same name. This package has no matching verified ID and will install separately. Check the publisher before approving.")
            }
            let preview = ExtensionInstallPreview(
                id: snapshotID,
                displayName: displayName,
                version: manifest.version,
                packageKind: kind,
                requested: PendingExtensionPermissions(
                    permissions: Set(manifest.permissions).sorted(),
                    hostPatterns: Set(manifest.hostPermissions + manifest.contentScriptMatches).sorted()
                ),
                warnings: changes + (signedExtensionID == nil
                    ? ["This unpacked or ZIP extension has no verified package signature."]
                    : ["The CRX3 signature and extension ID were verified. This does not verify Chrome Web Store provenance."])
                    + (manifest.optionalAccess.isEmpty ? []
                       : ["The extension may request additional access later: " + manifest.optionalAccess.sorted().joined(separator: ", ")]),
                signedExtensionID: signedExtensionID
            )
            staged[preview.id] = Staged(replaces: old, snapshotURL: snapshot, fingerprint: fingerprint, preview: preview)
            return .pendingApproval(preview)
        } catch {
            if let snapshotURL { try? FileManager.default.removeItem(at: snapshotURL) }
            return .rejected(reason: Self.safeMessage(for: error))
        }
    }

    @discardableResult
    func approve(id: UUID, granting permissions: Set<String>, hostPatterns: Set<String>) throws -> ExtensionInstallPreview {
        guard let item = staged[id] else { throw BrowserExtensionHostError.notStaged }
        guard Set(item.preview.requested.permissions).isSubset(of: permissions),
              Set(item.preview.requested.hostPatterns).isSubset(of: hostPatterns) else {
            throw BrowserExtensionHostError.incompletePermissionReview
        }
        let root = try Self.extensionRoot()
        let destination = root.appendingPathComponent(id.uuidString, isDirectory: true)
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            throw BrowserExtensionHostError.destinationExists
        }
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try Self.copyDirectory(item.snapshotURL, to: destination)
            guard try Self.directoryFingerprint(at: destination) == item.fingerprint else {
                staged[id] = nil
                try? FileManager.default.removeItem(at: item.snapshotURL)
                throw BrowserExtensionHostError.installFailed("The extension changed after review. Stage it again before approving it.")
            }
            guard item.replaces == Self.previous(item.preview.signedExtensionID) else {
                throw BrowserExtensionHostError.installFailed("An approved version changed. Review the package again.")
            }
            let paths = Self.approvedExtensionPaths().filter { $0 != item.replaces } + [destination.path]
            if let identity = item.preview.signedExtensionID {
                let defaults = BrowserProfile.defaults
                var signed = defaults.dictionary(forKey: Self.signedKey) as? [String: String] ?? [:]
                signed[identity] = destination.path
                defaults.set(signed, forKey: Self.signedKey)
                var disabled = Set(defaults.stringArray(forKey: Self.disabledKey) ?? [])
                if let old = item.replaces, disabled.remove(old) != nil {
                    disabled.insert(destination.path)
                    defaults.set(Array(disabled), forKey: Self.disabledKey)
                }
            }
            let defaults = BrowserProfile.defaults
            var names = defaults.dictionary(forKey: Self.namesKey) as? [String: String] ?? [:]
            if let old = item.replaces { names.removeValue(forKey: old) }
            names[destination.path] = String(item.preview.displayName.prefix(128))
            defaults.set(names, forKey: Self.namesKey)
            defaults.set(Array(Set(paths)).sorted(), forKey: Self.approvedPathsKey)
            if let previous = item.replaces {
                let folder = URL(fileURLWithPath: previous, isDirectory: true)
                if let number = Self.managedFolderNumber(folder, root: root) {
                    var retired = defaults.dictionary(forKey: Self.retiredKey) as? [String: String] ?? [:]
                    retired[folder.lastPathComponent] = number
                    defaults.set(retired, forKey: Self.retiredKey)
                }
            }
            staged[id] = nil
            try? FileManager.default.removeItem(at: item.snapshotURL)
            refreshInstalled()
            return item.preview
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw BrowserExtensionHostError.installFailed(Self.safeMessage(for: error))
        }
    }

    func discard(id: UUID) {
        guard let item = staged.removeValue(forKey: id) else { return }
        try? FileManager.default.removeItem(at: item.snapshotURL)
    }

    private static let maximumArchiveBytes = 50 * 1_048_576
    private static let maximumInstalledBytes = 100 * 1_048_576
    private static let maximumFiles = 10_000

    private static func extensionRoot() throws -> URL {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw BrowserExtensionHostError.installFailed("The application-support folder is unavailable.")
        }
        let root = support.appendingPathComponent("Kestrel/" + BrowserProfile.directory() + "ChromiumExtensions", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return root
    }

    private static func stagingRoot() throws -> URL {
        let root = try extensionRoot().appendingPathComponent(".staging", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        return root
    }

    private static func removeAbandonedStaging() {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let root = support.appendingPathComponent("Kestrel/" + BrowserProfile.directory() + "ChromiumExtensions/.staging", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
    }

    private static func directoryFingerprint(at root: URL) throws -> Data {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        ) else {
            throw BrowserExtensionHostError.installFailed("The staged extension could not be checked.")
        }
        var files: [String: String] = [:]
        var count = 0
        var total = 0
        let rootPath = root.standardizedFileURL.path
        while let file = enumerator.nextObject() as? URL {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isSymbolicLink != true else {
                throw BrowserExtensionHostError.invalidPackage("Extensions containing symbolic links cannot be imported.")
            }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else { continue }
            count += 1
            total += values.fileSize ?? 0
            guard count <= maximumFiles, total <= maximumInstalledBytes else {
                throw BrowserExtensionHostError.invalidPackage("The extension contains too many or too-large files.")
            }
            let relative = String(file.standardizedFileURL.path.dropFirst(rootPath.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let parts = safeComponents(relative), !parts.isEmpty else {
                throw BrowserExtensionHostError.invalidPackage("The extension contains an unsafe file path.")
            }
            let data = try Data(contentsOf: file, options: [.mappedIfSafe])
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            files[parts.joined(separator: "/")] = digest
        }
        let encoded = try JSONSerialization.data(withJSONObject: files, options: [.sortedKeys])
        return Data(SHA256.hash(data: encoded))
    }

    private static func readManifest(from directory: URL) throws -> Data {
        let manifest = directory.appendingPathComponent("manifest.json")
        try requireRegularFile(manifest)
        return try Data(contentsOf: manifest, options: [.mappedIfSafe])
    }

    private static func requireRegularFile(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw BrowserExtensionHostError.invalidPackage("The manifest must be a regular file, not a symbolic link.")
        }
    }

    static func isFinderMetadata(_ rawPath: String) -> Bool {
        let path = rawPath.replacingOccurrences(of: "\\", with: "/")
        guard let parts = safeComponents(path) else { return false }
        return parts.first == "__MACOSX" || parts.last == ".DS_Store"
    }

    private static func archiveRoot(for rawPath: String) -> String? {
        let path = rawPath.replacingOccurrences(of: "\\", with: "/")
        guard safeComponents(path) != nil else { return nil }
        guard let range = path.range(of: "/manifest.json", options: .backwards) else {
            return path == "manifest.json" ? "" : nil
        }
        return String(path[..<range.lowerBound]) + "/"
    }

    private static func copyDirectory(_ source: URL, to destination: URL) throws {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory), isDirectory.boolValue,
              let enumerator = FileManager.default.enumerator(
                at: source,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
              ) else {
            throw BrowserExtensionHostError.invalidPackage("Choose an unpacked extension folder.")
        }
        var count = 0
        var total = 0
        while let file = enumerator.nextObject() as? URL {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isSymbolicLink != true else {
                throw BrowserExtensionHostError.invalidPackage("Extensions containing symbolic links cannot be imported.")
            }
            if values.isDirectory == true || values.isRegularFile != true { continue }
            count += 1
            total += values.fileSize ?? 0
            guard count <= maximumFiles, total <= maximumInstalledBytes else {
                throw BrowserExtensionHostError.invalidPackage("The extension contains too many or too-large files.")
            }
            let relative = String(file.path.dropFirst(source.path.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let parts = safeComponents(relative), !parts.isEmpty else {
                throw BrowserExtensionHostError.invalidPackage("The extension contains an unsafe file path.")
            }
            let target = parts.reduce(destination) { $0.appendingPathComponent($1) }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contentsOf: file, options: [.mappedIfSafe]).write(to: target, options: .atomic)
        }
        try requireRegularFile(destination.appendingPathComponent("manifest.json"))
    }

    private static func extractArchive(_ source: URL, kind: ExtensionPackageKind, to destination: URL) throws -> String? {
        try requireArchiveSize(source)
        // Take a snapshot before verification; later writes to the selected
        // file must not change the archive that was authenticated.
        let rawData = try Data(contentsOf: source)
        let signedPackage: CRXPackage?
        if kind == .chromiumCRX {
            signedPackage = try CRXPackage(data: rawData)
        } else {
            signedPackage = nil
            guard rawData.starts(with: [0x50, 0x4b, 0x03, 0x04]) else {
                throw BrowserExtensionHostError.invalidPackage("Choose a ZIP archive, or a signed package with the .crx extension.")
            }
        }
        let data = signedPackage?.archive ?? rawData
        guard data.count <= maximumArchiveBytes else {
            throw BrowserExtensionHostError.invalidPackage("The ZIP archive is larger than 50 MB.")
        }
        let archive = ZipArchive(data: data)
        // Finder adds a sibling __MACOSX tree to wrapped ZIPs. Never strip
        // entries from a signed payload or ignore unsafe metadata paths.
        let entries = archive.entries().filter { entry in
            signedPackage != nil || !isFinderMetadata(entry.name)
        }
        let manifests = entries.filter { URL(fileURLWithPath: $0.name).lastPathComponent == "manifest.json" }
        guard !entries.isEmpty, manifests.count == 1, let manifest = manifests.first,
              manifest.uncompressedSize <= 1_000_000, let root = archiveRoot(for: manifest.name) else {
            throw BrowserExtensionHostError.invalidPackage("The archive must contain exactly one manifest.json file at its root.")
        }
        if signedPackage != nil, !root.isEmpty {
            throw BrowserExtensionHostError.invalidPackage("A signed CRX3 archive must have manifest.json at its root.")
        }
        var names = Set<String>()
        var total = 0
        var count = 0
        for entry in entries {
            let path = entry.name.replacingOccurrences(of: "\\", with: "/")
            let relativePath = path.hasPrefix(root) ? String(path.dropFirst(root.count)) : nil
            if relativePath?.isEmpty == true, path.hasSuffix("/") { continue }
            guard let relativePath, let parts = safeComponents(relativePath) else {
                throw BrowserExtensionHostError.invalidPackage("The ZIP archive contains an unsafe file path.")
            }
            if parts.isEmpty { continue }
            if path.hasSuffix("/") {
                let dir = parts.reduce(destination) { $0.appendingPathComponent($1, isDirectory: true) }
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                continue
            }
            guard (entry.externalAttributes >> 16) & 0xF000 != 0xA000 else {
                throw BrowserExtensionHostError.invalidPackage("Extensions containing symbolic links cannot be imported.")
            }
            let relative = parts.joined(separator: "/")
            guard names.insert(relative).inserted else {
                throw BrowserExtensionHostError.invalidPackage("The ZIP archive contains duplicate file paths.")
            }
            count += 1
            total += entry.uncompressedSize
            guard count <= maximumFiles, total <= maximumInstalledBytes else {
                throw BrowserExtensionHostError.invalidPackage("The extension contains too many or too-large files.")
            }
            let target = parts.reduce(destination) { $0.appendingPathComponent($1) }
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try archive.contents(of: entry).write(to: target, options: .atomic)
        }
        let manifestURL = destination.appendingPathComponent("manifest.json")
        try requireRegularFile(manifestURL)
        if let signedPackage {
            let manifest = try readManifest(from: destination)
            guard manifest.count <= 1_000_000 else {
                throw BrowserExtensionHostError.invalidPackage("The extension manifest is too large to review.")
            }
            try signedPackage.manifestPreservingIdentity(manifest).write(to: manifestURL, options: .atomic)
        }
        return signedPackage?.extensionID
    }

    private static func safeComponents(_ path: String) -> [String]? {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains(":"),
              !path.unicodeScalars.contains(where: { $0.value == 0 }) else { return nil }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ $0 != "." && $0 != ".." }) else { return nil }
        return parts
    }

    private static func requireArchiveSize(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let size = (attributes[.size] as? NSNumber)?.intValue,
              size >= 0, size <= maximumArchiveBytes else {
            throw BrowserExtensionHostError.invalidPackage("The extension package is larger than 50 MB or its size could not be checked.")
        }
    }

    private static func safeMessage(for error: Error) -> String {
        if let error = error as? BrowserExtensionHostError { return error.localizedDescription }
        if let error = error as? CRXPackage.ValidationError { return error.localizedDescription }
        return "The extension package could not be read or copied."
    }
}

private struct ChromiumExtensionManifest: Decodable {
    struct ContentScript: Decodable { let matches: [String] }
    let manifestVersion: Int
    let name: String
    let version: String?
    let permissions: [String]
    let defaultLocale: String?
    let optionalAccess: Set<String>

    func displayName(in directory: URL) -> String {
        let text = ChromiumExtensionCatalog.localized(name, defaultLocale: defaultLocale, directory: directory)
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
    }

    let hostPermissions: [String]
    let contentScriptMatches: [String]

    private enum CodingKeys: String, CodingKey {
        case manifestVersion = "manifest_version", name, version, permissions
        case defaultLocale = "default_locale"
        case optionalHosts = "optional_host_permissions"
        case optionalPermissions = "optional_permissions"
        case hostPermissions = "host_permissions"
        case contentScripts = "content_scripts"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        manifestVersion = try c.decode(Int.self, forKey: .manifestVersion)
        name = try c.decode(String.self, forKey: .name)
        version = try c.decodeIfPresent(String.self, forKey: .version)
        permissions = try c.decodeIfPresent([String].self, forKey: .permissions) ?? []
        defaultLocale = try c.decodeIfPresent(String.self, forKey: .defaultLocale)
        let optional = try c.decodeIfPresent([String].self, forKey: .optionalPermissions) ?? []
        let sites = try c.decodeIfPresent([String].self, forKey: .optionalHosts) ?? []
        optionalAccess = Set(optional + sites)
        hostPermissions = try c.decodeIfPresent([String].self, forKey: .hostPermissions) ?? []
        contentScriptMatches = try c.decodeIfPresent([ContentScript].self, forKey: .contentScripts)?.flatMap(\.matches) ?? []
    }
}

enum BrowserExtensionHostError: LocalizedError {
    case notStaged
    case incompletePermissionReview
    case destinationExists
    case invalidPackage(String)
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .notStaged: return "That extension is no longer staged for approval."
        case .incompletePermissionReview:
            return "Select every required extension permission and site pattern before approving the import. Chromium does not let Kestrel silently remove permissions from a manifest."
        case .destinationExists: return "An extension with this review ID already exists. Stage the package again."
        case .invalidPackage(let message), .installFailed(let message): return message
        }
    }
}

#endif
