// Native AX client for the disposable-runner user stress harness.
// Avoids System Events' unstable object specifiers for SwiftUI virtual controls.
import ApplicationServices
import AppKit
import Darwin
import Foundation
import Vision

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

// Vision can read the Print dialog's disclosure chevron as a trailing V.
// Accept only the exact label plus known chevron glyphs; never treat a
// longer phrase containing the label as this control.
func isPrintControlTitle(_ title: String, label: String) -> Bool {
    if title == label { return true }
    guard title.hasPrefix(label + " ") else { return false }
    let suffix = String(title.dropFirst(label.count + 1))
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let popupGlyphs: Set<Character> = ["V", "v", "∨", "⌄", "˅", "›", ">"]
    return !suffix.isEmpty && suffix.allSatisfy { popupGlyphs.contains($0) }
}

let arguments = CommandLine.arguments
guard arguments.count >= 3, let pid = Int32(arguments[1]) else {
    fail("Usage: macos-accessibility PID dump|fields|count|click [label]")
}
// Read only the signed fixture's toolbar button in an existing audit screenshot.
// A worker readback alone cannot distinguish rendered artwork from a placeholder.
if arguments[2] == "action-pixels" {
    guard arguments.count == 8, let screen = NSScreen.screens.first,
          let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[3])),
          let image = NSBitmapImageRep(data: data)?.cgImage,
          let x = Double(arguments[4]), let y = Double(arguments[5]),
          let w = Double(arguments[6]), let h = Double(arguments[7]) else { fail("Missing toolbar capture") }
    let scale = CGFloat(image.width) / screen.frame.width
    let rect = CGRect(x: x * scale, y: y * scale, width: w * scale, height: h * scale)
    guard let crop = image.cropping(to: rect) else { fail("Toolbar button outside capture") }
    let pixels = NSBitmapImageRep(cgImage: crop)
    var blue = 0, orange = 0, red = 0, green = 0
    for row in 0..<pixels.pixelsHigh {
        for col in 0..<pixels.pixelsWide {
            guard let pixel = pixels.colorAt(x: col, y: row)?.usingColorSpace(.sRGB) else { continue }
            let (r, g, b) = (pixel.redComponent, pixel.greenComponent, pixel.blueComponent)
            // Chromium blends inactive controls with white. Compare hue
            // differences so those controls and active ones both count.
            if b - g > 0.15 && g - r > 0.15 { blue += 1 }
            if r - g > 0.15 && g - b > 0.12 { orange += 1 }
            if r - g > 0.35 && abs(g - b) < 0.07 { red += 1 }
            if g - r > 0.24 && abs(r - b) < 0.07 { green += 1 }
        }
    }
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:
        ["blue": blue, "orange": orange, "red": red, "green": green]))
    exit(0)
}

