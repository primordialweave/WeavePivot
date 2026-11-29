import CoreGraphics
import Foundation
import os
import Vision

public enum VisionOCRError: Error, Equatable, Sendable {
    case emptyRecognitionResult
}

/// Protocol abstracting on-device text recognition so unit tests stay 100% deterministic.
public protocol TextRecognizing: Sendable {
    func recognizeText(in image: CGImage, languages: [String]) async throws -> String
}

/// Local offline Apple `Vision` OCR runner (`CAP-02`, PRD §6 / `TC-CAP-04`, `CLP-06`).
/// Executes off the main actor with cooperative cancellation checks, oversized-image downscaling,
/// one-shot background E5RT model warm-up, and zero network access.
public struct AppleVisionOCRService: TextRecognizing {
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
