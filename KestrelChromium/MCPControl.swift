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
    /// When enabled by the app, any connected loopback client is granted the
    /// current Personal page without a per-page approval step. This is a
    /// process setting, not a persisted preference; Pause, Take over and
    /// turning it off still stop access immediately.
    @Published var autoApprove = false {
        didSet {
            guard oldValue != autoApprove else { return }
            generation = UUID()
            grant = nil
            paused = false
            cancel()
        }
    }
    private(set) var generation = UUID()
    var current: (() -> Page?)?
    var cancel: () -> Void = {}

    static func path(_ client: MCPClientSetup, secret: String) -> String {
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(client.rawValue.utf8), using: key)
        return "/mcp/" + mac.map { String(format: "%02x", $0) }.joined() + "/mcp"
    }

    var valid: Bool {
        guard let page = current?(), !paused else { return false }
        return autoApprove || grant?.page == page
    }

    /// One place for the document and client checks used by the MCP endpoint.
    func permits(_ client: MCPClientSetup?) -> Bool {
        guard let page = current?() else { return false }
        return permits(client, on: page)
    }

    func permits(_ client: MCPClientSetup?, on page: Page) -> Bool {
        guard let client, !paused, current?() == page else { return false }
        return autoApprove || (grant?.client == client && grant?.page == page)
    }

    /// Automatic page access can survive a reload. A queued action cannot.
    func approvalCheck(for page: Page) -> () -> Bool {
        let issued = generation
        return { [weak self] in
            guard let self, self.generation == issued, self.valid else { return false }
            return self.current?() == page
        }
    }

    func authorise(_ client: MCPClientSetup, page: Page) {
        guard current?() == page else { return }
        takeOver()
        grant = Grant(client: client, page: page)
    }

    func togglePause() {
        guard autoApprove || grant != nil else { return }
        guard !paused || autoApprove || current?() == grant?.page else { return }
        generation = UUID()
        paused.toggle()
        if paused { cancel() }
    }

    // Invalidate synchronously. A quick switch away and back must never
    // resurrect the old grant or a pending approval from that generation.
    // Blanket auto-approval survives tab changes, but each change still
    // invalidates in-flight work from the previous page.
    func revokeOnSelectionChange() {
        guard grant != nil || autoApprove else { return }
        generation = UUID()
        grant = nil
        if !autoApprove { paused = false }
        cancel()
    }

    // Unlike an ordinary tab change, crossing into private browsing ends
    // automatic access too. Multiple window observers may see the same event.
    func revokeForPrivateWindow() {
        guard grant != nil || autoApprove else { return }
        takeOver()
    }

    func takeOver() {
        if autoApprove {
            autoApprove = false
            return
        }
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
                if control.autoApprove {
                    HStack {
                        Text("All connected clients" + (control.paused ? " · Paused" : control.valid ? " · Active" : " · No page"))
                        Spacer()
                        Button(control.paused ? "Resume" : "Pause") { control.togglePause() }
                        Button("Take over") { control.takeOver() }
                    }
                } else if let grant = control.grant {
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
                } else {
                    Text("Select a loaded HTTP or HTTPS page in Personal to grant access.")
                }
                HStack {
                    if let page, !control.autoApprove {
                        Button("Allow \(client.rawValue) on this tab") { control.authorise(client, page: page) }
                            .disabled(control.grant?.client == client && control.valid)
                    }
                    Button(control.autoApprove ? "Stop auto-approving all pages" : "Auto-approve all pages") {
                        control.autoApprove.toggle()
                    }
                    .help(control.autoApprove
                          ? "Return to approving each page individually"
                          : "Let any connected client use the current Personal page and the pages you switch to without asking for each page.")
                }
                Text(control.autoApprove
                     ? "All connected client URLs can use the current Personal page, and the page you switch to, until you pause, take over or enter private browsing. Browser actions still need your approval."
                     : "Only the selected client URL can use this page. A new grant replaces the previous one. Changing tabs or browser windows, reloading or navigating requires a new grant. Browser actions still need your approval.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct MCPRailControl: View {
    @EnvironmentObject var control: MCPControl
    let compact: Bool
    var body: some View {
        if control.autoApprove {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let state = control.paused ? "Paused" : control.valid ? "Active" : "No page"
                Menu {
                    Text("All clients · " + state)
                    Button(control.paused ? "Resume" : "Pause") { control.togglePause() }
                    Button("Take over") { control.takeOver() }
                } label: {
                    HStack {
                        Image(systemName: control.valid ? "person.badge.key.fill" : "pause.circle")
                        if !compact { Text("All clients · " + state).lineLimit(1) }
                    }
                }.menuStyle(.borderlessButton).padding(.horizontal, 10)
                .accessibilityLabel("All clients · " + state)
            }
        } else if let grant = control.grant {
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
