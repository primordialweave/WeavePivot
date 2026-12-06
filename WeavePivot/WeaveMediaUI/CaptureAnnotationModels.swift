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

/// Professional capture annotation & redaction toolset (`CAP-02`, `CAP-P0-03`, `CAP-P1-04`, `CAP-P2-01`).
public enum CaptureAnnotationTool: String, CaseIterable, Codable, Sendable, Equatable {
    case rectangle
    case ellipse
    case arrow
    case line
    case brush
    case highlighter
    case stepCounter
    case text
    case mosaic
    case blur
    case solidRedact
    case seamlessErase
    case spotlight
    case magnifier

    /// True when this tool mutates underlying image pixels (requires cached pixel backdrop sync).
    public var affectsBackdropPixels: Bool {
        switch self {
        case .mosaic, .blur, .solidRedact, .seamlessErase, .spotlight, .magnifier: true
        default: false
        }
    }

    /// True when this tool records a freehand polyline of points.
    public var isFreehandPath: Bool {
        self == .brush || self == .highlighter
    }

    /// True when this redaction tool supports circular brush smearing (default) in addition to rectangular boxes.
    public var supportsBrushSmear: Bool {
        self == .mosaic || self == .blur
    }

    /// True when this tool paints with a circular brush stroke rather than dragging a rectangle.
    public func usesCircularBrush(redactShape: CaptureRedactBrushShape) -> Bool {
        if self == .seamlessErase { return true }
        return supportsBrushSmear && redactShape == .brush
    }

    /// Single source of truth mapping each annotation tool to its dedicated Liquid-Glass Jade icon (`JUI-15`).
    public var jadeIcon: JadeIconName {
        switch self {
        case .rectangle: .rectShape
        case .ellipse: .ovalShape
        case .arrow: .arrowDiagonal
        case .line: .lineStroke
        case .brush: .pencil
        case .highlighter: .highlighter
        case .stepCounter: .stepBadge
        case .text: .text
        case .mosaic: .mosaic
        case .blur: .gaussianBlur
        case .solidRedact: .solidRedact
        case .seamlessErase: .eraser
        case .spotlight: .spotlight
        case .magnifier: .loupeMagnifier
        }
    }
}

/// Application shape for mosaic & Gaussian blur redaction (`圆形涂抹画笔` default vs `矩形框选`).
public enum CaptureRedactBrushShape: String, CaseIterable, Codable, Sendable, Equatable {
    case brush
    case rectangle
}

/// Visual styles for arrow annotations (`CAP-P1-04`).
public enum CaptureArrowStyle: String, CaseIterable, Codable, Sendable, Equatable {
    case classic
    case filled
    case curved
    case doubleHeaded
}

/// Shape fill options for rectangle and ellipse annotations (`CAP-P1-04`).
public enum CaptureShapeFillStyle: String, CaseIterable, Codable, Sendable, Equatable {
    case stroke
    case filled
}

/// Interactive resize & control handles for selected vector annotations (`CAP-P0-03`, `CAP-P1-04`).
public enum CaptureAnnotationHandle: String, CaseIterable, Sendable, Equatable {
    case topLeft
    case topCenter
    case topRight
    case middleLeft
    case middleRight
    case bottomLeft
    case bottomCenter
    case bottomRight
    case arrowStart
    case arrowEnd
    case curveControl
}

/// Decorative seam rendered along a Fold Cut stitch (`CAP-P1-05`).
public enum CaptureFoldSeamStyle: String, CaseIterable, Codable, Sendable, Equatable {
    case jadeWave
    case tornPaper
    case hairline
}

/// Axis of a non-destructive Fold Cut removing an interior slice and stitching the outer sides (`CAP-P1-05`).
public enum CaptureFoldAxis: String, CaseIterable, Codable, Sendable, Equatable {
    /// Removes a horizontal band (top-to-bottom rows between `startFraction...endFraction`) and stitches top + bottom.
    case horizontal
    /// Removes a vertical band (left-to-right columns between `startFraction...endFraction`) and stitches left + right.
    case vertical
}

