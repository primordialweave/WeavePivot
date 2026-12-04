import AppKit
import ApplicationServices
@preconcurrency import AVFoundation
import Carbon.HIToolbox
import CoreGraphics
import CoreMedia
import Foundation
import ImageIO
import Observation
@preconcurrency import ScreenCaptureKit
import SwiftUI
import UniformTypeIdentifiers

/// Output container format for lightweight region/window Quick Recording (`CAP-P3-04`).
public enum CaptureRecordingFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case mp4
    case gif

    public var id: String { rawValue }

    public var fileExtension: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .mp4: "MP4"
        case .gif: "GIF"
        }
    }

    public var utType: UTType {
        switch self {
        case .mp4: .mpeg4Movie
        case .gif: .gif
        }
    }
}

/// Configuration for lightweight region/window Quick Recording (`CAP-P3-04`).
public struct CaptureRecordingOptions: Equatable, Sendable {
    public var format: CaptureRecordingFormat
    public var fps: Int
    public var capturesSystemAudio: Bool
    public var capturesMicrophone: Bool
    public var showsClickRipples: Bool
    public var showsKeystrokes: Bool
    public var maxGIFDimension: Int
    public var maxGIFFrames: Int

    public init(
        format: CaptureRecordingFormat = .mp4,
        fps: Int = 30,
        capturesSystemAudio: Bool = false,
        capturesMicrophone: Bool = false,
        showsClickRipples: Bool = true,
        showsKeystrokes: Bool = false,
        maxGIFDimension: Int = 960,
        maxGIFFrames: Int = 300
    ) {
        self.format = format
        self.fps = max(5, min(60, fps))
        self.capturesSystemAudio = capturesSystemAudio
        self.capturesMicrophone = capturesMicrophone
        self.showsClickRipples = showsClickRipples
        self.showsKeystrokes = showsKeystrokes
        self.maxGIFDimension = max(320, min(1440, maxGIFDimension))
        self.maxGIFFrames = max(30, min(450, maxGIFFrames))
    }

    public var effectiveFPS: Int {
        format == .gif ? min(10, fps) : fps
    }
}

/// Celadon Jade click ripple event composited onto recorded frames (`CAP-P3-04`).
public struct CaptureRecordingClickRipple: Equatable, Sendable {
    public static let lifetimeSeconds: Double = 0.55

    /// Normalized top-left coordinate (`0...1`) inside the recorded region.
    public let normalizedPoint: CGPoint
    public let timestamp: Double
    public let isSecondary: Bool

    public init(normalizedPoint: CGPoint, timestamp: Double, isSecondary: Bool = false) {
        self.normalizedPoint = CGPoint(
            x: min(1.0, max(0.0, normalizedPoint.x)),
            y: min(1.0, max(0.0, normalizedPoint.y))
        )
        self.timestamp = timestamp
        self.isSecondary = isSecondary
    }

    /// Returns normalized animation progress `0...1` at `time`, or `nil` if expired / not yet started.
    public func progress(at time: Double) -> Double? {
        let elapsed = time - timestamp
        guard elapsed >= 0, elapsed <= Self.lifetimeSeconds else { return nil }
        return elapsed / Self.lifetimeSeconds
    }

    public func opacity(at time: Double) -> Double {
        guard let p = progress(at: time) else { return 0 }
        return max(0.0, 1.0 - p)
    }

    public func radiusPixels(at time: Double, canvasMinEdge: CGFloat) -> CGFloat {
        guard let p = progress(at: time) else { return 0 }
        let base = max(14.0, min(42.0, canvasMinEdge * 0.045))
        return base * (0.35 + CGFloat(p) * 1.15)
    }
}

/// Transient keystroke bubble displayed at bottom-center of recorded frames (`CAP-P3-04`).
public struct CaptureRecordingKeystrokeBadge: Equatable, Sendable {
    public static let lifetimeSeconds: Double = 1.35

    public let label: String
    public let timestamp: Double

    public init(label: String, timestamp: Double) {
        self.label = label
        self.timestamp = timestamp
    }

    public func opacity(at time: Double) -> Double {
        let elapsed = time - timestamp
        guard elapsed >= 0, elapsed <= Self.lifetimeSeconds else { return 0 }
        if elapsed < 0.95 { return 1.0 }
        let tail = (elapsed - 0.95) / (Self.lifetimeSeconds - 0.95)
        return max(0.0, 1.0 - tail)
    }