let app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 3)
func attribute(_ node: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(node, name as CFString, &value) == .success else { return nil }
    return value
}
func text(_ node: AXUIElement, _ name: String) -> String {
    guard let value = attribute(node, name) else { return "" }
    return String(describing: value)
}
if ["native-key", "native-keycode", "native-reverse"].contains(arguments[2]) {
    guard (arguments[2] == "native-reverse" ? arguments.count == 6 : (4...5).contains(arguments.count)), arguments[3].utf16.count <= 2048 else { fail("Invalid native key command") }
    let modifiers = arguments.count >= 5 ? arguments[4].split(separator: ",").map(String.init) : []
    let masks: [String: CGEventFlags] = ["command": .maskCommand, "control": .maskControl, "option": .maskAlternate, "shift": .maskShift]
    guard modifiers.allSatisfy({ masks[$0] != nil }) else { fail("Invalid key modifiers") }
    let flags = modifiers.reduce(CGEventFlags()) { $0.union(masks[$1]!) }
    NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    Thread.sleep(forTimeInterval: 0.1)
    // System Events can leave modifier state behind after a shortcut. Each
    // native sequence explicitly releases it and supplies its own event flags.
    for code in [CGKeyCode(55), 59, 58, 56] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
        event?.flags = []
        event?.post(tap: .cghidEventTap)
    }
    func send(_ code: CGKeyCode, unicode: [UniChar] = []) {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
            event?.flags = flags
            if !unicode.isEmpty { unicode.withUnsafeBufferPointer { event?.keyboardSetUnicodeString(stringLength: unicode.count, unicodeString: $0.baseAddress!) } }
            event?.post(tap: .cghidEventTap)
        }
        Thread.sleep(forTimeInterval: 0.003)
    }
    if arguments[2] == "native-reverse" {
        guard let code = UInt16(arguments[3]), code == 1 || code == 14,
              let delay = Double(arguments[5]), (60...300).contains(delay) else { fail("Invalid panel shortcut") }
        send(code)
        Thread.sleep(forTimeInterval: delay / 1000)
        send(code)
    } else if arguments[2] == "native-keycode" {
        guard let code = UInt16(arguments[3]), code < 128 else { fail("Invalid native key code") }
        send(code)
    } else if !modifiers.isEmpty {
        let codes: [String: CGKeyCode] = ["a": 0, "s": 1, "g": 5, "q": 12, "w": 13, "e": 14, "t": 17, "0": 29, "]": 30, "[": 33, "p": 35, "l": 37, ",": 43]
        guard let code = codes[arguments[3].lowercased()] else { fail("Unsupported native shortcut") }
        send(code)
    } else {
        // Match the passing native focus probe: one Unicode insertion is a
        // normal paste event, without a synthetic 300-character/second burst.
        send(0, unicode: Array(arguments[3].utf16))
    }
    for code in [CGKeyCode(55), 59, 58, 56] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
        event?.flags = []
        event?.post(tap: .cghidEventTap)
    }
    Thread.sleep(forTimeInterval: 0.15) // Drain posted events before this helper exits.
    FileHandle.standardOutput.write(Data("{\"native\":true}".utf8))
    exit(0)
}
if arguments[2] == "benchmark-rusage" {
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    var rows: [String: [String: UInt64]] = [:]
    for sampledPID in [pid] + arguments.dropFirst(3).compactMap(Int32.init) {
        var usage = rusage_info_v6()
        let status = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(sampledPID, RUSAGE_INFO_V6, $0)
            }
        }
        guard status == 0 else { continue }
        rows[String(sampledPID)] = [
            "cpu_ns": (usage.ri_user_time + usage.ri_system_time) * UInt64(timebase.numer) / UInt64(timebase.denom),
            "energy_nj": usage.ri_energy_nj,
            "read_bytes": usage.ri_diskio_bytesread,
            "written_bytes": usage.ri_diskio_byteswritten,
            "wakeups": usage.ri_pkg_idle_wkups + usage.ri_interrupt_wkups,
            "footprint": usage.ri_phys_footprint,
            "start": usage.ri_proc_start_abstime
        ]
    }
    FileHandle.standardOutput.write(try JSONEncoder().encode(rows))
    exit(0)
}
if arguments[2] == "benchmark-identity" {
    guard let url = NSRunningApplication(processIdentifier: pid)?.bundleURL else { fail("No browser bundle") }
    print(url.resolvingSymlinksInPath().path)
    exit(0)
}
if arguments[2] == "laptop-display" {
    guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else { fail("Disposable runner only") }
    let id = CGMainDisplayID()
    let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
    let modes = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
    let candidates = modes.filter { $0.width >= 1808 && $0.height >= 1240 && $0.width <= 3200 }
        .sorted {
            let a = $0.pixelWidth / $0.width, b = $1.pixelWidth / $1.width
            if a != b { return a > b }
            return $0.width * $0.height < $1.width * $1.height
        }
    let fallback = modes.filter { $0.width >= 1592 && $0.height >= 1100 }
    for candidate in candidates + fallback {
        if CGDisplaySetDisplayMode(id, candidate, nil) == .success { break }
    }
    Thread.sleep(forTimeInterval: 2)
    guard let mode = CGDisplayCopyDisplayMode(id) else { fail("Cannot read display mode") }
    let result: [String: Any] = ["width": mode.width, "height": mode.height,
        "pixelsWide": mode.pixelWidth, "pixelsHigh": mode.pixelHeight,
        "scale": Double(mode.pixelWidth) / Double(mode.width),
        "available": modes.map { "\($0.width)x\($0.height)@\($0.pixelWidth / $0.width)" }]
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result))
    exit(0)
}
if arguments[2] == "benchmark-window" {
    // CGWindow proves that a document-sized surface is on screen without
    // requesting renderer accessibility or walking the document tree.
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    let ids = windows.compactMap { window -> Int? in
        guard window[kCGWindowOwnerPID as String] as? Int == Int(pid),
              window[kCGWindowLayer as String] as? Int == 0,
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
              rect.width >= 400, rect.height >= 300 else { return nil }
        return window[kCGWindowNumber as String] as? Int
    }
    FileHandle.standardOutput.write(try JSONEncoder().encode(ids))
    exit(0)
}
func cancelTrackedMenus() {
    guard let rawBar = attribute(app, "AXMenuBar") else { return }
    let bar = unsafeBitCast(rawBar, to: AXUIElement.self)
    var pending = attribute(bar, "AXChildren") as? [AXUIElement] ?? []
    var menus: [AXUIElement] = []
    var examined = 0
    while !pending.isEmpty, examined < 1000 {
        let node = pending.removeFirst()
        examined += 1
        if text(node, "AXRole") == "AXMenu" { menus.append(node) }
        pending += attribute(node, "AXChildren") as? [AXUIElement] ?? []
    }
    // AX opening creates a nested tracking session; a posted Escape can leave
    // it alive. Cancel the actual menus, deepest first, before another click.
    for menu in menus.reversed() { _ = AXUIElementPerformAction(menu, "AXCancel" as CFString) }
    Thread.sleep(forTimeInterval: 0.15)
}
if arguments[2] == "menu_cancel" {
    cancelTrackedMenus()
    FileHandle.standardOutput.write(Data("{\"cancelled\":true}".utf8))
    exit(0)
}
if arguments[2] == "menu_select" {
    guard arguments.count == 4 else { fail("A menu and item title are required") }
    let titles = arguments[3].split(separator: "|", maxSplits: 1).map(String.init)
    guard titles.count == 2 else { fail("Invalid menu selection") }
    NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    Thread.sleep(forTimeInterval: 0.15)
    cancelTrackedMenus()
    guard let rawBar = attribute(app, "AXMenuBar") else { fail("No menu bar") }
    let bar = unsafeBitCast(rawBar, to: AXUIElement.self)
    let groups = (attribute(bar, "AXChildren") as? [AXUIElement] ?? []).filter { text($0, "AXTitle") == titles[0] }
    guard groups.count == 1 else { fail("Cannot find menu: \(titles[0])") }
    func menuFrame(_ node: AXUIElement) -> CGRect? {
        guard let rawPoint = attribute(node, "AXPosition"), let rawSize = attribute(node, "AXSize"),
              CFGetTypeID(rawPoint) == AXValueGetTypeID(), CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(rawPoint, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(rawSize, to: AXValue.self), .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: point, size: size)
    }
    func clickMenu(_ node: AXUIElement) -> CGPoint {
        guard let rect = menuFrame(node) else { fail("No visible menu frame") }
        let point = CGPoint(x: rect.midX, y: rect.midY)
        for kind in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)
            event?.flags = []
            event?.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.06)
        }
        Thread.sleep(forTimeInterval: 0.2)
        return point
    }
    // A real menu-bar click starts ordinary AppKit tracking. AXPress/AXPick
    // can expose/highlight this SwiftUI menu without committing its action.
    // In a full-screen Space, AX can report the menu heading while the bar is hidden.
    // Reveal the bar before starting AppKit tracking, then re-read the heading frame.
    if let raw = attribute(app, "AXMainWindow"),
       let full = attribute(unsafeBitCast(raw, to: AXUIElement.self), "AXFullScreen") as? NSNumber,
       full.boolValue {
        let display = CGDisplayBounds(CGMainDisplayID())
        for offset in [55, 15, 0, 0] {
            let point = CGPoint(x:display.midX, y:display.minY + CGFloat(offset))
            CGEvent(mouseEventSource:nil, mouseType:.mouseMoved, mouseCursorPosition:point,
                    mouseButton:.left)?.post(tap:.cghidEventTap)
            Thread.sleep(forTimeInterval:0.08)
        }
        Thread.sleep(forTimeInterval:0.7)
    }
    let groupPoint = clickMenu(groups[0])
    var pending = attribute(groups[0], "AXChildren") as? [AXUIElement] ?? []
    var items: [AXUIElement] = []
    var examined = 0
    while !pending.isEmpty, examined < 1000 {
        let node = pending.removeFirst()
        examined += 1
        if text(node, "AXRole") == "AXMenuItem", text(node, "AXTitle") == titles[1] { items.append(node) }
        pending += attribute(node, "AXChildren") as? [AXUIElement] ?? []
    }
    guard items.count == 1, text(items[0], "AXEnabled") == "1" else { fail("Cannot select menu item: \(titles[1])") }
    var rawActions: CFArray?
    guard AXUIElementCopyActionNames(items[0], &rawActions) == .success else { fail("Cannot inspect menu item actions") }
    let actions = rawActions as? [String] ?? []
    // Hidden NSMenu items still expose default AX frames at the bottom-left
    // of the screen. Never click those or count that as a user selection.
    var visibleFrame: CGRect?
    for _ in 0..<20 {
        if let candidate = menuFrame(items[0]),
           candidate.minX >= groupPoint.x - 100, candidate.minX <= groupPoint.x + 100,
           candidate.minY > groupPoint.y, candidate.maxY < CGDisplayBounds(CGMainDisplayID()).maxY - 40 {
            visibleFrame = candidate
            break
        }
        Thread.sleep(forTimeInterval: 0.05)
    }
    guard visibleFrame != nil else { fail("The native menu did not expose a visible item beneath its heading") }
    let itemPoint = clickMenu(items[0])
    Thread.sleep(forTimeInterval: 0.35)
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: [
        "menu": titles[0], "item": titles[1], "method": "nativePointer", "supportedActions": actions,
        "menuX": groupPoint.x, "menuY": groupPoint.y, "itemX": itemPoint.x, "itemY": itemPoint.y,
        "frontmostPID": NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
    ]))
    exit(0)
}
if ["menu_open_path", "menu_click_path"].contains(arguments[2]) {
    guard arguments.count == 4 else { fail("A visible menu path is required") }
    let path = arguments[3].split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    guard path.count >= 1, path.allSatisfy({ !$0.isEmpty && $0.utf16.count <= 256 }) else { fail("Invalid menu path") }
    NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    Thread.sleep(forTimeInterval: 0.12)
    cancelTrackedMenus()
    guard let rawBar = attribute(app, "AXMenuBar") else { fail("No menu bar") }
    let bar = unsafeBitCast(rawBar, to: AXUIElement.self)

    func role(_ node: AXUIElement) -> String { text(node, "AXRole") }
    func title(_ node: AXUIElement) -> String {
        let value = text(node, "AXTitle")
        return value.isEmpty ? text(node, "AXDescription") : value
    }
    func children(_ node: AXUIElement) -> [AXUIElement] {
        attribute(node, "AXChildren") as? [AXUIElement] ?? []
    }
    func menuFrame(_ node: AXUIElement) -> CGRect? {
        guard let rawPoint = attribute(node, "AXPosition"), let rawSize = attribute(node, "AXSize"),
              CFGetTypeID(rawPoint) == AXValueGetTypeID(), CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(rawPoint, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(rawSize, to: AXValue.self), .cgSize, &size),
              size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: point, size: size)
    }
    func firstMenu(in root: AXUIElement, depth: Int = 0) -> AXUIElement? {
        guard depth < 12 else { return nil }
        if role(root) == "AXMenu" { return root }
        for child in children(root) {
            if let menu = firstMenu(in: child, depth: depth + 1) { return menu }
        }
        return nil
    }
    func submenu(in item: AXUIElement) -> AXUIElement? {
        if let raw = attribute(item, "AXSubmenu") { return unsafeBitCast(raw, to: AXUIElement.self) }
        return firstMenu(in: item)
    }
    func visibleSubmenu(in item: AXUIElement) -> AXUIElement? {
        guard let candidate = submenu(in: item), let rect = menuFrame(candidate),
              rect.minY >= CGDisplayBounds(CGMainDisplayID()).minY,
              rect.maxY < CGDisplayBounds(CGMainDisplayID()).maxY - 40,
              rect.width > 0, rect.height > 0 else { return nil }
        return candidate
    }
    func menuItems(in menu: AXUIElement) -> [AXUIElement] {
        children(menu).filter { role($0) == "AXMenuItem" }
    }
    func pointer(_ node: AXUIElement, click: Bool) -> CGPoint {
        guard let rect = menuFrame(node) else { fail("Menu element has no visible frame: \(title(node))") }
        let point = CGPoint(x: rect.midX, y: rect.midY)
        let kinds: [CGEventType] = click ? [.mouseMoved, .leftMouseDown, .leftMouseUp] : [.mouseMoved]
        for kind in kinds {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point,
                                      mouseButton: .left) else { fail("Cannot create native menu pointer event") }
            event.flags = []
            event.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: click ? 0.045 : 0.04)
        }
        Thread.sleep(forTimeInterval: click ? 0.16 : 0.28)
        return point
    }
    func matchingItem(_ encodedLabel: String, in menu: AXUIElement) -> AXUIElement {
        let parts = encodedLabel.components(separatedBy: "@@")
        let label = parts.count == 2 ? parts[0] : encodedLabel
        let occurrence = parts.count == 2 ? (Int(parts[1]) ?? -1) : 0
        let matches = menuItems(in: menu).filter { title($0) == label }
        guard occurrence >= 0, occurrence < matches.count else {
            fail("Expected occurrence \(occurrence) of item \(label) in the current menu; found \(matches.count)")
        }
        return matches[occurrence]
    }

    let headings = children(bar).filter { role($0) == "AXMenuBarItem" && title($0) == path[0] }
    guard headings.count == 1, let heading = headings.first else { fail("Cannot find menu heading: \(path[0])") }
    _ = pointer(heading, click: true)
    var currentMenu: AXUIElement?
    for _ in 0..<20 {
        currentMenu = firstMenu(in: heading)
        if currentMenu != nil { break }
        Thread.sleep(forTimeInterval: 0.05)
    }
    guard var menu = currentMenu else { fail("Menu did not open under \(path[0])") }

    let parentPath = arguments[2] == "menu_open_path" ? Array(path.dropFirst()) : Array(path.dropFirst().dropLast())
    if !parentPath.isEmpty {
        for parentTitle in parentPath {
            let parent = matchingItem(parentTitle, in: menu)
            guard text(parent, "AXEnabled") == "1" else { fail("Submenu is disabled: \(parentTitle)") }
            _ = pointer(parent, click: false)
            var nested: AXUIElement?
            for _ in 0..<20 {
                nested = visibleSubmenu(in: parent)
                if nested != nil { break }
                Thread.sleep(forTimeInterval: 0.05)
            }
            guard let nested else { fail("Hover did not open submenu: \(parentTitle)") }
            menu = nested
        }
    }

    let finalTitle = path.last!
    if arguments[2] == "menu_click_path" {
        let item = matchingItem(finalTitle, in: menu)
        guard text(item, "AXEnabled") == "1" else {
            FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: [
                "path": path, "item": finalTitle, "enabled": false, "clicked": false,
                "reason": "menu item became disabled before activation"
            ]))
            exit(0)
        }
        let point = pointer(item, click: true)
        var openedSubmenu: AXUIElement?
        for _ in 0..<10 {
            openedSubmenu = visibleSubmenu(in: item)
            if openedSubmenu != nil { break }
            Thread.sleep(forTimeInterval: 0.05)
        }
        let submenuRows = openedSubmenu.map { menuItems(in: $0).map { title($0) } } ?? []
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: [
            "path": path, "item": finalTitle, "method": "nativePointer", "x": point.x, "y": point.y,
            "enabled": true, "clicked": true,
            "submenuOpened": openedSubmenu != nil, "submenuRows": submenuRows
        ]))
        exit(0)
    }

    let rows = menuItems(in: menu).map { item -> [String: Any] in
        var row: [String: Any] = ["title": title(item), "enabled": text(item, "AXEnabled") == "1"]
        let hiddenValue = text(item, "AXHidden").lowercased()
        row["hidden"] = hiddenValue == "1" || hiddenValue == "true"
        let visibleValue = text(item, "AXVisible")
        if !visibleValue.isEmpty {
            row["visible"] = visibleValue == "1" || visibleValue.lowercased() == "true"
        }
        if let rect = menuFrame(item) {
            row["frame"] = ["x": rect.minX, "y": rect.minY, "width": rect.width, "height": rect.height]
        }
        // NSMenu exposes the submenu directly on some macOS versions and as
        // a child on others. Check both so the recursive menu audit does not
        // silently stop at headings whose submenus have not been opened yet.
        row["hasSubmenu"] = submenu(in: item) != nil
        return row
    }
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: ["path": path, "rows": rows]))
    exit(0)
}
// Vision can omit small labels on a dense desktop. Retry a smaller crop
// and map its bottom-left Vision coordinates back to the original screen.
func croppedLabels(_ url: URL, in region: CGRect) throws -> [(String, CGRect)] {
    guard let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { return [] }
    let width = CGFloat(image.width), height = CGFloat(image.height)
    let pixels = CGRect(x: region.minX * width, y: (1 - region.maxY) * height,
                        width: region.width * width, height: region.height * height)
        .integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
    guard !pixels.isEmpty, let crop = image.cropping(to: pixels) else { return [] }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    try VNImageRequestHandler(cgImage: crop).perform([request])
    return (request.results ?? []).compactMap { node in
        guard let label = node.topCandidates(1).first?.string else { return nil }
        let box = node.boundingBox
        return (label, CGRect(x: (pixels.minX + box.minX * pixels.width) / width,
                              y: 1 - (pixels.maxY - box.minY * pixels.height) / height,
                              width: box.width * pixels.width / width,
                              height: box.height * pixels.height / height))
    }
}

