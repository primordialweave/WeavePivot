import CoreGraphics
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveMediaUI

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

/// Drop target zones during SIG-05 Dual-Zone Drop Dock + optional Drop-to-Flow slots (`WEAVE_ISLAND_SPEC` section 6.5, `FLOW-P1-08`).
public enum IslandDropZone: Sendable, Equatable, Hashable {
    /// Upper-left 60%: Stage non-destructively onto Weave Desk (`收入织台`).
    case desk
    /// Upper-right 40%: Hang directly onto Golden Weft (`挂上金纬`).
    case weft
    /// Optional bottom strip slot (max 3 pinned workflows): Execute a Flow directly on dropped files.
    case flow(UUID)
}

/// Lightweight pinned Flow descriptor rendered on the Island Drop Dock strip (`FLOW-P1-08`).
public struct IslandDropFlowSlot: Identifiable, Sendable, Equatable, Hashable {
    public let id: UUID
    public let name: String
    public let iconName: String

    public init(id: UUID, name: String, iconName: String = "flow") {
        self.id = id
        self.name = name
        self.iconName = iconName
    }
}

/// Presentation sub-mode for `.result` state (`ADR-024`):
/// starts as a calm, slim Sneak Peek tag (or zero-drop inline wings) and blooms into the full 3-action strip on hover.
public enum IslandResultPresentation: String, Sendable, Equatable {
    case sneakPeekSlim
    case inlineWings
    case expandedActionStrip
}

/// Content metrics driving Elastic Fluid Sizing inside `.expanded` (`ADR-024`, `ADR-025`):
/// dynamically adapts both width and height to the active compartment's real content topology
/// (sleek compact Hub when 0 widgets enabled, multi-column Bento Hub when widgets enabled,
/// pure Weave Desk Shelf with filter bar, or plugin-declared elastic compartment bounds).
public enum IslandExpandedContentMetrics: Sendable, Equatable {
    /// Legacy full-canvas baseline (`520 x 248 pt`) preserved for default layout queries.
    case standard
    /// Modular Hub compartment (`ADR-025`): search bar + quick actions + optional Bento widget grid.
    case hubBento(IslandBentoGridSolution)
    /// Obsidian-Gold Bento & Smart Stack deck with a persistent search row (`ADR-030`).
    case modularBento(solution: IslandBentoGridSolution, hasWidgetDrawer: Bool = false)
    /// Pure Weave Desk Shelf compartment with optional kind-filter bar.
    case shelf(itemCount: Int, hasFilterBar: Bool = true)
    case activity(taskCount: Int, hasActiveQueue: Bool)
    case search(hitCount: Int)
    /// Dedicated top-wing plugin compartment with elastic width & height bounds (`ADR-025`).
    case plugin(preferredWidth: CGFloat, preferredHeight: CGFloat)

    static let notchDividerHeight: CGFloat = 10
    static let detachedHeaderHeight: CGFloat = 36
    static let searchSpacingBefore: CGFloat = 8
    static let searchSpacingAfter: CGFloat = 6
    static let bodyPaddingBefore: CGFloat = 4
    static let bodyPaddingAfter: CGFloat = 14
    /// Unclipped internal top/bottom breathing gutters inside Hub's `ScrollView` so edit-mode
    /// corner badges (`-` / `2×2` at `y = -4` + jiggle) and Smart Stack under-lips (`y = +4`)
    /// are never sliced by the scroll viewport or crowded against the Island's bottom rim.
    static let bentoTopGutter: CGFloat = 8
    static let bentoBottomGutter: CGFloat = 6
    static let shelfCardStripHeight: CGFloat = 142
    static let shelfFilterHeight: CGFloat = 23
    static let activityRowHeight: CGFloat = 50
    static let activityRowSpacing: CGFloat = 6
    static let searchRowHeight: CGFloat = 32
    static let searchRowSpacing: CGFloat = 4
    static let widgetDrawerHeight: CGFloat = 384
    static let widgetDrawerGap: CGFloat = 10

    static func chromeHeight(for mode: IslandFusionMode, includesSearchField: Bool = true) -> CGFloat {
        let headerHeight = mode == .notchFused ? notchDividerHeight : detachedHeaderHeight
        // JadeSearchCapsule's minimum height is 35 pt.
        let searchHeight: CGFloat = includesSearchField ? (searchSpacingBefore + 35 + searchSpacingAfter) : 0
        return headerHeight + searchHeight + bodyPaddingBefore + bodyPaddingAfter
    }

    static func activityViewportHeight(taskCount: Int) -> CGFloat {
        let visibleRows = max(0, min(2, taskCount))
        return CGFloat(visibleRows) * activityRowHeight + CGFloat(max(0, visibleRows - 1)) * activityRowSpacing
    }

    /// Backward-compatible constructor mapping legacy empty vs populated Hub sizing onto elastic Bento metrics.
    public static func hub(hasShelfItems: Bool) -> IslandExpandedContentMetrics {
        guard hasShelfItems else { return .hubBento(.empty) }
        return .hubBento(
            IslandBentoGridSolution(
                placements: [
                    IslandBentoPlacedWidget(
                        placement: IslandWidgetPlacementConfig(widgetID: "compat.row", pluginID: "builtin", enabled: true, size: .wide2x1),
                        column: 0,
                        row: 0,
                        columnSpan: 2,
                        rowSpan: 1
                    )
                ],
                usedColumns: 2,
                usedRows: 1,
                columnBudget: 2,
                occupiedCells: 2,
                suggestedBodyWidth: 436,
                gridHeight: 84
            )
        )
    }

    public var targetWidth: CGFloat {
        switch self {
        case .standard:
            return IslandLayoutEngine.maxBodyWidth
        case .shelf:
            return 584
        case .hubBento(let solution):
            return CGFloat(solution.suggestedBodyWidth)
        case .modularBento(let solution, let hasWidgetDrawer):
            // Reserve enough right-collar width on a 185 pt hardware notch to show all built-in + plugin
            // compartment icons alongside Hub's 2-button utility cluster without clipping, while letting
            // isotropic `.compact` / `.standard` / `.spacious` 1:1 square decks scale cleanly (`554 / 608 / 656 pt`).
            let base = CGFloat(solution.isEmpty ? 608.0 : max(554.0, solution.suggestedBodyWidth))
            return hasWidgetDrawer ? max(612, base) : base
        case .search:
            return 584
        case .activity:
            return 584
        case .plugin(let preferredWidth, _):
            return min(IslandLayoutEngine.maxElasticBodyWidth, max(Self.minPluginCompartmentWidth, preferredWidth))
        }
    }

    /// Content-adaptive lower bound for standalone plugin compartments (`ADR-025`).
    /// Detached screens can shrink all the way down to `448 pt`; notched displays additionally apply
    /// the exact physical collar floor (`gap.width + 324`) in `IslandLayoutEngine.layout`.
    public static let minPluginCompartmentWidth: CGFloat = 448