    /// Formats modifier flags and key character into a clean macOS keycap string (e.g. `⇧⌘6`, `⌘C`, `⏎`).
    public static func formatKeystroke(
        characters: String?,
        modifiers: NSEvent.ModifierFlags,
        keyCode: UInt16
    ) -> String? {
        var prefix = ""
        if modifiers.contains(.control) { prefix.append("⌃") }
        if modifiers.contains(.option) { prefix.append("⌥") }
        if modifiers.contains(.shift) { prefix.append("⇧") }
        if modifiers.contains(.command) { prefix.append("⌘") }

        let keySymbol: String
        switch keyCode {
        case 36, 76: keySymbol = "⏎"
        case 48: keySymbol = "⇥"
        case 49: keySymbol = "Space"
        case 51: keySymbol = "⌫"
        case 53: keySymbol = "⎋"
        case 123: keySymbol = "←"
        case 124: keySymbol = "→"
        case 125: keySymbol = "↓"
        case 126: keySymbol = "↑"
        default:
            let cleaned = (characters ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !cleaned.isEmpty else { return nil }
            keySymbol = cleaned
        }

        // Only echo meaningful shortcuts or special navigation keys (avoid leaking plain typing passwords/sentences).
        let isSpecialKey = [36, 48, 49, 51, 53, 76, 123, 124, 125, 126].contains(keyCode)
        let hasCommandOrControl = modifiers.contains(.command) || modifiers.contains(.control) || modifiers.contains(.option)
        guard hasCommandOrControl || isSpecialKey else { return nil }
        return "\(prefix)\(keySymbol)"
    }
}

/// Pure CoreGraphics overlay compositor rendering Celadon click ripples & keystroke bubbles onto recorded frames (`CAP-P3-04`).
public enum CaptureRecordingOverlayCompositor {
    public static func composite(
        frame: CGImage,
        at timestamp: Double,
        ripples: [CaptureRecordingClickRipple],
        keystroke: CaptureRecordingKeystrokeBadge?
    ) -> CGImage {
        let activeRipples = ripples.filter { $0.progress(at: timestamp) != nil }
        let activeKeyOpacity = keystroke?.opacity(at: timestamp) ?? 0
        guard !activeRipples.isEmpty || activeKeyOpacity > 0.01 else { return frame }

        let w = frame.width
        let h = frame.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return frame
        }

        ctx.draw(frame, in: CGRect(x: 0, y: 0, width: w, height: h))
        let minEdge = CGFloat(min(w, h))

        // 1. Draw Celadon Jade click ripples (or Vermilion ring on secondary/right-click)
        for ripple in activeRipples {
            let alpha = CGFloat(ripple.opacity(at: timestamp))
            let radius = ripple.radiusPixels(at: timestamp, canvasMinEdge: minEdge)
            let cx = ripple.normalizedPoint.x * CGFloat(w)
            // Flip top-left normalized Y to CoreGraphics bottom-left Y
            let cy = CGFloat(h) - ripple.normalizedPoint.y * CGFloat(h)

            let strokeColor: CGColor = ripple.isSecondary
                ? CGColor(srgbRed: 0.851, green: 0.310, blue: 0.239, alpha: alpha * 0.95)
                : CGColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: alpha * 0.95)
            let fillColor: CGColor = ripple.isSecondary
                ? CGColor(srgbRed: 0.851, green: 0.310, blue: 0.239, alpha: alpha * 0.20)
                : CGColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: alpha * 0.24)

            let ringRect = CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)
            ctx.saveGState()
            ctx.setFillColor(fillColor)
            ctx.fillEllipse(in: ringRect)
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(max(2.0, minEdge * 0.0045))
            ctx.strokeEllipse(in: ringRect)
            ctx.restoreGState()
        }

        // 2. Draw floating keystroke pill at bottom-center
        if let badge = keystroke, activeKeyOpacity > 0.01, !badge.label.isEmpty {
            let fontSize = max(14.0, min(28.0, minEdge * 0.036))
            let font = CTFontCreateWithName("SFMono-Semibold" as CFString, fontSize, nil)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: CGColor(srgbRed: 0.95, green: 0.99, blue: 0.97, alpha: CGFloat(activeKeyOpacity))
            ]
            let attrStr = NSAttributedString(string: badge.label, attributes: attrs)
            let line = CTLineCreateWithAttributedString(attrStr)
            let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
            let padX = fontSize * 0.72
            let padY = fontSize * 0.38
            let pillW = bounds.width + padX * 2
            let pillH = bounds.height + padY * 2
            let pillRect = CGRect(
                x: (CGFloat(w) - pillW) * 0.5,
                y: max(14.0, CGFloat(h) * 0.055),
                width: pillW,
                height: pillH
            )
            let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH * 0.5, cornerHeight: pillH * 0.5, transform: nil)
            ctx.saveGState()
            ctx.addPath(pillPath)
            ctx.setFillColor(CGColor(srgbRed: 0.055, green: 0.095, blue: 0.082, alpha: CGFloat(activeKeyOpacity) * 0.86))
            ctx.fillPath()
            ctx.addPath(pillPath)
            ctx.setStrokeColor(CGColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: CGFloat(activeKeyOpacity) * 0.85))
            ctx.setLineWidth(max(1.2, fontSize * 0.07))
            ctx.strokePath()
            ctx.textPosition = CGPoint(
                x: pillRect.minX + padX - bounds.origin.x,
                y: pillRect.minY + padY - bounds.origin.y
            )
            CTLineDraw(line, ctx)
            ctx.restoreGState()
        }

        return ctx.makeImage() ?? frame
    }
}

/// Normalized head/tail trim range (`0...1`) for Quick Recordings (`CAP-P3-04`).
public struct CaptureRecordingTrimRange: Equatable, Sendable {
    public let startFraction: Double
    public let endFraction: Double

    public init(startFraction: Double = 0.0, endFraction: Double = 1.0) {
        let lo = min(0.95, max(0.0, min(startFraction, endFraction)))
        let hi = min(1.0, max(lo + 0.05, max(startFraction, endFraction)))
        self.startFraction = lo
        self.endFraction = hi
    }

