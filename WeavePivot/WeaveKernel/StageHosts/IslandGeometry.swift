import CoreGraphics
import Foundation

/// The six orthogonal presentation states defined by WEAVE_ISLAND_SPEC section 3.
public enum IslandDisplayState: String, CaseIterable, Sendable, Equatable {
    case dormant
    case awake
    case compact
    case result
    case expanded
    case error

    public var isInteractive: Bool {
        switch self {
        case .dormant: false
        case .awake, .compact, .result, .expanded, .error: true
        }
    }
}

/// How the island anchors to a display's top edge (ADR-004).
public enum IslandFusionMode: String, Sendable, Equatable {
    case notchFused
    case detachedCapsule
}

/// Display top-edge metrics using point coordinates (never backing pixels).
public struct IslandScreenTop: Sendable, Equatable {
    public let displayID: UInt32
    public let screenFrame: CGRect
    public let visibleFrame: CGRect
    public let safeAreaTop: CGFloat
    public let auxLeft: CGRect?
    public let auxRight: CGRect?
    public let backingScale: CGFloat

    public init(
        displayID: UInt32,
        screenFrame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        auxLeft: CGRect?,
        auxRight: CGRect?,
        backingScale: CGFloat = 2.0
    ) {
        self.displayID = displayID
        self.screenFrame = screenFrame
        self.visibleFrame = visibleFrame
        self.safeAreaTop = safeAreaTop
        self.auxLeft = auxLeft
        self.auxRight = auxRight
        self.backingScale = backingScale
    }

    public var isUsable: Bool {
        Self.isUsableRect(screenFrame)
            && Self.isUsableRect(visibleFrame)
            && safeAreaTop.isFinite
            && safeAreaTop >= 0
            && safeAreaTop < screenFrame.size.height
            && backingScale.isFinite
            && backingScale > 0
    }

    /// Validates both auxiliary top regions and returns the physical camera gap in screen coordinates.
    public var usableNotchGap: CGRect? {
        guard isUsable,
              safeAreaTop > 0,
              let left = auxLeft,
              let right = auxRight,
              Self.isUsableRect(left),
              Self.isUsableRect(right) else {
            return nil
        }
        let tolerance: CGFloat = 0.5
        let bandBottom = screenFrame.maxY - safeAreaTop
        guard abs(left.minX - screenFrame.minX) <= tolerance,
              abs(right.maxX - screenFrame.maxX) <= tolerance,
              abs(left.maxY - screenFrame.maxY) <= tolerance,
              abs(right.maxY - screenFrame.maxY) <= tolerance,
              left.minY >= bandBottom - tolerance,
              right.minY >= bandBottom - tolerance,
              right.minX - left.maxX > 20,
              left.maxX >= screenFrame.minX,
              right.minX <= screenFrame.maxX else {
            return nil
        }
        return CGRect(x: left.maxX, y: bandBottom, width: right.minX - left.maxX, height: safeAreaTop)
    }

    public var mode: IslandFusionMode {
        usableNotchGap != nil ? .notchFused : .detachedCapsule
    }

    static func isUsableRect(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.size.width.isFinite
            && rect.size.height.isFinite
            && rect.size.width > 0
            && rect.size.height > 0
    }
}

/// Target island geometry across all 6 states per WEAVE_ISLAND_SPEC section 3.
public struct IslandSizeSpec: Sendable, Equatable {
    public let width: CGFloat
    public let belowNeckHeight: CGFloat
    public let earRadius: CGFloat
    public let bottomRadius: CGFloat

    public static func spec(
        for state: IslandDisplayState,
        gapWidth: CGFloat,
        mode: IslandFusionMode
    ) -> IslandSizeSpec {
        let notchEar = mode == .notchFused ? IslandLayoutEngine.earRadius : 0
        switch state {
        case .dormant:
            return IslandSizeSpec(
                width: mode == .notchFused ? gapWidth : 120,
                belowNeckHeight: 0,
                earRadius: 0,
                bottomRadius: 10
            )
        case .awake:
            return IslandSizeSpec(
                width: mode == .notchFused ? gapWidth + 56 : 196,
                belowNeckHeight: mode == .notchFused ? 6 : 28,
                earRadius: mode == .notchFused ? 8 : 0,
                bottomRadius: 14
            )
        case .compact:
            return IslandSizeSpec(
                width: 460,
                belowNeckHeight: 38,
                earRadius: notchEar,
                bottomRadius: 18
            )
        case .result:
            return IslandSizeSpec(
                width: 450,
                belowNeckHeight: 16,
                earRadius: notchEar,
                bottomRadius: 16
            )
        case .expanded:
            return IslandSizeSpec(
                width: IslandLayoutEngine.maxBodyWidth,
                belowNeckHeight: 248,
                earRadius: notchEar,
                bottomRadius: 24
            )
        case .error:
            return IslandSizeSpec(
                width: 480,
                belowNeckHeight: 124,
                earRadius: notchEar,
                bottomRadius: 20
            )
        }
    }
}