    public var belowNeckHeight: CGFloat {
        switch self {
        case .standard:
            return 256
        case .hubBento(let solution):
            // Sleek iPhone-proportioned Hub: 102 pt compact header (search + quick tiles),
            // expanding horizontally up to 4 cols × max 2 rows (194 pt for 1 row, 286 pt for 2 rows).
            let baseChrome: CGFloat = 102
            if solution.isEmpty {
                return baseChrome
            }
            let gridGap: CGFloat = 8
            let raw = baseChrome + gridGap + CGFloat(solution.gridHeight)
            return min(IslandLayoutEngine.maxElasticBodyHeight, max(baseChrome, raw))
        case .modularBento(let solution, _):
            let deckHeight = (solution.isEmpty ? 62 : CGFloat(solution.gridHeight))
                + Self.bentoTopGutter
                + Self.bentoBottomGutter
            return Self.chromeHeight(for: .notchFused) + deckHeight
        case .shelf(let itemCount, let hasFilterBar):
            let filterHeight = hasFilterBar ? Self.shelfFilterHeight + 8 : 0
            let bodyHeight = itemCount > 0 ? Self.shelfCardStripHeight : (hasFilterBar ? 58 : 48)
            return Self.chromeHeight(for: .notchFused) + filterHeight + bodyHeight
        case .activity(let taskCount, _):
            let taskHeight = taskCount > 0 ? Self.activityViewportHeight(taskCount: taskCount) : 44
            return Self.chromeHeight(for: .notchFused) + 42 + 8 + taskHeight
        case .search(let hitCount):
            let visibleRows = min(max(0, hitCount), 6)
            let resultHeight = visibleRows == 0 ? 30 :
                CGFloat(visibleRows) * Self.searchRowHeight + CGFloat(visibleRows - 1) * Self.searchRowSpacing
            return Self.chromeHeight(for: .notchFused) + resultHeight
        case .plugin(_, let preferredHeight):
            return Self.chromeHeight(for: .notchFused, includesSearchField: false) + max(1, preferredHeight)
        }
    }

    /// Height reserved below `NotchIslandShape` inside the same transparent `IslandPanel`
    /// for detached editing cards (such as the two-tier plugin widget gallery).
    public var belowIslandAccessoryHeight: CGFloat {
        switch self {
        case .modularBento(_, let hasWidgetDrawer) where hasWidgetDrawer:
            return Self.widgetDrawerGap + Self.widgetDrawerHeight
        default:
            return 0
        }
    }

    var usesAdaptiveExpandedChrome: Bool {
        switch self {
        case .standard, .hubBento: return false
        case .modularBento, .shelf, .activity, .search, .plugin: return true
        }
    }

    /// True when this compartment requests an elastic canvas wider or taller than the legacy fixed baseline.
    public var requestsElasticExpansion: Bool {
        switch self {
        case .hubBento(let solution):
            return !solution.isEmpty
        case .modularBento, .plugin, .shelf, .activity, .search:
            return true
        case .standard:
            return false
        }
    }
}

/// Pure vertical two-finger trackpad gesture recognizer for interactive pull-to-expand and push-to-dismiss (`ADR-024`).
/// Ignores trackpad inertia (`isMomentum`), locks axis after 6 pt movement so horizontal swipes and
/// vertical scroll views remain conflict-free, and emits continuous progress for rubber-band physics.
public struct IslandVerticalPullRecognizer: Sendable, Equatable {
    public enum AxisLock: Sendable, Equatable {
        case undecided
        case verticalGesture
        case passThrough
    }

    public struct EventSample: Sendable, Equatable {
        public let isBeganOrMayBegin: Bool
        public let isEndedOrCancelled: Bool
        public let isMomentum: Bool
        public let hasPreciseDeltas: Bool
        public let deltaX: CGFloat
        public let deltaY: CGFloat
        public let isDirectionInverted: Bool
        public let isInsideVerticalScrollable: Bool
        public let timestamp: TimeInterval

        public init(
            isBeganOrMayBegin: Bool = false,
            isEndedOrCancelled: Bool = false,
            isMomentum: Bool = false,
            hasPreciseDeltas: Bool = true,
            deltaX: CGFloat = 0,
            deltaY: CGFloat = 0,
            isDirectionInverted: Bool = true,
            isInsideVerticalScrollable: Bool = false,
            timestamp: TimeInterval = 0
        ) {
            self.isBeganOrMayBegin = isBeganOrMayBegin
            self.isEndedOrCancelled = isEndedOrCancelled
            self.isMomentum = isMomentum
            self.hasPreciseDeltas = hasPreciseDeltas
            self.deltaX = deltaX
            self.deltaY = deltaY
            self.isDirectionInverted = isDirectionInverted
            self.isInsideVerticalScrollable = isInsideVerticalScrollable
            self.timestamp = timestamp
        }
    }

    public enum Action: Sendable, Equatable {
        case passThrough
        /// Continuous rubber-band pull progress while pulling down from dormant/awake/compact.
        case pulling(progress: CGFloat, rawDistance: CGFloat, crossedThreshold: Bool)
        /// Continuous rubber-band push progress while pushing up from compact/expanded.
        case pushing(progress: CGFloat, rawDistance: CGFloat, crossedThreshold: Bool)
        /// User released past open threshold (`expanded == true` when pulled past deep threshold).
        case commitOpen(expanded: Bool)
        /// User released past upward dismiss threshold.
        case commitDismiss
        /// User released before reaching threshold; spring back to resting geometry.
        case cancel
    }

    public static let axisLockThreshold: CGFloat = 6
    public static let openCompactThreshold: CGFloat = 34
    public static let openCompactProjectedThreshold: CGFloat = 56
    public static let openExpandedThreshold: CGFloat = 86
    public static let openExpandedProjectedThreshold: CGFloat = 118
    /// Mid-gesture direct breach threshold (`pt`): pulling beyond this without lifting immediately commits `.expanded` with C¹ velocity.
    public static let directOpenExpandedThreshold: CGFloat = 116
    public static let dismissThreshold: CGFloat = 36
    public static let dismissProjectedThreshold: CGFloat = 58
    /// Mid-gesture direct breach threshold (`pt`): pushing upward beyond this without lifting immediately dismisses with C¹ velocity.
    public static let directDismissThreshold: CGFloat = 64

    public private(set) var axisLock: AxisLock = .undecided
    public private(set) var accumX: CGFloat = 0
    public private(set) var accumFingerY: CGFloat = 0
    public private(set) var crossedPrimaryThreshold = false
    public private(set) var crossedDeepThreshold = false
    public private(set) var consumed = false
    public private(set) var trackingCollapsedPull = true
    /// Filtered vertical release velocity in `pt/s` (`+` downward pull, `-` upward push) for C¹ spring handoff.
    public private(set) var lastReleaseVelocity: CGFloat = 0
    private var velocityTracker = MotionVelocityTracker()