    public var isFullRange: Bool {
        startFraction <= 0.001 && endFraction >= 0.999
    }
}

/// Pure native head/tail trimmer for both animated GIF (`ImageIO`) and MP4 (`AVAssetExportSession`) (`CAP-P3-04`).
public enum CaptureRecordingTrimmer {
    /// Trims an animated GIF's frame range while preserving per-frame delays and loop count.
    public static func trimGIF(data: Data, range: CaptureRecordingTrimRange) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count >= 1 else { return nil }
        if range.isFullRange { return data }

        let startIdx = max(0, min(count - 1, Int((Double(count) * range.startFraction).rounded(.down))))
        let endIdx = max(startIdx, min(count - 1, Int((Double(count) * range.endFraction).rounded(.up)) - 1))

        var frames: [(image: CGImage, delaySeconds: Double)] = []
        for idx in startIdx...endIdx {
            guard let img = CGImageSourceCreateImageAtIndex(source, idx, nil) else { continue }
            var delay = 0.10
            if let props = CGImageSourceCopyPropertiesAtIndex(source, idx, nil) as? [CFString: Any],
               let gifProps = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
                if let unclamped = gifProps[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0 {
                    delay = unclamped
                } else if let clamped = gifProps[kCGImagePropertyGIFDelayTime] as? Double, clamped > 0 {
                    delay = clamped
                }
            }
            frames.append((img, delay))
        }
        guard !frames.isEmpty else { return nil }
        return CaptureDiffCurtainEngine.encodeAnimatedGIF(frames: frames, maxDimension: 1440)
    }

    /// Trims an MP4 recording non-destructively via native `AVAssetExportSession`.
    public static func trimMP4(
        sourceURL: URL,
        outputURL: URL,
        range: CaptureRecordingTrimRange
    ) async throws -> URL {
        if range.isFullRange {
            try? FileManager.default.removeItem(at: outputURL)
            try FileManager.default.copyItem(at: sourceURL, to: outputURL)
            return outputURL
        }
        let asset = AVURLAsset(url: sourceURL)
        let duration = try await asset.load(.duration)
        let totalSeconds = CMTimeGetSeconds(duration)
        guard totalSeconds.isFinite, totalSeconds > 0.1 else {
            try? FileManager.default.removeItem(at: outputURL)
            try FileManager.default.copyItem(at: sourceURL, to: outputURL)
            return outputURL
        }
        let startTime = CMTime(seconds: totalSeconds * range.startFraction, preferredTimescale: 600)
        let endTime = CMTime(seconds: totalSeconds * range.endFraction, preferredTimescale: 600)
        let timeRange = CMTimeRangeFromTimeToTime(start: startTime, end: endTime)

        try? FileManager.default.removeItem(at: outputURL)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw NSError(domain: "WeavePivot.CaptureRecording", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unable to create AVAssetExportSession"])
        }
        exporter.timeRange = timeRange
        try await exporter.export(to: outputURL, as: .mp4)
        return outputURL
    }
}

/// Completed lightweight recording result ready for Desk, Quick Access drag-out, and optional head/tail trimming (`CAP-P3-04`).
public struct CaptureRecordingResult: Equatable, Sendable {
    public let format: CaptureRecordingFormat
    public let data: Data
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let durationSeconds: Double
    public let frameCount: Int
    public let previewImageData: Data?
    public let fileURL: URL?

    public init(
        format: CaptureRecordingFormat,
        data: Data,
        pixelWidth: Int,
        pixelHeight: Int,
        durationSeconds: Double,
        frameCount: Int,
        previewImageData: Data? = nil,
        fileURL: URL? = nil
    ) {
        self.format = format
        self.data = data
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.durationSeconds = durationSeconds
        self.frameCount = frameCount
        self.previewImageData = previewImageData
        self.fileURL = fileURL
    }
}

/// Observable state model powering the minimal floating Liquid Celadon Quick Recording HUD (`CAP-P3-04`).
@MainActor
@Observable
public final class CaptureRecordingHUDState {
    public var options: CaptureRecordingOptions
    public var isRecording: Bool = false
    public var isPaused: Bool = false
    public var elapsedSeconds: Double = 0
    public var capturedFrames: Int = 0
    public var statusMessage: String?

    public init(options: CaptureRecordingOptions = CaptureRecordingOptions()) {
        self.options = options
    }

