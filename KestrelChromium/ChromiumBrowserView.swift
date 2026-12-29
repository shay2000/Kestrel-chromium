#if canImport(SwiftUI) && canImport(CefSwiftUI)

import AppKit
import CefKit
import CefSwiftUI
import SwiftUI

@MainActor
enum BrowserScrollbars {
    static func apply(to view: NSView) {
        if let scroll = view as? NSScrollView {
            scroll.hasVerticalScroller = false
            scroll.hasHorizontalScroller = false
            scroll.verticalScroller?.isHidden = true
            scroll.horizontalScroller?.isHidden = true
        }
        view.subviews.forEach(apply)
    }
}

/// Page overlays depend on more than the title/address mirrored by TabStore.
/// Observe the actual page so loading, failure and handoff changes redraw them.
@MainActor
struct ObservedBrowserPage<Content: View>: View {
    @ObservedObject var browser: BrowserStore
    let content: (BrowserStore) -> Content

    init(browser: BrowserStore, @ViewBuilder content: @escaping (BrowserStore) -> Content) {
        self.browser = browser
        self.content = content
    }

    var body: some View { content(browser) }
}

/// Hosts a persistent Chrome-runtime browser in Kestrel's page region. The CEF
/// browser itself is owned by TabStore, so removing this SwiftUI host while
/// changing tabs only hides the page; it does not destroy it.
@MainActor
struct BrowserView: View {
    let browserID: UUID
    let browserGeneration: Int
    let makeChromeBrowser: @MainActor () -> CefChromeBrowser?
    let pageOverlay: AnyView
    var preparedBrowser: CefChromeBrowser? = nil
    var header: AnyView? = nil
    var headerHeight: CGFloat = 0
    var showsWindowControls = false
    var isSelectedPane: Bool? = nil
    var isOverlayVisible = true
    var interactiveOverlayHeight: CGFloat = 0
    var overlayCoversPage = false
    var overlayLabel = "Floating New Tab Search"
    var onFocus: (() -> Void)? = nil
    var isHidden = false
    var isVisible = true
    private struct Host {
        let id: UUID
        let generation: Int
        let browser: CefChromeBrowser
    }
    @State private var deferredHost: Host?
    @State private var lifecycleEpoch = 0

    // A selection usually materialises the page before SwiftUI needs it.
    // Present that window on the first pass. Only the task may create CEF
    // windows, including when restoring a session or retrying after quit.
    private var mountedBrowser: CefChromeBrowser? {
        if let preparedBrowser, preparedBrowser.isWindowAlive { return preparedBrowser }
        guard let host = deferredHost, host.id == browserID,
              host.generation == browserGeneration, host.browser.isWindowAlive else { return nil }
        return host.browser
    }

    var body: some View {
        Group {
            if !isHidden, let chromeBrowser = mountedBrowser {
                PersistentChromeHost(browser: chromeBrowser, pageOverlay: pageOverlay,
                                     header: header, headerHeight: headerHeight,
                                     showsWindowControls: showsWindowControls, isSelectedPane: isSelectedPane,
                                     isOverlayVisible: isOverlayVisible,
                                     isVisible: isVisible,
                                     interactiveOverlayHeight: interactiveOverlayHeight,
                                     overlayCoversPage: overlayCoversPage, overlayLabel: overlayLabel,
                                     onFocus: onFocus)
                    .id(ObjectIdentifier(chromeBrowser))
            } else {
                Color.clear
            }
        }
        .task(id: "\(browserID.uuidString):\(browserGeneration):\(isHidden):\(lifecycleEpoch)") {
            // Existing tabs may be revealed for an unload choice during quit;
            // TabStore's factory admits no new native browser in that state.
            guard !isHidden, !Task.isCancelled else { return }
            if preparedBrowser?.isWindowAlive == true {
                if deferredHost != nil { deferredHost = nil }
                return
            }
            guard mountedBrowser == nil else { return }
            let browser = makeChromeBrowser()
            guard !Task.isCancelled else { return }
            deferredHost = browser.map { Host(id: browserID, generation: browserGeneration, browser: $0) }
        }
        .onReceive(NotificationCenter.default.publisher(for: CefRuntime.terminationCancelled)) { _ in
            lifecycleEpoch &+= 1
        }
        .contentShape(Rectangle())
    }
}

