import SwiftUI
import WeavePluginKit

// MARK: - Grid-to-List Layout Morph Primitives
//
// Zero-`matchedGeometryEffect` 120 Hz Grid ↔ List layout morph engine preserving the exact
// spring physics, stagger choreography, sine-arc flight, and mid-flight typography breath of
// the reference Grid-to-List Layout Morph (`flight: 0.62 / ζ=0.74`, `control: 0.40 / ζ=0.80`,
// `press: 0.26 / ζ=0.70`, `stagger: 55 ms` forward/reversed) while adhering strictly to
// `MOTION_STANDARD` V3.0 (`MOT-01..12`) and `JADE_UI_STANDARD`.

/// Role of a subview inside `JadeGridListMorphLayout`.
public enum JadeMorphItemRole: Sendable, Equatable {
    /// A persistent item card that flies between its Grid cell and List row.
    case item
    /// A List-only chronological section header (collapses cleanly out of Grid geometry).
    case listSectionHeader
    /// A trailing footer placed below the active Grid or List content.
    case footer
}

public struct JadeMorphItemRoleKey: LayoutValueKey {
    public static let defaultValue: JadeMorphItemRole = .item
}

public struct JadeMorphItemIsListKey: LayoutValueKey {
    public static let defaultValue: Bool? = nil
}

/// When `true`, `JadeGridListMorphLayout` places the subview at `(bounds.minX, bounds.minY)`
/// with its target slot size so the subview can drive its `(x, y)` position strictly via
/// CoreAnimation-offloaded `.offset(x:)` / `.offset(y:)` springs (zero 120 Hz CPU
/// `GeometryEffect` and zero per-card nested `NSHostingView` / `RBLayer` allocations).
public struct JadeMorphItemOffsetPlacedKey: LayoutValueKey {
    public static let defaultValue: Bool = false
}

// MARK: - Deterministic Wave & Direction Math

/// Pure deterministic wave choreography helpers for Grid ↔ List staggered flights.
public enum JadeGridListMorphWave {
    /// Maximum number of leading visible items that stagger individually at `55 ms` so
    /// 200-item collections retain the exact reference cadence in the viewport without a
    /// multi-second tail.
    public static let defaultMaxStaggeredItems = 12

    public struct Plan<ID: Hashable & Sendable>: Equatable, Sendable {
        public let staggeredIDs: [ID]
        public let trailingBatchIDs: [ID]

        public init(staggeredIDs: [ID], trailingBatchIDs: [ID]) {
            self.staggeredIDs = staggeredIDs
            self.trailingBatchIDs = trailingBatchIDs
        }
    }

    /// Computes launch order matching the reference:
    /// - Grid → List (`toList == true`): forward `[0, 1, 2, ...]`
    /// - List → Grid (`toList == false`): reversed `[k-1, ..., 1, 0]` on the leading viewport wave
    public static func plan<ID: Hashable & Sendable>(
        orderedIDs: [ID],
        toList: Bool,
        maxStaggeredItems: Int = defaultMaxStaggeredItems
    ) -> Plan<ID> {
        guard !orderedIDs.isEmpty else { return Plan(staggeredIDs: [], trailingBatchIDs: []) }
        let cap = max(1, maxStaggeredItems)
        let leading = Array(orderedIDs.prefix(cap))
        let trailing = orderedIDs.count > cap ? Array(orderedIDs.dropFirst(cap)) : []
        let staggered = toList ? leading : Array(leading.reversed())
        return Plan(staggeredIDs: staggered, trailingBatchIDs: trailing)
    }

    /// Computes horizontal arc swing sign (`+1` or `-1`):
    /// - 2-column grids: exact reference `index % 2 == 0 ? 1 : -1` (both columns swing inward)
    /// - 3+-column grids: edge columns swing inward (`+1` / `-1`), middle columns alternate by row
    public static func swingDirection(for index: Int, columns: Int) -> CGFloat {
        let colCount = max(1, columns)
        if colCount <= 2 {
            return index.isMultiple(of: 2) ? 1 : -1
        }
        let col = index % colCount
        let row = index / colCount
        if col == 0 { return 1 }
        if col == colCount - 1 { return -1 }
        return row.isMultiple(of: 2) ? 1 : -1
    }

    /// Default maximum number of leading viewport items mounted inside `JadeGridListMorphLayout`.
    /// `24` is a common multiple of both 2-column (12 rows) and 3-column (8 rows) grids so a
    /// virtualized `LazyVGrid` / `LazyVStack` tail joins seamlessly with zero ragged rows while
    /// keeping Grid ↔ List morphs O(viewport) at 120 fps even for 500+ item collections.
    public static let defaultMorphWindowLimit = 24

    public struct HeadSection<Header: Hashable, Item>: Identifiable {
        public let header: Header
        public let items: [Item]

        public var id: Header { header }

        public init(header: Header, items: [Item]) {
            self.header = header
            self.items = items
        }
    }

    public struct TailSection<Header: Hashable, Item>: Identifiable {
        public let header: Header
        public let items: [Item]
        /// False when this section continues the last section already opened in `headSections`,
        /// avoiding a duplicate section header at the morph-head → lazy-tail seam.
        public let showsHeader: Bool

        public var id: Header { header }

        public init(header: Header, items: [Item], showsHeader: Bool) {
            self.header = header
            self.items = items
            self.showsHeader = showsHeader
        }
    }

    public struct SectionSplit<Header: Hashable, Item> {
        public let headSections: [HeadSection<Header, Item>]
        public let tailSections: [TailSection<Header, Item>]
        public let tailItems: [Item]
        public let headItemCount: Int

        public init(
            headSections: [HeadSection<Header, Item>],
            tailSections: [TailSection<Header, Item>],
            tailItems: [Item],
            headItemCount: Int
        ) {
            self.headSections = headSections
            self.tailSections = tailSections
            self.tailItems = tailItems
            self.headItemCount = headItemCount
        }
    }

