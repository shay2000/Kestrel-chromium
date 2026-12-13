import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Only labels and opaque identifiers are shared across processes.
struct BrowserProfile: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    static let key = "kestrel.profiles.v1"
    static let flag = "--kestrel-profile="
    static let activeID: UUID? = {
        let args = CommandLine.arguments.filter { $0 == "--kestrel-profile" || $0.hasPrefix(flag) }
        if args.isEmpty { return nil }
        guard args.count == 1, let id = UUID(uuidString: String(args[0].dropFirst(flag.count))) else {
            fatalError("Invalid profile identifier")
        }
        return id
    }()
    static var suffix: String { activeID.map { ".profile." + $0.uuidString } ?? "" }
    // Foundation otherwise shares on-disk cookies, URL credentials and caches
    // across processes with the same bundle ID.
    static let network: URLSession = activeID == nil ? .shared : URLSession(configuration: .ephemeral)
    static var defaults: UserDefaults {
        guard let activeID else { return .standard }
        return preferences(activeID)
    }
    static func preferences(_ id: UUID) -> UserDefaults {
        UserDefaults(suiteName: (Bundle.main.bundleIdentifier ?? "Kestrel") + ".profile." + id.uuidString)!
    }
    static func directory(_ id: UUID? = activeID) -> String {
        id.map { "Profiles/" + $0.uuidString + "/" } ?? ""
    }
    static func chromiumRoot(_ support: URL, id: UUID? = activeID) -> URL {
        support.appendingPathComponent(Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName)
            .appendingPathComponent(directory(id) + "CefSwift", isDirectory: true)
    }
    static var profiles: [Self] {
        guard let data = UserDefaults.standard.data(forKey: key), data.count <= 65536,
              let items = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return items
    }
    static var label: String {
        guard let activeID else { return "Personal" }
        return profiles.first { $0.id == activeID }?.name ?? "Separate profile"
    }
}

#if canImport(CefSwiftUI)
import SwiftUI
import AppKit

@MainActor
private enum ProfileInstances {
    static var running: [UUID: NSRunningApplication] = [:]
    static var opening: Set<UUID> = []
}

struct ProfileMenu: View {
    @ObservedObject var tabs: TabStore
    var body: some View {
        Menu("Profiles") {
            Text("Current: " + BrowserProfile.label)
            if BrowserProfile.activeID == nil {
                ForEach(tabs.profiles) { profile in
                    Button(profile.name) { tabs.openProfile(profile) }
                }
                Divider()
                Button("New Profile…") { tabs.creatingProfile = true }
                    .disabled(tabs.profiles.count >= 12)
            } else {
                Text("Manage profiles in Personal")
            }
        }
    }
}

extension TabStore {
    func createProfile(_ name: String) {
        let label = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(36))
        guard BrowserProfile.activeID == nil, !label.isEmpty else { return }
        var items = BrowserProfile.profiles
        guard items.count < 12, !(items.map(\.name) + ["Personal"]).contains(where: {
            $0.localizedCaseInsensitiveCompare(label) == .orderedSame
        }) else {
            let alert = NSAlert()
            alert.messageText = "Choose a unique profile name. You can add up to 12 profiles."
            alert.runModal()
            return
        }
        let item = BrowserProfile(id: UUID(), name: label)
        items.append(item)
        guard let data = try? JSONEncoder().encode(items), data.count <= 65536 else { return }
        UserDefaults.standard.set(data, forKey: BrowserProfile.key)
        profiles = items
        openProfile(item)
    }

    func openProfile(_ item: BrowserProfile) {
        guard BrowserProfile.activeID == nil else { return }
        if let instance = ProfileInstances.running[item.id], !instance.isTerminated {
            instance.activate(options: [.activateAllWindows])
            return
        }
        guard ProfileInstances.opening.insert(item.id).inserted else { return }
        Task { @MainActor in
            defer { ProfileInstances.opening.remove(item.id) }
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = true
            config.arguments = [BrowserProfile.flag + item.id.uuidString]
            do {
                ProfileInstances.running[item.id] = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config)
            } catch { NSAlert(error: error).runModal() }
        }
    }
}
#endif