    public var formattedElapsed: String {
        let total = max(0, Int(elapsedSeconds.rounded(.down)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// Pure deterministic PTS timeline tracker that removes paused intervals from MP4 video/audio timestamps (`P2-16`).
public struct CaptureRecordingPTSAdjuster: Sendable, Equatable {
    public private(set) var isPaused: Bool = false
    private var pauseStartPTS: CMTime?
    public private(set) var accumulatedPausedPTS: CMTime = .zero
    private var lastAdjustedVideoPTS: CMTime?

    public init() {}

    public mutating func setPaused(_ paused: Bool) {
        isPaused = paused
    }

    /// Processes a raw video frame timestamp. Returns `nil` while paused or when non-monotonic.
    public mutating func nextVideoPTS(for rawPTS: CMTime) -> CMTime? {
        guard rawPTS.isValid, rawPTS.isNumeric else { return nil }
        if isPaused {
            if pauseStartPTS == nil {
                pauseStartPTS = rawPTS
            }
            return nil
        }
        if let pausedAt = pauseStartPTS {
            let delta = CMTimeSubtract(rawPTS, pausedAt)
            if delta.isValid, delta.isNumeric, CMTimeCompare(delta, .zero) > 0 {
                accumulatedPausedPTS = CMTimeAdd(accumulatedPausedPTS, delta)
            }
            pauseStartPTS = nil
        }
        let adjusted = CMTimeSubtract(rawPTS, accumulatedPausedPTS)
        if let last = lastAdjustedVideoPTS, CMTimeCompare(adjusted, last) <= 0 {
            return nil
        }
        lastAdjustedVideoPTS = adjusted
        return adjusted
    }

    /// Adjusts an audio sample timestamp against the accumulated pause offset. Returns `nil` while paused.
    public func adjustedAudioPTS(for rawPTS: CMTime) -> CMTime? {
        guard !isPaused, rawPTS.isValid, rawPTS.isNumeric else { return nil }
        return CMTimeSubtract(rawPTS, accumulatedPausedPTS)
    }
}

/// Dedicated off-MainActor media encoding pipeline for `CaptureQuickRecorderSession` (`P1-14`, `P2-16`).
/// All `CIContext`, overlay compositing, `AVAssetWriter`, and GIF/MP4 I/O run exclusively on `pipelineQueue`.
private final class CaptureQuickRecorderPipeline: @unchecked Sendable {
    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    private let pipelineQueue = DispatchQueue(label: "com.weavepivot.capture.quickrecord.pipeline", qos: .userInitiated)
    private let options: CaptureRecordingOptions
    private let width: Int
    private let height: Int
    private let onFrameRecorded: @Sendable (Int) -> Void

    private var videoWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var audioInput: AVAssetWriterInput?
    private var tempMP4URL: URL?
    private var gifFrames: [(image: CGImage, delaySeconds: Double)] = []
    private var previewPosterPNG: Data?
    private var lastFrameTimestamp: Double = -1
    private var sessionStartedWriting = false
    private var frameCount = 0
    private var isStopped = false
    private var ptsAdjuster = CaptureRecordingPTSAdjuster()

    private var activeRipples: [CaptureRecordingClickRipple] = []
    private var latestKeystroke: CaptureRecordingKeystrokeBadge?

    init(
        options: CaptureRecordingOptions,
        width: Int,
        height: Int,
        onFrameRecorded: @escaping @Sendable (Int) -> Void
    ) {
        self.options = options
        self.width = width
        self.height = height
        self.onFrameRecorded = onFrameRecorded
    }

    func prepareMP4WriterIfNeeded() throws {
        guard options.format == .mp4 else { return }
        var setupError: Error?
        pipelineQueue.sync {
            do {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("weavepivot-rec-\(UUID().uuidString).mp4")
                try? FileManager.default.removeItem(at: url)
                let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
                let videoSettings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: width,
                    AVVideoHeightKey: height,
                    AVVideoCompressionPropertiesKey: [
                        AVVideoAverageBitRateKey: max(2_000_000, width * height * 6),
                        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                    ]
                ]
                let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
                vInput.expectsMediaDataInRealTime = true
                let adaptorAttrs: [String: Any] = [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: width,
                    kCVPixelBufferHeightKey as String: height
                ]
                let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                    assetWriterInput: vInput,
                    sourcePixelBufferAttributes: adaptorAttrs
                )
                if writer.canAdd(vInput) { writer.add(vInput) }

                var aInput: AVAssetWriterInput?
                if options.capturesSystemAudio {
                    let audioSettings: [String: Any] = [
                        AVFormatIDKey: kAudioFormatMPEG4AAC,
                        AVNumberOfChannelsKey: 2,
                        AVSampleRateKey: 48_000,
                        AVEncoderBitRateKey: 128_000
                    ]
                    let input = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                    input.expectsMediaDataInRealTime = true
                    if writer.canAdd(input) {
                        writer.add(input)
                        aInput = input
                    }
                }

                self.videoWriter = writer
                self.videoInput = vInput
                self.pixelAdaptor = adaptor
                self.audioInput = aInput
                self.tempMP4URL = url
            } catch {
                setupError = error
            }
        }
        if let setupError { throw setupError }
    }

    func setPaused(_ paused: Bool) {
        pipelineQueue.async {
            self.ptsAdjuster.setPaused(paused)
        }
    }

    func appendRipple(_ ripple: CaptureRecordingClickRipple) {
        pipelineQueue.async {
            guard !self.isStopped else { return }
            self.activeRipples.append(ripple)
        }
    }

    func setLatestKeystroke(_ badge: CaptureRecordingKeystrokeBadge) {
        pipelineQueue.async {
            guard !self.isStopped else { return }
            self.latestKeystroke = badge
        }
    }

    func pruneRipples(before cutoff: Double) {
        pipelineQueue.async {
            self.activeRipples.removeAll { $0.timestamp < cutoff }
        }
    }

    func enqueueSampleBuffer(_ boxedBuffer: SendableSampleBufferBox, type: SCStreamOutputType, effectiveTime: Double) {
        pipelineQueue.async {
            self.processSampleBuffer(boxedBuffer.buffer, type: type, effectiveTime: effectiveTime)
        }
    }

    func finish(totalElapsed: Double) async -> CaptureRecordingResult? {
        enum FinishPlan {
            case gif(frames: [(image: CGImage, delaySeconds: Double)], poster: Data?)
            case mp4(writer: AVAssetWriter, vIn: AVAssetWriterInput?, aIn: AVAssetWriterInput?, url: URL, frameCount: Int, poster: Data?)
            case none
        }

        let plan: FinishPlan = await withCheckedContinuation { cont in
            pipelineQueue.async {
                self.isStopped = true
                switch self.options.format {
                case .gif:
                    let frames = self.gifFrames
                    let poster = self.previewPosterPNG
                    self.gifFrames = []
                    self.previewPosterPNG = nil
                    cont.resume(returning: frames.isEmpty ? .none : .gif(frames: frames, poster: poster))
                case .mp4:
                    let writer = self.videoWriter
                    let vIn = self.videoInput
                    let aIn = self.audioInput
                    let url = self.tempMP4URL
                    let started = self.sessionStartedWriting
                    let count = self.frameCount
                    let poster = self.previewPosterPNG
                    self.videoWriter = nil
                    self.videoInput = nil
                    self.pixelAdaptor = nil
                    self.audioInput = nil
                    self.tempMP4URL = nil
                    self.previewPosterPNG = nil
                    guard let writer, let url, started else {
                        if let url { try? FileManager.default.removeItem(at: url) }
                        cont.resume(returning: .none)
                        return
                    }
                    cont.resume(returning: .mp4(writer: writer, vIn: vIn, aIn: aIn, url: url, frameCount: count, poster: poster))
                }
            }
        }

        let w = max(16, width)
        let h = max(16, height)
        switch plan {
        case .none:
            return nil
        case .gif(let frames, let poster):
            let maxDim = options.maxGIFDimension
            return await Task.detached(priority: .userInitiated) {
                guard let gifData = CaptureDiffCurtainEngine.encodeAnimatedGIF(
                    frames: frames,
                    maxDimension: maxDim
                ) else {
                    return nil
                }
                return CaptureRecordingResult(
                    format: .gif,
                    data: gifData,
                    pixelWidth: w,
                    pixelHeight: h,
                    durationSeconds: totalElapsed,
                    frameCount: frames.count,
                    previewImageData: poster
                )
            }.value
        case .mp4(let writer, let vIn, let aIn, let url, let count, let poster):
            vIn?.markAsFinished()
            aIn?.markAsFinished()
            await writer.finishWriting()
            return await Task.detached(priority: .userInitiated) {
                defer { try? FileManager.default.removeItem(at: url) }
                guard writer.status == .completed,
                      let mp4Data = try? Data(contentsOf: url, options: .mappedIfSafe),
                      !mp4Data.isEmpty else {
                    return nil
                }
                return CaptureRecordingResult(
                    format: .mp4,
                    data: mp4Data,
                    pixelWidth: w,
                    pixelHeight: h,
                    durationSeconds: totalElapsed,
                    frameCount: count,
                    previewImageData: poster
                )
            }.value
        }
    }

    func cancelAndDiscard() {
        pipelineQueue.async {
            self.discardResourcesLocked()
        }
    }

    func abortSync() {
        pipelineQueue.sync {
            self.discardResourcesLocked()
        }
    }

    private func discardResourcesLocked() {
        isStopped = true
        videoWriter?.cancelWriting()
        videoWriter = nil
        videoInput = nil
        pixelAdaptor = nil
        audioInput = nil
        if let url = tempMP4URL {
            try? FileManager.default.removeItem(at: url)
            tempMP4URL = nil
        }
        gifFrames = []
        previewPosterPNG = nil
        activeRipples = []
        latestKeystroke = nil
    }

    private func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, type: SCStreamOutputType, effectiveTime: Double) {
        guard !isStopped, !ptsAdjuster.isPaused else {
            if type == .screen, !isStopped {
                let rawPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                _ = ptsAdjuster.nextVideoPTS(for: rawPTS)
            }
            return
        }
        guard CMSampleBufferIsValid(sampleBuffer), CMSampleBufferDataIsReady(sampleBuffer) else { return }

        if type == .audio {
            guard sessionStartedWriting, let audioInput, audioInput.isReadyForMoreMediaData else { return }
            let offset = ptsAdjuster.accumulatedPausedPTS
            if CMTimeCompare(offset, .zero) > 0,
               let shifted = Self.offsetSampleBufferTiming(sampleBuffer, by: CMTimeMultiply(offset, multiplier: -1)) {
                audioInput.append(shifted)
            } else {
                audioInput.append(sampleBuffer)
            }
            return
        }

        let rawPTS = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let adjustedPTS: CMTime
        if options.format == .mp4 {
            guard let pts = ptsAdjuster.nextVideoPTS(for: rawPTS) else { return }
            adjustedPTS = pts
        } else {
            adjustedPTS = rawPTS
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let rawCG = Self.sharedCIContext.createCGImage(ciImage, from: ciImage.extent) else { return }

        let composited: CGImage
        if options.showsClickRipples || options.showsKeystrokes {
            let ripples = options.showsClickRipples ? activeRipples : []
            let key = options.showsKeystrokes ? latestKeystroke : nil
            composited = CaptureRecordingOverlayCompositor.composite(
                frame: rawCG,
                at: effectiveTime,
                ripples: ripples,
                keystroke: key
            )
        } else {
            composited = rawCG
        }

        if previewPosterPNG == nil {
            previewPosterPNG = CaptureFlowImageService.encodePNG(composited)
        }

        switch options.format {
        case .gif:
            guard gifFrames.count < options.maxGIFFrames else { return }
            let delay = lastFrameTimestamp >= 0
                ? max(0.05, min(0.5, effectiveTime - lastFrameTimestamp))
                : (1.0 / Double(options.effectiveFPS))
            lastFrameTimestamp = effectiveTime
            let scaled = CaptureDiffCurtainEngine.downscaleIfNeeded(composited, maxDimension: options.maxGIFDimension)
            gifFrames.append((scaled, delay))
            frameCount += 1
            onFrameRecorded(frameCount)

        case .mp4:
            guard let writer = videoWriter, let vInput = videoInput, let adaptor = pixelAdaptor else { return }
            if !sessionStartedWriting {
                guard writer.startWriting() else { return }
                writer.startSession(atSourceTime: adjustedPTS)
                sessionStartedWriting = true
            }
            guard vInput.isReadyForMoreMediaData else { return }
            if let buffer = makePixelBuffer(from: composited, pool: adaptor.pixelBufferPool) {
                if adaptor.append(buffer, withPresentationTime: adjustedPTS) {
                    frameCount += 1
                    onFrameRecorded(frameCount)
                }
            }
        }
    }

    private func makePixelBuffer(from image: CGImage, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixelBuffer)
        } else {
            CVPixelBufferCreate(
                nil,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                nil,
                &pixelBuffer
            )
        }
        guard let buffer = pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: base,
            width: CVPixelBufferGetWidth(buffer),
            height: CVPixelBufferGetHeight(buffer),
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)))
        return buffer
    }

    private static func offsetSampleBufferTiming(_ sampleBuffer: CMSampleBuffer, by delta: CMTime) -> CMSampleBuffer? {
        var count: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count) == noErr,
              count > 0 else {
            return nil
        }
        var timings = Array(repeating: CMSampleTimingInfo(), count: count)
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: count, arrayToFill: &timings, entriesNeededOut: &count) == noErr else {
            return nil
        }
        for i in 0..<timings.count {
            if timings[i].presentationTimeStamp.isNumeric {
                timings[i].presentationTimeStamp = CMTimeAdd(timings[i].presentationTimeStamp, delta)
            }
            if timings[i].decodeTimeStamp.isNumeric {
                timings[i].decodeTimeStamp = CMTimeAdd(timings[i].decodeTimeStamp, delta)
            }
        }
        var copy: CMSampleBuffer?
        guard CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: timings.count,
            sampleTimingArray: &timings,
            sampleBufferOut: &copy
        ) == noErr else {
            return nil
        }
        return copy
    }
}