    public init() {}

    public mutating func reset() {
        axisLock = .undecided
        accumX = 0
        accumFingerY = 0
        crossedPrimaryThreshold = false
        crossedDeepThreshold = false
        consumed = false
        velocityTracker.reset()
    }

    /// Processes a scroll-wheel trackpad sample with timestamped velocity projection (`MOTION_STANDARD V2.0`).
    /// - Parameter isCollapsed: `true` when starting from `dormant`/`awake` (pull down opens);
    ///   `false` when starting from `compact`/`expanded`/`result` (push up dismisses, or pull down from `compact` expands).
    /// - Parameter allowsExpandFurther: `true` in `compact` so pulling down expands to `expanded`.
    public mutating func process(
        _ sample: EventSample,
        isCollapsed: Bool,
        allowsExpandFurther: Bool = false
    ) -> Action {
        if sample.isMomentum {
            if axisLock == .verticalGesture {
                if consumed {
                    reset()
                    return .passThrough
                }
                let releaseAction = resolveReleaseAction(
                    at: sample.timestamp,
                    allowsExpandFurther: allowsExpandFurther
                )
                reset()
                return releaseAction
            }
            return .passThrough
        }

        if sample.isBeganOrMayBegin {
            reset()
            lastReleaseVelocity = 0
            trackingCollapsedPull = isCollapsed
            if !sample.hasPreciseDeltas || sample.isInsideVerticalScrollable {
                axisLock = .passThrough
                return .passThrough
            }
        }

        if sample.isEndedOrCancelled {
            let wasConsumed = consumed
            defer { reset() }
            guard axisLock == .verticalGesture, !wasConsumed else { return .passThrough }
            return resolveReleaseAction(at: sample.timestamp, allowsExpandFurther: allowsExpandFurther)
        }

        guard sample.hasPreciseDeltas, axisLock != .passThrough else {
            return .passThrough
        }
        if consumed {
            return .passThrough
        }

        // Convert AppKit scroll delta into physical finger travel (+Y = downward pull, -Y = upward push).
        let fingerDeltaY = sample.isDirectionInverted ? sample.deltaY : -sample.deltaY
        accumX += sample.deltaX
        accumFingerY += fingerDeltaY
        velocityTracker.record(delta: fingerDeltaY, timestamp: sample.timestamp)

        if axisLock == .undecided {
            if hypot(accumX, accumFingerY) < Self.axisLockThreshold {
                return .passThrough
            }
            if abs(accumX) * 1.35 >= abs(accumFingerY) {
                axisLock = .passThrough
                return .passThrough
            }
            // Only lock when pulling in an actionable direction for the current state.
            if isCollapsed && accumFingerY <= 0 {
                axisLock = .passThrough
                return .passThrough
            }
            if !isCollapsed && !allowsExpandFurther && accumFingerY >= 0 {
                axisLock = .passThrough
                return .passThrough
            }
            trackingCollapsedPull = isCollapsed
            axisLock = .verticalGesture
        }

        if trackingCollapsedPull || (allowsExpandFurther && accumFingerY > 0) {
            let pullDist = max(0, accumFingerY)
            if sample.timestamp > 0 && pullDist >= Self.directOpenExpandedThreshold {
                consumed = true
                lastReleaseVelocity = velocityTracker.velocity(at: sample.timestamp)
                return .commitOpen(expanded: true)
            }
            let progress = pullDist / Self.openCompactThreshold
            let newlyCrossedPrimary = !crossedPrimaryThreshold && pullDist >= Self.openCompactThreshold
            let newlyCrossedDeep = trackingCollapsedPull && !crossedDeepThreshold && pullDist >= Self.openExpandedThreshold
            if pullDist >= Self.openCompactThreshold { crossedPrimaryThreshold = true }
            if pullDist >= Self.openExpandedThreshold { crossedDeepThreshold = true }
            return .pulling(
                progress: progress,
                rawDistance: pullDist,
                crossedThreshold: newlyCrossedPrimary || newlyCrossedDeep
            )
        } else {
            let pushDist = max(0, -accumFingerY)
            if sample.timestamp > 0 && pushDist >= Self.directDismissThreshold {
                consumed = true
                lastReleaseVelocity = velocityTracker.velocity(at: sample.timestamp)
                return .commitDismiss
            }
            let progress = pushDist / Self.dismissThreshold
            let newlyCrossed = !crossedPrimaryThreshold && pushDist >= Self.dismissThreshold
            if pushDist >= Self.dismissThreshold { crossedPrimaryThreshold = true }
            return .pushing(
                progress: progress,
                rawDistance: pushDist,
                crossedThreshold: newlyCrossed
            )
        }
    }

