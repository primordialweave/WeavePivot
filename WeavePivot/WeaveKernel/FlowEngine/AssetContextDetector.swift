import Foundation
import ImageIO

/// Context-aware micro-action hints inferred from plain text or links (`灵犀上下文梭`, ADR-018 #5).
public enum AssetContextHint: Equatable, Sendable {
    case hexColor(normalized: String, rgba: WeaveRGBA)
    case prettyJSON(formatted: String)
    case webURL(URL)

    public var localizationKey: String {
        switch self {
        case .hexColor: "context.action.copySwiftUIColor"
        case .prettyJSON: "context.action.formatJSON"
        case .webURL: "context.action.openURL"
        }
    }

    public var colorHexValue: UInt32? {
        if case .hexColor(_, let rgba) = self { return rgba.hex }
        return nil
    }
}

/// Supported clipboard & capture color output formats (`CLP-07`, `CAP-P2-06`).
public enum ColorFormatOption: String, CaseIterable, Sendable, Identifiable {
    case hex
    case rgb
    case hsl
    case oklch
    case swiftUI
    case css

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .oklch: "OKLCH"
        case .swiftUI: "SwiftUI"
        case .css: "CSS"
        }
    }
}

/// Offline text statistics displayed in the inspector (`CLP-07`).
public struct TextStatistics: Equatable, Sendable {
    public let characterCount: Int
    public let wordCount: Int
    public let lineCount: Int

    public init(characterCount: Int, wordCount: Int, lineCount: Int) {
        self.characterCount = characterCount
        self.wordCount = wordCount
        self.lineCount = lineCount
    }
}

/// Header-only image pixel metadata decoded without loading full bitmaps (`CLP-07`).
public struct ImageMetadata: Equatable, Sendable {
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let formatLabel: String

    public init(pixelWidth: Int, pixelHeight: Int, formatLabel: String) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.formatLabel = formatLabel
    }

    public var summaryLabel: String {
        "\(pixelWidth) × \(pixelHeight) · \(formatLabel)"
    }
}

/// Lightweight 100% offline Foundation text transformations (`CLP-09`).
public enum TextTransformKind: String, CaseIterable, Sendable, Identifiable {
    case trimWhitespace
    case collapseNewlines
    case uppercase
    case lowercase
    case camelCase
    case urlEncode
    case urlDecode
    case base64Encode
    case base64Decode
    case jsonPretty
    case jsonMinify
    case stripMarkdown

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .trimWhitespace: "clipboard.transform.trim"
        case .collapseNewlines: "clipboard.transform.collapseLines"
        case .uppercase: "clipboard.transform.uppercase"
        case .lowercase: "clipboard.transform.lowercase"
        case .camelCase: "clipboard.transform.camelCase"
        case .urlEncode: "clipboard.transform.urlEncode"
        case .urlDecode: "clipboard.transform.urlDecode"
        case .base64Encode: "clipboard.transform.base64Encode"
        case .base64Decode: "clipboard.transform.base64Decode"
        case .jsonPretty: "clipboard.transform.jsonPretty"
        case .jsonMinify: "clipboard.transform.jsonMinify"
        case .stripMarkdown: "clipboard.transform.stripMarkdown"
        }
    }

    public var iconName: String {
        switch self {
        case .trimWhitespace: "textClean"
        case .collapseNewlines: "compactLines"
        case .uppercase: "textUppercase"
        case .lowercase: "textLowercase"
        case .camelCase: "textCamelCase"
        case .urlEncode: "urlEncode"
        case .urlDecode: "urlDecode"
        case .base64Encode: "base64"
        case .base64Decode: "base64Decode"
        case .jsonPretty: "jsonBraces"
        case .jsonMinify: "minifyCode"
        case .stripMarkdown: "fileMarkdown"
        }
    }
}

/// Pure Foundation detector, metadata analyzer, and offline text transformer (zero network calls).
public enum AssetContextDetector {
    public static let maxJSONInspectionBytes = 65_536

    public static func detect(in rawText: String) -> AssetContextHint? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let colorResult = parseColor(trimmed) {
            return .hexColor(normalized: colorResult.normalized, rgba: colorResult.rgba)
        }

        if let formatted = prettyPrintJSON(trimmed) {
            return .prettyJSON(formatted: formatted)
        }

        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           url.host != nil {
            return .webURL(url)
        }