    /// Splits sectioned collections into a leading morph-head window (up to `headLimit` items)
    /// and a virtualized lazy tail, suppressing duplicate headers when a section straddles the seam.
    public static func splitSections<Header: Hashable, Item>(
        _ sections: [(header: Header, items: [Item])],
        headLimit: Int
    ) -> SectionSplit<Header, Item> {
        let clampedHeadLimit = max(0, headLimit)
        var headSections: [HeadSection<Header, Item>] = []
        var tailSections: [TailSection<Header, Item>] = []
        var tailItems: [Item] = []
        var headRemaining = clampedHeadLimit
        var lastHeadHeader: Header?
        var headItemCount = 0

        for section in sections where !section.items.isEmpty {
            if headRemaining > 0 {
                if section.items.count <= headRemaining {
                    headSections.append(HeadSection(header: section.header, items: section.items))
                    headRemaining -= section.items.count
                    headItemCount += section.items.count
                    lastHeadHeader = section.header
                } else {
                    let headSlice = Array(section.items.prefix(headRemaining))
                    let tailSlice = Array(section.items.dropFirst(headRemaining))
                    headSections.append(HeadSection(header: section.header, items: headSlice))
                    headItemCount += headSlice.count
                    lastHeadHeader = section.header
                    headRemaining = 0

                    tailSections.append(TailSection(header: section.header, items: tailSlice, showsHeader: false))
                    tailItems.append(contentsOf: tailSlice)
                }
            } else {
                let showsHeader = lastHeadHeader != section.header
                tailSections.append(TailSection(header: section.header, items: section.items, showsHeader: showsHeader))
                tailItems.append(contentsOf: section.items)
            }
        }

        return SectionSplit(
            headSections: headSections,
            tailSections: tailSections,
            tailItems: tailItems,
            headItemCount: headItemCount
        )
    }

    /// Computes effective stagger delay respecting `MotionRhythm` (exact `55 ms` under `.spring`).
    public static func staggerNanoseconds(rhythm: MotionRhythm? = nil) -> UInt64 {
        let active = rhythm ?? JadeMotion.currentRhythm
        switch active {
        case .spring:
            return JadeMotion.Hero.layoutMorphStaggerNanoseconds
        case .snappy:
            return UInt64((Double(JadeMotion.Hero.layoutMorphStaggerNanoseconds) * MotionRhythm.snappy.durationScale).rounded())
        case .reduced:
            return 0
        }
    }
}

// MARK: - Staggered Morph Coordinator

/// Choreographs staggered per-item Grid ↔ List morph transitions with instant mid-flight
/// retargeting, `JadeTransitionActivity` coordination, and zero resting dictionary overhead.
@MainActor
@Observable
public final class JadeGridListMorphCoordinator {
    public private(set) var targetIsList: Bool
    /// Mirrors `targetIsList` at rest and updates once the visible morph wave settles (or
    /// synchronously under Reduce Motion / `snap(to:)`), keeping off-screen `LazyVGrid`/`LazyVStack`
    /// tails from tearing down and rebuilding on Frame 0 of a toggle.
    public private(set) var settledIsList: Bool
    public private(set) var isMorphing = false
    private var itemIsListByID: [UUID: Bool] = [:]
    private var inFlightIDs: Set<UUID> = []

    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var morphTask: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?

    public init(initialIsList: Bool) {
        self.targetIsList = initialIsList
        self.settledIsList = initialIsList
    }

    isolated deinit {
        morphTask?.cancel()
        settleTask?.cancel()
    }

    /// Effective per-item layout flag; reads `targetIsList` directly with O(1) zero-table cost at rest.
    public func isItemInListMode(_ id: UUID) -> Bool {
        itemIsListByID[id] ?? targetIsList
    }

    /// True while `id` is mid-flight so the view elevates `.zIndex` cleanly above resting peers.
    public func isItemInFlight(_ id: UUID) -> Bool {
        inFlightIDs.contains(id)
    }

    /// Per-item reactive slot for isolated observation so staggering item `k` only invalidates
    /// item `k`'s card body while `JadeGridListMorphLayout` smoothly morphs card `k`'s bounds
    /// `(x, y, width, height)` with zero sibling rebuilds.
    /// Flight metadata (`inFlight`, `flightAnimation`, `flightToken`, `flightDuration`,
    /// `flightBounce`) is `@ObservationIgnored` and always updated before `isList` flips, so
    /// clearing flight state on settle invalidates zero cards.
    @MainActor
    @Observable
    public final class ItemState {
        public var isList: Bool
        @ObservationIgnored public var inFlight: Bool
        @ObservationIgnored public var flightAnimation: Animation?
        @ObservationIgnored public var flightToken: UInt64
        @ObservationIgnored public var flightDuration: Double
        @ObservationIgnored public var flightBounce: Double

        public init(
            isList: Bool,
            inFlight: Bool = false,
            flightAnimation: Animation? = nil,
            flightToken: UInt64 = 0,
            flightDuration: Double = JadeMotion.Hero.layoutMorphFlightSpring.duration,
            flightBounce: Double = JadeMotion.Hero.layoutMorphFlightSpring.bounce
        ) {
            self.isList = isList
            self.inFlight = inFlight
            self.flightAnimation = flightAnimation
            self.flightToken = flightToken
            self.flightDuration = flightDuration
            self.flightBounce = flightBounce
        }
    }

    public private(set) var activeControlAnimation: Animation?
    @ObservationIgnored private var itemStatesByID: [UUID: ItemState] = [:]

