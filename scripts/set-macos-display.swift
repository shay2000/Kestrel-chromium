// Choose realistic Mac desktop resolutions for hosted diagnostics.
// CGDisplayMode dimensions are pixels; compare like with like.
import CoreGraphics
import Foundation

let preferred = [(3024, 1964), (2880, 1800), (2560, 1600), (2412, 1512),
                 (1920, 1200), (1680, 1050), (1600, 1000), (1600, 900)]

func matches(_ mode: CGDisplayMode, _ size: (Int, Int)) -> Bool {
    mode.width == size.0 && mode.height == size.1
}

var count: UInt32 = 0
var displays = [CGDirectDisplayID](repeating: 0, count: 16)
let listStatus = CGGetActiveDisplayList(16, &displays, &count)
guard listStatus == .success, count > 0 else {
    fputs("No active displays available\n", stderr)
    exit(1)
}

var ids = Array(displays.prefix(Int(count)))
let main = CGMainDisplayID()
if let index = ids.firstIndex(of: main), index > 0 {
    ids.swapAt(0, index)
}

var reports: [[String: Any]] = []
var failed = false
for (index, display) in ids.enumerated() {
    guard let modes = CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode],
          let current = CGDisplayCopyDisplayMode(display) else {
        fputs("No display modes available for active display \(index + 1)\n", stderr)
        exit(1)
    }
    let target = preferred.first { size in modes.contains { matches($0, size) } }
    var status: CGError = .success
    if let target, !matches(current, target),
       let mode = modes.first(where: { matches($0, target) }) {
        status = CGDisplaySetDisplayMode(display, mode, nil)
    }
    let selected = CGDisplayCopyDisplayMode(display)
    if status != .success { failed = true }
    reports.append([
        "index": index + 1,
        "displayID": display,
        "currentWidth": current.width,
        "currentHeight": current.height,
        "targetWidth": target?.0 ?? current.width,
        "targetHeight": target?.1 ?? current.height,
        "width": selected?.width ?? current.width,
        "height": selected?.height ?? current.height,
        "status": status.rawValue,
    ])
}

let primary = reports[0]
let report: [String: Any] = [
    "width": primary["width"]!,
    "height": primary["height"]!,
    "displays": reports,
]
if let data = try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys),
   let text = String(data: data, encoding: .utf8) {
    print(text)
    if CommandLine.arguments.count > 1 {
        try? data.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
guard !failed else { exit(1) }
