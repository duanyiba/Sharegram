import Foundation
import Vision
import ImageIO

let source = URL(fileURLWithPath: CommandLine.arguments[1])
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["zh-Hans", "en-US"]
request.usesLanguageCorrection = false
try VNImageRequestHandler(url: source).perform([request])
let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
let combined = lines.joined().replacingOccurrences(of: " ", with: "")
let passed = combined.contains("欢迎回来") && combined.contains("用户名") && combined.contains("登录")
let result: [String: Any] = ["ok": passed, "recognized_lines": lines, "check": "Simulator login screen Chinese rendering"]
let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
FileHandle.standardOutput.write(data)
if !passed { exit(1) }