    /// Returns a stable per-item observable slot so cards observe only their own flight state.
    public func itemState(for id: UUID) -> ItemState {
        if let existing = itemStatesByID[id] {
            return existing
        }
        let created = ItemState(
            isList: itemIsListByID[id] ?? targetIsList,
            inFlight: inFlightIDs.contains(id)
        )
        itemStatesByID[id] = created
        return created
    }

    /// Syncs external mode changes immediately without triggering a wave (e.g., persisted restore).
    public func snap(to isList: Bool) {
        generation &+= 1
        morphTask?.cancel()
        settleTask?.cancel()
        morphTask = nil
        settleTask = nil
        activeControlAnimation = nil
        targetIsList = isList
        settledIsList = isList
        itemIsListByID.removeAll(keepingCapacity: false)
        inFlightIDs.removeAll(keepingCapacity: false)
        for state in itemStatesByID.values {
            state.flightAnimation = nil
            state.flightToken = 0
            if state.isList != isList { state.isList = isList }
            if state.inFlight { state.inFlight = false }
        }
        isMorphing = false
    }

    /// Launches a staggered Grid ↔ List morph wave across `orderedItemIDs`.
    /// Staggers per-card slot switches at `55 ms` so Frame 0 never rebuilds all 24 card trees at
    /// once, animating each leading card's isolated `ItemState.isList` with `flightAnim` while
    /// trailing off-viewport cards micro-batch without animation.
    /// Under `reduceMotion` or `.reduced` rhythm, snaps synchronously in 0 ms.
    public func transition(
        to isList: Bool,
        orderedItemIDs: [UUID],
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        maxStaggeredItems: Int = JadeGridListMorphWave.defaultMaxStaggeredItems
    ) {
        guard isList != targetIsList || isMorphing else { return }

        guard let flightAnim = JadeMotion.resolveSpring(
            JadeMotion.Hero.layoutMorphFlightSpring,
            reduceMotion: reduceMotion,
            rhythm: rhythm
        ),
        let controlAnim = JadeMotion.resolveSpring(
            JadeMotion.Hero.layoutMorphControlSpring,
            reduceMotion: reduceMotion,
            rhythm: rhythm
        ),
        !orderedItemIDs.isEmpty else {
            snap(to: isList)
            return
        }

        generation &+= 1
        let activeGeneration = generation
        morphTask?.cancel()
        settleTask?.cancel()

        // Snapshot each item's current logical pose so cards not yet launched hold their origin
        // slot until their stagger turn arrives (and mid-flight retargets reverse cleanly).
        let previousTarget = targetIsList
        for id in orderedItemIDs {
            if itemIsListByID[id] == nil {
                itemIsListByID[id] = previousTarget
            }
            if let slot = itemStatesByID[id] {
                let held = itemIsListByID[id] ?? previousTarget
                if slot.isList != held {
                    slot.flightAnimation = nil
                    slot.isList = held
                }
            }
        }

        isMorphing = true
        activeControlAnimation = controlAnim
        targetIsList = isList

        let wave = JadeGridListMorphWave.plan(
            orderedIDs: orderedItemIDs,
            toList: isList,
            maxStaggeredItems: maxStaggeredItems
        )
        let staggerNs = JadeGridListMorphWave.staggerNanoseconds(rhythm: rhythm)
        let activeRhythm = rhythm ?? JadeMotion.currentRhythm
        let effectiveFlightSeconds = JadeMotion.Hero.layoutMorphFlightSpring.duration
            * (activeRhythm == .snappy ? MotionRhythm.snappy.durationScale : 1.0)
        let flightBounce = JadeMotion.Hero.layoutMorphFlightSpring.bounce
        let staggerSpanSeconds = Double(max(0, wave.staggeredIDs.count - 1)) * (Double(staggerNs) / 1_000_000_000.0)
        let trailingBatches = (wave.trailingBatchIDs.count + 1) / 2
        let trailingSpanSeconds = Double(trailingBatches) * 0.024
        let totalTransitionSeconds = max(staggerSpanSeconds + effectiveFlightSeconds, staggerSpanSeconds + trailingSpanSeconds) + 0.16

        JadeTransitionActivity.shared.markTransition(duration: totalTransitionSeconds)

        morphTask = Task { @MainActor [weak self] in
            for (step, id) in wave.staggeredIDs.enumerated() {
                guard let self, !Task.isCancelled, self.generation == activeGeneration else { return }
                self.itemIsListByID[id] = isList
                self.inFlightIDs.insert(id)
                if let slot = self.itemStatesByID[id] {
                    slot.flightAnimation = flightAnim
                    slot.flightDuration = effectiveFlightSeconds
                    slot.flightBounce = flightBounce
                    slot.flightToken &+= 1
                    slot.inFlight = true
                    withAnimation(flightAnim) {
                        slot.isList = isList
                    }
                }
                if step + 1 < wave.staggeredIDs.count, staggerNs > 0 {
                    try? await Task.sleep(nanoseconds: staggerNs)
                }
            }
            guard let self, !Task.isCancelled, self.generation == activeGeneration else { return }
            if !wave.trailingBatchIDs.isEmpty {
                // Micro-batch off-viewport trailing cards (2 per 24 ms) so they never create a
                // single-frame 12-card rebuild burst while the leading wave finishes gliding.
                var idx = 0
                while idx < wave.trailingBatchIDs.count {
                    guard !Task.isCancelled, self.generation == activeGeneration else { return }
                    let end = min(idx + 2, wave.trailingBatchIDs.count)
                    for id in wave.trailingBatchIDs[idx..<end] {
                        self.itemIsListByID[id] = isList
                        if let slot = self.itemStatesByID[id] {
                            slot.flightAnimation = nil
                            slot.inFlight = false
                            slot.isList = isList
                        }
                    }
                    idx = end
                    if idx < wave.trailingBatchIDs.count {
                        try? await Task.sleep(nanoseconds: 24_000_000)
                    }
                }
            }
        }

        let settleNs = UInt64(max(0.18, totalTransitionSeconds) * 1_000_000_000.0)
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: settleNs)
            guard let self, !Task.isCancelled, self.generation == activeGeneration else { return }
            self.itemIsListByID.removeAll(keepingCapacity: false)
            self.inFlightIDs.removeAll(keepingCapacity: false)
            let activeSet = Set(orderedItemIDs)
            self.itemStatesByID = self.itemStatesByID.filter { activeSet.contains($0.key) }
            for slot in self.itemStatesByID.values {
                slot.flightAnimation = nil
                if slot.isList != isList { slot.isList = isList }
                if slot.inFlight { slot.inFlight = false }
            }
            self.activeControlAnimation = nil
            self.settledIsList = isList
            self.isMorphing = false
        }
    }
}

