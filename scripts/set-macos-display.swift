// Choose a realistic Mac desktop resolution for hosted diagnostics.
// CGDisplayMode dimensions are pixels; compare like with like.
import CoreGraphics
import Foundation

let preferred = [(3024, 1964), (2880, 1800), (2560, 1600), (2412, 1512),
                 (1920, 1200), (1680, 1050), (1600, 1000), (1600, 900)]

let display = CGMainDisplayID()
guard let modes = CGDisplayCopyAllDisplayModes(display, nil) as? [CGDisplayMode],
      let current = CGDisplayCopyDisplayMode(display) else {
    fputs("No display modes available\n", stderr)
    exit(1)
}

func matches(_ mode: CGDisplayMode, _ size: (Int, Int)) -> Bool {
    mode.width == size.0 && mode.height == size.1
}

let target = preferred.first { size in modes.contains { matches($0, size) } }
var status: CGError = .success
if let target, !matches(current, target),
   let mode = modes.first(where: { matches($0, target) }) {
    status = CGDisplaySetDisplayMode(display, mode, nil)
}
let selected = CGDisplayCopyDisplayMode(display)
let report = [
    "currentWidth": current.width,
    "currentHeight": current.height,
    "targetWidth": target?.0 ?? current.width,
    "targetHeight": target?.1 ?? current.height,
    "width": selected?.width ?? current.width,
    "height": selected?.height ?? current.height,
    "status": status.rawValue,
] as [String: Any]
if let data = try? JSONSerialization.data(withJSONObject: report, options: .sortedKeys),
   let text = String(data: data, encoding: .utf8) {
    print(text)
}
guard status == .success else { exit(1) }
