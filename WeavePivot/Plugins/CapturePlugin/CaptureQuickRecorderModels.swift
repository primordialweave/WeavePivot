import AppKit
import ApplicationServices
@preconcurrency import AVFoundation
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI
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
    static let minimumSpan = 0.05

    public let startFraction: Double
    public let endFraction: Double

    public init(startFraction: Double = 0.0, endFraction: Double = 1.0) {
        let lo = min(1 - Self.minimumSpan, max(0.0, min(startFraction, endFraction)))
        let hi = min(1.0, max(lo + Self.minimumSpan, max(startFraction, endFraction)))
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
    public var options: CaptureRecordingOptions {
        didSet {
            if oldValue.showsClickRipples != options.showsClickRipples ||
                oldValue.showsKeystrokes != options.showsKeystrokes {
                onInputOptionsChanged?()
            }
        }
    }
    @ObservationIgnored var onInputOptionsChanged: (() -> Void)?
    public var isRecording: Bool = false
    public var isPaused: Bool = false
    public var elapsedSeconds: Double = 0
    public var capturedFrames: Int = 0
    public var statusMessage: String?
    var needsKeystrokeAccessibility = false
    var latestKeystroke: CaptureRecordingKeystrokeBadge?

    public init(options: CaptureRecordingOptions = CaptureRecordingOptions()) {
        self.options = options
    }

    public var formattedElapsed: String {
        let total = max(0, Int(elapsedSeconds.rounded(.down)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

/// Dedicated off-MainActor media encoding pipeline for `CaptureQuickRecorderSession` (`P1-14`, `P2-16`).
/// All `CIContext`, overlay compositing, `AVAssetWriter`, and GIF/MP4 I/O run exclusively on `pipelineQueue`.