// Handle only this known runner prompt, by a real pointer click. Denying LAN
// discovery keeps ordinary web/loopback testing independent of that permission.
if ["dismiss-local-network", "deny-test-device", "fixture-image-setting"].contains(arguments[2]) {
    guard arguments.count == 4 else { fail("A prompt screenshot path is required") }
    let url = URL(fileURLWithPath: arguments[3])
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    capture.arguments = ["-x", url.path]
    try capture.run()
    capture.waitUntilExit()
    guard capture.terminationStatus == 0 else { fail("Cannot capture the runner prompt") }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    let imageSetting = arguments[2] == "fixture-image-setting"
    if imageSetting {
        request.customWords = ["Images", "Reset permissions", "JavaScript", "Pop-ups and redirects"]
    }
    try VNImageRequestHandler(url: url).perform([request])
    let lines = (request.results ?? []).compactMap { node -> (String, CGRect)? in
        guard let candidate = node.topCandidates(1).first else { return nil }
        return (candidate.string, node.boundingBox)
    }
    let words = lines.map { $0.0.lowercased() }.joined(separator: " ")
    var buttons = lines.filter { ["Don't Allow", "Don’t Allow"].contains($0.0) }
    var dismissed = false
    let device = arguments[2] == "deny-test-device"
    let matchesPrompt = device
        ? (ProcessInfo.processInfo.environment["CI"] == "true" && (words.contains("would like to access") || words.contains("only allow access if you expected"))
            && (words.contains("microphone") || words.contains("camera")))
        : (words.contains("find") && words.contains("devices") && words.contains("local networks"))
    if imageSetting {
        // Only the disposable loopback origin on the hosted runner. Match
        // the Images row by its label, independent of resolution and zoom.
        guard ProcessInfo.processInfo.environment["RUNNER_ENVIRONMENT"] == "github-hosted",
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              words.contains("kestrel") else { fail("Fixture app is not frontmost on a hosted runner") }
        guard words.contains("127.0.0.1") else { fail("Missing loopback origin") }
        guard words.contains("reset permissions") else { fail("Missing Reset permissions control") }
        var rows = lines.filter { $0.0 == "Images" }
        if rows.isEmpty {
            let reset = lines.filter { $0.0.lowercased() == "reset permissions" }
            guard reset.count == 1 else { fail("Ambiguous Reset permissions control") }
            // Crop below the heading, excluding the right-hand dropdowns.
            // Only a recognised label can select a row, never a fixed offset.
            let anchor = reset[0].1
            let region = CGRect(x: anchor.minX - 4.6 * anchor.width, y: 0,
                                width: 4.1 * anchor.width, height: anchor.minY)
            rows = try croppedLabels(url, in: region).filter { $0.0 == "Images" }
        }
        guard rows.count == 1 else { fail("Expected one Images row, found \(rows.count)") }
        let row = rows[0].1
        func imageChoices(_ labels: [(String, CGRect)]) -> [(String, CGRect)] {
            labels.filter { label, box in
                (label.hasPrefix("Allow") || label.hasPrefix("Block")) &&
                    box.minX > row.maxX && abs(box.midY - row.midY) < row.height
            }
        }
        buttons = imageChoices(lines)
        if buttons.isEmpty {
            // Vision sometimes omits the dropdown text at desktop scale.
            // Re-read the same row and preserve the one-target requirement.
            let region = CGRect(x: row.maxX, y: row.midY - 1.5 * row.height,
                                width: 1 - row.maxX, height: 3 * row.height)
            buttons = imageChoices(try croppedLabels(url, in: region))
        }
        guard buttons.count == 1 else { fail("Expected one Images selection, found \(buttons.count)") }
    }
    if words.contains("kestrel"), matchesPrompt || imageSetting, buttons.count == 1 {
        let screen = CGDisplayBounds(CGMainDisplayID())
        let box = buttons[0].1
        let point = CGPoint(x: screen.minX + screen.width * box.midX, y: screen.minY + screen.height * (1 - box.midY))
        for kind in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            guard let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left) else { fail("Cannot click the runner prompt") }
            event.flags = []
            event.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.04)
        }
        dismissed = true
    }
    let result: [String: Any] = ["dismissed": dismissed, "choice": dismissed ? buttons[0].0 : "none"]
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys]))
    exit(0)
}
var nodes: [AXUIElement] = []
var visited: [CFHashCode: [AXUIElement]] = [:]
func visit(_ node: AXUIElement, depth: Int) {
    guard depth < 60, nodes.count < 10000 else { return }
    let hash = CFHash(node)
    guard !(visited[hash] ?? []).contains(where: { CFEqual($0, node) }) else { return }
    visited[hash, default: []].append(node)
    nodes.append(node)
    for child in attribute(node, "AXChildren") as? [AXUIElement] ?? [] {
        visit(child, depth: depth + 1)
    }
}
let label = arguments.count > 3 ? arguments[3] : ""
func labels(_ node: AXUIElement) -> [String] {
    [text(node, "AXDescription"), text(node, "AXTitle")]
}
func frame(_ node: AXUIElement) -> CGRect? {
    guard let rawPoint = attribute(node, "AXPosition"), let rawSize = attribute(node, "AXSize"),
          CFGetTypeID(rawPoint) == AXValueGetTypeID(), CFGetTypeID(rawSize) == AXValueGetTypeID() else { return nil }
    var point = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(unsafeBitCast(rawPoint, to: AXValue.self), .cgPoint, &point),
          AXValueGetValue(unsafeBitCast(rawSize, to: AXValue.self), .cgSize, &size) else { return nil }
    // AppKit may report a transient offscreen node with infinite coordinates.
    // Keep its accessibility labels while omitting unrepresentable geometry.
    guard [point.x, point.y, size.width, size.height, point.x + size.width, point.y + size.height]
        .allSatisfy(\.isFinite) else { return nil }
    return CGRect(origin: point, size: size)
}
// CEF hosts each page in a native child window. A split has two sibling
// page windows; AXWindows.first is not necessarily the document or active page.
// Inspect the main document and its on-screen children, deduplicating AX nodes.
guard let windows = attribute(app, "AXWindows") as? [AXUIElement], !windows.isEmpty else {
    fail("No accessible app window")
}
let main = attribute(app, "AXMainWindow").map { unsafeBitCast($0, to: AXUIElement.self) }
let window = main ?? windows.max(by: { (frame($0)?.width ?? 0) * (frame($0)?.height ?? 0) < (frame($1)?.width ?? 0) * (frame($1)?.height ?? 0) })!
let focusedWindow = attribute(app, "AXFocusedWindow").map { unsafeBitCast($0, to: AXUIElement.self) }
let onscreen = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { row -> CGRect? in
    guard (row[kCGWindowOwnerPID as String] as? Int) == Int(pid),
          let bounds = row[kCGWindowBounds as String] as? [String: Any] else { return nil }
    return CGRect(dictionaryRepresentation: bounds as CFDictionary)
}
visit(window, depth: 0)
if let focusedWindow = focusedWindow {
    visit(focusedWindow, depth: 0)
}
if let document = frame(window) {
    for child in windows where !CFEqual(child, window) {
        guard let rect = frame(child), document.contains(CGPoint(x: rect.midX, y: rect.midY)),
              onscreen.contains(where: { abs($0.minX - rect.minX) < 2 && abs($0.minY - rect.minY) < 2 && abs($0.width - rect.width) < 2 && abs($0.height - rect.height) < 2 }) else { continue }
        visit(child, depth: 0)
    }
}
let matches = nodes.filter { node in
    labels(node).contains { $0 == label || (label == "Address bar" && $0.hasPrefix("Address bar, ")) }
}
let output: Any
switch arguments[2] {
case "set-fullscreen", "set-document-fullscreen", "exit-document-fullscreen":
    // The CEF page can own keyboard focus while its parent is the main document.
    let ownsFocus = focusedWindow.map { CFEqual($0, window) } == true
    let targetMain = main != nil && (arguments[2] == "set-document-fullscreen"
        || (arguments[2] == "exit-document-fullscreen" && label == "off"))
    guard ["on", "off"].contains(label), ownsFocus || targetMain,
          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString,
                                      label == "on" ? kCFBooleanTrue : kCFBooleanFalse) == .success
    else { fail("Could not change native full-screen state") }
    output = ["requested": label]
