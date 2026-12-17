import AppKit
import CoreGraphics
import CoreImage
import Foundation
import Translation
import Vision
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

/// Recognized text block with top-left normalized bounding box (`CAP-P2-05`).
public struct CaptureRecognizedTextBlock: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let rawText: String
    public let cleanedText: String
    /// Normalized top-left rect (`0...1`).
    public let normalizedRect: CGRect
    public let confidence: Float

    public init(
        id: UUID = UUID(),
        rawText: String,
        cleanedText: String? = nil,
        normalizedRect: CGRect,
        confidence: Float = 1.0
    ) {
        self.id = id
        self.rawText = rawText
        self.cleanedText = cleanedText ?? OCRTextCleaner.clean(rawText)
        self.normalizedRect = normalizedRect
        self.confidence = confidence
    }
}

/// Actionable classification for QR codes & barcodes detected in screenshots (`CAP-P2-05`).
public enum CaptureBarcodeActionKind: Equatable, Sendable {
    case webURL(URL)
    case wifi(ssid: String)
    case plainText
}

/// Detected QR code or barcode inside a screenshot (`CAP-P2-05`).
public struct CaptureDetectedBarcode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let payload: String
    public let symbology: String
    public let normalizedRect: CGRect
    public let actionKind: CaptureBarcodeActionKind

    public init(
        id: UUID = UUID(),
        payload: String,
        symbology: String,
        normalizedRect: CGRect
    ) {
        self.id = id
        self.payload = payload
        self.symbology = symbology
        self.normalizedRect = normalizedRect
        self.actionKind = Self.classify(payload: payload)
    }

    public static func classify(payload: String) -> CaptureBarcodeActionKind {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("WIFI:") {
            if let sRange = trimmed.range(of: "S:") {
                let rest = trimmed[sRange.upperBound...]
                let ssid = rest.prefix(while: { $0 != ";" })
                if !ssid.isEmpty {
                    return .wifi(ssid: String(ssid))
                }
            }
        }
        if let url = AssetContextDetector.allowedExternalWebURL(from: trimmed) {
            return .webURL(url)
        }
        return .plainText
    }
}

/// Aggregated offline Vision intelligence output for a screenshot (`CAP-P2-05`).
public struct CaptureVisionAnalysisResult: Equatable, Sendable {
    public let textBlocks: [CaptureRecognizedTextBlock]
    public let cleanedFullText: String
    public let tableTSV: String?
    public let barcodes: [CaptureDetectedBarcode]

    public init(
        textBlocks: [CaptureRecognizedTextBlock] = [],
        cleanedFullText: String = "",
        tableTSV: String? = nil,
        barcodes: [CaptureDetectedBarcode] = []
    ) {
        self.textBlocks = textBlocks
        self.cleanedFullText = cleanedFullText
        self.tableTSV = tableTSV
        self.barcodes = barcodes
    }
}

/// Errors emitted by on-device foreground subject cutout (`CAP-P2-05`).
public enum CaptureForegroundCutoutError: Error, LocalizedError, Sendable {
    case noForegroundDetected
    case maskRenderFailed

    public var errorDescription: String? {
        switch self {
        case .noForegroundDetected: "No foreground subject was detected in this screenshot."
        case .maskRenderFailed: "Unable to render foreground subject mask."
        }
    }
}

