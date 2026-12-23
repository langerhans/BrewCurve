import CoreGraphics
import Foundation
import ImageIO

/// The color that stands for a bag: the strongest one in its photo. Mirrors android/app …/analysis/BeanColor.kt.
enum BeanColor {
    /// 0xRRGGBB from RGBA pixels, nil for a photo without real color (a white, grey or black bag).
    /// The middle counts more than the rim, where the table is. Kept bright enough for both appearances.
    static func prominent(rgba: [UInt8], width: Int, height: Int) -> UInt32? {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return nil }
        let bins = 24
        var weights = [Double](repeating: 0, count: bins)
        var sums = [(h: Double, s: Double, v: Double)](repeating: (0, 0, 0), count: bins)
        for y in 0..<height {
            for x in 0..<width {
                let at = (y * width + x) * 4
                let color = hsv(Double(rgba[at]) / 255, Double(rgba[at + 1]) / 255, Double(rgba[at + 2]) / 255)
                guard color.s >= 0.25, color.v >= 0.15 else { continue }
                let dx = (Double(x) + 0.5) / Double(width) * 2 - 1, dy = (Double(y) + 0.5) / Double(height) * 2 - 1
                let middle = max(0.1, 1 - (dx * dx + dy * dy) * 0.6)
                let weight = color.s * color.s * color.v * middle
                let bin = min(Int(color.h * Double(bins)), bins - 1)
                weights[bin] += weight
                sums[bin].h += color.h * weight
                sums[bin].s += color.s * weight
                sums[bin].v += color.v * weight
            }
        }
        guard weights.reduce(0, +) / Double(width * height) >= 0.015 else { return nil }
        // Neighbouring hues belong together: a red bag lies on both sides of a border.
        func strength(_ bin: Int) -> Double { weights[bin] + 0.5 * (weights[(bin + 1) % bins] + weights[(bin + bins - 1) % bins]) }
        guard let best = (0..<bins).filter({ weights[$0] > 0 }).max(by: { strength($0) < strength($1) }) else { return nil }
        let total = weights[best]
        return hex(h: sums[best].h / total, s: min(max(sums[best].s / total, 0.45), 0.85), v: min(max(sums[best].v / total, 0.62), 0.92))
    }

    /// Of an encoded photo, looked at very small.
    static func prominent(photo: Data) -> UInt32? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 40]
        guard let source = CGImageSourceCreateWithData(photo as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? prominent(rgba: pixels, width: width, height: height) : nil
    }

    private static func hsv(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, v: Double) {
        let high = max(r, g, b), low = min(r, g, b), span = high - low
        guard span > 0 else { return (0, 0, high) }
        var hue: Double
        if high == r { hue = (g - b) / span } else if high == g { hue = (b - r) / span + 2 } else { hue = (r - g) / span + 4 }
        if hue < 0 { hue += 6 }
        return (hue / 6, span / high, high)
    }

    private static func hex(h: Double, s: Double, v: Double) -> UInt32 {
        func channel(_ offset: Double) -> UInt32 {
            let k = (offset + h * 6).truncatingRemainder(dividingBy: 6)
            return UInt32(((v - v * s * max(0, min(k, 4 - k, 1))) * 255).rounded())
        }
        return channel(5) << 16 | channel(3) << 8 | channel(1)
    }
}