case "fullscreen-state", "document-fullscreen-state":
    // The floating search editor can be key while the browser document is main.
    // Retain strict focus checks for window switching and private browsing.
    let matchesWindow = arguments[2] == "document-fullscreen-state"
        ? main != nil : focusedWindow.map { CFEqual($0, window) } == true
    guard matchesWindow,
          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          let bounds = frame(window),
          let full = attribute(window, "AXFullScreen") as? NSNumber else {
        fail("Missing frontmost window or native full-screen state")
    }
    let display = CGDisplayBounds(CGMainDisplayID())
    // A notched Mac can reserve the top safe area even in native full screen.
    let inset = NSScreen.screens.first?.safeAreaInsets.top ?? 0
    let fullHeight = abs(bounds.height - display.height) < 2
    let belowCamera = full.boolValue && inset > 0 && abs(bounds.minY - display.minY - inset) < 2 &&
        abs(bounds.maxY - display.maxY) < 2
    output = ["full": full.boolValue, "width": bounds.width, "height": bounds.height,
              "coversDisplay": abs(bounds.width - display.width) < 2 && (fullHeight || belowCamera)]
case "window-bounds":
    guard let bounds = frame(window) else { fail("No window frame") }
    output = ["x": bounds.minX, "y": bounds.minY, "width": bounds.width, "height": bounds.height,
              "scale": NSScreen.main?.backingScaleFactor ?? 1]
