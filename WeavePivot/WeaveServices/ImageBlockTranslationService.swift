import CoreGraphics
import Foundation
import Vision
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - In-Place Image Block Translation Models (`P1`, `CAP-P2-05`, `ADR-006`)

/// Single recognized text region in top-left normalized coordinates (`0...1`) with sampled perimeter backdrop color.
public struct ImageOCRTextBlock: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    /// Normalized top-left rect (`0...1`).
    public let normalizedRect: CGRect
    public let confidence: Float
    public let backgroundRGBA: WeaveRGBA?
    public let isDarkBackground: Bool

    public init(
        id: UUID = UUID(),
        text: String,
        normalizedRect: CGRect,
        confidence: Float = 1.0,
        backgroundRGBA: WeaveRGBA? = nil,
        isDarkBackground: Bool? = nil
    ) {
        self.id = id
        self.text = text
        self.normalizedRect = normalizedRect
        self.confidence = confidence
        self.backgroundRGBA = backgroundRGBA
        self.isDarkBackground = isDarkBackground ?? ((backgroundRGBA?.relativeLuminance ?? 0.85) < 0.36)
    }
}

/// Translated image text region ready for vector in-place overlay rendering (`P1`).
public struct TranslatedImageTextBlock: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceText: String
    public let translatedText: String
    /// Normalized top-left rect (`0...1`).
    public let normalizedRect: CGRect
    public let backgroundRGBA: WeaveRGBA?
    public let isDarkBackground: Bool

    public init(
        id: UUID = UUID(),
        sourceText: String,
        translatedText: String,
        normalizedRect: CGRect,
        backgroundRGBA: WeaveRGBA? = nil,
        isDarkBackground: Bool? = nil
    ) {
        self.id = id
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.normalizedRect = normalizedRect
        self.backgroundRGBA = backgroundRGBA
        self.isDarkBackground = isDarkBackground ?? ((backgroundRGBA?.relativeLuminance ?? 0.85) < 0.36)
    }
}

/// Aggregated result of an offline in-place image block translation pass (`P1`, `ADR-006`).
public enum ImageBlockTranslationOutcome: Equatable, Sendable {
    case translated(blocks: [TranslatedImageTextBlock], sourceCode: String, targetCode: String)
    case noTextDetected
    case languagePackNotInstalled(sourceCode: String, targetCode: String)
    case unsupportedLanguagePair(sourceCode: String, targetCode: String)
    case failed(String)

    public var blocks: [TranslatedImageTextBlock] {
        if case .translated(let blocks, _, _) = self { return blocks }
        return []
    }

    public var combinedTranslatedText: String? {
        guard case .translated(let blocks, _, _) = self, !blocks.isEmpty else { return nil }
        return blocks.map(\.translatedText).joined(separator: "\n")
    }
}

// MARK: - Compact Downsampled Perimeter Backdrop Sampler

/// Downsamples an image once into a small RGBA buffer (`<= 256 px` longest edge) so perimeter backdrop sampling
/// across dozens of OCR regions completes in sub-millisecond time without per-block `CGContext` allocations.
public struct ImageBackdropSampler: Sendable {
    private let width: Int
    private let height: Int
    private let pixels: [UInt8]

    public init?(image: CGImage, maxDimension: Int = 256) {
        guard image.width > 0, image.height > 0 else { return nil }
        let longest = max(image.width, image.height)
        let scale = longest > maxDimension ? Double(maxDimension) / Double(longest) : 1.0
        let w = max(1, Int((Double(image.width) * scale).rounded()))
        let h = max(1, Int((Double(image.height) * scale).rounded()))
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let drawn: Bool = buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else { return false }
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        self.width = w
        self.height = h
        self.pixels = buffer
    }