// MARK: - Animatable Arc Flight & Typography Morph Modifiers

/// Bends a straight Grid ↔ List layout interpolation into the reference sine arc:
/// lateral swing, upward lift, gentle tilt, and mid-flight swell peaking at `progress = 0.5`
/// and vanishing identically to zero at both endpoints (`0` and `1`).
/// Uses `GeometryEffect` so SwiftUI applies the pure affine matrix in the render layer
/// without triggering layout re-measurement on every 120 Hz spring tick.
public struct JadeGridListMorphArcModifier: GeometryEffect {
    public nonisolated var progress: CGFloat
    public let side: CGFloat
    public let lift: CGFloat
    public let tilt: Double
    public let swell: CGFloat

    public nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    public init(
        progress: CGFloat,
        side: CGFloat,
        lift: CGFloat,
        tilt: Double = 0,
        swell: CGFloat = 0
    ) {
        self.progress = progress
        self.side = side
        self.lift = lift
        self.tilt = tilt
        self.swell = swell
    }

    public func effectValue(size: CGSize) -> ProjectionTransform {
        let s = sin(.pi * progress)
        if abs(s) < 0.0005 {
            return ProjectionTransform(.identity)
        }
        let scale = 1 + swell * s
        let angle = CGFloat(tilt * Double(s) * .pi / 180.0)
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        var transform = CGAffineTransform(translationX: side * s + cx, y: lift * s + cy)
        if abs(angle) > 0.0001 {
            transform = transform.rotated(by: angle)
        }
        if abs(scale - 1) > 0.0001 {
            transform = transform.scaledBy(x: scale, y: scale)
        }
        transform = transform.translatedBy(x: -cx, y: -cy)
        return ProjectionTransform(transform)
    }
}

/// Paired Grid and List slot rectangles for a single card in `JadeGridListMorphLayout`.
/// Computed deterministically from container width so `JadeGridListMorphFlipArcModifier` can
/// drive zero-reflow 120 Hz GPU FLIP + sine-arc flights without triggering `Layout` per frame.
public struct JadeGridListMorphRectPair: Sendable, Equatable {
    public let gridRect: CGRect
    public let listRect: CGRect
    public let containerWidth: CGFloat

    public static let zero = JadeGridListMorphRectPair(gridRect: .zero, listRect: .zero, containerWidth: 0)

    public init(gridRect: CGRect, listRect: CGRect, containerWidth: CGFloat) {
        self.gridRect = gridRect
        self.listRect = listRect
        self.containerWidth = containerWidth
    }
}

/// Zero-reflow 120 Hz GPU FLIP + sine-arc flight `GeometryEffect`.
/// The card's layout frame snaps once to its target slot (`listRect` or `gridRect`) outside
/// `withAnimation`, while this `GeometryEffect` animates `progress` (`0 = Grid`, `1 = List`)
/// purely via a `ProjectionTransform` affine matrix:
/// - Smooth spring interpolation from `gridRect.center` ↔ `listRect.center`
/// - Preserves exact sine-arc lateral swing, upward lift, tilt, and mid-flight swell
/// - Uses uniform scale (zero aspect distortion) clamped inside `[0, containerWidth]`
/// - Continuous `C¹` position + velocity on mid-flight reversal.
public struct JadeGridListMorphFlipArcModifier: GeometryEffect {
    public nonisolated var progress: CGFloat
    public let layoutIsList: Bool
    public let gridRect: CGRect
    public let listRect: CGRect
    public let containerWidth: CGFloat
    public let side: CGFloat
    public let lift: CGFloat
    public let tilt: Double
    public let swell: CGFloat

    public nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    public init(
        progress: CGFloat,
        layoutIsList: Bool,
        gridRect: CGRect,
        listRect: CGRect,
        containerWidth: CGFloat,
        side: CGFloat,
        lift: CGFloat,
        tilt: Double = 0,
        swell: CGFloat = 0
    ) {
        self.progress = progress
        self.layoutIsList = layoutIsList
        self.gridRect = gridRect
        self.listRect = listRect
        self.containerWidth = containerWidth
        self.side = side
        self.lift = lift
        self.tilt = tilt
        self.swell = swell
    }

