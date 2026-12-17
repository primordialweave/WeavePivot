import CoreGraphics
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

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

/// Lightweight on-screen window geometry metadata captured at freeze time for source-app attribution (`CAP-P0-05`).
public struct CaptureWindowHint: Equatable, Sendable {
    public let windowID: CGWindowID
    public let ownerPID: pid_t
    public let ownerBundleID: String?
    public let ownerName: String?
    /// Window bounds converted into AppKit global point coordinates (bottom-left origin).
    public let frameGlobalPoints: CGRect
    public let layer: Int

    public init(
        windowID: CGWindowID,
        ownerPID: pid_t = 0,
        ownerBundleID: String?,
        ownerName: String? = nil,
        frameGlobalPoints: CGRect,
        layer: Int = 0
    ) {
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.ownerBundleID = ownerBundleID
        self.ownerName = ownerName
        self.frameGlobalPoints = frameGlobalPoints
        self.layer = layer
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

/// One per-display slice belonging to a single- or cross-display stitched capture plan (`CAP-P0-02` / `WP-09`).
public struct CaptureCompositionSlice: Equatable, Sendable {
    public let displayID: CGDirectDisplayID
    public let displayFramePoints: CGRect
    public let backingScaleFactor: CGFloat
    /// Clipped selection rect in AppKit global point coordinates (bottom-left origin).
    public let globalPointsRect: CGRect
    /// Top-left display-local rect in points (for `SCStreamConfiguration.sourceRect`).
    public let displayLocalSourceRect: CGRect
    /// Pixel crop rect inside this display's full-screen top-left-origin frozen `CGImage`.
    public let sourcePixelRect: CGRect
    /// Destination rect in CoreGraphics bottom-left pixel coordinates inside the stitched output canvas.
    public let destinationPixelRect: CGRect

    public var sourcePixelWidth: Int {
        max(1, Int(sourcePixelRect.width.rounded()))
    }

    public var sourcePixelHeight: Int {
        max(1, Int(sourcePixelRect.height.rounded()))
    }

    public init(
        displayID: CGDirectDisplayID,
        displayFramePoints: CGRect,
        backingScaleFactor: CGFloat,
        globalPointsRect: CGRect,
        displayLocalSourceRect: CGRect,
        sourcePixelRect: CGRect,
        destinationPixelRect: CGRect
    ) {
        self.displayID = displayID
        self.displayFramePoints = displayFramePoints
        self.backingScaleFactor = backingScaleFactor
        self.globalPointsRect = globalPointsRect
        self.displayLocalSourceRect = displayLocalSourceRect
        self.sourcePixelRect = sourcePixelRect
        self.destinationPixelRect = destinationPixelRect
    }

    public var singleDisplayRegion: CaptureRegion {
        CaptureRegion(
            displayID: displayID,
            globalPointsRect: globalPointsRect,
            displayLocalSourceRect: displayLocalSourceRect,
            pixelWidth: sourcePixelWidth,
            pixelHeight: sourcePixelHeight,
            backingScaleFactor: backingScaleFactor
        )
    }
}

/// Complete single- or multi-display capture & stitching plan (`CAP-P0-02` / `WP-09`).
public struct CaptureCompositionPlan: Equatable, Sendable {
    public let primaryDisplayID: CGDirectDisplayID
    /// Bounding union of all captured display slices in AppKit global points.
    public let globalPointsRect: CGRect
    public let targetScaleFactor: CGFloat
    public let outputPixelWidth: Int
    public let outputPixelHeight: Int
    public let slices: [CaptureCompositionSlice]

    public var isMultiDisplay: Bool { slices.count > 1 }

    /// Summary region representing the stitched result (exact match to `resolveRegion` for single-display captures).
    public var primaryRegion: CaptureRegion {
        if slices.count == 1, let only = slices.first {
            return only.singleDisplayRegion
        }
        let primarySlice = slices.first { $0.displayID == primaryDisplayID } ?? slices.first
        let localOrigin = primarySlice?.displayLocalSourceRect.origin ?? .zero
        return CaptureRegion(
            displayID: primaryDisplayID,
            globalPointsRect: globalPointsRect,
            displayLocalSourceRect: CGRect(origin: localOrigin, size: globalPointsRect.size),
            pixelWidth: outputPixelWidth,
            pixelHeight: outputPixelHeight,
            backingScaleFactor: targetScaleFactor
        )
    }

    public init(
        primaryDisplayID: CGDirectDisplayID,
        globalPointsRect: CGRect,
        targetScaleFactor: CGFloat,
        outputPixelWidth: Int,
        outputPixelHeight: Int,
        slices: [CaptureCompositionSlice]
    ) {
        self.primaryDisplayID = primaryDisplayID
        self.globalPointsRect = globalPointsRect
        self.targetScaleFactor = targetScaleFactor
        self.outputPixelWidth = outputPixelWidth
        self.outputPixelHeight = outputPixelHeight
        self.slices = slices
    }
}

/// Pure coordinate math converting user drag points on AppKit global screens into ScreenCaptureKit source rects
/// and cross-display stitching plans (`CAP-01`, `CAP-P0-01`, `CAP-P0-02`).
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

    /// Resolves a single-display region (picking the display with largest overlap) for legacy callers.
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

    /// Resolves a single- or cross-display composition plan preserving full multi-monitor selections (`CAP-P0-02` / `WP-09`).
    public static func resolveCompositionPlan(
        globalRect: CGRect,
        displays: [CaptureDisplayGeometry],
        maxPixelCount: Int = defaultMaxPixelCount
    ) -> Result<CaptureCompositionPlan, CaptureGeometryError> {
        let normalized = globalRect.standardized
        guard normalized.width >= minimumSelectionPoints, normalized.height >= minimumSelectionPoints else {
            return .failure(.emptySelection)
        }

        var intersections: [(display: CaptureDisplayGeometry, clipped: CGRect, area: CGFloat)] = []
        for display in displays {
            guard display.framePoints.size.width > 0, display.framePoints.size.height > 0 else { continue }
            let clipped = normalized.intersection(display.framePoints)
            guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else { continue }
            guard display.backingScaleFactor > 0, display.backingScaleFactor.isFinite else {
                return .failure(.invalidScaleFactor)
            }
            intersections.append((display, clipped, clipped.width * clipped.height))
        }

        guard !intersections.isEmpty else {
            return .failure(.selectionOutsideDisplay)
        }

        let unionRect = intersections.dropFirst().reduce(intersections[0].clipped) { acc, item in
            acc.union(item.clipped)
        }
        guard unionRect.width >= minimumSelectionPoints, unionRect.height >= minimumSelectionPoints else {
            return .failure(.emptySelection)
        }

        let targetScale = intersections.map(\.display.backingScaleFactor).max() ?? 1.0
        let outputPixelWidth = max(1, Int((unionRect.width * targetScale).rounded()))
        let outputPixelHeight = max(1, Int((unionRect.height * targetScale).rounded()))
        if outputPixelHeight > 0 && outputPixelWidth > maxPixelCount / outputPixelHeight {
            return .failure(.pixelBudgetExceeded(
                width: outputPixelWidth,
                height: outputPixelHeight,
                maxPixelCount: maxPixelCount
            ))
        }

        let primaryDisplayID = intersections.max(by: { $0.area < $1.area })?.display.displayID
            ?? intersections[0].display.displayID

        let slices: [CaptureCompositionSlice] = intersections.map { item in
            let display = item.display
            let clipped = item.clipped
            let localX = clipped.minX - display.framePoints.minX
            let localY = display.framePoints.maxY - clipped.maxY
            let displayLocalRect = CGRect(x: localX, y: localY, width: clipped.width, height: clipped.height)

            let scale = display.backingScaleFactor
            let srcX = (localX * scale).rounded()
            let srcY = (localY * scale).rounded()
            let srcW = max(1, (clipped.width * scale).rounded())
            let srcH = max(1, (clipped.height * scale).rounded())
            let sourcePixelRect = CGRect(x: srcX, y: srcY, width: srcW, height: srcH)

            // CoreGraphics context coordinates use bottom-left origin matching AppKit global screen Y.
            let dstX = ((clipped.minX - unionRect.minX) * targetScale).rounded()
            let dstY = ((clipped.minY - unionRect.minY) * targetScale).rounded()
            let dstW = max(1, (clipped.width * targetScale).rounded())
            let dstH = max(1, (clipped.height * targetScale).rounded())
            let destPixelRect = CGRect(x: dstX, y: dstY, width: dstW, height: dstH)

            return CaptureCompositionSlice(
                displayID: display.displayID,
                displayFramePoints: display.framePoints,
                backingScaleFactor: scale,
                globalPointsRect: clipped,
                displayLocalSourceRect: displayLocalRect,
                sourcePixelRect: sourcePixelRect,
                destinationPixelRect: destPixelRect
            )
        }

        return .success(
            CaptureCompositionPlan(
                primaryDisplayID: primaryDisplayID,
                globalPointsRect: unionRect,
                targetScaleFactor: targetScale,
                outputPixelWidth: outputPixelWidth,
                outputPixelHeight: outputPixelHeight,
                slices: slices
            )
        )
    }

    /// Resolves the topmost real source application bundle ID underlying `globalRect` (`CAP-P0-05`).
    /// `windows` must be ordered front-to-back as returned by `CGWindowListCopyWindowInfo`.
    public static func resolveSourceBundleID(
        for globalRect: CGRect,
        windows: [CaptureWindowHint],
        excludingBundleID: String?
    ) -> String? {
        let normalized = globalRect.standardized
        guard normalized.width > 0, normalized.height > 0 else { return nil }
        let center = CGPoint(x: normalized.midX, y: normalized.midY)

        let candidates = windows.filter { hint in
            guard hint.layer == 0,
                  let bundleID = hint.ownerBundleID,
                  !bundleID.isEmpty,
                  bundleID != excludingBundleID,
                  hint.frameGlobalPoints.size.width > 1,
                  hint.frameGlobalPoints.size.height > 1 else {
                return false
            }
            return true
        }

        // First prefer the frontmost window containing the selection center.
        if let centerHit = candidates.first(where: { $0.frameGlobalPoints.contains(center) }) {
            return centerHit.ownerBundleID
        }

        // Fallback to the frontmost window with meaningful overlap (largest area, tie-break frontmost).
        var best: (bundleID: String, area: CGFloat)?
        for hint in candidates {
            let overlap = normalized.intersection(hint.frameGlobalPoints)
            guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { continue }
            let area = overlap.width * overlap.height
            if let current = best {
                if area > current.area {
                    best = (hint.ownerBundleID ?? "", area)
                }
            } else if let bundleID = hint.ownerBundleID {
                best = (bundleID, area)
            }
        }
        return best?.bundleID
    }
}

/// Pure CoreGraphics compositor cropping frozen display frames and stitching cross-display captures (`CAP-P0-01`, `CAP-P0-02`).
public enum CaptureImageCompositor {
    /// Crops and stitches a `CaptureCompositionPlan` from full-screen frozen display `CGImage`s.
    public static func compose(
        plan: CaptureCompositionPlan,
        frozenFramesByDisplayID: [CGDirectDisplayID: CGImage]
    ) -> CGImage? {
        guard !plan.slices.isEmpty else { return nil }

        // Fast zero-overhead crop path for single-display captures at native scale.
        if plan.slices.count == 1,
           let slice = plan.slices.first,
           let fullFrame = frozenFramesByDisplayID[slice.displayID],
           abs(slice.backingScaleFactor - plan.targetScaleFactor) < 0.001 {
            let cropRect = clampedCropRect(
                slice.sourcePixelRect,
                frameWidth: fullFrame.width,
                frameHeight: fullFrame.height
            )
            if let cropped = fullFrame.cropping(to: cropRect) {
                return cropped
            }
        }

        let slicesImages: [(slice: CaptureCompositionSlice, image: CGImage)] = plan.slices.compactMap { slice in
            guard let fullFrame = frozenFramesByDisplayID[slice.displayID] else { return nil }
            let cropRect = clampedCropRect(
                slice.sourcePixelRect,
                frameWidth: fullFrame.width,
                frameHeight: fullFrame.height
            )
            guard let cropped = fullFrame.cropping(to: cropRect) else { return nil }
            return (slice, cropped)
        }
        guard slicesImages.count == plan.slices.count else { return nil }
        return stitch(plan: plan, sliceImages: slicesImages)
    }

