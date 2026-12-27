#if canImport(CefKit) && canImport(CefSwiftUI)

import AppKit
import CefKit
import CefSwiftUI
import Foundation

/// Keeps CefWebViewModel's normal state mirroring while forwarding the CEF
/// events that Kestrel needs for navigation errors and external URL handling.
@MainActor
final class CefBrowserDelegateProxy: CefBrowserDelegate {
    private weak var model: CefWebViewModel?
    private weak var store: BrowserStore?
    private weak var tabs: TabStore?

    init(model: CefWebViewModel, store: BrowserStore, tabs: TabStore) {
        self.model = model
        self.store = store
        self.tabs = tabs
    }

    func browser(_ browser: CefBrowser, didChangeTitle title: String) {
        model?.browser(browser, didChangeTitle: title)
    }

    func browser(_ browser: CefBrowser, didChangeURL url: URL?) {
        model?.browser(browser, didChangeURL: url)
    }

    func browser(_ browser: CefBrowser, didChangeLoading isLoading: Bool, canGoBack: Bool, canGoForward: Bool) {
        if isLoading {
            store?.invalidateDocument()
            tabs?.pageDidStartLoading(browser)
        }
        model?.browser(browser, didChangeLoading: isLoading, canGoBack: canGoBack, canGoForward: canGoForward)
        if !isLoading { tabs?.pageDidFinishLoading(browser) }
    }

    func browser(_ browser: CefBrowser, didChangeProgress progress: Double) {
        model?.browser(browser, didChangeProgress: progress)
    }

    func browser(_ browser: CefBrowser, didFailLoad code: Int, errorText: String, failedURL: String) {
        store?.reportLoadFailure(code: code, failedURL: failedURL)
    }

    func browser(_ browser: CefBrowser, didChangeFavicon urls: [URL]) {
        model?.browser(browser, didChangeFavicon: urls)
    }

    func browser(_ browser: CefBrowser, requestsPopupFor url: URL?) -> CefPopupDecision {
        model?.browser(browser, requestsPopupFor: url) ?? .block
    }

    func browser(_ browser: CefBrowser, decideWindowOpenFor request: CefWindowOpenRequest) -> CefWindowOpenAction {
        model?.browser(browser, decideWindowOpenFor: request) ?? .deny
    }

    func browser(_ browser: CefBrowser, decidePolicyForNavigation url: URL?, isRedirect: Bool, userGesture: Bool) -> CefNavigationDecision {
        guard let url else { return .cancel }
        let scheme = url.scheme?.lowercased() ?? ""
        if ["http", "https"].contains(scheme) { return url.host == nil ? .cancel : .allow }
        if URLNormalisation.chromiumInternalURL(from: url.absoluteString) != nil { return .allow }
        if URLNormalisation.chromiumExtensionURL(from: url.absoluteString) != nil { return .allow }
        if let scheme = TabStore.externalLinkScheme(url, userGesture: userGesture, isRedirect: isRedirect) {
            confirmExternalLink(url, scheme: scheme, browser: browser)
        }
        return .cancel
    }