    private mutating func resolveReleaseAction(
        at releaseTimestamp: TimeInterval,
        allowsExpandFurther: Bool
    ) -> Action {
        let velocity = velocityTracker.velocity(at: releaseTimestamp)
        lastReleaseVelocity = velocity
        let projectedY = MotionVelocityTracker.project(distance: accumFingerY, velocity: velocity)
        if trackingCollapsedPull {
            if accumFingerY >= Self.openExpandedThreshold
                || (accumFingerY >= 24 && projectedY >= Self.openExpandedProjectedThreshold) {
                return .commitOpen(expanded: true)
            }
            if accumFingerY >= Self.openCompactThreshold
                || (accumFingerY >= 12 && projectedY >= Self.openCompactProjectedThreshold) {
                return .commitOpen(expanded: false)
            }
            return .cancel
        } else {
            if -accumFingerY >= Self.dismissThreshold
                || (-accumFingerY >= 12 && -projectedY >= Self.dismissProjectedThreshold) {
                return .commitDismiss
            }
            if allowsExpandFurther
                && (accumFingerY >= Self.openCompactThreshold
                    || (accumFingerY >= 12 && projectedY >= Self.openCompactProjectedThreshold)) {
                return .commitOpen(expanded: true)
            }
            return .cancel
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

/// Dormant transient Live Activity presentation footprint (`ADR-034`).
public enum IslandDormantTransientPulseMode: Sendable, Equatable {
    /// Standard dormant notch / live-wing footprint.
    case none
    /// Widened top collar wings accommodating a live progress bar + numeric readout (Volume / Charging / Active Download).
    case wingHUD
    /// Below-notch clickable Obsidian Gold action banner (e.g. completed Download: Open / Reveal in Finder / Collect to Desk).
    case actionBanner
    /// Below-notch sculpted Obsidian Gold Bluetooth headset battery & charging card (`ADR-036`).
    case headsetCard
    /// Below-notch sculpted Obsidian Gold AI Coding Agent approval / completion card (`ADR-038`).
    case agentCard
}

/// Target island geometry across all 6 states per WEAVE_ISLAND_SPEC section 3 & ADR-024 Dynamic Fluid Sizing.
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
        hasLiveDormantWings: Bool = false,
        hasResidentCompanion: Bool = false,
        usesWukongSymmetricWings: Bool? = nil,
        isPointerHoveringDormant: Bool = false,
        isWeftVisible: Bool = false,
        transientPulseMode: IslandDormantTransientPulseMode = .none,
        hasFlowDropSlots: Bool = false,
        expandedContent: IslandExpandedContentMetrics = .standard,
        resultPresentation: IslandResultPresentation = .expandedActionStrip,
        cornerSoftness: CornerSoftness = .warm,
        sizePreset: IslandSizePreset = .standard,
        detachedStyle: DetachedIslandStyle = .floatingPill
    ) -> IslandSizeSpec {
        let isTopDocked = mode == .notchFused || detachedStyle == .topDockedNotch
        _ = usesWukongSymmetricWings
        let notchEar = isTopDocked ? IslandLayoutEngine.earRadius : 0
        let detachedHeaderHeight = mode == .detachedCapsule ? IslandExpandedContentMetrics.detachedHeaderHeight : 0
        let cornerScale = CGFloat(cornerSoftness.radiusMultiplier)
        let widthScale = CGFloat(sizePreset.widthScale)
        func scaledRadius(_ base: CGFloat) -> CGFloat {
            (base * cornerScale).rounded()
        }
        func scaledWidth(_ base: CGFloat, minWidth: CGFloat = 280) -> CGFloat {
            max(minWidth, (base * widthScale).rounded())
        }

        switch state {
        case .dormant:
            let compactSymmetricWidth: CGFloat = mode == .notchFused ? max(gapWidth + 100, 286) : 132
            if transientPulseMode == .headsetCard && !isWeftVisible {
                return IslandSizeSpec(
                    width: mode == .notchFused ? max(gapWidth + 190, 380) : 360,
                    belowNeckHeight: mode == .notchFused ? 174 : 192,
                    earRadius: isTopDocked ? 10 : 0,
                    bottomRadius: scaledRadius(22)
                )
            }
            if transientPulseMode == .agentCard && !isWeftVisible {
                return IslandSizeSpec(
                    width: mode == .notchFused ? max(gapWidth + 236, 424) : 396,
                    belowNeckHeight: mode == .notchFused ? 114 : 132,
                    earRadius: isTopDocked ? 10 : 0,
                    bottomRadius: scaledRadius(20)
                )
            }
            if transientPulseMode == .actionBanner && !isWeftVisible {
                return IslandSizeSpec(
                    width: mode == .notchFused ? max(gapWidth + 228, 416) : 376,
                    belowNeckHeight: mode == .notchFused ? 44 : 62,
                    earRadius: isTopDocked ? 9 : 0,
                    bottomRadius: scaledRadius(16)
                )
            }
            if transientPulseMode == .wingHUD && !isWeftVisible {
                return IslandSizeSpec(
                    width: compactSymmetricWidth,
                    belowNeckHeight: mode == .notchFused ? 18 : 42,
                    earRadius: isTopDocked ? 8 : 0,
                    bottomRadius: 13
                )
            }
            if isPointerHoveringDormant || hasLiveDormantWings {
                return IslandSizeSpec(
                    width: compactSymmetricWidth,
                    belowNeckHeight: 0,
                    earRadius: isTopDocked ? 8 : 0,
                    bottomRadius: 12
                )
            }
            if mode == .detachedCapsule {
                switch detachedStyle {
                case .floatingPill:
                    return IslandSizeSpec(width: 120, belowNeckHeight: 0, earRadius: 0, bottomRadius: 10)
                case .autoHideThread:
                    return IslandSizeSpec(width: 88, belowNeckHeight: 0, earRadius: 0, bottomRadius: 2)
                case .topDockedNotch:
                    return IslandSizeSpec(width: 148, belowNeckHeight: 0, earRadius: 8, bottomRadius: 11)
                }
            }
            return IslandSizeSpec(
                width: gapWidth,
                belowNeckHeight: 0,
                earRadius: 0,
                bottomRadius: 10
            )
        case .awake:
            if isDragMagnetActive {
                let flowStripExtra: CGFloat = hasFlowDropSlots ? 48 : 0
                return IslandSizeSpec(
                    width: scaledWidth(544, minWidth: 468),
                    belowNeckHeight: (mode == .notchFused ? 114 : 122) + detachedHeaderHeight + flowStripExtra,
                    earRadius: notchEar,
                    bottomRadius: scaledRadius(22)
                )
            }
            return IslandSizeSpec(
                width: mode == .notchFused ? max(gapWidth + 204, 394) : 246,
                belowNeckHeight: mode == .notchFused ? 8 : 30,
                earRadius: isTopDocked ? 9 : 0,
                bottomRadius: scaledRadius(15)
            )
        case .compact:
            return IslandSizeSpec(
                width: scaledWidth(540, minWidth: 460),
                belowNeckHeight: 54 + detachedHeaderHeight,
                earRadius: notchEar,
                bottomRadius: scaledRadius(20)
            )
        case .result:
            switch resultPresentation {
            case .inlineWings:
                return IslandSizeSpec(
                    width: mode == .notchFused ? max(gapWidth + 196, 384) : 284 + IslandLayout.wukongCollarPillSize.width + IslandLayout.detachedCollarInset,
                    belowNeckHeight: mode == .notchFused ? 0 : 30,
                    earRadius: isTopDocked ? 8 : 0,
                    bottomRadius: scaledRadius(14)
                )
            case .sneakPeekSlim:
                return IslandSizeSpec(
                    width: scaledWidth(368, minWidth: 324),
                    belowNeckHeight: 38,
                    earRadius: notchEar,
                    bottomRadius: scaledRadius(17)
                )
            case .expandedActionStrip:
                return IslandSizeSpec(
                    width: scaledWidth(504, minWidth: 436),
                    belowNeckHeight: 52,
                    earRadius: notchEar,
                    bottomRadius: scaledRadius(20)
                )
            }
        case .expanded:
            let expandedWidth: CGFloat
            if case .modularBento = expandedContent {
                // `modularBento` already scales isotropically (both width and height) via `IslandBentoGridSolver`
                // for `.compact` / `.standard` / `.spacious`, so never multiply by `sizePreset.widthScale` twice.
                expandedWidth = expandedContent.targetWidth
            } else if case .plugin = expandedContent {
                // Dedicated plugin compartments declare and measure their required content width;
                // never squeeze them below `targetWidth` under the `.compact` preset while still
                // permitting `.spacious` to grant extra breathing room (clamped by display limits).
                expandedWidth = max(
                    expandedContent.targetWidth,
                    scaledWidth(expandedContent.targetWidth, minWidth: 380)
                )
            } else {
                expandedWidth = scaledWidth(expandedContent.targetWidth, minWidth: 380)
            }
            return IslandSizeSpec(
                width: expandedWidth,
                belowNeckHeight: expandedContent.belowNeckHeight,
                earRadius: notchEar,
                bottomRadius: scaledRadius(32)
            )
        case .error:
            return IslandSizeSpec(
                width: scaledWidth(528, minWidth: 452),
                belowNeckHeight: 132 + detachedHeaderHeight,
                earRadius: notchEar,
                bottomRadius: scaledRadius(22)
            )
        }
    }
}

/// Resolved window-local and screen-global geometry for one display and island state.
public struct IslandLayout: Sendable, Equatable {
    public let mode: IslandFusionMode
    public let isTopDocked: Bool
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
    /// Standalone left-of-notch Wukong companion perch rect in canvas-local coordinates when `.dormant` has no wings (`ADR-030` V4.4).
    /// `nil` once dual wings expand (hover / Weft / live wings) or in open states because Wukong vaults inside `leftWingRect`.
    public let externalCompanionRect: CGRect?
    /// Optional detached accessory card rect positioned directly below `islandRect` inside `panelFrame`
    /// (used for the two-tier plugin widget gallery while editing Bento widgets).
    public let belowAccessoryRect: CGRect?