    /// Pure deterministic affine matrix matching `effectValue(size:)` for deterministic unit tests.
    public static func affineTransform(
        progress: CGFloat,
        size: CGSize,
        layoutIsList: Bool,
        gridRect: CGRect,
        listRect: CGRect,
        containerWidth: CGFloat,
        side: CGFloat,
        lift: CGFloat,
        tilt: Double = 0,
        swell: CGFloat = 0
    ) -> CGAffineTransform {
        let restProgress: CGFloat = layoutIsList ? 1 : 0
        if abs(progress - restProgress) < 0.0005 {
            return .identity
        }

        let s = sin(.pi * progress)
        let angle = CGFloat(tilt * Double(s) * .pi / 180.0)
        let cx = size.width * 0.5
        let cy = size.height * 0.5

        guard gridRect.width > 1, listRect.width > 1 else {
            if abs(s) < 0.0005 {
                return .identity
            }
            let scale = 1 + swell * s
            var transform = CGAffineTransform(translationX: side * s + cx, y: lift * s + cy)
            if abs(angle) > 0.0001 {
                transform = transform.rotated(by: angle)
            }
            if abs(scale - 1) > 0.0001 {
                transform = transform.scaledBy(x: scale, y: scale)
            }
            transform = transform.translatedBy(x: -cx, y: -cy)
            return transform
        }

        let baseScale: CGFloat
        if layoutIsList {
            // Card layout box is the full-width List row; start scaled uniformly near the Grid
            // column width at `progress == 0` so there is zero aspect distortion or edge clipping.
            let startScale = min(1.0, max(0.56, gridRect.width / listRect.width))
            baseScale = startScale + (1.0 - startScale) * progress
        } else {
            // Card layout box is the compact Grid cell; detach cleanly from the List row center
            // and open to full 1.0 scale on arrival at `progress == 0`.
            baseScale = 1.0 - 0.08 * progress
        }
        let scale = max(0.45, baseScale * (1.0 + swell * s))

        let startMidX: CGFloat
        if layoutIsList, containerWidth > 1 {
            let halfScaledW = size.width * 0.5 * scale
            if containerWidth > halfScaledW * 2 {
                startMidX = min(max(gridRect.midX, halfScaledW), containerWidth - halfScaledW)
            } else {
                startMidX = containerWidth * 0.5
            }
        } else {
            startMidX = gridRect.midX
        }

        let visualMidX = startMidX + (listRect.midX - startMidX) * progress + side * s
        let visualMidY = gridRect.midY + (listRect.midY - gridRect.midY) * progress + lift * s
        let currentRect = layoutIsList ? listRect : gridRect
        let tx = visualMidX - currentRect.midX
        let ty = visualMidY - currentRect.midY

        var transform = CGAffineTransform(translationX: tx + cx, y: ty + cy)
        if abs(angle) > 0.0001 {
            transform = transform.rotated(by: angle)
        }
        if abs(scale - 1) > 0.0001 {
            transform = transform.scaledBy(x: scale, y: scale)
        }
        transform = transform.translatedBy(x: -cx, y: -cy)
        return transform
    }

    public func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            Self.affineTransform(
                progress: progress,
                size: size,
                layoutIsList: layoutIsList,
                gridRect: gridRect,
                listRect: listRect,
                containerWidth: containerWidth,
                side: side,
                lift: lift,
                tilt: tilt,
                swell: swell
            )
        )
    }
}

/// Morphs typography across Grid ↔ List with zero per-frame CoreText layout invalidation:
/// commits the target font & tracking once on toggle (no per-frame `Animatable` font churn)
/// while preserving crisp native glyph metrics at both settled endpoints.
public struct JadeGridListMorphTypeModifier: ViewModifier {
    public let progress: CGFloat
    public let fromSize: CGFloat
    public let toSize: CGFloat
    public let weight: Font.Weight
    public let trackFrom: CGFloat
    public let trackTo: CGFloat

    public init(
        progress: CGFloat,
        fromSize: CGFloat,
        toSize: CGFloat,
        weight: Font.Weight,
        trackFrom: CGFloat = 0,
        trackTo: CGFloat = 0
    ) {
        self.progress = progress
        self.fromSize = fromSize
        self.toSize = toSize
        self.weight = weight
        self.trackFrom = trackFrom
        self.trackTo = trackTo
    }

    public func body(content: Content) -> some View {
        let useTarget = progress >= 0.5
        let size = useTarget ? toSize : fromSize
        let track = useTarget ? trackTo : trackFrom
        return content
            .font(.system(size: max(size, 6), weight: weight))
            .tracking(track)
    }
}

public extension View {
    func jadeMorphArcFlight(
        progress: CGFloat,
        side: CGFloat,
        lift: CGFloat,
        tilt: Double = 0,
        swell: CGFloat = 0
    ) -> some View {
        modifier(
            JadeGridListMorphArcModifier(
                progress: progress,
                side: side,
                lift: lift,
                tilt: tilt,
                swell: swell
            )
        )
    }

    func jadeMorphFlipArcFlight(
        progress: CGFloat,
        layoutIsList: Bool,
        gridRect: CGRect,
        listRect: CGRect,
        containerWidth: CGFloat,
        side: CGFloat,
        lift: CGFloat,
        tilt: Double = 0,
        swell: CGFloat = 0
    ) -> some View {
        modifier(
            JadeGridListMorphFlipArcModifier(
                progress: progress,
                layoutIsList: layoutIsList,
                gridRect: gridRect,
                listRect: listRect,
                containerWidth: containerWidth,
                side: side,
                lift: lift,
                tilt: tilt,
                swell: swell
            )
        )
    }

    func jadeMorphTypography(
        progress: CGFloat,
        fromSize: CGFloat,
        toSize: CGFloat,
        weight: Font.Weight,
        trackFrom: CGFloat = 0,
        trackTo: CGFloat = 0
    ) -> some View {
        modifier(
            JadeGridListMorphTypeModifier(
                progress: progress,
                fromSize: fromSize,
                toSize: toSize,
                weight: weight,
                trackFrom: trackFrom,
                trackTo: trackTo
            )
        )
    }
}

// MARK: - Dual-Geometry O(N) Grid ↔ List Morph Layout (Zero `matchedGeometryEffect`)

/// Deterministic O(N) SwiftUI `Layout` computing both Grid and List slot rectangles in a
/// single pass and placing each `.item` subview independently according to its staggered
/// `JadeMorphItemIsListKey`. Eliminates `.matchedGeometryEffect` (`MOT-10`) and dual
/// skeleton duplication while keeping every card as a single persistent view at 120 Hz.
public struct JadeGridListMorphLayout: Layout {
    public var isList: Bool
    public var gridColumns: JadeUniformGridLayout.Columns
    public var gridColumnSpacing: CGFloat
    public var gridRowSpacing: CGFloat
    public var listRowSpacing: CGFloat
    public var gridItemHeight: CGFloat
    public var listItemHeight: CGFloat

