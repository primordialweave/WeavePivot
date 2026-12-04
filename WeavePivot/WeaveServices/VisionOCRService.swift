import CoreGraphics
import Foundation
import os
import Vision
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

public enum VisionOCRError: Error, Equatable, Sendable {
    case emptyRecognitionResult
}

/// Combined offline Vision analysis for a copied image: recognized OCR text plus decoded QR/barcodes (`CLP-06`, `CLP-P0-04`).
public struct ImageVisionAnalysis: Equatable, Sendable {
    public let ocrText: String?
    public let barcodes: [String]

    public init(ocrText: String?, barcodes: [String] = []) {
        let cleaned = ocrText?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.ocrText = (cleaned?.isEmpty == false) ? cleaned : nil
        self.barcodes = WeaveAsset.normalizedQRPayloads(barcodes)
    }

    public var isEmpty: Bool {
        ocrText == nil && barcodes.isEmpty
    }
}

/// Protocol abstracting on-device text & QR/barcode recognition so unit tests stay 100% deterministic.
public protocol TextRecognizing: Sendable {
    func recognizeText(in image: CGImage, languages: [String]) async throws -> String
    func analyzeImage(_ image: CGImage, languages: [String]) async throws -> ImageVisionAnalysis
}

/// Semantic refinement protocol for services providing combined single-pass OCR + QR/barcode recognition (`CLP-P0-04`).
public protocol ImageVisionAnalyzing: TextRecognizing {}

extension TextRecognizing {
    public func analyzeImage(_ image: CGImage, languages: [String]) async throws -> ImageVisionAnalysis {
        let text = try? await recognizeText(in: image, languages: languages)
        return ImageVisionAnalysis(ocrText: text, barcodes: [])
    }
}

/// Local offline Apple `Vision` OCR & QR/barcode runner (`CAP-02`, PRD §6 / `TC-CAP-04`, `CLP-06`, `CLP-P0-04`).
/// Executes off the main actor with cooperative cancellation checks, oversized-image downscaling,
/// one-shot background E5RT model warm-up, and zero network access.
public struct AppleVisionOCRService: ImageVisionAnalyzing {
    private static let warmUpState = OSAllocatedUnfairLock(initialState: false)
    private static let maxOCRPixelDimension = 2400

    public init() {}

    /// Runs a single tiny synthetic Vision pass at `.utility` priority so macOS populates
    /// `com.apple.e5rt.e5bundlecache` once on startup rather than stalling the user's first image OCR (`MT-06`).
    public func warmUpIfNeeded(languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]) {
        let shouldRun = Self.warmUpState.withLock { started -> Bool in
            guard !started else { return false }
            started = true
            return true
        }
        guard shouldRun else { return }

        Task.detached(priority: .utility) {
            guard let probe = Self.makeWarmUpImage() else { return }
            let request = VNRecognizeTextRequest()
            request.revision = VNRecognizeTextRequestRevision3
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = languages
            let handler = VNImageRequestHandler(cgImage: probe, options: [:])
            _ = try? handler.perform([request])
        }
    }

    public func recognizeText(
        in image: CGImage,
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]
    ) async throws -> String {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let workingImage = Self.downscaleIfNeeded(image, maxDimension: Self.maxOCRPixelDimension)
            let request = VNRecognizeTextRequest()
            request.revision = VNRecognizeTextRequestRevision3
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = languages

            let handler = VNImageRequestHandler(cgImage: workingImage, options: [:])
            try handler.perform([request])
            try Task.checkCancellation()

            let lines = (request.results ?? []).compactMap { observation in
                observation.topCandidates(1).first?.string
            }
            let joined = lines
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            guard !joined.isEmpty else {
                throw VisionOCRError.emptyRecognitionResult
            }
            return joined
        }.value
    }

    /// Runs OCR and QR/barcode recognition in a single Vision handler pass (zero extra bitmap decode, 100% offline).
    public func analyzeImage(
        _ image: CGImage,
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]
    ) async throws -> ImageVisionAnalysis {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let workingImage = Self.downscaleIfNeeded(image, maxDimension: Self.maxOCRPixelDimension)
            let textRequest = VNRecognizeTextRequest()
            textRequest.revision = VNRecognizeTextRequestRevision3
            textRequest.recognitionLevel = .accurate
            textRequest.usesLanguageCorrection = true
            textRequest.recognitionLanguages = languages

            let barcodeRequest = VNDetectBarcodesRequest()
            let handler = VNImageRequestHandler(cgImage: workingImage, options: [:])
            try? handler.perform([textRequest, barcodeRequest])
            try Task.checkCancellation()

            let lines = (textRequest.results ?? []).compactMap { observation in
                observation.topCandidates(1).first?.string
            }
            let joinedText = lines
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")

            let barcodes = (barcodeRequest.results ?? []).compactMap { observation -> String? in
                guard let payload = observation.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !payload.isEmpty else {
                    return nil
                }
                return payload
            }

            return ImageVisionAnalysis(
                ocrText: joinedText.isEmpty ? nil : joinedText,
                barcodes: barcodes
            )
        }.value
    }

    private static func downscaleIfNeeded(_ image: CGImage, maxDimension: Int) -> CGImage {
        let longest = max(image.width, image.height)
        guard longest > maxDimension, maxDimension > 0 else { return image }
        let scale = CGFloat(maxDimension) / CGFloat(longest)
        let targetW = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let targetH = max(1, Int((CGFloat(image.height) * scale).rounded()))
        let colorSpace = ImageConversionService.safe8BitRGBColorSpace(for: image)
        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage() ?? image
    }

    private static func makeWarmUpImage() -> CGImage? {
        guard let ctx = CGContext(
            data: nil,
            width: 64,
            height: 32,
            bitsPerComponent: 8,
            bytesPerRow: 64 * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return nil
        }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 32))
        return ctx.makeImage()
    }
}