/// Single non-destructive Fold Cut operation (`CAP-P1-05`).
public struct CaptureFoldCut: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var axis: CaptureFoldAxis
    public var startFraction: CGFloat
    public var endFraction: CGFloat
    public var seamStyle: CaptureFoldSeamStyle

    public init(
        id: UUID = UUID(),
        axis: CaptureFoldAxis,
        startFraction: CGFloat,
        endFraction: CGFloat,
        seamStyle: CaptureFoldSeamStyle = .jadeWave
    ) {
        self.id = id
        self.axis = axis
        let lo = min(max(0.02, min(startFraction, endFraction)), 0.96)
        let hi = min(max(lo + 0.02, max(startFraction, endFraction)), 0.98)
        self.startFraction = lo
        self.endFraction = hi
        self.seamStyle = seamStyle
    }
}

/// Interactive 8-handle perimeter anchor for screenshot cropping (`CAP-P1-05`).
public enum CaptureCropHandle: CaseIterable, Sendable, Equatable, Hashable {
    case topLeft
    case topCenter
    case topRight
    case middleLeft
    case middleRight
    case bottomLeft
    case bottomCenter
    case bottomRight

    public var isCorner: Bool {
        switch self {
        case .topLeft, .topRight, .bottomLeft, .bottomRight:
            return true
        case .topCenter, .middleLeft, .middleRight, .bottomCenter:
            return false
        }
    }
}

/// Active pointer gesture mode inside the interactive crop overlay (`CAP-P1-05`).
public enum CaptureCropDragMode: Sendable, Equatable {
    case resizing(CaptureCropHandle)
    case moving
    case creating
}

/// Pure, zero-UI crop geometry, boundary clamping, orientation inverse-mapping, and annotation coordinate
/// synchronization engine shared by all capture editors and unit tests (`CAP-P1-05`).
public enum CaptureCropGeometry {
    /// Minimum normalized crop width/height (`4%` of the active canvas dimension).
    public static let minNormalizedEdge: CGFloat = 0.04
    public static let fullRect = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// Standardizes and clamps any crop rect into `[0, 1] x [0, 1]` while guaranteeing `width >= minEdge` and `height >= minEdge`.
    public static func sanitized(_ rect: CGRect, minEdge: CGFloat = minNormalizedEdge) -> CGRect {
        let clampedMin = min(0.5, max(0.01, minEdge))
        let std = rect.standardized
        guard std.minX.isFinite, std.minY.isFinite, std.width.isFinite, std.height.isFinite else {
            return fullRect
        }
        var minX = min(1.0, max(0.0, std.minX))
        var maxX = min(1.0, max(0.0, std.maxX))
        var minY = min(1.0, max(0.0, std.minY))
        var maxY = min(1.0, max(0.0, std.maxY))

        if maxX - minX < clampedMin {
            if minX + clampedMin <= 1.0 {
                maxX = minX + clampedMin
            } else {
                maxX = 1.0
                minX = max(0.0, 1.0 - clampedMin)
            }
        }
        if maxY - minY < clampedMin {
            if minY + clampedMin <= 1.0 {
                maxY = minY + clampedMin
            } else {
                maxY = 1.0
                minY = max(0.0, 1.0 - clampedMin)
            }
        }

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Returns `true` when `rect` covers the entire normalized canvas within `epsilon`.
    public static func isFullImage(_ rect: CGRect, epsilon: CGFloat = 0.0005) -> Bool {
        let s = sanitized(rect)
        return s.minX <= epsilon
            && s.minY <= epsilon
            && s.maxX >= (1.0 - epsilon)
            && s.maxY >= (1.0 - epsilon)
    }

    /// Resizes `rect` by dragging one of its 8 handles to `target`, locking opposite edge(s) and preventing inversion or overflow.
    /// Pass `aspectRatio` (width / height in normalized coordinates) when holding Shift on a corner handle.
    public static func resized(
        _ rect: CGRect,
        handle: CaptureCropHandle,
        to target: CGPoint,
        minEdge: CGFloat = minNormalizedEdge,
        aspectRatio: CGFloat? = nil
    ) -> CGRect {
        let base = sanitized(rect, minEdge: minEdge)
        let clampedMin = min(0.5, max(0.01, minEdge))
        let px = min(1.0, max(0.0, target.x))
        let py = min(1.0, max(0.0, target.y))

        var minX = base.minX
        var maxX = base.maxX
        var minY = base.minY
        var maxY = base.maxY

        switch handle {
        case .topLeft:
            minX = min(px, maxX - clampedMin)
            minY = min(py, maxY - clampedMin)
        case .topCenter:
            minY = min(py, maxY - clampedMin)
        case .topRight:
            maxX = max(px, minX + clampedMin)
            minY = min(py, maxY - clampedMin)
        case .middleLeft:
            minX = min(px, maxX - clampedMin)
        case .middleRight:
            maxX = max(px, minX + clampedMin)
        case .bottomLeft:
            minX = min(px, maxX - clampedMin)
            maxY = max(py, minY + clampedMin)
        case .bottomCenter:
            maxY = max(py, minY + clampedMin)
        case .bottomRight:
            maxX = max(px, minX + clampedMin)
            maxY = max(py, minY + clampedMin)
        }

        if handle.isCorner, let ratio = aspectRatio, ratio.isFinite, ratio > 0.01 {
            let anchorX: CGFloat = (handle == .topLeft || handle == .bottomLeft) ? base.maxX : base.minX
            let anchorY: CGFloat = (handle == .topLeft || handle == .topRight) ? base.maxY : base.minY
            let maxAvailW = (handle == .topLeft || handle == .bottomLeft) ? anchorX : (1.0 - anchorX)
            let maxAvailH = (handle == .topLeft || handle == .topRight) ? anchorY : (1.0 - anchorY)

            let rawW = maxX - minX
            let rawH = maxY - minY
            var targetW = rawW
            var targetH = targetW / ratio
            if targetH > rawH {
                targetH = rawH
                targetW = targetH * ratio
            }

            // Clamp to available space while keeping ratio and minimum edges.
            if targetW > maxAvailW {
                targetW = maxAvailW
                targetH = targetW / ratio
            }
            if targetH > maxAvailH {
                targetH = maxAvailH
                targetW = targetH * ratio
            }
            if targetW < clampedMin {
                targetW = min(maxAvailW, clampedMin)
                targetH = min(maxAvailH, max(clampedMin, targetW / ratio))
            }
            if targetH < clampedMin {
                targetH = min(maxAvailH, clampedMin)
                targetW = min(maxAvailW, max(clampedMin, targetH * ratio))
            }

            if handle == .topLeft || handle == .bottomLeft {
                minX = anchorX - targetW
                maxX = anchorX
            } else {
                minX = anchorX
                maxX = anchorX + targetW
            }
            if handle == .topLeft || handle == .topRight {
                minY = anchorY - targetH
                maxY = anchorY
            } else {
                minY = anchorY
                maxY = anchorY + targetH
            }
        }

        return sanitized(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY), minEdge: clampedMin)
    }