    public init(
        isList: Bool,
        gridColumns: JadeUniformGridLayout.Columns,
        gridColumnSpacing: CGFloat = 10,
        gridRowSpacing: CGFloat = 10,
        listRowSpacing: CGFloat = 6,
        gridItemHeight: CGFloat,
        listItemHeight: CGFloat
    ) {
        self.isList = isList
        self.gridColumns = gridColumns
        self.gridColumnSpacing = gridColumnSpacing
        self.gridRowSpacing = gridRowSpacing
        self.listRowSpacing = listRowSpacing
        self.gridItemHeight = gridItemHeight
        self.listItemHeight = listItemHeight
    }

    public struct Cache {
        var measuredWidth: CGFloat = -1
        var subviewCount: Int = 0
        var gridColumns: JadeUniformGridLayout.Columns = .fixed(2)
        var gridColumnSpacing: CGFloat = 0
        var gridRowSpacing: CGFloat = 0
        var listRowSpacing: CGFloat = 0
        var gridItemHeight: CGFloat = 0
        var listItemHeight: CGFloat = 0
        var gridRects: [CGRect] = []
        var listRects: [CGRect] = []
        var roles: [JadeMorphItemRole] = []
        var itemIndexForSubview: [Int] = []
        var totalGridHeight: CGFloat = 0
        var totalListHeight: CGFloat = 0
        var footerHeight: CGFloat = 0
        var isValid: Bool = false
    }

    public func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    public func updateCache(_ cache: inout Cache, subviews: Subviews) {
        guard cache.isValid,
              cache.subviewCount == subviews.count,
              cache.gridColumns == gridColumns,
              cache.gridColumnSpacing == gridColumnSpacing,
              cache.gridRowSpacing == gridRowSpacing,
              cache.listRowSpacing == listRowSpacing,
              cache.gridItemHeight == gridItemHeight,
              cache.listItemHeight == listItemHeight,
              cache.roles.count == subviews.count else {
            cache.isValid = false
            return
        }
        // Preserve computed Grid & List rects across all stagger ticks when subview roles did
        // not change — turns per-tick layout updates from O(N) measurement into O(1) placement.
        for idx in subviews.indices where subviews[idx][JadeMorphItemRoleKey.self] != cache.roles[idx] {
            cache.isValid = false
            return
        }
    }

    /// Pure geometry helper exposed for deterministic unit tests.
    public static func columnMetrics(
        for availableWidth: CGFloat,
        columns: JadeUniformGridLayout.Columns,
        columnSpacing: CGFloat
    ) -> (count: Int, itemWidth: CGFloat) {
        switch columns {
        case .fixed(let fixedCount):
            let count = max(1, fixedCount)
            let width = availableWidth.isFinite && availableWidth > 0 ? availableWidth : CGFloat(count) * 140
            let itemWidth = max(1, (width - CGFloat(count - 1) * columnSpacing) / CGFloat(count))
            return (count, itemWidth)
        case .adaptive(let minWidth):
            let clampedMin = max(1, minWidth)
            let width = availableWidth.isFinite && availableWidth > 0 ? availableWidth : clampedMin
            let count = max(1, Int(floor((width + columnSpacing) / (clampedMin + columnSpacing))))
            let itemWidth = max(1, (width - CGFloat(count - 1) * columnSpacing) / CGFloat(count))
            return (count, itemWidth)
        }
    }

    /// Pure deterministic geometry helper computing paired `(gridRect, listRect)` for each item
    /// outside `Layout.placeSubviews` so `JadeGridListMorphFlipArcModifier` can run zero-reflow
    /// GPU FLIP flights without triggering SwiftUI layout re-measurement on every 120 Hz tick.
    public static func computeItemRectPairs(
        availableWidth: CGFloat,
        sectionItemCounts: [Int],
        firstSectionHeaderHeight: CGFloat = 0,
        subsequentSectionHeaderHeight: CGFloat = 0,
        columns: JadeUniformGridLayout.Columns,
        gridColumnSpacing: CGFloat = 10,
        gridRowSpacing: CGFloat = 10,
        listRowSpacing: CGFloat = 6,
        gridItemHeight: CGFloat,
        listItemHeight: CGFloat
    ) -> [JadeGridListMorphRectPair] {
        guard availableWidth.isFinite, availableWidth > 1 else { return [] }
        let totalItems = sectionItemCounts.reduce(0, +)
        guard totalItems > 0 else { return [] }

        let (columnCount, gridItemWidth) = columnMetrics(
            for: availableWidth,
            columns: columns,
            columnSpacing: gridColumnSpacing
        )

        var pairs: [JadeGridListMorphRectPair] = []
        pairs.reserveCapacity(totalItems)
        var itemIndex = 0
        var listY: CGFloat = 0
        var hasListContent = false

        for (sectionOffset, count) in sectionItemCounts.enumerated() where count > 0 {
            let headerHeight = sectionOffset == 0 ? firstSectionHeaderHeight : subsequentSectionHeaderHeight
            if headerHeight > 0 {
                if hasListContent { listY += listRowSpacing }
                listY += headerHeight
                hasListContent = true
            }
            for _ in 0..<count {
                let col = itemIndex % columnCount
                let row = itemIndex / columnCount
                let gx = CGFloat(col) * (gridItemWidth + gridColumnSpacing)
                let gy = CGFloat(row) * (gridItemHeight + gridRowSpacing)
                let gridRect = CGRect(x: gx, y: gy, width: gridItemWidth, height: gridItemHeight)

                if hasListContent { listY += listRowSpacing }
                let listRect = CGRect(x: 0, y: listY, width: availableWidth, height: listItemHeight)
                listY += listItemHeight
                hasListContent = true

                pairs.append(
                    JadeGridListMorphRectPair(
                        gridRect: gridRect,
                        listRect: listRect,
                        containerWidth: availableWidth
                    )
                )
                itemIndex += 1
            }
        }
        return pairs
    }

