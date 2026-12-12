import Foundation
import Vision
import ImageIO

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: verify-preview.swift screenshot.png [case]\n", stderr)
    exit(2)
}
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let caseName = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "light"
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["zh-Hans", "en-US"]
request.usesLanguageCorrection = false
try VNImageRequestHandler(url: source).perform([request])
let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
let combined = lines.joined().replacingOccurrences(of: " ", with: "")
let required = ["欢迎回来", "用户名", "登录"]
let missing = required.filter { !combined.contains($0) }
guard let image = CGImageSourceCreateWithURL(source as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int else {
    fputs("Could not read screenshot dimensions.\n", stderr)
    exit(2)
}
let observations: [[String: Any]] = (request.results ?? []).compactMap { observation in
    guard let candidate = observation.topCandidates(1).first else { return nil }
    let box = observation.boundingBox
    return ["text": candidate.string, "confidence": candidate.confidence,
            "normalized_bounds": ["x": box.minX, "y": box.minY, "width": box.width, "height": box.height]]
}
let passed = missing.isEmpty && !combined.contains("\u{fffd}") && width >= 640 && height > width
let result: [String: Any] = ["ok": passed, "case": caseName, "recognized_lines": lines,
                            "required_text": required, "missing_text": missing, "observations": observations,
                            "image_width": width, "image_height": height,
                            "check": "Native simulator login Chinese rendering; visible text only"]
let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(data)
if !passed { exit(1) }