private struct PersistentChromeHost: NSViewRepresentable {
    let browser: CefChromeBrowser
    let pageOverlay: AnyView
    let header: AnyView?
    let headerHeight: CGFloat
    let showsWindowControls: Bool
    let isSelectedPane: Bool?
    let isOverlayVisible: Bool
    let isVisible: Bool
    let interactiveOverlayHeight: CGFloat
    let overlayCoversPage: Bool
    let overlayLabel: String
    let onFocus: (() -> Void)?

    func makeNSView(context: Context) -> PersistentChromeHostView {
        let view = PersistentChromeHostView()
        configure(view)
        return view
    }

    func updateNSView(_ nsView: PersistentChromeHostView, context: Context) {
        configure(nsView)
        nsView.updateOverlay(contentChanged: true)
    }

    // Apply the entire SwiftUI snapshot before touching either hosting view.
    private func configure(_ nsView: PersistentChromeHostView) {
        nsView.browser = browser
        nsView.pageOverlay = pageOverlay
        nsView.header = header
        nsView.headerHeight = headerHeight
        nsView.showsWindowControls = showsWindowControls
        nsView.isSelectedPane = isSelectedPane
        nsView.isOverlayVisible = isOverlayVisible
        nsView.isVisible = isVisible
        nsView.interactiveOverlayHeight = interactiveOverlayHeight
        nsView.overlayCoversPage = overlayCoversPage
        nsView.overlayLabel = overlayLabel
        nsView.onFocus = onFocus
    }

    static func dismantleNSView(_ nsView: PersistentChromeHostView, coordinator: ()) {
        nsView.parkBrowser()
    }
}

@MainActor
private final class PersistentChromeHostView: NSView {
    // A tab's CEF window survives SwiftUI's single-page/split transitions.
    // Claim it when a host is created/rebound, never during layout: outgoing
    // animated hosts must not hide or strip the incoming host's page.
    private static let hosts = NSMapTable<CefChromeBrowser, PersistentChromeHostView>(keyOptions: .weakMemory, valueOptions: .weakMemory)
    var browser: CefChromeBrowser? {
        willSet { if browser !== newValue { parkBrowser() } }
        didSet {
            if let browser, browser !== oldValue {
                let previous = Self.hosts.object(forKey: browser)
                Self.hosts.setObject(self, forKey: browser)
                previous?.parkBrowser()
                insetHeight = nil
                rebindWindowObservers()
            }
        }
    }
    var isVisible = true
    var pageOverlay: AnyView?
    var isOverlayVisible = true
    var interactiveOverlayHeight: CGFloat = 0
    var overlayCoversPage = false
    var overlayLabel = "Floating New Tab Search"
    var onFocus: (() -> Void)?
    var header: AnyView?
    var headerHeight: CGFloat = 0
    var showsWindowControls = false
    var isSelectedPane: Bool?

