import Foundation
import CoreGraphics
import ImageIO

// simctl may return before SwiftUI paints its first frame. Exclude the system
// status bar and home indicator when checking a captured app screenshot.
let url = URL(fileURLWithPath: CommandLine.arguments[1])
guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { exit(1) }
let width = 360, height = 720
guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                              bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let buffer = context.data?.assumingMemoryBound(to: UInt8.self) else { exit(1) }
context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
var ink = 0, paper = 0, accent = 0
for pixel in (width * 86)..<(width * 634) {
    let i = pixel * 4
    let low = min(buffer[i], buffer[i + 1], buffer[i + 2])
    let high = max(buffer[i], buffer[i + 1], buffer[i + 2])
    if high < 135 { ink += 1 }
    if low > 175 { paper += 1 }
    if high - low > 84 { accent += 1 }
}
guard ink >= 55, paper >= 55, accent >= 60 else { exit(1) }
