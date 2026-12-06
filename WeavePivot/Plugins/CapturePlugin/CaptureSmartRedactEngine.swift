import CoreGraphics
import Foundation
import Vision
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI

/// Redaction craft styles supported by Jade Smart Redact (`CAP-P2-01`).
public enum CaptureRedactionStyle: String, CaseIterable, Codable, Sendable, Equatable {
    /// Solid deep obsidian bar (zero pixel leakage).
    case solidObsidian
    /// Cryptographically jittered block pixelation (irreversible).
    case secureMosaic
    /// True Gaussian blur redaction.
    case gaussianBlur
    /// Perimeter-sampled background infill erase (lifts text cleanly into surrounding background).
    case seamlessErase

    public var annotationTool: CaptureAnnotationTool {
        switch self {
        case .solidObsidian: .solidRedact
        case .secureMosaic: .mosaic
        case .gaussianBlur: .blur
        case .seamlessErase: .seamlessErase
        }
    }
}

/// Categories detected offline by Jade Smart Redact (`CAP-P2-01`).
public enum CaptureRedactionCategory: String, CaseIterable, Codable, Sendable, Equatable {
    case secretToken
    case email
    case phoneNumber
    case ipAddress
    case bankCard
    case face

    public var localizationKey: String {
        switch self {
        case .secretToken: "capture.redact.category.secret"
        case .email: "capture.redact.category.email"
        case .phoneNumber: "capture.redact.category.phone"
        case .ipAddress: "capture.redact.category.ip"
        case .bankCard: "capture.redact.category.card"
        case .face: "capture.redact.category.face"
        }
    }
}

/// Reviewable candidate produced by offline PII / secret / face scanning (`CAP-P2-01`).
/// Raw secret text is NEVER stored verbatim — only a masked preview label is kept for user review.
public struct CaptureRedactionCandidate: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let category: CaptureRedactionCategory
    public let label: String
    /// Normalized top-left rect (`0...1`) ready for non-destructive redaction layers.
    public let normalizedRect: CGRect
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        category: CaptureRedactionCategory,
        label: String,
        normalizedRect: CGRect,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.category = category
        self.label = label
        self.normalizedRect = normalizedRect
        self.isEnabled = isEnabled
    }
}

/// Matched substring range inside recognized OCR text (`CAP-P2-01`).
public struct CaptureSensitiveSpan: Equatable, Sendable {
    public let category: CaptureRedactionCategory
    public let ruleName: String
    public let range: NSRange
    public let maskedPreview: String

    public init(category: CaptureRedactionCategory, ruleName: String, range: NSRange, maskedPreview: String) {
        self.category = category
        self.ruleName = ruleName
        self.range = range
        self.maskedPreview = maskedPreview
    }
}

/// 100% offline PII, secret-token, and face redaction engine sharing `SensitiveContentFilter` rules (`CAP-P2-01`).
public enum CaptureSmartRedactEngine {
    private static let emailRegex = try? NSRegularExpression(
        pattern: #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#,
        options: []
    )
    private static let ipv4Regex = try? NSRegularExpression(
        pattern: #"\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b"#,
        options: []
    )
    private static let cardCandidateRegex = try? NSRegularExpression(
        pattern: #"\b(?:\d[ \-]?){13,19}\b"#,
        options: []
    )
    private static let phoneRegex = try? NSRegularExpression(
        pattern: #"(?:\+?\d{1,3}[\s\-]?)?(?:\(?\d{3}\)?[\s\-]?\d{3,4}[\s\-]?\d{4}|1[3-9]\d[\s\-]?\d{4}[\s\-]?\d{4})\b"#,
        options: []
    )
    /// OCR-resilient API / cloud secret token matcher handling Vision case drift (`SK-`) and macOS spellcheck
    /// underline artifacts where `_` is recognized as `.` or `..` (`CAP-P2-01`, `F-02`).
    private static let ocrResilientSecretRegex = try? NSRegularExpression(
        pattern: #"\b(?:(?:sk|pk|rk)[-_.\s]?(?:live|test|proj|ant|api)?[-_.]{1,2}[A-Za-z0-9_.\-]{16,}|(?:ghp|gho|ghu|ghs|ghr)[_.\-]{1,2}[A-Za-z0-9]{18,}|AKIA[0-9A-Z]{16})\b"#,
        options: [.caseInsensitive]
    )

