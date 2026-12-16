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
    public private(set) var isMorphing = false
    private var itemIsListByID: [UUID: Bool] = [:]
    private var inFlightIDs: Set<UUID> = []

    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var morphTask: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?

    public init(initialIsList: Bool) {
        self.targetIsList = initialIsList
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

    /// Syncs external mode changes immediately without triggering a wave (e.g., persisted restore).
    public func snap(to isList: Bool) {
        generation &+= 1
        morphTask?.cancel()
        settleTask?.cancel()
        morphTask = nil
        settleTask = nil
        targetIsList = isList
        itemIsListByID.removeAll(keepingCapacity: false)
        inFlightIDs.removeAll(keepingCapacity: false)
        isMorphing = false
    }

    /// Launches a staggered Grid ↔ List morph wave across `orderedItemIDs`.
    /// Calling again mid-flight cancels the active wave and reverses smoothly from each item's
    /// live state. Under `reduceMotion` or `.reduced` rhythm, snaps synchronously in 0 ms.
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

        // Snapshot each item's current logical pose so items not yet launched hold their origin
        // slot until their stagger turn arrives (and mid-flight retargets reverse cleanly).
        let previousTarget = targetIsList
        for id in orderedItemIDs where itemIsListByID[id] == nil {
            itemIsListByID[id] = previousTarget
        }

        isMorphing = true
        withAnimation(controlAnim) {
            targetIsList = isList
        }

        let wave = JadeGridListMorphWave.plan(
            orderedIDs: orderedItemIDs,
            toList: isList,
            maxStaggeredItems: maxStaggeredItems
        )
        let staggerNs = JadeGridListMorphWave.staggerNanoseconds(rhythm: rhythm)
        let activeRhythm = rhythm ?? JadeMotion.currentRhythm
        let effectiveFlightSeconds = JadeMotion.Hero.layoutMorphFlightSpring.duration
            * (activeRhythm == .snappy ? MotionRhythm.snappy.durationScale : 1.0)
        let staggerSpanSeconds = Double(max(0, wave.staggeredIDs.count - 1)) * (Double(staggerNs) / 1_000_000_000.0)
        let totalTransitionSeconds = staggerSpanSeconds + effectiveFlightSeconds + 0.16

        JadeTransitionActivity.shared.markTransition(duration: totalTransitionSeconds)

        morphTask = Task { @MainActor [weak self] in
            for (step, id) in wave.staggeredIDs.enumerated() {
                guard let self, !Task.isCancelled, self.generation == activeGeneration else { return }
                withAnimation(flightAnim) {
                    self.itemIsListByID[id] = isList
                    self.inFlightIDs.insert(id)
                }
                if step + 1 < wave.staggeredIDs.count, staggerNs > 0 {
                    try? await Task.sleep(nanoseconds: staggerNs)
                }
            }
            guard let self, !Task.isCancelled, self.generation == activeGeneration else { return }
            if !wave.trailingBatchIDs.isEmpty {
                withAnimation(flightAnim) {
                    for id in wave.trailingBatchIDs {
                        self.itemIsListByID[id] = isList
                    }
                }
            }
        }

        let settleNs = UInt64(max(0.18, totalTransitionSeconds) * 1_000_000_000.0)
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: settleNs)
            guard let self, !Task.isCancelled, self.generation == activeGeneration else { return }
            // Every item already equals `targetIsList`, so clearing the sparse override map
            // causes zero visual change while restoring O(0) resting overhead for 120 Hz scroll.
            self.itemIsListByID.removeAll(keepingCapacity: false)
            self.inFlightIDs.removeAll(keepingCapacity: false)
            self.isMorphing = false
        }
    }
}

// MARK: - Animatable Arc Flight & Typography Morph Modifiers

/// Bends a straight Grid ↔ List layout interpolation into the reference sine arc:
/// lateral swing, upward lift, gentle tilt, and mid-flight swell peaking at `progress = 0.5`
/// and vanishing identically to zero at both endpoints (`0` and `1`).
public struct JadeGridListMorphArcModifier: ViewModifier, Animatable {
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

    public func body(content: Content) -> some View {
        let s = sin(.pi * progress)
        return content
            .scaleEffect(1 + swell * s)
            .rotationEffect(.degrees(tilt * Double(s)))
            .offset(x: side * s, y: lift * s)
    }
}

/// Morphs typography across Grid ↔ List with a GPU-only mid-flight opacity breath
/// (`opacity: 1 - 0.42 * breath`) and a single discrete font/tracking switch at `progress == 0.5`.
/// Avoids per-frame CoreText re-shaping and offscreen Gaussian `.blur()` passes so large lists
/// stay locked at 120 fps while keeping crisp native glyph metrics at both settled endpoints.
public struct JadeGridListMorphTypeModifier: ViewModifier, Animatable {
    public nonisolated var progress: CGFloat
    public let fromSize: CGFloat
    public let toSize: CGFloat
    public let weight: Font.Weight
    public let trackFrom: CGFloat
    public let trackTo: CGFloat

    public nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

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
        let clamped = min(max(progress, 0), 1)
        let breath = abs(sin(.pi * clamped))
        let useTarget = clamped >= 0.5
        let size = useTarget ? toSize : fromSize
        let track = useTarget ? trackTo : trackFrom
        return content
            .font(.system(size: max(size, 6), weight: weight))
            .tracking(track)
            .opacity(Double(1 - 0.42 * breath))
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
                subviews[idx].place(
                    at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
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
        .jadeCursor(.pointer)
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
            .jadeCursor(.pointer)
            .animation(
                JadeMotion.resolveSpring(
                    JadeMotion.Hero.layoutMorphPressSpring,
                    reduceMotion: reduceMotion
                ),
                value: configuration.isPressed
            )
    }
}