    public static let wukongCollarPillSize = CGSize(width: 40, height: 28)
    public static let wukongExternalGap: CGFloat = 9

    public init(
        mode: IslandFusionMode,
        isTopDocked: Bool,
        state: IslandDisplayState,
        screenFrame: CGRect,
        panelFrame: CGRect,
        islandRect: CGRect,
        cameraExclusionRect: CGRect?,
        safeAreaTop: CGFloat,
        earRadius: CGFloat,
        bottomRadius: CGFloat,
        occludedLeft: CGFloat,
        occludedRight: CGFloat,
        magnetHorizontalRange: ClosedRange<CGFloat>,
        externalCompanionRect: CGRect? = nil,
        belowAccessoryRect: CGRect? = nil
    ) {
        self.mode = mode
        self.isTopDocked = isTopDocked
        self.state = state
        self.screenFrame = screenFrame
        self.panelFrame = panelFrame
        self.islandRect = islandRect
        self.cameraExclusionRect = cameraExclusionRect
        self.safeAreaTop = safeAreaTop
        self.earRadius = earRadius
        self.bottomRadius = bottomRadius
        self.occludedLeft = occludedLeft
        self.occludedRight = occludedRight
        self.magnetHorizontalRange = magnetHorizontalRange
        self.externalCompanionRect = externalCompanionRect
        self.belowAccessoryRect = belowAccessoryRect
    }