/// Native `ScreenCaptureKit` + `AVAssetWriter` / `ImageIO` lightweight region & window recorder (`CAP-P3-04`).
/// Zero idle overhead when inactive; zero silent Accessibility prompts (keystroke global monitoring activates strictly if `AXIsProcessTrusted()` and `showsKeystrokes` is enabled).
@MainActor
public final class CaptureQuickRecorderSession {
    public let hudState: CaptureRecordingHUDState
    private var stream: SCStream?
    private var streamOutput: StreamOutputRelay?
    private var pipeline: CaptureQuickRecorderPipeline?
    private var targetRegion: CaptureRegion?
    private var startUptime: Double = 0
    private var accumulatedPausedSeconds: Double = 0
    private var pauseStartedUptime: Double?

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var clockTask: Task<Void, Never>?

    public init(options: CaptureRecordingOptions = CaptureRecordingOptions()) {
        self.hudState = CaptureRecordingHUDState(options: options)
    }

    isolated deinit {
        stopMonitorsAndClock()
        pipeline?.abortSync()
    }

    public var isActive: Bool {
        hudState.isRecording
    }

    /// Starts streaming the chosen region (or window) into MP4 or GIF cleanly.
    /// Transactional: any failure rolls back monitors, timers, temp files, and `hudState.isRecording` (`P1-14`).
    public func start(region: CaptureRegion, windowID: CGWindowID? = nil) async throws {
        await cancel()

        hudState.isRecording = true
        hudState.isPaused = false
        hudState.elapsedSeconds = 0
        hudState.capturedFrames = 0
        hudState.statusMessage = nil

        self.targetRegion = region
        self.startUptime = ProcessInfo.processInfo.systemUptime
        self.accumulatedPausedSeconds = 0
        self.pauseStartedUptime = nil

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }

