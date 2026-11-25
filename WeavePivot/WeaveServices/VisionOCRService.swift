import CoreGraphics
import Foundation
import Vision

public enum VisionOCRError: Error, Equatable, Sendable {
    case emptyRecognitionResult
}

/// Protocol abstracting on-device text recognition so unit tests stay 100% deterministic.
public protocol TextRecognizing: Sendable {
    func recognizeText(in image: CGImage, languages: [String]) async throws -> String
}

/// Local offline Apple `Vision` OCR runner (`CAP-02`, PRD §6 / `TC-CAP-04`).
/// Executes off the main actor with cooperative cancellation checks and zero network access.
public struct AppleVisionOCRService: TextRecognizing {
    public init() {}

    public func recognizeText(
        in image: CGImage,
        languages: [String] = ["zh-Hans", "zh-Hant", "en-US"]
    ) async throws -> String {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = languages

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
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
}
