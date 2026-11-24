import Foundation
import CoreGraphics

/// Experimental point-space geometry. No pixels, screen captures or private notch APIs.
public struct DisplayGeometry: Sendable {
    public let id: UInt32
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let safeAreaTop: CGFloat
    public let scale: CGFloat
    public let auxiliaryTopLeft: CGRect?
    public let auxiliaryTopRight: CGRect?

    public init(
        id: UInt32,
        frame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        scale: CGFloat,
        auxiliaryTopLeft: CGRect?,
        auxiliaryTopRight: CGRect?
    ) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.scale = scale
        self.auxiliaryTopLeft = auxiliaryTopLeft
        self.auxiliaryTopRight = auxiliaryTopRight
    }

    /// Interactive panels remain below the menu bar/safe-area band. A resting
    /// camera-gap strip may touch the notch's lower edge, but never its side menus.
    /// `notchAdjacent` is experimental geometry, not verified optical integration.
    public func placement(
        for presentation: IslandPresentation,
        forceDetached: Bool = false
    ) -> IslandPlacement {
        guard frame.isUsable, visibleFrame.isUsable,
              safeAreaTop.isFinite, safeAreaTop >= 0, safeAreaTop < frame.height,
              scale.isFinite, scale > 0 else {
            return .unavailable(reason: "invalid-display-geometry")
        }

        let workingArea = frame.intersection(visibleFrame)
        guard workingArea.isUsable else {
            return .unavailable(reason: "no-visible-screen-area")
        }

        let margin: CGFloat = 8
        let safeTop = min(workingArea.maxY, frame.maxY - safeAreaTop) - margin
        let safeBottom = workingArea.minY + margin
        let safeWidth = workingArea.width - 2 * margin
        let safeHeight = safeTop - safeBottom
        guard safeWidth > 0, safeHeight > 0 else {
            return .unavailable(reason: "insufficient-safe-screen-area")
        }

        let gap = verifiedCameraGap
        let mode: IslandPlacementMode = !forceDetached && gap != nil
            ? .notchAdjacent : .detachedCapsule
        let isResting = presentation == .dormant || presentation == .awake
        if mode == .notchAdjacent && isResting, let gap {
            let visibleExtension: CGFloat = 8
            // Overlap only the verified central camera band to fill the exposed
            // lower-corner arcs. This never extends into the auxiliary side menus.
            // The logical hit region covers the whole reserved camera band so a
            // natural hover over the physical cutout can reach this owned window.
            let cornerOverlap = safeAreaTop
            // WindowServer rounds origins to whole points on this configuration.
            // Keep an integral outer window, while the black content retains the
            // exact half-point camera-gap bounds (transparent gutters only).
            let outerX = floor(gap.minX)
            let outerWidth = ceil(gap.maxX) - outerX
            let height = visibleExtension + cornerOverlap
            return IslandPlacement(
                frame: CGRect(x: outerX, y: gap.minY - visibleExtension,
                              width: outerWidth, height: height),
                mode: mode,
                reason: "verified-camera-band-hit-region-and-visible-extension",
                restingContentRect: CGRect(x: gap.minX - outerX, y: 0, width: gap.width, height: height)
            )
        }
        let targetSize: CGSize
        switch presentation {
        case .dormant, .awake:
            targetSize = CGSize(width: 120, height: 28)
        case .compact, .result:
            targetSize = CGSize(width: 420, height: 44)
        case .expanded, .error:
            targetSize = CGSize(width: 520, height: 200)
        }

        let width = min(targetSize.width, safeWidth)
        let height = min(targetSize.height, safeHeight)
        let preferredCenter = workingArea.midX
        let minX = workingArea.minX + margin
        let maxX = workingArea.maxX - margin - width
        let x = min(max(preferredCenter - width / 2, minX), maxX)
        return IslandPlacement(
            frame: CGRect(x: x, y: safeTop - height, width: width, height: height),
            mode: mode,
            reason: forceDetached ? "forced-detached-experiment"
                : mode == .notchAdjacent ? "verified-gap-aligned-below-safe-area"
                : "camera-gap-unavailable-or-unsafe"
        )
    }

    /// Auxiliary rectangles must cover opposite edges of the same top safe-area
    /// band. A positive top inset alone cannot establish camera/notch geometry.
    private var verifiedCameraGap: CGRect? {
        guard safeAreaTop > 0,
              let left = auxiliaryTopLeft, let right = auxiliaryTopRight,
              left.isUsable, right.isUsable else { return nil }
        let tolerance: CGFloat = 0.5
        let safeBandBottom = frame.maxY - safeAreaTop
        guard abs(left.minX - frame.minX) <= tolerance,
              abs(right.maxX - frame.maxX) <= tolerance,
              abs(left.maxY - frame.maxY) <= tolerance,
              abs(right.maxY - frame.maxY) <= tolerance,
              left.minY >= safeBandBottom - tolerance,
              right.minY >= safeBandBottom - tolerance,
              left.minY < frame.maxY, right.minY < frame.maxY,
              left.maxX < right.minX,
              left.maxX > frame.minX, right.minX < frame.maxX else { return nil }
        return CGRect(
            x: left.maxX, y: safeBandBottom,
            width: right.minX - left.maxX, height: safeAreaTop
        )
    }
}

public enum IslandPlacementMode: String, Sendable {
    case notchAdjacent
    case detachedCapsule
}

public struct IslandPlacement: Sendable {
    public let frame: CGRect
    public let mode: IslandPlacementMode
    public let reason: String
    public let restingContentRect: CGRect?

    public init(frame: CGRect, mode: IslandPlacementMode, reason: String, restingContentRect: CGRect? = nil) {
        self.frame = frame
        self.mode = mode
        self.reason = reason
        self.restingContentRect = restingContentRect
    }

    fileprivate static func unavailable(reason: String) -> IslandPlacement {
        IslandPlacement(frame: .zero, mode: .detachedCapsule, reason: reason)
    }
}

private extension CGRect {
    var isUsable: Bool {
        origin.x.isFinite && origin.y.isFinite
            && width.isFinite && height.isFinite && size.width > 0 && size.height > 0
            && maxX.isFinite && maxY.isFinite
    }
}