    /// Samples the median-like average perimeter RGB around `normalizedRect` (top-left normalized `0...1`).
    public func sampleBackdrop(around normalizedRect: CGRect) -> WeaveRGBA? {
        guard width > 0, height > 0 else { return nil }
        let clampedX = min(max(0, normalizedRect.minX), 1)
        let clampedY = min(max(0, normalizedRect.minY), 1)
        let clampedMaxX = min(max(clampedX, normalizedRect.maxX), 1)
        let clampedMaxY = min(max(clampedY, normalizedRect.maxY), 1)
        let padX = min(0.015, max(0.004, normalizedRect.width * 0.08))
        let padY = min(0.015, max(0.004, normalizedRect.height * 0.16))

        let leftX = max(0, clampedX - padX)
        let rightX = min(1, clampedMaxX + padX)
        let topY = max(0, clampedY - padY)
        let bottomY = min(1, clampedMaxY + padY)
        let midX = (clampedX + clampedMaxX) * 0.5
        let midY = (clampedY + clampedMaxY) * 0.5

        let samplePoints: [(CGFloat, CGFloat)] = [
            (leftX, topY),
            (midX, topY),
            (rightX, topY),
            (leftX, bottomY),
            (midX, bottomY),
            (rightX, bottomY),
            (leftX, midY),
            (rightX, midY)
        ]

        var rSum = 0
        var gSum = 0
        var bSum = 0
        var count = 0

        for (nx, ny) in samplePoints {
            let px = min(width - 1, max(0, Int((nx * CGFloat(width - 1)).rounded())))
            let py = min(height - 1, max(0, Int((ny * CGFloat(height - 1)).rounded())))
            let offset = (py * width + px) * 4
            guard offset + 3 < pixels.count else { continue }
            let alpha = pixels[offset + 3]
            guard alpha >= 16 else { continue }
            let scale = alpha == 255 ? 1.0 : (255.0 / Double(alpha))
            rSum += min(255, Int((Double(pixels[offset]) * scale).rounded()))
            gSum += min(255, Int((Double(pixels[offset + 1]) * scale).rounded()))
            bSum += min(255, Int((Double(pixels[offset + 2]) * scale).rounded()))
            count += 1
        }

        guard count > 0 else { return nil }
        let r = UInt32(rSum / count)
        let g = UInt32(gSum / count)
        let b = UInt32(bSum / count)
        return WeaveRGBA(hex: (r << 16) | (g << 8) | b, alpha: 1.0)
    }
}

// MARK: - In-Place Image Block Translation Engine

/// Strictly on-device Vision OCR + paragraph grouping + single-session batch translation engine (`P1`, `ADR-006`).
/// Lives in `WeaveServices` (Layer 2a) so Capture Studio, Jade Pinning, and Asset Window share one engine cleanly.
public enum ImageBlockTranslationEngine {
    /// Detects text regions on-device, samples perimeter backdrops, and merges adjacent paragraph lines cleanly.
    public static func detectTextBlocks(
        in image: CGImage,
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US", "ja-JP"]
    ) async -> [ImageOCRTextBlock] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let sampler = ImageBackdropSampler(image: image)
                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                let textReq = VNRecognizeTextRequest()
                textReq.recognitionLevel = .accurate
                textReq.recognitionLanguages = languages
                textReq.usesLanguageCorrection = true

                try? handler.perform([textReq])

                var rawBlocks: [ImageOCRTextBlock] = []
                if let obsList = textReq.results {
                    for obs in obsList {
                        guard let best = obs.topCandidates(1).first else { continue }
                        let raw = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !raw.isEmpty else { continue }
                        let box = obs.boundingBox
                        let topLeft = CGRect(
                            x: max(0, min(1, box.minX)),
                            y: max(0, min(1, 1.0 - box.maxY)),
                            width: max(0.005, min(1, box.width)),
                            height: max(0.005, min(1, box.height))
                        )
                        let backdrop = sampler?.sampleBackdrop(around: topLeft)
                        rawBlocks.append(ImageOCRTextBlock(
                            text: raw,
                            normalizedRect: topLeft,
                            confidence: best.confidence,
                            backgroundRGBA: backdrop
                        ))
                    }
                }

