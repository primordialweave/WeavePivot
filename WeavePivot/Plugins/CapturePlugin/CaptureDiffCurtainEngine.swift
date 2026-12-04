import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Visual comparison mode inside a Diff Curtain Jade Pin (`CAP-P3-01`).
public enum CaptureDiffComparisonMode: String, CaseIterable, Codable, Sendable, Equatable {
    /// Interactive horizontal split curtain (left = before, right = after).
    case curtainSplit
    /// Translucent overlay blending `after` over `before`.
    case opacityBlend
}

/// Export style for animated Before/After comparison GIFs (`CAP-P3-01`).
public enum CaptureDiffGIFStyle: String, CaseIterable, Codable, Sendable, Equatable {
    /// Classic crisp 2-frame Before ↔ After toggle.
    case twoFrameFlip
    /// Smooth Celadon curtain wipe sweeping back and forth.
    case curtainWipe
}

/// Pure native CoreGraphics + ImageIO engine for pixel Diff Curtain compositing and animated GIF export (`CAP-P3-01`, `CAP-P3-04`).
public enum CaptureDiffCurtainEngine {
    /// Clamps a curtain split fraction to visible bounds (`0.0...1.0`).
    public static func clampedSplit(_ fraction: CGFloat) -> CGFloat {
        min(1.0, max(0.0, fraction))
    }

