import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif


extension CaptureVectorAnnotationCanvas {
    @ViewBuilder
    func liveBrushRedactionOverlay(
        tool: CaptureAnnotationTool,
        normalizedPoints: [CGPoint],
        in fitted: CGRect
    ) -> some View {
        if tool == .seamlessErase {
            if let patch = liveErasePatchImage,
               liveErasePatchNormalizedRect.width > 0,
               liveErasePatchNormalizedRect.height > 0 {
                let rect = CGRect(
                    x: fitted.minX + liveErasePatchNormalizedRect.minX * fitted.width,
                    y: fitted.minY + liveErasePatchNormalizedRect.minY * fitted.height,
                    width: liveErasePatchNormalizedRect.width * fitted.width,
                    height: liveErasePatchNormalizedRect.height * fitted.height
                )
                Image(decorative: patch, scale: 1.0)
                    .resizable()
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
            }
        } else {
            let effectCG: CGImage? = tool == .mosaic ? liveMosaicOverlayImage : liveBlurOverlayImage
            let canvasPts = normalizedPoints.map { canvasPoint($0, in: fitted) }
            let diameter = canvasRedactionBrushDiameter(in: fitted)
            if let effectCG, !canvasPts.isEmpty {
                Image(decorative: effectCG, scale: 1.0)
                    .resizable()
                    .frame(width: fitted.width, height: fitted.height)
                    .position(x: fitted.midX, y: fitted.midY)
                    .mask {
                        if canvasPts.count == 1 {
                            Circle()
                                .frame(width: diameter, height: diameter)
                                .position(canvasPts[0])
                        } else {
                            smoothPolylinePath(canvasPts)
                                .stroke(style: StrokeStyle(lineWidth: diameter, lineCap: .round, lineJoin: .round))
                        }
                    }
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    func liveBrushCursorRing(at point: CGPoint, in fitted: CGRect, scale: CGFloat) -> some View {
        let tool = activeTool
        let tintColor = CaptureAnnotationDocument.swiftUIColor(hex: activeColorHex, alpha: 0.96)
        let isDrawingNow: Bool = {
            if case .creatingAnnotation = dragInteraction { return true }
            return false
        }()

        if tool == .brush {
            let dotSize = max(4.0, 3.0 * scale * activeLineWidthScale)
            ZStack(alignment: .bottomLeading) {
                // Exact ink-width contact dot centered on cursor point
                Circle()
                    .fill(tintColor)
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.0))
                    .frame(width: dotSize, height: dotSize)
                    .position(point)

                // Realistic slanted Pen nib icon whose sharp tip rests directly at `point`
                Canvas { ctx, _ in
                    ctx.translateBy(x: point.x, y: point.y)
                    ctx.rotate(by: .degrees(isDrawingNow ? -40 : -45))

                    // Outer high-contrast white silhouette halo so pen pops on both black & white screenshots
                    let fullSilhouette = Path { p in
                        p.move(to: CGPoint(x: 0, y: 0))
                        p.addLine(to: CGPoint(x: 7.5, y: -3.2))
                        p.addLine(to: CGPoint(x: 24.5, y: -3.2))
                        p.addQuadCurve(to: CGPoint(x: 27.5, y: 0), control: CGPoint(x: 27.5, y: -3.2))
                        p.addQuadCurve(to: CGPoint(x: 24.5, y: 3.2), control: CGPoint(x: 27.5, y: 3.2))
                        p.addLine(to: CGPoint(x: 7.5, y: 3.2))
                        p.closeSubpath()
                    }
                    ctx.stroke(fullSilhouette, with: .color(.white.opacity(0.92)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))

                    // Colored ink nib cone touching (0, 0)
                    let nib = Path { p in
                        p.move(to: CGPoint(x: 0, y: 0))
                        p.addLine(to: CGPoint(x: 7.8, y: -3.0))
                        p.addLine(to: CGPoint(x: 7.8, y: 3.0))
                        p.closeSubpath()
                    }
                    ctx.fill(nib, with: .color(tintColor))

                    // Sculpted deep jade barrel with colored ink stripe
                    let barrel = Path(roundedRect: CGRect(x: 7.5, y: -3.1, width: 17.5, height: 6.2), cornerRadius: 1.2)
                    ctx.fill(barrel, with: .color(Color(.sRGB, red: 0.09, green: 0.17, blue: 0.15, opacity: 0.96)))
                    ctx.fill(Path(CGRect(x: 9.2, y: -1.3, width: 13.8, height: 2.6)), with: .color(tintColor.opacity(0.92)))

                    // Metallic ivory collar & end cap
                    ctx.fill(Path(CGRect(x: 7.4, y: -3.1, width: 2.0, height: 6.2)), with: .color(.white.opacity(0.9)))
                    let tailCap = Path(roundedRect: CGRect(x: 24.2, y: -3.0, width: 3.3, height: 6.0), cornerRadius: 1.5)
                    ctx.fill(tailCap, with: .color(tintColor))
                    ctx.stroke(fullSilhouette, with: .color(Color.black.opacity(0.55)), style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round))
                }
                .shadow(color: .black.opacity(0.32), radius: 2.5, y: 1.5)
            }
            .allowsHitTesting(false)
        } else if tool == .highlighter {
            let tipDiameter = max(12.0, 16.0 * scale * activeLineWidthScale)
            ZStack(alignment: .bottomLeading) {
                // Translucent luminous highlight-width preview circle centered at `point`
                Circle()
                    .fill(tintColor.opacity(0.28))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 1.4))
                    .overlay(Circle().inset(by: 0.8).strokeBorder(tintColor.opacity(0.92), lineWidth: 1.0))
                    .frame(width: tipDiameter, height: tipDiameter)
                    .position(point)

                // Realistic slanted Chisel-Tip Highlighter Marker icon whose glowing tip rests directly at `point`
                Canvas { ctx, _ in
                    ctx.translateBy(x: point.x, y: point.y)
                    ctx.rotate(by: .degrees(isDrawingNow ? -42 : -48))

                    let markerOutline = Path { p in
                        p.move(to: CGPoint(x: 0, y: 1.4))
                        p.addLine(to: CGPoint(x: 3.4, y: -3.6))
                        p.addLine(to: CGPoint(x: 9.0, y: -4.8))
                        p.addLine(to: CGPoint(x: 27.0, y: -4.8))
                        p.addQuadCurve(to: CGPoint(x: 29.8, y: -2.0), control: CGPoint(x: 29.8, y: -4.8))
                        p.addLine(to: CGPoint(x: 29.8, y: 2.0))
                        p.addQuadCurve(to: CGPoint(x: 27.0, y: 4.8), control: CGPoint(x: 29.8, y: 4.8))
                        p.addLine(to: CGPoint(x: 9.0, y: 4.8))
                        p.addLine(to: CGPoint(x: 3.4, y: 3.2))
                        p.closeSubpath()
                    }
                    ctx.stroke(markerOutline, with: .color(.white.opacity(0.94)), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))

                    // Glowing beveled chisel felt nib touching (0, 0)
                    let chiselNib = Path { p in
                        p.move(to: CGPoint(x: 0, y: 1.4))
                        p.addLine(to: CGPoint(x: 3.6, y: -3.4))
                        p.addLine(to: CGPoint(x: 8.2, y: -3.4))
                        p.addLine(to: CGPoint(x: 8.2, y: 3.0))
                        p.addLine(to: CGPoint(x: 3.6, y: 3.0))
                        p.closeSubpath()
                    }
                    ctx.fill(chiselNib, with: .color(tintColor))

                    // White/celadon shoulder collar
                    let collar = Path(roundedRect: CGRect(x: 7.8, y: -4.2, width: 4.2, height: 8.4), cornerRadius: 1.0)
                    ctx.fill(collar, with: .color(Color(.sRGB, red: 0.94, green: 0.97, blue: 0.95, opacity: 0.96)))

                    // Chunky highlighter barrel tinted in active ink color with specular sheen
                    let body = Path(roundedRect: CGRect(x: 11.4, y: -4.6, width: 18.2, height: 9.2), cornerRadius: 2.2)
                    ctx.fill(body, with: .color(tintColor.opacity(0.92)))
                    ctx.fill(Path(roundedRect: CGRect(x: 13.0, y: -3.3, width: 14.5, height: 2.2), cornerRadius: 1.0), with: .color(.white.opacity(0.45)))
                    ctx.fill(Path(CGRect(x: 14.2, y: 0.8, width: 11.6, height: 2.2)), with: .color(Color.black.opacity(0.22)))
                    ctx.stroke(markerOutline, with: .color(Color.black.opacity(0.55)), style: StrokeStyle(lineWidth: 0.95, lineCap: .round, lineJoin: .round))
                }
                .shadow(color: .black.opacity(0.32), radius: 2.5, y: 1.5)
            }
            .allowsHitTesting(false)
        } else if tool == .seamlessErase {
            // Realistic rubber Eraser icon + exact circular erase-footprint ring
            let diameter = canvasRedactionBrushDiameter(in: fitted)
            ZStack(alignment: .bottomLeading) {
                Circle()
                    .fill(Color.white.opacity(isDrawingNow ? 0.14 : 0.06))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.60), lineWidth: 2.0))
                    .overlay(Circle().inset(by: 0.9).strokeBorder(Color.white.opacity(0.95), lineWidth: 1.2))
                    .frame(width: diameter, height: diameter)
                    .position(point)

                // Slanted two-tone art rubber eraser whose soft peach/ivory erasing edge rests at `point`
                Canvas { ctx, _ in
                    ctx.translateBy(x: point.x, y: point.y)
                    ctx.rotate(by: .degrees(isDrawingNow ? -36 : -42))

                    let eraserOutline = Path(roundedRect: CGRect(x: -1.0, y: -5.8, width: 25.5, height: 11.6), cornerRadius: 2.6)
                    ctx.stroke(
                        eraserOutline,
                        with: .color(.white.opacity(0.94)),
                        style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                    )

                    // Soft beveled coral-peach rubber tip resting on the erase point
                    let rubberTip = Path(roundedRect: CGRect(x: -0.8, y: -5.5, width: 10.6, height: 11.0), cornerRadius: 2.2)
                    ctx.fill(rubberTip, with: .color(Color(.sRGB, red: 0.96, green: 0.72, blue: 0.67, opacity: 0.98)))
                    ctx.fill(
                        Path(roundedRect: CGRect(x: 0.6, y: -4.2, width: 7.4, height: 2.2), cornerRadius: 1.0),
                        with: .color(.white.opacity(0.42))
                    )

                    // Liquid Celadon jade protective paper sleeve with crisp ivory wrap band
                    let sleeve = Path(roundedRect: CGRect(x: 8.8, y: -5.5, width: 15.6, height: 11.0), cornerRadius: 2.0)
                    ctx.fill(sleeve, with: .color(JadePalette.gemMid))
                    ctx.fill(Path(CGRect(x: 8.8, y: -5.5, width: 2.4, height: 11.0)), with: .color(Color(.sRGB, red: 0.95, green: 0.98, blue: 0.96, opacity: 0.96)))
                    ctx.fill(
                        Path(roundedRect: CGRect(x: 12.2, y: -3.9, width: 10.4, height: 2.3), cornerRadius: 1.0),
                        with: .color(.white.opacity(0.36))
                    )
                    ctx.fill(
                        Path(CGRect(x: 11.4, y: 1.8, width: 12.2, height: 2.8)),
                        with: .color(Color.black.opacity(0.18))
                    )

                    ctx.stroke(
                        eraserOutline,
                        with: .color(Color.black.opacity(0.58)),
                        style: StrokeStyle(lineWidth: 0.95, lineCap: .round, lineJoin: .round)
                    )
                }
                .shadow(color: .black.opacity(0.32), radius: 2.5, y: 1.5)
            }
            .allowsHitTesting(false)
        } else {
            // Mosaic & Gaussian Blur circular adjustable smudge brush ring
            let diameter = canvasRedactionBrushDiameter(in: fitted)
            ZStack {
                Circle()
                    .strokeBorder(Color.black.opacity(0.62), lineWidth: 2.2)
                    .frame(width: diameter + 2, height: diameter + 2)
                Circle()
                    .strokeBorder(Color.white.opacity(0.95), lineWidth: 1.3)
                    .frame(width: diameter, height: diameter)
                Circle()
                    .fill(JadePalette.gemMid.opacity(0.85))
                    .frame(width: 3, height: 3)
            }
            .position(point)
            .allowsHitTesting(false)
        }
    }

    /// Slanted glass pipette Eyedropper cursor with real-time live-sampled color chamber (`CAP-P2-06`).
    @ViewBuilder
    func liveEyedropperCursor(at point: CGPoint, in fitted: CGRect) -> some View {
        let normPt = normalizedPoint(point, in: fitted)
        let sampledRGBA = CapturePrecisionInstrumentEngine.sampleRGBA(
            in: effectiveBackdrop,
            normalizedPoint: normPt
        )
        let sampledColor: Color = {
            guard let rgba = sampledRGBA else { return JadePalette.gemMid }
            return Color(
                .sRGB,
                red: Double(rgba.red) / 255.0,
                green: Double(rgba.green) / 255.0,
                blue: Double(rgba.blue) / 255.0,
                opacity: 1.0
            )
        }()

        ZStack(alignment: .bottomLeading) {
            // Exact 1-pixel sampling target reticle centered directly on `point`
            Circle()
                .strokeBorder(Color.black.opacity(0.75), lineWidth: 1.6)
                .overlay(Circle().inset(by: 0.7).strokeBorder(Color.white.opacity(0.95), lineWidth: 0.9))
                .frame(width: 6, height: 6)
                .position(point)

            // Realistic slanted Eyedropper (吸管) whose glass nozzle tip touches (0, 0)
            Canvas { ctx, _ in
                ctx.translateBy(x: point.x, y: point.y)
                ctx.rotate(by: .degrees(-45))

                let pipetteSilhouette = Path { p in
                    // Nozzle tip touching (0, 0)
                    p.move(to: CGPoint(x: 0.6, y: 0))
                    p.addLine(to: CGPoint(x: 4.5, y: -2.6))
                    p.addLine(to: CGPoint(x: 15.4, y: -2.6))
                    // Collar flange
                    p.addLine(to: CGPoint(x: 15.4, y: -4.4))
                    p.addLine(to: CGPoint(x: 18.2, y: -4.4))
                    p.addLine(to: CGPoint(x: 18.2, y: -3.5))
                    // Rounded squeeze bulb
                    p.addLine(to: CGPoint(x: 24.4, y: -3.5))
                    p.addQuadCurve(to: CGPoint(x: 28.0, y: 0), control: CGPoint(x: 28.0, y: -3.5))
                    p.addQuadCurve(to: CGPoint(x: 24.4, y: 3.5), control: CGPoint(x: 28.0, y: 3.5))
                    p.addLine(to: CGPoint(x: 18.2, y: 3.5))
                    // Lower collar flange
                    p.addLine(to: CGPoint(x: 18.2, y: 4.4))
                    p.addLine(to: CGPoint(x: 15.4, y: 4.4))
                    p.addLine(to: CGPoint(x: 15.4, y: 2.6))
                    p.addLine(to: CGPoint(x: 4.5, y: 2.6))
                    p.closeSubpath()
                }
                ctx.stroke(
                    pipetteSilhouette,
                    with: .color(.white.opacity(0.94)),
                    style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
                )

                // Translucent glass barrel
                let glassTube = Path { p in
                    p.move(to: CGPoint(x: 0.8, y: 0))
                    p.addLine(to: CGPoint(x: 4.6, y: -2.4))
                    p.addLine(to: CGPoint(x: 15.4, y: -2.4))
                    p.addLine(to: CGPoint(x: 15.4, y: 2.4))
                    p.addLine(to: CGPoint(x: 4.6, y: 2.4))
                    p.closeSubpath()
                }
                ctx.fill(glassTube, with: .color(Color(.sRGB, red: 0.94, green: 0.98, blue: 0.97, opacity: 0.92)))

                // Live sampled pixel color filling the lower fluid chamber of the pipette
                let fluidChamber = Path { p in
                    p.move(to: CGPoint(x: 1.0, y: 0))
                    p.addLine(to: CGPoint(x: 4.6, y: -2.1))
                    p.addLine(to: CGPoint(x: 11.4, y: -2.1))
                    p.addLine(to: CGPoint(x: 11.4, y: 2.1))
                    p.addLine(to: CGPoint(x: 4.6, y: 2.1))
                    p.closeSubpath()
                }
                ctx.fill(fluidChamber, with: .color(sampledColor))

                // Specular glass highlight stripe along upper tube wall
                ctx.fill(
                    Path(roundedRect: CGRect(x: 5.2, y: -1.7, width: 9.2, height: 1.0), cornerRadius: 0.5),
                    with: .color(.white.opacity(0.65))
                )

                // Sculpted ivory collar flange
                let flange = Path(roundedRect: CGRect(x: 15.2, y: -4.3, width: 3.1, height: 8.6), cornerRadius: 1.1)
                ctx.fill(flange, with: .color(Color(.sRGB, red: 0.94, green: 0.97, blue: 0.95, opacity: 0.98)))

                // Deep jade rubber squeeze bulb
                let bulb = Path(roundedRect: CGRect(x: 18.0, y: -3.5, width: 10.0, height: 7.0), cornerRadius: 3.4)
                ctx.fill(bulb, with: .color(Color(.sRGB, red: 0.08, green: 0.22, blue: 0.18, opacity: 0.98)))
                ctx.fill(
                    Path(roundedRect: CGRect(x: 19.6, y: -2.2, width: 6.2, height: 1.5), cornerRadius: 0.7),
                    with: .color(JadePalette.gemMid.opacity(0.68))
                )

                ctx.stroke(
                    pipetteSilhouette,
                    with: .color(Color.black.opacity(0.62)),
                    style: StrokeStyle(lineWidth: 0.95, lineCap: .round, lineJoin: .round)
                )
            }
            .shadow(color: .black.opacity(0.32), radius: 2.5, y: 1.5)

            // Crisp miniature floating live-color bead tucked beside the pipette bulb
            Circle()
                .fill(sampledColor)
                .overlay(Circle().strokeBorder(.white.opacity(0.95), lineWidth: 1.6))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 0.6))
                .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                .frame(width: 11, height: 11)
                .position(x: point.x + 22, y: point.y - 6)
        }
        .allowsHitTesting(false)
    }

    func smoothPolylinePath(_ pts: [CGPoint]) -> Path {
        Path { path in
            guard !pts.isEmpty else { return }
            path.move(to: pts[0])
            if pts.count == 1 {
                path.addLine(to: pts[0])
            } else if pts.count == 2 {
                path.addLine(to: pts[1])
            } else {
                for i in 1..<(pts.count - 1) {
                    let mid = CGPoint(x: (pts[i].x + pts[i + 1].x) * 0.5, y: (pts[i].y + pts[i + 1].y) * 0.5)
                    path.addQuadCurve(to: mid, control: pts[i])
                }
                path.addLine(to: pts[pts.count - 1])
            }
        }
    }

    func fittedImageRect(in container: CGSize) -> CGRect {
        if usesImageSizedViewport {
            return CGRect(origin: .zero, size: container)
        }
        if fitsDirectlyToBounds {
            if document.transform.isIdentity {
                return CGRect(origin: .zero, size: container)
            }
            if let crop = document.transform.cropRectNormalized,
               document.transform.foldCuts.isEmpty,
               document.transform.quarterTurns == 0,
               !document.transform.flipHorizontal,
               !document.transform.flipVertical {
                return CGRect(
                    x: crop.minX * container.width,
                    y: crop.minY * container.height,
                    width: max(4, crop.width * container.width),
                    height: max(4, crop.height * container.height)
                )
            }
            let backdrop = effectiveBackdrop
            let imgW = max(1, CGFloat(backdrop.width))
            let imgH = max(1, CGFloat(backdrop.height))
            let scale = min(container.width / imgW, container.height / imgH)
            let w = imgW * scale
            let h = imgH * scale
            return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
        }
        let backdrop = effectiveBackdrop
        let imgW = max(1, CGFloat(backdrop.width))
        let imgH = max(1, CGFloat(backdrop.height))
        let padW = max(80, container.width - 28)
        let padH = max(80, container.height - 28)
        let baseScale = min(padW / imgW, padH / imgH)
        let scale = baseScale * max(0.25, min(4.0, zoomScale))
        let w = imgW * scale
        let h = imgH * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }

    func normalizedPoint(_ point: CGPoint, in fitted: CGRect) -> CGPoint {
        CaptureAnnotationItem.clampedPoint(
            CGPoint(
                x: (point.x - fitted.minX) / max(1, fitted.width),
                y: (point.y - fitted.minY) / max(1, fitted.height)
            )
        )
    }

    func canvasPoint(_ normalized: CGPoint, in fitted: CGRect) -> CGPoint {
        CGPoint(
            x: fitted.minX + normalized.x * fitted.width,
            y: fitted.minY + normalized.y * fitted.height
        )
    }

    /// Applies Shift-key visual constraints (perfect square/circle, 15° snapped angles, dead-straight brush lines).
    func constrainedNormalizedEnd(
        from start: CGPoint,
        to current: CGPoint,
        for tool: CaptureAnnotationTool,
        in fitted: CGRect
    ) -> CGPoint {
        guard NSEvent.modifierFlags.contains(.shift) else { return current }
        let dxPx = (current.x - start.x) * fitted.width
        let dyPx = (current.y - start.y) * fitted.height
        switch tool {
        case .rectangle, .ellipse, .spotlight, .solidRedact, .seamlessErase, .mosaic, .blur:
            if tool.usesCircularBrush(redactShape: redactBrushShape) {
                // Straight horizontal/vertical/45° stroke when holding Shift with mosaic/blur/eraser brush
                let snapped = snappedAngleDelta(dx: dxPx, dy: dyPx, stepDegrees: 45.0)
                return CaptureAnnotationItem.clampedPoint(
                    CGPoint(x: start.x + snapped.dx / max(1, fitted.width), y: start.y + snapped.dy / max(1, fitted.height))
                )
            }
            let side = max(abs(dxPx), abs(dyPx))
            let sx: CGFloat = dxPx >= 0 ? side : -side
            let sy: CGFloat = dyPx >= 0 ? side : -side
            return CaptureAnnotationItem.clampedPoint(
                CGPoint(x: start.x + sx / max(1, fitted.width), y: start.y + sy / max(1, fitted.height))
            )

        case .arrow, .line, .brush, .highlighter:
            let step: CGFloat = (tool == .arrow || tool == .line) ? 15.0 : 45.0
            let snapped = snappedAngleDelta(dx: dxPx, dy: dyPx, stepDegrees: step)
            return CaptureAnnotationItem.clampedPoint(
                CGPoint(x: start.x + snapped.dx / max(1, fitted.width), y: start.y + snapped.dy / max(1, fitted.height))
            )

        case .stepCounter, .magnifier, .text:
            return current
        }
    }

    func snappedAngleDelta(dx: CGFloat, dy: CGFloat, stepDegrees: CGFloat) -> (dx: CGFloat, dy: CGFloat) {
        let len = hypot(dx, dy)
        guard len > 0.5 else { return (dx, dy) }
        let stepRad = stepDegrees * .pi / 180.0
        let snappedAngle = (atan2(dy, dx) / stepRad).rounded() * stepRad
        return (cos(snappedAngle) * len, sin(snappedAngle) * len)
    }

    func canvasDragGesture(in fitted: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                hoverCanvasPoint = value.location
                if shouldHideSystemCursorOnImage {
                    CapturePenCursorGuard.update(hideSystemArrow: fitted.contains(value.location))
                }
                let startNorm = normalizedPoint(value.startLocation, in: fitted)
                let currentNorm = normalizedPoint(value.location, in: fitted)

                if dragInteraction == .none {
                    if inlineEditingTextID != nil {
                        commitInlineTextEdit()
                    }
                    if isCropping, let cropBinding = cropDraftRect {
                        let currentRect = CaptureCropGeometry.sanitized(cropBinding.wrappedValue)
                        cropDragInitialRect = currentRect
                        if let hitHandle = hitTestCropHandle(for: currentRect, atCanvasPoint: value.startLocation, in: fitted) {
                            dragInteraction = .cropping(.resizing(hitHandle))
                        } else if !CaptureCropGeometry.isFullImage(currentRect), currentRect.contains(startNorm) {
                            dragInteraction = .cropping(.moving)
                        } else {
                            dragInteraction = .cropping(.creating)
                        }
                    } else if onInspectNormalizedPoint != nil {
                        dragInteraction = .inspectingPrecision
                        return
                    } else if let axis = foldCutAxis {
                        dragInteraction = .creatingFoldCut(axis)
                        draftStart = startNorm
                        draftCurrent = currentNorm
                        return
                    }

                    // Priority 1: Always allow resizing/bending the currently selected annotation's handles even while a drawing tool is active!
                    else if let selectedID = selectedItemID,
                       let currentSelected = document.item(for: selectedID),
                       let hitHandle = hitTestHandle(of: currentSelected, atCanvasPoint: value.startLocation, in: fitted) {
                        activeHandle = hitHandle
                        dragSnapshot = document.items
                        dragOriginalItem = currentSelected
                        dragInteraction = .resizingHandle(selectedID, hitHandle)
                    } else if let selectedID = selectedItemID,
                              let currentLayer = document.compositeImage(for: selectedID),
                              let hitHandle = hitTestCompositeHandle(of: currentLayer, atCanvasPoint: value.startLocation, in: fitted) {
                        activeHandle = hitHandle
                        dragCompositeSnapshot = document.compositeImages
                        dragOriginalComposite = currentLayer
                        dragInteraction = .resizingComposite(selectedID, hitHandle)
                    }
                    // Priority 2: Direct select & drag existing annotations (for non-painting tools & Select mode)
                    else if !isActivePaintingBrush,
                            let hitID = document.hitTest(at: startNorm),
                            let hitItem = document.item(for: hitID) {
                        activeHandle = nil
                        dragSnapshot = document.items
                        if NSEvent.modifierFlags.contains(.option) {
                            let clone = hitItem.duplicated(offset: .zero)
                            document.insertItemLive(clone)
                            selectedItemID = clone.id
                            dragOriginalItem = clone
                            dragInteraction = .movingItem(clone.id)
                        } else {
                            selectedItemID = hitID
                            dragOriginalItem = hitItem
                            dragInteraction = .movingItem(hitID)
                        }
                    } else if !isActivePaintingBrush,
                              let hitLayerID = document.hitTestCompositeImage(at: startNorm),
                              let hitLayer = document.compositeImage(for: hitLayerID) {
                        activeHandle = nil
                        dragCompositeSnapshot = document.compositeImages
                        selectedItemID = hitLayerID
                        dragOriginalComposite = hitLayer
                        dragInteraction = .movingComposite(hitLayerID)
                    }
                    // Priority 3: Create a brand-new annotation with the active tool
                    else if let tool = activeTool {
                        selectedItemID = nil
                        dragInteraction = .creatingAnnotation(tool)
                        if tool.supportsBrushSmear && redactBrushShape == .brush {
                            prepareLiveRedactionCacheIfNeeded(for: tool)
                        }
                        if tool.isFreehandPath || tool.usesCircularBrush(redactShape: redactBrushShape) {
                            draftStart = startNorm
                            draftCurrent = startNorm
                            draftPoints = [startNorm]
                            if tool == .seamlessErase {
                                updateLiveSeamlessErasePreview(points: draftPoints)
                            }
                        } else {
                            draftStart = startNorm
                            draftCurrent = constrainedNormalizedEnd(from: startNorm, to: currentNorm, for: tool, in: fitted)
                        }
                    } else {
                        selectedItemID = nil
                        return
                    }
                }

                switch dragInteraction {
                case .none, .inspectingPrecision:
                    return

                case .cropping(let mode):
                    guard let cropBinding = cropDraftRect else { return }
                    let initial = cropDragInitialRect ?? CaptureCropGeometry.sanitized(cropBinding.wrappedValue)
                    switch mode {
                    case .resizing(let handle):
                        let aspectRatio: CGFloat? = (handle.isCorner && NSEvent.modifierFlags.contains(.shift))
                            ? (initial.width / max(0.001, initial.height))
                            : nil
                        cropBinding.wrappedValue = CaptureCropGeometry.resized(
                            initial,
                            handle: handle,
                            to: currentNorm,
                            aspectRatio: aspectRatio
                        )
                    case .moving:
                        let delta = CGPoint(x: currentNorm.x - startNorm.x, y: currentNorm.y - startNorm.y)
                        cropBinding.wrappedValue = CaptureCropGeometry.translated(initial, by: delta)
                    case .creating:
                        let dist = hypot(currentNorm.x - startNorm.x, currentNorm.y - startNorm.y)
                        if dist >= 0.015 {
                            cropBinding.wrappedValue = CaptureCropGeometry.rectFromDrag(
                                start: startNorm,
                                current: currentNorm
                            )
                        }
                    }

                case .creatingFoldCut:
                    draftStart = startNorm
                    draftCurrent = currentNorm

                case .creatingAnnotation(let tool):
                    if tool == .text {
                        draftStart = currentNorm
                        draftCurrent = currentNorm
                    } else if tool.isFreehandPath || tool.usesCircularBrush(redactShape: redactBrushShape) {
                        var pointsChanged = false
                        if NSEvent.modifierFlags.contains(.shift) {
                            let snapped = constrainedNormalizedEnd(from: startNorm, to: currentNorm, for: tool, in: fitted)
                            draftStart = startNorm
                            draftCurrent = snapped
                            let nextPts = [startNorm, snapped]
                            if draftPoints != nextPts {
                                draftPoints = nextPts
                                pointsChanged = true
                            }
                        } else {
                            if draftPoints.isEmpty {
                                draftStart = startNorm
                                draftPoints = [startNorm]
                                pointsChanged = true
                            }
                            if let last = draftPoints.last, hypot(currentNorm.x - last.x, currentNorm.y - last.y) >= 0.0022 {
                                draftPoints.append(currentNorm)
                                pointsChanged = true
                            }
                            draftCurrent = currentNorm
                        }
                        if tool == .seamlessErase, pointsChanged {
                            updateLiveSeamlessErasePreview(points: draftPoints)
                        }
                    } else {
                        draftStart = startNorm
                        draftCurrent = constrainedNormalizedEnd(from: startNorm, to: currentNorm, for: tool, in: fitted)
                    }

                case .resizingHandle(_, let handle):
                    guard let original = dragOriginalItem else { return }
                    alignmentGuideX = nil
                    alignmentGuideY = nil
                    let aspect = fitted.width / max(1, fitted.height)
                    _ = document.setItemLive(original.resized(handle: handle, to: currentNorm, canvasAspectRatio: aspect))

                case .resizingComposite(_, let handle):
                    guard let originalLayer = dragOriginalComposite else { return }
                    _ = document.setCompositeImageLive(originalLayer.resized(handle: handle, to: currentNorm))

                case .movingItem:
                    guard let original = dragOriginalItem else { return }
                    var delta = CGPoint(x: currentNorm.x - startNorm.x, y: currentNorm.y - startNorm.y)
                    let rawMoved = original.translated(by: delta)
                    let snapped = alignMovedItem(rawMoved)
                    alignmentGuideX = snapped.guideX
                    alignmentGuideY = snapped.guideY
                    delta.x += snapped.adjustX
                    delta.y += snapped.adjustY
                    _ = document.setItemLive(original.translated(by: delta))

                case .movingComposite:
                    guard let originalLayer = dragOriginalComposite else { return }
                    let delta = CGPoint(x: currentNorm.x - startNorm.x, y: currentNorm.y - startNorm.y)
                    _ = document.setCompositeImageLive(originalLayer.translated(by: delta))
                }
            }
            .onEnded { value in
                let startNorm = normalizedPoint(value.startLocation, in: fitted)
                let endNorm = normalizedPoint(value.location, in: fitted)
                let finishedInteraction = dragInteraction
                dragInteraction = .none
                alignmentGuideX = nil
                alignmentGuideY = nil

                switch finishedInteraction {
                case .none:
                    return

                case .cropping:
                    if let cropBinding = cropDraftRect {
                        cropBinding.wrappedValue = CaptureCropGeometry.sanitized(cropBinding.wrappedValue)
                    }
                    cropDragInitialRect = nil

                case .inspectingPrecision:
                    onInspectNormalizedPoint?(endNorm)

                case .creatingFoldCut(let axis):
                    draftStart = nil
                    draftCurrent = nil
                    let lo = axis == .horizontal ? min(startNorm.y, endNorm.y) : min(startNorm.x, endNorm.x)
                    let hi = axis == .horizontal ? max(startNorm.y, endNorm.y) : max(startNorm.x, endNorm.x)
                    if hi - lo >= 0.03 {
                        document.appendFoldCut(
                            CaptureFoldCut(axis: axis, startFraction: lo, endFraction: hi, seamStyle: foldCutSeamStyle)
                        )
                    }

                case .creatingAnnotation(let tool):
                    let recordedPoints = draftPoints
                    let effectiveEnd = constrainedNormalizedEnd(from: startNorm, to: endNorm, for: tool, in: fitted)
                    draftStart = nil
                    draftCurrent = nil
                    draftPoints = []
                    let distance = hypot(effectiveEnd.x - startNorm.x, effectiveEnd.y - startNorm.y)

                    if tool == .text {
                        let preCreateSnapshot = document.items
                        let created = CaptureAnnotationItem(
                            tool: .text,
                            startNormalized: endNorm,
                            endNormalized: endNorm,
                            text: "",
                            strokeHex: activeColorHex,
                            lineWidthScale: activeLineWidthScale,
                            fillStyle: activeFillStyle
                        )
                        document.insertItemLive(created)
                        selectedItemID = created.id
                        inlineEditingUndoSnapshot = preCreateSnapshot
                        inlineEditingTextDraft = ""
                        inlineEditingTextID = created.id
                    } else if tool == .stepCounter {
                        let created = CaptureAnnotationItem(
                            tool: .stepCounter,
                            startNormalized: startNorm,
                            endNormalized: distance >= 0.015 ? effectiveEnd : startNorm,
                            strokeHex: activeColorHex,
                            lineWidthScale: activeLineWidthScale,
                            stepNumber: document.nextStepNumber
                        )
                        document.append(created)
                        selectedItemID = created.id
                    } else if tool == .magnifier {
                        let created = CaptureAnnotationItem(
                            tool: .magnifier,
                            startNormalized: startNorm,
                            endNormalized: distance >= 0.015 ? effectiveEnd : startNorm,
                            strokeHex: activeColorHex,
                            lineWidthScale: activeLineWidthScale
                        )
                        document.append(created)
                        selectedItemID = created.id
                    } else if tool == .spotlight {
                        let created = CaptureAnnotationItem(
                            tool: .spotlight,
                            startNormalized: startNorm,
                            endNormalized: distance >= 0.015 ? effectiveEnd : startNorm,
                            strokeHex: activeColorHex,
                            lineWidthScale: activeLineWidthScale
                        )
                        document.append(created)
                        selectedItemID = created.id
                    } else if tool.isFreehandPath || tool.usesCircularBrush(redactShape: redactBrushShape) {
                        var pts = recordedPoints.isEmpty ? [startNorm] : recordedPoints
                        if let last = pts.last, hypot(effectiveEnd.x - last.x, effectiveEnd.y - last.y) >= 0.0015 {
                            pts.append(effectiveEnd)
                        }
                        let created = CaptureAnnotationItem(
                            tool: tool,
                            startNormalized: pts.first ?? startNorm,
                            endNormalized: pts.last ?? effectiveEnd,
                            strokeHex: activeColorHex,
                            lineWidthScale: activeLineWidthScale,
                            points: pts
                        )
                        liveErasePatchImage = nil
                        liveErasePatchNormalizedRect = .zero
                        document.append(created)
                        // Real-pen / circular-brush / eraser feel: never pop a dashed selection box after freehand painting!
                        selectedItemID = nil
                    } else if distance >= 0.008 {
                        let created = CaptureAnnotationItem(
                            tool: tool,
                            startNormalized: startNorm,
                            endNormalized: effectiveEnd,
                            strokeHex: activeColorHex,
                            lineWidthScale: activeLineWidthScale,
                            arrowStyle: activeArrowStyle,
                            fillStyle: activeFillStyle,
                            isHandDrawn: activeHandDrawn
                        )
                        document.append(created)
                        selectedItemID = created.id
                    }

                case .resizingHandle, .movingItem:
                    let movedDist = hypot(endNorm.x - startNorm.x, endNorm.y - startNorm.y)
                    if let snapshot = dragSnapshot, dragOriginalItem != nil {
                        document.commitUndoCheckpoint(from: snapshot)
                    }
                    // Clicking an existing text annotation without dragging opens live in-place editing right on the canvas!
                    if case .movingItem(let itemID) = finishedInteraction,
                       movedDist < 0.006,
                       let tappedItem = document.item(for: itemID),
                       tappedItem.tool == .text {
                        inlineEditingUndoSnapshot = document.items
                        inlineEditingTextDraft = tappedItem.text
                        inlineEditingTextID = tappedItem.id
                    }

                case .resizingComposite, .movingComposite:
                    if let compSnapshot = dragCompositeSnapshot, dragOriginalComposite != nil {
                        document.commitCompositeImageUndoCheckpoint(from: compSnapshot)
                    }
                }

                dragSnapshot = nil
                dragOriginalItem = nil
                dragCompositeSnapshot = nil
                dragOriginalComposite = nil
                activeHandle = nil
            }
    }

}
