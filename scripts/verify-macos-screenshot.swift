import Darwin
import Foundation
import Vision

guard CommandLine.arguments.count >= 3 else {
    fputs("usage: verify-macos-screenshot.swift image expected-text [expected-text ...]\n", stderr)
    exit(2)
}

func normalisedText(_ text: String) -> String {
    text.localizedLowercase.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

let imageURL = URL(fileURLWithPath: CommandLine.arguments[1])
let expected = Array(CommandLine.arguments.dropFirst(2)).map(normalisedText)
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = true
try VNImageRequestHandler(url: imageURL).perform([request])

var recognizedText = (request.results ?? [])
    .compactMap { $0.topCandidates(1).first?.string }
    .joined(separator: "\n")
// Dense site settings screenshots can lose the entire column of small
// permission labels. Re-read only that column on the same captured frame.
if expected == ["permissions", "camera"], !normalisedText(recognizedText).contains("camera") {
    let reset = (request.results ?? []).filter {
        $0.topCandidates(1).first?.string.lowercased() == "reset permissions"
    }
    if reset.count == 1 {
        let anchor = reset[0].boundingBox
        let region = CGRect(x: anchor.minX - 4.6 * anchor.width, y: 0,
                            width: 4.1 * anchor.width, height: anchor.minY)
        let retry = VNRecognizeTextRequest()
        retry.recognitionLevel = .accurate
        retry.regionOfInterest = region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        try VNImageRequestHandler(url: imageURL).perform([retry])
        recognizedText += "\n" + (retry.results ?? []).compactMap {
            $0.topCandidates(1).first?.string
        }.joined(separator: "\n")
    }
}
let normalisedRecognition = normalisedText(recognizedText)
let missing = expected.filter { !normalisedRecognition.contains($0) }
guard missing.isEmpty else {
    fputs("Screenshot did not contain expected text: \(missing.joined(separator: ", "))\n", stderr)
    fputs("Recognised screenshot text (bounded):\n\(recognizedText.prefix(8_000))\n", stderr)
    exit(1)
}

print("Screenshot text verified: \(expected.joined(separator: ", "))")