    private func confirmExternalLink(_ url: URL, scheme: String, browser: CefBrowser) {
        guard let source = browser.url, let origin = SiteTools.origin(for: source),
              let store, tabs?.selectedBrowser === store, !BrowserWindowFocus.privateWindowActive,
              let window = browser.nativeView?.window, window.isVisible, window.attachedSheet == nil else { return }
        let document = store.documentID

        // Leave Chromium's navigation callback before presenting a native sheet.
        DispatchQueue.main.async { [weak self, weak window, weak browser, weak store] in
            guard let self, let window, window.isVisible, window.attachedSheet == nil,
                  let browser, browser.nativeView?.window === window,
                  let store, self.tabs?.selectedBrowser === store, store.documentID == document,
                  !BrowserWindowFocus.privateWindowActive else { return }
            let alert = NSAlert()
            alert.messageText = "Open link in another app?"
            alert.informativeText = "\(origin) wants to send a \(scheme) link to an app on this Mac."
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: "Open Link").keyEquivalent = ""
            alert.beginSheetModal(for: window) { [weak self, weak window, weak browser, weak store] response in
                guard response == .alertSecondButtonReturn, !BrowserWindowFocus.privateWindowActive,
                      let window, window.isVisible, browser?.nativeView?.window === window,
                      let store, let tabs = self?.tabs, tabs.selectedBrowser === store,
                      store.documentID == document else { return }
                tabs.openExternalNavigation(url, userGesture: true, isRedirect: false)
            }
        }
    }

    func browserDidClose(_ browser: CefBrowser) {
        model?.kestrelDetach(matching: browser)
        model?.browserDidClose(browser)
    }

    func browser(_ browser: CefBrowser, runBeforeUnloadDialog message: String, isReload: Bool,
                 callback: CefJSDialogCallback) -> Bool {
        tabs?.revealBrowser(browser)
        return false // CefSwift presents the asynchronous native sheet.
    }

    func browser(_ browser: CefBrowser, didReceiveConsoleMessage message: String, level: CefLogSeverity, source: String, line: Int) {
        model?.browser(browser, didReceiveConsoleMessage: message, level: level, source: source, line: line)
    }

    func browser(_ browser: CefBrowser, decidePolicyForDownload download: CefDownload, suggestedName: String) -> CefDownloadDecision {
        guard let model else { return .deny }
        let decision = model.browser(browser, decidePolicyForDownload: download, suggestedName: suggestedName)
        guard case .allow(nil) = decision else { return decision }
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first,
              let file = DownloadDestinations.shared.reserve(suggestedName.isEmpty ? "download" : suggestedName,
                                                             in: folder, owner: browser, id: download.id)
        else { return .deny }
        return .allow(destination: file)
    }

    func browser(_ browser: CefBrowser, downloadDidProgress download: CefDownload) {
        if download.isComplete || download.isCanceled {
            DownloadDestinations.shared.release(owner: browser, id: download.id)
        }
        model?.browser(browser, downloadDidProgress: download)
    }

    func browser(_ browser: CefBrowser, configureContextMenu menu: CefMenuModel, params: CefContextMenuParams) {
        model?.browser(browser, configureContextMenu: menu, params: params)
    }

    func browser(_ browser: CefBrowser, contextMenuCommand commandID: Int, params: CefContextMenuParams) -> Bool {
        model?.browser(browser, contextMenuCommand: commandID, params: params) ?? false
    }

    func browser(_ browser: CefBrowser, requestsPermission request: CefPermissionRequest,
                 completion: @escaping @MainActor (CefPermissionDecision) -> Void) -> Bool {
        guard let url = URL(string: request.origin), let origin = SiteTools.origin(for: url) else {
            completion(.deny)
            return true
        }
        var labels: [String] = []
        if request.kinds.contains(.camera) { labels.append("camera") }
        if request.kinds.contains(.microphone) { labels.append("microphone") }
        if request.kinds.contains(.geolocation) { labels.append("location") }
        if request.kinds.contains(.notifications) { labels.append("notifications") }
        if request.kinds.contains(.clipboard) { labels.append("clipboard") }
        if request.kinds.contains(.midi) { labels.append("MIDI") }
        if request.kinds.contains(.pointerLock) { labels.append("pointer lock") }
        if request.kinds.contains(.storageAccess) { labels.append("storage access") }
        if request.kinds.contains(.sensors) { labels.append("device sensors") }
        if request.kinds.contains(.windowManagement) { labels.append("window management") }
        if request.kinds.contains(.downloads) { labels.append("multiple downloads") }
        if request.kinds.contains(.other) { labels.append("another browser capability") }
        guard !labels.isEmpty else { completion(.deny); return true }

        let alert = NSAlert()
        alert.messageText = "Allow \(origin) to use \(labels.joined(separator: ", "))?"
        alert.informativeText = "Only allow access if you expected this request. macOS may also ask for device access."
        alert.alertStyle = .informational
        let deny = alert.addButton(withTitle: "Don’t Allow")
        deny.keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Allow").keyEquivalent = ""
        guard let store, let tabs, tabs.selectedBrowser === store,
              let window = browser.nativeView?.window, window.isVisible,
              window.attachedSheet == nil else { completion(.dismiss); return true }
        let document = store.documentID
        alert.beginSheetModal(for: window) { [weak self, weak window, weak store, weak browser] response in
            // A sheet can survive navigation, a tab transfer or a change of selection.
            guard response == .alertSecondButtonReturn,
                  let store, let window, window.isVisible, browser?.nativeView?.window === window,
                  self?.tabs?.selectedBrowser === store, store.documentID == document else {
                completion(.deny)
                return
            }
            completion(.allow)
        }
        return true
    }

    func browser(_ browser: CefBrowser, renderProcessDidTerminate reason: CefTerminationReason, errorCode: Int) {
        model?.browser(browser, renderProcessDidTerminate: reason, errorCode: errorCode)
        store?.reportRendererTermination()
    }
}

#endif