case "resize":
    let dimensions = label.split(separator: ",").compactMap { Double($0) }
    guard dimensions.count == 2, dimensions.allSatisfy(\.isFinite),
          (700...1728).contains(dimensions[0]), (520...1117).contains(dimensions[1]) else { fail("Invalid document size") }
    let screen = CGDisplayBounds(CGMainDisplayID())
    let visible = NSScreen.screens.first?.visibleFrame ?? screen
    // AppKit uses bottom-left coordinates for screens, unlike AX. Keep
    // the desired frame inside the work area even when the Dock is visible.
    let visibleTop = screen.maxY - visible.maxY
    let visibleBottom = screen.maxY - visible.minY
    var position = CGPoint(x: max(screen.minX + 20, visible.minX + 10),
                           y: max(screen.minY + 40, visibleTop + 10))
    var size = CGSize(width: min(CGFloat(dimensions[0]), screen.width - 80, visible.maxX - position.x - 20),
                      height: min(CGFloat(dimensions[1]), screen.height - 100, visibleBottom - position.y - 20))
    guard let origin = AXValueCreate(.cgPoint, &position),
          AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, origin) == .success else { fail("Cannot position the main document") }
    guard let value = AXValueCreate(.cgSize, &size),
          AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success else { fail("Cannot resize the main document") }

    output = ["x": position.x, "y": position.y, "width": size.width, "height": size.height]
