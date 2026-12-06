import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers


/// Pure, unit-testable crop mode state machine shared by all screenshot toolbars (`CAP-P1-05`).
public struct CaptureCropSessionState: Sendable, Equatable {
    public var isActive: Bool
    public var draftRect: CGRect

    public init(isActive: Bool = false, draftRect: CGRect = CaptureCropGeometry.fullRect) {
        self.isActive = isActive
        self.draftRect = CaptureCropGeometry.sanitized(draftRect)
    }

    /// True when the draft crop frame is strictly smaller than the full canvas and ready to apply.
    public var canApply: Bool {
        isActive && !CaptureCropGeometry.isFullImage(draftRect)
    }

    public mutating func begin(initialRect: CGRect = CaptureCropGeometry.fullRect) {
        isActive = true
        draftRect = CaptureCropGeometry.sanitized(initialRect)
    }

    public mutating func updateDraft(_ rect: CGRect) {
        draftRect = CaptureCropGeometry.sanitized(rect)
    }

    public mutating func resetDraft() {
        draftRect = CaptureCropGeometry.fullRect
    }

    public mutating func cancel() {
        isActive = false
        draftRect = CaptureCropGeometry.fullRect
    }

    @discardableResult
    public mutating func confirm(applyingTo document: inout CaptureAnnotationDocument) -> Bool {
        guard isActive else { return false }
        let applied = document.applyCrop(draftRect)
        isActive = false
        draftRect = CaptureCropGeometry.fullRect
        return applied
    }
}

/// Non-destructive canvas geometry transform (crop, fold-cut, 90° rotation, flip) persisted inside `CaptureAnnotationDocument` (`CAP-P1-05`).
public struct CaptureCanvasTransform: Codable, Sendable, Equatable {
    /// Normalized top-left crop rect (`0...1`) applied first to the original image.
    public var cropRectNormalized: CGRect?
    /// Sequential fold cuts removing redundant interior bands and stitching remaining slices cleanly.
    public var foldCuts: [CaptureFoldCut]
    /// Clockwise 90° rotation steps normalized to `0...3`.
    public var quarterTurns: Int
    public var flipHorizontal: Bool
    public var flipVertical: Bool

    public init(
        cropRectNormalized: CGRect? = nil,
        foldCuts: [CaptureFoldCut] = [],
        quarterTurns: Int = 0,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false
    ) {
        self.cropRectNormalized = cropRectNormalized.map(Self.sanitizedCropRect)
        self.foldCuts = foldCuts
        self.quarterTurns = ((quarterTurns % 4) + 4) % 4
        self.flipHorizontal = flipHorizontal
        self.flipVertical = flipVertical
    }

    public var isIdentity: Bool {
        cropRectNormalized == nil
            && foldCuts.isEmpty
            && (quarterTurns % 4) == 0
            && !flipHorizontal
            && !flipVertical
    }

    public static func sanitizedCropRect(_ rect: CGRect) -> CGRect {
        CaptureCropGeometry.sanitized(rect)
    }

    /// Pure algebraic output pixel dimensions matching `CaptureAnnotationDocument.applyTransform(_:to:)`
    /// without allocating or rasterizing any `CGImage`.
    public func transformedPixelSize(width: Int, height: Int) -> (width: Int, height: Int) {
        guard width > 0, height > 0 else { return (max(0, width), max(0, height)) }
        guard !isIdentity else { return (width, height) }
        var currentWidth = width
        var currentHeight = height

        if let crop = cropRectNormalized {
            let pxRect = CaptureCropGeometry.pixelRect(
                for: crop,
                inImageWidth: currentWidth,
                height: currentHeight
            )
            if pxRect.width >= 4, pxRect.height >= 4 {
                let cropW = Int(pxRect.width.rounded())
                let cropH = Int(pxRect.height.rounded())
                if cropW >= 1, cropH >= 1 {
                    currentWidth = cropW
                    currentHeight = cropH
                }
            }
        }

        for cut in foldCuts {
            switch cut.axis {
            case .horizontal:
                let cutStart = max(2, min(currentHeight - 4, Int((cut.startFraction * CGFloat(currentHeight)).rounded())))
                let cutEnd = max(cutStart + 2, min(currentHeight - 2, Int((cut.endFraction * CGFloat(currentHeight)).rounded())))
                let topH = cutStart
                let bottomH = currentHeight - cutEnd
                let outH = topH + bottomH
                if topH >= 2, bottomH >= 2, outH >= 4 {
                    currentHeight = outH
                }
            case .vertical:
                let cutStart = max(2, min(currentWidth - 4, Int((cut.startFraction * CGFloat(currentWidth)).rounded())))
                let cutEnd = max(cutStart + 2, min(currentWidth - 2, Int((cut.endFraction * CGFloat(currentWidth)).rounded())))
                let leftW = cutStart
                let rightW = currentWidth - cutEnd
                let outW = leftW + rightW
                if leftW >= 2, rightW >= 2, outW >= 4 {
                    currentWidth = outW
                }
            }
        }

        let turns = ((quarterTurns % 4) + 4) % 4
        if turns == 1 || turns == 3 {
            swap(&currentWidth, &currentHeight)
        }
        return (currentWidth, currentHeight)
    }
}

