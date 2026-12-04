import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

/// Multi-image stitching direction for Capture × Weave Flow pipelines (`CAP-P3-03`).
public enum CaptureStitchAxis: String, CaseIterable, Codable, Sendable, Identifiable {
    case vertical
    case horizontal

    public var id: String { rawValue }
}

/// Decoupled bridge protocol allowing `WeaveKernel.WorkflowOrchestrator` to invoke `CapturePlugin`
/// offline smart-redaction & Song-Porcelain gallery framing without introducing cross-module coupling (`CAP-P3-03`, ADR-016).
public protocol CaptureFlowOperatorProviding: Sendable {
    func applySmartRedact(to image: CGImage, styleRaw: String, includeFaces: Bool) async -> CGImage?
    func applyGalleryFrame(
        to image: CGImage,
        backdropRaw: String,
        aspectRaw: String,
        chromeRaw: String,
        autoBalance: Bool,
        sealEnabled: Bool
    ) -> CGImage?
}

/// Pure native CoreGraphics + ImageIO operator service for Capture × Weave Flow (`CAP-P3-03`).
/// Zero AppKit / SwiftUI / third-party dependencies so `WeaveKernel` and unit tests can run headless anywhere.
public enum CaptureFlowImageService {
    /// Safety cap preventing pathological OOM when stitching many Retina images.
    public static let maxOutputEdgePixels = 12_000
    public static let maxOutputTotalPixels = 64_000_000

    /// Stitches one or more `CGImage` frames vertically or horizontally with clean spacing & centered alignment (`CAP-P3-03`).
    public static func stitchImages(
        _ images: [CGImage],
        axis: CaptureStitchAxis = .vertical,
        spacing: Int = 16,
        backgroundHex: UInt32 = 0xF4F7F6
    ) -> CGImage? {
        guard !images.isEmpty else { return nil }
        if images.count == 1 { return images[0] }

        let safeSpacing = max(0, min(200, spacing))
        let rawWidth: Int
        let rawHeight: Int
        switch axis {
        case .vertical:
            rawWidth = images.map(\.width).max() ?? 0
            rawHeight = images.reduce(0) { $0 + $1.height } + safeSpacing * (images.count - 1)
        case .horizontal:
            rawWidth = images.reduce(0) { $0 + $1.width } + safeSpacing * (images.count - 1)
            rawHeight = images.map(\.height).max() ?? 0
        }
        guard rawWidth >= 2, rawHeight >= 2 else { return nil }

        // Compute uniform scale down if total size exceeds memory safety guard
        var scale: CGFloat = 1.0
        if rawWidth > maxOutputEdgePixels {
            scale = min(scale, CGFloat(maxOutputEdgePixels) / CGFloat(rawWidth))
        }
        if rawHeight > maxOutputEdgePixels {
            scale = min(scale, CGFloat(maxOutputEdgePixels) / CGFloat(rawHeight))
        }
        let projectedPixels = Double(rawWidth) * Double(scale) * Double(rawHeight) * Double(scale)
        if projectedPixels > Double(maxOutputTotalPixels) {
            scale *= CGFloat(sqrt(Double(maxOutputTotalPixels) / projectedPixels))
        }

        let outW = max(2, Int((CGFloat(rawWidth) * scale).rounded()))
        let outH = max(2, Int((CGFloat(rawHeight) * scale).rounded()))
        let scaledSpacing = CGFloat(safeSpacing) * scale

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        let r = CGFloat((backgroundHex >> 16) & 0xFF) / 255.0
        let g = CGFloat((backgroundHex >> 8) & 0xFF) / 255.0
        let b = CGFloat(backgroundHex & 0xFF) / 255.0
        ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))

        switch axis {
        case .vertical:
            // CoreGraphics Y points up: place the first image at the top (`outH - h0`) and step downward.
            var cursorTop = CGFloat(outH)
            for img in images {
                let w = CGFloat(img.width) * scale
                let h = CGFloat(img.height) * scale
                let x = ((CGFloat(outW) - w) * 0.5).rounded()
                let y = (cursorTop - h).rounded()
                ctx.draw(img, in: CGRect(x: x, y: y, width: w, height: h))
                cursorTop -= (h + scaledSpacing)
            }

        case .horizontal:
            var cursorLeft: CGFloat = 0
            for img in images {
                let w = CGFloat(img.width) * scale
                let h = CGFloat(img.height) * scale
                let x = cursorLeft.rounded()
                let y = ((CGFloat(outH) - h) * 0.5).rounded()
                ctx.draw(img, in: CGRect(x: x, y: y, width: w, height: h))
                cursorLeft += (w + scaledSpacing)
            }
        }

        return ctx.makeImage()
    }

    /// Exports an ordered list of screenshots/images into a crisp multi-page PDF document using native `CGPDFContext` (`CAP-P3-03`).
    public static func exportMultiPagePDF(
        images: [CGImage],
        title: String = "WeavePivot Captures"
    ) -> Data? {
        guard !images.isEmpty else { return nil }
        let mutableData = NSMutableData()
        guard let consumer = CGDataConsumer(data: mutableData as CFMutableData) else { return nil }

        let info: [CFString: Any] = [
            kCGPDFContextTitle: title,
            kCGPDFContextCreator: "WeavePivot"
        ]
        var initialBox = CGRect(x: 0, y: 0, width: max(1, images[0].width), height: max(1, images[0].height))
        guard let pdfContext = CGContext(
            consumer: consumer,
            mediaBox: &initialBox,
            info as CFDictionary
        ) else {
            return nil
        }

        for image in images {
            let pageW = max(16.0, CGFloat(image.width))
            let pageH = max(16.0, CGFloat(image.height))
            var pageBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)
            let pageInfo: [CFString: Any] = [
                kCGPDFContextMediaBox: NSData(bytes: &pageBox, length: MemoryLayout<CGRect>.size)
            ]
            pdfContext.beginPDFPage(pageInfo as CFDictionary)
            pdfContext.interpolationQuality = .high
            pdfContext.draw(image, in: pageBox)
            pdfContext.endPDFPage()
        }
        pdfContext.closePDF()
        return mutableData as Data
    }

    /// Encodes a `CGImage` as PNG bytes via `ImageIO`.
    public static func encodePNG(_ image: CGImage) -> Data? {
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutable, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutable as Data
    }

    /// Lightweight built-in Celadon Gallery Frame fallback used when `WorkflowOrchestrator` runs standalone without `CapturePlugin`.
    public static func fallbackApplyGalleryFrame(to image: CGImage, paddingRatio: CGFloat = 0.08) -> CGImage? {
        let pad = max(24, Int((CGFloat(max(image.width, image.height)) * paddingRatio).rounded()))
        let outW = image.width + pad * 2
        let outH = image.height + pad * 2
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        let colors = [
            CGColor(srgbRed: 0.89, green: 0.95, blue: 0.93, alpha: 1.0),
            CGColor(srgbRed: 0.78, green: 0.89, blue: 0.85, alpha: 1.0)
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: CGFloat(outH)),
                end: CGPoint(x: CGFloat(outW), y: 0),
                options: []
            )
        }
        let target = CGRect(x: CGFloat(pad), y: CGFloat(pad), width: CGFloat(image.width), height: CGFloat(image.height))
        let radius = min(18.0, min(target.width, target.height) * 0.08)
        let path = CGPath(roundedRect: target, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: CGColor(srgbRed: 0.05, green: 0.14, blue: 0.11, alpha: 0.24))
        ctx.addPath(path)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.draw(image, in: target)
        ctx.restoreGState()
        return ctx.makeImage()
    }
}