        return nil
    }

    // MARK: - Rich Color Formatting (`CLP-07`)

    public static func formattedColor(_ rgba: WeaveRGBA, as option: ColorFormatOption) -> String {
        switch option {
        case .hex:
            return hexColorString(for: rgba)
        case .rgb:
            return rgbColorString(for: rgba)
        case .hsl:
            return hslColorString(for: rgba)
        case .oklch:
            return oklchColorString(for: rgba)
        case .swiftUI:
            return swiftUIColorSnippet(for: rgba)
        case .css:
            return "color: \(hexColorString(for: rgba));"
        }
    }

    public static func hexColorString(for rgba: WeaveRGBA) -> String {
        if rgba.alpha < 0.999 {
            let a = Int((min(1, max(0, rgba.alpha)) * 255.0).rounded())
            return String(format: "#%02X%02X%02X%02X", rgba.red, rgba.green, rgba.blue, a)
        }
        return String(format: "#%02X%02X%02X", rgba.red, rgba.green, rgba.blue)
    }

    public static func rgbColorString(for rgba: WeaveRGBA) -> String {
        if rgba.alpha < 0.999 {
            return String(format: "rgba(%d, %d, %d, %.2f)", rgba.red, rgba.green, rgba.blue, rgba.alpha)
        }
        return "rgb(\(rgba.red), \(rgba.green), \(rgba.blue))"
    }

    public static func hslColorString(for rgba: WeaveRGBA) -> String {
        let r = Double(rgba.red) / 255.0
        let g = Double(rgba.green) / 255.0
        let b = Double(rgba.blue) / 255.0
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC
        let l = (maxC + minC) / 2.0

        var h = 0.0
        var s = 0.0
        if delta > 1e-6 {
            s = delta / (1.0 - abs(2.0 * l - 1.0))
            if maxC == r {
                h = 60.0 * (((g - b) / delta).truncatingRemainder(dividingBy: 6.0))
            } else if maxC == g {
                h = 60.0 * (((b - r) / delta) + 2.0)
            } else {
                h = 60.0 * (((r - g) / delta) + 4.0)
            }
            if h < 0 { h += 360.0 }
        }
        let hDeg = Int(h.rounded()) % 360
        let sPct = Int((s * 100.0).rounded())
        let lPct = Int((l * 100.0).rounded())
        if rgba.alpha < 0.999 {
            return String(format: "hsla(%d, %d%%, %d%%, %.2f)", hDeg, sPct, lPct, rgba.alpha)
        }
        return "hsl(\(hDeg), \(sPct)%, \(lPct)%)"
    }

    public static func oklchColorString(for rgba: WeaveRGBA) -> String {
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
        let lPct = String(format: "%.1f%%", bigL * 100.0)
        let cStr = String(format: "%.3f", c)
        let hStr = String(format: "%.1f", c < 0.0005 ? 0.0 : h)
        if rgba.alpha < 0.999 {
            return String(format: "oklch(%@ %@ %@ / %.2f)", lPct, cStr, hStr, rgba.alpha)
        }
        return "oklch(\(lPct) \(cStr) \(hStr))"
    }

    public static func swiftUIColorSnippet(for rgba: WeaveRGBA) -> String {
        let r = Double(rgba.red) / 255.0
        let g = Double(rgba.green) / 255.0
        let b = Double(rgba.blue) / 255.0
        if rgba.alpha < 0.999 {
            return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f, opacity: %.2f)", r, g, b, rgba.alpha)
        }
        return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b)
    }

    // MARK: - Rich Text & Image Metadata (`CLP-07`)

    public static func textStatistics(for text: String) -> TextStatistics {
        let charCount = text.count
        guard !text.isEmpty else {
            return TextStatistics(characterCount: 0, wordCount: 0, lineCount: 0)
        }
        let lineCount = text.components(separatedBy: .newlines).count
        var wordCount = 0
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords, .localized]) { _, _, _, _ in
            wordCount += 1
        }
        return TextStatistics(characterCount: charCount, wordCount: wordCount, lineCount: lineCount)
    }

    public static func imageMetadata(from data: Data, fileExtension: String) -> ImageMetadata? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? NSNumber,
              let height = props[kCGImagePropertyPixelHeight] as? NSNumber,
              width.intValue > 0, height.intValue > 0 else {
            return nil
        }
        let cleanExt = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ".")).uppercased()
        let label = cleanExt.isEmpty ? "IMG" : cleanExt
        return ImageMetadata(pixelWidth: width.intValue, pixelHeight: height.intValue, formatLabel: label)
    }

    // MARK: - Lightweight Offline Text Transformations (`CLP-09`)

    public static func transform(_ text: String, using kind: TextTransformKind) -> String? {
        switch kind {
        case .trimWhitespace:
            return text.trimmingCharacters(in: .whitespacesAndNewlines)

        case .collapseNewlines:
            let normalized = text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            let pieces = normalized
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            return pieces.joined(separator: " ")

        case .uppercase:
            return text.uppercased()

        case .lowercase:
            return text.lowercased()

        case .camelCase:
            let tokens = text
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            guard !tokens.isEmpty else { return nil }
            let head = tokens[0].lowercased()
            let tail = tokens.dropFirst().map { token -> String in
                guard let first = token.first else { return "" }
                return String(first).uppercased() + token.dropFirst().lowercased()
            }
            return ([head] + tail).joined()

        case .urlEncode:
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "+&=?/#")
            return text.addingPercentEncoding(withAllowedCharacters: allowed)

        case .urlDecode:
            return text.removingPercentEncoding

        case .base64Encode:
            return Data(text.utf8).base64EncodedString()

        case .base64Decode:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let decoded = Data(base64Encoded: trimmed, options: [.ignoreUnknownCharacters]),
                  let utf8 = String(data: decoded, encoding: .utf8) else {
                return nil
            }
            return utf8

        case .jsonPretty:
            return prettyPrintJSON(text.trimmingCharacters(in: .whitespacesAndNewlines))

        case .jsonMinify:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.utf8.count <= maxJSONInspectionBytes,
                  let data = trimmed.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data, options: []),
                  JSONSerialization.isValidJSONObject(object),
                  let compact = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
                  let result = String(data: compact, encoding: .utf8) else {
                return nil
            }
            return result

        case .stripMarkdown:
            var output = text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
            // Fenced code markers
            output = output.replacingOccurrences(of: "(?m)^```[^\\n]*\\n?", with: "", options: .regularExpression)
            // Headings, blockquotes, list markers
            output = output.replacingOccurrences(of: "(?m)^\\s{0,3}#{1,6}\\s+", with: "", options: .regularExpression)
            output = output.replacingOccurrences(of: "(?m)^\\s*>\\s?", with: "", options: .regularExpression)
            output = output.replacingOccurrences(of: "(?m)^\\s*[-*+]\\s+", with: "", options: .regularExpression)
            // Images ![alt](url) -> alt, Links [label](url) -> label
            output = output.replacingOccurrences(of: "!\\[([^\\]]*)\\]\\([^)]+\\)", with: "$1", options: .regularExpression)
            output = output.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^)]+\\)", with: "$1", options: .regularExpression)
            // Bold, italic, strikethrough, inline code
            for pattern in ["\\*\\*([^*]+)\\*\\*", "__([^_]+)__", "~~([^~]+)~~", "`([^`]+)`", "\\*([^*]+)\\*", "_([^_]+)_"] {
                output = output.replacingOccurrences(of: pattern, with: "$1", options: .regularExpression)
            }
            return output.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    public static func applicableTransforms(for text: String) -> [TextTransformKind] {
        TextTransformKind.allCases.filter { kind in
            switch kind {
            case .jsonPretty, .jsonMinify, .base64Decode:
                return transform(text, using: kind) != nil
            default:
                return true
            }
        }
    }

    // MARK: - Private Parsers

    private static func prettyPrintJSON(_ trimmed: String) -> String? {
        guard ((trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) ||
               (trimmed.hasPrefix("[") && trimmed.hasSuffix("]"))),
              trimmed.utf8.count <= maxJSONInspectionBytes,
              let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              JSONSerialization.isValidJSONObject(object),
              let formattedData = try? JSONSerialization.data(
                  withJSONObject: object,
                  options: [.prettyPrinted, .sortedKeys]
              ),
              let formatted = String(data: formattedData, encoding: .utf8) else {
            return nil
        }
        return formatted
    }

    private static func parseColor(_ text: String) -> (normalized: String, rgba: WeaveRGBA)? {
        if let hex = parseHexColor(text) { return hex }
        return parseRGBFunctionColor(text)
    }

    private static func parseHexColor(_ text: String) -> (normalized: String, rgba: WeaveRGBA)? {
        guard text.hasPrefix("#") else { return nil }
        let hexBody = String(text.dropFirst())
        guard hexBody.allSatisfy(\.isHexDigit) else { return nil }

        if hexBody.count == 3 {
            let expanded = hexBody.map { "\($0)\($0)" }.joined().uppercased()
            guard let value = UInt32(expanded, radix: 16) else { return nil }
            return ("#\(expanded)", WeaveRGBA(hex: value))
        }
        if hexBody.count == 6 {
            let normalized = hexBody.uppercased()
            guard let value = UInt32(normalized, radix: 16) else { return nil }
            return ("#\(normalized)", WeaveRGBA(hex: value))
        }
        if hexBody.count == 8 {
            let normalized = hexBody.uppercased()
            let rgbPart = String(normalized.prefix(6))
            let alphaPart = String(normalized.suffix(2))
            guard let rgbValue = UInt32(rgbPart, radix: 16),
                  let alphaByte = UInt32(alphaPart, radix: 16) else { return nil }
            let alpha = Double(alphaByte) / 255.0
            return ("#\(normalized)", WeaveRGBA(hex: rgbValue, alpha: alpha))
        }
        return nil
    }

    private static func parseRGBFunctionColor(_ text: String) -> (normalized: String, rgba: WeaveRGBA)? {
        let lower = text.lowercased()
        guard (lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(")), lower.hasSuffix(")") else {
            return nil
        }
        guard let open = lower.firstIndex(of: "("), let close = lower.lastIndex(of: ")") else {
            return nil
        }
        let body = lower[lower.index(after: open)..<close]
        let parts = body
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 3 || parts.count == 4,
              let r = Int(parts[0]), (0...255).contains(r),
              let g = Int(parts[1]), (0...255).contains(g),
              let b = Int(parts[2]), (0...255).contains(b) else {
            return nil
        }
        let alpha: Double
        if parts.count == 4 {
            guard let a = Double(parts[3]), (0.0...1.0).contains(a) else { return nil }
            alpha = a
        } else {
            alpha = 1.0
        }
        let rgbHex = (UInt32(r) << 16) | (UInt32(g) << 8) | UInt32(b)
        let rgba = WeaveRGBA(hex: rgbHex, alpha: alpha)
        return (hexColorString(for: rgba), rgba)
    }
}
