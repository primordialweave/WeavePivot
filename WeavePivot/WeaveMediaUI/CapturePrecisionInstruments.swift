import CoreGraphics
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Perceived OKLCH color coordinates derived from sRGB (`CAP-P2-06`).
public struct WeaveOKLCH: Equatable, Sendable {
    /// Perceptual lightness `0.0...1.0` (displayed as `0%...100%`).
    public let lightness: Double
    /// Chroma `>= 0.0`.
    public let chroma: Double
    /// Hue angle in degrees `0.0..<360.0`.
    public let hueDegrees: Double
    public let alpha: Double

    public init(lightness: Double, chroma: Double, hueDegrees: Double, alpha: Double = 1.0) {
        self.lightness = min(1.0, max(0.0, lightness))
        self.chroma = max(0.0, chroma)
        let wrapped = hueDegrees.truncatingRemainder(dividingBy: 360.0)
        self.hueDegrees = wrapped < 0 ? wrapped + 360.0 : wrapped
        self.alpha = min(1.0, max(0.0, alpha))
    }

    public var cssString: String {
        let lPct = String(format: "%.1f%%", lightness * 100.0)
        let cVal = String(format: "%.3f", chroma)
        let hVal = String(format: "%.1f", chroma < 0.0005 ? 0.0 : hueDegrees)
        if alpha < 0.999 {
            return String(format: "oklch(%@ %@ %@ / %.2f)", lPct, cVal, hVal, alpha)
        }
        return "oklch(\(lPct) \(cVal) \(hVal))"
    }

    /// Exact Björn Ottosson sRGB → Linear sRGB → OKLab → OKLCH conversion.
    public static func from(rgba: WeaveRGBA) -> WeaveOKLCH {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.04045 ? (channel / 12.92) : pow((channel + 0.055) / 1.055, 2.4)
        }
        let r = linearize(Double(rgba.red) / 255.0)
        let g = linearize(Double(rgba.green) / 255.0)
        let b = linearize(Double(rgba.blue) / 255.0)

        let l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
        let m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
        let s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b

        let lCbrt = cbrt(max(0.0, l))
        let mCbrt = cbrt(max(0.0, m))
        let sCbrt = cbrt(max(0.0, s))

        let bigL = 0.2104542553 * lCbrt + 0.7936177850 * mCbrt - 0.0040720468 * sCbrt
        let a = 1.9779984951 * lCbrt - 2.4285922050 * mCbrt + 0.4505937099 * sCbrt
        let bLab = 0.0259040371 * lCbrt + 0.7827717662 * mCbrt - 0.8086757660 * sCbrt

        let c = hypot(a, bLab)
        var h = atan2(bLab, a) * 180.0 / .pi
        if h < 0 { h += 360.0 }
        return WeaveOKLCH(lightness: bigL, chroma: c, hueDegrees: c < 0.0005 ? 0 : h, alpha: rgba.alpha)
    }
}

/// WCAG 2.2 compliance tier (`CAP-P2-06`).
public enum WeaveWCAGGrade: String, Equatable, Sendable {
    case aaa = "AAA"
    case aa = "AA"
    case aaLarge = "AA Large"
    case fail = "Fail"
}

/// Combined WCAG 2.2 + APCA W3 perceptual contrast report between foreground & background sRGB colors (`CAP-P2-06`).
public struct CaptureContrastReport: Equatable, Sendable {
    public let foreground: WeaveRGBA
    public let background: WeaveRGBA
    /// Standard WCAG 2.2 contrast ratio (`1.0 ... 21.0`).
    public let wcagRatio: Double
    public let wcagGrade: WeaveWCAGGrade
    /// APCA W3 lightness contrast `Lc` (`-108 ... +106`; positive = dark text on light bg, negative = light text on dark bg).
    public let apcaLc: Double

    public var wcagSummary: String {
        String(format: "%.2f:1 · %@", wcagRatio, wcagGrade.rawValue)
    }

    public var apcaSummary: String {
        String(format: "Lc %.0f", abs(apcaLc))
    }

    public var passesAPCABodyText: Bool {
        abs(apcaLc) >= 60.0
    }
}

