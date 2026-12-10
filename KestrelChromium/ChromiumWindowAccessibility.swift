#if canImport(AppKit)
import AppKit

/// Refresh the standard AppKit children after CEF creates its native tree.
/// Leave the CEF window class, content view and accessibility implementation intact.
@MainActor
enum ChromiumWindowAccessibility {
    @discardableResult
    static func update(window: NSWindow, header: NSView?, pageOverlay: NSView? = nil) -> Bool {
        // CEF's native root supplies the engine tree; refresh it alongside
        // AppKit-hosted controls that are outside the renderer's tree.
        let overlays = [header, pageOverlay].compactMap { $0 }.filter { $0.window === window }
        let children = (window.contentView?.accessibilityChildren() ?? []).filter { child in
            !overlays.contains { $0 === (child as AnyObject) }
        }
        window.setAccessibilityChildren(children + overlays)
        return true
    }
}
#endif
