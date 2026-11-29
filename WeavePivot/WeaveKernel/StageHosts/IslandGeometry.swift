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

/// Compartments inside expanded Weave Island (`WEAVE_ISLAND_SPEC` section 3.5).
public enum IslandCompartment: String, CaseIterable, Sendable, Equatable, Identifiable {
    /// Quick command launchpad (Clipboard, Capture, Paste to Desk, Hub, Mist).
    case hub
    /// Horizontal recent staging shelf with rich previews & outbound drag-and-drop.
    case shelf
    /// Live background tasks & Paste Queue controls (auto-badged when active).
    case activity

    public var id: String { rawValue }
}

/// Drop target zones during SIG-05 Dual-Zone Drop Dock (`WEAVE_ISLAND_SPEC` section 6.5).
public enum IslandDropZone: String, CaseIterable, Sendable, Equatable {
    /// Left 60%: Stage non-destructively onto Weave Desk (`收入织台`).
    case desk
    /// Right 40%: Hang directly onto Golden Weft (`挂上金纬`).
    case weft
}

/// Pure gesture recognizer for two-finger horizontal swipe compartment switching on `IslandPanel`.
/// Ignores momentum inertia, locks axis after 6 pt movement, yields to vertical/horizontal scroll views,
/// and triggers at most one compartment step per trackpad gesture.
public struct IslandSwipeCompartmentRecognizer: Sendable, Equatable {
    public enum AxisLock: Sendable, Equatable {
        case undecided
        case horizontalSwitch
        case passThrough
    }

    public private(set) var axisLock: AxisLock = .undecided
    public private(set) var accumX: CGFloat = 0
    public private(set) var accumY: CGFloat = 0
    public private(set) var consumed = false

    public static let axisLockThreshold: CGFloat = 6
    public static let switchTriggerThreshold: CGFloat = 36

    public init() {}

    public struct EventSample: Sendable, Equatable {
        public let isBeganOrMayBegin: Bool
        public let isEndedOrCancelled: Bool
        public let isMomentum: Bool
        public let hasPreciseDeltas: Bool
        public let deltaX: CGFloat
        public let deltaY: CGFloat
        public let isDirectionInverted: Bool
        public let isInsideHorizontalScrollable: Bool

        public init(
            isBeganOrMayBegin: Bool = false,
            isEndedOrCancelled: Bool = false,
            isMomentum: Bool = false,
            hasPreciseDeltas: Bool = true,
            deltaX: CGFloat = 0,
            deltaY: CGFloat = 0,
            isDirectionInverted: Bool = true,
            isInsideHorizontalScrollable: Bool = false
        ) {
            self.isBeganOrMayBegin = isBeganOrMayBegin
            self.isEndedOrCancelled = isEndedOrCancelled
            self.isMomentum = isMomentum
            self.hasPreciseDeltas = hasPreciseDeltas
            self.deltaX = deltaX
            self.deltaY = deltaY
            self.isDirectionInverted = isDirectionInverted
            self.isInsideHorizontalScrollable = isInsideHorizontalScrollable
        }
    }

    public enum Action: Sendable, Equatable {
        /// Forward the event normally to `super.sendEvent`.
        case passThrough
        /// Swallow the event while tracking a locked horizontal swipe.
        case swallow
        /// Trigger a compartment shift (`+1` next, `-1` previous) and swallow the event.
        case switchCompartment(Int)
    }

    public mutating func reset() {
        axisLock = .undecided
        accumX = 0
        accumY = 0
        consumed = false
    }