case "workspace-scroll":
    let values = label.split(separator: ",").compactMap { Double($0) }
    guard values.count == 3, values.allSatisfy({ $0.isFinite }),
          let bounds = frame(window), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          abs(values[2]) == 80 else { fail("Invalid workspace scroll") }
    let point = CGPoint(x: values[0], y: values[1])
    guard bounds.contains(point) else { fail("Workspace scroll outside document") }
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point,
            mouseButton: .left)?.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.12)
    guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                              wheel1: 0, wheel2: Int32(values[2]), wheel3: 0) else { fail("No scroll event") }
    event.location = point
    event.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.45)
    output = ["horizontal": values[2]]
case "scroll-article":
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          let bounds = frame(window),
          let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                              wheel1: -320, wheel2: 0, wheel3: 0) else { fail("No active document") }
    event.location = CGPoint(x: bounds.midX, y: bounds.midY)
    event.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.45)
    output = ["scroll": -320]
case "drag", "group-drag", "hover-group", "drop-file":
    let start: CGPoint, end: CGPoint
    if arguments[2] == "drop-file" {
        if let node = nodes.first(where: { text($0, "AXIdentifier") == "download-file-drag" || labels($0).contains("Drag this file") }),
           let rect = frame(node), rect.width > 0 {
            start = CGPoint(x: rect.midX, y: rect.midY)
        } else {
            // Some SwiftUI versions omit non-button images from the AX tree.
            // The 24pt file icon precedes Reveal by one 8pt stack gap.
            guard let button = nodes.first(where: { labels($0).contains("Reveal") && text($0,"AXRole") == "AXButton" }),
                  let rect = frame(button) else { fail("No completed download to drag") }
            start = CGPoint(x: rect.minX - 20, y: rect.midY)
        }
        end = CGPoint(x: NSScreen.screens[0].frame.width - 90, y: 152)
    } else {
        let values = label.split(separator: ",").compactMap { Double($0) }
        guard values.count == 4, values.allSatisfy({ $0.isFinite }),
              let bounds = frame(window) else { fail("Invalid drag") }
        start = CGPoint(x: values[0], y: values[1])
        end = CGPoint(x: values[2], y: values[3])
        guard bounds.contains(start), bounds.contains(end) else { fail("Drag outside document") }
    }
    func sendDragEvent(_ type: CGEventType, _ point: CGPoint) {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: type,
                                  mouseCursorPosition: point, mouseButton: .left)
        else { fail("Cannot create drag event") }
        event.post(tap: .cghidEventTap)
    }
    sendDragEvent(.mouseMoved, start)
    Thread.sleep(forTimeInterval: 0.12)
    sendDragEvent(.leftMouseDown, start)
    for step in 1...32 {
        Thread.sleep(forTimeInterval: 0.018)
        let t = CGFloat(step) / 32
        sendDragEvent(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t,
                                                y: start.y + (end.y - start.y) * t))
    }
    // Hold the destination so the capture includes any pre-drop rearrangement.
    Thread.sleep(forTimeInterval: ["group-drag", "hover-group"].contains(arguments[2]) ? 1.1 : 0.35)
    if arguments[2] == "hover-group", let bounds = frame(window) {
        let outside = CGPoint(x: bounds.midX, y: end.y)
        sendDragEvent(.leftMouseDragged, outside)
        Thread.sleep(forTimeInterval: 0.12)
        sendDragEvent(.leftMouseUp, outside)
    } else {
        sendDragEvent(.leftMouseUp, end)
    }
    output = ["dragged": true]