            let filter: SCContentFilter
            if let windowID, let scWindow = content.windows.first(where: { $0.windowID == windowID }) {
                filter = SCContentFilter(desktopIndependentWindow: scWindow)
            } else if let display = content.displays.first(where: { $0.displayID == region.displayID }) ?? content.displays.first {
                filter = SCContentFilter(display: display, excludingWindows: ownWindows)
            } else {
                throw NSError(domain: "WeavePivot.CaptureRecording", code: 1, userInfo: [NSLocalizedDescriptionKey: "No active display found"])
            }

            // Round pixel dimensions to even integers for H.264 compatibility.
            let evenW = max(16, (region.pixelWidth / 2) * 2)
            let evenH = max(16, (region.pixelHeight / 2) * 2)

            let config = SCStreamConfiguration()
            if windowID == nil {
                config.sourceRect = region.displayLocalSourceRect
            }
            config.width = evenW
            config.height = evenH
            config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(hudState.options.effectiveFPS))
            config.showsCursor = true
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.queueDepth = 4
            if hudState.options.format == .mp4 && hudState.options.capturesSystemAudio {
                config.capturesAudio = true
                config.excludesCurrentProcessAudio = true
            }

            let mediaPipeline = CaptureQuickRecorderPipeline(
                options: hudState.options,
                width: evenW,
                height: evenH
            ) { [weak self] recordedCount in
                Task { @MainActor [weak self] in
                    self?.hudState.capturedFrames = recordedCount
                }
            }
            try mediaPipeline.prepareMP4WriterIfNeeded()
            self.pipeline = mediaPipeline

            let capturedStartUptime = self.startUptime
            let relay = StreamOutputRelay { [weak mediaPipeline] boxedBuffer, outputType in
                let elapsed = max(0, ProcessInfo.processInfo.systemUptime - capturedStartUptime)
                mediaPipeline?.enqueueSampleBuffer(boxedBuffer, type: outputType, effectiveTime: elapsed)
            }
            let scStream = SCStream(filter: filter, configuration: config, delegate: nil)
            let videoQueue = DispatchQueue(label: "com.weavepivot.capture.quickrecord.video", qos: .userInitiated)
            try scStream.addStreamOutput(relay, type: .screen, sampleHandlerQueue: videoQueue)
            if hudState.options.format == .mp4 && hudState.options.capturesSystemAudio {
                let audioQueue = DispatchQueue(label: "com.weavepivot.capture.quickrecord.audio", qos: .userInitiated)
                try scStream.addStreamOutput(relay, type: .audio, sampleHandlerQueue: audioQueue)
            }

            self.streamOutput = relay
            self.stream = scStream
            try await scStream.startCapture()
            installInputMonitors()
            startElapsedClockTask()
        } catch {
            await cancel()
            throw error
        }
    }

    public func togglePause() {
        guard hudState.isRecording else { return }
        if hudState.isPaused {
            if let pausedAt = pauseStartedUptime {
                accumulatedPausedSeconds += max(0, ProcessInfo.processInfo.systemUptime - pausedAt)
            }
            pauseStartedUptime = nil
            hudState.isPaused = false
            pipeline?.setPaused(false)
        } else {
            pauseStartedUptime = ProcessInfo.processInfo.systemUptime
            hudState.isPaused = true
            pipeline?.setPaused(true)
        }
    }

    /// Stops recording and returns the finished MP4 or GIF payload ready for Desk & Quick Access.
    public func stopAndFinalize() async -> CaptureRecordingResult? {
        guard hudState.isRecording else { return nil }
        hudState.isRecording = false
        stopMonitorsAndClock()

        let activeStream = stream
        stream = nil
        streamOutput = nil
        if let activeStream {
            try? await activeStream.stopCapture()
        }

        let totalElapsed = max(0.1, hudState.elapsedSeconds)
        let activePipeline = pipeline
        pipeline = nil
        return await activePipeline?.finish(totalElapsed: totalElapsed)
    }

    public func cancel() async {
        hudState.isRecording = false
        hudState.isPaused = false
        stopMonitorsAndClock()
        if let activeStream = stream {
            try? await activeStream.stopCapture()
        }
        stream = nil
        streamOutput = nil
        pipeline?.cancelAndDiscard()
        pipeline = nil
    }

    // MARK: - Private Input & Clock Helpers

    private func currentEffectiveRecordingTime() -> Double {
        let now = ProcessInfo.processInfo.systemUptime
        let livePause = pauseStartedUptime.map { max(0, now - $0) } ?? 0
        return max(0, now - startUptime - accumulatedPausedSeconds - livePause)
    }

    private func startElapsedClockTask() {
        clockTask?.cancel()
        clockTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.hudState.isRecording else { break }
                self.hudState.elapsedSeconds = self.currentEffectiveRecordingTime()
                let cutoff = self.hudState.elapsedSeconds - CaptureRecordingClickRipple.lifetimeSeconds
                self.pipeline?.pruneRipples(before: cutoff)
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func installInputMonitors() {
        if hudState.options.showsClickRipples {
            let mouseMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
            globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseMask) { [weak self] event in
                let pt = NSEvent.mouseLocation
                let isRight = event.type == .rightMouseDown
                Task { @MainActor [weak self] in
                    self?.recordMouseClick(atScreenPoint: pt, isSecondary: isRight)
                }
            }
            localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseMask) { [weak self] event in
                let pt = NSEvent.mouseLocation
                let isRight = event.type == .rightMouseDown
                self?.recordMouseClick(atScreenPoint: pt, isSecondary: isRight)
                return event
            }
        }

        // Strict zero-silent-prompt & Secure Event Input discipline (`P1-14`):
        // Keystroke monitors only install when explicitly opted-in, and suppress all capture while password input is active.
        if hudState.options.showsKeystrokes {
            if AXIsProcessTrusted() {
                globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard !IsSecureEventInputEnabled() else { return }
                    if let label = CaptureRecordingKeystrokeBadge.formatKeystroke(
                        characters: event.charactersIgnoringModifiers,
                        modifiers: event.modifierFlags,
                        keyCode: event.keyCode
                    ) {
                        Task { @MainActor [weak self] in
                            self?.recordKeystroke(label: label)
                        }
                    }
                }
            }
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard !IsSecureEventInputEnabled() else { return event }
                if let label = CaptureRecordingKeystrokeBadge.formatKeystroke(
                    characters: event.charactersIgnoringModifiers,
                    modifiers: event.modifierFlags,
                    keyCode: event.keyCode
                ) {
                    self?.recordKeystroke(label: label)
                }
                return event
            }
        }
    }

    private func recordMouseClick(atScreenPoint screenPoint: CGPoint, isSecondary: Bool) {
        guard hudState.isRecording, !hudState.isPaused, let region = targetRegion else { return }
        let rect = region.globalPointsRect
        guard rect.width > 1, rect.height > 1, rect.contains(screenPoint) else { return }
        let normX = (screenPoint.x - rect.minX) / rect.width
        // AppKit screen coordinates have bottom-left Y; convert to top-left normalized Y.
        let normY = 1.0 - ((screenPoint.y - rect.minY) / rect.height)
        pipeline?.appendRipple(
            CaptureRecordingClickRipple(
                normalizedPoint: CGPoint(x: normX, y: normY),
                timestamp: currentEffectiveRecordingTime(),
                isSecondary: isSecondary
            )
        )
    }

    private func recordKeystroke(label: String) {
        guard hudState.isRecording, !hudState.isPaused, !IsSecureEventInputEnabled() else { return }
        pipeline?.setLatestKeystroke(
            CaptureRecordingKeystrokeBadge(label: label, timestamp: currentEffectiveRecordingTime())
        )
    }

    private func stopMonitorsAndClock() {
        clockTask?.cancel()
        clockTask = nil
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m); globalMouseMonitor = nil }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m); localMouseMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
    }
}