    /// Stitches already-cropped per-display slice images into a single unified `CGImage`.
    public static func stitch(
        plan: CaptureCompositionPlan,
        sliceImages: [(slice: CaptureCompositionSlice, image: CGImage)]
    ) -> CGImage? {
        guard !sliceImages.isEmpty, plan.outputPixelWidth > 0, plan.outputPixelHeight > 0 else { return nil }
        if sliceImages.count == 1,
           let first = sliceImages.first,
           first.image.width == plan.outputPixelWidth,
           first.image.height == plan.outputPixelHeight {
            return first.image
        }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: plan.outputPixelWidth,
            height: plan.outputPixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .high
        ctx.clear(CGRect(x: 0, y: 0, width: plan.outputPixelWidth, height: plan.outputPixelHeight))

        for (slice, image) in sliceImages {
            ctx.draw(image, in: slice.destinationPixelRect)
        }
        return ctx.makeImage()
    }

    private static func clampedCropRect(_ rect: CGRect, frameWidth: Int, frameHeight: Int) -> CGRect {
        let maxW = CGFloat(max(1, frameWidth))
        let maxH = CGFloat(max(1, frameHeight))
        let x = min(max(0, rect.minX.rounded(.down)), max(0, maxW - 1))
        let y = min(max(0, rect.minY.rounded(.down)), max(0, maxH - 1))
        let w = min(max(1, rect.width.rounded()), max(1, maxW - x))
        let h = min(max(1, rect.height.rounded()), max(1, maxH - y))
        return CGRect(x: x, y: y, width: w, height: h)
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