    /// Translates `rect` by normalized `delta` while preserving exact width & height and clamping inside `[0, 1] x [0, 1]`.
    public static func translated(_ rect: CGRect, by delta: CGPoint) -> CGRect {
        let base = sanitized(rect)
        let clampedDX = min(max(-base.minX, delta.x), 1.0 - base.maxX)
        let clampedDY = min(max(-base.minY, delta.y), 1.0 - base.maxY)
        return CGRect(
            x: base.minX + clampedDX,
            y: base.minY + clampedDY,
            width: base.width,
            height: base.height
        )
    }

    /// Builds a sanitized crop rect from a freeform drag gesture.
    public static func rectFromDrag(
        start: CGPoint,
        current: CGPoint,
        minEdge: CGFloat = minNormalizedEdge
    ) -> CGRect {
        let sx = min(1.0, max(0.0, start.x))
        let sy = min(1.0, max(0.0, start.y))
        let cx = min(1.0, max(0.0, current.x))
        let cy = min(1.0, max(0.0, current.y))
        return sanitized(
            CGRect(x: min(sx, cx), y: min(sy, cy), width: abs(cx - sx), height: abs(cy - sy)),
            minEdge: minEdge
        )
    }

    /// Exact integer pixel crop rectangle matching `CaptureAnnotationDocument.applyTransform(_:to:)` output dimensions.
    public static func pixelRect(for cropRect: CGRect, inImageWidth width: Int, height: Int) -> CGRect {
        guard width > 0, height > 0 else { return .zero }
        let crop = sanitized(cropRect)
        let imgW = CGFloat(width)
        let imgH = CGFloat(height)
        let pxX = (crop.minX * imgW).rounded()
        let pxY = (crop.minY * imgH).rounded()
        let pxW = max(min(4, imgW), (crop.width * imgW).rounded())
        let pxH = max(min(4, imgH), (crop.height * imgH).rounded())
        let bounds = CGRect(x: 0, y: 0, width: imgW, height: imgH)
        let clamped = CGRect(x: pxX, y: pxY, width: pxW, height: pxH).intersection(bounds)
        if clamped.isNull || clamped.width < 1 || clamped.height < 1 {
            return bounds
        }
        return clamped
    }