    private var windowObservers: [NSObjectProtocol] = []
    private var nativeOverlay: ClickThroughHostingView?
    private var nativeHeader: HeaderHostingView?
    private weak var headerAccessibilityWindow: NSWindow?
    private weak var configuredWindow: NSWindow?
    private var insetHeight: CGFloat?
    private let attachment = ChromiumWindowAttachment()
    private var loggedWindowGeometry = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebindWindowObservers()
        updateOverlay()
    }

    override func layout() {
        super.layout()
        // The child is already attached during a slide. Leave focus, window
        // style, accessibility and overlay registration alone on width ticks.
        if let window, let browser, Self.hosts.object(forKey: browser) === self,
           let page = browser.nsWindow, page === configuredWindow, page.parent === window,
           isVisible, page.isVisible, window.isVisible, !window.isMiniaturized,
           !isHiddenOrHasHiddenAncestor, bounds.width > 1, bounds.height > 1,
           !headerNeedsUpdate, insetHeight == headerHeight,
           !isOverlayVisible, nativeOverlay == nil,
           let root = browser.rootView, let nativeHeader,
           nativeHeader.superview === root, root.subviews.last === nativeHeader,
           headerViewportHeight == root.bounds.height,
           page.appearance === window.effectiveAppearance {
            let target = cardFrame(in: window)
            if page.frame.height == target.height {
                resizePage(page, to: target)
                return
            }
        }
        updateOverlay()
    }

    private static let auditMotion = CommandLine.arguments.contains("--kestrel-motion-audit")

    private func resizePage(_ page: NSWindow, to target: CGRect) {
        guard page.frame != target else { return }
        guard Self.auditMotion else {
            page.setFrame(target, display: false)
            return
        }
        let start = ProcessInfo.processInfo.systemUptime
        page.setFrame(target, display: false)
        let duration = (ProcessInfo.processInfo.systemUptime - start) * 1000
        let line = "KESTREL_PANEL resize_ms=\(duration)\n"
        try? FileHandle.standardError.write(contentsOf: Data(line.utf8))
    }

    private func cardFrame(in window: NSWindow) -> CGRect {
        var card = window.convertToScreen(convert(bounds, to: nil))
        card.size.height += headerHeight
        return BrowserPageGeometry.coveringFrame(card, scale: window.backingScaleFactor)
    }

    override func viewDidHide() {
        super.viewDidHide()
        updateOverlay()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        updateOverlay()
    }

    func updateOverlay(contentChanged: Bool = false) {
        if contentChanged { headerNeedsUpdate = true }
        guard let browser, Self.hosts.object(forKey: browser) === self else { return }
        guard let overlay = browser.nsWindow else { return }
        let visible = isVisible && window != nil && !isHiddenOrHasHiddenAncestor
            && (window?.isVisible ?? false) && !(window?.isMiniaturized ?? true)
            && bounds.width > 1 && bounds.height > 1

        if visible, let window {
            let attaching = overlay.parent !== window
            if attaching {
                overlay.parent?.removeChildWindow(overlay)
                window.addChildWindow(overlay, ordered: .above)
            }
            attachment.onFocus = onFocus
            attachment.attach(owner: window, page: overlay)
            attachment.headerHeight = headerHeight
            attachment.isNativeControlPoint = { [weak self] point in
                guard let self else { return false }
                return (self.nativeHeader?.containsNativeControl(pointInWindow: point) ?? false)
                    || (self.overlayCoversPage && self.nativeOverlay?.containsInteractivePoint(inWindow: point) == true)
            }
            // The native CEF window contains the toolbar and page together.
            // Its system corner clip now surrounds the complete card rather
            // than cutting a second curve below the toolbar.
            if insetHeight != headerHeight {
                browser.setContentInsets(top: Double(headerHeight))
                insetHeight = headerHeight
            }
            if attaching || configuredWindow !== overlay {
                configuredWindow = overlay
                overlay.titlebarAppearsTransparent = true
                overlay.titleVisibility = .hidden
                if !overlay.styleMask.contains(.fullSizeContentView) { overlay.styleMask.insert(.fullSizeContentView) }
                overlay.isExcludedFromWindowsMenu = true
                if !overlay.collectionBehavior.contains(.fullScreenAuxiliary) { overlay.collectionBehavior.insert(.fullScreenAuxiliary) }
                overlay.isMovable = false
                overlay.hasShadow = false
                overlay.isOpaque = false
                overlay.backgroundColor = .windowBackgroundColor.withAlphaComponent(0.001)
            }
            if overlay.appearance !== window.effectiveAppearance { overlay.appearance = window.effectiveAppearance }
            let target = cardFrame(in: window)
            resizePage(overlay, to: target)
            if let root = browser.rootView {
                CefBrowserRegistry.setPageLayout(for: browser.browser, root: root, headerHeight: headerHeight)
                updateNativeOverlay()
                // Width-only layouts already resize the header through its
                // autoresizing mask. Keep its live SwiftUI menu and field editor.
                if headerNeedsUpdate || nativeHeader?.superview !== root ||
                    nativeHeader !== root.subviews.last || headerViewportHeight != root.bounds.height {
                    updateNativeHeader(root: root, owner: window)
                }
                for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    overlay.standardWindowButton(type)?.isHidden = true
                }
                if !loggedWindowGeometry {
                    loggedWindowGeometry = true
                    let diagnostic = "KESTREL_LIFECYCLE windowGeometry browser=\(browser.browser.id) window=\(overlay.windowNumber) owner=\(window.windowNumber) integratedHeader=\(headerHeight) root=\(type(of: root)) card=\(NSStringFromRect(root.bounds))"
                    try? FileHandle.standardError.write(contentsOf: Data((diagnostic + "\n").utf8))
                }
            }
            if attaching || !overlay.isVisible,
               ChromiumWindowAttachment.shouldOrderPageFront(owner: window, page: overlay, keyWindow: NSApp.keyWindow) {
                overlay.orderFront(nil)
            }
        } else {
            attachment.detach()
            overlay.parent?.removeChildWindow(overlay)
            overlay.orderOut(nil)
        }
    }

    /// Detaches the child window but leaves its CEF browser and page running.
    func parkBrowser() {
        let ownsPage = browser.map { Self.hosts.object(forKey: $0) === self } ?? false
        attachment.detach(restoringDocumentFocus: ownsPage)
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers = []
        // The persistent CEF root outlives this SwiftUI host. Remove this
        // host's overlay so old spinners/banners cannot remain on the page.
        nativeOverlay?.removeFromSuperview()
        nativeOverlay = nil
        detachNativeHeader(updatingPage: ownsPage)
        guard ownsPage, let browser else { return }
        Self.hosts.removeObject(forKey: browser)
        guard let overlay = browser.nsWindow else { return }
        overlay.parent?.removeChildWindow(overlay)
        overlay.orderOut(nil)
    }

    private func updateNativeOverlay() {
        guard let browser, Self.hosts.object(forKey: browser) === self else { return }
        guard isOverlayVisible, let pageOverlay, let root = browser.rootView else {
            nativeOverlay?.removeFromSuperview()
            nativeOverlay = nil
            return
        }
        let host: ClickThroughHostingView
        if let nativeOverlay {
            host = nativeOverlay
            host.rootView = pageOverlay
        } else {
            host = ClickThroughHostingView(rootView: pageOverlay)
            host.sizingOptions = []
        }
        let page = BrowserPageGeometry.contentRect(in: root.bounds, headerHeight: headerHeight, isFlipped: root.isFlipped)
        host.frame = page
        let interactionWidth = min(624, root.bounds.width)
        let interactionHeight = min(max(0, interactiveOverlayHeight), page.height)
        let interactionY = root.isFlipped
            ? page.minY
            : page.maxY - interactionHeight
        host.interactiveRegion = overlayCoversPage ? page : CGRect(
            x: root.bounds.midX - interactionWidth / 2,
            y: interactionY,
            width: interactionWidth,
            height: interactionHeight
        )
        host.setAccessibilityElement(overlayCoversPage)
        if overlayCoversPage {
            host.setAccessibilityRole(.group)
            host.setAccessibilityLabel(overlayLabel)
            host.setAccessibilityParent(root.window)
        } else {
            host.setAccessibilityParent(nil)
        }
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        if host.superview !== root {
            host.removeFromSuperview()
            root.addSubview(host, positioned: .above, relativeTo: nil)
        }
        nativeOverlay = host
        ChromiumNativeOverlays.update(root: root, header: nativeHeader, pageOverlay: host)
    }

    private var headerNeedsUpdate = true
    private var headerViewportHeight: CGFloat?

    private func updateNativeHeader(root: NSView, owner: NSWindow) {
        headerNeedsUpdate = false
        headerViewportHeight = root.bounds.height
        guard let header, headerHeight > 0 else {
            detachNativeHeader()
            return
        }
        let host = nativeHeader ?? HeaderHostingView(rootView: AnyView(EmptyView()))
        // CEF sizes the card and the header follows its frame. Asking SwiftUI
        // for minimum, maximum and ideal sizes on every resize is redundant.
        if nativeHeader == nil { host.sizingOptions = [] }
        // CEF already reserves this strip. Disable the hosting view's own
        // titlebar inset so drawing, native hit testing and AX use one origin.
        host.safeAreaRegions = []
        host.headerHeight = headerHeight
        let radius = BrowserChromeLayout.pageWindowRadius
        host.rootView = AnyView(ZStack {
            VStack(spacing: 0) {
                header.frame(height: headerHeight)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Browser toolbar")
                Spacer(minLength: 0).allowsHitTesting(false)
            }
            if let isSelectedPane {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isSelectedPane ? 0.25 : 0.06), lineWidth: isSelectedPane ? 1 : 0.5)
                    .allowsHitTesting(false)
            }
            if showsWindowControls && !owner.styleMask.contains(.fullScreen) {
                NativeDocumentWindowControls().frame(width: 84, height: headerHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .environment(\.browserViewportHeight, max(1, root.bounds.height - headerHeight))
        .environment(\.controlActiveState, BrowserWindowFocus.isActive(owner) ? .active : .inactive)
        .environment(\.colorScheme, owner.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light)
        .onPreferenceChange(BrowserHeaderHitRegions.self) { [weak host, weak self] regions in
            host?.dropdownRegions = regions
            if let browser = self?.browser {
                CefBrowserRegistry.setChromeOverlayVisible(!regions.isEmpty, for: browser.browser)
            }
        })
        host.frame = root.bounds
        host.autoresizingMask = [.width, .height]
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.layer?.isOpaque = false
        if host.superview !== root {
            host.removeFromSuperview()
            root.addSubview(host, positioned: .above, relativeTo: nil)
        } else if root.subviews.last !== host {
            root.addSubview(host, positioned: .above, relativeTo: nil)
        }
        nativeHeader = host
        ChromiumNativeOverlays.update(root: root, header: host, pageOverlay: nativeOverlay)
        // BridgedContentView exposes Chromium's AX tree instead of ordinary
        // AppKit subviews. Preserve that tree and add our native toolbar at
        // the window level so VoiceOver and normal AX clients can reach it.
        if let page = root.window, headerAccessibilityWindow !== page {
            headerAccessibilityWindow = page
            host.setAccessibilityElement(true)
            host.setAccessibilityRole(.group)
            host.setAccessibilityLabel("Kestrel browser controls")
            host.setAccessibilityParent(page)
            for delay in [0.15, 0.5, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak page, weak host] in
                    guard let self, let page, let host, host.window === page, self.nativeHeader === host else { return }
                    ChromiumWindowAccessibility.update(window: page, header: host,
                                                        pageOverlay: self.overlayCoversPage ? self.nativeOverlay : nil)
                }
            }
        }
        if let page = root.window {
            ChromiumWindowAccessibility.update(window: page, header: host,
                                                pageOverlay: overlayCoversPage ? nativeOverlay : nil)
        }
    }

    private func detachNativeHeader(updatingPage: Bool = true) {
        if updatingPage, let browser { CefBrowserRegistry.setChromeOverlayVisible(false, for: browser.browser) }
        if updatingPage, let window = headerAccessibilityWindow { ChromiumWindowAccessibility.update(window: window, header: nil) }
        headerAccessibilityWindow = nil
        nativeHeader?.setAccessibilityParent(nil)
        nativeHeader?.removeFromSuperview()
        nativeHeader = nil
    }

    private final class HeaderHostingView: NSHostingView<AnyView> {
        var headerHeight: CGFloat = 0
        var dropdownRegions: [CGRect] = []
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let superview else { return nil }
            let local = convert(point, from: superview)
            guard containsNativeControl(localPoint: local) else { return nil }
            return super.hitTest(point)
        }
        func containsNativeControl(pointInWindow: NSPoint) -> Bool {
            containsNativeControl(localPoint: convert(pointInWindow, from: nil))
        }
        private func containsNativeControl(localPoint local: NSPoint) -> Bool {
            let top = CGPoint(x: local.x - bounds.minX,
                y: isFlipped ? local.y - bounds.minY : bounds.maxY - local.y)
            return top.y >= 0 && (top.y <= headerHeight || dropdownRegions.contains(where: { $0.contains(top) }))
        }
    }

    /// The SwiftUI overlay lives above CEF's view. Its decorative contents
    /// should not intercept page clicks or text selection; only the small
    /// centered banner area remains interactive when a banner is visible.
    private final class ClickThroughHostingView: NSHostingView<AnyView> {
        var interactiveRegion = CGRect.zero

        func containsInteractivePoint(inWindow point: NSPoint) -> Bool {
            guard let superview else { return false }
            return interactiveRegion.contains(superview.convert(point, from: nil))
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard interactiveRegion.contains(point) else { return nil }
            return super.hitTest(point)
        }
    }

    private func rebindWindowObservers() {
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers = []
        guard let window else { return }
        let names: [Notification.Name] = [
            NSWindow.didResizeNotification, NSWindow.didMoveNotification,
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
            NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ]
        for name in names {
            windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateOverlay() }
            })
        }
    }
}

#endif
