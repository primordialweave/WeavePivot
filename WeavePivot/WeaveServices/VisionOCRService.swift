import CoreGraphics
import CoreML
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
        do {
            return ImageVisionAnalysis(ocrText: try await recognizeText(in: image, languages: languages))
        } catch VisionOCRError.emptyRecognitionResult {
            return ImageVisionAnalysis(ocrText: nil)
        }
    }
}

/// Local offline Apple `Vision` OCR & QR/barcode runner (`CAP-02`, PRD §6 / `TC-CAP-04`, `CLP-06`, `CLP-P0-04`).
/// Executes off the main actor with cooperative cancellation checks, oversized-image downscaling,
/// one-shot background E5RT model warm-up, and zero network access.
public struct AppleVisionOCRService: ImageVisionAnalyzing {
    private static let warmUpState = OSAllocatedUnfairLock(initialState: false)
    private static let maxOCRPixelDimension = 2400

    private let performRecognition: @Sendable (CGImage, [String]) throws -> String

    public init() {
        self.performRecognition = Self.recognizedText(in:languages:)
    }

    init(performRecognition: @escaping @Sendable (CGImage, [String]) throws -> String) {
        self.performRecognition = performRecognition
    }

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
            let request = Self.makeTextRequest(languages: languages)
            let handler = VNImageRequestHandler(cgImage: probe, options: [:])
            _ = try? handler.perform([request])
        }
    }

    public func recognizeText(
        in image: CGImage,
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]
    ) async throws -> String {
        try Task.checkCancellation()
        let perform = performRecognition
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let workingImage = Self.downscaleIfNeeded(image, maxDimension: Self.maxOCRPixelDimension)
            try Task.checkCancellation()
            let joined = try perform(workingImage, languages)
            try Task.checkCancellation()
            guard !joined.isEmpty else {
                throw VisionOCRError.emptyRecognitionResult
            }
            return joined
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Both requests use the same decoded bitmap. Run them independently so a failed scan
    /// cannot discard successful OCR and a failed OCR request cannot look like a blank image.
    public func analyzeImage(
        _ image: CGImage,
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]
    ) async throws -> ImageVisionAnalysis {
        try Task.checkCancellation()
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let workingImage = Self.downscaleIfNeeded(image, maxDimension: Self.maxOCRPixelDimension)
            let text = Result { try Self.recognizedText(in: workingImage, languages: languages) }
            try Task.checkCancellation()

            let barcodeRequest = VNDetectBarcodesRequest()
            let barcodeScan = Result {
                try VNImageRequestHandler(cgImage: workingImage, options: [:]).perform([barcodeRequest])
            }
            try Task.checkCancellation()
            let barcodes = (barcodeRequest.results ?? []).compactMap(\.payloadStringValue)
            switch text {
            case .success(let recognized):
                if recognized.isEmpty && barcodes.isEmpty {
                    try barcodeScan.get()
                }
                return ImageVisionAnalysis(ocrText: recognized, barcodes: barcodes)
            case .failure(let error):
                guard !barcodes.isEmpty else { throw error }
                return ImageVisionAnalysis(ocrText: nil, barcodes: barcodes)
            }
        }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private static func recognizedText(in image: CGImage, languages: [String]) throws -> String {
        let request = makeTextRequest(languages: languages)
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            try Task.checkCancellation()
            let retry = makeTextRequest(languages: languages)
            try setCPUDevices(for: retry)
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([retry])
            return joinedText(from: retry)
        }
        return joinedText(from: request)
    }

    private static func makeTextRequest(languages: [String]) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.revision = VNRecognizeTextRequestRevision3
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        return request
    }

    private static func setCPUDevices(for request: VNRecognizeTextRequest) throws {
        for (stage, devices) in try request.supportedComputeStageDevices {
            let cpu = devices.first { device in
                if case .cpu = device { return true }
                return false
            }
            if let cpu { request.setComputeDevice(cpu, for: stage) }
        }
    }

    private static func joinedText(from request: VNRecognizeTextRequest) -> String {
        (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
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