                let merged = mergeAdjacentParagraphLines(rawBlocks)
                continuation.resume(returning: merged)
            }
        }
    }

    /// Deterministically groups tightly stacked paragraph lines so multi-line sentences translate coherently
    /// without merging separate UI labels, columns, or distant sections.
    public static func mergeAdjacentParagraphLines(
        _ input: [ImageOCRTextBlock],
        maxLinesPerBlock: Int = 5
    ) -> [ImageOCRTextBlock] {
        guard input.count > 1 else { return input }

        let sorted = input.sorted { a, b in
            if abs(a.normalizedRect.midY - b.normalizedRect.midY) > 0.016 {
                return a.normalizedRect.minY < b.normalizedRect.minY
            }
            return a.normalizedRect.minX < b.normalizedRect.minX
        }

        struct Group {
            var lines: [ImageOCRTextBlock]
            var rect: CGRect
            var lastLineRect: CGRect
            var backgroundRGBA: WeaveRGBA?
            var isDarkBackground: Bool
        }

        var groups: [Group] = []
        for block in sorted {
            let rect = block.normalizedRect
            if let idx = groups.lastIndex(where: { group in
                guard group.lines.count < maxLinesPerBlock else { return false }
                let prev = group.lastLineRect
                let minH = max(0.004, min(prev.height, rect.height))
                let maxH = max(prev.height, rect.height)
                guard maxH / minH <= 1.55 else { return false }

                let verticalGap = rect.minY - prev.maxY
                guard verticalGap >= -minH * 0.35 && verticalGap <= maxH * 0.72 else { return false }

                let leftAligned = abs(rect.minX - group.rect.minX) <= 0.045
                let overlapX = max(0, min(group.rect.maxX, rect.maxX) - max(group.rect.minX, rect.minX))
                let minWidth = max(0.01, min(group.rect.width, rect.width))
                let strongOverlap = (overlapX / minWidth) >= 0.55
                return leftAligned && strongOverlap && group.isDarkBackground == block.isDarkBackground
            }) {
                groups[idx].lines.append(block)
                groups[idx].rect = groups[idx].rect.union(rect)
                groups[idx].lastLineRect = rect
            } else {
                groups.append(Group(
                    lines: [block],
                    rect: rect,
                    lastLineRect: rect,
                    backgroundRGBA: block.backgroundRGBA,
                    isDarkBackground: block.isDarkBackground
                ))
            }
        }

        return groups.map { group in
            if group.lines.count == 1, let only = group.lines.first {
                return only
            }
            let joinedRaw = group.lines.map(\.text).joined(separator: "\n")
            let cleaned = OCRTextCleaner.clean(joinedRaw)
            let avgConfidence = group.lines.reduce(Float(0)) { $0 + $1.confidence } / Float(group.lines.count)
            return ImageOCRTextBlock(
                text: cleaned.isEmpty ? joinedRaw : cleaned,
                normalizedRect: group.rect,
                confidence: avgConfidence,
                backgroundRGBA: group.backgroundRGBA,
                isDarkBackground: group.isDarkBackground
            )
        }
    }

    /// Translates already-detected image text blocks in a single batched pass (honoring `engineOverride` when provided).
    public static func translateBlocks(
        _ blocks: [ImageOCRTextBlock],
        sourceCode: String? = nil,
        targetCode: String? = nil,
        engineOverride: TranslationEngineID? = nil,
        service: (any OfflineTranslationProviding)? = nil
    ) async -> ImageBlockTranslationOutcome {
        let activeService = service ?? TranslationServiceRegistry.shared.current
        let nonEmpty = blocks.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmpty.isEmpty else { return .noTextDetected }

        let outcomes = await activeService.translateBatchWithEngine(
            nonEmpty.map(\.text),
            sourceCode: sourceCode,
            targetCode: targetCode,
            engineOverride: engineOverride
        )
        guard outcomes.count == nonEmpty.count else {
            return .failed("Translation batch mismatch")
        }

        var translatedBlocks: [TranslatedImageTextBlock] = []
        translatedBlocks.reserveCapacity(nonEmpty.count)
        var resolvedSource = sourceCode ?? ""
        var resolvedTarget = targetCode ?? ""
        var firstFailureMessage: String?

        for (block, outcome) in zip(nonEmpty, outcomes) {
            switch outcome {
            case .translated(let translated, let src, let dst):
                if resolvedSource.isEmpty { resolvedSource = src }
                if resolvedTarget.isEmpty { resolvedTarget = dst }
                translatedBlocks.append(TranslatedImageTextBlock(
                    id: block.id,
                    sourceText: block.text,
                    translatedText: translated,
                    normalizedRect: block.normalizedRect,
                    backgroundRGBA: block.backgroundRGBA,
                    isDarkBackground: block.isDarkBackground
                ))
            case .languagePackNotInstalled(let src, let dst):
                return .languagePackNotInstalled(sourceCode: src, targetCode: dst)
            case .unsupportedLanguagePair(let src, let dst):
                return .unsupportedLanguagePair(sourceCode: src, targetCode: dst)
            case .failed(let message):
                if firstFailureMessage == nil {
                    firstFailureMessage = message
                }
            }
        }

        guard !translatedBlocks.isEmpty else {
            return .failed(firstFailureMessage ?? "Empty translation result")
        }
        return .translated(
            blocks: translatedBlocks,
            sourceCode: resolvedSource,
            targetCode: resolvedTarget
        )
    }

    /// One-step OCR + adaptive backdrop sampling + batched in-place translation for any `CGImage`.
    public static func translateImage(
        _ image: CGImage,
        sourceCode: String? = nil,
        targetCode: String? = nil,
        engineOverride: TranslationEngineID? = nil,
        blockDetector: @Sendable (CGImage) async -> [ImageOCRTextBlock] = { await detectTextBlocks(in: $0) },
        service: (any OfflineTranslationProviding)? = nil
    ) async -> ImageBlockTranslationOutcome {
        let blocks = await blockDetector(image)
        return await translateBlocks(
            blocks,
            sourceCode: sourceCode,
            targetCode: targetCode,
            engineOverride: engineOverride,
            service: service
        )
    }
}