/// 100% offline Vision intelligence engine: block OCR, line-wrap cleaning via `OCRTextCleaner`,
/// multi-column TSV table extraction, QR/barcode recognition, and Neural Engine foreground cutout (`CAP-P2-05`).
public enum CaptureVisionIntelligenceEngine {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Analyzes a screenshot in a single offline Vision pass for text blocks, structured tables, and QR/barcodes.
    public static func analyze(
        image: CGImage,
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]
    ) async -> CaptureVisionAnalysisResult {
        // Vision requests perform synchronous blocking inference/E5RT compilation; keep them off Swift's cooperative pool.
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                let textReq = VNRecognizeTextRequest()
                textReq.recognitionLevel = .accurate
                textReq.recognitionLanguages = languages
                textReq.usesLanguageCorrection = true

                let barcodeReq = VNDetectBarcodesRequest()
                try? handler.perform([textReq, barcodeReq])

                var blocks: [CaptureRecognizedTextBlock] = []
                if let obsList = textReq.results {
                    for obs in obsList {
                        guard let best = obs.topCandidates(1).first else { continue }
                        let raw = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !raw.isEmpty else { continue }
                        let box = obs.boundingBox
                        let topLeft = CGRect(x: box.minX, y: 1.0 - box.maxY, width: box.width, height: box.height)
                        blocks.append(CaptureRecognizedTextBlock(
                            rawText: raw,
                            normalizedRect: topLeft,
                            confidence: best.confidence
                        ))
                    }
                }

                // Sort blocks naturally top-to-bottom, left-to-right.
                blocks.sort { a, b in
                    if abs(a.normalizedRect.midY - b.normalizedRect.midY) > 0.016 {
                        return a.normalizedRect.minY < b.normalizedRect.minY
                    }
                    return a.normalizedRect.minX < b.normalizedRect.minX
                }

                let rawJoined = blocks.map(\.rawText).joined(separator: "\n")
                let cleanedFull = OCRTextCleaner.clean(rawJoined)
                let tableTSV = extractTableTSV(from: blocks)

                var barcodes: [CaptureDetectedBarcode] = []
                if let bcList = barcodeReq.results {
                    for bc in bcList {
                        guard let payload = bc.payloadStringValue, !payload.isEmpty else { continue }
                        let box = bc.boundingBox
                        let topLeft = CGRect(x: box.minX, y: 1.0 - box.maxY, width: box.width, height: box.height)
                        barcodes.append(CaptureDetectedBarcode(
                            payload: payload,
                            symbology: bc.symbology.rawValue,
                            normalizedRect: topLeft
                        ))
                    }
                }

                continuation.resume(returning: CaptureVisionAnalysisResult(
                    textBlocks: blocks,
                    cleanedFullText: cleanedFull,
                    tableTSV: tableTSV,
                    barcodes: barcodes
                ))
            }
        }
    }

    /// Groups horizontally aligned text blocks into rows and emits tab-separated values (TSV) when >= 2 rows & >= 2 columns exist.
    public static func extractTableTSV(from blocks: [CaptureRecognizedTextBlock]) -> String? {
        guard blocks.count >= 4 else { return nil }
        let sorted = blocks.sorted { $0.normalizedRect.midY < $1.normalizedRect.midY }
        var rows: [[CaptureRecognizedTextBlock]] = []
        let rowTolerance: CGFloat = 0.022

        for block in sorted {
            if let lastIdx = rows.indices.last,
               let anchorY = rows[lastIdx].first?.normalizedRect.midY,
               abs(block.normalizedRect.midY - anchorY) <= rowTolerance {
                rows[lastIdx].append(block)
            } else {
                rows.append([block])
            }
        }

        let multiColRows = rows.filter { $0.count >= 2 }
        guard multiColRows.count >= 2 else { return nil }

        let lines = rows.map { row in
            row.sorted { $0.normalizedRect.minX < $1.normalizedRect.minX }
                .map { $0.cleanedText.replacingOccurrences(of: "\t", with: " ") }
                .joined(separator: "\t")
        }
        return lines.joined(separator: "\n")
    }

    /// Lifts the salient foreground subject onto a transparent RGBA `CGImage` 100% on-device (`CAP-P2-05`).
    public static func extractForegroundSubject(from image: CGImage) async throws -> CGImage {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let request = VNGenerateForegroundInstanceMaskRequest()
                    let handler = VNImageRequestHandler(cgImage: image, options: [:])
                    try handler.perform([request])
                    guard let observation = request.results?.first, !observation.allInstances.isEmpty else {
                        throw CaptureForegroundCutoutError.noForegroundDetected
                    }
                    let maskBuffer = try observation.generateScaledMaskForImage(
                        forInstances: observation.allInstances,
                        from: handler
                    )
                    let sourceCI = CIImage(cgImage: image)
                    let maskCI = CIImage(cvPixelBuffer: maskBuffer)
                    let transparentBG = CIImage(color: .clear).cropped(to: sourceCI.extent)

                    guard let blend = CIFilter(name: "CIBlendWithMask") else {
                        throw CaptureForegroundCutoutError.maskRenderFailed
                    }
                    blend.setValue(sourceCI, forKey: kCIInputImageKey)
                    blend.setValue(transparentBG, forKey: kCIInputBackgroundImageKey)
                    blend.setValue(maskCI, forKey: kCIInputMaskImageKey)

                    guard let outputCI = blend.outputImage,
                          let rendered = sharedCIContext.createCGImage(outputCI, from: sourceCI.extent) else {
                        throw CaptureForegroundCutoutError.maskRenderFailed
                    }
                    continuation.resume(returning: rendered)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

/// Builds a unified offline searchable index payload combining cleaned OCR text, QR/barcode payloads, and source App name (`CAP-P3-02`).
public enum CaptureSearchIndexBuilder {
    public static func buildPayload(
        from analysis: CaptureVisionAnalysisResult,
        sourceBundleID: String?,
        sourceAppName: String? = nil
    ) -> String {
        var parts: [String] = []
        let ocr = analysis.cleanedFullText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ocr.isEmpty {
            parts.append(ocr)
        }
        let barcodePayloads = analysis.barcodes
            .map { $0.payload.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !barcodePayloads.isEmpty {
            parts.append(barcodePayloads.map { "[QR] \($0)" }.joined(separator: "\n"))
        }
        if let appName = sourceAppName?.trimmingCharacters(in: .whitespacesAndNewlines), !appName.isEmpty {
            parts.append(appName)
        } else if let bundleID = sourceBundleID?.trimmingCharacters(in: .whitespacesAndNewlines), !bundleID.isEmpty {
            if let lastToken = bundleID.split(separator: ".").last {
                parts.append(String(lastToken))
            }
        }
        return parts.joined(separator: "\n")
    }
}

/// Offline full-library capture search engine supporting OCR text, QR payloads, source App, tags & Pinyin while enforcing Mist-mode zero leakage (`CAP-P3-02`).
public enum CaptureHistorySearchFilter {
    public static func filter(
        _ assets: [WeaveAsset],
        query: String,
        mistEnabled: Bool,
        sourceAppNameProvider: (String) -> String? = { _ in nil }
    ) -> [WeaveAsset] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return assets }
        let lowered = trimmed.lowercased()

        // Privacy redline: under Mist Mode (`雾隐护盾`), never reveal or match sensitive OCR/QR/source-App metadata.
        if mistEnabled {
            return assets.filter { asset in
                asset.kind.rawValue.lowercased().contains(lowered)
            }
        }

        return assets.filter { asset in
            var fields: [String] = [
                asset.customAlias ?? "",
                asset.tags.joined(separator: " "),
                asset.defaultDisplayTitle,
                asset.defaultSearchableText,
                asset.ocrText ?? "",
                asset.readableText ?? "",
                asset.sourceBundleID ?? ""
            ]
            if let bundleID = asset.sourceBundleID, !bundleID.isEmpty,
               let displayName = sourceAppNameProvider(bundleID), !displayName.isEmpty {
                fields.append(displayName)
            }
            let haystack = fields.joined(separator: "\n")
            if haystack.lowercased().contains(lowered) {
                return true
            }
            return ClipboardPinyinHelper.matchesPinyin(query: lowered, in: haystack)
        }
    }
}