/// Pure WCAG 2.2 + APCA W3 contrast calculator (`CAP-P2-06`).
public enum CaptureContrastAnalyzer {
    public static func analyze(foreground: WeaveRGBA, background: WeaveRGBA) -> CaptureContrastReport {
        let ratio = foreground.contrastRatio(against: background)
        let grade: WeaveWCAGGrade
        if ratio >= 7.0 {
            grade = .aaa
        } else if ratio >= 4.5 {
            grade = .aa
        } else if ratio >= 3.0 {
            grade = .aaLarge
        } else {
            grade = .fail
        }

        let apca = computeAPCALc(text: foreground, background: background)
        return CaptureContrastReport(
            foreground: foreground,
            background: background,
            wcagRatio: ratio,
            wcagGrade: grade,
            apcaLc: apca
        )
    }

    /// APCA-W3 0.0.98G-4g standard formula for perceptual readability contrast (`Lc`).
    private static func computeAPCALc(text: WeaveRGBA, background: WeaveRGBA) -> Double {
        func yAPCA(_ c: WeaveRGBA) -> Double {
            let r = pow(Double(c.red) / 255.0, 2.4)
            let g = pow(Double(c.green) / 255.0, 2.4)
            let b = pow(Double(c.blue) / 255.0, 2.4)
            var y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
            if y < 0.022 {
                y += pow(0.022 - y, 1.414)
            }
            return y
        }
        let yTxt = yAPCA(text)
        let yBg = yAPCA(background)
        if abs(yBg - yTxt) < 0.0005 { return 0.0 }

        let sapc: Double
        if yBg > yTxt {
            sapc = (pow(yBg, 0.56) - pow(yTxt, 0.57)) * 1.14
            return sapc < 0.1 ? 0.0 : (sapc - 0.027) * 100.0
        } else {
            sapc = (pow(yBg, 0.65) - pow(yTxt, 0.62)) * 1.14
            return sapc > -0.1 ? 0.0 : (sapc + 0.027) * 100.0
        }
    }
}

/// Result of 4-way automatic UI edge probing from a seed pixel (`CAP-P2-06`).
public struct CapturePixelRulerMeasurement: Equatable, Sendable {
    public let seedPixel: CGPoint
    public let leftEdgeX: Int
    public let rightEdgeX: Int
    public let topEdgeY: Int
    public let bottomEdgeY: Int
    public let imageWidth: Int
    public let imageHeight: Int

    public var widthPixels: Int { max(1, rightEdgeX - leftEdgeX) }
    public var heightPixels: Int { max(1, bottomEdgeY - topEdgeY) }

    public var normalizedRect: CGRect {
        let w = max(1.0, CGFloat(imageWidth))
        let h = max(1.0, CGFloat(imageHeight))
        return CGRect(
            x: CGFloat(leftEdgeX) / w,
            y: CGFloat(topEdgeY) / h,
            width: CGFloat(widthPixels) / w,
            height: CGFloat(heightPixels) / h
        )
    }

    public var label: String {
        "\(widthPixels) × \(heightPixels) px"
    }
}

