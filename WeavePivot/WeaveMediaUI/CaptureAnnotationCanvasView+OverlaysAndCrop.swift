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
    func alignMovedItem(_ moved: CaptureAnnotationItem) -> (adjustX: CGFloat, adjustY: CGFloat, guideX: CGFloat?, guideY: CGFloat?) {
        let tol: CGFloat = 0.012
        let rect = moved.normalizedBoundingRect
        var xTargets: [CGFloat] = [0.5]
        var yTargets: [CGFloat] = [0.5]
        for sibling in document.items where sibling.id != moved.id {
            let sr = sibling.normalizedBoundingRect
            xTargets.append(contentsOf: [sr.minX, sr.midX, sr.maxX])
            yTargets.append(contentsOf: [sr.minY, sr.midY, sr.maxY])
        }

        var adjustX: CGFloat = 0
        var guideX: CGFloat?
        let xChecks = [rect.midX, rect.minX, rect.maxX]
        outerX: for check in xChecks {
            for target in xTargets {
                if abs(check - target) <= tol {
                    adjustX = target - check
                    guideX = target
                    break outerX
                }
            }
        }

        var adjustY: CGFloat = 0
        var guideY: CGFloat?
        let yChecks = [rect.midY, rect.minY, rect.maxY]
        outerY: for check in yChecks {
            for target in yTargets {
                if abs(check - target) <= tol {
                    adjustY = target - check
                    guideY = target
                    break outerY
                }
            }
        }
        return (adjustX, adjustY, guideX, guideY)
    }

    @ViewBuilder
    func foldCutDraftOverlay(
        axis: CaptureFoldAxis,
        start: CGPoint,
        current: CGPoint,
        in fitted: CGRect
    ) -> some View {
        let bandRect: CGRect = axis == .horizontal
            ? CGRect(
                x: fitted.minX,
                y: fitted.minY + min(start.y, current.y) * fitted.height,
                width: fitted.width,
                height: abs(current.y - start.y) * fitted.height
            )
            : CGRect(
                x: fitted.minX + min(start.x, current.x) * fitted.width,
                y: fitted.minY,
                width: abs(current.x - start.x) * fitted.width,
                height: fitted.height
            )
        Path { p in p.addRect(bandRect) }
            .fill(JadePalette.pdfRed.opacity(0.24))
            .overlay {
                Path { p in p.addRect(bandRect) }
                    .stroke(JadePalette.pdfRed, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
            .allowsHitTesting(false)
    }

    @ViewBuilder
    func annotationOverlayView(
        for item: CaptureAnnotationItem,
        in fitted: CGRect,
        scale: CGFloat,
        isDraft: Bool = false
    ) -> some View {
        let p1 = canvasPoint(item.startNormalized, in: fitted)
        let p2 = canvasPoint(item.endNormalized, in: fitted)
        let color = CaptureAnnotationDocument.swiftUIColor(hex: item.strokeHex, alpha: item.opacity)
        let lineWidth = max(2.0, 3.0 * scale * item.lineWidthScale)

        switch item.tool {
        case .rectangle:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            let corner = min(rect.width, rect.height) * 0.25 * item.cornerRadiusScale
            ZStack {
                if item.fillStyle == .filled {
                    Path { p in p.addRoundedRect(in: rect, cornerSize: CGSize(width: corner, height: corner)) }
                        .fill(color.opacity(0.24))
                }
                Path { p in p.addRoundedRect(in: rect, cornerSize: CGSize(width: corner, height: corner)) }
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: isDraft ? [6, 4] : []))
            }
            .allowsHitTesting(false)

        case .ellipse:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            ZStack {
                if item.fillStyle == .filled {
                    Path { p in p.addEllipse(in: rect) }.fill(color.opacity(0.24))
                }
                Path { p in p.addEllipse(in: rect) }
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: isDraft ? [6, 4] : []))
            }
            .allowsHitTesting(false)

        case .line:
            Path { p in
                p.move(to: p1)
                p.addLine(to: p2)
            }
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: isDraft ? [6, 4] : []))
            .allowsHitTesting(false)

        case .arrow:
            let ctrl: CGPoint? = item.arrowStyle == .curved ? canvasPoint(item.resolvedCurveControlPoint, in: fitted) : nil
            let headLength = max(10.0, 14.0 * scale * item.lineWidthScale)
            let wingAngle: CGFloat = .pi / 6.5
            let tangentStart = ctrl ?? p1
            let angle = atan2(p2.y - tangentStart.y, p2.x - tangentStart.x)
            let wing1 = CGPoint(x: p2.x - headLength * cos(angle - wingAngle), y: p2.y - headLength * sin(angle - wingAngle))
            let wing2 = CGPoint(x: p2.x - headLength * cos(angle + wingAngle), y: p2.y - headLength * sin(angle + wingAngle))
            let shaftEnd: CGPoint = {
                guard item.arrowStyle == .filled else { return p2 }
                let dx = p2.x - tangentStart.x
                let dy = p2.y - tangentStart.y
                let dist = hypot(dx, dy)
                guard dist > headLength * 0.7 else { return p2 }
                let trim = headLength * 0.62
                return CGPoint(x: p2.x - (dx / dist) * trim, y: p2.y - (dy / dist) * trim)
            }()

            ZStack {
                Path { path in
                    path.move(to: p1)
                    if let ctrl { path.addQuadCurve(to: shaftEnd, control: ctrl) } else { path.addLine(to: shaftEnd) }
                    if item.arrowStyle != .filled {
                        path.move(to: p2); path.addLine(to: wing1)
                        path.move(to: p2); path.addLine(to: wing2)
                    }
                    if item.arrowStyle == .doubleHeaded {
                        let rev = atan2(p1.y - p2.y, p1.x - p2.x)
                        path.move(to: p1); path.addLine(to: CGPoint(x: p1.x - headLength * cos(rev - wingAngle), y: p1.y - headLength * sin(rev - wingAngle)))
                        path.move(to: p1); path.addLine(to: CGPoint(x: p1.x - headLength * cos(rev + wingAngle), y: p1.y - headLength * sin(rev + wingAngle)))
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: isDraft ? [6, 4] : []))

                if item.arrowStyle == .filled {
                    Path { p in
                        p.move(to: p2); p.addLine(to: wing1); p.addLine(to: wing2); p.closeSubpath()
                    }
                    .fill(color)
                }
            }
            .allowsHitTesting(false)

        case .brush, .highlighter:
            let pts = (item.points.isEmpty ? [item.startNormalized, item.endNormalized] : item.points).map { canvasPoint($0, in: fitted) }
            let effectiveWidth = item.tool == .highlighter ? max(12, 16 * scale * item.lineWidthScale) : lineWidth
            let inkColor = item.tool == .highlighter ? color.opacity(0.38) : color
            if pts.count == 1 {
                Circle()
                    .fill(inkColor)
                    .frame(width: effectiveWidth, height: effectiveWidth)
                    .position(pts[0])
                    .allowsHitTesting(false)
            } else if pts.count >= 2 {
                smoothPolylinePath(pts)
                    .stroke(
                        inkColor,
                        style: StrokeStyle(
                            lineWidth: effectiveWidth,
                            lineCap: .round,
                            lineJoin: .round
                        )
                    )
                    .allowsHitTesting(false)
            }

        case .stepCounter:
            let radius = max(12.0, 14.0 * scale * item.lineWidthScale)
            let dist = hypot(p2.x - p1.x, p2.y - p1.y)
            ZStack {
                if dist > radius * 1.15 {
                    let angle = atan2(p2.y - p1.y, p2.x - p1.x)
                    let perp = angle + .pi * 0.5
                    let spread = radius * 0.52
                    Path { p in
                        p.move(to: CGPoint(x: p1.x + cos(perp) * spread, y: p1.y + sin(perp) * spread))
                        p.addLine(to: p2)
                        p.addLine(to: CGPoint(x: p1.x - cos(perp) * spread, y: p1.y - sin(perp) * spread))
                        p.closeSubpath()
                    }
                    .fill(color)
                }
                Circle()
                    .fill(color)
                    .overlay(Circle().strokeBorder(.white.opacity(0.92), lineWidth: 1.8))
                    .frame(width: radius * 2, height: radius * 2)
                    .overlay {
                        Text("\(item.stepNumber)")
                            .font(.system(size: radius * 1.05, weight: .bold, design: .rounded))
                            .foregroundStyle(item.strokeHex == 0xFFFFFF ? JadePalette.deep : .white)
                    }
                    .shadow(color: .black.opacity(0.24), radius: 3, y: 1)
                    .position(p1)
            }
            .allowsHitTesting(false)

        case .mosaic, .blur, .solidRedact, .seamlessErase, .spotlight, .magnifier:
            if isDraft {
                if item.tool == .magnifier {
                    liveMagnifierDraftOverlay(item: item, p1: p1, p2: p2, in: fitted, color: color)
                } else if item.tool == .spotlight {
                    let circle = item.spotlightCircle(in: fitted.size)
                    let center = CGPoint(x: fitted.minX + circle.center.x, y: fitted.minY + circle.center.y)
                    let r = circle.radius
                    let circleRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    ZStack {
                        Path { p in
                            p.addRect(fitted)
                            p.addEllipse(in: circleRect)
                        }
                        .fill(Color.black.opacity(0.54), style: FillStyle(eoFill: true))

                        Circle()
                            .strokeBorder(.white.opacity(0.95), lineWidth: 3.0)
                            .overlay(Circle().inset(by: 1.5).strokeBorder(color, lineWidth: 1.6))
                            .shadow(color: .black.opacity(0.32), radius: 8, y: 2)
                            .frame(width: r * 2, height: r * 2)
                            .position(center)
                    }
                    .allowsHitTesting(false)
                } else if item.tool == .solidRedact {
                    let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
                    let corner = min(rect.height * 0.22, 6 * scale)
                    Path { p in p.addRoundedRect(in: rect, cornerSize: CGSize(width: corner, height: corner)) }
                        .fill(color.opacity(0.92))
                        .allowsHitTesting(false)
                } else {
                    let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
                    Path { p in p.addRect(rect) }
                        .fill(JadePalette.deep.opacity(0.22))
                        .overlay {
                            Path { p in p.addRect(rect) }
                                .stroke(JadePalette.gemMid, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                        }
                        .allowsHitTesting(false)
                }
            }

        case .text:
            let label = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty {
                let fontSize = max(14.0, 18.0 * scale * item.lineWidthScale)
                Text(label)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(color)
                    .padding(.horizontal, item.fillStyle == .filled ? 8 * scale : 0)
                    .padding(.vertical, item.fillStyle == .filled ? 4 * scale : 0)
                    .background(
                        item.fillStyle == .filled
                            ? RoundedRectangle(cornerRadius: 6 * scale, style: .continuous).fill(Color.black.opacity(0.78))
                            : nil
                    )
                    .shadow(color: item.fillStyle == .filled ? .clear : Color.black.opacity(0.45), radius: 2.5, y: 1)
                    .fixedSize()
                    .offset(x: p1.x, y: p1.y)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    func liveMagnifierDraftOverlay(
        item: CaptureAnnotationItem,
        p1: CGPoint,
        p2: CGPoint,
        in fitted: CGRect,
        color: Color
    ) -> some View {
        let r = item.magnifierRadiusNormalized * min(fitted.width, fitted.height)
        let backdrop = effectiveBackdrop
        let wF = CGFloat(backdrop.width)
        let hF = CGFloat(backdrop.height)
        let zoom: CGFloat = 2.2
        let srcRadius = (item.magnifierRadiusNormalized * min(wF, hF)) / zoom
        let cropRect = CGRect(
            x: max(0, min(wF - srcRadius * 2, item.startNormalized.x * wF - srcRadius)),
            y: max(0, min(hF - srcRadius * 2, item.startNormalized.y * hF - srcRadius)),
            width: max(2, min(wF, srcRadius * 2)),
            height: max(2, min(hF, srcRadius * 2))
        )
        ZStack {
            if hypot(p2.x - p1.x, p2.y - p1.y) > r * 0.6 {
                Path { p in
                    p.move(to: p1)
                    p.addLine(to: p2)
                }
                .stroke(color.opacity(0.85), lineWidth: 2)
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .position(p1)
            }
            if let patch = backdrop.cropping(to: cropRect) {
                Image(decorative: patch, scale: 1.0)
                    .resizable()
                    .frame(width: r * 2, height: r * 2)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.95), lineWidth: 3))
                    .overlay(Circle().inset(by: 1.5).strokeBorder(color, lineWidth: 1.6))
                    .shadow(color: .black.opacity(0.32), radius: 8, y: 2)
                    .position(p2)
            } else {
                Circle()
                    .stroke(color, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    .frame(width: r * 2, height: r * 2)
                    .position(p2)
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    func selectionChrome(for item: CaptureAnnotationItem, in fitted: CGRect) -> some View {
        let handles = handlePositions(for: item, in: fitted)
        ZStack(alignment: .topLeading) {
            if item.tool == .stepCounter {
                let p1 = canvasPoint(item.startNormalized, in: fitted)
                let strokeScale = max(1.0, min(fitted.width, fitted.height) / 600.0)
                let r = max(12.0, 14.0 * strokeScale * item.lineWidthScale) + 4
                Circle()
                    .stroke(JadePalette.gemMid, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: r * 2, height: r * 2)
                    .position(p1)
                    .allowsHitTesting(false)
            } else if item.tool != .rectangle && item.tool != .arrow && item.tool != .line && item.tool != .magnifier && item.tool != .spotlight {
                let norm = item.normalizedBoundingRect
                let rect = CGRect(
                    x: fitted.minX + norm.minX * fitted.width,
                    y: fitted.minY + norm.minY * fitted.height,
                    width: norm.width * fitted.width,
                    height: norm.height * fitted.height
                )
                Path { path in
                    path.addRect(rect.insetBy(dx: -3, dy: -3))
                }
                .stroke(JadePalette.gemMid, style: StrokeStyle(lineWidth: 1.3, dash: [4, 3]))
                .allowsHitTesting(false)
            }

            ForEach(handles, id: \.0) { handle, pos in
                Circle()
                    .fill(handle == .curveControl ? JadePalette.starGold : .white)
                    .overlay(Circle().strokeBorder(JadePalette.gemMid, lineWidth: 1.8))
                    .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                    .frame(width: 11, height: 11)
                    .position(pos)
                    .allowsHitTesting(false)
            }
        }
    }

    func handlePositions(for item: CaptureAnnotationItem, in fitted: CGRect) -> [(CaptureAnnotationHandle, CGPoint)] {
        if item.tool == .arrow {
            var list: [(CaptureAnnotationHandle, CGPoint)] = [
                (.arrowStart, canvasPoint(item.startNormalized, in: fitted)),
                (.arrowEnd, canvasPoint(item.endNormalized, in: fitted))
            ]
            if item.arrowStyle == .curved {
                list.append((.curveControl, canvasPoint(item.resolvedCurveControlPoint, in: fitted)))
            }
            return list
        }
        if item.tool == .line {
            return [
                (.arrowStart, canvasPoint(item.startNormalized, in: fitted)),
                (.arrowEnd, canvasPoint(item.endNormalized, in: fitted))
            ]
        }
        if item.tool == .stepCounter {
            let p1 = canvasPoint(item.startNormalized, in: fitted)
            let p2 = canvasPoint(item.endNormalized, in: fitted)
            // Dragging the badge itself moves the whole step counter; only show a tail-tip handle when a callout tail exists.
            if hypot(p2.x - p1.x, p2.y - p1.y) > 12 {
                return [(.arrowEnd, p2)]
            }
            return []
        }
        if item.tool == .magnifier {
            let p1 = canvasPoint(item.startNormalized, in: fitted)
            let p2 = canvasPoint(item.endNormalized, in: fitted)
            let r = item.magnifierRadiusNormalized * min(fitted.width, fitted.height)
            var list: [(CaptureAnnotationHandle, CGPoint)] = [
                (.middleRight, CGPoint(x: min(fitted.maxX - 4, p2.x + r), y: p2.y))
            ]
            if hypot(p2.x - p1.x, p2.y - p1.y) > 14 {
                list.append((.arrowStart, p1))
            }
            return list
        }
        if item.tool == .spotlight {
            let c = item.spotlightCircle(in: fitted.size)
            let center = CGPoint(x: fitted.minX + c.center.x, y: fitted.minY + c.center.y)
            let r = c.radius
            return [
                (.topCenter, CGPoint(x: center.x, y: max(fitted.minY + 4, center.y - r))),
                (.bottomCenter, CGPoint(x: center.x, y: min(fitted.maxY - 4, center.y + r))),
                (.middleLeft, CGPoint(x: max(fitted.minX + 4, center.x - r), y: center.y)),
                (.middleRight, CGPoint(x: min(fitted.maxX - 4, center.x + r), y: center.y))
            ]
        }
        let norm = item.normalizedBoundingRect
        let rect = CGRect(
            x: fitted.minX + norm.minX * fitted.width,
            y: fitted.minY + norm.minY * fitted.height,
            width: norm.width * fitted.width,
            height: norm.height * fitted.height
        )
        if item.tool == .text {
            return [
                (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
                (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
                (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
                (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY))
            ]
        }
        return [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topCenter, CGPoint(x: rect.midX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.middleLeft, CGPoint(x: rect.minX, y: rect.midY)),
            (.middleRight, CGPoint(x: rect.maxX, y: rect.midY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.bottomCenter, CGPoint(x: rect.midX, y: rect.maxY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY))
        ]
    }

    func hitTestHandle(
        of item: CaptureAnnotationItem,
        atCanvasPoint point: CGPoint,
        in fitted: CGRect
    ) -> CaptureAnnotationHandle? {
        for (handle, pos) in handlePositions(for: item, in: fitted) {
            if hypot(point.x - pos.x, point.y - pos.y) <= 13 {
                return handle
            }
        }
        return nil
    }

    @ViewBuilder
    func compositeLayerSelectionChrome(for layer: CaptureCompositeImageLayer, in fitted: CGRect) -> some View {
        let handles = compositeHandlePositions(for: layer, in: fitted)
        let norm = layer.rectNormalized
        let rect = CGRect(
            x: fitted.minX + norm.minX * fitted.width,
            y: fitted.minY + norm.minY * fitted.height,
            width: norm.width * fitted.width,
            height: norm.height * fitted.height
        )
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(rect.insetBy(dx: -3, dy: -3))
            }
            .stroke(JadePalette.gemMid, style: StrokeStyle(lineWidth: 1.4, dash: [5, 3]))
            .allowsHitTesting(false)

            ForEach(handles, id: \.0) { _, pos in
                Circle()
                    .fill(.white)
                    .overlay(Circle().strokeBorder(JadePalette.gemMid, lineWidth: 1.8))
                    .frame(width: 10, height: 10)
                    .position(pos)
                    .allowsHitTesting(false)
            }
        }
    }

    func compositeHandlePositions(
        for layer: CaptureCompositeImageLayer,
        in fitted: CGRect
    ) -> [(CaptureAnnotationHandle, CGPoint)] {
        let norm = layer.rectNormalized
        let rect = CGRect(
            x: fitted.minX + norm.minX * fitted.width,
            y: fitted.minY + norm.minY * fitted.height,
            width: norm.width * fitted.width,
            height: norm.height * fitted.height
        )
        return [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topCenter, CGPoint(x: rect.midX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.middleLeft, CGPoint(x: rect.minX, y: rect.midY)),
            (.middleRight, CGPoint(x: rect.maxX, y: rect.midY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.bottomCenter, CGPoint(x: rect.midX, y: rect.maxY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY))
        ]
    }

    func hitTestCompositeHandle(
        of layer: CaptureCompositeImageLayer,
        atCanvasPoint point: CGPoint,
        in fitted: CGRect
    ) -> CaptureAnnotationHandle? {
        for (handle, pos) in compositeHandlePositions(for: layer, in: fitted) {
            if hypot(point.x - pos.x, point.y - pos.y) <= 11 {
                return handle
            }
        }
        return nil
    }

    // MARK: - Interactive 8-Handle Crop Overlay (`CAP-P1-05`)

    func cropCanvasRect(for draftRect: CGRect, in fitted: CGRect) -> CGRect {
        let s = CaptureCropGeometry.sanitized(draftRect)
        return CGRect(
            x: fitted.minX + s.minX * fitted.width,
            y: fitted.minY + s.minY * fitted.height,
            width: max(8, s.width * fitted.width),
            height: max(8, s.height * fitted.height)
        )
    }

    func cropHandlePositions(for draftRect: CGRect, in fitted: CGRect) -> [(CaptureCropHandle, CGPoint)] {
        let rect = cropCanvasRect(for: draftRect, in: fitted)
        return [
            (.topLeft, CGPoint(x: rect.minX, y: rect.minY)),
            (.topRight, CGPoint(x: rect.maxX, y: rect.minY)),
            (.bottomLeft, CGPoint(x: rect.minX, y: rect.maxY)),
            (.bottomRight, CGPoint(x: rect.maxX, y: rect.maxY)),
            (.topCenter, CGPoint(x: rect.midX, y: rect.minY)),
            (.bottomCenter, CGPoint(x: rect.midX, y: rect.maxY)),
            (.middleLeft, CGPoint(x: rect.minX, y: rect.midY)),
            (.middleRight, CGPoint(x: rect.maxX, y: rect.midY))
        ]
    }

    func hitTestCropHandle(
        for draftRect: CGRect,
        atCanvasPoint point: CGPoint,
        in fitted: CGRect
    ) -> CaptureCropHandle? {
        let rect = cropCanvasRect(for: draftRect, in: fitted)
        let cornerRadius: CGFloat = 16
        let edgeBand: CGFloat = 12

        // Check corners first so narrow selections always prioritize corner handles.
        for (handle, pos) in cropHandlePositions(for: draftRect, in: fitted) where handle.isCorner {
            if hypot(point.x - pos.x, point.y - pos.y) <= cornerRadius {
                return handle
            }
        }
        // Check mid-edge bars and full edge segments (excluding corner zones already checked).
        if abs(point.y - rect.minY) <= edgeBand, point.x >= rect.minX, point.x <= rect.maxX {
            return .topCenter
        }
        if abs(point.y - rect.maxY) <= edgeBand, point.x >= rect.minX, point.x <= rect.maxX {
            return .bottomCenter
        }
        if abs(point.x - rect.minX) <= edgeBand, point.y >= rect.minY, point.y <= rect.maxY {
            return .middleLeft
        }
        if abs(point.x - rect.maxX) <= edgeBand, point.y >= rect.minY, point.y <= rect.maxY {
            return .middleRight
        }
        return nil
    }

    @ViewBuilder
    func cropInteractiveOverlay(draftRect: CGRect, in fitted: CGRect) -> some View {
        let rect = cropCanvasRect(for: draftRect, in: fitted)
        let backdrop = effectiveBackdrop
        let pxRect = CaptureCropGeometry.pixelRect(
            for: draftRect,
            inImageWidth: backdrop.width,
            height: backdrop.height
        )
        let dimLabel = "\(Int(pxRect.width.rounded())) × \(Int(pxRect.height.rounded()))"
        let isDraggingCrop: Bool = {
            if case .cropping = dragInteraction { return true }
            return false
        }()
        let armLen: CGFloat = min(18, max(8, min(rect.width, rect.height) * 0.24))
        let edgeBarLen: CGFloat = min(22, max(10, min(rect.width, rect.height) * 0.26))
        let insetRect = rect.insetBy(dx: 1.5, dy: 1.5)

        ZStack(alignment: .topLeading) {
            // 1. Even-odd dimmed scrim outside the active crop box
            Path { p in
                p.addRect(fitted)
                p.addRect(rect)
            }
            .fill(
                Color.black.opacity(reduceTransparency ? 0.76 : 0.54),
                style: FillStyle(eoFill: true)
            )

            // 2. Subtle rule-of-thirds composition grid inside the crop box
            if rect.width >= 36 && rect.height >= 36 {
                Path { p in
                    let x1 = rect.minX + rect.width / 3.0
                    let x2 = rect.minX + rect.width * 2.0 / 3.0
                    let y1 = rect.minY + rect.height / 3.0
                    let y2 = rect.minY + rect.height * 2.0 / 3.0
                    p.move(to: CGPoint(x: x1, y: rect.minY))
                    p.addLine(to: CGPoint(x: x1, y: rect.maxY))
                    p.move(to: CGPoint(x: x2, y: rect.minY))
                    p.addLine(to: CGPoint(x: x2, y: rect.maxY))
                    p.move(to: CGPoint(x: rect.minX, y: y1))
                    p.addLine(to: CGPoint(x: rect.maxX, y: y1))
                    p.move(to: CGPoint(x: rect.minX, y: y2))
                    p.addLine(to: CGPoint(x: rect.maxX, y: y2))
                }
                .stroke(Color.white.opacity(isDraggingCrop ? 0.44 : 0.24), lineWidth: 0.75)
            }

            // 3. Crisp dual-contrast perimeter frame
            Path { p in
                p.addRect(rect)
            }
            .stroke(Color.black.opacity(0.42), lineWidth: 2.4)

            Path { p in
                p.addRect(rect)
            }
            .stroke(JadePalette.gemMid.opacity(0.95), lineWidth: 1.35)

            // 4. Four luminous L-bracket corner handles (clamped inside the frame so they never clip at full-frame)
            Path { p in
                // Top-left
                p.move(to: CGPoint(x: insetRect.minX, y: insetRect.minY + armLen))
                p.addLine(to: CGPoint(x: insetRect.minX, y: insetRect.minY))
                p.addLine(to: CGPoint(x: insetRect.minX + armLen, y: insetRect.minY))
                // Top-right
                p.move(to: CGPoint(x: insetRect.maxX - armLen, y: insetRect.minY))
                p.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.minY))
                p.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.minY + armLen))
                // Bottom-left
                p.move(to: CGPoint(x: insetRect.minX, y: insetRect.maxY - armLen))
                p.addLine(to: CGPoint(x: insetRect.minX, y: insetRect.maxY))
                p.addLine(to: CGPoint(x: insetRect.minX + armLen, y: insetRect.maxY))
                // Bottom-right
                p.move(to: CGPoint(x: insetRect.maxX - armLen, y: insetRect.maxY))
                p.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.maxY))
                p.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.maxY - armLen))
            }
            .stroke(
                Color.white,
                style: StrokeStyle(lineWidth: 3.0, lineCap: .round, lineJoin: .round)
            )
            .shadow(color: JadePalette.deep.opacity(0.45), radius: 2, y: 1)

            // 5. Four mid-edge handle bars
            if rect.width >= 48 {
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().strokeBorder(JadePalette.deep.opacity(0.32), lineWidth: 0.7))
                    .frame(width: edgeBarLen, height: 4)
                    .position(x: rect.midX, y: insetRect.minY + 1)
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().strokeBorder(JadePalette.deep.opacity(0.32), lineWidth: 0.7))
                    .frame(width: edgeBarLen, height: 4)
                    .position(x: rect.midX, y: insetRect.maxY - 1)
            }
            if rect.height >= 48 {
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().strokeBorder(JadePalette.deep.opacity(0.32), lineWidth: 0.7))
                    .frame(width: 4, height: edgeBarLen)
                    .position(x: insetRect.minX + 1, y: rect.midY)
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().strokeBorder(JadePalette.deep.opacity(0.32), lineWidth: 0.7))
                    .frame(width: 4, height: edgeBarLen)
                    .position(x: insetRect.maxX - 1, y: rect.midY)
            }

            // 6. Compact monospaced live pixel-dimension pill inside top-left corner of crop box
            if rect.width >= 72 && rect.height >= 34 {
                Text(dimLabel)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(JadePalette.deep.opacity(reduceTransparency ? 0.94 : 0.78))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                    )
                    .position(
                        x: min(rect.maxX - 42, rect.minX + 46),
                        y: min(rect.maxY - 14, rect.minY + 16)
                    )
            }
        }
        .allowsHitTesting(false)
        .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: isDraggingCrop)
    }
}
