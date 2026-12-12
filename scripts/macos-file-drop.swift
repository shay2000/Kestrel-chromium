// A separate, non-activating receiver for the disposable download fixture.
// Accept a real public.file-url drag without copying anything to the desktop.
import AppKit

final class Receiver: NSView {
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL],
              urls.count == 1, let url = urls.first,
              url.lastPathComponent.hasPrefix("kestrel-shelf"), url.pathExtension == "txt",
              (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 1048576 else { return false }
        FileHandle.standardOutput.write(Data("received\n".utf8))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
        return true
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let frame = NSScreen.screens[0].frame
let panel = NSPanel(contentRect: NSRect(x: frame.maxX - 156, y: frame.maxY - 218, width: 132, height: 132),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.level = .floating
panel.hidesOnDeactivate = false
panel.backgroundColor = .systemIndigo
let receiver = Receiver(frame: NSRect(x: 0, y: 0, width: 132, height: 132))
receiver.registerForDraggedTypes([.fileURL])
panel.contentView = receiver
panel.orderFrontRegardless()
DispatchQueue.main.asyncAfter(deadline: .now() + 15) { NSApp.terminate(nil) }
app.run()