    /// Maps a normalized point from pre-crop canvas coordinates into post-crop `[0, 1] x [0, 1]` coordinates.
    public static func remapPoint(_ point: CGPoint, intoCrop crop: CGRect) -> CGPoint {
        let safeW = max(0.0001, crop.width)
        let safeH = max(0.0001, crop.height)
        return CGPoint(
            x: (point.x - crop.minX) / safeW,
            y: (point.y - crop.minY) / safeH
        )
    }

    /// Inverse of `remapPoint`: maps a normalized point from cropped space back to pre-crop space.
    public static func unmapPoint(_ point: CGPoint, fromCrop crop: CGRect) -> CGPoint {
        CGPoint(
            x: crop.minX + point.x * crop.width,
            y: crop.minY + point.y * crop.height
        )
    }

    /// Liang-Barsky exact line-segment clipping against `rect` so partially cropped arrows/lines keep their exact slope.
    public static func clipSegment(from p0: CGPoint, to p1: CGPoint, to rect: CGRect) -> (CGPoint, CGPoint)? {
        let dx = p1.x - p0.x
        let dy = p1.y - p0.y
        var t0: CGFloat = 0.0
        var t1: CGFloat = 1.0

        let edges: [(CGFloat, CGFloat)] = [
            (-dx, p0.x - rect.minX),
            (dx, rect.maxX - p0.x),
            (-dy, p0.y - rect.minY),
            (dy, rect.maxY - p0.y)
        ]

        for (p, q) in edges {
            if abs(p) < 1e-9 {
                if q < 0 { return nil }
            } else {
                let r = q / p
                if p < 0 {
                    if r > t1 { return nil }
                    if r > t0 { t0 = r }
                } else {
                    if r < t0 { return nil }
                    if r < t1 { t1 = r }
                }
            }
        }

        let clippedStart = CGPoint(x: p0.x + t0 * dx, y: p0.y + t0 * dy)
        let clippedEnd = CGPoint(x: p0.x + t1 * dx, y: p0.y + t1 * dy)
        return (clippedStart, clippedEnd)
    }

    /// Forward orientation mapping matching `CaptureAnnotationDocument.applyOrientation` in top-left normalized coordinates.
    public static func forwardOrientPoint(
        _ point: CGPoint,
        quarterTurns: Int,
        flipHorizontal: Bool,
        flipVertical: Bool
    ) -> CGPoint {
        let k = ((quarterTurns % 4) + 4) % 4
        let x = point.x - 0.5
        let y = 0.5 - point.y

        let (x1, y1): (CGFloat, CGFloat)
        switch k {
        case 1: (x1, y1) = (y, -x)
        case 2: (x1, y1) = (-x, -y)
        case 3: (x1, y1) = (-y, x)
        default: (x1, y1) = (x, y)
        }

        let x2 = flipHorizontal ? -x1 : x1
        let y2 = flipVertical ? -y1 : y1
        return CGPoint(x: x2 + 0.5, y: 0.5 - y2)
    }

    /// Inverse orientation mapping: maps a point in oriented output coordinates back to pre-orientation normalized coordinates.
    public static func inverseOrientPoint(
        _ point: CGPoint,
        quarterTurns: Int,
        flipHorizontal: Bool,
        flipVertical: Bool
    ) -> CGPoint {
        let k = ((quarterTurns % 4) + 4) % 4
        let x2 = point.x - 0.5
        let y2 = 0.5 - point.y

        let x1 = flipHorizontal ? -x2 : x2
        let y1 = flipVertical ? -y2 : y2

        let (x, y): (CGFloat, CGFloat)
        switch k {
        case 1: (x, y) = (-y1, x1)
        case 2: (x, y) = (-x1, -y1)
        case 3: (x, y) = (y1, -x1)
        default: (x, y) = (x1, y1)
        }

        return CGPoint(x: x + 0.5, y: 0.5 - y)
    }

