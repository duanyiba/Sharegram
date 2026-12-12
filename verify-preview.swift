import Foundation
import Vision
import ImageIO
import CoreGraphics
import CoreML

func failure(_ message: String) -> NSError {
    NSError(domain: "BridgeChatPreview", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

func errorRecord(_ error: Error) -> [String: Any] {
    let detail = error as NSError
    return ["domain": detail.domain, "code": detail.code, "message": detail.localizedDescription]
}

func emit(_ report: [String: Any], status: Int32) -> Int32 {
    do {
        let data = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data("\n".utf8))
        return status
    } catch {
        // Even a reporting problem must produce valid JSON and fail the check.
        FileHandle.standardOutput.write(Data("{\"ok\":false,\"error\":\"Could not encode OCR report\"}\n".utf8))
        return 2
    }
}

func verify() -> Int32 {
    let required = ["欢迎回来", "用户名", "登录"]
    let caseName = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "light"
    var report: [String: Any] = ["ok": false, "case": caseName, "required_text": required,
                               "recognized_lines": [String](), "missing_text": required,
                               "check": "Native simulator login Chinese rendering; visible text only"]
    var attempts = [[String: Any]]()
    var stage = "decode"
    do {
        guard CommandLine.arguments.count >= 2 else { throw failure("Usage: verify-preview.swift screenshot.png [case]") }
        let source = URL(fileURLWithPath: CommandLine.arguments[1])
        let options: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true,
                                       kCGImageSourceShouldAllowFloat: false]
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let decoded = CGImageSourceCreateImageAtIndex(imageSource, 0, options as CFDictionary) else {
            throw failure("ImageIO could not decode the screenshot.")
        }
        let width = decoded.width, height = decoded.height
        guard width > 0, height > 0, width <= 8192, height <= 16384, width * height <= 64_000_000 else {
            throw failure("Screenshot dimensions are outside the supported range.")
        }
        report["image_width"] = width
        report["image_height"] = height
        report["source_bits_per_component"] = decoded.bitsPerComponent
        report["source_bits_per_pixel"] = decoded.bitsPerPixel

        // Decode and draw once: Vision receives a fixed 8-bit sRGB RGBA bitmap,
        // not the PNG URL or its possibly extended-range/color-profile encoding.
        stage = "normalize"
        let bitmap = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space, bitmapInfo: bitmap) else {
            throw failure("Could not allocate the sRGB RGBA screenshot bitmap.")
        }
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(bounds)
        context.draw(decoded, in: bounds)
        guard let normalized = context.makeImage(), normalized.bitsPerComponent == 8,
              normalized.bitsPerPixel == 32 else { throw failure("Could not normalize the screenshot to RGBA8.") }
        report["normalization"] = "ImageIO decode -> opaque sRGB RGBA8 CGContext -> CGImage"

        // Retry only engine exceptions, on the exact same normalized pixels.
        // A successful OCR result with missing text fails immediately.
        var strategies: [(revision: Int, cpu: Bool)] = [
            (VNRecognizeTextRequest.defaultRevision, false),
            (VNRecognizeTextRequest.defaultRevision, true)
        ]
        if VNRecognizeTextRequest.defaultRevision != VNRecognizeTextRequestRevision3,
           VNRecognizeTextRequest.supportedRevisions.contains(VNRecognizeTextRequestRevision3) {
            strategies.append((VNRecognizeTextRequestRevision3, true))
        }
        stage = "recognize"
        for strategy in strategies {
            var attempt: [String: Any] = ["revision": strategy.revision, "cpu_only": strategy.cpu]
            do {
                let request = VNRecognizeTextRequest()
                request.revision = strategy.revision
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["zh-Hans", "en-US"]
                request.usesLanguageCorrection = false
                if strategy.cpu {
                    // Use the current compute-stage API, not deprecated usesCPUOnly.
                    if #available(macOS 14.0, *) {
                        let devices = try request.supportedComputeStageDevices
                        guard !devices.isEmpty else { throw failure("Vision exposes no compute stages for CPU fallback.") }
                        for (computeStage, candidates) in devices {
                            guard let cpu = candidates.first(where: { if case .cpu(_) = $0 { return true }; return false }) else {
                                throw failure("CPU execution is unavailable for a required Vision stage.")
                            }
                            request.setComputeDevice(cpu, for: computeStage)
                        }
                        attempt["cpu_stages"] = devices.count
                    } else {
                        throw failure("CPU fallback requires the macOS 14+ compute-stage API.")
                    }
                }
                try VNImageRequestHandler(cgImage: normalized, options: [:]).perform([request])
                let results = request.results ?? []
                let lines = results.compactMap { $0.topCandidates(1).first?.string }
                let combined = lines.joined().replacingOccurrences(of: " ", with: "")
                let missing = required.filter { !combined.contains($0) }
                let observations: [[String: Any]] = results.compactMap { observation in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    let box = observation.boundingBox
                    return ["text": candidate.string, "confidence": candidate.confidence,
                            "normalized_bounds": ["x": box.minX, "y": box.minY, "width": box.width, "height": box.height]]
                }
                let passed = missing.isEmpty && !combined.contains("\u{fffd}") && width >= 640 && height > width
                attempt["engine_completed"] = true
                attempts.append(attempt)
                report["ok"] = passed
                report["recognized_lines"] = lines
                report["missing_text"] = missing
                report["observations"] = observations
                report["attempts"] = attempts
                if !passed { report["error"] = "Required Chinese text or portrait image validation failed." }
                return emit(report, status: passed ? 0 : 1)
            } catch {
                attempt["engine_completed"] = false
                attempt["error"] = errorRecord(error)
                attempts.append(attempt)
            }
        }
        throw failure("All bounded Vision recognition attempts failed.")
    } catch {
        report["stage"] = stage
        report["attempts"] = attempts
        report["error"] = errorRecord(error)
        return emit(report, status: 2)
    }
}

exit(verify())