    /// Renders a single comparison frame between `before` and `after` images using either split-curtain or opacity blend.
    public static func renderComparisonFrame(
        before: CGImage,
        after: CGImage,
        mode: CaptureDiffComparisonMode,
        splitFraction: CGFloat = 0.5,
        blendOpacity: Double = 0.5,
        showDivider: Bool = true
    ) -> CGImage? {
        let width = max(before.width, after.width)
        let height = max(before.height, after.height)
        guard width >= 2, height >= 2 else { return nil }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let canvasRect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.interpolationQuality = .high
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.10, alpha: 1.0))
        ctx.fill(canvasRect)

        // Draw `before` across the full canvas (aspect-fitted centered if sizes differ).
        let beforeRect = aspectFitRect(for: CGSize(width: before.width, height: before.height), in: canvasRect)
        let afterRect = aspectFitRect(for: CGSize(width: after.width, height: after.height), in: canvasRect)
        ctx.draw(before, in: beforeRect)

        switch mode {
        case .curtainSplit:
            let split = clampedSplit(splitFraction)
            let dividerX = (CGFloat(width) * split).rounded()
            let rightRect = CGRect(x: dividerX, y: 0, width: CGFloat(width) - dividerX, height: CGFloat(height))
            if rightRect.width > 0 {
                ctx.saveGState()
                ctx.clip(to: rightRect)
                ctx.draw(after, in: afterRect)
                ctx.restoreGState()
            }
            if showDivider, split > 0.01, split < 0.99 {
                drawCeladonCurtainDivider(in: ctx, x: dividerX, height: CGFloat(height))
            }

        case .opacityBlend:
            let alpha = min(1.0, max(0.0, blendOpacity))
            if alpha > 0.001 {
                ctx.saveGState()
                ctx.setAlpha(CGFloat(alpha))
                ctx.draw(after, in: afterRect)
                ctx.restoreGState()
            }
        }

        return ctx.makeImage()
    }

    /// Exports an animated Before/After comparison GIF (`CAP-P3-01`) with 100% native `ImageIO`.
    public static func exportDiffGIF(
        before: CGImage,
        after: CGImage,
        style: CaptureDiffGIFStyle = .twoFrameFlip,
        maxDimension: Int = 960
    ) -> Data? {
        let scaledBefore = downscaleIfNeeded(before, maxDimension: maxDimension)
        let scaledAfter = downscaleIfNeeded(after, maxDimension: maxDimension)

        var frames: [(image: CGImage, delaySeconds: Double)] = []
        switch style {
        case .twoFrameFlip:
            if let f1 = renderComparisonFrame(before: scaledBefore, after: scaledAfter, mode: .curtainSplit, splitFraction: 1.0, showDivider: false),
               let f2 = renderComparisonFrame(before: scaledBefore, after: scaledAfter, mode: .curtainSplit, splitFraction: 0.0, showDivider: false) {
                frames = [(f1, 0.90), (f2, 0.90)]
            }

        case .curtainWipe:
            // Smooth forward + hold + reverse curtain sweep (12 frames total, compact & crisp).
            let stops: [(CGFloat, Double)] = [
                (0.95, 0.45), (0.78, 0.09), (0.58, 0.09), (0.38, 0.09), (0.20, 0.09), (0.05, 0.55),
                (0.20, 0.09), (0.38, 0.09), (0.58, 0.09), (0.78, 0.09)
            ]
            for (split, delay) in stops {
                if let frame = renderComparisonFrame(
                    before: scaledBefore,
                    after: scaledAfter,
                    mode: .curtainSplit,
                    splitFraction: split,
                    showDivider: true
                ) {
                    frames.append((frame, delay))
                }
            }
        }

        guard !frames.isEmpty else { return nil }
        return encodeAnimatedGIF(frames: frames, maxDimension: maxDimension)
    }

    /// Encodes an ordered array of `(CGImage, delaySeconds)` frames into a looping animated GIF (`ImageIO` native).
    public static func encodeAnimatedGIF(
        frames: [(image: CGImage, delaySeconds: Double)],
        maxDimension: Int = 1280,
        loopCount: Int = 0
    ) -> Data? {
        guard !frames.isEmpty else { return nil }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            UTType.gif.identifier as CFString,
            frames.count,
            nil
        ) else {
            return nil
        }

        let fileProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: loopCount
            ]
        ]
        CGImageDestinationSetProperties(dest, fileProperties as CFDictionary)

        for entry in frames {
            let scaled = downscaleIfNeeded(entry.image, maxDimension: maxDimension)
            let delay = max(0.03, entry.delaySeconds)
            let frameProperties: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: delay,
                    kCGImagePropertyGIFUnclampedDelayTime: delay
                ]
            ]
            CGImageDestinationAddImage(dest, scaled, frameProperties as CFDictionary)
        }

        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }

    /// Downscales a `CGImage` proportionally if either edge exceeds `maxDimension`.
    public static func downscaleIfNeeded(_ image: CGImage, maxDimension: Int) -> CGImage {
        let maxEdge = max(image.width, image.height)
        guard maxDimension >= 32, maxEdge > maxDimension else { return image }
        let ratio = CGFloat(maxDimension) / CGFloat(maxEdge)
        let targetW = max(2, Int((CGFloat(image.width) * ratio).rounded()))
        let targetH = max(2, Int((CGFloat(image.height) * ratio).rounded()))
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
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

    private static func aspectFitRect(for source: CGSize, in bounds: CGRect) -> CGRect {
        guard source.width > 0, source.height > 0, bounds.width > 0, bounds.height > 0 else { return bounds }
        let scale = min(bounds.width / source.width, bounds.height / source.height)
        let w = (source.width * scale).rounded()
        let h = (source.height * scale).rounded()
        return CGRect(
            x: bounds.midX - w * 0.5,
            y: bounds.midY - h * 0.5,
            width: w,
            height: h
        )
    }

    private static func drawCeladonCurtainDivider(in ctx: CGContext, x: CGFloat, height: CGFloat) {
        ctx.saveGState()
        let lineW = max(2.0, height / 360.0)
        // Soft white optical halo + Celadon jade seam line
        ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.78))
        ctx.setLineWidth(lineW + 2.0)
        ctx.move(to: CGPoint(x: x, y: 0))
        ctx.addLine(to: CGPoint(x: x, y: height))
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: 0.96))
        ctx.setLineWidth(lineW)
        ctx.move(to: CGPoint(x: x, y: 0))
        ctx.addLine(to: CGPoint(x: x, y: height))
        ctx.strokePath()

        // Center Celadon jade handle capsule
        let pillW = max(14.0, lineW * 6.5)
        let pillH = max(34.0, lineW * 16.0)
        let pillRect = CGRect(x: x - pillW * 0.5, y: height * 0.5 - pillH * 0.5, width: pillW, height: pillH)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillW * 0.5, cornerHeight: pillW * 0.5, transform: nil)
        ctx.addPath(pillPath)
        ctx.setFillColor(CGColor(srgbRed: 0.122, green: 0.561, blue: 0.431, alpha: 0.94))
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.85))
        ctx.setLineWidth(max(1.2, lineW * 0.6))
        ctx.strokePath()
        ctx.restoreGState()
    }
}