    /// Detached below-Island accessory card frame in AppKit screen coordinates (`nil` when closed).
    public var belowAccessoryScreenRect: CGRect? {
        guard let rect = belowAccessoryRect else { return nil }
        return CGRect(
            x: panelFrame.minX + rect.minX,
            y: panelFrame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Standalone left-of-notch Wukong perch frame in AppKit screen coordinates (`nil` when Wukong is inside `islandRect` or disabled).
    public var externalCompanionScreenRect: CGRect? {
        guard let rect = externalCompanionRect else { return nil }
        return CGRect(
            x: panelFrame.minX + rect.minX,
            y: panelFrame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Resolved canvas-local `40 × 28 pt` rect for the unified unclipped Wukong collar capsule (`ADR-030` V4.4):
    /// - In wingless `.dormant`, returns `externalCompanionRect` (`9 pt` left of the physical notch at menu-bar height).
    /// - Once dual wings expand (hover / Golden Weft / live wings) or the Island opens, returns the leading slot inside `leftWingRect`.
    public func wukongCollarPillRect(hasDormantCollar: Bool) -> CGRect? {
        if let externalCompanionRect {
            return externalCompanionRect
        }
        guard state != .dormant || hasDormantCollar else { return nil }
        // In notch-fused `.dormant`, never place Wukong inside the hardware camera cutout when wings are not expanded.
        if mode == .notchFused && state == .dormant && leftWingRect == nil {
            return nil
        }
        let size = Self.wukongCollarPillSize
        let leading = mode == .notchFused ? (state == .dormant ? 6.0 : 14.0) : Self.detachedCollarInset
        let height = mode == .notchFused ? max(32, safeAreaTop) : detachedCollarHeight
        return CGRect(
            x: islandRect.minX + leading,
            y: islandRect.minY + max(0, (height - size.height) / 2),
            width: size.width, height: size.height
        )
    }

    static let detachedCollarInset: CGFloat = 12

    /// A compact result shares its single row with the avatar. Input, drops, errors, and actionable dormant pulse banners have a separate header.
    var detachedCollarHeight: CGFloat {
        switch state {
        case .dormant:
            islandRect.height > 40 ? min(islandRect.height, IslandExpandedContentMetrics.detachedHeaderHeight) : islandRect.height
        case .result: islandRect.height
        case .awake, .compact, .expanded, .error: min(islandRect.height, IslandExpandedContentMetrics.detachedHeaderHeight)
        }
    }

    /// Below-collar interactive strip rect in AppKit screen coordinates when an actionable transient pulse banner is shown in `.dormant`.
    public var transientPulseActionStripScreenRect: CGRect? {
        guard state == .dormant else { return nil }
        let stripTop = mode == .notchFused ? safeAreaTop : detachedCollarHeight
        let stripHeight = islandRect.maxY - stripTop
        guard stripHeight >= 24 else { return nil }
        return CGRect(
            x: panelFrame.minX + islandRect.minX,
            y: panelFrame.maxY - islandRect.maxY,
            width: islandRect.width,
            height: stripHeight
        )
    }

    public func wukongCollarPillRect(
        showsWukong: Bool,
        isDragMagnetActive: Bool = false,
        hasDormantCollar: Bool = false,
        hasExpandedSearchQuery: Bool = false
    ) -> CGRect? {
        showsWukong ? wukongCollarPillRect(hasDormantCollar: hasDormantCollar) : nil
    }

    /// Island silhouette frame in AppKit screen coordinates.
    public var islandScreenRect: CGRect {
        CGRect(
            x: panelFrame.minX + islandRect.minX,
            y: panelFrame.maxY - islandRect.maxY,
            width: islandRect.width,
            height: islandRect.height
        )
    }

    /// Trailing Liquid Glass satellite pearl bounds in canvas-local coordinates (`ADR-024` Phase 3).
    /// Returns `nil` when `.expanded`, `.error`, drag-magnet active, or when trailing panel margin
    /// cannot fit the `28 pt` circular orb cleanly (zero clipping guaranteed).
    public func satelliteOrbRect(
        hasBadge: Bool,
        isDragMagnetActive: Bool = false,
        overrideIslandRect: CGRect? = nil
    ) -> CGRect? {
        guard hasBadge,
              !isDragMagnetActive,
              state != .expanded,
              state != .error else {
            return nil
        }
        let anchorIslandRect = overrideIslandRect ?? islandRect
        let diameter: CGFloat = 28
        let gap: CGFloat = 10
        let orbX = anchorIslandRect.maxX + gap
        guard orbX + diameter <= panelFrame.width - 4 else { return nil }
        let orbY: CGFloat
        if state == .dormant || state == .awake {
            if mode == .notchFused {
                orbY = max(2, (safeAreaTop - diameter) * 0.5)
            } else {
                orbY = max(2, anchorIslandRect.midY - diameter * 0.5)
            }
        } else {
            // `.compact` / `.result`: visually aligned with the lower interactive capsule band.
            let anchorMidY = mode == .notchFused
                ? max(safeAreaTop + 14, bodyRect.midY)
                : anchorIslandRect.midY
            orbY = max(2, min(panelFrame.height - diameter - 4, anchorMidY - diameter * 0.5))
        }
        return CGRect(x: orbX, y: orbY, width: diameter, height: diameter)
    }

    /// Trailing Liquid Glass satellite pearl frame in AppKit screen coordinates.
    public func satelliteOrbScreenRect(hasBadge: Bool, isDragMagnetActive: Bool = false) -> CGRect? {
        guard let rect = satelliteOrbRect(hasBadge: hasBadge, isDragMagnetActive: isDragMagnetActive) else {
            return nil
        }
        return CGRect(
            x: panelFrame.minX + rect.minX,
            y: panelFrame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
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
        let outerInset: CGFloat = state == .dormant ? 6 : 10
        let cameraGap: CGFloat = state == .dormant ? 4 : 6
        return CGRect(
            x: islandRect.minX + outerInset,
            y: 0,
            width: max(0, exclusion.minX - islandRect.minX - (outerInset + cameraGap)),
            height: safeAreaTop
        )
    }

    /// Right notch wing rect in canvas-local coordinates (never overlapping `cameraExclusionRect`).
    public var rightWingRect: CGRect? {
        guard let exclusion = cameraExclusionRect,
              islandRect.maxX > exclusion.maxX else { return nil }
        let outerInset: CGFloat = state == .dormant ? 6 : 10
        let cameraGap: CGFloat = state == .dormant ? 4 : 6
        return CGRect(
            x: exclusion.maxX + cameraGap,
            y: 0,
            width: max(0, islandRect.maxX - exclusion.maxX - (outerInset + cameraGap)),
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
        previousZone: IslandDropZone? = nil,
        flowSlotIDs: [UUID] = []
    ) -> IslandDropZone? {
        guard windowPoint.x.isFinite, windowPoint.y.isFinite else { return nil }
        let height = panelHeight ?? panelFrame.height
        guard height > 0 else { return nil }
        let canvasPoint = CGPoint(x: windowPoint.x, y: height - windowPoint.y)
        let hitZone = islandRect.insetBy(dx: -Self.dropHitHorizontalPadding, dy: -Self.dropHitVerticalPadding)
        guard hitZone.contains(canvasPoint) else { return nil }

        let slots = Array(flowSlotIDs.prefix(3))
        if !slots.isEmpty {
            let flowBandHeight: CGFloat = 48
            let flowSplitY = islandRect.maxY - flowBandHeight
            let verticalHysteresis: CGFloat = 4
            let wasInFlow: Bool = if case .flow = previousZone { true } else { false }
            let inFlowBand = wasInFlow
                ? canvasPoint.y >= flowSplitY - verticalHysteresis
                : canvasPoint.y >= flowSplitY + verticalHysteresis

            if inFlowBand {
                let innerMinX = islandRect.minX + 14
                let innerWidth = max(1, islandRect.width - 28)
                let slotWidth = innerWidth / CGFloat(slots.count)
                let rawIndex = Int(floor((canvasPoint.x - innerMinX) / slotWidth))
                let clampedIndex = min(max(rawIndex, 0), slots.count - 1)
                if case .flow(let prevID) = previousZone,
                   let prevIndex = slots.firstIndex(of: prevID),
                   prevIndex != clampedIndex {
                    let boundaryX = innerMinX + CGFloat(max(prevIndex, clampedIndex)) * slotWidth
                    if abs(canvasPoint.x - boundaryX) <= 4 {
                        return .flow(prevID)
                    }
                }
                return .flow(slots[clampedIndex])
            }
        }

        let splitX = dropDockSplitX
        let hysteresis: CGFloat = 6
        if let previousZone {
            switch previousZone {
            case .desk:
                return canvasPoint.x > splitX + hysteresis ? .weft : .desk
            case .weft:
                return canvasPoint.x < splitX - hysteresis ? .desk : .weft
            case .flow:
                return canvasPoint.x >= splitX ? .weft : .desk
            }
        }
        return canvasPoint.x >= splitX ? .weft : .desk
    }

    /// Whether an AppKit screen-space point is inside the visible island silhouette (including ears and detached below-Island accessory card).
    public func containsInteractivePoint(_ screenPoint: CGPoint) -> Bool {
        guard screenPoint.x.isFinite, screenPoint.y.isFinite else { return false }
        if islandScreenRect.insetBy(dx: -earRadius, dy: -2).contains(screenPoint) {
            return true
        }
        if let accessory = belowAccessoryScreenRect,
           accessory.insetBy(dx: -2, dy: -2).contains(screenPoint) {
            return true
        }
        return false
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
            if let companionScreen = externalCompanionScreenRect,
               companionScreen.insetBy(dx: -1.5, dy: 0).contains(screenPoint) {
                return true
            }
            return islandScreenRect.insetBy(dx: -1.5, dy: 0).contains(screenPoint)
        }
        // Keep horizontal padding strictly within the visible gold rim (`<= 1.5 pt`) rather than
        // inflating the lower body by `earRadius`, so adjacent menu bar icons remain 100% clickable/right-clickable.
        let padX: CGFloat = mode == .notchFused ? 1.5 : 2
        let padBottom: CGFloat = mode == .notchFused ? 1.5 : 2
        if let companionScreen = externalCompanionScreenRect,
           companionScreen.insetBy(dx: -padX, dy: -padBottom).contains(screenPoint) {
            return true
        }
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
            if let companionScreen = externalCompanionScreenRect {
                let companionHoverRect = CGRect(
                    x: companionScreen.minX - padX,
                    y: companionScreen.minY - padBottom,
                    width: companionScreen.width + padX * 2,
                    height: companionScreen.height + padBottom + 2
                )
                if companionHoverRect.contains(point) {
                    return true
                }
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
        if let accessory = belowAccessoryScreenRect {
            let accessoryZone = currentlyInside ? accessory.insetBy(dx: -12, dy: -12) : accessory
            if accessoryZone.contains(point) {
                return true
            }
        }
        return currentlyInside ? hoverCloseScreenRect.contains(point) : islandScreenRect.contains(point)
    }

    /// Whether a screen-space pointer point can initiate a two-finger vertical pull-down gesture
    /// from `.dormant`/`.awake` (including while Golden Weft is expanded on hover).
    /// Matches the physical notch + its immediate golden hover rim strictly above Golden Weft cards,
    /// and on notchless displays covers the detached capsule hover zone (Weft cards remain isolated
    /// by `WeaveWeftPanel` event ownership).
    public func containsDormantVerticalPullPoint(
        _ screenPoint: CGPoint,
        currentlyInsideHover: Bool,
        isWeftVisible: Bool
    ) -> Bool {
        guard screenPoint.x.isFinite, screenPoint.y.isFinite else { return false }
        if containsDormantClickPoint(screenPoint, isWeftVisible: isWeftVisible) {
            return true
        }
        guard containsInHoverZone(screenPoint, currentlyInside: currentlyInsideHover) else {
            return false
        }
        if mode == .notchFused && isWeftVisible {
            // Stay strictly above Golden Weft cards/cord while covering the notch bottom rim where
            // users naturally park the visible cursor tip after hover-opening Golden Weft.
            let minPullY = screenFrame.maxY - safeAreaTop - 8
            return screenPoint.y >= minPullY
        }
        return true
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
    public static let maxBodyWidth: CGFloat = 568
    public static let maxSpaciousBodyWidth: CGFloat = 648
    /// Bounded elastic ceiling for enlarged `4 × 2` horizontal Bento & dedicated plugin compartments (`ADR-025`, `ADR-030`).
    public static let maxElasticBodyWidth: CGFloat = 696
    public static let maxElasticBodyHeight: CGFloat = 448
    public static let maxCanvasHeight: CGFloat = 476
    public static let detachedTopOffset: CGFloat = 8
    public static let magnetHalfWidth: CGFloat = 250
    public static let magnetEnterDistance: CGFloat = 60
    public static let magnetLeaveDistance: CGFloat = 84

    /// Screen-percentage-clamped elastic width ceiling (`<= min(696 pt, 52% screen width)`).
    public static func maxElasticWidth(for screen: IslandScreenTop) -> CGFloat {
        max(maxBodyWidth, min(maxElasticBodyWidth, floor(screen.screenFrame.width * 0.52)))
    }

    /// Screen-percentage-clamped elastic below-neck height ceiling (`<= min(448 pt, 44% visible height)`).
    public static func maxElasticBelowNeckHeight(for screen: IslandScreenTop) -> CGFloat {
        max(268, min(maxElasticBodyHeight, floor(screen.visibleFrame.height * 0.44)))
    }

    public static func layout(
        state: IslandDisplayState,
        on screen: IslandScreenTop,
        forceDetached: Bool = false,
        isDragMagnetActive: Bool = false,
        hasLiveDormantWings: Bool = false,
        hasResidentCompanion: Bool = false,
        usesWukongSymmetricWings: Bool? = nil,
        isPointerHoveringDormant: Bool = false,
        isWeftVisible: Bool = false,
        transientPulseMode: IslandDormantTransientPulseMode = .none,
        hasFlowDropSlots: Bool = false,
        detachedPosition: DetachedCapsulePosition = .center,
        expandedContent: IslandExpandedContentMetrics = .standard,
        resultPresentation: IslandResultPresentation = .expandedActionStrip,
        cornerSoftness: CornerSoftness = .warm,
        sizePreset: IslandSizePreset = .standard,
        detachedStyle: DetachedIslandStyle = .floatingPill
    ) -> IslandLayout? {
        guard screen.isUsable else { return nil }
        let usableGap = forceDetached ? nil : screen.usableNotchGap
        let mode: IslandFusionMode = usableGap != nil ? .notchFused : .detachedCapsule
        let isTopDocked = mode == .notchFused || detachedStyle == .topDockedNotch
        let neck = usableGap?.height ?? 0

        let screenElasticMaxWidth = maxElasticWidth(for: screen)
        let screenElasticMaxBelowNeck = maxElasticBelowNeckHeight(for: screen)

        let spec = IslandSizeSpec.spec(
            for: state,
            gapWidth: usableGap?.width ?? 120,
            mode: mode,
            isDragMagnetActive: isDragMagnetActive,
            hasLiveDormantWings: hasLiveDormantWings,
            hasResidentCompanion: hasResidentCompanion,
            usesWukongSymmetricWings: usesWukongSymmetricWings,
            isPointerHoveringDormant: isPointerHoveringDormant,
            isWeftVisible: isWeftVisible,
            transientPulseMode: transientPulseMode,
            hasFlowDropSlots: hasFlowDropSlots,
            expandedContent: expandedContent,
            resultPresentation: resultPresentation,
            cornerSoftness: cornerSoftness,
            sizePreset: sizePreset,
            detachedStyle: detachedStyle
        )

        let baselineMaxBodyWidth = sizePreset == .spacious ? maxSpaciousBodyWidth : maxBodyWidth
        let effectiveMaxBodyWidth: CGFloat = (state == .expanded && expandedContent.requestsElasticExpansion)
            ? min(screenElasticMaxWidth, max(baselineMaxBodyWidth, spec.width))
            : baselineMaxBodyWidth
        // Keep the transparent host canvas wide enough for elastic expanded compartments across all states
        // so `dormant ↔ compact ↔ expanded` and `hub ↔ shelf ↔ activity` never trigger synchronous
        // AppKit `NSWindow.setFrame` + `NSHostingView.layout()` stalls inside `dispatch()`.
        let panelCanvasBodyWidth = max(baselineMaxBodyWidth, min(screenElasticMaxWidth, maxElasticBodyWidth))
        let rawCanvasWidth = panelCanvasBodyWidth + 2 * earRadius + 2 * canvasBleed
        let canvasWidth = ceil(min(rawCanvasWidth, screen.screenFrame.width))

        let usesAdaptiveChrome = state == .expanded && expandedContent.usesAdaptiveExpandedChrome
        let detachedExtra = usesAdaptiveChrome
            ? IslandExpandedContentMetrics.detachedHeaderHeight - IslandExpandedContentMetrics.notchDividerHeight
            : 12
        let clampedBelowNeckHeight = min(
            spec.belowNeckHeight + (mode == .detachedCapsule && usesAdaptiveChrome ? detachedExtra : 0),
            screenElasticMaxBelowNeck
        )
        let accessoryHeight = state == .expanded ? expandedContent.belowIslandAccessoryHeight : 0
        // Keep the transparent host canvas tall enough for all elastic expanded compartments (`<= screenElasticMaxBelowNeck`)
        // across all states (mirroring `panelCanvasBodyWidth`), so `dormant ↔ compact ↔ expanded` and tall plugin
        // compartments (e.g. 敛星 / 万象 / 月令) NEVER resize `IslandPanel` synchronously in AppKit's bottom-left
        // coordinate space on Frame 0 (which would jump `DormantGoldRimNSView`, `GlassEffectContainer`, Wukong, and Jingu Bang).
        // `IslandPanel` only grows further when an extra below-Island accessory drawer (`accessoryHeight > 0`) opens.
        let baselineCanvasHeight = neck + screenElasticMaxBelowNeck + canvasBleed
        let minDetachedBarHeight: CGFloat = isPointerHoveringDormant ? 32 : 28
        let detachedHeight = max(minDetachedBarHeight, clampedBelowNeckHeight + (usesAdaptiveChrome ? 0 : detachedExtra))
        let requiredExpandedHeight = (mode == .notchFused ? neck + clampedBelowNeckHeight : detachedHeight) + accessoryHeight + canvasBleed
        let maxPanelHeight = max(baselineCanvasHeight, min(screen.visibleFrame.height - 20, neck + screenElasticMaxBelowNeck + accessoryHeight + canvasBleed))
        let canvasHeight = max(baselineCanvasHeight, min(maxPanelHeight, ceil(requiredExpandedHeight)))

        let notchPluginCollarFloor: CGFloat
        if mode == .notchFused, state == .expanded, case .plugin = expandedContent, let gap = usableGap {
            // Keep right-wing collar wide enough for 3 built-in + 1 plugin compact tabs + utility button
            // (`rightWingRect.width = (islandWidth - gap.width) / 2 - 16`, available = `rightWingRect.width - 4 >= 141`).
            notchPluginCollarFloor = ceil(gap.width + 324)
        } else {
            notchPluginCollarFloor = 0
        }
        let islandWidth = min(max(spec.width, notchPluginCollarFloor), effectiveMaxBodyWidth, canvasWidth - 2 * earRadius)

        let centerX: CGFloat
        if let gap = usableGap {
            centerX = gap.midX
        } else {
            let margin: CGFloat = 24
            let minCenter = screen.screenFrame.minX + islandWidth / 2 + 12
            let maxCenter = screen.screenFrame.maxX - islandWidth / 2 - margin
            switch detachedPosition {
            case .leading:
                let preferredCenter = screen.visibleFrame.minX + max(islandWidth / 2, 110) + margin
                centerX = min(max(preferredCenter, minCenter), max(minCenter, maxCenter))
            case .center:
                centerX = screen.screenFrame.midX
            case .trailing:
                let preferredCenter = screen.visibleFrame.maxX - max(islandWidth / 2, 110) - margin
                centerX = min(max(preferredCenter, minCenter), max(minCenter, maxCenter))
            }
        }

        let canvasTop: CGFloat
        if mode == .notchFused {
            canvasTop = screen.screenFrame.maxY
        } else {
            let safeTopY = min(screen.visibleFrame.maxY, screen.screenFrame.maxY - screen.safeAreaTop)
            let hasDormantBar = hasLiveDormantWings || isPointerHoveringDormant || transientPulseMode != .none
            let topInset: CGFloat = switch detachedStyle {
            case .floatingPill: detachedTopOffset
            case .autoHideThread: state == .dormant && !hasDormantBar ? 2 : detachedTopOffset
            case .topDockedNotch: 0
            }
            canvasTop = floor(safeTopY - topInset)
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

        let islandHeight: CGFloat
        if mode == .notchFused {
            islandHeight = neck + clampedBelowNeckHeight
        } else if state == .dormant && !hasLiveDormantWings && !isPointerHoveringDormant && transientPulseMode == .none {
            switch detachedStyle {
            case .floatingPill: islandHeight = 28
            case .autoHideThread: islandHeight = 4
            case .topDockedNotch: islandHeight = 24
            }
        } else {
            islandHeight = detachedHeight
        }

        let ear = isTopDocked ? spec.earRadius : 0
        let minLocalCenter = islandWidth / 2 + ear
        let maxLocalCenter = max(minLocalCenter, canvasWidth - islandWidth / 2 - ear)
        let localCenterX = min(max(centerX - panelFrame.minX, minLocalCenter), maxLocalCenter)
        let islandRect = CGRect(
            x: localCenterX - islandWidth / 2,
            y: 0,
            width: islandWidth,
            height: islandHeight
        )
        let bottomRadius = isTopDocked
            ? spec.bottomRadius
            : min(spec.bottomRadius, islandHeight / 2)

        let exclusion = usableGap.map { gap in
            CGRect(x: gap.minX - panelFrame.minX, y: 0, width: gap.width, height: gap.height)
        }

        let externalCompanion: CGRect? = {
            guard hasResidentCompanion,
                  state == .dormant,
                  !isPointerHoveringDormant,
                  !hasLiveDormantWings,
                  transientPulseMode == .none,
                  !(mode == .detachedCapsule && detachedStyle == .autoHideThread) else {
                return nil
            }
            let pillW = IslandLayout.wukongCollarPillSize.width
            let pillH = IslandLayout.wukongCollarPillSize.height
            let pillX = max(6, islandRect.minX - IslandLayout.wukongExternalGap - pillW)
            guard pillX + pillW <= islandRect.minX - 2 else { return nil }
            let pillY: CGFloat
            if mode == .notchFused {
                pillY = max(1, (neck - pillH) * 0.5)
            } else {
                pillY = max(1, islandRect.midY - pillH * 0.5)
            }
            return CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
        }()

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

        let belowAccessoryRect: CGRect? = {
            guard accessoryHeight > 0 else { return nil }
            let cardWidth = min(canvasWidth - 16, max(islandWidth, 612))
            let cardX = min(max(localCenterX - cardWidth / 2, 8), max(8, canvasWidth - cardWidth - 8))
            let cardY = islandRect.maxY + IslandExpandedContentMetrics.widgetDrawerGap
            let availableHeight = max(0, panelHeight - cardY - 6)
            guard availableHeight >= 110 else { return nil }
            let cardHeight = min(IslandExpandedContentMetrics.widgetDrawerHeight, availableHeight)
            return CGRect(x: cardX, y: cardY, width: cardWidth, height: cardHeight)
        }()

        let minMagnetX = max(screen.screenFrame.minX, centerX - magnetHalfWidth)
        let maxMagnetX = min(screen.screenFrame.maxX, centerX + magnetHalfWidth)
        let magnetRange = minMagnetX...max(minMagnetX, maxMagnetX)

        return IslandLayout(
            mode: mode,
            isTopDocked: isTopDocked,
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
            magnetHorizontalRange: magnetRange,
            externalCompanionRect: externalCompanion,
            belowAccessoryRect: belowAccessoryRect
        )
    }
}