    /// Pure text-span scanner combining shared `SensitiveContentFilter` patterns + email / phone / IPv4 / Luhn card detection.
    public static func detectSensitiveSpans(
        in text: String,
        customPatterns: [String] = []
    ) -> [CaptureSensitiveSpan] {
        guard !text.isEmpty else { return [] }
        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        var spans: [CaptureSensitiveSpan] = []

        // 1. Shared SensitiveContentRule built-ins + user custom regex rules (reuses Clipboard security baseline without cross-plugin import).
        var allPatterns: [(name: String, pattern: String, isBuiltIn: Bool)] = SensitiveContentRule.builtInRules.map {
            ($0.name, $0.pattern, true)
        }
        for raw in customPatterns {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(trimmed) else { continue }
            allPatterns.append((trimmed, trimmed, false))
        }
        for entry in allPatterns {
            guard let regex = try? NSRegularExpression(pattern: entry.pattern, options: []) else { continue }
            for match in regex.matches(in: text, range: fullRange) {
                let rawMatch = ns.substring(with: match.range)
                spans.append(CaptureSensitiveSpan(
                    category: .secretToken,
                    ruleName: entry.name,
                    range: match.range,
                    maskedPreview: maskSecret(rawMatch)
                ))
            }
        }

        // 1b. OCR-resilient secret token pass (catches Vision case drift like `SK-` or spellcheck squiggle `_` -> `..`)
        if let ocrResilientSecretRegex {
            for match in ocrResilientSecretRegex.matches(in: text, range: fullRange) {
                let rawMatch = ns.substring(with: match.range)
                let alnumCount = rawMatch.filter { $0.isLetter || $0.isNumber }.count
                let hasDigit = rawMatch.contains(where: \.isNumber)
                guard alnumCount >= 18 && hasDigit else { continue }
                let overlapsExisting = spans.contains { NSIntersectionRange($0.range, match.range).length > 0 }
                if !overlapsExisting {
                    spans.append(CaptureSensitiveSpan(
                        category: .secretToken,
                        ruleName: "API Secret Key",
                        range: match.range,
                        maskedPreview: maskSecret(rawMatch)
                    ))
                }
            }
        }

        // 2. Email addresses
        if let emailRegex {
            for match in emailRegex.matches(in: text, range: fullRange) {
                spans.append(CaptureSensitiveSpan(
                    category: .email,
                    ruleName: "Email",
                    range: match.range,
                    maskedPreview: maskSecret(ns.substring(with: match.range))
                ))
            }
        }

        // 3. IPv4 addresses
        if let ipv4Regex {
            for match in ipv4Regex.matches(in: text, range: fullRange) {
                spans.append(CaptureSensitiveSpan(
                    category: .ipAddress,
                    ruleName: "IPv4",
                    range: match.range,
                    maskedPreview: maskSecret(ns.substring(with: match.range))
                ))
            }
        }

        // 4. Luhn-validated payment cards (13-19 digits)
        if let cardCandidateRegex {
            for match in cardCandidateRegex.matches(in: text, range: fullRange) {
                let raw = ns.substring(with: match.range)
                let digits = raw.filter(\.isNumber)
                if digits.count >= 13 && digits.count <= 19 && passesLuhnCheck(digits) {
                    spans.append(CaptureSensitiveSpan(
                        category: .bankCard,
                        ruleName: "Card",
                        range: match.range,
                        maskedPreview: maskSecret(digits)
                    ))
                }
            }
        }

        // 5. Phone numbers (deduplicated against card spans)
        if let phoneRegex {
            for match in phoneRegex.matches(in: text, range: fullRange) {
                let overlapsExisting = spans.contains { NSIntersectionRange($0.range, match.range).length > 0 }
                if !overlapsExisting {
                    spans.append(CaptureSensitiveSpan(
                        category: .phoneNumber,
                        ruleName: "Phone",
                        range: match.range,
                        maskedPreview: maskSecret(ns.substring(with: match.range))
                    ))
                }
            }
        }

        return deduplicateSpans(spans)
    }