private struct SendableSampleBufferBox: @unchecked Sendable {
    let buffer: CMSampleBuffer
}

private final class StreamOutputRelay: NSObject, SCStreamOutput, @unchecked Sendable {
    private let handler: @Sendable (SendableSampleBufferBox, SCStreamOutputType) -> Void

    init(handler: @escaping @Sendable (SendableSampleBufferBox, SCStreamOutputType) -> Void) {
        self.handler = handler
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        handler(SendableSampleBufferBox(buffer: sampleBuffer), type)
    }
}

/// Floating Liquid Celadon pill HUD displayed at screen bottom-center while Quick Recording is active (`CAP-P3-04`).
@MainActor
public final class CaptureRecordingHUDPanel: NSPanel {
    public init(
        state: CaptureRecordingHUDState,
        localize: @escaping (String) -> String,
        onTogglePause: @escaping @MainActor () -> Void,
        onStop: @escaping @MainActor () -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        let size = CGSize(width: 396, height: 52)
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = CGPoint(x: screen.midX - size.width * 0.5, y: screen.minY + 28)
        super.init(
            contentRect: CGRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false

        contentView = NSHostingView(
            rootView: CaptureRecordingHUDView(
                state: state,
                localize: localize,
                onTogglePause: onTogglePause,
                onStop: onStop,
                onCancel: onCancel
            )
            .environment(\.jadeTooltipActiveAlways, true)
        )
    }
}

private struct CaptureRecordingHUDView: View {
    @Bindable var state: CaptureRecordingHUDState
    let localize: (String) -> String
    let onTogglePause: @MainActor () -> Void
    let onStop: @MainActor () -> Void
    let onCancel: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(state.isPaused ? JadePalette.starGold : JadePalette.pdfRed)
                .frame(width: 9, height: 9)

            Text(state.formattedElapsed)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(JadePalette.ink)

            JadeTagPill(title: state.options.format.displayLabel, material: .imperialEmerald, emphasis: .soft)

            Spacer(minLength: 4)

            JadeIconButton(
                icon: .clickRipple,
                title: localize("capture.record.clickRipples"),
                selected: state.options.showsClickRipples,
                size: 28
            ) {
                state.options.showsClickRipples.toggle()
            }

            JadeIconButton(
                icon: .command,
                title: localize("capture.record.keystrokes"),
                selected: state.options.showsKeystrokes,
                size: 28
            ) {
                state.options.showsKeystrokes.toggle()
            }

            JadeIconButton(
                icon: state.isPaused ? .play : .pause,
                title: localize(state.isPaused ? "capture.record.resume" : "capture.record.pause"),
                size: 28
            ) {
                onTogglePause()
            }

            JadePill(
                localize("capture.record.stop"),
                icon: .stop,
                selected: true,
                height: 30,
                horizontalPadding: 11
            ) {
                onStop()
            }

            JadeIconButton(
                icon: .xmark,
                title: localize("component.action.cancel"),
                size: 28
            ) {
                onCancel()
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .jadeSurface(.floatingGlass, radius: 26)
    }
}
