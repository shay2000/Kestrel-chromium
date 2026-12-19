import Foundation

enum SiteTools {
    static func origin(for url: URL) -> String? {
        guard var origin = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = origin.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = origin.host, !host.isEmpty, origin.user == nil, origin.password == nil else { return nil }
        origin.scheme = scheme
        origin.path = ""
        origin.query = nil
        origin.fragment = nil
        if (scheme == "https" && origin.port == 443) || (scheme == "http" && origin.port == 80) {
            origin.port = nil
        }
        return origin.url?.absoluteString
    }

    static func settingsURL(for url: URL) -> URL? {
        guard let address = origin(for: url) else { return nil }
        var components = URLComponents(string: "chrome://settings/content/siteDetails")
        components?.queryItems = [URLQueryItem(name: "site", value: address)]
        return components?.url
    }

    // CEF exposes a logarithmic level, not a percentage.
    static let percentages = [25, 33, 50, 67, 75, 80, 90, 100, 110, 125, 150, 175, 200, 250, 300, 400, 500]
    static func nextZoom(from level: Double, larger: Bool) -> Double {
        let percent = (100 * pow(1.2, level)).rounded()
        let next = larger ? percentages.first { Double($0) > percent } ?? 500
                          : percentages.last { Double($0) < percent } ?? 25
        return log(Double(next) / 100) / log(1.2)
    }
}

#if canImport(CefSwiftUI)
import SwiftUI
import AppKit

struct DefaultBrowserControl: View {
    @State private var isDefault = false
    @State private var requesting = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Default browser").font(KestrelTypography.chromeLabel)
                Spacer()
                if isDefault { Label("Kestrel", systemImage: "checkmark.circle") }
                else {
                    Button("Make Default…") {
                        requesting = true
                        message = nil
                        Task { @MainActor in
                            defer { requesting = false; check() }
                            do {
                                for scheme in ["http", "https"] where !handles(scheme) {
                                    try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL,
                                        toOpenURLsWithScheme: scheme)
                                }
                            } catch {
                                message = "To change your default browser, open System Settings → Desktop & Dock."
                            }
                        }
                    }.disabled(requesting)
                }
            }
            Text(message ?? "Open web links from other apps in Kestrel. Email links still use your mail app.")
                .font(KestrelTypography.chromeDetail).foregroundStyle(ChromeInk.supporting)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in check() }
    }

    private func handles(_ scheme: String) -> Bool {
        guard let url = URL(string: scheme + "://example.org/"),
              let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return false }
        return Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }
    private func check() { isDefault = handles("http") && handles("https") }
}
#endif
