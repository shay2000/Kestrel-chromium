#if canImport(SwiftUI) && canImport(CefSwiftUI)
import AppKit
import SwiftUI

struct ExtensionActionIcon: View {
    let item: ChromiumExtensionDescriptor
    var body: some View {
        Group {
            if let url = item.iconURL, let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else { Image(systemName: "puzzlepiece.extension") }
        }.frame(width: 16, height: 16).accessibilityHidden(true)
    }
}

struct ExtensionToolbarBackground: Shape {
    let centres: [CGPoint]
    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        for point in centres {
            let tile = CGRect(x: rect.maxX - point.x - 12, y: rect.minY + point.y - 12,
                              width: 24, height: 24)
            if rect.contains(tile) { path.addRoundedRect(in: tile, cornerSize: CGSize(width: 5, height: 5)) }
        }
        return path
    }
}

struct PinnedToolbarExtensionActions: View {
    @ObservedObject var tabs: TabStore
    @ObservedObject private var catalogue = ChromiumInstalledExtensions.shared
    let tabID: UUID
    let layout: ExtensionToolbarLayout
    var body: some View {
        HStack(spacing: layout.spacing) {
            ForEach(layout.actions, id: \.id) { action in
                if let item = catalogue.actions.first(where: { $0.id == action.id }) {
                    shortcut(item, badge: action.badgeText(on: tabID))
                }
            }
        }
    }

    private func shortcut(_ item: ChromiumExtensionDescriptor, badge: String?) -> some View {
        Button { tabs.showExtensionAction(item.id, for: tabID) } label: {
            Group {
                if layout.centres.isEmpty { ExtensionActionIcon(item: item) }
                else { Color.clear }
            }.frame(width: 26, height: 30).contentShape(Rectangle())
                .overlay(alignment: .bottomTrailing) {
                    if layout.centres.isEmpty, let badge {
                        Text(badge).font(.system(size: 9, weight: .bold))
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(.white).padding(.horizontal, 3)
                            .background(Color(red: 0.70, green: 0.12, blue: 0.19), in: Capsule())
                            .allowsHitTesting(false)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityValue(badge ?? "")
        .help("Open \(item.name)")
        .accessibilityLabel("Open \(item.name) toolbar extension")
        .background(ExtensionControlAnchor(name: "Open \(item.name) toolbar extension").allowsHitTesting(false))
        .disabled(!tabs.canShowExtensionActions(for: tabID))
    }
}

struct SidebarExtensionActions: View {
    @ObservedObject var tabs: TabStore
    @ObservedObject var settings: AppSettings
    @ObservedObject private var catalogue = ChromiumInstalledExtensions.shared
    let isCompact: Bool
    private var chosen: [ChromiumExtensionDescriptor] {
        catalogue.actions.filter { settings.extensions.showsSidebarAction($0.id) }
    }
    private var visible: [ChromiumExtensionDescriptor] {
        // Keep Chats reachable even in the narrow rail, including overflow.
        isCompact && chosen.count > 1 ? [] : Array(chosen.prefix(1))
    }
    var body: some View {
        HStack(spacing: 3) {
            ForEach(visible) { item in
                Button { tabs.showExtensionAction(item.id, anchorLabel: "Open \(item.name) extension") } label: {
                    ExtensionActionIcon(item: item).frame(width: 26, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(item.name)")
                .accessibilityLabel("Open \(item.name) extension")
                .background(ExtensionControlAnchor(name: "Open \(item.name) extension").allowsHitTesting(false))
                .disabled(!tabs.canShowExtensionActions(for: tabs.selectedID))
            }
            if chosen.count > visible.count {
                Menu {
                    ForEach(chosen.dropFirst(visible.count)) { item in
                        Button(item.name) { tabs.showExtensionAction(item.id, anchorLabel: "More extensions") }
                            .disabled(!tabs.canShowExtensionActions(for: tabs.selectedID))
                    }
                    Divider()
                    Button("All Extensions") { tabs.showExtensionMenu(for: tabs.selectedID, anchorLabel: "More extensions") }
                        .disabled(!tabs.canShowExtensionActions(for: tabs.selectedID))
                    Button("Manage Extensions…") { tabs.openChromiumExtensions() }
                } label: {
                    Image(systemName: visible.isEmpty ? "puzzlepiece.extension" : "ellipsis")
                        .frame(width: 24, height: 30)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("Show more extensions").accessibilityLabel("More extensions")
                .background(ExtensionControlAnchor(name: "More extensions").allowsHitTesting(false))
            }
        }
    }
}

struct ExtensionCompatibilityDetails: View {
    @ObservedObject private var catalogue = ChromiumInstalledExtensions.shared

    var body: some View {
        DisclosureGroup("Background workers and desktop apps") {
            Text("These are declarations in installed extensions. A worker can sleep between events. Native messaging also requires a compatible companion app on this Mac.").font(KestrelTypography.chromeDetail).foregroundStyle(ChromeInk.supporting)
            if catalogue.readFailed {
                Text("The extension list is temporarily unavailable.").foregroundStyle(ChromeInk.warning)
            } else if catalogue.installed.isEmpty {
                Text("No enabled extensions found.").font(KestrelTypography.chromeDetail).foregroundStyle(ChromeInk.supporting)
            }
            ForEach(catalogue.installed) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name + " · " + item.version).font(KestrelTypography.chromeLabel)
                    Text(item.id).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Text((item.serviceWorker ? "Background worker" : "No background worker") +
                         " · Native messaging " + item.nativeMessaging.rawValue)
                        .font(KestrelTypography.chromeDetail).foregroundStyle(ChromeInk.supporting)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
            }
        }
    }
}

struct ExtensionPlacementSettings: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject private var catalogue = ChromiumInstalledExtensions.shared
    var body: some View {
        SettingsToggle("Show pinned extensions in the toolbar", isOn: $settings.extensions.toolbarActionsVisible)
        Text("On a webpage, choose Extensions → Show Extensions in the menu bar to pin or unpin toolbar shortcuts. Select sidebar shortcuts separately below.")
            .font(KestrelTypography.chromeDetail).foregroundStyle(.secondary)
        SettingsToggle("Show extensions beside Chats", isOn: $settings.extensions.sidebarActionsVisible)
            .help("Keep extension shortcuts beside the AI chat control in the sidebar")
        if settings.extensions.sidebarActionsVisible {
            if catalogue.actions.isEmpty {
                Text(catalogue.readFailed ? "The installed extension list is temporarily unavailable." : "Installed extension actions will appear here.")
                    .font(KestrelTypography.chromeDetail).foregroundStyle(.secondary)
            } else {
                ForEach(catalogue.actions) { item in
                    Toggle(isOn: Binding(
                        get: { settings.extensions.showsSidebarAction(item.id) },
                        set: { settings.extensions.setSidebarAction(item.id, visible: $0) }
                    )) {
                        HStack(spacing: 8) { ExtensionActionIcon(item: item); Text(item.name) }
                    }.toggleStyle(.checkbox).font(KestrelTypography.chromeDetail)
                }
            }
        }
    }
}
#endif
