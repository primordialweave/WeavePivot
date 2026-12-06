import CoreGraphics
import Foundation

/// Signature Eastern aesthetic & adaptive backdrops for the Jade Gallery Frame Studio (`CAP-P2-02`).
public enum CaptureFrameBackdrop: String, CaseIterable, Codable, Sendable, Equatable, Identifiable {
    case songCeladon
    case xuanPaperInk
    case bambooShadow
    case obsidianGold
    case imperialJade
    case cinnabarSilk
    case blueWaterJade
    case wallpaperAdaptive

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .songCeladon: "capture.frame.backdrop.songCeladon"
        case .xuanPaperInk: "capture.frame.backdrop.xuanPaperInk"
        case .bambooShadow: "capture.frame.backdrop.bambooShadow"
        case .obsidianGold: "capture.frame.backdrop.obsidianGold"
        case .imperialJade: "capture.frame.backdrop.imperialJade"
        case .cinnabarSilk: "capture.frame.backdrop.cinnabarSilk"
        case .blueWaterJade: "capture.frame.backdrop.blueWaterJade"
        case .wallpaperAdaptive: "capture.frame.backdrop.adaptive"
        }
    }
}

/// Social media & balanced output aspect presets for framed screenshots (`CAP-P2-02`).
public enum CaptureFrameAspectPreset: String, CaseIterable, Codable, Sendable, Equatable, Identifiable {
    case auto
    case wide16x9
    case standard4x3
    case square1x1
    case xiaohongshu3x4
    case xCard16x10

    public var id: String { rawValue }

    public var ratio: CGFloat? {
        switch self {
        case .auto: nil
        case .wide16x9: 16.0 / 9.0
        case .standard4x3: 4.0 / 3.0
        case .square1x1: 1.0
        case .xiaohongshu3x4: 3.0 / 4.0
        case .xCard16x10: 16.0 / 10.0
        }
    }

    public var badgeLabel: String {
        switch self {
        case .auto: "Auto"
        case .wide16x9: "16:9"
        case .standard4x3: "4:3"
        case .square1x1: "1:1"
        case .xiaohongshu3x4: "3:4"
        case .xCard16x10: "16:10"
        }
    }
}

/// Optional window chrome styling inside the framed mockup (`CAP-P2-02`).
public enum CaptureFrameWindowChrome: String, CaseIterable, Codable, Sendable, Equatable {
    case none
    case minimalMacOS
    case jadeBezel
}

/// Non-destructive framing configuration persisted inside `CaptureAnnotationDocument` (`CAP-P2-02`).
public struct CaptureGalleryFrameConfig: Codable, Sendable, Equatable {
    public var isEnabled: Bool
    public var backdrop: CaptureFrameBackdrop
    public var aspectPreset: CaptureFrameAspectPreset
    public var paddingRatio: CGFloat
    public var cornerRadius: CGFloat
    public var shadowStrength: CGFloat
    public var windowChrome: CaptureFrameWindowChrome
    public var autoBalancePadding: Bool
    public var showsVermilionSeal: Bool

    public init(
        isEnabled: Bool = false,
        backdrop: CaptureFrameBackdrop = .songCeladon,
        aspectPreset: CaptureFrameAspectPreset = .auto,
        paddingRatio: CGFloat = 0.10,
        cornerRadius: CGFloat = 16.0,
        shadowStrength: CGFloat = 0.72,
        windowChrome: CaptureFrameWindowChrome = .minimalMacOS,
        autoBalancePadding: Bool = true,
        showsVermilionSeal: Bool = false
    ) {
        self.isEnabled = isEnabled
        self.backdrop = backdrop
        self.aspectPreset = aspectPreset
        self.paddingRatio = min(0.28, max(0.04, paddingRatio))
        self.cornerRadius = min(44.0, max(0.0, cornerRadius))
        self.shadowStrength = min(1.0, max(0.0, shadowStrength))
        self.windowChrome = windowChrome
        self.autoBalancePadding = autoBalancePadding
        self.showsVermilionSeal = showsVermilionSeal
    }
}

