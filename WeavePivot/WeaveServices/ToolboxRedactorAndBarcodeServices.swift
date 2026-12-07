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

// MARK: - Offline Log & Text Privacy Redactor (`雾隐洗稿`, `TBX-P1-10`)

public enum ToolboxRedactCategory: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    case secrets
    case jwt
    case email
    case phone
    case ipv4
    case bankCard
    case customRegex

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .secrets: "toolbox.redact.cat.secrets"
        case .jwt: "toolbox.redact.cat.jwt"
        case .email: "toolbox.redact.cat.email"
        case .phone: "toolbox.redact.cat.phone"
        case .ipv4: "toolbox.redact.cat.ipv4"
        case .bankCard: "toolbox.redact.cat.bankCard"
        case .customRegex: "toolbox.redact.cat.custom"
        }
    }

    public var placeholderTag: String {
        switch self {
        case .secrets: "[REDACTED_SECRET]"
        case .jwt: "[REDACTED_JWT]"
        case .email: "[REDACTED_EMAIL]"
        case .phone: "[REDACTED_PHONE]"
        case .ipv4: "[REDACTED_IP]"
        case .bankCard: "[REDACTED_CARD]"
        case .customRegex: "[REDACTED_CUSTOM]"
        }
    }
}

public enum ToolboxRedactStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case taggedPlaceholder
    case maskedKeepEnds
    case solidBlocks

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .taggedPlaceholder: "toolbox.redact.style.tag"
        case .maskedKeepEnds: "toolbox.redact.style.mask"
        case .solidBlocks: "toolbox.redact.style.block"
        }
    }
}

public struct ToolboxTextRedactionResult: Equatable, Sendable {
    public let sanitizedText: String
    public let totalRedacted: Int
    public let countsByCategory: [ToolboxRedactCategory: Int]
}

public enum ToolboxTextRedactorService {
    private static let jwtRegex = try? NSRegularExpression(
        pattern: #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"#
    )
    private static let extraSecretRegex = try? NSRegularExpression(
        pattern: #"\b(?:(?:sk|pk|rk)[-_](?:live|test|proj|ant|api)?[-_]?[A-Za-z0-9_\-]{16,}|(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{18,}|AKIA[0-9A-Z]{16})\b"#,
        options: [.caseInsensitive]
    )
    private static let emailRegex = try? NSRegularExpression(
        pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#
    )
    private static let ipv4Regex = try? NSRegularExpression(
        pattern: #"\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b"#
    )
    private static let cardRegex = try? NSRegularExpression(
        pattern: #"\b(?:\d[ \-]?){13,19}\b"#
    )
    private static let phoneRegex = try? NSRegularExpression(
        pattern: #"(?:\+?\d{1,3}[\s\-]?)?(?:\(?\d{3}\)?[\s\-]?\d{3,4}[\s\-]?\d{4}|1[3-9]\d[\s\-]?\d{4}[\s\-]?\d{4})\b"#
    )

    private struct SpanMatch {
        let range: NSRange
        let category: ToolboxRedactCategory
        let priority: Int
    }