case "choose-stay":
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    try VNImageRequestHandler(url: URL(fileURLWithPath: label)).perform([request])
    let buttons = (request.results ?? []).filter { $0.topCandidates(1).first?.string == "Stay" }
    guard buttons.count == 1, let box = buttons.first?.boundingBox else { fail("No unique Stay button") }
    let screen = NSScreen.screens[0].frame
    let point = CGPoint(x: screen.width * box.midX, y: screen.height * (1 - box.midY))
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point,
                mouseButton: .left)?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.06)
    }
    output = ["clicked": true]
case "fixture-click", "toggle-audio":
    guard let rect = frame(window) else { fail("No document frame") }
    let target: CGPoint
    if arguments[2] == "toggle-audio" {
        guard let row = matches.first(where: { ["Muted","Playing audio"].contains(text($0, "AXValue")) }),
              let bounds = frame(row) else { fail("Missing audio row") }
        target = CGPoint(x: bounds.minX + 15, y: bounds.midY)
    } else {
        target = CGPoint(x: rect.midX + 85, y: rect.midY)
    }
    guard rect.contains(target) else { fail("No fixture target") }
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: target,
                mouseButton: .left)?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.06)
    }
    output = ["clicked": true]
case "close-document":
    guard let button = nodes.first(where: { text($0, "AXSubrole") == "AXCloseButton" }),
          AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else {
        fail("No native close button")
    }
    output = ["closed": true]
case "window_frame":
    guard let rect = frame(window) else { fail("No main document frame") }
    output = ["x": rect.minX, "y": rect.minY, "width": rect.width, "height": rect.height]
case "dump":
    output = nodes.map { node in
        Dictionary(uniqueKeysWithValues: ["AXRole", "AXTitle", "AXDescription", "AXValue", "AXIdentifier", "AXFocused", "AXSelected"].map {
            ($0, text(node, $0))
        })
    }
case "layout":
    output = nodes.map { node -> [String: Any] in
        var row: [String: Any] = Dictionary(uniqueKeysWithValues: ["AXRole", "AXTitle", "AXDescription", "AXValue", "AXIdentifier", "AXFocused", "AXSelected", "AXEnabled"].map {
            ($0, text(node, $0))
        })
        if let rect = frame(node) {
            row["frame"] = ["x": rect.minX, "y": rect.minY, "width": rect.width, "height": rect.height]
            row["insideMainWindow"] = frame(window)?.contains(rect) ?? false
            row["onscreen"] = onscreen.contains(where: { $0.intersects(rect) })
        }
        return row
    }
case "fields":
    output = matches.map { node in
        if let address = labels(node).first(where: { $0.hasPrefix("Address bar, ") }) {
            return String(address.dropFirst("Address bar, ".count))
        }
        return text(node, "AXValue")
    }