    private func populateCacheIfNeeded(availableWidth: CGFloat, subviews: Subviews, cache: inout Cache) {
        if cache.isValid,
           cache.subviewCount == subviews.count,
           abs(cache.measuredWidth - availableWidth) <= 0.5,
           !cache.roles.isEmpty {
            return
        }

        let (columnCount, gridItemWidth) = Self.columnMetrics(
            for: availableWidth,
            columns: gridColumns,
            columnSpacing: gridColumnSpacing
        )

        var roles: [JadeMorphItemRole] = []
        var itemIndexForSubview: [Int] = []
        var gridRects: [CGRect] = []
        var listRects: [CGRect] = []
        roles.reserveCapacity(subviews.count)
        itemIndexForSubview.reserveCapacity(subviews.count)
        listRects.reserveCapacity(subviews.count)

        var itemCount = 0
        var listY: CGFloat = 0
        var hasListContent = false
        var footerHeight: CGFloat = 0

        for subview in subviews {
            let role = subview[JadeMorphItemRoleKey.self]
            roles.append(role)
            switch role {
            case .item:
                itemIndexForSubview.append(itemCount)
                let col = itemCount % columnCount
                let row = itemCount / columnCount
                let gx = CGFloat(col) * (gridItemWidth + gridColumnSpacing)
                let gy = CGFloat(row) * (gridItemHeight + gridRowSpacing)
                gridRects.append(CGRect(x: gx, y: gy, width: gridItemWidth, height: gridItemHeight))

                if hasListContent { listY += listRowSpacing }
                listRects.append(CGRect(x: 0, y: listY, width: availableWidth, height: listItemHeight))
                listY += listItemHeight
                hasListContent = true
                itemCount += 1

            case .listSectionHeader:
                itemIndexForSubview.append(-1)
                let measured = subview.sizeThatFits(ProposedViewSize(width: availableWidth, height: nil))
                let h = max(1, measured.height)
                if hasListContent { listY += listRowSpacing }
                listRects.append(CGRect(x: 0, y: listY, width: availableWidth, height: h))
                listY += h
                hasListContent = true

            case .footer:
                itemIndexForSubview.append(-1)
                let measured = subview.sizeThatFits(ProposedViewSize(width: availableWidth, height: nil))
                let h = max(0, measured.height)
                footerHeight = h
                listRects.append(CGRect(x: 0, y: 0, width: availableWidth, height: h))
            }
        }

        let gridRows = itemCount > 0 ? ((itemCount + columnCount - 1) / columnCount) : 0
        let totalGridBodyHeight: CGFloat = gridRows > 0
            ? CGFloat(gridRows) * gridItemHeight + CGFloat(max(0, gridRows - 1)) * gridRowSpacing
            : 0

        let footerSpacing: CGFloat = footerHeight > 0 ? 10 : 0
        cache.measuredWidth = availableWidth
        cache.subviewCount = subviews.count
        cache.gridColumns = gridColumns
        cache.gridColumnSpacing = gridColumnSpacing
        cache.gridRowSpacing = gridRowSpacing
        cache.listRowSpacing = listRowSpacing
        cache.gridItemHeight = gridItemHeight
        cache.listItemHeight = listItemHeight
        cache.roles = roles
        cache.itemIndexForSubview = itemIndexForSubview
        cache.gridRects = gridRects
        cache.listRects = listRects
        cache.totalGridHeight = totalGridBodyHeight + (footerHeight > 0 ? footerSpacing + footerHeight : 0)
        cache.totalListHeight = listY + (footerHeight > 0 ? footerSpacing + footerHeight : 0)
        cache.footerHeight = footerHeight
        cache.isValid = true
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard !subviews.isEmpty else { return CGSize(width: proposal.width ?? 0, height: 0) }
        let fallbackWidth: CGFloat = {
            switch gridColumns {
            case .fixed(let count): return CGFloat(max(1, count)) * 160 + CGFloat(max(0, count - 1)) * gridColumnSpacing
            case .adaptive(let minWidth): return minWidth * 3 + gridColumnSpacing * 2
            }
        }()
        let availableWidth = proposal.width ?? fallbackWidth
        populateCacheIfNeeded(availableWidth: availableWidth, subviews: subviews, cache: &cache)
        return CGSize(
            width: availableWidth,
            height: isList ? cache.totalListHeight : cache.totalGridHeight
        )
    }

    /// Returns `nil` for explicit alignment queries so parent `VStack`/`ZStack` measurement never
    /// triggers an extra `placeSubviews` pass across all 24 cards just to inspect alignment guides.
    public func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGFloat? {
        nil
    }