    public static func redact(
        _ input: String,
        categories: Set<ToolboxRedactCategory> = Set(ToolboxRedactCategory.allCases),
        style: ToolboxRedactStyle = .taggedPlaceholder,
        customPatterns: [String] = []
    ) -> ToolboxTextRedactionResult {
        guard !input.isEmpty, !categories.isEmpty else {
            return ToolboxTextRedactionResult(sanitizedText: input, totalRedacted: 0, countsByCategory: [:])
        }

        let ns = input as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        var rawMatches: [SpanMatch] = []

        if categories.contains(.jwt), let jwtRegex {
            for m in jwtRegex.matches(in: input, range: fullRange) {
                rawMatches.append(SpanMatch(range: m.range, category: .jwt, priority: 100))
            }
        }

        if categories.contains(.secrets) {
            for rule in SensitiveContentRule.builtInRules {
                guard let rx = try? NSRegularExpression(pattern: rule.pattern) else { continue }
                for m in rx.matches(in: input, range: fullRange) {
                    rawMatches.append(SpanMatch(range: m.range, category: .secrets, priority: 95))
                }
            }
            if let extraSecretRegex {
                for m in extraSecretRegex.matches(in: input, range: fullRange) {
                    let s = ns.substring(with: m.range)
                    if s.contains(where: \.isNumber) {
                        rawMatches.append(SpanMatch(range: m.range, category: .secrets, priority: 94))
                    }
                }
            }
        }

        if categories.contains(.customRegex) {
            for pattern in customPatterns {
                let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      !ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(trimmed),
                      let rx = try? NSRegularExpression(pattern: trimmed) else { continue }
                for m in rx.matches(in: input, range: fullRange) where m.range.length > 0 {
                    rawMatches.append(SpanMatch(range: m.range, category: .customRegex, priority: 90))
                }
            }
        }

        if categories.contains(.email), let emailRegex {
            for m in emailRegex.matches(in: input, range: fullRange) {
                rawMatches.append(SpanMatch(range: m.range, category: .email, priority: 80))
            }
        }

        if categories.contains(.bankCard), let cardRegex {
            for m in cardRegex.matches(in: input, range: fullRange) {
                let digits = ns.substring(with: m.range).filter(\.isNumber)
                if digits.count >= 13 && digits.count <= 19 && passesLuhn(digits) {
                    rawMatches.append(SpanMatch(range: m.range, category: .bankCard, priority: 75))
                }
            }
        }

        if categories.contains(.ipv4), let ipv4Regex {
            for m in ipv4Regex.matches(in: input, range: fullRange) {
                rawMatches.append(SpanMatch(range: m.range, category: .ipv4, priority: 70))
            }
        }

        if categories.contains(.phone), let phoneRegex {
            for m in phoneRegex.matches(in: input, range: fullRange) {
                let digits = ns.substring(with: m.range).filter(\.isNumber)
                if digits.count >= 10 && digits.count <= 15 {
                    rawMatches.append(SpanMatch(range: m.range, category: .phone, priority: 60))
                }
            }
        }

        // Resolve overlaps: higher priority, then longer match wins.
        let ordered = rawMatches.sorted { a, b in
            if a.priority != b.priority { return a.priority > b.priority }
            if a.range.length != b.range.length { return a.range.length > b.range.length }
            return a.range.location < b.range.location
        }
        var accepted: [SpanMatch] = []
        for cand in ordered {
            let overlaps = accepted.contains { NSIntersectionRange($0.range, cand.range).length > 0 }
            if !overlaps {
                accepted.append(cand)
            }
        }

        guard !accepted.isEmpty else {
            return ToolboxTextRedactionResult(sanitizedText: input, totalRedacted: 0, countsByCategory: [:])
        }

        var counts: [ToolboxRedactCategory: Int] = [:]
        let mutable = NSMutableString(string: input)
        // Replace from end to start so earlier NSRanges remain valid.
        for item in accepted.sorted(by: { $0.range.location > $1.range.location }) {
            let original = mutable.substring(with: item.range)
            let replacement = formatReplacement(original: original, category: item.category, style: style)
            mutable.replaceCharacters(in: item.range, with: replacement)
            counts[item.category, default: 0] += 1
        }

        return ToolboxTextRedactionResult(
            sanitizedText: mutable as String,
            totalRedacted: accepted.count,
            countsByCategory: counts
        )
    }

    private static func formatReplacement(
        original: String,
        category: ToolboxRedactCategory,
        style: ToolboxRedactStyle
    ) -> String {
        switch style {
        case .taggedPlaceholder:
            return category.placeholderTag
        case .solidBlocks:
            return String(repeating: "█", count: min(12, max(6, original.count / 2)))
        case .maskedKeepEnds:
            if original.count <= 6 { return "******" }
            let prefix = original.prefix(3)
            let suffix = original.suffix(2)
            return "\(prefix)***\(suffix)"
        }
    }

    private static func passesLuhn(_ digits: String) -> Bool {
        var sum = 0
        var shouldDouble = false
        for ch in digits.reversed() {
            guard let d = ch.wholeNumberValue else { return false }
            var v = d
            if shouldDouble {
                v *= 2
                if v > 9 { v -= 9 }
            }
            sum += v
            shouldDouble.toggle()
        }
        return sum > 0 && sum % 10 == 0
    }
}

// MARK: - QR & Barcode Generator / Offline Decoder (`TBX-P1-11`)

public enum ToolboxBarcodeSymbology: String, CaseIterable, Codable, Sendable, Identifiable {
    case qrCode
    case code128

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .qrCode: "QR Code"
        case .code128: "Code 128"
        }
    }
}

public enum ToolboxQRCorrectionLevel: String, CaseIterable, Codable, Sendable, Identifiable {
    case low = "L"
    case medium = "M"
    case quartile = "Q"
    case high = "H"

    public var id: String { rawValue }
}

public enum ToolboxBarcodeActionKind: Equatable, Sendable {
    case webURL(URL)
    case wifi(ssid: String)
    case plainText
}