    /// Runs 100% offline Vision text recognition + character-range bounding boxes + face detection on `cgImage`.
    public static func detectCandidates(
        in cgImage: CGImage,
        customPatterns: [String] = []
    ) async -> [CaptureRedactionCandidate] {
        await Task.detached(priority: .userInitiated) {
            var candidates: [CaptureRedactionCandidate] = []
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

            let textRequest = VNRecognizeTextRequest()
            textRequest.recognitionLevel = .accurate
            textRequest.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            textRequest.usesLanguageCorrection = false

            let faceRequest = VNDetectFaceRectanglesRequest()

            try? handler.perform([textRequest, faceRequest])

            if let textObservations = textRequest.results {
                for obs in textObservations {
                    guard let top = obs.topCandidates(1).first else { continue }
                    let string = top.string
                    let spans = detectSensitiveSpans(in: string, customPatterns: customPatterns)
                    for span in spans {
                        let swiftRange = Range(span.range, in: string)
                        let visionBox: CGRect
                        if let swiftRange, let charBox = try? top.boundingBox(for: swiftRange)?.boundingBox {
                            visionBox = charBox
                        } else {
                            visionBox = obs.boundingBox
                        }
                        let normalizedTopLeft = visionBoxToNormalizedTopLeft(visionBox, pad: 0.004)
                        candidates.append(CaptureRedactionCandidate(
                            category: span.category,
                            label: "\(span.ruleName) · \(span.maskedPreview)",
                            normalizedRect: normalizedTopLeft,
                            isEnabled: true
                        ))
                    }
                }
            }

            if let faces = faceRequest.results {
                for (index, face) in faces.enumerated() {
                    let normalizedTopLeft = visionBoxToNormalizedTopLeft(face.boundingBox, pad: 0.008)
                    candidates.append(CaptureRedactionCandidate(
                        category: .face,
                        label: "Face #\(index + 1)",
                        normalizedRect: normalizedTopLeft,
                        isEnabled: true
                    ))
                }
            }

            return candidates
        }.value
    }

    /// Appends all checked candidates as non-destructive redaction layers into `document` (`CAP-P2-01`).
    @discardableResult
    public static func applyCandidates(
        _ candidates: [CaptureRedactionCandidate],
        style: CaptureRedactionStyle,
        to document: inout CaptureAnnotationDocument
    ) -> Int {
        var applied = 0
        for candidate in candidates where candidate.isEnabled {
            let rect = candidate.normalizedRect
            let item = CaptureAnnotationItem(
                tool: style.annotationTool,
                startNormalized: rect.origin,
                endNormalized: CGPoint(x: rect.maxX, y: rect.maxY),
                strokeHex: style == .solidObsidian ? 0x0B1714 : 0x67D0B1,
                lineWidthScale: 1.0
            )
            document.append(item)
            applied += 1
        }
        return applied
    }

    private static func visionBoxToNormalizedTopLeft(_ box: CGRect, pad: CGFloat) -> CGRect {
        let minX = max(0.0, box.minX - pad)
        let minY = max(0.0, (1.0 - box.maxY) - pad)
        let maxX = min(1.0, box.maxX + pad)
        let maxY = min(1.0, (1.0 - box.minY) + pad)
        return CGRect(x: minX, y: minY, width: max(0.008, maxX - minX), height: max(0.008, maxY - minY))
    }

    private static func maskSecret(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 6 else { return "••••••" }
        let prefix = trimmed.prefix(2)
        let suffix = trimmed.suffix(2)
        return "\(prefix)••••\(suffix)"
    }

    private static func passesLuhnCheck(_ digits: String) -> Bool {
        var sum = 0
        let reversed = digits.reversed().compactMap { $0.wholeNumberValue }
        guard reversed.count == digits.count else { return false }
        for (idx, val) in reversed.enumerated() {
            if idx % 2 == 1 {
                let doubled = val * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += val
            }
        }
        return sum % 10 == 0
    }

    private static func deduplicateSpans(_ spans: [CaptureSensitiveSpan]) -> [CaptureSensitiveSpan] {
        var result: [CaptureSensitiveSpan] = []
        for span in spans {
            if !result.contains(where: { $0.range.location == span.range.location && $0.range.length == span.range.length }) {
                result.append(span)
            }
        }
        return result
    }
}