/// Pure CoreGraphics renderer for the Eastern Song-Porcelain / Xuan-Paper Gallery Frame Studio (`CAP-P2-02`).
public enum CaptureGalleryFrameRenderer {
    /// Renders a framed screenshot cleanly with Auto-Balance centering, Eastern backdrop, soft multi-layer shadow,
    /// optional minimal macOS chrome / jade bezel, and optional vermilion micro-seal.
    public static func render(image: CGImage, config: CaptureGalleryFrameConfig) -> CGImage? {
        guard config.isEnabled, image.width >= 4, image.height >= 4 else { return image }

        let workingImage: CGImage = config.autoBalancePadding ? autoBalancedImage(from: image) : image
        let srcW = CGFloat(workingImage.width)
        let srcH = CGFloat(workingImage.height)
        let scale = max(1.0, min(srcW, srcH) / 640.0)
        let chromeBarH: CGFloat = config.windowChrome == .minimalMacOS ? (30.0 * scale).rounded() : 0
        let contentW = srcW
        let contentH = srcH + chromeBarH

        let basePad = max(24.0 * scale, (min(contentW, contentH) * config.paddingRatio).rounded())
        var outW = contentW + basePad * 2
        var outH = contentH + basePad * 2

        if let targetRatio = config.aspectPreset.ratio {
            let currentRatio = outW / max(1, outH)
            if currentRatio < targetRatio {
                outW = (outH * targetRatio).rounded()
            } else if currentRatio > targetRatio {
                outH = (outW / targetRatio).rounded()
            }
        }

        let pixelW = max(16, Int(outW.rounded()))
        let pixelH = max(16, Int(outH.rounded()))
        // Guard against runaway memory allocations.
        guard pixelW * pixelH <= 64_000_000 else { return image }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let canvasRect = CGRect(x: 0, y: 0, width: CGFloat(pixelW), height: CGFloat(pixelH))
        drawBackdrop(config.backdrop, in: ctx, rect: canvasRect, sourceImage: workingImage, colorSpace: colorSpace)

        let cardRect = CGRect(
            x: ((canvasRect.width - contentW) * 0.5).rounded(),
            y: ((canvasRect.height - contentH) * 0.5).rounded(),
            width: contentW,
            height: contentH
        )
        let radius = min(config.cornerRadius * scale, min(cardRect.width, cardRect.height) * 0.25)
        let cardPath = CGPath(roundedRect: cardRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

        // Multi-layer soft ambient + contact drop shadow
        if config.shadowStrength > 0.01 {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -18 * scale),
                blur: 42 * scale,
                color: CGColor(srgbRed: 0.02, green: 0.06, blue: 0.05, alpha: 0.28 * config.shadowStrength)
            )
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            ctx.addPath(cardPath)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -4 * scale),
                blur: 10 * scale,
                color: CGColor(srgbRed: 0.02, green: 0.06, blue: 0.05, alpha: 0.16 * config.shadowStrength)
            )
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            ctx.addPath(cardPath)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // Clipped screenshot + optional window chrome
        ctx.saveGState()
        ctx.addPath(cardPath)
        ctx.clip()

        if config.windowChrome == .minimalMacOS {
            let barRect = CGRect(x: cardRect.minX, y: cardRect.maxY - chromeBarH, width: cardRect.width, height: chromeBarH)
            let isDark = config.backdrop == .obsidianGold || config.backdrop == .imperialJade
            ctx.setFillColor(
                isDark
                    ? CGColor(srgbRed: 0.11, green: 0.16, blue: 0.15, alpha: 0.96)
                    : CGColor(srgbRed: 0.96, green: 0.98, blue: 0.97, alpha: 0.96)
            )
            ctx.fill(barRect)

            // Authentic macOS traffic lights
            let dotR = 4.6 * scale
            let dotY = barRect.midY
            let dotColors: [CGColor] = [
                CGColor(srgbRed: 0.99, green: 0.37, blue: 0.34, alpha: 1),
                CGColor(srgbRed: 0.99, green: 0.74, blue: 0.18, alpha: 1),
                CGColor(srgbRed: 0.16, green: 0.79, blue: 0.26, alpha: 1)
            ]
            for (idx, dotColor) in dotColors.enumerated() {
                let cx = barRect.minX + 16 * scale + CGFloat(idx) * 16 * scale
                ctx.setFillColor(dotColor)
                ctx.fillEllipse(in: CGRect(x: cx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2))
            }

            // Hairline separator beneath title bar
            ctx.setStrokeColor(CGColor(srgbRed: 0.5, green: 0.58, blue: 0.55, alpha: 0.25))
            ctx.setLineWidth(1.0 * scale)
            ctx.move(to: CGPoint(x: barRect.minX, y: barRect.minY))
            ctx.addLine(to: CGPoint(x: barRect.maxX, y: barRect.minY))
            ctx.strokePath()
        }

        let imageDrawRect = CGRect(x: cardRect.minX, y: cardRect.minY, width: srcW, height: srcH)
        ctx.interpolationQuality = .high
        ctx.draw(workingImage, in: imageDrawRect)
        ctx.restoreGState()

        // Inner highlight / jade bezel stroke
        ctx.saveGState()
        ctx.addPath(cardPath)
        switch config.windowChrome {
        case .jadeBezel:
            ctx.setStrokeColor(CGColor(srgbRed: 0.404, green: 0.816, blue: 0.694, alpha: 0.78))
            ctx.setLineWidth(2.4 * scale)
            ctx.strokePath()
            let inner = CGPath(roundedRect: cardRect.insetBy(dx: 2 * scale, dy: 2 * scale), cornerWidth: max(0, radius - 2 * scale), cornerHeight: max(0, radius - 2 * scale), transform: nil)
            ctx.addPath(inner)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.55))
            ctx.setLineWidth(1.0 * scale)
            ctx.strokePath()
        case .minimalMacOS, .none:
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.48))
            ctx.setLineWidth(1.2 * scale)
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Optional optically-aligned Han Miuzhuan `織` cinnabar seal (`汉印满白文 · 缪篆「織」字朱砂印章`) matching Song Scroll Painting
        if config.showsVermilionSeal {
            drawVermilionSeal(in: ctx, canvasRect: canvasRect, scale: scale, colorSpace: colorSpace)
        }

        return ctx.makeImage()
    }

    /// Detects uneven uniform outer padding on screenshots and equalizes opposing edges cleanly (`CAP-P2-02`).
    public static func autoBalancedImage(from image: CGImage) -> CGImage {
        let w = image.width
        let h = image.height
        guard w >= 40, h >= 40 else { return image }

        let bytesPerRow = w * 4
        var buffer = [UInt8](repeating: 0, count: h * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ok: Bool = buffer.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return image }

        func matches(_ x: Int, _ y: Int, _ r: Int, _ g: Int, _ b: Int) -> Bool {
            let idx = y * bytesPerRow + x * 4
            return abs(Int(buffer[idx]) - r) <= 10
                && abs(Int(buffer[idx + 1]) - g) <= 10
                && abs(Int(buffer[idx + 2]) - b) <= 10
        }

        let r0 = Int(buffer[0]), g0 = Int(buffer[1]), b0 = Int(buffer[2])
        let maxTrimX = w / 8
        let maxTrimY = h / 8

        var topMargin = 0
        while topMargin < maxTrimY {
            var uniform = true
            for x in stride(from: 0, to: w, by: max(1, w / 32)) {
                if !matches(x, topMargin, r0, g0, b0) { uniform = false; break }
            }
            if !uniform { break }
            topMargin += 1
        }
        var bottomMargin = 0
        while bottomMargin < maxTrimY {
            let y = h - 1 - bottomMargin
            var uniform = true
            for x in stride(from: 0, to: w, by: max(1, w / 32)) {
                if !matches(x, y, r0, g0, b0) { uniform = false; break }
            }
            if !uniform { break }
            bottomMargin += 1
        }
        var leftMargin = 0
        while leftMargin < maxTrimX {
            var uniform = true
            for y in stride(from: 0, to: h, by: max(1, h / 32)) {
                if !matches(leftMargin, y, r0, g0, b0) { uniform = false; break }
            }
            if !uniform { break }
            leftMargin += 1
        }
        var rightMargin = 0
        while rightMargin < maxTrimX {
            let x = w - 1 - rightMargin
            var uniform = true
            for y in stride(from: 0, to: h, by: max(1, h / 32)) {
                if !matches(x, y, r0, g0, b0) { uniform = false; break }
            }
            if !uniform { break }
            rightMargin += 1
        }

        // Only trim the EXCESS asymmetry so both opposing sides share the smaller margin cleanly.
        let trimLeft = max(0, leftMargin - rightMargin)
        let trimRight = max(0, rightMargin - leftMargin)
        let trimTop = max(0, topMargin - bottomMargin)
        let trimBottom = max(0, bottomMargin - topMargin)
        guard trimLeft + trimRight + trimTop + trimBottom >= 4 else { return image }

        let cropRect = CGRect(
            x: trimLeft,
            y: trimTop,
            width: max(20, w - trimLeft - trimRight),
            height: max(20, h - trimTop - trimBottom)
        )
        return image.cropping(to: cropRect) ?? image
    }

    private static func drawBackdrop(
        _ backdrop: CaptureFrameBackdrop,
        in ctx: CGContext,
        rect: CGRect,
        sourceImage: CGImage,
        colorSpace: CGColorSpace
    ) {
        let stops: [CGColor]
        switch backdrop {
        case .songCeladon:
            stops = [
                CGColor(srgbRed: 0.914, green: 0.961, blue: 0.941, alpha: 1),
                CGColor(srgbRed: 0.796, green: 0.898, blue: 0.855, alpha: 1),
                CGColor(srgbRed: 0.659, green: 0.816, blue: 0.761, alpha: 1)
            ]
        case .xuanPaperInk:
            stops = [
                CGColor(srgbRed: 0.969, green: 0.953, blue: 0.918, alpha: 1),
                CGColor(srgbRed: 0.933, green: 0.910, blue: 0.859, alpha: 1),
                CGColor(srgbRed: 0.886, green: 0.863, blue: 0.816, alpha: 1)
            ]
        case .bambooShadow:
            stops = [
                CGColor(srgbRed: 0.925, green: 0.965, blue: 0.933, alpha: 1),
                CGColor(srgbRed: 0.824, green: 0.910, blue: 0.855, alpha: 1),
                CGColor(srgbRed: 0.722, green: 0.851, blue: 0.784, alpha: 1)
            ]
        case .obsidianGold:
            stops = [
                CGColor(srgbRed: 0.055, green: 0.114, blue: 0.098, alpha: 1),
                CGColor(srgbRed: 0.082, green: 0.161, blue: 0.137, alpha: 1),
                CGColor(srgbRed: 0.039, green: 0.078, blue: 0.067, alpha: 1)
            ]
        case .imperialJade:
            stops = [
                CGColor(srgbRed: 0.129, green: 0.569, blue: 0.404, alpha: 1),
                CGColor(srgbRed: 0.071, green: 0.412, blue: 0.294, alpha: 1),
                CGColor(srgbRed: 0.043, green: 0.251, blue: 0.184, alpha: 1)
            ]
        case .cinnabarSilk:
            stops = [
                CGColor(srgbRed: 0.941, green: 0.859, blue: 0.824, alpha: 1),
                CGColor(srgbRed: 0.855, green: 0.682, blue: 0.624, alpha: 1),
                CGColor(srgbRed: 0.741, green: 0.486, blue: 0.431, alpha: 1)
            ]
        case .blueWaterJade:
            stops = [
                CGColor(srgbRed: 0.898, green: 0.949, blue: 0.973, alpha: 1),
                CGColor(srgbRed: 0.745, green: 0.867, blue: 0.922, alpha: 1),
                CGColor(srgbRed: 0.576, green: 0.761, blue: 0.851, alpha: 1)
            ]
        case .wallpaperAdaptive:
            let avg = averagePerimeterColor(of: sourceImage)
            // Soft Morandi tint harmonious with the screenshot's own perimeter palette.
            let light = CGColor(
                srgbRed: min(1, avg.r * 0.35 + 0.62),
                green: min(1, avg.g * 0.35 + 0.63),
                blue: min(1, avg.b * 0.35 + 0.62),
                alpha: 1
            )
            let mid = CGColor(
                srgbRed: min(1, avg.r * 0.50 + 0.38),
                green: min(1, avg.g * 0.50 + 0.40),
                blue: min(1, avg.b * 0.50 + 0.39),
                alpha: 1
            )
            let deep = CGColor(
                srgbRed: max(0.08, avg.r * 0.55 + 0.20),
                green: max(0.08, avg.g * 0.55 + 0.22),
                blue: max(0.08, avg.b * 0.55 + 0.22),
                alpha: 1
            )
            stops = [light, mid, deep]
        }

        if let gradient = CGGradient(colorsSpace: colorSpace, colors: stops as CFArray, locations: [0.0, 0.52, 1.0]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.minX, y: rect.maxY),
                end: CGPoint(x: rect.maxX, y: rect.minY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        // Signature Eastern motif accents
        switch backdrop {
        case .songCeladon, .imperialJade, .blueWaterJade:
            // Luminous ceramic glaze sheen at top-left
            if let sheen = CGGradient(
                colorsSpace: colorSpace,
                colors: [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.30), CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                locations: [0.0, 1.0]
            ) {
                let c = CGPoint(x: rect.width * 0.22, y: rect.height * 0.84)
                ctx.drawRadialGradient(sheen, startCenter: c, startRadius: 0, endCenter: c, endRadius: max(rect.width, rect.height) * 0.55, options: [])
            }

        case .xuanPaperInk:
            // Delicate sumi ink mist washes at opposite corners
            if let mist = CGGradient(
                colorsSpace: colorSpace,
                colors: [CGColor(srgbRed: 0.16, green: 0.20, blue: 0.18, alpha: 0.14), CGColor(srgbRed: 0.16, green: 0.20, blue: 0.18, alpha: 0)] as CFArray,
                locations: [0.0, 1.0]
            ) {
                let c1 = CGPoint(x: rect.width * 0.08, y: rect.height * 0.10)
                let c2 = CGPoint(x: rect.width * 0.92, y: rect.height * 0.90)
                let r = max(rect.width, rect.height) * 0.42
                ctx.drawRadialGradient(mist, startCenter: c1, startRadius: 0, endCenter: c1, endRadius: r, options: [])
                ctx.drawRadialGradient(mist, startCenter: c2, startRadius: 0, endCenter: c2, endRadius: r, options: [])
            }

        case .bambooShadow:
            // Translucent diagonal bamboo-leaf sunlight shadow bands
            ctx.saveGState()
            ctx.setFillColor(CGColor(srgbRed: 0.09, green: 0.34, blue: 0.23, alpha: 0.065))
            let leafBands: [(CGFloat, CGFloat, CGFloat)] = [(0.12, 0.88, 0.36), (0.78, 0.94, 0.28), (0.86, 0.18, 0.32)]
            for (fx, fy, fr) in leafBands {
                ctx.saveGState()
                ctx.translateBy(x: rect.width * fx, y: rect.height * fy)
                ctx.rotate(by: -0.52)
                let len = min(rect.width, rect.height) * fr
                ctx.fillEllipse(in: CGRect(x: -len * 0.5, y: -len * 0.11, width: len, height: len * 0.22))
                ctx.restoreGState()
            }
            ctx.restoreGState()

        case .obsidianGold:
            // Antique gold hairline border inset along the frame margin
            let inset = max(10, min(rect.width, rect.height) * 0.022)
            ctx.saveGState()
            ctx.setStrokeColor(CGColor(srgbRed: 0.84, green: 0.71, blue: 0.44, alpha: 0.36))
            ctx.setLineWidth(max(1.0, inset * 0.08))
            ctx.stroke(rect.insetBy(dx: inset, dy: inset))
            ctx.restoreGState()

        case .cinnabarSilk, .wallpaperAdaptive:
            break
        }
    }

    /// Renders the exact optically-aligned Han Miuzhuan `織` cinnabar seal (`汉印满白文 · 缪篆「織」字朱砂印章`)
    /// matching the Song Scroll Painting artifact (`WeftAncientZhiSealView`) in pure CoreGraphics vector paths.
    private static func drawVermilionSeal(in ctx: CGContext, canvasRect: CGRect, scale: CGFloat, colorSpace: CGColorSpace) {
        let side = max(24.0, 28.0 * scale)
        let margin = max(14.0, 18.0 * scale)
        let sealRect = CGRect(x: canvasRect.maxX - side - margin, y: canvasRect.minY + margin, width: side, height: side)
        let s = side / 100.0

        // Maps 100×100 SwiftUI y-down coordinates to centered CoreGraphics y-up coordinates
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: (x - 50.0) * s, y: (50.0 - y) * s)
        }

        // 1. Hand-carved ancient square stone perimeter (`古印石章微残边`)
        let borderPath = CGMutablePath()
        borderPath.move(to: pt(7.5, 2.2))
        borderPath.addLine(to: pt(28.0, 2.0))
        borderPath.addLine(to: pt(29.4, 3.0))
        borderPath.addLine(to: pt(31.2, 2.0))
        borderPath.addLine(to: pt(72.0, 2.1))
        borderPath.addLine(to: pt(73.2, 2.9))
        borderPath.addLine(to: pt(74.8, 2.1))
        borderPath.addLine(to: pt(92.5, 2.2))
        borderPath.addQuadCurve(to: pt(97.8, 7.5), control: pt(97.8, 2.2))
        borderPath.addLine(to: pt(97.9, 54.0))
        borderPath.addLine(to: pt(96.9, 55.6))
        borderPath.addLine(to: pt(97.9, 57.4))
        borderPath.addLine(to: pt(97.8, 92.5))
        borderPath.addQuadCurve(to: pt(92.5, 97.8), control: pt(97.8, 97.8))
        borderPath.addLine(to: pt(64.0, 97.9))
        borderPath.addLine(to: pt(62.4, 96.9))
        borderPath.addLine(to: pt(60.6, 97.9))
        borderPath.addLine(to: pt(7.5, 97.8))
        borderPath.addQuadCurve(to: pt(2.2, 92.5), control: pt(2.2, 97.8))
        borderPath.addLine(to: pt(2.1, 44.0))
        borderPath.addLine(to: pt(3.1, 42.4))
        borderPath.addLine(to: pt(2.1, 40.6))
        borderPath.addLine(to: pt(2.2, 7.5))
        borderPath.addQuadCurve(to: pt(7.5, 2.2), control: pt(2.2, 2.2))
        borderPath.closeSubpath()

        // 2. Optically-aligned Han Miuzhuan `織` (`糸` + `音` + `戈`, top = 13.0, bottom = 87.0)
        func addSoftRect(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, r: CGFloat = 2.4, to p: CGMutablePath) {
            p.move(to: pt(x1 + r, y1))
            p.addLine(to: pt(x2 - r, y1))
            p.addQuadCurve(to: pt(x2, y1 + r), control: pt(x2, y1))
            p.addLine(to: pt(x2, y2 - r))
            p.addQuadCurve(to: pt(x2 - r, y2), control: pt(x2, y2))
            p.addLine(to: pt(x1 + r, y2))
            p.addQuadCurve(to: pt(x1, y2 - r), control: pt(x1, y2))
            p.addLine(to: pt(x1, y1 + r))
            p.addQuadCurve(to: pt(x1 + r, y1), control: pt(x1, y1))
            p.closeSubpath()
        }

        let glyphPath = CGMutablePath()
        // Column 1: 糸 (`x = 14.3 ... 32.7`)
        addSoftRect(15.2, 15.75, 31.8, 33.0, r: 2.4, to: glyphPath)
        glyphPath.move(to: pt(23.5, 33.0))
        glyphPath.addLine(to: pt(23.5, 39.5))
        addSoftRect(15.2, 39.5, 31.8, 56.5, r: 2.4, to: glyphPath)
        glyphPath.move(to: pt(23.5, 56.5))
        glyphPath.addLine(to: pt(23.5, 87.0))
        glyphPath.move(to: pt(15.8, 63.0))
        glyphPath.addLine(to: pt(15.8, 79.5))
        glyphPath.addQuadCurve(to: pt(14.3, 87.0), control: pt(15.7, 84.0))
        glyphPath.move(to: pt(31.2, 63.0))
        glyphPath.addLine(to: pt(31.2, 79.5))
        glyphPath.addQuadCurve(to: pt(32.7, 87.0), control: pt(31.3, 84.0))

        // Column 2: 音 (`x = 39.0 ... 61.0`)
        glyphPath.move(to: pt(50.0, 13.0))
        glyphPath.addLine(to: pt(50.0, 24.5))
        glyphPath.move(to: pt(39.8, 24.5))
        glyphPath.addLine(to: pt(60.2, 24.5))
        glyphPath.move(to: pt(44.2, 24.5))
        glyphPath.addLine(to: pt(44.2, 45.0))
        glyphPath.move(to: pt(55.8, 24.5))
        glyphPath.addLine(to: pt(55.8, 45.0))
        glyphPath.move(to: pt(39.0, 45.0))
        glyphPath.addLine(to: pt(61.0, 45.0))
        addSoftRect(41.2, 56.5, 58.8, 84.25, r: 2.4, to: glyphPath)
        glyphPath.move(to: pt(41.2, 70.4))
        glyphPath.addLine(to: pt(58.8, 70.4))

        // Column 3: 戈 (`x = 67.2 ... 85.8`)
        glyphPath.move(to: pt(67.2, 33.0))
        glyphPath.addLine(to: pt(83.4, 33.0))
        glyphPath.addQuadCurve(to: pt(85.8, 35.6), control: pt(85.8, 33.0))
        glyphPath.move(to: pt(73.8, 13.0))
        glyphPath.addLine(to: pt(73.8, 73.5))
        glyphPath.addQuadCurve(to: pt(79.2, 84.25), control: pt(73.8, 84.25))
        glyphPath.addLine(to: pt(85.0, 84.25))
        glyphPath.addLine(to: pt(85.0, 74.0))
        glyphPath.move(to: pt(83.8, 45.0))
        glyphPath.addLine(to: pt(83.8, 54.0))
        glyphPath.addQuadCurve(to: pt(67.8, 87.0), control: pt(81.0, 72.0))
        glyphPath.move(to: pt(81.0, 13.0))
        glyphPath.addLine(to: pt(84.8, 22.0))

        let cinnabarLight = CGColor(srgbRed: 0.770, green: 0.168, blue: 0.125, alpha: 1.0)
        let cinnabarMid = CGColor(srgbRed: 0.682, green: 0.124, blue: 0.092, alpha: 1.0)
        let cinnabarDeep = CGColor(srgbRed: 0.585, green: 0.092, blue: 0.070, alpha: 1.0)
        let paperIvory = CGColor(srgbRed: 0.992, green: 0.964, blue: 0.916, alpha: 0.95)

        ctx.saveGState()
        ctx.translateBy(x: sealRect.midX, y: sealRect.midY)
        // Natural hand-stamped `-0.6°` tilt (counter-clockwise in CG y-up matches SwiftUI `.degrees(-0.6)`)
        ctx.rotate(by: 0.6 * .pi / 180.0)

        // Subtle stamped ink elevation shadow
        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -0.6 * scale),
            blur: 2.0 * scale,
            color: CGColor(srgbRed: 0.585, green: 0.092, blue: 0.070, alpha: 0.26)
        )
        ctx.addPath(borderPath)
        ctx.setFillColor(cinnabarMid)
        ctx.fillPath()
        ctx.restoreGState()

        // Three-stop cinnabar stone gradient clipped inside ancient carved perimeter
        ctx.saveGState()
        ctx.addPath(borderPath)
        ctx.clip()
        if let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: [cinnabarLight, cinnabarMid, cinnabarDeep] as CFArray,
            locations: [0.0, 0.5, 1.0]
        ) {
            ctx.drawLinearGradient(
                gradient,
                start: pt(0, 0),
                end: pt(100, 100),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()

        // Flat-chisel white intaglio Miuzhuan `織` strokes
        ctx.saveGState()
        ctx.addPath(glyphPath)
        ctx.setStrokeColor(paperIvory)
        ctx.setLineWidth(max(1.0, side * 0.055))
        ctx.setLineCap(.butt)
        ctx.setLineJoin(.miter)
        ctx.setMiterLimit(2.0)
        ctx.strokePath()
        ctx.restoreGState()

        // Carved stone rim ink edge
        ctx.addPath(borderPath)
        ctx.setStrokeColor(CGColor(srgbRed: 0.585, green: 0.092, blue: 0.070, alpha: 0.45))
        ctx.setLineWidth(max(0.5, side * 0.018))
        ctx.strokePath()

        ctx.restoreGState()
    }

    private static func averagePerimeterColor(of image: CGImage) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let thumbW = 16, thumbH = 16
        var bytes = [UInt8](repeating: 200, count: thumbW * thumbH * 4)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        bytes.withUnsafeMutableBytes { ptr in
            if let base = ptr.baseAddress,
               let ctx = CGContext(
                   data: base, width: thumbW, height: thumbH, bitsPerComponent: 8, bytesPerRow: thumbW * 4,
                   space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
               ) {
                ctx.interpolationQuality = .low
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: thumbW, height: thumbH))
            }
        }
        var sr = 0.0, sg = 0.0, sb = 0.0, n = 0.0
        for y in 0..<thumbH {
            for x in 0..<thumbW where (x == 0 || y == 0 || x == thumbW - 1 || y == thumbH - 1) {
                let i = (y * thumbW + x) * 4
                sr += Double(bytes[i]) / 255.0
                sg += Double(bytes[i + 1]) / 255.0
                sb += Double(bytes[i + 2]) / 255.0
                n += 1.0
            }
        }
        guard n > 0 else { return (0.75, 0.86, 0.82) }
        return (CGFloat(sr / n), CGFloat(sg / n), CGFloat(sb / n))
    }
}