/// Resolved window-local and screen-global geometry for one display and island state.
public struct IslandLayout: Sendable, Equatable {
    public let mode: IslandFusionMode
    public let state: IslandDisplayState
    public let screenFrame: CGRect
    /// Fixed panel frame in AppKit screen points (`maxY == screenFrame.maxY` when notch-fused).
    public let panelFrame: CGRect
    /// Local island bounds inside the fixed canvas (`y = 0` at canvas top).
    public let islandRect: CGRect
    /// Hardware cutout bounds inside the canvas (`nil` when `detachedCapsule`).
    public let cameraExclusionRect: CGRect?
    public let safeAreaTop: CGFloat
    public let earRadius: CGFloat
    public let bottomRadius: CGFloat
    public let occludedLeft: CGFloat
    public let occludedRight: CGFloat
    /// Island-local horizontal range for top-edge drag magnet activation (ADR-018 / 2026-11-25 ruling).
    public let magnetHorizontalRange: ClosedRange<CGFloat>

    /// Island silhouette frame in AppKit screen coordinates.
    public var islandScreenRect: CGRect {
        CGRect(
            x: panelFrame.minX + islandRect.minX,
            y: panelFrame.maxY - islandRect.maxY,
            width: islandRect.width,
            height: islandRect.height
        )
    }

    /// Close hysteresis region for passive hover-opened islands.
    public var hoverCloseScreenRect: CGRect {
        islandScreenRect.insetBy(dx: -12, dy: -12)
    }

    /// Left notch wing rect in canvas-local coordinates (never overlapping `cameraExclusionRect`).
    public var leftWingRect: CGRect? {
        guard let exclusion = cameraExclusionRect,
              islandRect.minX < exclusion.minX else { return nil }
        return CGRect(
            x: islandRect.minX + 10,
            y: 0,
            width: max(0, exclusion.minX - islandRect.minX - 16),
            height: safeAreaTop
        )
    }

    /// Right notch wing rect in canvas-local coordinates (never overlapping `cameraExclusionRect`).
    public var rightWingRect: CGRect? {
        guard let exclusion = cameraExclusionRect,
              islandRect.maxX > exclusion.maxX else { return nil }
        return CGRect(
            x: exclusion.maxX + 6,
            y: 0,
            width: max(0, islandRect.maxX - exclusion.maxX - 16),
            height: safeAreaTop
        )
    }

    /// Integrated island body below the camera collar (`y = 0...safeAreaTop`) in canvas-local coordinates.
    public var bodyRect: CGRect {
        let top = mode == .notchFused ? safeAreaTop : 0
        return CGRect(
            x: islandRect.minX,
            y: top,
            width: islandRect.width,
            height: max(0, islandRect.maxY - top)
        )
    }

    public func containsInHoverZone(_ point: CGPoint, currentlyInside: Bool) -> Bool {
        guard point.x.isFinite, point.y.isFinite else { return false }
        if state == .dormant {
            return islandScreenRect.insetBy(dx: -4, dy: -2).contains(point)
        }
        return currentlyInside ? hoverCloseScreenRect.contains(point) : islandScreenRect.contains(point)
    }

    public func containsInDragMagnetZone(_ point: CGPoint, alreadyInside: Bool) -> Bool {
        Self.containsInDragMagnetZone(
            point,
            screenFrame: screenFrame,
            horizontalRange: magnetHorizontalRange,
            alreadyInside: alreadyInside
        )
    }

    public static func containsInDragMagnetZone(
        _ point: CGPoint,
        screenFrame: CGRect,
        horizontalRange: ClosedRange<CGFloat>,
        alreadyInside: Bool,
        enterDistance: CGFloat = IslandLayoutEngine.magnetEnterDistance,
        leaveDistance: CGFloat = IslandLayoutEngine.magnetLeaveDistance
    ) -> Bool {
        guard IslandScreenTop.isUsableRect(screenFrame),
              point.x.isFinite,
              point.y.isFinite,
              horizontalRange.contains(point.x),
              point.x >= screenFrame.minX,
              point.x <= screenFrame.maxX else {
            return false
        }
        let distanceFromTop = screenFrame.maxY - point.y
        let limit = alreadyInside ? max(enterDistance, leaveDistance) : enterDistance
        return distanceFromTop >= -1 && distanceFromTop <= limit
    }
}

