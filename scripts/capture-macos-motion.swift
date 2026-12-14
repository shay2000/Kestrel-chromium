import AppKit
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

final class CaptureFrames: NSObject, SCStreamOutput {
    private let directory: URL
    private let context = CIContext()
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private(set) var times: [Double] = []

    init(directory: URL) { self.directory = directory }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, times.count < 720, let buffer = sample.imageBuffer else { return }
        let url = directory.appendingPathComponent(String(format: "%03d.jpg", times.count))
        let image = CIImage(cvPixelBuffer: buffer)
        guard let data = context.jpegRepresentation(of: image, colorSpace: colorSpace, options: [:]),
              (try? data.write(to: url)) != nil else { return }
        times.append(sample.presentationTimeStamp.seconds)
    }
}

@main
struct CaptureMotion {
    static func main() async throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            throw CocoaError(.featureUnsupported)
        }
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        if directory.lastPathComponent.contains("-sidebar-") {
            // The fixture header and moving boundary are in the top strip.
            // Reduce real-time encoding load. Full before/after screens are
            // saved independently by the interaction driver.
            let height = min(320, display.height)
            config.sourceRect = CGRect(x: 0, y: 0, width: display.width, height: height)
            config.height = height
        }
        config.pixelFormat = kCVPixelFormatType_32BGRA
        // Do not downsample high-refresh displays to 30 Hz. ScreenCaptureKit
        // can still skip unchanged frames or drop samples under load.
        config.minimumFrameInterval = .zero
        let peak = NSScreen.main?.maximumFramesPerSecond ?? 0
        try JSONEncoder().encode(peak).write(to: directory.appendingPathComponent("display-hz.json"))
        config.showsCursor = false
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        let frames = CaptureFrames(directory: directory)
        let queue = DispatchQueue(label: "app.kestrel.motion.capture")
        try stream.addStreamOutput(frames, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        try Data().write(to: directory.appendingPathComponent("ready"))
        try await Task.sleep(for: .seconds(3))
        try await stream.stopCapture()
        let times = queue.sync { frames.times }
        try JSONEncoder().encode(times).write(to: directory.appendingPathComponent("timestamps.json"))
    }
}
