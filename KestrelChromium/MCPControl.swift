import CryptoKit
import SwiftUI

/// A grant belongs to one client URL and one document in Personal. No URLs,
/// browser context or client-supplied names are stored in the activity history.
@MainActor
final class MCPControl: ObservableObject {
    struct Page: Equatable {
        let context: BrowserActionContext
        let document: UUID
    }
    struct Grant {
        let client: MCPClientSetup
        let page: Page
    }

    @Published private(set) var grant: Grant?
    @Published private(set) var paused = false
    private(set) var generation = UUID()
    var current: (() -> Page?)?
    var cancel: () -> Void = {}

    static func path(_ client: MCPClientSetup, secret: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(client.rawValue.utf8), using: key)
        return "/mcp/" + mac.map { String(format: "%02x", $0) }.joined() + "/mcp"
    }

    var valid: Bool {
        guard let grant else { return false }
        return !paused && grant.page == current?()
    }

    func authorise(_ client: MCPClientSetup, page: Page) {
        guard current?() == page else { return }
        takeOver()
        grant = Grant(client: client, page: page)
    }

    func togglePause() {
        guard let grant, !paused || current?() == grant.page else { return }
        generation = UUID()
        paused.toggle()
        if paused { cancel() }
    }

    // Invalidate synchronously. A quick switch away and back must never
    // resurrect the old grant or a pending approval from that generation.
    func revokeOnSelectionChange() {
        guard grant != nil else { return }
        takeOver()
    }

    func takeOver() {
        generation = UUID()
        grant = nil
        paused = false
        cancel()
    }
}

struct MCPControlView: View {
    @ObservedObject var control: MCPControl
    let client: MCPClientSetup

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let page = control.current?()
            VStack(alignment: .leading, spacing: 8) {
                if let grant = control.grant {
                    HStack {
                        Text(grant.client.rawValue + (control.paused ? " · Paused" : control.valid ? " · Active" : " · Page changed"))
                        Spacer()
                        Button(control.paused ? "Resume" : "Pause") { control.togglePause() }
                            .disabled(grant.page != page)
                        Button("Take over") { control.takeOver() }
                    }
                }
                if let page, let host = URL(string: page.context.pageURL)?.host {
                    Text("Personal · " + host).lineLimit(1).truncationMode(.middle)
                    Button("Allow \(client.rawValue) on this tab") { control.authorise(client, page: page) }
                        .disabled(control.grant?.client == client && control.valid)
                } else {
                    Text("Select a loaded HTTP or HTTPS page in Personal to grant access.")
                }
                Text("Only the selected client URL can use this page. A new grant replaces the previous one. Changing tabs or browser windows, reloading or navigating requires a new grant. Changes still need approval.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct MCPRailControl: View {
    @EnvironmentObject var control: MCPControl
    let compact: Bool
    var body: some View {
        if let grant = control.grant {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let state = control.paused ? "Paused" : control.valid ? "Active" : "Page changed"
                Menu {
                    Text(grant.client.rawValue + " · " + state)
                    Button(control.paused ? "Resume" : "Pause") { control.togglePause() }
                        .disabled(control.current?() != grant.page)
                    Button("Take over") { control.takeOver() }
                } label: {
                    HStack {
                        Image(systemName: control.valid ? "person.badge.key.fill" : "pause.circle")
                        if !compact { Text(grant.client.rawValue + " · " + state).lineLimit(1) }
                    }
                }.menuStyle(.borderlessButton).padding(.horizontal, 10)
                .accessibilityLabel(grant.client.rawValue + " · " + state)
            }
        }
    }
}