case "count":
    output = ["count": matches.count]
case "focused":
    output = ["focused": matches.contains { text($0, "AXFocused") == "1" }]
case "selected":
    output = ["selected": matches.contains { text($0, "AXSelected") == "1" }]
case "enabled":
    let controls = matches.filter { !text($0, "AXEnabled").isEmpty }
    output = ["enabled": controls.count == 1 && text(controls[0], "AXEnabled") == "1"]
case "focused_text":
    output = ["count": nodes.filter { ["AXTextField", "AXTextArea", "AXComboBox"].contains(text($0, "AXRole")) && text($0, "AXFocused") == "1" }.count]
case "pointer-settings-category", "pointer-preview-note", "pointer-retry", "pointer-print":
    let printControl = arguments[2] == "pointer-print"
    let retry = arguments[2] == "pointer-retry"
    let previewNote = arguments[2] == "pointer-preview-note"
    let target: AXUIElement?
    if printControl {
        // The native print panel is a separate foreground window. The main
        // document does not contain its PDF button at realistic resolutions.
        target = focusedWindow ?? window
    } else if previewNote || retry {
        target = window
    } else {
        target = windows.first(where: { text($0, "AXTitle") == "Kestrel Settings" })
    }
    guard arguments.count == 5,
          NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
          let target = target,
          let bounds = frame(target) else { fail("Missing foreground Kestrel window") }
    let capture = URL(fileURLWithPath: arguments[4])
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    try VNImageRequestHandler(url: capture).perform([request])
    let screen = CGDisplayBounds(CGMainDisplayID())
    var labels = (request.results ?? []).compactMap { observation -> (String, CGRect)? in
        guard let title = observation.topCandidates(1).first?.string else { return nil }
        return (title, observation.boundingBox)
    }
    if arguments[2] == "pointer-settings-category" {
        let sidebar = CGRect(x: (bounds.minX - screen.minX) / screen.width,
                             y: 1 - (bounds.maxY - screen.minY) / screen.height,
                             width: 190 / screen.width, height: bounds.height / screen.height)
        // The article heading can duplicate the category title. Only a
        // sidebar match should suppress the cropped retry.
        if !labels.contains(where: { title, box in
            sidebar.contains(CGPoint(x: box.midX, y: box.midY)) &&
                (title == label || title.hasSuffix(" " + label))
        }) {
            labels = try croppedLabels(capture, in: sidebar)
        }
    }
    let points: [CGPoint] = labels.compactMap { title, box in
        let printMatch = printControl && isPrintControlTitle(title, label: label)
        guard title == label || title.hasSuffix(" " + label) || printMatch else { return nil }
        let point = CGPoint(x: screen.minX + screen.width * box.midX,
                            y: screen.minY + screen.height * (1 - box.midY))
        // Click the HTML label associated with the local preview input.
        // A print panel can be a sibling CGWindow rather than a child of the
        // accessibility main window, so accept any on-screen app window there.
        if printControl {
            guard bounds.contains(point) || onscreen.contains(where: { $0.contains(point) }) else { return nil }
        } else {
            guard bounds.contains(point) else { return nil }
        }
        if printControl { return printMatch ? point : nil }
        if retry { return title == "Try Again" ? point : nil }
        if previewNote { return title == "Editable note" ? point : nil }
        return point.x < bounds.minX + 190 ? point : nil
    }
    guard points.count == 1, let point = points.first else { fail("Expected one visible text target: \(label)") }
    for kind in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.04)
    }
    output = ["control": label, "x": point.x, "y": point.y]
case "pointer", "context-pointer", "context-row":
    let point: CGPoint
    guard let windowRect = frame(window) else { fail("Missing window bounds") }
    if arguments[2] == "context-row" {
        // SwiftUI combines tab rows into static text. Use the same measured
        // sidebar centre as the drag checks, scoped to the active document.
        let coords = label.split(separator: ",").compactMap { Double($0) }
        guard coords.count == 2, coords.allSatisfy({ $0.isFinite }),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { fail("Invalid tab target") }
        point = CGPoint(x: coords[0], y: coords[1])
        guard windowRect.contains(point) else { fail("Tab outside document") }
    } else {
        let targets = matches.filter { text($0, "AXRole") != "AXStaticText" && text($0, "AXEnabled") == "1" }
        guard targets.count == 1, let node = targets.first,
              let rect = frame(node), rect.width > 0, rect.height > 0 else { fail("No enabled visible pointer target: \(label)") }
        point = CGPoint(x: rect.midX, y: rect.midY)
    }
    guard point.x.isFinite, point.y.isFinite,
          windowRect.contains(point) || onscreen.contains(where: { $0.contains(point) }) else { fail("Pointer target outside window") }
    let context = arguments[2] != "pointer"
    let click: [CGEventType] = context ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp]
    for kind in [.mouseMoved] + click {
        guard let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point,
                                  mouseButton: context ? .right : .left) else { fail("Cannot create pointer event") }
        event.flags = []
        event.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.04)
    }
    output = ["control": label, "x": point.x, "y": point.y]
case "click":
    guard matches.count == 1, let node = matches.first else { fail("Expected one control: \(label); found \(matches.count)") }
    let role = text(node, "AXRole")
    let status: AXError
    if role == "AXTextField" || role == "AXTextArea" {
        status = AXUIElementSetAttributeValue(node, "AXFocused" as CFString, kCFBooleanTrue)
    } else {
        status = AXUIElementPerformAction(node, "AXPress" as CFString)
    }
    guard status == .success else { fail("Cannot activate \(label): \(status.rawValue)") }
    output = ["activated": label]
default:
    fail("Unknown AX operation")
}
let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(data)