    public func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGFloat? {
        nil
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard !subviews.isEmpty else { return }
        populateCacheIfNeeded(availableWidth: bounds.width, subviews: subviews, cache: &cache)

        let bodyHeight = isList
            ? (cache.totalListHeight - (cache.footerHeight > 0 ? cache.footerHeight + 10 : 0))
            : (cache.totalGridHeight - (cache.footerHeight > 0 ? cache.footerHeight + 10 : 0))

        for idx in subviews.indices {
            let role = cache.roles[idx]
            switch role {
            case .item:
                let itemIdx = cache.itemIndexForSubview[idx]
                let itemIsList = subviews[idx][JadeMorphItemIsListKey.self] ?? isList
                let rect = itemIsList ? cache.listRects[idx] : cache.gridRects[itemIdx]
                let usesExternalOffset = subviews[idx][JadeMorphItemOffsetPlacedKey.self]
                let origin = usesExternalOffset
                    ? CGPoint(x: bounds.minX, y: bounds.minY)
                    : CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY)
                subviews[idx].place(
                    at: origin,
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: rect.width, height: rect.height)
                )

            case .listSectionHeader:
                let rect = cache.listRects[idx]
                // In Grid mode, clamp hidden List section headers inside `bounds` so they never
                // protrude past the bottom edge of the shorter Grid layout.
                let clampedY = isList
                    ? rect.minY
                    : min(rect.minY, max(0, bodyHeight - rect.height))
                subviews[idx].place(
                    at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + clampedY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: rect.width, height: rect.height)
                )

            case .footer:
                let rect = cache.listRects[idx]
                let footerY = bounds.minY + bodyHeight + (bodyHeight > 0 ? 10 : 0)
                subviews[idx].place(
                    at: CGPoint(x: bounds.minX, y: footerY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: rect.height)
                )
            }
        }
    }
}

// MARK: - Floating Frosted Jade Layout Mode Switch

/// Compact Jade capsule mode switch (`list` ↔ `grid`) preserving the reference sliding
/// frosted thumb (`control` spring `0.40 / ζ=0.80`), horizontal swipe toggle, and `1.0 : 0.9`
/// active glyph scale while using native `JadeIcon` glyphs & `JadePalette` tokens.
public struct JadeLayoutModeSwitch: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isListHovered = false
    @State private var isGridHovered = false

    public let isList: Bool
    public let listTitle: String
    public let gridTitle: String
    public var segmentWidth: CGFloat = 38
    public var segmentHeight: CGFloat = 32
    public let onSelect: (Bool) -> Void

    public init(
        isList: Bool,
        listTitle: String,
        gridTitle: String,
        segmentWidth: CGFloat = 38,
        segmentHeight: CGFloat = 32,
        onSelect: @escaping (Bool) -> Void
    ) {
        self.isList = isList
        self.listTitle = listTitle
        self.gridTitle = gridTitle
        self.segmentWidth = segmentWidth
        self.segmentHeight = segmentHeight
        self.onSelect = onSelect
    }

    public var body: some View {
        let controlAnimation = JadeMotion.resolveSpring(
            JadeMotion.Hero.layoutMorphControlSpring,
            reduceMotion: reduceMotion
        )
        let activeForeground = accentMaterial.resolvedSoftSelectionSpec(for: colorScheme).foreground

        ZStack(alignment: .leading) {
            JadeSelectionLozenge(radius: segmentHeight / 2)
                .frame(width: segmentWidth, height: segmentHeight)
                .offset(x: isList ? 0 : segmentWidth)
                .animation(controlAnimation, value: isList)
                .allowsHitTesting(false)

            HStack(spacing: 0) {
                segmentButton(
                    targetIsList: true,
                    icon: .list,
                    title: listTitle,
                    activeForeground: activeForeground,
                    isHovered: $isListHovered,
                    controlAnimation: controlAnimation
                )
                segmentButton(
                    targetIsList: false,
                    icon: .grid,
                    title: gridTitle,
                    activeForeground: activeForeground,
                    isHovered: $isGridHovered,
                    controlAnimation: controlAnimation
                )
            }
        }
        .padding(3)
        .jadeSurface(.inset, radius: (segmentHeight + 6) / 2)
        .contentShape(Capsule())
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onEnded { value in
                    if value.translation.width > 8 {
                        onSelect(false)
                    } else if value.translation.width < -8 {
                        onSelect(true)
                    }
                }
        )
    }

    private func segmentButton(
        targetIsList: Bool,
        icon: JadeIconName,
        title: String,
        activeForeground: Color,
        isHovered: Binding<Bool>,
        controlAnimation: Animation?
    ) -> some View {
        let active = (isList == targetIsList)
        return Button {
            onSelect(targetIsList)
        } label: {
            JadeIcon(
                name: icon,
                size: 17,
                style: .duoJade,
                monochromeColor: active ? activeForeground : nil,
                active: active
            )
            .scaleEffect(active ? 1.0 : 0.9)
            .opacity(active ? 1.0 : (isHovered.wrappedValue ? 0.85 : 0.56))
            .animation(controlAnimation, value: active)
            .frame(width: segmentWidth, height: segmentHeight)
            .contentShape(Capsule())
            .environment(\.jadeIconHovered, isHovered.wrappedValue)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering in
            var flag = isHovered.wrappedValue
            JadeScrollActivity.shared.applyHover(hovering, to: &flag)
            if flag != isHovered.wrappedValue {
                isHovered.wrappedValue = flag
            }
        }
        .jadeTooltip(title, icon: icon)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Tactile card press button style preserving the exact reference `press` spring
/// (`response: 0.26, dampingFraction: 0.70` ≡ `duration: 0.26, bounce: 0.30`).
public struct JadeLayoutMorphPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    public var scale: CGFloat

    public init(scale: CGFloat = 0.975) {
        self.scale = scale
    }

    public func makeBody(configuration: Configuration) -> some View {
        let shouldScale = configuration.isPressed && isEnabled && !reduceMotion
        let shouldDim = configuration.isPressed && isEnabled && reduceMotion
        return configuration.label
            .scaleEffect(shouldScale ? scale : 1.0)
            .brightness(configuration.isPressed && isEnabled ? -0.015 : 0)
            .opacity(isEnabled ? (shouldDim ? 0.88 : 1.0) : 0.48)
            .animation(
                JadeMotion.resolveSpring(
                    JadeMotion.Hero.layoutMorphPressSpring,
                    reduceMotion: reduceMotion
                ),
                value: configuration.isPressed
            )
    }
}