public struct ToolboxDecodedBarcode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let payload: String
    public let symbology: String
    public let actionKind: ToolboxBarcodeActionKind

    public init(id: UUID = UUID(), payload: String, symbology: String) {
        self.id = id
        self.payload = payload
        self.symbology = symbology
        self.actionKind = Self.classify(payload)
    }

    public static func classify(_ payload: String) -> ToolboxBarcodeActionKind {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("WIFI:"), let range = trimmed.range(of: "S:") {
            let ssid = trimmed[range.upperBound...].prefix(while: { $0 != ";" })
            if !ssid.isEmpty { return .wifi(ssid: String(ssid)) }
        }
        if let url = AssetContextDetector.allowedExternalWebURL(from: trimmed) {
            return .webURL(url)
        }
        return .plainText
    }
}

public enum ToolboxBarcodeService {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    public static func buildWiFiPayload(
        ssid: String,
        password: String,
        security: String = "WPA",
        hidden: Bool = false
    ) -> String {
        func escapeWiFi(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ":", with: "\\:")
        }
        let sec = security.isEmpty ? "nopass" : security
        let hiddenFlag = hidden ? "true" : "false"
        return "WIFI:T:\(sec);S:\(escapeWiFi(ssid));P:\(escapeWiFi(password));H:\(hiddenFlag);;"
    }

    public static func generate(
        payload: String,
        symbology: ToolboxBarcodeSymbology = .qrCode,
        correctionLevel: ToolboxQRCorrectionLevel = .medium,
        foregroundHex: UInt32 = 0x102924,
        backgroundHex: UInt32 = 0xFFFFFF,
        pixelSize: Int = 512
    ) -> CGImage? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let filter: CIFilter?
        switch symbology {
        case .qrCode:
            guard let data = trimmed.data(using: .utf8),
                  let qr = CIFilter(name: "CIQRCodeGenerator") else { return nil }
            qr.setValue(data, forKey: "inputMessage")
            qr.setValue(correctionLevel.rawValue, forKey: "inputCorrectionLevel")
            filter = qr
        case .code128:
            guard let data = trimmed.data(using: .ascii) ?? trimmed.data(using: .utf8),
                  let bar = CIFilter(name: "CICode128BarcodeGenerator") else { return nil }
            bar.setValue(data, forKey: "inputMessage")
            bar.setValue(7.0, forKey: "inputQuietSpace")
            filter = bar
        }

        guard let rawOutput = filter?.outputImage,
              rawOutput.extent.width > 0, rawOutput.extent.height > 0 else {
            return nil
        }

        let fg = ciColor(hex: foregroundHex)
        let bg = ciColor(hex: backgroundHex)
        let colored: CIImage
        if let falseColor = CIFilter(name: "CIFalseColor") {
            falseColor.setValue(rawOutput, forKey: kCIInputImageKey)
            falseColor.setValue(fg, forKey: "inputColor0")
            falseColor.setValue(bg, forKey: "inputColor1")
            colored = falseColor.outputImage ?? rawOutput
        } else {
            colored = rawOutput
        }

        let targetPx = max(128, min(2048, pixelSize))
        let margin = max(16, targetPx / 16)
        let innerSpan = CGFloat(targetPx - margin * 2)
        let scaleX = innerSpan / colored.extent.width
        let scaleY = symbology == .qrCode ? scaleX : max(2.0, min(scaleX, CGFloat(targetPx / 3) / colored.extent.height))
        let scaledCI = colored.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
        guard let codeCG = sharedCIContext.createCGImage(scaledCI, from: scaledCI.extent) else { return nil }

        let outW = codeCG.width + margin * 2
        let outH = codeCG.height + margin * 2
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return codeCG
        }
        let br = CGFloat((backgroundHex >> 16) & 0xFF) / 255.0
        let bgG = CGFloat((backgroundHex >> 8) & 0xFF) / 255.0
        let bb = CGFloat(backgroundHex & 0xFF) / 255.0
        ctx.setFillColor(CGColor(srgbRed: br, green: bgG, blue: bb, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        ctx.interpolationQuality = .none
        ctx.draw(codeCG, in: CGRect(x: margin, y: margin, width: codeCG.width, height: codeCG.height))
        return ctx.makeImage()
    }

    public static func decode(in image: CGImage) async -> [ToolboxDecodedBarcode] {
        await Task.detached(priority: .userInitiated) {
            let req = VNDetectBarcodesRequest()
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try? handler.perform([req])
            return (req.results ?? []).compactMap { obs -> ToolboxDecodedBarcode? in
                guard let payload = obs.payloadStringValue, !payload.isEmpty else { return nil }
                return ToolboxDecodedBarcode(payload: payload, symbology: obs.symbology.rawValue)
            }
        }.value
    }

    private static func ciColor(hex: UInt32) -> CIColor {
        CIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}