/// Precision pixel sampler (single pixel, darkest text pixel in 9×9 neighborhood, and 4-way UI edge ruler) (`CAP-P2-06`).
public enum CapturePrecisionInstrumentEngine {
    /// Samples exact RGBA at a normalized top-left point (`0...1`).
    public static func sampleRGBA(
        in image: CGImage,
        normalizedPoint: CGPoint,
        preferDarkestTextPixel: Bool = false
    ) -> WeaveRGBA? {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0 else { return nil }
        let cx = max(0, min(w - 1, Int((normalizedPoint.x * CGFloat(w)).rounded())))
        let cy = max(0, min(h - 1, Int((normalizedPoint.y * CGFloat(h)).rounded())))

        let radius = preferDarkestTextPixel ? 4 : 0
        let x0 = max(0, cx - radius)
        let y0 = max(0, cy - radius)
        let rw = min(w - x0, radius * 2 + 1)
        let rh = min(h - y0, radius * 2 + 1)
        guard let patch = image.cropping(to: CGRect(x: x0, y: y0, width: rw, height: rh)) else { return nil }
        var bytes = [UInt8](repeating: 0, count: rw * rh * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ok: Bool = bytes.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base, width: rw, height: rh, bitsPerComponent: 8, bytesPerRow: rw * 4,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            ctx.draw(patch, in: CGRect(x: 0, y: 0, width: rw, height: rh))
            return true
        }
        guard ok else { return nil }

        func makeRGBA(at offset: Int) -> WeaveRGBA {
            let a = bytes[offset + 3]
            let r: UInt32
            let g: UInt32
            let b: UInt32
            if a > 0 && a < 255 {
                let scale = 255.0 / Double(a)
                r = UInt32(min(255, Int((Double(bytes[offset]) * scale).rounded())))
                g = UInt32(min(255, Int((Double(bytes[offset + 1]) * scale).rounded())))
                b = UInt32(min(255, Int((Double(bytes[offset + 2]) * scale).rounded())))
            } else {
                r = UInt32(bytes[offset])
                g = UInt32(bytes[offset + 1])
                b = UInt32(bytes[offset + 2])
            }
            let hex = (r << 16) | (g << 8) | b
            return WeaveRGBA(hex: hex, alpha: Double(a) / 255.0)
        }

        if !preferDarkestTextPixel {
            return makeRGBA(at: 0)
        }

        // Pick the pixel with lowest luminance in the 9×9 window (like Shottr `⇧C` for anti-aliased glyph cores).
        var bestIdx = 0
        var lowestLum = Double.greatestFiniteMagnitude
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let lum = 0.2126 * Double(bytes[i]) + 0.7152 * Double(bytes[i + 1]) + 0.0722 * Double(bytes[i + 2])
            if lum < lowestLum {
                lowestLum = lum
                bestIdx = i
            }
        }
        return makeRGBA(at: bestIdx)
    }

    /// Probes outward in all 4 cardinal directions from `normalizedSeed` until hitting a color boundary (`colorDeltaThreshold`).
    public static func measureFourWayRuler(
        in image: CGImage,
        normalizedSeed: CGPoint,
        colorDeltaThreshold: Int = 28
    ) -> CapturePixelRulerMeasurement? {
        let w = image.width
        let h = image.height
        guard w >= 4, h >= 4 else { return nil }

        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: h * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let rendered: Bool = buffer.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard rendered else { return nil }

        let sx = max(0, min(w - 1, Int((normalizedSeed.x * CGFloat(w)).rounded())))
        let sy = max(0, min(h - 1, Int((normalizedSeed.y * CGFloat(h)).rounded())))

        func pixelDelta(_ x1: Int, _ y1: Int, _ x2: Int, _ y2: Int) -> Int {
            let i1 = y1 * bytesPerRow + x1 * 4
            let i2 = y2 * bytesPerRow + x2 * 4
            let dr = abs(Int(buffer[i1]) - Int(buffer[i2]))
            let dg = abs(Int(buffer[i1 + 1]) - Int(buffer[i2 + 1]))
            let db = abs(Int(buffer[i1 + 2]) - Int(buffer[i2 + 2]))
            return max(dr, max(dg, db))
        }

        var leftX = sx
        while leftX > 0 {
            if pixelDelta(sx, sy, leftX - 1, sy) >= colorDeltaThreshold { break }
            leftX -= 1
        }
        var rightX = sx
        while rightX < w - 1 {
            if pixelDelta(sx, sy, rightX + 1, sy) >= colorDeltaThreshold { break }
            rightX += 1
        }
        var topY = sy
        while topY > 0 {
            if pixelDelta(sx, sy, sx, topY - 1) >= colorDeltaThreshold { break }
            topY -= 1
        }
        var bottomY = sy
        while bottomY < h - 1 {
            if pixelDelta(sx, sy, sx, bottomY + 1) >= colorDeltaThreshold { break }
            bottomY += 1
        }

        return CapturePixelRulerMeasurement(
            seedPixel: CGPoint(x: sx, y: sy),
            leftEdgeX: leftX,
            rightEdgeX: rightX + 1,
            topEdgeY: topY,
            bottomEdgeY: bottomY + 1,
            imageWidth: w,
            imageHeight: h
        )
    }
}
