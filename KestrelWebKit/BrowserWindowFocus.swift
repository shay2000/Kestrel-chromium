#if canImport(AppKit)
import AppKit

/// A browser document and its hosted page share keyboard ownership. Actual
/// settings windows, sheets and other applications retain their own focus.
@MainActor
enum BrowserWindowFocus {
    private static let browserWindows = NSHashTable<NSWindow>.weakObjects()

    private static let privateWindows = NSHashTable<NSWindow>.weakObjects()

    static func registerPrivate(_ window: NSWindow) {
        window.isRestorable = false
        privateWindows.add(window)
        #if canImport(CefSwiftUI)
        MacDiagnostics.shared.cancelForPrivacy()
        #endif
    }

    static var hasPrivateWindow: Bool {
        privateWindows.allObjects.contains { $0.isVisible || $0.isMiniaturized }
    }

    static var privateWindowActive: Bool {
        guard let app = NSApp, let window = app.keyWindow ?? app.mainWindow else { return false }
        return privateWindows.contains(window.sheetParent ?? window.parent ?? window)
    }

    static func register(_ window: NSWindow) { browserWindows.add(window) }

    static var keyboardOwner: NSWindow? {
        guard let app = NSApp, app.isActive, app.modalWindow == nil, let key = app.keyWindow,
              key.attachedSheet == nil, key.sheetParent == nil, !(key is NSPanel),
              let owner = browserWindows.contains(key) ? key : key.parent,
              browserWindows.contains(owner), owner.isVisible, !owner.isMiniaturized,
              owner.attachedSheet == nil else { return nil }
        // Only the document or its direct page owns browser commands. A
        // nested DevTools/menu/utility window keeps its own Close command.
        return owner
    }

    static func isActive(_ owner: NSWindow) -> Bool {
        guard let app = NSApp, app.isActive else { return false }
        if owner.isMainWindow || owner.isKeyWindow { return true }
        var candidate = app.keyWindow
        while let window = candidate {
            if window === owner { return true }
            candidate = window.parent ?? window.sheetParent
        }
        return false
    }
}
#endif
