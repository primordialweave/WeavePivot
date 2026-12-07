import CoreGraphics
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Color Workbench: 6 Formats, WCAG 2.2 + APCA Contrast & OKLCH Ramp (`TBX-P1-12`)

public struct ToolboxColorContrastScore: Equatable, Sendable {
    public let wcagRatio: Double
    public let wcagGrade: String
    public let passesAA: Bool
    public let passesAAA: Bool
    public let passesAALarge: Bool
    /// APCA W3 lightness contrast `Lc` (`-108 ... +106`).
    public let apcaLc: Double
    public let passesAPCABody: Bool

    public var wcagFormatted: String {
        String(format: "%.2f:1", wcagRatio)
    }

    public var apcaFormatted: String {
        String(format: "Lc %.0f", abs(apcaLc))
    }
}

public struct ToolboxColorShadeStep: Identifiable, Equatable, Sendable {
    public let step: Int
    public let rgba: WeaveRGBA
    public let hex: String

    public var id: Int { step }
}

public enum ToolboxColorWorkbenchService {
    /// Parses `#RGB`, `#RRGGBB`, `#RRGGBBAA`, `rgb(...)`, `rgba(...)`, `hsl(...)`, `hsla(...)`, and `oklch(...)`.
    public static func parseColor(_ raw: String) -> WeaveRGBA? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. HEX / RGB(A) via shared AssetContextDetector
        if case .hexColor(_, let rgba) = AssetContextDetector.detect(in: trimmed) {
            return rgba
        }
        // Also allow bare 6-digit hex without '#'
        if trimmed.count == 6, trimmed.allSatisfy(\.isHexDigit), let val = UInt32(trimmed, radix: 16) {
            return WeaveRGBA(hex: val)
        }
        if let hsl = parseHSL(trimmed) { return hsl }
        if let oklch = parseOKLCH(trimmed) { return oklch }
        return nil
    }

    public static func allFormattedValues(for rgba: WeaveRGBA) -> [(option: ColorFormatOption, value: String)] {
        ColorFormatOption.allCases.map { opt in
            (opt, AssetContextDetector.formattedColor(rgba, as: opt))
        }
    }

    public static func contrast(foreground: WeaveRGBA, background: WeaveRGBA) -> ToolboxColorContrastScore {
        let ratio = foreground.contrastRatio(against: background)
        let grade: String
        if ratio >= 7.0 {
            grade = "AAA"
        } else if ratio >= 4.5 {
            grade = "AA"
        } else if ratio >= 3.0 {
            grade = "AA Large"
        } else {
            grade = "Fail"
        }
        let apca = computeAPCALc(text: foreground, background: background)
        return ToolboxColorContrastScore(
            wcagRatio: ratio,
            wcagGrade: grade,
            passesAA: ratio >= 4.5,
            passesAAA: ratio >= 7.0,
            passesAALarge: ratio >= 3.0,
            apcaLc: apca,
            passesAPCABody: abs(apca) >= 60.0
        )
    }

    /// Builds a 9-step perceptual lightness ramp (100...900) in OKLCH preserving hue & harmonious chroma.
    public static func generateShades(for base: WeaveRGBA) -> [ToolboxColorShadeStep] {
        let (_, baseC, baseH) = srgbToOKLCH(base)
        let targets: [(Int, Double, Double)] = [
            (100, 0.96, 0.25),
            (200, 0.89, 0.45),
            (300, 0.80, 0.72),
            (400, 0.70, 0.92),
            (500, 0.60, 1.00),
            (600, 0.50, 0.95),
            (700, 0.40, 0.85),
            (800, 0.30, 0.72),
            (900, 0.20, 0.55)
        ]
        return targets.map { step, l, cScale in
            let rgba = oklchToSRGB(L: l, C: baseC * cScale, H: baseH, alpha: 1.0)
            return ToolboxColorShadeStep(
                step: step,
                rgba: rgba,
                hex: AssetContextDetector.hexColorString(for: rgba)
            )
        }
    }

    private static func parseHSL(_ raw: String) -> WeaveRGBA? {
        let lower = raw.lowercased()
        guard (lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(")), lower.hasSuffix(")"),
              let open = lower.firstIndex(of: "("), let close = lower.lastIndex(of: ")") else {
            return nil
        }
        let body = String(lower[lower.index(after: open)..<close])
            .replacingOccurrences(of: "/", with: ",")
        let parts = body.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3 || parts.count == 4,
              let h = Double(parts[0].replacingOccurrences(of: "deg", with: "")),
              let sPct = Double(parts[1].replacingOccurrences(of: "%", with: "")),
              let lPct = Double(parts[2].replacingOccurrences(of: "%", with: "")) else {
            return nil
        }
        let alpha = parts.count == 4 ? (Double(parts[3]) ?? 1.0) : 1.0
        let s = min(1.0, max(0.0, sPct / 100.0))
        let l = min(1.0, max(0.0, lPct / 100.0))
        let hNorm = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let c = (1.0 - abs(2.0 * l - 1.0)) * s
        let x = c * (1.0 - abs((hNorm / 60.0).truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = l - c / 2.0
        let (r1, g1, b1): (Double, Double, Double) = switch hNorm {
        case 0..<60: (c, x, 0)
        case 60..<120: (x, c, 0)
        case 120..<180: (0, c, x)
        case 180..<240: (0, x, c)
        case 240..<300: (x, 0, c)
        default: (c, 0, x)
        }
        return makeRGBA(r: r1 + m, g: g1 + m, b: b1 + m, alpha: alpha)
    }

    private static func parseOKLCH(_ raw: String) -> WeaveRGBA? {
        let lower = raw.lowercased()
        guard lower.hasPrefix("oklch("), lower.hasSuffix(")"),
              let open = lower.firstIndex(of: "("), let close = lower.lastIndex(of: ")") else {
            return nil
        }
        let body = String(lower[lower.index(after: open)..<close])
            .replacingOccurrences(of: "/", with: " ")
        let parts = body.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        let lRaw = parts[0]
        let l: Double
        if lRaw.hasSuffix("%"), let pct = Double(lRaw.dropLast()) {
            l = pct / 100.0
        } else if let direct = Double(lRaw) {
            l = direct
        } else {
            return nil
        }
        guard let c = Double(parts[1]),
              let h = Double(parts[2].replacingOccurrences(of: "deg", with: "")) else {
            return nil
        }
        let alpha = parts.count == 4 ? (Double(parts[3]) ?? 1.0) : 1.0
        return oklchToSRGB(L: min(1.0, max(0.0, l)), C: max(0.0, c), H: h, alpha: alpha)
    }

    private static func srgbToOKLCH(_ rgba: WeaveRGBA) -> (L: Double, C: Double, H: Double) {
        func linearize(_ c: Double) -> Double {
            c <= 0.04045 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linearize(Double(rgba.red) / 255.0)
        let g = linearize(Double(rgba.green) / 255.0)
        let b = linearize(Double(rgba.blue) / 255.0)

        let l = cbrt(max(0.0, 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b))
        let m = cbrt(max(0.0, 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b))
        let s = cbrt(max(0.0, 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b))

        let bigL = min(1.0, max(0.0, 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s))
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let bLab = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let c = hypot(a, bLab)
        var h = atan2(bLab, a) * 180.0 / .pi
        if h < 0 { h += 360.0 }
        return (bigL, c, c < 0.0005 ? 0 : h)
    }

    private static func oklchToSRGB(L: Double, C: Double, H: Double, alpha: Double) -> WeaveRGBA {
        let rad = H * .pi / 180.0
        let a = C * cos(rad)
        let bLab = C * sin(rad)

        let l_ = L + 0.3963377774 * a + 0.2158037573 * bLab
        let m_ = L - 0.1055613458 * a - 0.0638541728 * bLab
        let s_ = L - 0.0894841775 * a - 1.2914855480 * bLab

        let l = l_ * l_ * l_
        let m = m_ * m_ * m_
        let s = s_ * s_ * s_

        let rLin = +4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let gLin = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let bLin = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s

        func delinearize(_ c: Double) -> Double {
            let clamped = min(1.0, max(0.0, c))
            return clamped <= 0.0031308 ? (12.92 * clamped) : (1.055 * pow(clamped, 1.0 / 2.4) - 0.055)
        }
        return makeRGBA(r: delinearize(rLin), g: delinearize(gLin), b: delinearize(bLin), alpha: alpha)
    }

    private static func makeRGBA(r: Double, g: Double, b: Double, alpha: Double) -> WeaveRGBA {
        let ri = UInt32(min(255, max(0, Int((r * 255.0).rounded()))))
        let gi = UInt32(min(255, max(0, Int((g * 255.0).rounded()))))
        let bi = UInt32(min(255, max(0, Int((b * 255.0).rounded()))))
        return WeaveRGBA(hex: (ri << 16) | (gi << 8) | bi, alpha: min(1.0, max(0.0, alpha)))
    }

    /// APCA-W3 0.0.98G-4g perceptual contrast formula (`Lc`).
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
