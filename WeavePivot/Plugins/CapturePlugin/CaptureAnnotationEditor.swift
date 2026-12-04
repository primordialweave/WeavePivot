import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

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
    var jadeIcon: JadeIconName {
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
    fileprivate static func mapIntervalThroughFoldCuts(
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
        let scaled = CaptureDiffCurtainEngine.downscaleIfNeeded(image, maxDimension: maxEdge)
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

/// Complete history snapshot capturing vector annotations, non-destructive composite images, transforms, and Song-Porcelain gallery frame.
private struct CaptureDocumentSnapshot: Equatable, Sendable {
    let items: [CaptureAnnotationItem]
    let compositeImages: [CaptureCompositeImageLayer]
    let transform: CaptureCanvasTransform
    let galleryFrame: CaptureGalleryFrameConfig?
}

/// Pure non-destructive layer, multi-image composition, transform & gallery-frame document (`CAP-02`, `CAP-P0-03`, `CAP-P1-04..05`, `CAP-P2-01..02`, `CAP-P3-01`).
public struct CaptureAnnotationDocument: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 2

    public var schemaVersion: Int = CaptureAnnotationDocument.currentSchemaVersion
    public private(set) var items: [CaptureAnnotationItem] = []
    public private(set) var compositeImages: [CaptureCompositeImageLayer] = []
    public private(set) var transform: CaptureCanvasTransform = CaptureCanvasTransform()
    public private(set) var galleryFrame: CaptureGalleryFrameConfig? = nil

    private var undoStack: [CaptureDocumentSnapshot] = []
    private var redoStack: [CaptureDocumentSnapshot] = []

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, items, compositeImages, transform, galleryFrame
    }

    public init(
        items: [CaptureAnnotationItem] = [],
        compositeImages: [CaptureCompositeImageLayer] = [],
        transform: CaptureCanvasTransform = CaptureCanvasTransform(),
        galleryFrame: CaptureGalleryFrameConfig? = nil
    ) {
        self.items = items
        self.compositeImages = compositeImages
        self.transform = transform
        self.galleryFrame = galleryFrame
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.items = try c.decodeIfPresent([CaptureAnnotationItem].self, forKey: .items) ?? []
        self.compositeImages = try c.decodeIfPresent([CaptureCompositeImageLayer].self, forKey: .compositeImages) ?? []
        self.transform = try c.decodeIfPresent(CaptureCanvasTransform.self, forKey: .transform) ?? CaptureCanvasTransform()
        self.galleryFrame = try c.decodeIfPresent(CaptureGalleryFrameConfig.self, forKey: .galleryFrame)
        self.undoStack = []
        self.redoStack = []
    }

    public static func == (lhs: CaptureAnnotationDocument, rhs: CaptureAnnotationDocument) -> Bool {
        lhs.schemaVersion == rhs.schemaVersion
            && lhs.items == rhs.items
            && lhs.compositeImages == rhs.compositeImages
            && lhs.transform == rhs.transform
            && lhs.galleryFrame == rhs.galleryFrame
    }

    public var isEmpty: Bool {
        items.isEmpty && compositeImages.isEmpty && transform.isIdentity && (galleryFrame?.isEnabled != true)
    }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// Next sequential step badge number (`1, 2, 3...`) for `.stepCounter` (`CAP-P1-04`).
    public var nextStepNumber: Int {
        (items.filter { $0.tool == .stepCounter }.map(\.stepNumber).max() ?? 0) + 1
    }

    /// Lightweight fingerprint of pixel-affecting layers (`mosaic`, `blur`, `spotlight`, `magnifier`) so interactive editors
    /// only re-rasterize the backdrop when pixel layers or canvas transforms change (`CAP-P0-03`, `CAP-P1-04`).
    public var mosaicSignature: [CaptureAnnotationItem] {
        items.filter { $0.tool.affectsBackdropPixels }
    }

    public mutating func append(_ item: CaptureAnnotationItem) {
        pushUndoSnapshot(currentSnapshot)
        items.append(item)
    }

    @discardableResult
    public mutating func updateItem(id: UUID, _ mutate: (inout CaptureAnnotationItem) -> Void) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return false }
        let before = currentSnapshot
        mutate(&items[idx])
        guard items != before.items else { return false }
        pushUndoSnapshot(before)
        return true
    }

    @discardableResult
    public mutating func setItemLive(_ updated: CaptureAnnotationItem) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == updated.id }) else { return false }
        items[idx] = updated
        return true
    }

    /// Inserts an item live during `⌥`-drag cloning or in-place text creation without pushing an extra undo checkpoint until commit.
    public mutating func insertItemLive(_ item: CaptureAnnotationItem) {
        items.append(item)
    }

    /// Replaces the live items array without pushing an undo checkpoint (used to discard cancelled in-place text drafts cleanly).
    public mutating func restoreItemsLive(_ nextItems: [CaptureAnnotationItem]) {
        items = nextItems
    }

    public mutating func commitUndoCheckpoint(from snapshotItems: [CaptureAnnotationItem]) {
        guard snapshotItems != items else { return }
        pushUndoSnapshot(
            CaptureDocumentSnapshot(
                items: snapshotItems,
                compositeImages: compositeImages,
                transform: transform,
                galleryFrame: galleryFrame
            )
        )
    }

    // MARK: - Non-Destructive Multi-Image Composition (`CAP-P3-01`)

    public mutating func appendCompositeImage(_ layer: CaptureCompositeImageLayer) {
        pushUndoSnapshot(currentSnapshot)
        compositeImages.append(layer)
    }

    @discardableResult
    public mutating func setCompositeImageLive(_ updated: CaptureCompositeImageLayer) -> Bool {
        guard let idx = compositeImages.firstIndex(where: { $0.id == updated.id }) else { return false }
        compositeImages[idx] = updated
        return true
    }

    public mutating func commitCompositeImageUndoCheckpoint(from snapshotLayers: [CaptureCompositeImageLayer]) {
        guard snapshotLayers != compositeImages else { return }
        pushUndoSnapshot(
            CaptureDocumentSnapshot(
                items: items,
                compositeImages: snapshotLayers,
                transform: transform,
                galleryFrame: galleryFrame
            )
        )
    }

    @discardableResult
    public mutating func removeCompositeImage(id: UUID) -> Bool {
        guard let idx = compositeImages.firstIndex(where: { $0.id == id }) else { return false }
        pushUndoSnapshot(currentSnapshot)
        compositeImages.remove(at: idx)
        return true
    }

    public func hitTestCompositeImage(at normalizedPoint: CGPoint, tolerance: CGFloat = 0.014) -> UUID? {
        for layer in compositeImages.reversed() {
            if layer.hitTest(normalizedPoint: normalizedPoint, tolerance: tolerance) {
                return layer.id
            }
        }
        return nil
    }

    public func compositeImage(for id: UUID) -> CaptureCompositeImageLayer? {
        compositeImages.first { $0.id == id }
    }

    @discardableResult
    public mutating func removeItem(id: UUID) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return false }
        pushUndoSnapshot(currentSnapshot)
        items.remove(at: idx)
        return true
    }

    // MARK: - Non-Destructive Canvas Transforms (`CAP-P1-05`)

    public mutating func setCropRect(_ rect: CGRect?) {
        let next = rect.map(CaptureCanvasTransform.sanitizedCropRect)
        guard transform.cropRectNormalized != next else { return }
        pushUndoSnapshot(currentSnapshot)
        transform.cropRectNormalized = next
    }

    /// Applies an interactive normalized crop (`rectInCurrentCanvas`, in `0...1` coordinates of the currently displayed canvas):
    /// - Composes non-destructively onto any existing crop, fold cuts, rotation, and flip transforms.
    /// - Synchronizes all existing vector annotations (`items`) and composite layers (`compositeImages`) into the new cropped `[0, 1]` space.
    /// - Pushes a single atomic undo snapshot so Undo/Redo restores both bitmap transform and annotation coordinates together (`CAP-P1-05`).
    @discardableResult
    public mutating func applyCrop(_ rectInCurrentCanvas: CGRect) -> Bool {
        let sanitized = CaptureCropGeometry.sanitized(rectInCurrentCanvas)
        guard !CaptureCropGeometry.isFullImage(sanitized) else { return false }

        pushUndoSnapshot(currentSnapshot)

        // 1. Map the crop rect from current oriented canvas space back to pre-orientation normalized space.
        var preOrientCrop = CaptureCropGeometry.inverseOrientRect(
            sanitized,
            quarterTurns: transform.quarterTurns,
            flipHorizontal: transform.flipHorizontal,
            flipVertical: transform.flipVertical
        )

        // 2. Map through any active fold cuts (updating/pruning fold cuts relative to the cropped bounds).
        if !transform.foldCuts.isEmpty {
            let xMapped = CaptureCropGeometry.mapIntervalThroughFoldCuts(
                minVal: preOrientCrop.minX,
                maxVal: preOrientCrop.maxX,
                cuts: transform.foldCuts,
                axis: .vertical
            )
            let yMapped = CaptureCropGeometry.mapIntervalThroughFoldCuts(
                minVal: preOrientCrop.minY,
                maxVal: preOrientCrop.maxY,
                cuts: xMapped.remainingCuts,
                axis: .horizontal
            )
            preOrientCrop = CaptureCropGeometry.sanitized(
                CGRect(
                    x: xMapped.minOrig,
                    y: yMapped.minOrig,
                    width: xMapped.maxOrig - xMapped.minOrig,
                    height: yMapped.maxOrig - yMapped.minOrig
                )
            )
            transform.foldCuts = yMapped.remainingCuts
        }

        // 3. Compose onto existing crop rect non-destructively (supports nested / sequential cropping).
        transform.cropRectNormalized = CaptureCropGeometry.composeCropRect(
            preOrientCrop,
            onto: transform.cropRectNormalized
        )

        // 4. Synchronize all existing annotations & composite image layers into the new cropped canvas space.
        items = items.compactMap { CaptureCropGeometry.remapItem($0, intoCrop: sanitized) }
        compositeImages = compositeImages.compactMap { CaptureCropGeometry.remapCompositeLayer($0, intoCrop: sanitized) }
        return true
    }

    public mutating func rotateClockwise90() {
        pushUndoSnapshot(currentSnapshot)
        transform.quarterTurns = (transform.quarterTurns + 1) % 4
    }

    public mutating func toggleFlipHorizontal() {
        pushUndoSnapshot(currentSnapshot)
        transform.flipHorizontal.toggle()
    }

    public mutating func toggleFlipVertical() {
        pushUndoSnapshot(currentSnapshot)
        transform.flipVertical.toggle()
    }

    public mutating func appendFoldCut(_ cut: CaptureFoldCut) {
        pushUndoSnapshot(currentSnapshot)
        transform.foldCuts.append(cut)
    }

    public mutating func resetTransforms() {
        guard !transform.isIdentity else { return }
        pushUndoSnapshot(currentSnapshot)
        transform = CaptureCanvasTransform()
    }

    /// Updates or disables the non-destructive Song-Porcelain Gallery Frame (`CAP-P2-02`).
    public mutating func setGalleryFrame(_ config: CaptureGalleryFrameConfig?) {
        let normalized: CaptureGalleryFrameConfig? = (config?.isEnabled == true) ? config : nil
        guard galleryFrame != normalized else { return }
        pushUndoSnapshot(currentSnapshot)
        galleryFrame = normalized
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(currentSnapshot)
        items = previous.items
        compositeImages = previous.compositeImages
        transform = previous.transform
        galleryFrame = previous.galleryFrame
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(currentSnapshot)
        items = next.items
        compositeImages = next.compositeImages
        transform = next.transform
        galleryFrame = next.galleryFrame
        return true
    }

    public mutating func clearAll() {
        guard !isEmpty else { return }
        pushUndoSnapshot(currentSnapshot)
        items.removeAll()
        compositeImages.removeAll()
        transform = CaptureCanvasTransform()
        galleryFrame = nil
    }

    public func hitTest(at normalizedPoint: CGPoint, tolerance: CGFloat = 0.026) -> UUID? {
        for item in items.reversed() {
            if item.hitTest(normalizedPoint: normalizedPoint, tolerance: tolerance) {
                return item.id
            }
        }
        return nil
    }

    public func item(for id: UUID) -> CaptureAnnotationItem? {
        items.first { $0.id == id }
    }

    public func encodedJSON() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decodeJSON(_ raw: String) -> CaptureAnnotationDocument? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(CaptureAnnotationDocument.self, from: data)
    }

    private var currentSnapshot: CaptureDocumentSnapshot {
        CaptureDocumentSnapshot(
            items: items,
            compositeImages: compositeImages,
            transform: transform,
            galleryFrame: galleryFrame
        )
    }

    private mutating func pushUndoSnapshot(_ snapshot: CaptureDocumentSnapshot) {
        undoStack.append(snapshot)
        if undoStack.count > 100 {
            undoStack.removeFirst(undoStack.count - 100)
        }
        redoStack.removeAll()
    }

    // MARK: - Deterministic Rendering Pipeline (`CAP-P0-03`, `CAP-P1-04`, `CAP-P1-05`, `CAP-P3-01`)

    private static let sharedCIContext = CIContext(options: [.useSoftwareRenderer: false])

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
        let transformed = transformedBaseImage(from: baseImage)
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

    public static func applyTransform(_ transform: CaptureCanvasTransform, to image: CGImage) -> CGImage? {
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
            }
        }

        // 2. Fold cuts (remove middle strip & stitch outer slices seamlessly with chosen seam)
        for cut in transform.foldCuts {
            if let stitched = applyFoldCut(cut, to: current) {
                current = stitched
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
            }
        }

        return current
    }

    private static func applyFoldCut(_ cut: CaptureFoldCut, to image: CGImage) -> CGImage? {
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

    private static func drawFoldSeam(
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

    private static func applyOrientation(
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

    private static func render(items: [CaptureAnnotationItem], onto baseImage: CGImage) -> CGImage? {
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
    private static func applyBrushedEffect(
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

    private static func applyGaussianBlur(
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

    private static func drawMagnifier(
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

    private static func drawVectorItem(
        _ item: CaptureAnnotationItem,
        into ctx: CGContext,
        wF: CGFloat,
        hF: CGFloat,
        scale: CGFloat
    ) {
        ctx.saveGState()
        let strokeColor = cgColor(hex: item.strokeHex, alpha: item.opacity)
        let lineWidth = 3.0 * scale * item.lineWidthScale
        ctx.setStrokeColor(strokeColor)
        ctx.setFillColor(strokeColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let p1 = CGPoint(x: item.startNormalized.x * wF, y: (1.0 - item.startNormalized.y) * hF)
        let p2 = CGPoint(x: item.endNormalized.x * wF, y: (1.0 - item.endNormalized.y) * hF)

        if abs(item.rotationDegrees) > 0.1, item.tool == .rectangle || item.tool == .ellipse || item.tool == .text {
            let norm = item.normalizedBoundingRect
            let cx = norm.midX * wF
            let cy = (1.0 - norm.midY) * hF
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: -CGFloat(item.rotationDegrees) * .pi / 180.0)
            ctx.translateBy(x: -cx, y: -cy)
        }

        switch item.tool {
        case .rectangle:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            let corner = min(rect.width, rect.height) * 0.25 * item.cornerRadiusScale
            if item.isHandDrawn {
                let path = handDrawnRectPath(rect, seed: item.id.hashValue, wobble: 1.8 * scale)
                if item.fillStyle == .filled {
                    ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: item.opacity * 0.24))
                    ctx.addPath(path); ctx.fillPath()
                }
                ctx.addPath(path); ctx.strokePath()
            } else {
                let path = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
                if item.fillStyle == .filled {
                    ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: item.opacity * 0.24))
                    ctx.addPath(path); ctx.fillPath()
                }
                ctx.addPath(path); ctx.strokePath()
            }

        case .ellipse:
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            if item.fillStyle == .filled {
                ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: item.opacity * 0.24))
                ctx.fillEllipse(in: rect)
            }
            ctx.strokeEllipse(in: rect)

        case .line:
            ctx.beginPath()
            ctx.move(to: p1)
            ctx.addLine(to: p2)
            ctx.strokePath()

        case .arrow:
            let headLength = 14.0 * scale * item.lineWidthScale
            let wingAngle: CGFloat = .pi / 6.5
            let ctrlCG: CGPoint? = item.arrowStyle == .curved
                ? CGPoint(x: item.resolvedCurveControlPoint.x * wF, y: (1.0 - item.resolvedCurveControlPoint.y) * hF)
                : nil

            let endTangentOrigin = ctrlCG ?? p1
            // Shorten shaft slightly inside filled triangle head so round cap never blunts the arrow tip.
            let shaftEnd: CGPoint = {
                guard item.arrowStyle == .filled else { return p2 }
                let dx = p2.x - endTangentOrigin.x
                let dy = p2.y - endTangentOrigin.y
                let dist = hypot(dx, dy)
                guard dist > headLength * 0.7 else { return p2 }
                let trim = headLength * 0.62
                return CGPoint(x: p2.x - (dx / dist) * trim, y: p2.y - (dy / dist) * trim)
            }()

            ctx.beginPath()
            ctx.move(to: p1)
            if let ctrlCG {
                ctx.addQuadCurve(to: shaftEnd, control: ctrlCG)
            } else {
                ctx.addLine(to: shaftEnd)
            }
            ctx.strokePath()

            drawArrowHead(
                at: p2,
                from: endTangentOrigin,
                length: headLength,
                wingAngle: wingAngle,
                filled: item.arrowStyle == .filled,
                in: ctx
            )
            if item.arrowStyle == .doubleHeaded {
                drawArrowHead(
                    at: p1,
                    from: p2,
                    length: headLength,
                    wingAngle: wingAngle,
                    filled: false,
                    in: ctx
                )
            }

        case .brush, .highlighter:
            let rawPts = item.points.isEmpty ? [item.startNormalized, item.endNormalized] : item.points
            let cgPts = rawPts.map { CGPoint(x: $0.x * wF, y: (1.0 - $0.y) * hF) }
            guard !cgPts.isEmpty else { break }
            let effectiveWidth = item.tool == .highlighter ? (16.0 * scale * item.lineWidthScale) : lineWidth
            if item.tool == .highlighter {
                // Translucent luminous ink remains vivid over both light papers AND dark-mode IDEs.
                ctx.setStrokeColor(cgColor(hex: item.strokeHex, alpha: min(0.42, item.opacity * 0.38)))
                ctx.setFillColor(cgColor(hex: item.strokeHex, alpha: min(0.42, item.opacity * 0.38)))
                ctx.setLineWidth(effectiveWidth)
                ctx.setLineCap(.round)
            }
            if cgPts.count == 1 {
                let r = effectiveWidth * 0.5
                ctx.fillEllipse(in: CGRect(x: cgPts[0].x - r, y: cgPts[0].y - r, width: effectiveWidth, height: effectiveWidth))
                break
            }
            ctx.beginPath()
            ctx.move(to: cgPts[0])
            if cgPts.count == 2 {
                ctx.addLine(to: cgPts[1])
            } else {
                for i in 1..<(cgPts.count - 1) {
                    let mid = CGPoint(x: (cgPts[i].x + cgPts[i + 1].x) * 0.5, y: (cgPts[i].y + cgPts[i + 1].y) * 0.5)
                    ctx.addQuadCurve(to: mid, control: cgPts[i])
                }
                ctx.addLine(to: cgPts[cgPts.count - 1])
            }
            ctx.strokePath()

        case .stepCounter:
            let radius = max(13.0, 15.0 * scale * item.lineWidthScale)
            let dist = hypot(p2.x - p1.x, p2.y - p1.y)
            if dist > radius * 1.15 {
                // Speech-bubble directional pointer tail from badge center to target p2
                let angle = atan2(p2.y - p1.y, p2.x - p1.x)
                let perp = angle + .pi * 0.5
                let baseSpread = radius * 0.52
                let b1 = CGPoint(x: p1.x + cos(perp) * baseSpread, y: p1.y + sin(perp) * baseSpread)
                let b2 = CGPoint(x: p1.x - cos(perp) * baseSpread, y: p1.y - sin(perp) * baseSpread)
                ctx.beginPath()
                ctx.move(to: b1)
                ctx.addLine(to: p2)
                ctx.addLine(to: b2)
                ctx.closePath()
                ctx.setFillColor(strokeColor)
                ctx.fillPath()
            }

            let circleRect = CGRect(x: p1.x - radius, y: p1.y - radius, width: radius * 2, height: radius * 2)
            ctx.setShadow(offset: CGSize(width: 0, height: -1.5 * scale), blur: 4 * scale, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
            ctx.setFillColor(strokeColor)
            ctx.fillEllipse(in: circleRect)
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92))
            ctx.setLineWidth(1.8 * scale)
            ctx.strokeEllipse(in: circleRect)

            let numStr = "\(item.stepNumber)"
            let fontSize = radius * (numStr.count >= 2 ? 0.92 : 1.12)
            let font = CTFontCreateWithName("SFProRounded-Bold" as CFString, fontSize, nil)
            let textColor: CGColor = item.strokeHex == 0xFFFFFF
                ? CGColor(srgbRed: 0.08, green: 0.16, blue: 0.14, alpha: 1.0)
                : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1.0)
            let attr = NSAttributedString(
                string: numStr,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor
                ]
            )
            let line = CTLineCreateWithAttributedString(attr)
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            ctx.textPosition = CGPoint(
                x: p1.x - bounds.width * 0.5 - bounds.origin.x,
                y: p1.y - bounds.height * 0.5 - bounds.origin.y
            )
            CTLineDraw(line, ctx)

        case .text:
            let label = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty else { break }
            let fontSize = max(14.0, 18.0 * scale * item.lineWidthScale)
            let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, fontSize, nil)
            let ascent = CTFontGetAscent(font)
            let descent = CTFontGetDescent(font)
            let lineHeight = ascent + descent + 4.0 * scale
            let lines = label.components(separatedBy: .newlines)
            let attrs: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): strokeColor
            ]
            let ctLines = lines.map { CTLineCreateWithAttributedString(NSAttributedString(string: $0.isEmpty ? " " : $0, attributes: attrs)) }
            let maxW = ctLines.map { CTLineGetBoundsWithOptions($0, .useOpticalBounds).width }.max() ?? 0
            let totalH = CGFloat(ctLines.count) * lineHeight

            let padX = item.fillStyle == .filled ? 8.0 * scale : 0.0
            let padY = item.fillStyle == .filled ? 4.0 * scale : 0.0
            if item.fillStyle == .filled {
                let bgRect = CGRect(
                    x: p1.x,
                    y: p1.y - totalH - padY * 2,
                    width: maxW + padX * 2,
                    height: totalH + padY * 2
                )
                let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 6 * scale, cornerHeight: 6 * scale, transform: nil)
                ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.11, blue: 0.09, alpha: 0.80))
                ctx.addPath(bgPath)
                ctx.fillPath()
            } else {
                // Crisp subtle shadow ensures text legibility over both light & dark screenshots without a pill backdrop.
                ctx.setShadow(
                    offset: CGSize(width: 0, height: -1.0 * scale),
                    blur: 3.0 * scale,
                    color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45)
                )
            }
            for (idx, ctLine) in ctLines.enumerated() {
                let baselineY = p1.y - padY - ascent - CGFloat(idx) * lineHeight
                ctx.textPosition = CGPoint(x: p1.x + padX, y: baselineY)
                CTLineDraw(ctLine, ctx)
            }

        case .mosaic, .blur, .solidRedact, .seamlessErase, .spotlight, .magnifier:
            break
        }
        ctx.restoreGState()
    }

    private static func drawArrowHead(
        at tip: CGPoint,
        from origin: CGPoint,
        length: CGFloat,
        wingAngle: CGFloat,
        filled: Bool,
        in ctx: CGContext
    ) {
        let angle = atan2(tip.y - origin.y, tip.x - origin.x)
        let wing1 = CGPoint(x: tip.x - length * cos(angle - wingAngle), y: tip.y - length * sin(angle - wingAngle))
        let wing2 = CGPoint(x: tip.x - length * cos(angle + wingAngle), y: tip.y - length * sin(angle + wingAngle))
        if filled {
            ctx.beginPath()
            ctx.move(to: tip)
            ctx.addLine(to: wing1)
            ctx.addLine(to: wing2)
            ctx.closePath()
            ctx.fillPath()
        } else {
            ctx.beginPath()
            ctx.move(to: tip)
            ctx.addLine(to: wing1)
            ctx.move(to: tip)
            ctx.addLine(to: wing2)
            ctx.strokePath()
        }
    }

    private static func handDrawnRectPath(_ rect: CGRect, seed: Int, wobble: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
        var state = UInt64(bitPattern: Int64(seed)) ^ 0x9E37_79B9_7F4A_7C15
        func jitter() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let frac = CGFloat((state >> 33) & 0xFFFF) / 65535.0
            return (frac * 2.0 - 1.0) * wobble
        }
        path.move(to: CGPoint(x: corners[0].x + jitter(), y: corners[0].y + jitter()))
        for i in 0..<4 {
            let a = corners[i]
            let b = corners[(i + 1) % 4]
            let mid = CGPoint(x: (a.x + b.x) * 0.5 + jitter(), y: (a.y + b.y) * 0.5 + jitter())
            let end = CGPoint(x: b.x + jitter(), y: b.y + jitter())
            path.addQuadCurve(to: end, control: mid)
        }
        path.closeSubpath()
        return path
    }

    /// Perimeter-sampled bilinear background infill erase lifting text/secrets cleanly into surrounding surface (`CAP-P2-01`).
    private static func applySeamlessErase(
        rectNormalized: CGRect,
        buffer: UnsafeMutablePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        let minX = max(0, min(width - 1, Int((rectNormalized.minX * CGFloat(width)).rounded(.down))))
        let maxX = max(minX + 1, min(width, Int((rectNormalized.maxX * CGFloat(width)).rounded(.up))))
        let minY = max(0, min(height - 1, Int((rectNormalized.minY * CGFloat(height)).rounded(.down))))
        let maxY = max(minY + 1, min(height, Int((rectNormalized.maxY * CGFloat(height)).rounded(.up))))

        let topRow = max(0, minY - 2)
        let bottomRow = min(height - 1, maxY + 1)
        let leftCol = max(0, minX - 2)
        let rightCol = min(width - 1, maxX + 1)
        let spanX = max(1, maxX - minX)
        let spanY = max(1, maxY - minY)

        for py in minY..<maxY {
            let fy = Double(py - minY) / Double(spanY)
            let rowOff = py * bytesPerRow
            let leftIdx = py * bytesPerRow + leftCol * 4
            let rightIdx = py * bytesPerRow + rightCol * 4
            for px in minX..<maxX {
                let fx = Double(px - minX) / Double(spanX)
                let topIdx = topRow * bytesPerRow + px * 4
                let botIdx = bottomRow * bytesPerRow + px * 4
                let dst = rowOff + px * 4
                for c in 0..<3 {
                    let vInterp = Double(buffer[topIdx + c]) * (1.0 - fy) + Double(buffer[botIdx + c]) * fy
                    let hInterp = Double(buffer[leftIdx + c]) * (1.0 - fx) + Double(buffer[rightIdx + c]) * fx
                    // Weight vertical background sampling slightly higher (ideal for erasing horizontal text lines).
                    let val = vInterp * 0.65 + hInterp * 0.35
                    buffer[dst + c] = UInt8(max(0, min(255, Int(val.rounded()))))
                }
                buffer[dst + 3] = 255
            }
        }
    }

    @inline(__always)
    private static func median3(_ a: Int, _ b: Int, _ c: Int) -> Double {
        if a <= b {
            if b <= c { return Double(b) }
            return Double(a <= c ? c : a)
        } else {
            if a <= c { return Double(a) }
            return Double(b <= c ? c : b)
        }
    }

    /// Renders a tight ROI live preview patch for brushed Seamless Erase so dragging feels like a true WYSIWYG 120fps eraser
    /// without re-allocating the entire full-resolution canvas (`CAP-P2-01`).
    public static func renderLiveBrushedSeamlessErasePatch(
        from backdrop: CGImage,
        points: [CGPoint],
        lineWidthScale: CGFloat
    ) -> (image: CGImage, normalizedRect: CGRect)? {
        let width = backdrop.width
        let height = backdrop.height
        guard !points.isEmpty, width >= 2, height >= 2 else { return nil }
        let wF = CGFloat(width)
        let hF = CGFloat(height)
        let diameterPx = redactionBrushDiameter(lineWidthScale: lineWidthScale, canvasMinDimension: min(wF, hF))
        let radius = max(4.0, diameterPx * 0.5)
        let ringMargin = max(6, min(28, Int((radius * 0.45).rounded(.up))))
        let pad = Int(ceil(radius)) + ringMargin

        var minPxX = points[0].x * wF
        var maxPxX = minPxX
        var minPxY = points[0].y * hF
        var maxPxY = minPxY
        for p in points {
            let px = p.x * wF
            let py = p.y * hF
            minPxX = min(minPxX, px); maxPxX = max(maxPxX, px)
            minPxY = min(minPxY, py); maxPxY = max(maxPxY, py)
        }

        let roiMinX = max(0, Int(floor(minPxX)) - pad)
        let roiMaxX = min(width, Int(ceil(maxPxX)) + pad)
        let roiMinY = max(0, Int(floor(minPxY)) - pad)
        let roiMaxY = min(height, Int(ceil(maxPxY)) + pad)
        let roiW = roiMaxX - roiMinX
        let roiH = roiMaxY - roiMinY
        guard roiW >= 2, roiH >= 2 else { return nil }

        let cropRect = CGRect(x: roiMinX, y: roiMinY, width: roiW, height: roiH)
        guard let cropped = backdrop.cropping(to: cropRect) else { return nil }

        // Keep live drag latency sub-2ms even if the user scrubs over a giant area by bounding live patch pixel count.
        let maxLivePixels = 240_000.0
        let area = Double(roiW * roiH)
        let previewScale: CGFloat = area > maxLivePixels ? CGFloat(sqrt(maxLivePixels / area)) : 1.0
        let patchW = max(2, Int((CGFloat(roiW) * previewScale).rounded()))
        let patchH = max(2, Int((CGFloat(roiH) * previewScale).rounded()))
        let bytesPerRow = patchW * 4
        var buffer = [UInt8](repeating: 0, count: patchH * bytesPerRow)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

        let localPoints = points.map { pt in
            CGPoint(
                x: min(1.0, max(0.0, (pt.x * wF - CGFloat(roiMinX)) / CGFloat(roiW))),
                y: min(1.0, max(0.0, (pt.y * hF - CGFloat(roiMinY)) / CGFloat(roiH)))
            )
        }
        let patchDiameter = max(4.0, diameterPx * (CGFloat(patchW) / CGFloat(roiW)))

        guard let renderedPatch = buffer.withUnsafeMutableBytes({ rawPtr -> CGImage? in
            guard let base = rawPtr.baseAddress,
                  let ctx = CGContext(
                      data: base,
                      width: patchW,
                      height: patchH,
                      bitsPerComponent: 8,
                      bytesPerRow: bytesPerRow,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            ctx.interpolationQuality = .medium
            ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: patchW, height: patchH))
            applyBrushedSeamlessErase(
                points: localPoints,
                brushDiameter: patchDiameter,
                buffer: base.assumingMemoryBound(to: UInt8.self),
                width: patchW,
                height: patchH,
                bytesPerRow: bytesPerRow
            )
            return ctx.makeImage()
        }) else {
            return nil
        }

        let normRect = CGRect(
            x: CGFloat(roiMinX) / wF,
            y: CGFloat(roiMinY) / hF,
            width: CGFloat(roiW) / wF,
            height: CGFloat(roiH) / hF
        )
        return (renderedPatch, normRect)
    }

    /// Freehand circular rubber-eraser seamless infill: rasterizes the exact smooth stroke mask inside a tight ROI,
    /// performs 4-direction inverse-square-distance boundary-ring sampling with 3-px tangent median filtering to reject stray edge noise,
    /// smooths masked pixels via 3-pass neighborhood diffusion, and feathers anti-aliased edges cleanly (`CAP-P2-01`).
    private static func applyBrushedSeamlessErase(
        points: [CGPoint],
        brushDiameter: CGFloat,
        buffer: UnsafeMutablePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        guard !points.isEmpty, width >= 2, height >= 2 else { return }
        let wF = CGFloat(width)
        let hF = CGFloat(height)
        let radius = max(4.0, brushDiameter * 0.5)
        let ringMargin = max(6, min(28, Int((radius * 0.45).rounded(.up))))
        let pad = Int(ceil(radius)) + ringMargin

        var minPxX = points[0].x * wF
        var maxPxX = minPxX
        var minPxY = points[0].y * hF
        var maxPxY = minPxY
        for p in points {
            let px = p.x * wF
            let py = p.y * hF
            minPxX = min(minPxX, px); maxPxX = max(maxPxX, px)
            minPxY = min(minPxY, py); maxPxY = max(maxPxY, py)
        }

        let roiMinX = max(0, Int(floor(minPxX)) - pad)
        let roiMaxX = min(width, Int(ceil(maxPxX)) + pad)
        let roiMinY = max(0, Int(floor(minPxY)) - pad)
        let roiMaxY = min(height, Int(ceil(maxPxY)) + pad)
        let roiW = roiMaxX - roiMinX
        let roiH = roiMaxY - roiMinY
        guard roiW >= 2, roiH >= 2 else { return }

        // 1. Rasterize anti-aliased circular brush stroke mask in ROI-local coordinates (row 0 = top of ROI).
        let pixelCount = roiW * roiH
        var mask = [UInt8](repeating: 0, count: pixelCount)
        let maskDrawn: Bool = mask.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let maskCtx = CGContext(
                      data: base,
                      width: roiW,
                      height: roiH,
                      bitsPerComponent: 8,
                      bytesPerRow: roiW,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            maskCtx.setAllowsAntialiasing(true)
            maskCtx.setShouldAntialias(true)
            maskCtx.setFillColor(gray: 1.0, alpha: 1.0)
            maskCtx.setStrokeColor(gray: 1.0, alpha: 1.0)

            let cgPts = points.map { pt in
                CGPoint(
                    x: pt.x * wF - CGFloat(roiMinX),
                    y: CGFloat(roiH) - (pt.y * hF - CGFloat(roiMinY))
                )
            }
            if cgPts.count == 1 {
                let r = brushDiameter * 0.5
                maskCtx.fillEllipse(in: CGRect(x: cgPts[0].x - r, y: cgPts[0].y - r, width: brushDiameter, height: brushDiameter))
            } else {
                maskCtx.setLineWidth(brushDiameter)
                maskCtx.setLineCap(.round)
                maskCtx.setLineJoin(.round)
                maskCtx.beginPath()
                maskCtx.move(to: cgPts[0])
                if cgPts.count == 2 {
                    maskCtx.addLine(to: cgPts[1])
                } else {
                    for i in 1..<(cgPts.count - 1) {
                        let mid = CGPoint(x: (cgPts[i].x + cgPts[i + 1].x) * 0.5, y: (cgPts[i].y + cgPts[i + 1].y) * 0.5)
                        maskCtx.addQuadCurve(to: mid, control: cgPts[i])
                    }
                    maskCtx.addLine(to: cgPts[cgPts.count - 1])
                }
                maskCtx.strokePath()
            }
            return true
        }
        guard maskDrawn else { return }

        let maskThreshold: UInt8 = 24
        var sumR = [Double](repeating: 0, count: pixelCount)
        var sumG = [Double](repeating: 0, count: pixelCount)
        var sumB = [Double](repeating: 0, count: pixelCount)
        var sumW = [Double](repeating: 0, count: pixelCount)

        @inline(__always)
        func sampleRGBClean(lx: Int, ly: Int, tangentHorizontal: Bool) -> (Double, Double, Double) {
            let py = roiMinY + ly
            let px = roiMinX + lx
            let centerOff = py * bytesPerRow + px * 4
            let cr = Int(buffer[centerOff])
            let cg = Int(buffer[centerOff + 1])
            let cb = Int(buffer[centerOff + 2])

            let aX = tangentHorizontal ? max(0, lx - 1) : lx
            let aY = tangentHorizontal ? ly : max(0, ly - 1)
            let bX = tangentHorizontal ? min(roiW - 1, lx + 1) : lx
            let bY = tangentHorizontal ? ly : min(roiH - 1, ly + 1)

            let aClean = mask[aY * roiW + aX] < maskThreshold
            let bClean = mask[bY * roiW + bX] < maskThreshold
            let aOff = (roiMinY + aY) * bytesPerRow + (roiMinX + aX) * 4
            let bOff = (roiMinY + bY) * bytesPerRow + (roiMinX + bX) * 4

            let r1 = aClean ? Int(buffer[aOff]) : cr
            let g1 = aClean ? Int(buffer[aOff + 1]) : cg
            let b1 = aClean ? Int(buffer[aOff + 2]) : cb
            let r2 = bClean ? Int(buffer[bOff]) : cr
            let g2 = bClean ? Int(buffer[bOff + 1]) : cg
            let b2 = bClean ? Int(buffer[bOff + 2]) : cb
            return (median3(r1, cr, r2), median3(g1, cg, g2), median3(b1, cb, b2))
        }

        // 2. Four linear sweeps (L->R, R->L, T->B, B->T) accumulate nearest clean exterior boundary samples.
        for ly in 0..<roiH {
            let rowStart = ly * roiW
            var lastCleanX = -1
            for lx in 0..<roiW {
                let idx = rowStart + lx
                if mask[idx] < maskThreshold {
                    lastCleanX = lx
                } else if lastCleanX >= 0 {
                    let sx = (lastCleanX >= 2 && mask[rowStart + lastCleanX - 2] < maskThreshold)
                        ? (lastCleanX - 2)
                        : ((lastCleanX >= 1 && mask[rowStart + lastCleanX - 1] < maskThreshold) ? (lastCleanX - 1) : lastCleanX)
                    let dist = Double(lx - lastCleanX)
                    let w = 1.0 / (dist * dist + 1.0)
                    let (r, g, b) = sampleRGBClean(lx: sx, ly: ly, tangentHorizontal: false)
                    sumR[idx] += r * w
                    sumG[idx] += g * w
                    sumB[idx] += b * w
                    sumW[idx] += w
                }
            }

            var nextCleanX = -1
            for lx in stride(from: roiW - 1, through: 0, by: -1) {
                let idx = rowStart + lx
                if mask[idx] < maskThreshold {
                    nextCleanX = lx
                } else if nextCleanX >= 0 {
                    let sx = (nextCleanX + 2 < roiW && mask[rowStart + nextCleanX + 2] < maskThreshold)
                        ? (nextCleanX + 2)
                        : ((nextCleanX + 1 < roiW && mask[rowStart + nextCleanX + 1] < maskThreshold) ? (nextCleanX + 1) : nextCleanX)
                    let dist = Double(nextCleanX - lx)
                    let w = 1.0 / (dist * dist + 1.0)
                    let (r, g, b) = sampleRGBClean(lx: sx, ly: ly, tangentHorizontal: false)
                    sumR[idx] += r * w
                    sumG[idx] += g * w
                    sumB[idx] += b * w
                    sumW[idx] += w
                }
            }
        }

        for lx in 0..<roiW {
            var lastCleanY = -1
            for ly in 0..<roiH {
                let idx = ly * roiW + lx
                if mask[idx] < maskThreshold {
                    lastCleanY = ly
                } else if lastCleanY >= 0 {
                    let sy = (lastCleanY >= 2 && mask[(lastCleanY - 2) * roiW + lx] < maskThreshold)
                        ? (lastCleanY - 2)
                        : ((lastCleanY >= 1 && mask[(lastCleanY - 1) * roiW + lx] < maskThreshold) ? (lastCleanY - 1) : lastCleanY)
                    let dist = Double(ly - lastCleanY)
                    let w = 1.25 / (dist * dist + 1.0)
                    let (r, g, b) = sampleRGBClean(lx: lx, ly: sy, tangentHorizontal: true)
                    sumR[idx] += r * w
                    sumG[idx] += g * w
                    sumB[idx] += b * w
                    sumW[idx] += w
                }
            }

            var nextCleanY = -1
            for ly in stride(from: roiH - 1, through: 0, by: -1) {
                let idx = ly * roiW + lx
                if mask[idx] < maskThreshold {
                    nextCleanY = ly
                } else if nextCleanY >= 0 {
                    let sy = (nextCleanY + 2 < roiH && mask[(nextCleanY + 2) * roiW + lx] < maskThreshold)
                        ? (nextCleanY + 2)
                        : ((nextCleanY + 1 < roiH && mask[(nextCleanY + 1) * roiW + lx] < maskThreshold) ? (nextCleanY + 1) : nextCleanY)
                    let dist = Double(nextCleanY - ly)
                    let w = 1.25 / (dist * dist + 1.0)
                    let (r, g, b) = sampleRGBClean(lx: lx, ly: sy, tangentHorizontal: true)
                    sumR[idx] += r * w
                    sumG[idx] += g * w
                    sumB[idx] += b * w
                    sumW[idx] += w
                }
            }
        }

        // Fallback average color of clean exterior pixels inside ROI (handles edge-to-edge swipes).
        var cleanR = 0.0, cleanG = 0.0, cleanB = 0.0, cleanCount = 0.0
        var workR = [Double](repeating: 0, count: pixelCount)
        var workG = [Double](repeating: 0, count: pixelCount)
        var workB = [Double](repeating: 0, count: pixelCount)

        for ly in 0..<roiH {
            let rowOff = (roiMinY + ly) * bytesPerRow
            let mRow = ly * roiW
            for lx in 0..<roiW {
                let idx = mRow + lx
                let off = rowOff + (roiMinX + lx) * 4
                let r = Double(buffer[off])
                let g = Double(buffer[off + 1])
                let b = Double(buffer[off + 2])
                if mask[idx] < maskThreshold {
                    workR[idx] = r
                    workG[idx] = g
                    workB[idx] = b
                    cleanR += r
                    cleanG += g
                    cleanB += b
                    cleanCount += 1.0
                }
            }
        }

        let fbR = cleanCount > 0 ? cleanR / cleanCount : 240.0
        let fbG = cleanCount > 0 ? cleanG / cleanCount : 240.0
        let fbB = cleanCount > 0 ? cleanB / cleanCount : 240.0

        var maskedIndices: [Int] = []
        maskedIndices.reserveCapacity(pixelCount / 3)
        for idx in 0..<pixelCount where mask[idx] >= maskThreshold {
            maskedIndices.append(idx)
            let w = sumW[idx]
            if w > 0 {
                workR[idx] = sumR[idx] / w
                workG[idx] = sumG[idx] / w
                workB[idx] = sumB[idx] / w
            } else {
                workR[idx] = fbR
                workG[idx] = fbG
                workB[idx] = fbB
            }
        }
        guard !maskedIndices.isEmpty else { return }

        // 3. Three fast 3x3 harmonic diffusion passes strictly over masked pixels to erase directional cross seams.
        var nextR = workR
        var nextG = workG
        var nextB = workB
        for _ in 0..<3 {
            for idx in maskedIndices {
                let ly = idx / roiW
                let lx = idx - ly * roiW
                let yUp = max(0, ly - 1) * roiW
                let yMid = ly * roiW
                let yDn = min(roiH - 1, ly + 1) * roiW
                let xLt = max(0, lx - 1)
                let xRt = min(roiW - 1, lx + 1)

                let iTL = yUp + xLt, iTC = yUp + lx, iTR = yUp + xRt
                let iML = yMid + xLt, iMC = idx,      iMR = yMid + xRt
                let iBL = yDn + xLt, iBC = yDn + lx, iBR = yDn + xRt

                nextR[idx] = (workR[iMC] * 2.0 + (workR[iTC] + workR[iBC] + workR[iML] + workR[iMR]) * 1.5 + workR[iTL] + workR[iTR] + workR[iBL] + workR[iBR]) / 12.0
                nextG[idx] = (workG[iMC] * 2.0 + (workG[iTC] + workG[iBC] + workG[iML] + workG[iMR]) * 1.5 + workG[iTL] + workG[iTR] + workG[iBL] + workG[iBR]) / 12.0
                nextB[idx] = (workB[iMC] * 2.0 + (workB[iTC] + workB[iBC] + workB[iML] + workB[iMR]) * 1.5 + workB[iTL] + workB[iTR] + workB[iBL] + workB[iBR]) / 12.0
            }
            for idx in maskedIndices {
                workR[idx] = nextR[idx]
                workG[idx] = nextG[idx]
                workB[idx] = nextB[idx]
            }
        }

        // 4. Feather anti-aliased stroke edges cleanly back into RGBA pixel buffer.
        for ly in 0..<roiH {
            let rowOff = (roiMinY + ly) * bytesPerRow
            let mRow = ly * roiW
            for lx in 0..<roiW {
                let idx = mRow + lx
                let m = mask[idx]
                if m == 0 { continue }
                let dst = rowOff + (roiMinX + lx) * 4
                if m >= 250 {
                    buffer[dst] = UInt8(max(0, min(255, Int(workR[idx].rounded()))))
                    buffer[dst + 1] = UInt8(max(0, min(255, Int(workG[idx].rounded()))))
                    buffer[dst + 2] = UInt8(max(0, min(255, Int(workB[idx].rounded()))))
                    buffer[dst + 3] = 255
                } else {
                    let alpha = Double(m) / 255.0
                    let inv = 1.0 - alpha
                    let r = Double(buffer[dst]) * inv + workR[idx] * alpha
                    let g = Double(buffer[dst + 1]) * inv + workG[idx] * alpha
                    let b = Double(buffer[dst + 2]) * inv + workB[idx] * alpha
                    buffer[dst] = UInt8(max(0, min(255, Int(r.rounded()))))
                    buffer[dst + 1] = UInt8(max(0, min(255, Int(g.rounded()))))
                    buffer[dst + 2] = UInt8(max(0, min(255, Int(b.rounded()))))
                    buffer[dst + 3] = 255
                }
            }
        }
    }

    /// Deterministic cryptographically-jittered block pixelation (`CAP-P0-03`).
    private static func applyMosaic(
        rectNormalized: CGRect,
        buffer: UnsafeMutablePointer<UInt8>,
        width: Int,
        height: Int,
        bytesPerRow: Int
    ) {
        let minX = max(0, min(width - 1, Int((rectNormalized.minX * CGFloat(width)).rounded(.down))))
        let maxX = max(minX + 1, min(width, Int((rectNormalized.maxX * CGFloat(width)).rounded(.up))))
        let minY = max(0, min(height - 1, Int((rectNormalized.minY * CGFloat(height)).rounded(.down))))
        let maxY = max(minY + 1, min(height, Int((rectNormalized.maxY * CGFloat(height)).rounded(.up))))
        let block = max(10, min(width, height) / 42)

        var y = minY
        while y < maxY {
            let blockEndY = min(maxY, y + block)
            var x = minX
            while x < maxX {
                let blockEndX = min(maxX, x + block)
                var sumR = 0, sumG = 0, sumB = 0, count = 0
                for py in y..<blockEndY {
                    let rowOffset = py * bytesPerRow
                    for px in x..<blockEndX {
                        let idx = rowOffset + px * 4
                        sumR += Int(buffer[idx])
                        sumG += Int(buffer[idx + 1])
                        sumB += Int(buffer[idx + 2])
                        count += 1
                    }
                }
                if count > 0 {
                    let hash = ((x &* 73856093) ^ (y &* 19349663)) & 7
                    let jitter = hash - 3
                    let avgR = UInt8(max(0, min(255, (sumR / count) + jitter)))
                    let avgG = UInt8(max(0, min(255, (sumG / count) + jitter)))
                    let avgB = UInt8(max(0, min(255, (sumB / count) + jitter)))
                    for py in y..<blockEndY {
                        let rowOffset = py * bytesPerRow
                        for px in x..<blockEndX {
                            let idx = rowOffset + px * 4
                            buffer[idx] = avgR
                            buffer[idx + 1] = avgG
                            buffer[idx + 2] = avgB
                            buffer[idx + 3] = 255
                        }
                    }
                }
                x = blockEndX
            }
            y = blockEndY
        }
    }

    private static func cgColor(hex: UInt32, alpha: Double = 1.0) -> CGColor {
        let r = CGFloat((hex >> 16) & 0xFF) / 255.0
        let g = CGFloat((hex >> 8) & 0xFF) / 255.0
        let b = CGFloat(hex & 0xFF) / 255.0
        return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    public static func swiftUIColor(hex: UInt32, alpha: Double = 1.0) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        return Color(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

private enum CaptureCanvasDragInteraction: Equatable {
    case none
    case cropping(CaptureCropDragMode)
    case inspectingPrecision
    case creatingFoldCut(CaptureFoldAxis)
    case resizingHandle(UUID, CaptureAnnotationHandle)
    case resizingComposite(UUID, CaptureAnnotationHandle)
    case movingItem(UUID)
    case movingComposite(UUID)
    case creatingAnnotation(CaptureAnnotationTool)
}

@MainActor
private enum CapturePenCursorGuard {
    private static let invisibleCursor: NSCursor = {
        let img = NSImage(size: NSSize(width: 1, height: 1))
        return NSCursor(image: img, hotSpot: .zero)
    }()
    private static var isHidden = false

    static func update(hideSystemArrow: Bool) {
        if hideSystemArrow {
            invisibleCursor.set()
            isHidden = true
        } else if isHidden {
            NSCursor.arrow.set()
            isHidden = false
        }
    }
}

/// Hover-scoped scroll-wheel brush size controller (attached strictly while hovering over canvas with a brush/eraser tool, 0% idle cost).
@MainActor
private final class CaptureCanvasScrollWheelController {
    private var monitor: Any?
    var onDelta: ((CGFloat) -> Void)?

    func setActive(_ active: Bool) {
        if active {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let onDelta = self.onDelta else { return event }
                let dy = event.scrollingDeltaY
                guard abs(dy) > 0.0001, abs(dy) >= abs(event.scrollingDeltaX) * 0.5 else { return event }
                let delta = dy * (event.hasPreciseScrollingDeltas ? 0.006 : 0.06)
                guard abs(delta) > 0.0001 else { return event }
                onDelta(delta)
                return nil
            }
        } else {
            stop()
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

/// Interactive 120Hz non-destructive vector annotation canvas shared between `CaptureHubView`,
/// `CaptureAnnotationWindow`, and the in-place freeze-frame overlay (`CAP-P0-03`, `CAP-P0-04`, `CAP-P1-03`, `CAP-P1-04`, `CAP-P1-05`).
struct CaptureVectorAnnotationCanvas: View {
    let baseImage: CGImage
    @Binding var document: CaptureAnnotationDocument
    /// `nil` means Select / Move / Resize mode; non-nil draws a new annotation of that tool.
    @Binding var activeTool: CaptureAnnotationTool?
    @Binding var selectedItemID: UUID?
    let activeColorHex: UInt32
    let activeLineWidthScale: CGFloat
    var activeArrowStyle: CaptureArrowStyle = .classic
    var activeFillStyle: CaptureShapeFillStyle = .stroke
    var activeHandDrawn: Bool = false
    /// Circular brush smear (default) vs rectangular marquee for `.mosaic` & `.blur`.
    var redactBrushShape: CaptureRedactBrushShape = .brush
    let defaultText: String
    let zoomScale: CGFloat
    /// When `true`, maps `0...1` directly to the container bounds without outer chrome (used for in-place freeze-frame annotation).
    var fitsDirectlyToBounds: Bool = false
    /// When `true`, dragging draws a non-destructive Fold Cut band along `foldCutAxis` instead of an annotation.
    var foldCutAxis: CaptureFoldAxis? = nil
    var foldCutSeamStyle: CaptureFoldSeamStyle = .jadeWave
    /// When `true`, displays interactive 8-handle crop overlay and intercepts canvas drags for cropping (`CAP-P1-05`).
    var isCropping: Bool = false
    /// Live normalized (`0...1`) draft crop rectangle bound from the hosting toolbar/editor.
    var cropDraftRect: Binding<CGRect>? = nil
    /// Optional precision-instrument click interceptor (`CAP-P2-06`: Eyedropper / 4-Way Pixel Ruler).
    var onInspectNormalizedPoint: ((CGPoint) -> Void)? = nil
    /// When `true`, renders the slanted Eyedropper pipette cursor with live sampled color preview (`CAP-P2-06`).
    var isEyedropperActive: Bool = false
    /// Optional live 4-way pixel ruler measurement overlay (`CAP-P2-06`).
    var activeRulerMeasurement: CapturePixelRulerMeasurement? = nil
    /// Optional scroll-wheel brush diameter adjuster for studio canvas hosts (`CaptureHubView`).
    var onAdjustBrushScale: ((CGFloat) -> Void)? = nil
    /// Optional hook fired when in-place canvas text editing activates (lets floating NSPanel become key immediately for typing).
    var onBeginInlineTextEditing: (@MainActor () -> Void)? = nil
    let localize: (String) -> String

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mosaicBackdrop: CGImage?
    @State private var cachedPixelSignature: [CaptureAnnotationItem] = []
    @State private var cachedCompositeSignature: [CaptureCompositeImageLayer] = []
    @State private var cachedTransform: CaptureCanvasTransform = CaptureCanvasTransform()
    @State private var cachedBaseIdentity: ObjectIdentifier?
    @State private var liveMosaicOverlayImage: CGImage?
    @State private var liveBlurOverlayImage: CGImage?
    @State private var liveBlurSigmaKey: Int = 0
    @State private var liveErasePatchImage: CGImage?
    @State private var liveErasePatchNormalizedRect: CGRect = .zero
    @State private var scrollWheelController = CaptureCanvasScrollWheelController()
    @State private var dragInteraction: CaptureCanvasDragInteraction = .none
    @State private var cropDragInitialRect: CGRect?
    @State private var draftStart: CGPoint?
    @State private var draftCurrent: CGPoint?
    @State private var draftPoints: [CGPoint] = []
    @State private var dragSnapshot: [CaptureAnnotationItem]?
    @State private var dragOriginalItem: CaptureAnnotationItem?
    @State private var dragCompositeSnapshot: [CaptureCompositeImageLayer]?
    @State private var dragOriginalComposite: CaptureCompositeImageLayer?
    @State private var activeHandle: CaptureAnnotationHandle?
    @State private var alignmentGuideX: CGFloat?
    @State private var alignmentGuideY: CGFloat?
    @State private var hoverCanvasPoint: CGPoint?
    @State private var inlineEditingTextID: UUID?
    @State private var inlineEditingTextDraft: String = ""
    @State private var inlineEditingUndoSnapshot: [CaptureAnnotationItem]?

    private var effectiveBackdrop: CGImage {
        mosaicBackdrop ?? document.transformedBaseImage(from: baseImage)
    }

    private var isActivePaintingBrush: Bool {
        guard let tool = activeTool else { return false }
        return tool.isFreehandPath || tool.usesCircularBrush(redactShape: redactBrushShape)
    }

    private var shouldHideSystemCursorOnImage: Bool {
        guard !isCropping, foldCutAxis == nil else { return false }
        if isEyedropperActive { return true }
        guard onInspectNormalizedPoint == nil else { return false }
        return activeTool == .brush || activeTool == .highlighter || activeTool == .seamlessErase
    }

    private var isScrollResizeEligible: Bool {
        onAdjustBrushScale != nil
            && !isCropping
            && foldCutAxis == nil
            && onInspectNormalizedPoint == nil
            && isActivePaintingBrush
    }

    var body: some View {
        GeometryReader { geo in
            let fitted = fittedImageRect(in: geo.size)
            let strokeScale = max(1.0, min(fitted.width, fitted.height) / 600.0)
            ZStack(alignment: .topLeading) {
                if fitsDirectlyToBounds {
                    if !document.transform.isIdentity {
                        Path { p in
                            p.addRect(CGRect(origin: .zero, size: geo.size))
                            p.addRect(fitted)
                        }
                        .fill(
                            Color.black.opacity(reduceTransparency ? 0.78 : 0.56),
                            style: FillStyle(eoFill: true)
                        )
                        .allowsHitTesting(false)
                    }
                    if !document.mosaicSignature.isEmpty || !document.compositeImages.isEmpty || !document.transform.isIdentity {
                        Image(decorative: effectiveBackdrop, scale: 1.0)
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .overlay {
                                if !document.transform.isIdentity && !isCropping {
                                    Rectangle()
                                        .strokeBorder(JadePalette.gemMid.opacity(0.92), lineWidth: 1.4)
                                }
                            }
                            .position(x: fitted.midX, y: fitted.midY)
                            .allowsHitTesting(false)
                    }
                } else {
                    Image(decorative: effectiveBackdrop, scale: 1.0)
                        .resizable()
                        .frame(width: fitted.width, height: fitted.height)
                        .clipShape(.rect(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(.white.opacity(0.72), lineWidth: 1)
                        }
                        .shadow(color: JadePalette.deep.opacity(0.14), radius: 10, y: 4)
                        .position(x: fitted.midX, y: fitted.midY)
                }

                // Live 120fps circular brush painting preview for Mosaic, Gaussian Blur & Seamless Erase
                if case .creatingAnnotation(let tool) = dragInteraction,
                   tool.usesCircularBrush(redactShape: redactBrushShape),
                   !draftPoints.isEmpty {
                    liveBrushRedactionOverlay(tool: tool, normalizedPoints: draftPoints, in: fitted)
                }

                // Non-destructive live vector annotations layer
                ForEach(document.items) { item in
                    if inlineEditingTextID != item.id {
                        annotationOverlayView(for: item, in: fitted, scale: strokeScale)
                    }
                }

                // Live creation draft preview (annotation or fold cut band)
                if case .creatingFoldCut(let axis) = dragInteraction,
                   let start = draftStart,
                   let current = draftCurrent {
                    foldCutDraftOverlay(axis: axis, start: start, current: current, in: fitted)
                } else if case .creatingAnnotation(let tool) = dragInteraction,
                          !tool.usesCircularBrush(redactShape: redactBrushShape),
                          tool != .text,
                          let start = draftStart,
                          let current = draftCurrent {
                    let previewItem = CaptureAnnotationItem(
                        tool: tool,
                        startNormalized: start,
                        endNormalized: current,
                        text: defaultText.isEmpty ? localize("capture.annotate.defaultText") : defaultText,
                        strokeHex: activeColorHex,
                        lineWidthScale: activeLineWidthScale,
                        points: tool.isFreehandPath ? draftPoints : [],
                        arrowStyle: activeArrowStyle,
                        fillStyle: activeFillStyle,
                        stepNumber: document.nextStepNumber,
                        isHandDrawn: activeHandDrawn
                    )
                    annotationOverlayView(for: previewItem, in: fitted, scale: strokeScale, isDraft: true)
                }

                // Alignment snap guides during drag (`CAP-P1-04`)
                if let gx = alignmentGuideX {
                    let x = fitted.minX + gx * fitted.width
                    Path { p in
                        p.move(to: CGPoint(x: x, y: fitted.minY))
                        p.addLine(to: CGPoint(x: x, y: fitted.maxY))
                    }
                    .stroke(JadePalette.gemMid.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .allowsHitTesting(false)
                }
                if let gy = alignmentGuideY {
                    let y = fitted.minY + gy * fitted.height
                    Path { p in
                        p.move(to: CGPoint(x: fitted.minX, y: y))
                        p.addLine(to: CGPoint(x: fitted.maxX, y: y))
                    }
                    .stroke(JadePalette.gemMid.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .allowsHitTesting(false)
                }

                // Selection bounding outline & interactive resize/curve handles
                if !isCropping, let selectedID = selectedItemID, inlineEditingTextID != selectedID {
                    if let selected = document.item(for: selectedID) {
                        selectionChrome(for: selected, in: fitted)
                    } else if let selectedLayer = document.compositeImage(for: selectedID) {
                        compositeLayerSelectionChrome(for: selectedLayer, in: fitted)
                    }
                }

                // In-place live text editing field directly on the canvas at the exact annotation origin
                if !isCropping,
                   let editID = inlineEditingTextID,
                   let editingItem = document.item(for: editID),
                   editingItem.tool == .text {
                    inlineCanvasTextEditor(for: editingItem, in: fitted, scale: strokeScale)
                }

                // Interactive 8-handle crop overlay (`CAP-P1-05`)
                if isCropping, let cropBinding = cropDraftRect {
                    cropInteractiveOverlay(draftRect: cropBinding.wrappedValue, in: fitted)
                }

                // Live circular brush / pen nib / eraser preview following cursor
                if !isCropping,
                   isActivePaintingBrush,
                   foldCutAxis == nil,
                   onInspectNormalizedPoint == nil,
                   let cursorPt = hoverCanvasPoint,
                   fitted.contains(cursorPt) {
                    liveBrushCursorRing(at: cursorPt, in: fitted, scale: strokeScale)
                }

                // Live slanted Eyedropper pipette cursor with real-time sampled color chamber (`CAP-P2-06`)
                if !isCropping,
                   isEyedropperActive,
                   foldCutAxis == nil,
                   let cursorPt = hoverCanvasPoint,
                   fitted.contains(cursorPt) {
                    liveEyedropperCursor(at: cursorPt, in: fitted)
                }

                // Live 4-way pixel ruler overlay (`CAP-P2-06`)
                if let ruler = activeRulerMeasurement {
                    let norm = ruler.normalizedRect
                    let rect = CGRect(
                        x: fitted.minX + norm.minX * fitted.width,
                        y: fitted.minY + norm.minY * fitted.height,
                        width: norm.width * fitted.width,
                        height: norm.height * fitted.height
                    )
                    Path { p in
                        p.addRect(rect)
                        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
                        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
                        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                    }
                    .stroke(JadePalette.pdfRed, style: StrokeStyle(lineWidth: 1.4, dash: [4, 3]))
                    .allowsHitTesting(false)

                    Text(ruler.label)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(JadePalette.pdfRed.opacity(0.92)))
                        .position(x: rect.midX, y: max(fitted.minY + 14, rect.minY - 12))
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hoverCanvasPoint = location
                    let insideImage = fitted.contains(location)
                    CapturePenCursorGuard.update(hideSystemArrow: shouldHideSystemCursorOnImage && insideImage)
                    scrollWheelController.onDelta = onAdjustBrushScale
                    scrollWheelController.setActive(isScrollResizeEligible && insideImage)
                case .ended:
                    hoverCanvasPoint = nil
                    CapturePenCursorGuard.update(hideSystemArrow: false)
                    scrollWheelController.setActive(false)
                }
            }
            .gesture(canvasDragGesture(in: fitted))
        }
        .onAppear { syncBackdropIfNeeded(force: true) }
        .onDisappear {
            CapturePenCursorGuard.update(hideSystemArrow: false)
            scrollWheelController.stop()
        }
        .onChange(of: document.mosaicSignature) { _, _ in syncBackdropIfNeeded(force: false) }
        .onChange(of: document.compositeImages) { _, _ in syncBackdropIfNeeded(force: false) }
        .onChange(of: document.transform) { _, _ in syncBackdropIfNeeded(force: false) }
        .onChange(of: ObjectIdentifier(baseImage)) { _, _ in syncBackdropIfNeeded(force: true) }
        .onChange(of: shouldHideSystemCursorOnImage) { _, shouldHide in
            if !shouldHide {
                CapturePenCursorGuard.update(hideSystemArrow: false)
            }
        }
        .onChange(of: isScrollResizeEligible) { _, eligible in
            scrollWheelController.onDelta = onAdjustBrushScale
            if !eligible {
                scrollWheelController.setActive(false)
            }
        }
        .onChange(of: isCropping) { _, cropping in
            if cropping {
                CapturePenCursorGuard.update(hideSystemArrow: false)
                scrollWheelController.setActive(false)
                if inlineEditingTextID != nil {
                    commitInlineTextEdit()
                }
            }
            dragInteraction = .none
            cropDragInitialRect = nil
        }
        .onChange(of: activeTool) { _, newTool in
            if newTool != .text, inlineEditingTextID != nil {
                commitInlineTextEdit()
            }
            if let newTool, newTool.supportsBrushSmear, redactBrushShape == .brush {
                prepareLiveRedactionCacheIfNeeded(for: newTool)
            }
        }
        .onChange(of: activeColorHex) { _, newHex in
            if let editID = inlineEditingTextID, var live = document.item(for: editID) {
                live.strokeHex = newHex
                _ = document.setItemLive(live)
            }
        }
        .onChange(of: activeFillStyle) { _, newFill in
            if let editID = inlineEditingTextID, var live = document.item(for: editID) {
                live.fillStyle = newFill
                _ = document.setItemLive(live)
            }
        }
        .onChange(of: activeLineWidthScale) { _, newScale in
            if let editID = inlineEditingTextID, var live = document.item(for: editID) {
                live.lineWidthScale = newScale
                _ = document.setItemLive(live)
            }
            if activeTool == .blur, redactBrushShape == .brush {
                prepareLiveRedactionCacheIfNeeded(for: .blur)
            }
        }
        .onChange(of: selectedItemID) { _, newID in
            if let editID = inlineEditingTextID, newID != editID {
                commitInlineTextEdit()
            }
        }
    }

    private func syncBackdropIfNeeded(force: Bool) {
        let baseID = ObjectIdentifier(baseImage)
        let signature = document.mosaicSignature
        let composites = document.compositeImages
        let transform = document.transform
        guard force || cachedBaseIdentity != baseID || cachedPixelSignature != signature || cachedCompositeSignature != composites || cachedTransform != transform else {
            return
        }
        cachedBaseIdentity = baseID
        cachedPixelSignature = signature
        cachedCompositeSignature = composites
        cachedTransform = transform
        mosaicBackdrop = document.renderMosaicBackdrop(onto: baseImage)
        liveMosaicOverlayImage = nil
        liveBlurOverlayImage = nil
        liveBlurSigmaKey = 0
        liveErasePatchImage = nil
        liveErasePatchNormalizedRect = .zero
        if let tool = activeTool, tool.supportsBrushSmear, redactBrushShape == .brush {
            prepareLiveRedactionCacheIfNeeded(for: tool)
        }
    }

    private func updateLiveSeamlessErasePreview(points: [CGPoint]) {
        guard !points.isEmpty else {
            liveErasePatchImage = nil
            liveErasePatchNormalizedRect = .zero
            return
        }
        if let rendered = CaptureAnnotationDocument.renderLiveBrushedSeamlessErasePatch(
            from: effectiveBackdrop,
            points: points,
            lineWidthScale: activeLineWidthScale
        ) {
            liveErasePatchImage = rendered.image
            liveErasePatchNormalizedRect = rendered.normalizedRect
        }
    }

    private func prepareLiveRedactionCacheIfNeeded(for tool: CaptureAnnotationTool) {
        let backdrop = effectiveBackdrop
        let scale = max(1.0, CGFloat(min(backdrop.width, backdrop.height)) / 600.0)
        switch tool {
        case .mosaic:
            if liveMosaicOverlayImage == nil {
                liveMosaicOverlayImage = CaptureAnnotationDocument.makeFullMosaicImage(from: backdrop)
            }
        case .blur:
            let sigma = max(8.0, 14.0 * scale * max(0.75, min(2.0, activeLineWidthScale)))
            let key = Int(sigma.rounded())
            if liveBlurOverlayImage == nil || liveBlurSigmaKey != key {
                liveBlurOverlayImage = CaptureAnnotationDocument.makeFullBlurredImage(from: backdrop, sigma: sigma)
                liveBlurSigmaKey = key
            }
        default:
            break
        }
    }

    private func commitInlineTextEdit() {
        guard let editID = inlineEditingTextID else { return }
        let trimmed = inlineEditingTextDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let snapshot = inlineEditingUndoSnapshot
        inlineEditingTextID = nil
        inlineEditingUndoSnapshot = nil
        if trimmed.isEmpty {
            let existedBeforeEdit = snapshot?.contains(where: { $0.id == editID }) ?? true
            if existedBeforeEdit {
                if let snapshot {
                    document.restoreItemsLive(document.items.filter { $0.id != editID })
                    document.commitUndoCheckpoint(from: snapshot)
                } else {
                    _ = document.removeItem(id: editID)
                }
            } else {
                // Brand-new accidental blank click: discard cleanly without polluting undo stack.
                if let snapshot {
                    document.restoreItemsLive(snapshot)
                } else {
                    _ = document.removeItem(id: editID)
                }
            }
            if selectedItemID == editID {
                selectedItemID = nil
            }
        } else {
            if var live = document.item(for: editID) {
                live.text = trimmed
                _ = document.setItemLive(live)
            }
            if let snapshot {
                document.commitUndoCheckpoint(from: snapshot)
            }
        }
    }

    private func canvasRedactionBrushDiameter(in fitted: CGRect) -> CGFloat {
        let backdrop = effectiveBackdrop
        let imgMin = CGFloat(min(backdrop.width, backdrop.height))
        let diameterPx = CaptureAnnotationDocument.redactionBrushDiameter(
            lineWidthScale: activeLineWidthScale,
            canvasMinDimension: imgMin
        )
        let pxToPt = fitted.width / max(1, CGFloat(backdrop.width))
        return max(8.0, diameterPx * pxToPt)
    }

    @ViewBuilder
    private func inlineCanvasTextEditor(for item: CaptureAnnotationItem, in fitted: CGRect, scale: CGFloat) -> some View {
        let p1 = canvasPoint(item.startNormalized, in: fitted)
        let fontSize = max(14.0, 18.0 * scale * item.lineWidthScale)
        let padX: CGFloat = item.fillStyle == .filled ? 8 * scale : 4
        let padY: CGFloat = item.fillStyle == .filled ? 4 * scale : 2
        let textSwiftUIColor = CaptureAnnotationDocument.swiftUIColor(hex: item.strokeHex, alpha: item.opacity)
        let textNSColor = NSColor(
            srgbRed: CGFloat((item.strokeHex >> 16) & 0xFF) / 255.0,
            green: CGFloat((item.strokeHex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(item.strokeHex & 0xFF) / 255.0,
            alpha: item.opacity
        )
        let maxAvailW = max(110, fitted.maxX - p1.x - 10)
        let minBoxW = min(maxAvailW, max(78, fontSize * 4.4))
        let sizingString = inlineEditingTextDraft.isEmpty ? " " : (inlineEditingTextDraft + " ")
        let clampedX = min(max(fitted.minX + 4, p1.x), max(fitted.minX + 4, fitted.maxX - minBoxW - 8))
        let clampedY = min(max(fitted.minY + 4, p1.y), max(fitted.minY + 4, fitted.maxY - fontSize - 18))

        ZStack(alignment: .topLeading) {
            // Hidden measurement text drives crisp auto-sizing of the dashed rectangle with zero input chrome
            Text(sizingString)
                .font(.system(size: fontSize, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: minBoxW, maxWidth: maxAvailW, minHeight: fontSize * 1.28, alignment: .topLeading)
                .opacity(0)
                .allowsHitTesting(false)

            if inlineEditingTextDraft.isEmpty {
                Text(localize("capture.annotate.textPlaceholder"))
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(textSwiftUIColor.opacity(0.42))
                    .lineLimit(1)
                    .allowsHitTesting(false)
            }

            JadeCanvasInlineTextEditor(
                text: $inlineEditingTextDraft,
                fontSize: fontSize,
                textColor: textNSColor,
                castsShadow: item.fillStyle != .filled,
                onCommit: { commitInlineTextEdit() },
                onCancelOrCommit: { commitInlineTextEdit() },
                onRequestWindowFocus: onBeginInlineTextEditing
            )
            .frame(minWidth: minBoxW, maxWidth: maxAvailW, minHeight: fontSize * 1.28)
        }
        .padding(.horizontal, padX)
        .padding(.vertical, padY)
        .background {
            if item.fillStyle == .filled {
                RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                    .fill(Color.black.opacity(0.78))
            }
        }
        .overlay {
            ZStack {
                Rectangle()
                    .stroke(JadePalette.gemMid.opacity(0.92), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                GeometryReader { boxGeo in
                    let w = boxGeo.size.width
                    let h = boxGeo.size.height
                    ForEach(0..<4, id: \.self) { idx in
                        let cx: CGFloat = (idx == 0 || idx == 2) ? 0 : w
                        let cy: CGFloat = (idx < 2) ? 0 : h
                        Circle()
                            .fill(.white)
                            .overlay(Circle().strokeBorder(JadePalette.gemMid, lineWidth: 1.3))
                            .frame(width: 6, height: 6)
                            .position(x: cx, y: cy)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .fixedSize(horizontal: true, vertical: true)
        .offset(x: clampedX, y: clampedY)
        .onChange(of: inlineEditingTextDraft) { _, newValue in
            if var live = document.item(for: item.id), live.text != newValue {
                live.text = newValue
                _ = document.setItemLive(live)
            }
        }
    }

    @ViewBuilder
    private func liveBrushRedactionOverlay(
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
    private func liveBrushCursorRing(at point: CGPoint, in fitted: CGRect, scale: CGFloat) -> some View {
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
    private func liveEyedropperCursor(at point: CGPoint, in fitted: CGRect) -> some View {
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

    private func smoothPolylinePath(_ pts: [CGPoint]) -> Path {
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

    private func fittedImageRect(in container: CGSize) -> CGRect {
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

    private func normalizedPoint(_ point: CGPoint, in fitted: CGRect) -> CGPoint {
        CaptureAnnotationItem.clampedPoint(
            CGPoint(
                x: (point.x - fitted.minX) / max(1, fitted.width),
                y: (point.y - fitted.minY) / max(1, fitted.height)
            )
        )
    }

    private func canvasPoint(_ normalized: CGPoint, in fitted: CGRect) -> CGPoint {
        CGPoint(
            x: fitted.minX + normalized.x * fitted.width,
            y: fitted.minY + normalized.y * fitted.height
        )
    }

    /// Applies Shift-key visual constraints (perfect square/circle, 15° snapped angles, dead-straight brush lines).
    private func constrainedNormalizedEnd(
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

    private func snappedAngleDelta(dx: CGFloat, dy: CGFloat, stepDegrees: CGFloat) -> (dx: CGFloat, dy: CGFloat) {
        let len = hypot(dx, dy)
        guard len > 0.5 else { return (dx, dy) }
        let stepRad = stepDegrees * .pi / 180.0
        let snappedAngle = (atan2(dy, dx) / stepRad).rounded() * stepRad
        return (cos(snappedAngle) * len, sin(snappedAngle) * len)
    }

    private func canvasDragGesture(in fitted: CGRect) -> some Gesture {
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

    private func alignMovedItem(_ moved: CaptureAnnotationItem) -> (adjustX: CGFloat, adjustY: CGFloat, guideX: CGFloat?, guideY: CGFloat?) {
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
    private func foldCutDraftOverlay(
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
    private func annotationOverlayView(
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
    private func liveMagnifierDraftOverlay(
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
    private func selectionChrome(for item: CaptureAnnotationItem, in fitted: CGRect) -> some View {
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

    private func handlePositions(for item: CaptureAnnotationItem, in fitted: CGRect) -> [(CaptureAnnotationHandle, CGPoint)] {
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

    private func hitTestHandle(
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
    private func compositeLayerSelectionChrome(for layer: CaptureCompositeImageLayer, in fitted: CGRect) -> some View {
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

    private func compositeHandlePositions(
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

    private func hitTestCompositeHandle(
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

    private func cropCanvasRect(for draftRect: CGRect, in fitted: CGRect) -> CGRect {
        let s = CaptureCropGeometry.sanitized(draftRect)
        return CGRect(
            x: fitted.minX + s.minX * fitted.width,
            y: fitted.minY + s.minY * fitted.height,
            width: max(8, s.width * fitted.width),
            height: max(8, s.height * fitted.height)
        )
    }

    private func cropHandlePositions(for draftRect: CGRect, in fitted: CGRect) -> [(CaptureCropHandle, CGPoint)] {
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

    private func hitTestCropHandle(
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
    private func cropInteractiveOverlay(draftRect: CGRect, in fitted: CGRect) -> some View {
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

/// Lightweight floating non-destructive annotation studio window (`CAP-02`, `CAP-P0-03`, `CAP-P1-04`, `CAP-P1-05`).
final class CaptureAnnotationWindow: NSPanel, NSWindowDelegate {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    private var onCancelHandler: (@MainActor () -> Void)?
    private var completedExplicitly = false

    convenience init(
        output: CaptureOutput,
        localize: @escaping (String) -> String,
        onCommit: @escaping @MainActor (CaptureOutput) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.init(
            baseOutput: output,
            initialDocument: CaptureAnnotationDocument(),
            localize: localize,
            onCommitProject: { updated, _ in onCommit(updated) },
            onCancel: onCancel
        )
    }

    init(
        baseOutput: CaptureOutput,
        initialDocument: CaptureAnnotationDocument,
        localize: @escaping (String) -> String,
        onCommitProject: @escaping @MainActor (CaptureOutput, CaptureAnnotationDocument) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        let size = CGSize(width: 880, height: 600)
        super.init(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        self.onCancelHandler = onCancel
        title = localize("capture.annotate.title")
        isFloatingPanel = true
        level = .floating
        isReleasedWhenClosed = false
        minSize = NSSize(width: 680, height: 460)
        delegate = self
        center()

        contentView = NSHostingView(
            rootView: CaptureAnnotationStudioView(
                baseOutput: baseOutput,
                initialDocument: initialDocument,
                localize: localize,
                onCommitProject: { [weak self] updated, doc in
                    self?.completedExplicitly = true
                    onCommitProject(updated, doc)
                },
                onCancel: { [weak self] in
                    self?.completedExplicitly = true
                    onCancel()
                }
            )
        )
    }

    func suppressCancelOnClose() {
        completedExplicitly = true
    }

    func windowWillClose(_ notification: Notification) {
        guard !completedExplicitly, let onCancelHandler else { return }
        completedExplicitly = true
        self.onCancelHandler = nil
        onCancelHandler()
    }
}

private struct CaptureAnnotationStudioView: View {
    let baseOutput: CaptureOutput
    let localize: (String) -> String
    let onCommitProject: @MainActor (CaptureOutput, CaptureAnnotationDocument) -> Void
    let onCancel: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var document: CaptureAnnotationDocument
    @State private var activeTool: CaptureAnnotationTool? = .arrow
    @State private var selectedItemID: UUID?
    @State private var activeColorHex: UInt32 = 0xD94F3D
    @State private var activeLineWidthScale: CGFloat = 1.0
    @State private var activeArrowStyle: CaptureArrowStyle = .classic
    @State private var activeFillStyle: CaptureShapeFillStyle = .stroke
    @State private var activeHandDrawn = false
    @State private var foldCutAxis: CaptureFoldAxis? = nil
    @State private var cropSession = CaptureCropSessionState()
    @State private var textAnnotationInput: String = ""

    private let palette: [UInt32] = [0x67D0B1, 0xD94F3D, 0xE6A23C, 0xFFFFFF]

    init(
        baseOutput: CaptureOutput,
        initialDocument: CaptureAnnotationDocument,
        localize: @escaping (String) -> String,
        onCommitProject: @escaping @MainActor (CaptureOutput, CaptureAnnotationDocument) -> Void,
        onCancel: @escaping @MainActor () -> Void
    ) {
        self.baseOutput = baseOutput
        self.localize = localize
        self.onCommitProject = onCommitProject
        self.onCancel = onCancel
        _document = State(initialValue: initialDocument)
    }

    private var selectedItem: CaptureAnnotationItem? {
        selectedItemID.flatMap { document.item(for: $0) }
    }

    private var activeCropPixelSummary: String {
        let transformed = document.transformedBaseImage(from: baseOutput.cgImage)
        let pxRect = CaptureCropGeometry.pixelRect(
            for: cropSession.draftRect,
            inImageWidth: transformed.width,
            height: transformed.height
        )
        return "\(Int(pxRect.width.rounded())) × \(Int(pxRect.height.rounded())) px"
    }

    var body: some View {
        VStack(spacing: CGFloat(WeaveSpacing.sm.rawValue)) {
            toolbar

            CaptureVectorAnnotationCanvas(
                baseImage: baseOutput.cgImage,
                document: $document,
                activeTool: $activeTool,
                selectedItemID: $selectedItemID,
                activeColorHex: activeColorHex,
                activeLineWidthScale: activeLineWidthScale,
                activeArrowStyle: activeArrowStyle,
                activeFillStyle: activeFillStyle,
                activeHandDrawn: activeHandDrawn,
                defaultText: textAnnotationInput,
                zoomScale: 1.0,
                foldCutAxis: foldCutAxis,
                isCropping: cropSession.isActive,
                cropDraftRect: $cropSession.draftRect,
                localize: localize
            )
            .jadeSurface(.inset, radius: 14)

            if cropSession.isActive {
                HStack(spacing: 8) {
                    Text(activeCropPixelSummary)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(JadePalette.ink)

                    JadeDivider(orientation: .vertical)
                        .frame(width: 1, height: 16)

                    JadeIconButton(
                        icon: .resetTransform,
                        title: localize("capture.crop.reset"),
                        size: 26,
                        standAlone: false
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                            cropSession.resetDraft()
                        }
                    }
                    .jadeHoverTrigger()
                    .disabled(!cropSession.canApply)

                    Spacer()

                    JadePill(
                        localize("component.action.cancel"),
                        height: 26,
                        horizontalPadding: 10
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                            cropSession.cancel()
                        }
                    }
                    .jadeTooltip(localize("capture.crop.cancel"), shortcut: "Esc")
                    .keyboardShortcut(.cancelAction)

                    JadePill(
                        localize("capture.crop.apply"),
                        icon: .check,
                        emphasis: .prominent,
                        height: 26,
                        horizontalPadding: 11
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
                            if cropSession.confirm(applyingTo: &document) {
                                if let id = selectedItemID, document.item(for: id) == nil {
                                    selectedItemID = nil
                                }
                            }
                        }
                    }
                    .jadeHoverTrigger()
                    .jadeTooltip(localize("capture.crop.apply"), icon: .check, shortcut: "↩")
                    .disabled(!cropSession.canApply)
                    .keyboardShortcut(.return, modifiers: [])
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .jadeSurface(.inset, radius: 13)
            }

            HStack(spacing: 8) {
                JadeButton(localize("component.action.cancel"), variant: .secondary, action: onCancel)
                if let selectedID = selectedItemID, !cropSession.isActive {
                    JadeButton(localize("capture.annotate.deleteSelected"), variant: .quiet) {
                        if document.removeItem(id: selectedID) { selectedItemID = nil }
                    }
                    .keyboardShortcut(.delete, modifiers: [])
                }

                Spacer()

                JadeIconGroup {
                    JadeIconButton(
                        icon: .crop,
                        title: localize("capture.transform.crop"),
                        selected: cropSession.isActive,
                        size: 29,
                        standAlone: false
                    ) {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            if cropSession.isActive {
                                cropSession.cancel()
                            } else {
                                foldCutAxis = nil
                                activeTool = nil
                                selectedItemID = nil
                                cropSession.begin()
                            }
                        }
                    }
                    .jadeHoverTrigger()
                    JadeIconButton(icon: .rotateClockwise, title: localize("capture.transform.rotate90"), size: 29, standAlone: false) {
                        cropSession.cancel()
                        document.rotateClockwise90()
                    }
                    JadeIconButton(icon: .foldCutHorizontal, title: localize("capture.transform.foldHorizontal"), selected: foldCutAxis == .horizontal, size: 29, standAlone: false) {
                        cropSession.cancel()
                        foldCutAxis = (foldCutAxis == .horizontal) ? nil : .horizontal
                        if foldCutAxis != nil { activeTool = nil }
                    }
                    JadeIconButton(icon: .foldCutVertical, title: localize("capture.transform.foldVertical"), selected: foldCutAxis == .vertical, size: 29, standAlone: false) {
                        cropSession.cancel()
                        foldCutAxis = (foldCutAxis == .vertical) ? nil : .vertical
                        if foldCutAxis != nil { activeTool = nil }
                    }
                }

                JadeButton(localize("component.action.confirm"), jadeIcon: .checkCircle, variant: .primary) {
                    if cropSession.canApply {
                        _ = cropSession.confirm(applyingTo: &document)
                    } else {
                        cropSession.cancel()
                    }
                    let finalCG = document.render(onto: baseOutput.cgImage) ?? baseOutput.cgImage
                    let updatedRegion = CaptureRegion(
                        displayID: baseOutput.region.displayID,
                        globalPointsRect: baseOutput.region.globalPointsRect,
                        displayLocalSourceRect: baseOutput.region.displayLocalSourceRect,
                        pixelWidth: finalCG.width,
                        pixelHeight: finalCG.height,
                        backingScaleFactor: baseOutput.region.backingScaleFactor
                    )
                    if let encoded = try? SystemScreenCaptureBroker.encodeImage(from: finalCG, format: baseOutput.format) {
                        let updated = CaptureOutput(
                            region: updatedRegion,
                            pngData: encoded,
                            cgImage: finalCG,
                            format: baseOutput.format,
                            sourceBundleID: baseOutput.sourceBundleID
                        )
                        onCommitProject(updated, document)
                    } else {
                        onCommitProject(baseOutput, document)
                    }
                }
            }
        }
        .padding(CGFloat(WeaveSpacing.md.rawValue))
        .background(WeaveColorToken.surfaceCanvas.color)
        .onChange(of: selectedItemID) { _, newID in
            guard let id = newID, let item = document.item(for: id) else { return }
            activeColorHex = item.strokeHex
            activeLineWidthScale = item.lineWidthScale
            activeArrowStyle = item.arrowStyle
            activeFillStyle = item.fillStyle
            if item.tool == .text { textAnnotationInput = item.text }
        }
        .onChange(of: textAnnotationInput) { _, newText in
            guard let id = selectedItemID,
                  let item = document.item(for: id),
                  item.tool == .text,
                  item.text != newText else { return }
            _ = document.updateItem(id: id) { $0.text = newText }
        }
    }

    private var toolbar: some View {
        let toolItems: [(CaptureAnnotationTool?, JadeIconName, String)] = [
            (nil, .cursor, localize("capture.tool.select")),
            (.rectangle, CaptureAnnotationTool.rectangle.jadeIcon, localize("capture.tool.rectangle")),
            (.ellipse, CaptureAnnotationTool.ellipse.jadeIcon, localize("capture.tool.ellipse")),
            (.arrow, CaptureAnnotationTool.arrow.jadeIcon, localize("capture.tool.arrow")),
            (.brush, CaptureAnnotationTool.brush.jadeIcon, localize("capture.tool.brush")),
            (.highlighter, CaptureAnnotationTool.highlighter.jadeIcon, localize("capture.tool.highlighter")),
            (.stepCounter, CaptureAnnotationTool.stepCounter.jadeIcon, localize("capture.tool.stepCounter")),
            (.mosaic, CaptureAnnotationTool.mosaic.jadeIcon, localize("capture.tool.mosaic")),
            (.blur, CaptureAnnotationTool.blur.jadeIcon, localize("capture.tool.blur")),
            (.spotlight, CaptureAnnotationTool.spotlight.jadeIcon, localize("capture.tool.spotlight")),
            (.magnifier, CaptureAnnotationTool.magnifier.jadeIcon, localize("capture.tool.magnifier")),
            (.text, CaptureAnnotationTool.text.jadeIcon, localize("capture.tool.text"))
        ]

        return HStack(spacing: 8) {
            JadeIconGroup {
                ForEach(toolItems.indices, id: \.self) { idx in
                    let entry = toolItems[idx]
                    JadeIconButton(
                        icon: entry.1,
                        title: entry.2,
                        selected: !cropSession.isActive && foldCutAxis == nil && activeTool == entry.0,
                        size: 30,
                        standAlone: false
                    ) {
                        cropSession.cancel()
                        foldCutAxis = nil
                        activeTool = entry.0
                    }
                }
            }

            if activeTool == .text || selectedItem?.tool == .text {
                JadeTextField(
                    placeholder: localize("capture.annotate.textPlaceholder"),
                    text: $textAnnotationInput,
                    height: 30,
                    radius: 10
                )
                .frame(width: 132)
            }

            HStack(spacing: 4) {
                ForEach(palette, id: \.self) { hex in
                    let isSelected = activeColorHex == hex
                    Button {
                        activeColorHex = hex
                        if let id = selectedItemID {
                            _ = document.updateItem(id: id) { $0.strokeHex = hex }
                        }
                    } label: {
                        ZStack {
                            JadeStoneSurface(
                                shape: Circle(),
                                material: annotationSwatchMaterial(for: hex),
                                elevation: isSelected ? 1.05 : 0.72
                            )
                            .frame(width: 20, height: 20)
                            if isSelected {
                                Circle().strokeBorder(JadePalette.deep, lineWidth: 1.8).frame(width: 26, height: 26)
                            }
                        }
                        .frame(width: 28, height: 28)
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .jadeTooltip(annotationColorLabel(for: hex))
                    .accessibilityLabel(annotationColorLabel(for: hex))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            Spacer(minLength: 4)

            JadeIconGroup {
                JadeIconButton(icon: .undo, title: localize("gallery.asset.annotation.undo"), size: 29, standAlone: false, shortcut: "⌘Z") {
                    _ = document.undo()
                    if let selectedID = selectedItemID, document.item(for: selectedID) == nil { selectedItemID = nil }
                }
                .disabled(!document.canUndo)
                .keyboardShortcut("z", modifiers: .command)

                JadeIconButton(icon: .redo, title: localize("gallery.asset.annotation.redo"), size: 29, standAlone: false, shortcut: "⇧⌘Z") {
                    _ = document.redo()
                }
                .disabled(!document.canRedo)
                .keyboardShortcut("z", modifiers: [.shift, .command])
            }
        }
    }

    private func annotationSwatchMaterial(for hex: UInt32) -> JadeMaterial {
        switch hex {
        case 0x67D0B1: .imperialEmerald
        case 0xD94F3D: .cinnabarRed
        case 0xE6A23C: .amberHoney
        default: .muttonFatWhite
        }
    }

    private func annotationColorLabel(for hex: UInt32) -> String {
        switch hex {
        case 0x67D0B1: localize("gallery.asset.color.jade")
        case 0xD94F3D: localize("gallery.asset.color.red")
        case 0xE6A23C: localize("gallery.asset.color.amber")
        default: localize("gallery.asset.color.white")
        }
    }
}