/// Normalized (`0...1` in top-left image coordinates) annotation item so rendering is resolution-independent
/// and non-destructively persisted as JSON (`CAP-P0-03`, `CAP-P1-04`).
public struct CaptureAnnotationItem: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let tool: CaptureAnnotationTool
    public var startNormalized: CGPoint
    public var endNormalized: CGPoint
    public var text: String
    public var strokeHex: UInt32
    public var lineWidthScale: CGFloat
    public var opacity: Double
    /// Freehand stroke points for `.brush` and `.highlighter` (normalized top-left `0...1`).
    public var points: [CGPoint]
    /// Optional quadratic control point for `.arrow` with `.curved` style.
    public var controlPointNormalized: CGPoint?
    /// Arrow rendering style (classic / filled / curved / doubleHeaded).
    public var arrowStyle: CaptureArrowStyle
    /// Fill mode for `.rectangle` and `.ellipse`.
    public var fillStyle: CaptureShapeFillStyle
    /// Auto-incrementing badge number for `.stepCounter`.
    public var stepNumber: Int
    /// Relative corner roundness for `.rectangle` (`0...1`).
    public var cornerRadiusScale: CGFloat
    /// Rotation angle in degrees for shape/text annotations.
    public var rotationDegrees: Double
    /// Deterministic sketch/hand-drawn stroke style.
    public var isHandDrawn: Bool

    private enum CodingKeys: String, CodingKey {
        case id, tool, startNormalized, endNormalized, text, strokeHex, lineWidthScale, opacity
        case points, controlPointNormalized, arrowStyle, fillStyle, stepNumber
        case cornerRadiusScale, rotationDegrees, isHandDrawn
    }

    public init(
        id: UUID = UUID(),
        tool: CaptureAnnotationTool,
        startNormalized: CGPoint,
        endNormalized: CGPoint,
        text: String = "",
        strokeHex: UInt32 = 0x67D0B1,
        lineWidthScale: CGFloat = 1.0,
        opacity: Double = 1.0,
        points: [CGPoint] = [],
        controlPointNormalized: CGPoint? = nil,
        arrowStyle: CaptureArrowStyle = .classic,
        fillStyle: CaptureShapeFillStyle = .stroke,
        stepNumber: Int = 1,
        cornerRadiusScale: CGFloat = 0.0,
        rotationDegrees: Double = 0.0,
        isHandDrawn: Bool = false
    ) {
        self.id = id
        self.tool = tool
        self.startNormalized = Self.clampedPoint(startNormalized)
        self.endNormalized = Self.clampedPoint(endNormalized)
        self.text = text
        self.strokeHex = strokeHex
        self.lineWidthScale = min(4.0, max(0.5, lineWidthScale))
        self.opacity = min(1.0, max(0.1, opacity))
        self.points = points.map(Self.clampedPoint)
        self.controlPointNormalized = controlPointNormalized.map(Self.clampedPoint)
        self.arrowStyle = arrowStyle
        self.fillStyle = fillStyle
        self.stepNumber = max(1, stepNumber)
        self.cornerRadiusScale = min(1.0, max(0.0, cornerRadiusScale))
        self.rotationDegrees = rotationDegrees.truncatingRemainder(dividingBy: 360.0)
        self.isHandDrawn = isHandDrawn
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.tool = try c.decode(CaptureAnnotationTool.self, forKey: .tool)
        self.startNormalized = Self.clampedPoint(try c.decode(CGPoint.self, forKey: .startNormalized))
        self.endNormalized = Self.clampedPoint(try c.decode(CGPoint.self, forKey: .endNormalized))
        self.text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        self.strokeHex = try c.decodeIfPresent(UInt32.self, forKey: .strokeHex) ?? 0x67D0B1
        self.lineWidthScale = min(4.0, max(0.5, try c.decodeIfPresent(CGFloat.self, forKey: .lineWidthScale) ?? 1.0))
        self.opacity = min(1.0, max(0.1, try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0))
        self.points = (try c.decodeIfPresent([CGPoint].self, forKey: .points) ?? []).map(Self.clampedPoint)
        self.controlPointNormalized = (try c.decodeIfPresent(CGPoint.self, forKey: .controlPointNormalized)).map(Self.clampedPoint)
        self.arrowStyle = try c.decodeIfPresent(CaptureArrowStyle.self, forKey: .arrowStyle) ?? .classic
        self.fillStyle = try c.decodeIfPresent(CaptureShapeFillStyle.self, forKey: .fillStyle) ?? .stroke
        self.stepNumber = max(1, try c.decodeIfPresent(Int.self, forKey: .stepNumber) ?? 1)
        self.cornerRadiusScale = min(1.0, max(0.0, try c.decodeIfPresent(CGFloat.self, forKey: .cornerRadiusScale) ?? 0.0))
        self.rotationDegrees = (try c.decodeIfPresent(Double.self, forKey: .rotationDegrees) ?? 0.0).truncatingRemainder(dividingBy: 360.0)
        self.isHandDrawn = try c.decodeIfPresent(Bool.self, forKey: .isHandDrawn) ?? false
    }

    /// Returns a freshly-ID'd duplicate slightly offset so `⌥`-drag cloning never overlaps invisibly (`CAP-P1-04`).
    public func duplicated(offset: CGPoint = CGPoint(x: 0.015, y: 0.015)) -> CaptureAnnotationItem {
        let moved = translated(by: offset)
        return CaptureAnnotationItem(
            id: UUID(),
            tool: moved.tool,
            startNormalized: moved.startNormalized,
            endNormalized: moved.endNormalized,
            text: moved.text,
            strokeHex: moved.strokeHex,
            lineWidthScale: moved.lineWidthScale,
            opacity: moved.opacity,
            points: moved.points,
            controlPointNormalized: moved.controlPointNormalized,
            arrowStyle: moved.arrowStyle,
            fillStyle: moved.fillStyle,
            stepNumber: moved.stepNumber,
            cornerRadiusScale: moved.cornerRadiusScale,
            rotationDegrees: moved.rotationDegrees,
            isHandDrawn: moved.isHandDrawn
        )
    }

    /// Resolved quadratic curve control point for `.curved` arrows.
    public var resolvedCurveControlPoint: CGPoint {
        if let explicit = controlPointNormalized {
            return explicit
        }
        let midX = (startNormalized.x + endNormalized.x) * 0.5
        let midY = (startNormalized.y + endNormalized.y) * 0.5
        let dx = endNormalized.x - startNormalized.x
        let dy = endNormalized.y - startNormalized.y
        let len = max(0.001, hypot(dx, dy))
        let bend = min(0.14, len * 0.25)
        let nx = -dy / len
        let ny = dx / len
        return Self.clampedPoint(CGPoint(x: midX + nx * bend, y: midY + ny * bend))
    }

    public var normalizedBoundingRect: CGRect {
        if (tool.isFreehandPath || tool.supportsBrushSmear || tool == .seamlessErase), !points.isEmpty {
            var minX = points[0].x
            var maxX = points[0].x
            var minY = points[0].y
            var maxY = points[0].y
            for p in points {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            let pad: CGFloat = (tool.supportsBrushSmear || tool == .seamlessErase) ? (0.022 * max(0.5, lineWidthScale)) : 0.008
            let x0 = max(0, minX - pad)
            let y0 = max(0, minY - pad)
            let x1 = min(1, maxX + pad)
            let y1 = min(1, maxY + pad)
            return CGRect(x: x0, y: y0, width: max(0.018, x1 - x0), height: max(0.018, y1 - y0))
        }
        if tool == .stepCounter {
            let r: CGFloat = 0.026 * max(0.8, min(1.8, lineWidthScale))
            let minX = max(0, min(startNormalized.x - r, endNormalized.x))
            let minY = max(0, min(startNormalized.y - r, endNormalized.y))
            let maxX = min(1, max(startNormalized.x + r, endNormalized.x))
            let maxY = min(1, max(startNormalized.y + r, endNormalized.y))
            return CGRect(x: minX, y: minY, width: max(r * 2, maxX - minX), height: max(r * 2, maxY - minY))
        }
        if tool == .magnifier {
            let r = magnifierRadiusNormalized
            let x = max(0, endNormalized.x - r)
            let y = max(0, endNormalized.y - r)
            return CGRect(x: x, y: y, width: min(1 - x, r * 2), height: min(1 - y, r * 2))
        }
        if tool == .spotlight {
            let dx = abs(endNormalized.x - startNormalized.x)
            let dy = abs(endNormalized.y - startNormalized.y)
            let cx = (startNormalized.x + endNormalized.x) * 0.5
            let cy = (startNormalized.y + endNormalized.y) * 0.5
            let r = hypot(dx, dy) < 0.015 ? spotlightDefaultRadiusNormalized : max(dx, dy) * 0.5
            let x = max(0, cx - r)
            let y = max(0, cy - r)
            return CGRect(x: x, y: y, width: min(1 - x, r * 2), height: min(1 - y, r * 2))
        }
        let raw = CGRect(
            x: min(startNormalized.x, endNormalized.x),
            y: min(startNormalized.y, endNormalized.y),
            width: abs(endNormalized.x - startNormalized.x),
            height: abs(endNormalized.y - startNormalized.y)
        )
        if tool == .text {
            let lines = max(1, text.components(separatedBy: .newlines).count)
            let maxLineChars = max(3, text.components(separatedBy: .newlines).map(\.count).max() ?? 4)
            let w = max(raw.width, min(0.72, max(0.10, CGFloat(maxLineChars) * 0.024 * max(0.75, lineWidthScale))))
            let h = max(raw.height, min(0.5, CGFloat(lines) * 0.056 * max(0.75, lineWidthScale)))
            return CGRect(x: raw.minX, y: raw.minY, width: min(1.0 - raw.minX, w), height: min(1.0 - raw.minY, h))
        }
        return raw
    }

    public var magnifierRadiusNormalized: CGFloat {
        min(0.24, max(0.055, 0.088 * max(0.6, min(2.6, lineWidthScale))))
    }

    /// Default circular spotlight radius (normalized to `min(width, height)`), matching Magnifier's circular optical geometry.
    public var spotlightDefaultRadiusNormalized: CGFloat {
        min(0.32, max(0.06, 0.11 * max(0.6, min(2.6, lineWidthScale))))
    }

    /// Resolves the exact aspect-ratio-invariant circular spotlight `(center, radius)` in top-left canvas or pixel coordinates.
    public func spotlightCircle(in size: CGSize) -> (center: CGPoint, radius: CGFloat) {
        let w = max(1, size.width)
        let h = max(1, size.height)
        let minDim = min(w, h)
        let dx = abs(endNormalized.x - startNormalized.x) * w
        let dy = abs(endNormalized.y - startNormalized.y) * h
        if hypot(dx, dy) < max(12, minDim * 0.02) {
            return (
                center: CGPoint(x: startNormalized.x * w, y: startNormalized.y * h),
                radius: max(18, spotlightDefaultRadiusNormalized * minDim)
            )
        }
        return (
            center: CGPoint(
                x: ((startNormalized.x + endNormalized.x) * 0.5) * w,
                y: ((startNormalized.y + endNormalized.y) * 0.5) * h
            ),
            radius: max(18, max(dx, dy) * 0.5)
        )
    }

    /// Hit tests a normalized top-left point against this annotation (`CAP-P0-03`, `CAP-P1-04`).
    public func hitTest(normalizedPoint point: CGPoint, tolerance: CGFloat = 0.024) -> Bool {
        switch tool {
        case .arrow:
            if arrowStyle == .curved {
                let ctrl = resolvedCurveControlPoint
                let d1 = Self.distanceFromPoint(point, toSegmentStart: startNormalized, end: ctrl)
                let d2 = Self.distanceFromPoint(point, toSegmentStart: ctrl, end: endNormalized)
                return min(d1, d2) <= tolerance * 1.25
            }
            return Self.distanceFromPoint(point, toSegmentStart: startNormalized, end: endNormalized) <= tolerance

        case .line:
            return Self.distanceFromPoint(point, toSegmentStart: startNormalized, end: endNormalized) <= tolerance

        case .brush, .highlighter:
            let effectiveTol = tool == .highlighter ? max(tolerance * 1.4, 0.024 * lineWidthScale) : max(tolerance, 0.016 * lineWidthScale)
            guard points.count >= 2 else {
                let anchor = points.first ?? startNormalized
                return hypot(point.x - anchor.x, point.y - anchor.y) <= effectiveTol
            }
            for i in 0..<(points.count - 1) {
                if Self.distanceFromPoint(point, toSegmentStart: points[i], end: points[i + 1]) <= effectiveTol {
                    return true
                }
            }
            return false

        case .mosaic, .blur, .seamlessErase:
            if !points.isEmpty {
                let brushTol = max(tolerance, 0.026 * max(0.6, lineWidthScale))
                guard points.count >= 2 else {
                    return hypot(point.x - points[0].x, point.y - points[0].y) <= brushTol
                }
                for i in 0..<(points.count - 1) {
                    if Self.distanceFromPoint(point, toSegmentStart: points[i], end: points[i + 1]) <= brushTol {
                        return true
                    }
                }
                return false
            }
            return normalizedBoundingRect.insetBy(dx: -tolerance * 0.6, dy: -tolerance * 0.6).contains(point)

        case .rectangle:
            let rect = normalizedBoundingRect
            if fillStyle == .filled {
                return rect.insetBy(dx: -tolerance * 0.5, dy: -tolerance * 0.5).contains(point)
            }
            let outer = rect.insetBy(dx: -tolerance, dy: -tolerance)
            guard outer.contains(point) else { return false }
            if rect.width <= tolerance * 2.5 || rect.height <= tolerance * 2.5 { return true }
            return !rect.insetBy(dx: tolerance, dy: tolerance).contains(point)

        case .ellipse:
            let rect = normalizedBoundingRect
            guard rect.width > 0.002, rect.height > 0.002 else { return false }
            let rx = rect.width * 0.5
            let ry = rect.height * 0.5
            let dx = (point.x - rect.midX) / rx
            let dy = (point.y - rect.midY) / ry
            let normDist = hypot(dx, dy)
            if fillStyle == .filled { return normDist <= 1.0 + tolerance * 2 }
            let edgeTol = max(0.14, tolerance / min(rx, ry))
            return abs(normDist - 1.0) <= edgeTol

        case .stepCounter:
            let badgeHit = hypot(point.x - startNormalized.x, point.y - startNormalized.y) <= 0.036 * max(0.85, lineWidthScale)
            let tailHit = Self.distanceFromPoint(point, toSegmentStart: startNormalized, end: endNormalized) <= tolerance
            return badgeHit || tailHit

        case .magnifier:
            return hypot(point.x - endNormalized.x, point.y - endNormalized.y) <= magnifierRadiusNormalized + tolerance * 0.5
                || hypot(point.x - startNormalized.x, point.y - startNormalized.y) <= tolerance

        case .spotlight:
            let cx = (startNormalized.x + endNormalized.x) * 0.5
            let cy = (startNormalized.y + endNormalized.y) * 0.5
            let dx = abs(endNormalized.x - startNormalized.x)
            let dy = abs(endNormalized.y - startNormalized.y)
            let r = hypot(dx, dy) < 0.015 ? spotlightDefaultRadiusNormalized : max(dx, dy) * 0.5
            return hypot(point.x - cx, point.y - cy) <= r + tolerance * 0.5

        case .solidRedact, .text:
            return normalizedBoundingRect.insetBy(dx: -tolerance * 0.6, dy: -tolerance * 0.6).contains(point)
        }
    }

    /// Translates the annotation by normalized `(dx, dy)` while clamping cleanly within `0...1`.
    public func translated(by delta: CGPoint) -> CaptureAnnotationItem {
        var allPts: [CGPoint] = [startNormalized, endNormalized]
        if let c = controlPointNormalized { allPts.append(c) }
        if !points.isEmpty { allPts.append(contentsOf: points) }

        let minX = allPts.map(\.x).min() ?? 0
        let maxX = allPts.map(\.x).max() ?? 1
        let minY = allPts.map(\.y).min() ?? 0
        let maxY = allPts.map(\.y).max() ?? 1

        let clampedDX = min(max(-minX, delta.x), 1.0 - maxX)
        let clampedDY = min(max(-minY, delta.y), 1.0 - maxY)

        var copy = self
        copy.startNormalized = CGPoint(x: startNormalized.x + clampedDX, y: startNormalized.y + clampedDY)
        copy.endNormalized = CGPoint(x: endNormalized.x + clampedDX, y: endNormalized.y + clampedDY)
        if let c = controlPointNormalized {
            copy.controlPointNormalized = CGPoint(x: c.x + clampedDX, y: c.y + clampedDY)
        }
        if !points.isEmpty {
            copy.points = points.map { CGPoint(x: $0.x + clampedDX, y: $0.y + clampedDY) }
        }
        return copy
    }

    /// Resizes or re-aims the annotation by dragging a specific handle (`CAP-P0-03`, `CAP-P1-04`).
    public func resized(handle: CaptureAnnotationHandle, to target: CGPoint, canvasAspectRatio: CGFloat = 1.0) -> CaptureAnnotationItem {
        let clamped = Self.clampedPoint(target)
        var copy = self

        if handle == .curveControl, tool == .arrow {
            copy.controlPointNormalized = clamped
            copy.arrowStyle = .curved
            return copy
        }

        if tool == .magnifier {
            switch handle {
            case .middleRight:
                let dxNorm = max(0.02, abs(clamped.x - endNormalized.x))
                let effectiveRadiusNorm = dxNorm * max(1.0, canvasAspectRatio)
                copy.lineWidthScale = max(0.6, min(2.6, effectiveRadiusNorm / 0.088))
            case .arrowStart, .topLeft, .middleLeft, .bottomLeft:
                copy.startNormalized = clamped
            case .arrowEnd, .topRight, .bottomRight, .topCenter, .bottomCenter, .curveControl:
                copy.endNormalized = clamped
            }
            return copy
        }

        if tool == .spotlight {
            let cx = (startNormalized.x + endNormalized.x) * 0.5
            let cy = (startNormalized.y + endNormalized.y) * 0.5
            let scaleX = max(1.0, canvasAspectRatio)
            let scaleY = max(1.0, 1.0 / max(0.1, canvasAspectRatio))
            let distMinDim = hypot((clamped.x - cx) * scaleX, (clamped.y - cy) * scaleY)
            let radiusMinDim = max(0.04, min(0.48, distMinDim))
            let rx = radiusMinDim / scaleX
            let ry = radiusMinDim / scaleY
            copy.startNormalized = Self.clampedPoint(CGPoint(x: cx - rx, y: cy - ry))
            copy.endNormalized = Self.clampedPoint(CGPoint(x: cx + rx, y: cy + ry))
            return copy
        }

        if tool == .arrow || tool == .line || tool == .stepCounter {
            switch handle {
            case .arrowStart, .topLeft, .middleLeft, .bottomLeft:
                copy.startNormalized = clamped
            case .arrowEnd, .topRight, .middleRight, .bottomRight, .topCenter, .bottomCenter:
                copy.endNormalized = clamped
            case .curveControl:
                copy.controlPointNormalized = clamped
            }
            return copy
        }

        if tool == .text {
            let oldRect = normalizedBoundingRect
            let oldHeight = max(0.02, oldRect.height)
            let newHeight: CGFloat
            switch handle {
            case .bottomLeft, .bottomCenter, .bottomRight:
                newHeight = max(0.02, clamped.y - oldRect.minY)
            case .topLeft, .topCenter, .topRight:
                newHeight = max(0.02, oldRect.maxY - clamped.y)
                copy.startNormalized = Self.clampedPoint(
                    CGPoint(x: copy.startNormalized.x, y: min(clamped.y, oldRect.maxY - 0.02))
                )
            case .middleRight:
                let ratio = max(0.03, clamped.x - oldRect.minX) / max(0.04, oldRect.width)
                newHeight = oldHeight * ratio
            case .middleLeft:
                let ratio = max(0.03, oldRect.maxX - clamped.x) / max(0.04, oldRect.width)
                newHeight = oldHeight * ratio
            case .arrowStart, .arrowEnd, .curveControl:
                newHeight = oldHeight
            }
            let scaleRatio = newHeight / oldHeight
            copy.lineWidthScale = max(0.55, min(3.2, lineWidthScale * scaleRatio))
            copy.endNormalized = copy.startNormalized
            return copy
        }

        let oldRect = normalizedBoundingRect
        var rect = oldRect
        let minEdge: CGFloat = 0.012
        switch handle {
        case .topLeft:
            let newMinX = min(clamped.x, rect.maxX - minEdge)
            let newMinY = min(clamped.y, rect.maxY - minEdge)
            rect = CGRect(x: newMinX, y: newMinY, width: rect.maxX - newMinX, height: rect.maxY - newMinY)
        case .topCenter:
            let newMinY = min(clamped.y, rect.maxY - minEdge)
            rect = CGRect(x: rect.minX, y: newMinY, width: rect.width, height: rect.maxY - newMinY)
        case .topRight:
            let newMaxX = max(clamped.x, rect.minX + minEdge)
            let newMinY = min(clamped.y, rect.maxY - minEdge)
            rect = CGRect(x: rect.minX, y: newMinY, width: newMaxX - rect.minX, height: rect.maxY - newMinY)
        case .middleLeft:
            let newMinX = min(clamped.x, rect.maxX - minEdge)
            rect = CGRect(x: newMinX, y: rect.minY, width: rect.maxX - newMinX, height: rect.height)
        case .middleRight:
            let newMaxX = max(clamped.x, rect.minX + minEdge)
            rect = CGRect(x: rect.minX, y: rect.minY, width: newMaxX - rect.minX, height: rect.height)
        case .bottomLeft:
            let newMinX = min(clamped.x, rect.maxX - minEdge)
            let newMaxY = max(clamped.y, rect.minY + minEdge)
            rect = CGRect(x: newMinX, y: rect.minY, width: rect.maxX - newMinX, height: newMaxY - rect.minY)
        case .bottomCenter:
            let newMaxY = max(clamped.y, rect.minY + minEdge)
            rect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: newMaxY - rect.minY)
        case .bottomRight:
            let newMaxX = max(clamped.x, rect.minX + minEdge)
            let newMaxY = max(clamped.y, rect.minY + minEdge)
            rect = CGRect(x: rect.minX, y: rect.minY, width: newMaxX - rect.minX, height: newMaxY - rect.minY)
        case .arrowStart, .arrowEnd, .curveControl:
            break
        }

        if !points.isEmpty, oldRect.width > 0.0001, oldRect.height > 0.0001 {
            copy.points = points.map { pt in
                let fx = (pt.x - oldRect.minX) / oldRect.width
                let fy = (pt.y - oldRect.minY) / oldRect.height
                return Self.clampedPoint(CGPoint(x: rect.minX + fx * rect.width, y: rect.minY + fy * rect.height))
            }
        }
        copy.startNormalized = rect.origin
        copy.endNormalized = CGPoint(x: rect.maxX, y: rect.maxY)
        return copy
    }

    public static func clampedPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(1.0, max(0.0, point.x)), y: min(1.0, max(0.0, point.y)))
    }

    private static func distanceFromPoint(_ p: CGPoint, toSegmentStart a: CGPoint, end b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq <= 1e-9 { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(1.0, max(0.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// Non-destructive pasted/appended image layer composited onto the capture canvas (`CAP-P3-01`).
public struct CaptureCompositeImageLayer: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    /// Normalized top-left rect (`0...1`) inside the transformed canvas.
    public var rectNormalized: CGRect
    public var opacity: Double
    public var cornerRadius: CGFloat
    /// Compact PNG payload (auto-bounded on insertion so project JSON remains fast & responsive).
    public var pngData: Data

    public init(
        id: UUID = UUID(),
        rectNormalized: CGRect,
        opacity: Double = 1.0,
        cornerRadius: CGFloat = 10,
        pngData: Data
    ) {
        self.id = id
        self.rectNormalized = Self.clampedRect(rectNormalized)
        self.opacity = min(1.0, max(0.05, opacity))
        self.cornerRadius = max(0, cornerRadius)
        self.pngData = pngData
    }

    public static func make(
        from image: CGImage,
        rectNormalized: CGRect = CGRect(x: 0.14, y: 0.14, width: 0.44, height: 0.44),
        opacity: Double = 1.0,
        cornerRadius: CGFloat = 10,
        maxEdge: Int = 1400
    ) -> CaptureCompositeImageLayer? {
        let scaled = CaptureAnnotationDocument.downscaleIfNeeded(image, maxDimension: maxEdge)
        let mutable = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutable, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, scaled, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return CaptureCompositeImageLayer(
            rectNormalized: rectNormalized,
            opacity: opacity,
            cornerRadius: cornerRadius,
            pngData: mutable as Data
        )
    }

    public func decodedCGImage() -> CGImage? {
        guard let src = CGImageSourceCreateWithData(pngData as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    public func hitTest(normalizedPoint point: CGPoint, tolerance: CGFloat = 0.014) -> Bool {
        rectNormalized.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
    }

    public func translated(by delta: CGPoint) -> CaptureCompositeImageLayer {
        let clampedDX = min(max(-rectNormalized.minX, delta.x), 1.0 - rectNormalized.maxX)
        let clampedDY = min(max(-rectNormalized.minY, delta.y), 1.0 - rectNormalized.maxY)
        var copy = self
        copy.rectNormalized = CGRect(
            x: rectNormalized.minX + clampedDX,
            y: rectNormalized.minY + clampedDY,
            width: rectNormalized.width,
            height: rectNormalized.height
        )
        return copy
    }

    public func resized(handle: CaptureAnnotationHandle, to target: CGPoint) -> CaptureCompositeImageLayer {
        let clamped = CaptureAnnotationItem.clampedPoint(target)
        var rect = rectNormalized
        let minEdge: CGFloat = 0.05
        switch handle {
        case .topLeft:
            let nx = min(clamped.x, rect.maxX - minEdge)
            let ny = min(clamped.y, rect.maxY - minEdge)
            rect = CGRect(x: nx, y: ny, width: rect.maxX - nx, height: rect.maxY - ny)
        case .topCenter:
            let ny = min(clamped.y, rect.maxY - minEdge)
            rect = CGRect(x: rect.minX, y: ny, width: rect.width, height: rect.maxY - ny)
        case .topRight:
            let mx = max(clamped.x, rect.minX + minEdge)
            let ny = min(clamped.y, rect.maxY - minEdge)
            rect = CGRect(x: rect.minX, y: ny, width: mx - rect.minX, height: rect.maxY - ny)
        case .middleLeft:
            let nx = min(clamped.x, rect.maxX - minEdge)
            rect = CGRect(x: nx, y: rect.minY, width: rect.maxX - nx, height: rect.height)
        case .middleRight:
            let mx = max(clamped.x, rect.minX + minEdge)
            rect = CGRect(x: rect.minX, y: rect.minY, width: mx - rect.minX, height: rect.height)
        case .bottomLeft:
            let nx = min(clamped.x, rect.maxX - minEdge)
            let my = max(clamped.y, rect.minY + minEdge)
            rect = CGRect(x: nx, y: rect.minY, width: rect.maxX - nx, height: my - rect.minY)
        case .bottomCenter:
            let my = max(clamped.y, rect.minY + minEdge)
            rect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: my - rect.minY)
        case .bottomRight:
            let mx = max(clamped.x, rect.minX + minEdge)
            let my = max(clamped.y, rect.minY + minEdge)
            rect = CGRect(x: rect.minX, y: rect.minY, width: mx - rect.minX, height: my - rect.minY)
        case .arrowStart, .arrowEnd, .curveControl:
            break
        }
        var copy = self
        copy.rectNormalized = Self.clampedRect(rect)
        return copy
    }

    private static func clampedRect(_ rect: CGRect) -> CGRect {
        let std = rect.standardized
        let w = min(1.0, max(0.05, std.width))
        let h = min(1.0, max(0.05, std.height))
        let x = min(1.0 - w, max(0.0, std.minX))
        let y = min(1.0 - h, max(0.0, std.minY))
        return CGRect(x: x, y: y, width: w, height: h)
    }
}