    /// Maps a crop rect drawn on an oriented canvas back to pre-orientation normalized coordinates.
    public static func inverseOrientRect(
        _ rect: CGRect,
        quarterTurns: Int,
        flipHorizontal: Bool,
        flipVertical: Bool
    ) -> CGRect {
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY)
        ].map {
            inverseOrientPoint($0, quarterTurns: quarterTurns, flipHorizontal: flipHorizontal, flipVertical: flipVertical)
        }
        let minX = corners.map(\.x).min() ?? 0
        let maxX = corners.map(\.x).max() ?? 1
        let minY = corners.map(\.y).min() ?? 0
        let maxY = corners.map(\.y).max() ?? 1
        return sanitized(CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY))
    }

    /// Composes a new nested `innerCrop` (in current cropped coordinates) onto an optional `existingCrop` (in original coordinates).
    public static func composeCropRect(_ innerCrop: CGRect, onto existingCrop: CGRect?) -> CGRect {
        let inner = sanitized(innerCrop)
        guard let existing = existingCrop.map({ sanitized($0) }) else {
            return inner
        }
        let composed = CGRect(
            x: existing.minX + inner.minX * existing.width,
            y: existing.minY + inner.minY * existing.height,
            width: inner.width * existing.width,
            height: inner.height * existing.height
        )
        return sanitized(composed)
    }

    /// Synchronizes an existing `CaptureAnnotationItem` into the post-crop `[0, 1] x [0, 1]` coordinate system.
    /// Returns `nil` when the annotation falls completely outside `crop`.
    public static func remapItem(_ item: CaptureAnnotationItem, intoCrop crop: CGRect) -> CaptureAnnotationItem? {
        let c = sanitized(crop)
        let bounds = item.normalizedBoundingRect

        // Freehand paths, circular redaction brush smears & brushed seamless erase strokes
        if (item.tool.isFreehandPath || item.tool.supportsBrushSmear || item.tool == .seamlessErase), !item.points.isEmpty {
            let expandedCrop = c.insetBy(dx: -0.005, dy: -0.005)
            guard bounds.intersects(expandedCrop) else { return nil }
            let mappedPoints = item.points.map { CaptureAnnotationItem.clampedPoint(remapPoint($0, intoCrop: c)) }
            let mappedStart = CaptureAnnotationItem.clampedPoint(remapPoint(item.startNormalized, intoCrop: c))
            let mappedEnd = CaptureAnnotationItem.clampedPoint(remapPoint(item.endNormalized, intoCrop: c))
            return CaptureAnnotationItem(
                id: item.id,
                tool: item.tool,
                startNormalized: mappedStart,
                endNormalized: mappedEnd,
                text: item.text,
                strokeHex: item.strokeHex,
                lineWidthScale: item.lineWidthScale,
                opacity: item.opacity,
                points: mappedPoints,
                controlPointNormalized: item.controlPointNormalized.map {
                    CaptureAnnotationItem.clampedPoint(remapPoint($0, intoCrop: c))
                },
                arrowStyle: item.arrowStyle,
                fillStyle: item.fillStyle,
                stepNumber: item.stepNumber,
                cornerRadiusScale: item.cornerRadiusScale,
                rotationDegrees: item.rotationDegrees,
                isHandDrawn: item.isHandDrawn
            )
        }

        switch item.tool {
        case .rectangle, .ellipse, .mosaic, .blur, .solidRedact, .seamlessErase:
            let inter = bounds.intersection(c)
            guard !inter.isNull, inter.width >= 0.001, inter.height >= 0.001 else { return nil }
            let startIsLeft = item.startNormalized.x <= item.endNormalized.x
            let startIsTop = item.startNormalized.y <= item.endNormalized.y
            let p1 = CGPoint(x: startIsLeft ? inter.minX : inter.maxX, y: startIsTop ? inter.minY : inter.maxY)
            let p2 = CGPoint(x: startIsLeft ? inter.maxX : inter.minX, y: startIsTop ? inter.maxY : inter.minY)
            return CaptureAnnotationItem(
                id: item.id,
                tool: item.tool,
                startNormalized: remapPoint(p1, intoCrop: c),
                endNormalized: remapPoint(p2, intoCrop: c),
                text: item.text,
                strokeHex: item.strokeHex,
                lineWidthScale: item.lineWidthScale,
                opacity: item.opacity,
                points: [],
                controlPointNormalized: nil,
                arrowStyle: item.arrowStyle,
                fillStyle: item.fillStyle,
                stepNumber: item.stepNumber,
                cornerRadiusScale: item.cornerRadiusScale,
                rotationDegrees: item.rotationDegrees,
                isHandDrawn: item.isHandDrawn
            )

        case .arrow, .line:
            if item.tool == .arrow && item.arrowStyle == .curved {
                guard bounds.intersects(c) else { return nil }
                return CaptureAnnotationItem(
                    id: item.id,
                    tool: item.tool,
                    startNormalized: remapPoint(item.startNormalized, intoCrop: c),
                    endNormalized: remapPoint(item.endNormalized, intoCrop: c),
                    text: item.text,
                    strokeHex: item.strokeHex,
                    lineWidthScale: item.lineWidthScale,
                    opacity: item.opacity,
                    points: [],
                    controlPointNormalized: item.controlPointNormalized.map { remapPoint($0, intoCrop: c) },
                    arrowStyle: item.arrowStyle,
                    fillStyle: item.fillStyle,
                    stepNumber: item.stepNumber,
                    cornerRadiusScale: item.cornerRadiusScale,
                    rotationDegrees: item.rotationDegrees,
                    isHandDrawn: item.isHandDrawn
                )
            }
            guard let (clippedStart, clippedEnd) = clipSegment(from: item.startNormalized, to: item.endNormalized, to: c) else {
                return nil
            }
            return CaptureAnnotationItem(
                id: item.id,
                tool: item.tool,
                startNormalized: remapPoint(clippedStart, intoCrop: c),
                endNormalized: remapPoint(clippedEnd, intoCrop: c),
                text: item.text,
                strokeHex: item.strokeHex,
                lineWidthScale: item.lineWidthScale,
                opacity: item.opacity,
                points: [],
                controlPointNormalized: nil,
                arrowStyle: item.arrowStyle,
                fillStyle: item.fillStyle,
                stepNumber: item.stepNumber,
                cornerRadiusScale: item.cornerRadiusScale,
                rotationDegrees: item.rotationDegrees,
                isHandDrawn: item.isHandDrawn
            )

        case .text, .stepCounter:
            guard c.contains(item.startNormalized) || bounds.intersects(c) else { return nil }
            return CaptureAnnotationItem(
                id: item.id,
                tool: item.tool,
                startNormalized: remapPoint(item.startNormalized, intoCrop: c),
                endNormalized: remapPoint(item.endNormalized, intoCrop: c),
                text: item.text,
                strokeHex: item.strokeHex,
                lineWidthScale: item.lineWidthScale,
                opacity: item.opacity,
                points: [],
                controlPointNormalized: nil,
                arrowStyle: item.arrowStyle,
                fillStyle: item.fillStyle,
                stepNumber: item.stepNumber,
                cornerRadiusScale: item.cornerRadiusScale,
                rotationDegrees: item.rotationDegrees,
                isHandDrawn: item.isHandDrawn
            )

        case .spotlight, .magnifier, .brush, .highlighter:
            guard bounds.intersects(c) || c.contains(item.startNormalized) || c.contains(item.endNormalized) else {
                return nil
            }
            return CaptureAnnotationItem(
                id: item.id,
                tool: item.tool,
                startNormalized: remapPoint(item.startNormalized, intoCrop: c),
                endNormalized: remapPoint(item.endNormalized, intoCrop: c),
                text: item.text,
                strokeHex: item.strokeHex,
                lineWidthScale: item.lineWidthScale,
                opacity: item.opacity,
                points: item.points.map { remapPoint($0, intoCrop: c) },
                controlPointNormalized: item.controlPointNormalized.map { remapPoint($0, intoCrop: c) },
                arrowStyle: item.arrowStyle,
                fillStyle: item.fillStyle,
                stepNumber: item.stepNumber,
                cornerRadiusScale: item.cornerRadiusScale,
                rotationDegrees: item.rotationDegrees,
                isHandDrawn: item.isHandDrawn
            )
        }
    }

    /// Synchronizes an overlaid `CaptureCompositeImageLayer` into the post-crop `[0, 1] x [0, 1]` space.
    /// Crops the layer's bitmap proportionally when it straddles the crop boundary, and drops it if completely outside.
    public static func remapCompositeLayer(
        _ layer: CaptureCompositeImageLayer,
        intoCrop crop: CGRect
    ) -> CaptureCompositeImageLayer? {
        let c = sanitized(crop)
        let orig = layer.rectNormalized
        let inter = orig.intersection(c)
        guard !inter.isNull, inter.width >= 0.004, inter.height >= 0.004 else {
            return nil
        }
        let mappedRect = CGRect(
            x: (inter.minX - c.minX) / max(0.0001, c.width),
            y: (inter.minY - c.minY) / max(0.0001, c.height),
            width: inter.width / max(0.0001, c.width),
            height: inter.height / max(0.0001, c.height)
        )

        let isPartiallyClipped = abs(inter.minX - orig.minX) > 0.0005
            || abs(inter.minY - orig.minY) > 0.0005
            || abs(inter.width - orig.width) > 0.0005
            || abs(inter.height - orig.height) > 0.0005

        if isPartiallyClipped, let img = layer.decodedCGImage() {
            let subNorm = CGRect(
                x: (inter.minX - orig.minX) / max(0.0001, orig.width),
                y: (inter.minY - orig.minY) / max(0.0001, orig.height),
                width: inter.width / max(0.0001, orig.width),
                height: inter.height / max(0.0001, orig.height)
            )
            let subPx = pixelRect(for: subNorm, inImageWidth: img.width, height: img.height)
            if let croppedSub = img.cropping(to: subPx),
               let rebuilt = CaptureCompositeImageLayer.make(
                   from: croppedSub,
                   rectNormalized: mappedRect,
                   opacity: layer.opacity,
                   cornerRadius: layer.cornerRadius
               ) {
                return CaptureCompositeImageLayer(
                    id: layer.id,
                    rectNormalized: mappedRect,
                    opacity: layer.opacity,
                    cornerRadius: layer.cornerRadius,
                    pngData: rebuilt.pngData
                )
            }
        }

        return CaptureCompositeImageLayer(
            id: layer.id,
            rectNormalized: mappedRect,
            opacity: layer.opacity,
            cornerRadius: layer.cornerRadius,
            pngData: layer.pngData
        )
    }

    /// Maps a 1D interval `[a, b]` on post-fold-cut output back through existing fold cuts along the same axis,
    /// returning the pre-fold interval `[origA, origB]` and updated/pruned cuts relative to `[origA, origB]`.
    static func mapIntervalThroughFoldCuts(
        minVal: CGFloat,
        maxVal: CGFloat,
        cuts: [CaptureFoldCut],
        axis: CaptureFoldAxis
    ) -> (minOrig: CGFloat, maxOrig: CGFloat, remainingCuts: [CaptureFoldCut]) {
        var lo = min(1.0, max(0.0, minVal))
        var hi = min(1.0, max(lo + 0.001, maxVal))
        let updatedCuts = cuts

        // Walk cuts in reverse application order to map [lo, hi] back to pre-fold space.
        for idx in stride(from: updatedCuts.count - 1, through: 0, by: -1) {
            let cut = updatedCuts[idx]
            guard cut.axis == axis else { continue }
            let removed = cut.endFraction - cut.startFraction
            let kept = max(0.001, 1.0 - removed)
            let mapBack: (CGFloat, Bool) -> CGFloat = { t, isUpper in
                let scaled = t * kept
                if isUpper {
                    return scaled <= cut.startFraction ? scaled : scaled + removed
                } else {
                    return scaled < cut.startFraction ? scaled : scaled + removed
                }
            }
            lo = min(1.0, max(0.0, mapBack(lo, false)))
            hi = min(1.0, max(lo + 0.001, mapBack(hi, true)))
        }

        let span = max(0.001, hi - lo)
        var surviving: [CaptureFoldCut] = []
        for cut in updatedCuts {
            if cut.axis != axis {
                surviving.append(cut)
                continue
            }
            if cut.startFraction > lo + 0.005 && cut.endFraction < hi - 0.005 {
                let newStart = (cut.startFraction - lo) / span
                let newEnd = (cut.endFraction - lo) / span
                if newEnd - newStart >= 0.04 {
                    surviving.append(
                        CaptureFoldCut(
                            id: cut.id,
                            axis: cut.axis,
                            startFraction: newStart,
                            endFraction: newEnd,
                            seamStyle: cut.seamStyle
                        )
                    )
                }
            }
        }
        return (lo, hi, surviving)
    }
}