/// Result of a strictly on-device offline translation attempt (`CAP-P2-05`, `F-03`).
public enum CaptureOfflineTranslationOutcome: Equatable, Sendable {
    case translated(text: String, sourceCode: String, targetCode: String)
    case languagePackNotInstalled(sourceCode: String, targetCode: String)
    case unsupportedLanguagePair(sourceCode: String, targetCode: String)
    case failed(String)
}

/// Strictly on-device translation engine powered by macOS 26+ `LanguageAvailability` & `TranslationSession(installedSource:target:)`.
/// Guarantees zero cloud upload: if the required offline language pack is not locally installed, blocks translation instead of triggering Apple's online consent dialog (`F-03`, ADR-006).
public enum CaptureOfflineTranslationEngine {
    static func supportedLanguageCodes() async -> [String] {
        await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier)
    }

    /// Deterministic local language-pair inference (`zh-Hans ↔ en`) requiring zero network calls.
    public static func inferLanguagePair(for text: String) -> (sourceCode: String, targetCode: String) {
        var cjkCount = 0
        var latinCount = 0
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                cjkCount += 1
            } else if (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) {
                latinCount += 1
            }
        }
        let total = cjkCount + latinCount
        if cjkCount >= 2 && (total == 0 || Double(cjkCount) / Double(total) >= 0.25) {
            return ("zh-Hans", "en")
        }
        return ("en", "zh-Hans")
    }

    /// Translates `text` strictly on-device when the language pack is `.installed`; never uploads to Apple servers.
    public static func translateStrictlyOffline(_ text: String) async -> CaptureOfflineTranslationOutcome {
        let pair = inferLanguagePair(for: text)
        return await translateStrictlyOffline(text, sourceCode: pair.sourceCode, targetCode: pair.targetCode)
    }

    static func translateStrictlyOffline(
        _ text: String,
        sourceCode: String,
        targetCode: String
    ) async -> CaptureOfflineTranslationOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failed("Empty text")
        }
        guard sourceCode != targetCode else {
            return .unsupportedLanguagePair(sourceCode: sourceCode, targetCode: targetCode)
        }
        let source = Locale.Language(identifier: sourceCode)
        let target = Locale.Language(identifier: targetCode)
        let availability = LanguageAvailability()
        let status = await availability.status(from: source, to: target)

        switch status {
        case .installed:
            do {
                let session = TranslationSession(installedSource: source, target: target)
                let response = try await session.translate(trimmed)
                return .translated(
                    text: response.targetText,
                    sourceCode: sourceCode,
                    targetCode: targetCode
                )
            } catch {
                return .failed(LogRedactor.redact(error.localizedDescription))
            }

        case .supported:
            return .languagePackNotInstalled(sourceCode: sourceCode, targetCode: targetCode)

        case .unsupported:
            return .unsupportedLanguagePair(sourceCode: sourceCode, targetCode: targetCode)

        @unknown default:
            return .languagePackNotInstalled(sourceCode: sourceCode, targetCode: targetCode)
        }
    }
}