    public mutating func process(_ sample: EventSample) -> Action {
        if sample.isMomentum {
            // Never double-switch on trackpad inertia.
            return axisLock == .horizontalSwitch ? .swallow : .passThrough
        }

        if sample.isBeganOrMayBegin {
            reset()
            if !sample.hasPreciseDeltas || sample.isInsideHorizontalScrollable {
                axisLock = .passThrough
                return .passThrough
            }
        }

        if sample.isEndedOrCancelled {
            let wasHorizontal = axisLock == .horizontalSwitch
            reset()
            return wasHorizontal ? .swallow : .passThrough
        }

        guard sample.hasPreciseDeltas else {
            return .passThrough
        }

        if axisLock == .passThrough {
            return .passThrough
        }

        if consumed {
            return axisLock == .horizontalSwitch ? .swallow : .passThrough
        }

        accumX += sample.deltaX
        accumY += sample.deltaY

        if axisLock == .undecided {
            if hypot(accumX, accumY) < Self.axisLockThreshold {
                return .passThrough
            }
            if abs(accumY) * 1.4 >= abs(accumX) {
                axisLock = .passThrough
                return .passThrough
            }
            axisLock = .horizontalSwitch
        }

        if abs(accumX) >= Self.switchTriggerThreshold {
            consumed = true
            let rawStep = accumX < 0 ? 1 : -1
            let direction = sample.isDirectionInverted ? rawStep : -rawStep
            return .switchCompartment(direction)
        }

        return .swallow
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
        mode: IslandFusionMode,
        isDragMagnetActive: Bool = false,
        hasLiveDormantWings: Bool = false
    ) -> IslandSizeSpec {
        let notchEar = mode == .notchFused ? IslandLayoutEngine.earRadius : 0
        switch state {
        case .dormant:
            if hasLiveDormantWings {
                return IslandSizeSpec(
                    width: mode == .notchFused ? max(gapWidth + 104, 290) : 176,
                    belowNeckHeight: 0,
                    earRadius: mode == .notchFused ? 8 : 0,
                    bottomRadius: 12
                )
            }
            return IslandSizeSpec(
                width: mode == .notchFused ? gapWidth : 120,
                belowNeckHeight: 0,
                earRadius: 0,
                bottomRadius: 10
            )
        case .awake:
            if isDragMagnetActive {
                return IslandSizeSpec(
                    width: 468,
                    belowNeckHeight: mode == .notchFused ? 96 : 104,
                    earRadius: notchEar,
                    bottomRadius: 20
                )
            }
            return IslandSizeSpec(
                width: mode == .notchFused ? max(gapWidth + 104, 290) : 196,
                belowNeckHeight: mode == .notchFused ? 6 : 28,
                earRadius: mode == .notchFused ? 8 : 0,
                bottomRadius: 14
            )
        case .compact:
            return IslandSizeSpec(
                width: 488,
                belowNeckHeight: 46,
                earRadius: notchEar,
                bottomRadius: 18
            )
        case .result:
            return IslandSizeSpec(
                width: 468,
                belowNeckHeight: 46,
                earRadius: notchEar,
                bottomRadius: 18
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

    /// Split boundary between left Desk zone (60%) and right Weft zone (40%) in canvas-local X.
    public var dropDockSplitX: CGFloat {
        islandRect.minX + islandRect.width * 0.60
    }

    /// Resolves which Dual-Zone Drop Dock partition an AppKit bottom-left window point falls in,
    /// using a `+/- 6 pt` horizontal hysteresis deadband around `dropDockSplitX` to prevent flicker.
    /// Shared padding around `islandRect` / `islandScreenRect` used by both `dropZone(atWindowPoint:...)`
    /// and `updatePanelMousePassthrough` so the panel never intercepts a dead rim around the Drop Dock.
    public static let dropHitHorizontalPadding: CGFloat = 10
    public static let dropHitVerticalPadding: CGFloat = 8

    public var dropHitScreenRect: CGRect {
        islandScreenRect.insetBy(dx: -Self.dropHitHorizontalPadding, dy: -Self.dropHitVerticalPadding)
    }

    public func dropZone(
        atWindowPoint windowPoint: CGPoint,
        panelHeight: CGFloat? = nil,
        previousZone: IslandDropZone? = nil
    ) -> IslandDropZone? {
        guard windowPoint.x.isFinite, windowPoint.y.isFinite else { return nil }
        let height = panelHeight ?? panelFrame.height
        guard height > 0 else { return nil }
        let canvasPoint = CGPoint(x: windowPoint.x, y: height - windowPoint.y)
        let hitZone = islandRect.insetBy(dx: -Self.dropHitHorizontalPadding, dy: -Self.dropHitVerticalPadding)
        guard hitZone.contains(canvasPoint) else { return nil }
        let splitX = dropDockSplitX
        let hysteresis: CGFloat = 6
        if let previousZone {
            switch previousZone {
            case .desk:
                return canvasPoint.x > splitX + hysteresis ? .weft : .desk
            case .weft:
                return canvasPoint.x < splitX - hysteresis ? .desk : .weft
            }
        }
        return canvasPoint.x >= splitX ? .weft : .desk
    }

    /// Whether an AppKit screen-space point is inside the visible island silhouette (including ears).
    public func containsInteractivePoint(_ screenPoint: CGPoint) -> Bool {
        guard screenPoint.x.isFinite, screenPoint.y.isFinite else { return false }
        return islandScreenRect.insetBy(dx: -earRadius, dy: -2).contains(screenPoint)
    }

    /// Whether an AppKit screen-space point is directly over the dormant notch / pill trigger area
    /// (allowing single-click open without intercepting adjacent menu bar items or overlapping Weft).
    public func containsDormantClickPoint(_ screenPoint: CGPoint, isWeftVisible: Bool = false) -> Bool {
        guard screenPoint.x.isFinite, screenPoint.y.isFinite else { return false }
        if isWeftVisible {
            // On notchless displays the detached capsule sits inside the same below-menu-bar band as Weft;
            // yield mouse events completely to Weft while Weft is visible.
            guard mode == .notchFused else { return false }
            // On notched displays, restrict dormant clicks strictly above `safeAreaTop` (`WeaveWeftPanel.frame.maxY`)
            // using strict `>` so the seam pixel belongs exclusively to Weft and never fights Z-order.
            let notchBandMinY = screenFrame.maxY - safeAreaTop
            guard screenPoint.y > notchBandMinY else { return false }
            let notchRect: CGRect
            if let exclusion = cameraExclusionRect {
                notchRect = CGRect(
                    x: panelFrame.minX + exclusion.minX,
                    y: panelFrame.maxY - exclusion.maxY,
                    width: exclusion.width,
                    height: exclusion.height
                )
            } else {
                notchRect = islandScreenRect
            }
            return notchRect.insetBy(dx: -1.5, dy: 0).contains(screenPoint)
        }
        // Keep horizontal padding strictly within the visible gold rim (`<= 1.5 pt`) rather than
        // inflating the lower body by `earRadius`, so adjacent menu bar icons remain 100% clickable/right-clickable.
        let padX: CGFloat = mode == .notchFused ? 1.5 : 2
        let padBottom: CGFloat = mode == .notchFused ? 1.5 : 2
        let hitRect = CGRect(
            x: islandScreenRect.minX - padX,
            y: islandScreenRect.minY - padBottom,
            width: islandScreenRect.width + padX * 2,
            height: islandScreenRect.height + padBottom + 2
        )
        if hitRect.contains(screenPoint) {
            return true
        }
        // When live dormant wings flare concave top shoulders (`earRadius > 0`), accept clicks directly on
        // the visible top shoulder flare (`ISL-MT-03`) without inflating the lower body into menu bar items.
        if mode == .notchFused && earRadius > 0 {
            let shoulderMinY = screenFrame.maxY - earRadius
            if screenPoint.y >= shoulderMinY,
               screenPoint.y <= screenFrame.maxY + 2,
               screenPoint.x >= islandScreenRect.minX - earRadius,
               screenPoint.x <= islandScreenRect.maxX + earRadius {
                return true
            }
        }
        return false
    }

    public func containsInHoverZone(_ point: CGPoint, currentlyInside: Bool) -> Bool {
        guard point.x.isFinite, point.y.isFinite else { return false }
        if state == .dormant {
            // Apply modest exit hysteresis (5 pt) once already hovering the dormant notch so 1-2 px cursor
            // jitter along the rim does not cancel and restart the 150 ms hover wake timer.
            let padX: CGFloat = currentlyInside ? (mode == .notchFused ? 6 : 8) : (mode == .notchFused ? 2 : 4)
            let padBottom: CGFloat = currentlyInside ? (mode == .notchFused ? 6 : 8) : (mode == .notchFused ? 2 : 4)
            let hoverRect = CGRect(
                x: islandScreenRect.minX - padX,
                y: islandScreenRect.minY - padBottom,
                width: islandScreenRect.width + padX * 2,
                height: islandScreenRect.height + padBottom + 2
            )
            if hoverRect.contains(point) {
                return true
            }
            if mode == .notchFused && earRadius > 0 {
                let shoulderPad = currentlyInside ? padX : 0
                let shoulderMinY = screenFrame.maxY - earRadius - (currentlyInside ? padBottom : 0)
                if point.y >= shoulderMinY,
                   point.y <= screenFrame.maxY + 2,
                   point.x >= islandScreenRect.minX - earRadius - shoulderPad,
                   point.x <= islandScreenRect.maxX + earRadius + shoulderPad {
                    return true
                }
            }
            return false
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
        forceDetached: Bool = false,
        isDragMagnetActive: Bool = false,
        hasLiveDormantWings: Bool = false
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
            mode: mode,
            isDragMagnetActive: isDragMagnetActive,
            hasLiveDormantWings: hasLiveDormantWings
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
