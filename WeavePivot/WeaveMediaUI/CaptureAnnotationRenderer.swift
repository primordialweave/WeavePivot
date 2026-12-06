import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers


extension CaptureAnnotationDocument {
    // MARK: - Deterministic Rendering Pipeline (`CAP-P0-03`, `CAP-P1-04`, `CAP-P1-05`, `CAP-P3-01`)

    static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Applies non-destructive crop, fold-cuts, 90° rotations, and H/V flips to `baseImage`.
    public func transformedBaseImage(from baseImage: CGImage) -> CGImage {
        Self.applyTransform(transform, to: baseImage) ?? baseImage
    }

    /// Composites non-destructive appended image layers onto `baseImage` (`CAP-P3-01`).
    public static func renderCompositeImages(_ layers: [CaptureCompositeImageLayer], onto baseImage: CGImage) -> CGImage? {
        guard !layers.isEmpty else { return baseImage }
        let width = baseImage.width
        let height = baseImage.height
        guard width >= 2, height >= 2 else { return baseImage }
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
            return baseImage
        }
        ctx.interpolationQuality = .high
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        for layer in layers {
            guard let overlay = layer.decodedCGImage() else { continue }
            let pxX = layer.rectNormalized.minX * CGFloat(width)
            let pxW = layer.rectNormalized.width * CGFloat(width)
            let pxH = layer.rectNormalized.height * CGFloat(height)
            // Flip top-left normalized Y to CoreGraphics bottom-left Y
            let pxY = CGFloat(height) - (layer.rectNormalized.maxY * CGFloat(height))
            let targetRect = CGRect(x: pxX, y: pxY, width: pxW, height: pxH)
            let radius = min(layer.cornerRadius, min(pxW, pxH) * 0.25)

            ctx.saveGState()
            ctx.setAlpha(CGFloat(layer.opacity))
            if radius > 0.5 {
                let path = CGPath(roundedRect: targetRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                ctx.addPath(path)
                ctx.clip()
            }
            ctx.draw(overlay, in: targetRect)
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    /// Renders canvas transform + composite images + pixel-effect layers (`mosaic`, `blur`, `spotlight`, `magnifier`) for fast live previews.
    public func renderMosaicBackdrop(onto baseImage: CGImage) -> CGImage? {
        renderMosaicBackdrop(ontoTransformed: transformedBaseImage(from: baseImage))
    }

    /// Renders composite images + pixel-effect layers onto an already-transformed base image.
    public func renderMosaicBackdrop(ontoTransformed transformed: CGImage) -> CGImage? {
        let composited = compositeImages.isEmpty
            ? transformed
            : (Self.renderCompositeImages(compositeImages, onto: transformed) ?? transformed)
        let pixelItems = mosaicSignature
        guard !pixelItems.isEmpty else { return composited }
        return Self.render(items: pixelItems, onto: composited)
    }

    /// Renders full non-destructive transforms + composite images + all annotations + optional Song-Porcelain Gallery Frame onto a fresh RGBA `CGImage`.
    public func render(onto baseImage: CGImage) -> CGImage? {
        let transformed = transformedBaseImage(from: baseImage)
        let composited = compositeImages.isEmpty
            ? transformed
            : (Self.renderCompositeImages(compositeImages, onto: transformed) ?? transformed)
        let annotated = items.isEmpty ? composited : (Self.render(items: items, onto: composited) ?? composited)
        if let frameConfig = galleryFrame, frameConfig.isEnabled {
            return CaptureGalleryFrameRenderer.render(image: annotated, config: frameConfig) ?? annotated
        }
        return annotated
    }

    /// A copy or text analysis must use the visible edits, including redaction and cropping.
    public func renderEditedImage(onto baseImage: CGImage) -> CGImage? {
        guard let transformed = Self.applyTransform(transform, to: baseImage, requireCompleteTransform: true) else {
            return nil
        }
        return items.isEmpty ? transformed : Self.render(items: items, onto: transformed)
    }

    public static func applyTransform(_ transform: CaptureCanvasTransform, to image: CGImage) -> CGImage? {
        applyTransform(transform, to: image, requireCompleteTransform: false)
    }

    private static func applyTransform(
        _ transform: CaptureCanvasTransform,
        to image: CGImage,
        requireCompleteTransform: Bool
    ) -> CGImage? {
        guard !transform.isIdentity else { return image }
        var current = image

        // 1. Normalized crop (top-left origin matches CGImage.cropping(to:))
        if let crop = transform.cropRectNormalized {
            let pxRect = CaptureCropGeometry.pixelRect(
                for: crop,
                inImageWidth: current.width,
                height: current.height
            )
            if pxRect.width >= 4, pxRect.height >= 4, let cropped = current.cropping(to: pxRect) {
                current = cropped
            } else if requireCompleteTransform {
                return nil
            }
        }

        // 2. Fold cuts (remove middle strip & stitch outer slices seamlessly with chosen seam)
        for cut in transform.foldCuts {
            if let stitched = applyFoldCut(cut, to: current) {
                current = stitched
            } else if requireCompleteTransform {
                return nil
            }
        }

        // 3. 90° clockwise rotations & horizontal/vertical flips
        let turns = ((transform.quarterTurns % 4) + 4) % 4
        if turns != 0 || transform.flipHorizontal || transform.flipVertical {
            if let oriented = applyOrientation(
                to: current,
                quarterTurns: turns,
                flipHorizontal: transform.flipHorizontal,
                flipVertical: transform.flipVertical
            ) {
                current = oriented
            } else if requireCompleteTransform {
                return nil
            }
        }

        return current
    }

    static func applyFoldCut(_ cut: CaptureFoldCut, to image: CGImage) -> CGImage? {
        let w = image.width
        let h = image.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        switch cut.axis {
        case .horizontal:
            let cutStart = max(2, min(h - 4, Int((cut.startFraction * CGFloat(h)).rounded())))
            let cutEnd = max(cutStart + 2, min(h - 2, Int((cut.endFraction * CGFloat(h)).rounded())))
            let topH = cutStart
            let bottomH = h - cutEnd
            let outH = topH + bottomH
            guard topH >= 2, bottomH >= 2, outH >= 4,
                  let topImg = image.cropping(to: CGRect(x: 0, y: 0, width: w, height: topH)),
                  let bottomImg = image.cropping(to: CGRect(x: 0, y: cutEnd, width: w, height: bottomH)),
                  let ctx = CGContext(
                      data: nil, width: w, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return nil
            }
            // CoreGraphics bottom-left origin: bottom slice at y=0, top slice at y=bottomH
            ctx.draw(bottomImg, in: CGRect(x: 0, y: 0, width: w, height: bottomH))
            ctx.draw(topImg, in: CGRect(x: 0, y: bottomH, width: w, height: topH))
            drawFoldSeam(in: ctx, axis: .horizontal, position: CGFloat(bottomH), span: CGFloat(w), style: cut.seamStyle)
            return ctx.makeImage()

        case .vertical:
            let cutStart = max(2, min(w - 4, Int((cut.startFraction * CGFloat(w)).rounded())))
            let cutEnd = max(cutStart + 2, min(w - 2, Int((cut.endFraction * CGFloat(w)).rounded())))
            let leftW = cutStart
            let rightW = w - cutEnd
            let outW = leftW + rightW
            guard leftW >= 2, rightW >= 2, outW >= 4,
                  let leftImg = image.cropping(to: CGRect(x: 0, y: 0, width: leftW, height: h)),
                  let rightImg = image.cropping(to: CGRect(x: cutEnd, y: 0, width: rightW, height: h)),
                  let ctx = CGContext(
                      data: nil, width: outW, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return nil
            }
            ctx.draw(leftImg, in: CGRect(x: 0, y: 0, width: leftW, height: h))
            ctx.draw(rightImg, in: CGRect(x: leftW, y: 0, width: rightW, height: h))
            drawFoldSeam(in: ctx, axis: .vertical, position: CGFloat(leftW), span: CGFloat(h), style: cut.seamStyle)
            return ctx.makeImage()
        }
    }

    static func drawFoldSeam(
        in ctx: CGContext,
        axis: CaptureFoldAxis,
        position: CGFloat,
        span: CGFloat,
        style: CaptureFoldSeamStyle
    ) {
        ctx.saveGState()
        let scale = max(1.0, span / 600.0)
        switch style {
        case .hairline:
            ctx.setStrokeColor(cgColor(hex: 0x67D0B1, alpha: 0.92))
            ctx.setLineWidth(1.5 * scale)
            ctx.setLineDash(phase: 0, lengths: [6 * scale, 4 * scale])
            if axis == .horizontal {
                ctx.move(to: CGPoint(x: 0, y: position))
                ctx.addLine(to: CGPoint(x: span, y: position))
            } else {
                ctx.move(to: CGPoint(x: position, y: 0))
                ctx.addLine(to: CGPoint(x: position, y: span))
            }
            ctx.strokePath()

        case .jadeWave, .tornPaper:
            let amp = (style == .jadeWave ? 3.4 : 4.2) * scale
            let step = (style == .jadeWave ? 16.0 : 9.0) * scale
            let path = CGMutablePath()
            var offset: CGFloat = 0
            var idx = 0
            while offset <= span + step {
                let delta: CGFloat
                if style == .jadeWave {
                    delta = sin(CGFloat(idx) * .pi * 0.5) * amp
                } else {
                    delta = (idx.isMultiple(of: 2) ? 1.0 : -1.0) * amp * (0.65 + CGFloat((idx * 37) % 10) * 0.04)
                }
                let pt = axis == .horizontal ? CGPoint(x: offset, y: position + delta) : CGPoint(x: position + delta, y: offset)
                if idx == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                offset += step
                idx += 1
            }
            // Soft celadon-ivory edge band for tactile clarity
            ctx.addPath(path)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.82))
            ctx.setLineWidth(4.0 * scale)
            ctx.setLineJoin(.round)
            ctx.strokePath()

            ctx.addPath(path)
            ctx.setStrokeColor(cgColor(hex: style == .jadeWave ? 0x1F8F6E : 0x5B736C, alpha: 0.92))
            ctx.setLineWidth(1.6 * scale)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    static func applyOrientation(
        to image: CGImage,
        quarterTurns: Int,
        flipHorizontal: Bool,
        flipVertical: Bool
    ) -> CGImage? {
        let swapAxes = quarterTurns == 1 || quarterTurns == 3
        let outW = swapAxes ? image.height : image.width
        let outH = swapAxes ? image.width : image.height
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.translateBy(x: CGFloat(outW) * 0.5, y: CGFloat(outH) * 0.5)
        ctx.scaleBy(x: flipHorizontal ? -1.0 : 1.0, y: flipVertical ? -1.0 : 1.0)
        // CoreGraphics Y points up, so clockwise rotation is negative radians.
        let angle = -CGFloat(quarterTurns) * (.pi * 0.5)
        ctx.rotate(by: angle)
        ctx.draw(
            image,
            in: CGRect(
                x: -CGFloat(image.width) * 0.5,
                y: -CGFloat(image.height) * 0.5,
                width: CGFloat(image.width),
                height: CGFloat(image.height)
            )
        )
        return ctx.makeImage()
    }

    static func render(items: [CaptureAnnotationItem], onto baseImage: CGImage) -> CGImage? {
        let width = baseImage.width
        let height = baseImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerRow = width * 4
        var pixelBuffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        return pixelBuffer.withUnsafeMutableBytes { rawPtr -> CGImage? in
            guard let baseAddress = rawPtr.baseAddress,
                  let ctx = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: bitmapInfo
                  ) else {
                return nil
            }

            let wF = CGFloat(width)
            let hF = CGFloat(height)
            let scale = max(1.0, min(wF, hF) / 600.0)
            ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: width, height: height))

            // 1. Apply irreversible pixel redactions first (mosaic, seamless erase, solid obsidian bar & Gaussian blur).
            let rawBytes = baseAddress.assumingMemoryBound(to: UInt8.self)
            let mosaicItems = items.filter { $0.tool == .mosaic }
            if !mosaicItems.isEmpty {
                var fullMosaicCache: CGImage?
                for item in mosaicItems {
                    if !item.points.isEmpty {
                        if fullMosaicCache == nil, let snap = ctx.makeImage() {
                            fullMosaicCache = Self.makeFullMosaicImage(from: snap)
                        }
                        if let fullMosaic = fullMosaicCache {
                            Self.applyBrushedEffect(
                                points: item.points,
                                brushDiameter: Self.redactionBrushDiameter(lineWidthScale: item.lineWidthScale, canvasMinDimension: min(wF, hF)),
                                effectImage: fullMosaic,
                                into: ctx,
                                width: wF,
                                height: hF
                            )
                        }
                    } else {
                        Self.applyMosaic(
                            rectNormalized: item.normalizedBoundingRect,
                            buffer: rawBytes,
                            width: width,
                            height: height,
                            bytesPerRow: bytesPerRow
                        )
                    }
                }
            }
            for item in items where item.tool == .seamlessErase {
                if !item.points.isEmpty {
                    Self.applyBrushedSeamlessErase(
                        points: item.points,
                        brushDiameter: Self.redactionBrushDiameter(lineWidthScale: item.lineWidthScale, canvasMinDimension: min(wF, hF)),
                        buffer: rawBytes,
                        width: width,
                        height: height,
                        bytesPerRow: bytesPerRow
                    )
                } else {
                    Self.applySeamlessErase(
                        rectNormalized: item.normalizedBoundingRect,
                        buffer: rawBytes,
                        width: width,
                        height: height,
                        bytesPerRow: bytesPerRow
                    )
                }
            }
            for item in items where item.tool == .solidRedact {
                let norm = item.normalizedBoundingRect
                let rect = CGRect(
                    x: norm.minX * wF,
                    y: (1.0 - norm.maxY) * hF,
                    width: max(2, norm.width * wF),
                    height: max(2, norm.height * hF)
                )
                let radius = min(rect.height * 0.22, 6 * scale)
                let bar = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
                ctx.saveGState()
                ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: 1.0))
                ctx.addPath(bar)
                ctx.fillPath()
                ctx.restoreGState()
            }
            let blurItems = items.filter { $0.tool == .blur }
            if !blurItems.isEmpty, let snapshotBeforeBlur = ctx.makeImage() {
                var fullBlurCache: [Int: CGImage] = [:]
                for item in blurItems {
                    let sigma = max(8.0, 14.0 * scale * max(0.75, min(2.0, item.lineWidthScale)))
                    if !item.points.isEmpty {
                        let key = Int(sigma.rounded())
                        let blurredFull: CGImage?
                        if let cached = fullBlurCache[key] {
                            blurredFull = cached
                        } else if let created = Self.makeFullBlurredImage(from: snapshotBeforeBlur, sigma: sigma) {
                            fullBlurCache[key] = created
                            blurredFull = created
                        } else {
                            blurredFull = nil
                        }
                        if let blurredFull {
                            Self.applyBrushedEffect(
                                points: item.points,
                                brushDiameter: Self.redactionBrushDiameter(lineWidthScale: item.lineWidthScale, canvasMinDimension: min(wF, hF)),
                                effectImage: blurredFull,
                                into: ctx,
                                width: wF,
                                height: hF
                            )
                        }
                    } else {
                        Self.applyGaussianBlur(
                            rectNormalized: item.normalizedBoundingRect,
                            sigma: sigma,
                            source: snapshotBeforeBlur,
                            into: ctx,
                            width: wF,
                            height: hF
                        )
                    }
                }
            }

            // 2. Spotlight dimming overlay with clean circular optical highlight cutouts (matching Magnifier ring aesthetics).
            let spotlights = items.filter { $0.tool == .spotlight }
            if !spotlights.isEmpty {
                ctx.saveGState()
                let path = CGMutablePath()
                path.addRect(CGRect(x: 0, y: 0, width: wF, height: hF))
                let circles = spotlights.map { spot -> (spot: CaptureAnnotationItem, ellipseRect: CGRect) in
                    let c = spot.spotlightCircle(in: CGSize(width: wF, height: hF))
                    let cgY = hF - c.center.y
                    let r = c.radius
                    return (spot, CGRect(x: c.center.x - r, y: cgY - r, width: r * 2, height: r * 2))
                }
                for entry in circles {
                    path.addEllipse(in: entry.ellipseRect)
                }
                ctx.addPath(path)
                ctx.setFillColor(CGColor(srgbRed: 0.02, green: 0.05, blue: 0.04, alpha: 0.54))
                ctx.fillPath(using: .evenOdd)

                // Double optical white + accent rim matching Magnifier
                for entry in circles {
                    ctx.saveGState()
                    ctx.setShadow(offset: CGSize(width: 0, height: -2 * scale), blur: 10 * scale, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34))
                    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.94))
                    ctx.setLineWidth(3.5 * scale)
                    ctx.strokeEllipse(in: entry.ellipseRect)
                    ctx.setShadow(offset: .zero, blur: 0, color: nil)
                    ctx.setStrokeColor(cgColor(hex: entry.spot.strokeHex, alpha: 1.0))
                    ctx.setLineWidth(1.8 * scale)
                    ctx.strokeEllipse(in: entry.ellipseRect.insetBy(dx: 1.6 * scale, dy: 1.6 * scale))
                    ctx.restoreGState()
                }
                ctx.restoreGState()
            }

            // 3. Magnifier optical callouts (reads clean pixels from current canvas before vector overlays).
            let magnifiers = items.filter { $0.tool == .magnifier }
            if !magnifiers.isEmpty, let loupeSource = ctx.makeImage() {
                for mag in magnifiers {
                    Self.drawMagnifier(mag, source: loupeSource, into: ctx, wF: wF, hF: hF, scale: scale)
                }
            }

            // 4. Vector strokes, shapes, highlighters, step counters & text.
            for item in items where !item.tool.affectsBackdropPixels {
                Self.drawVectorItem(item, into: ctx, wF: wF, hF: hF, scale: scale)
            }

            return ctx.makeImage()
        }
    }

    /// Shared circular brush diameter for Mosaic & Gaussian Blur so live SwiftUI preview matches CoreGraphics export pixel-for-pixel.
    public static func redactionBrushDiameter(lineWidthScale: CGFloat, canvasMinDimension: CGFloat) -> CGFloat {
        let scale = max(1.0, canvasMinDimension / 600.0)
        return max(16.0, 26.0 * scale * max(0.5, min(3.0, lineWidthScale)))
    }

    /// Generates a full-canvas cryptographically-jittered mosaic image used both for circular brush masking and 120fps live painting.
    public static func makeFullMosaicImage(from source: CGImage) -> CGImage? {
        let width = source.width
        let height = source.height
        guard width >= 2, height >= 2 else { return nil }
        let bytesPerRow = width * 4
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return buffer.withUnsafeMutableBytes { ptr -> CGImage? in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
            applyMosaic(
                rectNormalized: CGRect(x: 0, y: 0, width: 1, height: 1),
                buffer: base.assumingMemoryBound(to: UInt8.self),
                width: width,
                height: height,
                bytesPerRow: bytesPerRow
            )
            return ctx.makeImage()
        }
    }

    /// Generates a full-canvas Gaussian-blurred image used both for circular brush masking and 120fps live painting.
    public static func makeFullBlurredImage(from source: CGImage, sigma: CGFloat) -> CGImage? {
        let extent = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        guard extent.width >= 2, extent.height >= 2 else { return nil }
        let ciSource = CIImage(cgImage: source)
        let blurred = ciSource
            .clampedToExtent()
            .applyingGaussianBlur(sigma: Double(max(2.0, sigma)))
            .cropped(to: extent)
        return sharedCIContext.createCGImage(blurred, from: extent)
    }

    /// Composites a pre-rendered pixel effect (mosaic or Gaussian blur) strictly through a smooth circular brush stroke mask.
    static func applyBrushedEffect(
        points: [CGPoint],
        brushDiameter: CGFloat,
        effectImage: CGImage,
        into ctx: CGContext,
        width wF: CGFloat,
        height hF: CGFloat
    ) {
        guard !points.isEmpty else { return }
        let cgPts = points.map { CGPoint(x: $0.x * wF, y: (1.0 - $0.y) * hF) }
        let maskPath: CGPath
        if cgPts.count == 1 {
            let r = brushDiameter * 0.5
            maskPath = CGPath(ellipseIn: CGRect(x: cgPts[0].x - r, y: cgPts[0].y - r, width: brushDiameter, height: brushDiameter), transform: nil)
        } else {
            let stroke = CGMutablePath()
            stroke.move(to: cgPts[0])
            if cgPts.count == 2 {
                stroke.addLine(to: cgPts[1])
            } else {
                for i in 1..<(cgPts.count - 1) {
                    let mid = CGPoint(x: (cgPts[i].x + cgPts[i + 1].x) * 0.5, y: (cgPts[i].y + cgPts[i + 1].y) * 0.5)
                    stroke.addQuadCurve(to: mid, control: cgPts[i])
                }
                stroke.addLine(to: cgPts[cgPts.count - 1])
            }
            maskPath = stroke.copy(
                strokingWithWidth: brushDiameter,
                lineCap: .round,
                lineJoin: .round,
                miterLimit: 2.0
            )
        }
        ctx.saveGState()
        ctx.addPath(maskPath)
        ctx.clip()
        ctx.draw(effectImage, in: CGRect(x: 0, y: 0, width: wF, height: hF))
        ctx.restoreGState()
    }

    static func applyGaussianBlur(
        rectNormalized: CGRect,
        sigma: CGFloat,
        source: CGImage,
        into ctx: CGContext,
        width wF: CGFloat,
        height hF: CGFloat
    ) {
        let cgRect = CGRect(
            x: rectNormalized.minX * wF,
            y: (1.0 - rectNormalized.maxY) * hF,
            width: max(2, rectNormalized.width * wF),
            height: max(2, rectNormalized.height * hF)
        ).intersection(CGRect(x: 0, y: 0, width: wF, height: hF))
        guard cgRect.width >= 2, cgRect.height >= 2 else { return }

        let ciSource = CIImage(cgImage: source)
        let blurred = ciSource
            .clampedToExtent()
            .applyingGaussianBlur(sigma: Double(sigma))
            .cropped(to: cgRect)
        guard let blurredCG = sharedCIContext.createCGImage(blurred, from: cgRect) else { return }
        ctx.saveGState()
        ctx.clip(to: cgRect)
        ctx.draw(blurredCG, in: cgRect)
        ctx.restoreGState()
    }

    static func drawMagnifier(
        _ item: CaptureAnnotationItem,
        source: CGImage,
        into ctx: CGContext,
        wF: CGFloat,
        hF: CGFloat,
        scale: CGFloat
    ) {
        let radius = item.magnifierRadiusNormalized * min(wF, hF)
        guard radius >= 12 else { return }
        let centerDest = CGPoint(x: item.endNormalized.x * wF, y: (1.0 - item.endNormalized.y) * hF)
        let srcTopLeftX = item.startNormalized.x * wF
        let srcTopLeftY = item.startNormalized.y * hF
        let zoom: CGFloat = 2.2
        let srcRadius = radius / zoom
        let cropRect = CGRect(
            x: max(0, min(wF - srcRadius * 2, srcTopLeftX - srcRadius)),
            y: max(0, min(hF - srcRadius * 2, srcTopLeftY - srcRadius)),
            width: min(wF, srcRadius * 2),
            height: min(hF, srcRadius * 2)
        )
        guard let patch = source.cropping(to: cropRect) else { return }

        let destRect = CGRect(x: centerDest.x - radius, y: centerDest.y - radius, width: radius * 2, height: radius * 2)
        let srcCenterCG = CGPoint(x: item.startNormalized.x * wF, y: (1.0 - item.startNormalized.y) * hF)

        // Subtle connector line when target is offset from loupe center
        if hypot(centerDest.x - srcCenterCG.x, centerDest.y - srcCenterCG.y) > radius * 0.6 {
            ctx.saveGState()
            ctx.setStrokeColor(cgColor(hex: item.strokeHex, alpha: 0.85))
            ctx.setLineWidth(2.0 * scale)
            ctx.move(to: srcCenterCG)
            ctx.addLine(to: centerDest)
            ctx.strokePath()
            ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: 0.9))
            ctx.fillEllipse(in: CGRect(x: srcCenterCG.x - 4 * scale, y: srcCenterCG.y - 4 * scale, width: 8 * scale, height: 8 * scale))
            ctx.restoreGState()
        }

        ctx.saveGState()
        ctx.addEllipse(in: destRect)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(patch, in: destRect)
        ctx.restoreGState()

        // Double optical jade/white rim
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2 * scale), blur: 10 * scale, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.34))
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.94))
        ctx.setLineWidth(3.5 * scale)
        ctx.strokeEllipse(in: destRect)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setStrokeColor(cgColor(hex: item.strokeHex, alpha: 1.0))
        ctx.setLineWidth(1.8 * scale)
        ctx.strokeEllipse(in: destRect.insetBy(dx: 1.6 * scale, dy: 1.6 * scale))
        ctx.restoreGState()
    }

}
