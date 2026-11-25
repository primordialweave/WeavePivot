import CoreGraphics
import Foundation

/// Validation errors produced by pure screen-capture geometry and session calculations.
public enum CaptureGeometryError: Error, Equatable, Sendable {
    case invalidScaleFactor
    case emptySelection
    case selectionOutsideDisplay
    case pixelBudgetExceeded(width: Int, height: Int, maxPixelCount: Int)
}

/// Pure representation of a target display in AppKit global point coordinates (bottom-left origin).
public struct CaptureDisplayGeometry: Equatable, Sendable {
    public let displayID: CGDirectDisplayID
    public let framePoints: CGRect
    public let backingScaleFactor: CGFloat

    public init(displayID: CGDirectDisplayID, framePoints: CGRect, backingScaleFactor: CGFloat) {
        self.displayID = displayID
        self.framePoints = framePoints
        self.backingScaleFactor = backingScaleFactor
    }
}

/// Pure output describing a validated display-local capture rect (top-left origin) and exact pixel output dimensions.
public struct CaptureRegion: Equatable, Sendable {
    public let displayID: CGDirectDisplayID
    public let globalPointsRect: CGRect
    public let displayLocalSourceRect: CGRect
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let backingScaleFactor: CGFloat

    public init(
        displayID: CGDirectDisplayID,
        globalPointsRect: CGRect,
        displayLocalSourceRect: CGRect,
        pixelWidth: Int,
        pixelHeight: Int,
        backingScaleFactor: CGFloat
    ) {
        self.displayID = displayID
        self.globalPointsRect = globalPointsRect
        self.displayLocalSourceRect = displayLocalSourceRect
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.backingScaleFactor = backingScaleFactor
    }
}

/// Pure coordinate math converting user drag points on AppKit global screens into ScreenCaptureKit source rects.
public enum CaptureSelectionGeometry {
    public static let minimumSelectionPoints: CGFloat = 4
    public static let defaultMaxPixelCount: Int = 64_000_000

    public static func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    /// Shifts a selection rectangle by `(dx, dy)` while clamping cleanly within `bounds` without changing size.
    public static func nudged(rect: CGRect, dx: CGFloat, dy: CGFloat, within bounds: CGRect) -> CGRect {
        let normalized = rect.standardized
        let clampedWidth = min(normalized.width, max(0, bounds.width))
        let clampedHeight = min(normalized.height, max(0, bounds.height))
        let maxX = max(bounds.minX, bounds.maxX - clampedWidth)
        let maxY = max(bounds.minY, bounds.maxY - clampedHeight)
        let nextX = min(max(bounds.minX, normalized.minX + dx), maxX)
        let nextY = min(max(bounds.minY, normalized.minY + dy), maxY)
        return CGRect(x: nextX, y: nextY, width: clampedWidth, height: clampedHeight)
    }

    /// Resizes a selection rectangle by `(dw, dh)` from its origin while clamping within `bounds` and `minimumSelectionPoints`.
    public static func resized(rect: CGRect, dw: CGFloat, dh: CGFloat, within bounds: CGRect) -> CGRect {
        let normalized = rect.standardized
        let originX = min(max(bounds.minX, normalized.minX), max(bounds.minX, bounds.maxX - minimumSelectionPoints))
        let originY = min(max(bounds.minY, normalized.minY), max(bounds.minY, bounds.maxY - minimumSelectionPoints))
        let maxW = max(minimumSelectionPoints, bounds.maxX - originX)
        let maxH = max(minimumSelectionPoints, bounds.maxY - originY)
        let nextW = min(max(minimumSelectionPoints, normalized.width + dw), maxW)
        let nextH = min(max(minimumSelectionPoints, normalized.height + dh), maxH)
        return CGRect(x: originX, y: originY, width: nextW, height: nextH)
    }

    public static func resolveRegion(
        globalRect: CGRect,
        displays: [CaptureDisplayGeometry],
        maxPixelCount: Int = defaultMaxPixelCount
    ) -> Result<CaptureRegion, CaptureGeometryError> {
        let normalized = globalRect.standardized
        guard normalized.width >= minimumSelectionPoints, normalized.height >= minimumSelectionPoints else {
            return .failure(.emptySelection)
        }

        var bestMatch: (display: CaptureDisplayGeometry, clipped: CGRect, area: CGFloat)?
        for display in displays {
            let intersection = normalized.intersection(display.framePoints)
            guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else {
                continue
            }
            let area = intersection.width * intersection.height
            if let current = bestMatch {
                if area > current.area {
                    bestMatch = (display, intersection, area)
                }
            } else {
                bestMatch = (display, intersection, area)
            }
        }

        guard let match = bestMatch else {
            return .failure(.selectionOutsideDisplay)
        }

        let display = match.display
        let clipped = match.clipped
        guard display.backingScaleFactor > 0, display.backingScaleFactor.isFinite else {
            return .failure(.invalidScaleFactor)
        }
        guard clipped.width >= minimumSelectionPoints, clipped.height >= minimumSelectionPoints else {
            return .failure(.emptySelection)
        }

        // Convert AppKit global point rect (origin at bottom-left) into SCStreamConfiguration sourceRect (origin at top-left of display).
        let localX = clipped.minX - display.framePoints.minX
        let localY = display.framePoints.maxY - clipped.maxY
        let sourceRect = CGRect(
            x: localX,
            y: localY,
            width: clipped.width,
            height: clipped.height
        )

        let rawPixelWidth = Int((clipped.width * display.backingScaleFactor).rounded())
        let rawPixelHeight = Int((clipped.height * display.backingScaleFactor).rounded())
        let pixelWidth = max(1, rawPixelWidth)
        let pixelHeight = max(1, rawPixelHeight)

        if pixelHeight > 0 && pixelWidth > maxPixelCount / pixelHeight {
            return .failure(.pixelBudgetExceeded(width: pixelWidth, height: pixelHeight, maxPixelCount: maxPixelCount))
        }

        return .success(
            CaptureRegion(
                displayID: display.displayID,
                globalPointsRect: clipped,
                displayLocalSourceRect: sourceRect,
                pixelWidth: pixelWidth,
                pixelHeight: pixelHeight,
                backingScaleFactor: display.backingScaleFactor
            )
        )
    }
}

/// Lifecycle phase for the pure capture session state machine.
public enum CapturePhase: Equatable, Sendable {
    case idle
    case selecting
    case capturing(CaptureRegion)
    case previewing(CaptureRegion)
    case permissionRequired
    case failed(String)
}

/// Pure, UI-free state machine coordinating region selection, capture, and preview confirmation.
public struct CaptureSession: Equatable, Sendable {
    public private(set) var phase: CapturePhase = .idle

    public init() {}

    public mutating func beginSelection(hasPermission: Bool) {
        phase = hasPermission ? .selecting : .permissionRequired
    }

    public mutating func commitSelection(_ region: CaptureRegion) {
        phase = .capturing(region)
    }

    public mutating func finishCapture(_ region: CaptureRegion) {
        phase = .previewing(region)
    }

    public mutating func failCapture(_ reason: String) {
        phase = .failed(reason)
    }

    public mutating func cancelOrDismiss() {
        phase = .idle
    }
}