/// Deterministic layout calculator anchoring Weave Island on any macOS display.
public enum IslandLayoutEngine {
    public static let earRadius: CGFloat = 10
    public static let canvasBleed: CGFloat = 24
    public static let maxBodyWidth: CGFloat = 520
    public static let maxCanvasHeight: CGFloat = 310
    public static let detachedTopOffset: CGFloat = 8
    public static let magnetHalfWidth: CGFloat = 230
    public static let magnetEnterDistance: CGFloat = 60
    public static let magnetLeaveDistance: CGFloat = 84

    public static func layout(
        state: IslandDisplayState,
        on screen: IslandScreenTop,
        forceDetached: Bool = false
    ) -> IslandLayout? {
        guard screen.isUsable else { return nil }
        let usableGap = forceDetached ? nil : screen.usableNotchGap
        let mode: IslandFusionMode = usableGap != nil ? .notchFused : .detachedCapsule
        let neck = usableGap?.height ?? 0
        let centerX = usableGap?.midX ?? screen.screenFrame.midX

        let rawCanvasWidth = maxBodyWidth + 2 * earRadius + 2 * canvasBleed
        let canvasWidth = ceil(min(rawCanvasWidth, screen.screenFrame.width))
        let canvasHeight = min(maxCanvasHeight, neck + 254 + canvasBleed)

        let canvasTop: CGFloat
        if mode == .notchFused {
            canvasTop = screen.screenFrame.maxY
        } else {
            let safeTopY = min(screen.visibleFrame.maxY, screen.screenFrame.maxY - screen.safeAreaTop)
            canvasTop = floor(safeTopY - detachedTopOffset)
        }

        let panelX = floor(
            min(
                max(centerX - canvasWidth / 2, screen.screenFrame.minX),
                screen.screenFrame.maxX - canvasWidth
            )
        )
        let panelY = floor(canvasTop - canvasHeight)
        let panelHeight = ceil(canvasTop) - panelY
        guard canvasWidth > 0, panelHeight > 0 else { return nil }
        let panelFrame = CGRect(x: panelX, y: panelY, width: canvasWidth, height: panelHeight)

        let spec = IslandSizeSpec.spec(
            for: state,
            gapWidth: usableGap?.width ?? 120,
            mode: mode
        )
        let islandWidth = min(spec.width, maxBodyWidth, canvasWidth - 2 * earRadius)
        let islandHeight: CGFloat
        if mode == .notchFused {
            islandHeight = neck + spec.belowNeckHeight
        } else {
            islandHeight = max(28, spec.belowNeckHeight + 12)
        }

        let localCenterX = centerX - panelFrame.minX
        let islandRect = CGRect(
            x: localCenterX - islandWidth / 2,
            y: 0,
            width: islandWidth,
            height: islandHeight
        )
        let ear = mode == .notchFused ? spec.earRadius : 0
        let bottomRadius = mode == .notchFused
            ? spec.bottomRadius
            : min(spec.bottomRadius, islandHeight / 2)

        let exclusion = usableGap.map { gap in
            CGRect(x: gap.minX - panelFrame.minX, y: 0, width: gap.width, height: gap.height)
        }

        var occludedLeft: CGFloat = 0
        var occludedRight: CGFloat = 0
        if mode == .notchFused {
            let outerMinX = panelFrame.minX + islandRect.minX - ear
            let outerMaxX = panelFrame.minX + islandRect.maxX + ear
            if let left = screen.auxLeft {
                occludedLeft = max(0, min(left.maxX, outerMaxX) - max(left.minX, outerMinX))
            }
            if let right = screen.auxRight {
                occludedRight = max(0, min(right.maxX, outerMaxX) - max(right.minX, outerMinX))
            }
        }

        let minMagnetX = max(screen.screenFrame.minX, centerX - magnetHalfWidth)
        let maxMagnetX = min(screen.screenFrame.maxX, centerX + magnetHalfWidth)
        let magnetRange = minMagnetX...max(minMagnetX, maxMagnetX)

        return IslandLayout(
            mode: mode,
            state: state,
            screenFrame: screen.screenFrame,
            panelFrame: panelFrame,
            islandRect: islandRect,
            cameraExclusionRect: exclusion,
            safeAreaTop: neck,
            earRadius: ear,
            bottomRadius: bottomRadius,
            occludedLeft: occludedLeft,
            occludedRight: occludedRight,
            magnetHorizontalRange: magnetRange
        )
    }
}
