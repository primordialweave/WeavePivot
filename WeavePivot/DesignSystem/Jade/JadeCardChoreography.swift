import AppKit
import Foundation
import SwiftUI
import WeavePluginKit

// MARK: - Site-Wide Celadon Jade Card Cascade & Zero-Reflow Filter FLIP Choreography
//
// Provides two orthogonal 120 Hz GPU-composited card motion primitives across Main Hub workbenches
// (Desk, Clipboard, Toolbox, Captures, Flow) and Weave Island / Golden Weft (`MOTION_STANDARD` V3.1):
// 1. **Jade Card Cascade**: Row-grouped micro-staggered card settle (`<= 12` viewport cards, `<= 108 ms`
//    ceiling) on warm tab activation and in-page category/group switches — single-token wave submission
//    with zero per-item timers and zero `Layout` reflow.
// 2. **Jade Filter Reflow**: Zero-`matchedGeometryEffect` (`MOT-10`) analytical GPU FLIP translation for
//    surviving cards (`Spring(duration: 0.22, bounce: 0.0)`) with closed-form C¹ mid-typing interruption
//    plus soft bloom-in / crisp scale-fade transitions for newly matched and filtered-out cards.

public enum JadeCardChoreography {
    public enum CascadeAxis: Sendable, Equatable {
        case vertical(distance: CGFloat = 8)
        case horizontal(distance: CGFloat = 10)

        public var initialOffset: CGSize {
            switch self {
            case .vertical(let d): CGSize(width: 0, height: d)
            case .horizontal(let d): CGSize(width: d, height: 0)
            }
        }
    }

    // MARK: - Canonical Springs & Caps

    /// Warm celadon card settle spring (`220 ms`, subtle `0.06` cushion).
    public static let cascadeSpring = Spring(duration: 0.22, bounce: 0.06)
    /// Fluid FLIP glide spring for list & sidebar filter reorganization (`300 ms`, subtle `0.10` cushion).
    public static let filterReflowSpring = Spring(duration: 0.30, bounce: 0.10)
    /// Continuous curved-arc FLIP flight spring for 2D card grid/list search & filter reorganization (`360 ms`, `0.14` cushion).
    public static let filterFlightSpring = Spring(duration: 0.36, bounce: 0.14)
    /// Gentle entrance bloom for newly matched / restored cards (`200 ms`).
    public static let filterBloomSpring = Spring(duration: 0.20, bounce: 0.05)

    public static let cascadeAnimation = Animation.spring(cascadeSpring)
    public static let filterReflowAnimation = Animation.spring(filterReflowSpring)
    public static let filterFlightAnimation = Animation.spring(filterFlightSpring)
    public static let filterBloomAnimation = Animation.spring(filterBloomSpring)

    public static let defaultGridCascadeLimit = 12
    public static let defaultListCascadeLimit = 10
    public static let defaultIslandCascadeLimit = 8

    /// Hard cap on total wave delay so high-frequency tab switching never feels sluggish (`108 ms`).
    public static let maxCascadeDelaySeconds: Double = 0.108
    public static let maxFilterBloomDelaySeconds: Double = 0.072
    public static let minimumFlipDistancePoints: CGFloat = 1.5
    public static let cascadeCooldownSeconds: TimeInterval = 0.16

    // MARK: - Pure Deterministic Wave & Interruption Math

    /// Computes row-grouped stagger delay (`row * 22 ms + col * 10 ms`, capped at `108 ms`)
    /// so cards land in cohesive horizontal waves rather than a slow single-file queue.
    public static func cascadeDelay(
        index: Int,
        columns: Int,
        rhythm: MotionRhythm = JadeMotion.currentRhythm,
        maxItems: Int = defaultGridCascadeLimit
    ) -> Double {
        guard index >= 0, index < maxItems, rhythm != .reduced else { return 0 }
        let cols = max(1, columns)
        let row = index / cols
        let col = index % cols
        let raw = Double(row) * 0.022 + Double(col) * 0.010
        return min(maxCascadeDelaySeconds, raw) * rhythm.durationScale
    }

    /// Computes micro-stagger delay for newly matched cards blooming into a filtered grid/list.
    public static func filterBloomDelay(
        enterOrder: Int,
        rhythm: MotionRhythm = JadeMotion.currentRhythm,
        maxStaggered: Int = 8
    ) -> Double {
        guard enterOrder >= 0, enterOrder < maxStaggered, rhythm != .reduced else { return 0 }
        let raw = min(maxFilterBloomDelaySeconds, Double(enterOrder) * 0.011)
        return raw * rhythm.durationScale
    }

    /// Closed-form remaining displacement fraction `(1 + ωt) * e^(-ωt)` of a critically damped
    /// WWDC23 spring (`ω = 2π / duration`) starting from zero initial velocity.
    /// Enables exact zero-jump C¹ mid-flight retargeting during rapid continuous search typing.
    public static func remainingFlipFraction(
        elapsed: TimeInterval,
        duration: TimeInterval
    ) -> CGFloat {
        guard duration > 0.001, elapsed > 0 else { return elapsed <= 0 ? 1.0 : 0.0 }
        if elapsed >= duration * 1.35 {
            return 0.0
        }
        let omega = (2.0 * Double.pi) / duration
        let u = omega * elapsed
        let remaining = (1.0 + u) * exp(-u)
        if remaining <= 0.004 {
            return 0.0
        }
        return CGFloat(min(1.0, max(0.0, remaining)))
    }

    /// Asymmetric insertion/removal transition for filtered card grids & lists (`MOT-05` / `MOT-10` compliant).
    public static func filterTransition(reduceMotion: Bool) -> AnyTransition {
        if reduceMotion || JadeMotion.currentRhythm == .reduced {
            return .identity
        }
        return .asymmetric(
            insertion: .scale(scale: 0.955).combined(with: .opacity),
            removal: .scale(scale: 0.94).combined(with: .opacity)
        )
    }
}

// MARK: - Nonisolated GPU Affine Transform GeometryEffect (`SE-0470` Compliant)

/// Zero-reflow 120 Hz GPU translation + center-anchored uniform scale `GeometryEffect`.
public struct JadeCardChoreographyEffect: GeometryEffect {
    public nonisolated var offsetX: CGFloat
    public nonisolated var offsetY: CGFloat
    public nonisolated var scale: CGFloat

    public nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(offsetX, offsetY), scale) }
        set {
            offsetX = newValue.first.first
            offsetY = newValue.first.second
            scale = newValue.second
        }
    }

    public init(offsetX: CGFloat = 0, offsetY: CGFloat = 0, scale: CGFloat = 1.0) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.scale = scale
    }

    public nonisolated func effectValue(size: CGSize) -> ProjectionTransform {
        let hasOffset = abs(offsetX) >= 0.05 || abs(offsetY) >= 0.05
        let hasScale = abs(scale - 1.0) >= 0.0005
        guard hasOffset || hasScale else {
            return ProjectionTransform(.identity)
        }
        let cx = size.width * 0.5
        let cy = size.height * 0.5
        var transform = CGAffineTransform(translationX: offsetX + cx, y: offsetY + cy)
        if hasScale {
            transform = transform.scaledBy(x: scale, y: scale)
        }
        transform = transform.translatedBy(x: -cx, y: -cy)
        return ProjectionTransform(transform)
    }
}

// MARK: - Analytical FLIP + Cascade Coordinator (Desk & Clipboard High-Density Canvas)

@MainActor
public final class JadeCardChoreographyCoordinator<ID: Hashable & Sendable> {
    @MainActor
    @Observable
    public final class ItemSlot {
        public var offsetX: CGFloat = 0
        public var offsetY: CGFloat = 0
        public var scale: CGFloat = 1.0
        public var opacity: Double = 1.0
        public var activeAnimation: Animation? = nil

        /// Monotonic parity (`0` ↔ `1`) driving a zero-coalescing `sin(π · p)` curved FLIP arc
        /// (`JadeGridListMorphArcModifier`) whenever a surviving card flies to a new search/filter slot.
        public var flipArcParity: CGFloat = 0
        public var flipArcActive: Bool = false
        @ObservationIgnored public var flipArcSide: CGFloat = 0
        @ObservationIgnored public var flipArcLift: CGFloat = 0
        @ObservationIgnored public var flipArcTilt: Double = 0
        @ObservationIgnored public var flipArcSwell: CGFloat = 0
        @ObservationIgnored public var flipArcAnimation: Animation? = nil

        @ObservationIgnored var flightStartUptime: TimeInterval = 0
        @ObservationIgnored var flightInitialOffset: CGSize = .zero
        @ObservationIgnored var flightDuration: TimeInterval = 0

        public init() {}

        public var isInFlight: Bool {
            flipArcActive || abs(offsetX) >= 0.5 || abs(offsetY) >= 0.5 || abs(scale - 1.0) >= 0.002
        }

        fileprivate func snapToRest() {
            if offsetX != 0 { offsetX = 0 }
            if offsetY != 0 { offsetY = 0 }
            if scale != 1.0 { scale = 1.0 }
            if opacity != 1.0 { opacity = 1.0 }
            if activeAnimation != nil { activeAnimation = nil }
            if flipArcActive { flipArcActive = false }
            flipArcSide = 0
            flipArcLift = 0
            flipArcTilt = 0
            flipArcSwell = 0
            flipArcAnimation = nil
            flightInitialOffset = .zero
            flightDuration = 0
        }
    }

    private var slots: [ID: ItemSlot] = [:]
    private var lastRectsByID: [ID: CGRect] = [:]
    private var lastOrderedIDs: [ID] = []
    private var lastIsList: Bool?
    private var lastGroupSignature: String?
    private var lastSpanWidth: CGFloat = 0
    private var lastColumnCount: Int = 1
    private var pendingGroupCascadeUntilUptime: TimeInterval = 0
    private var hadPopulatedBaseline = false
    private var lastCascadeUptime: TimeInterval = 0
    private var generation: UInt64 = 0
    private var settleCleanupTask: Task<Void, Never>?
    private var delayedSettleTask: Task<Void, Never>?

    /// Minimum discrete container width step (`pt`) that triggers pure-GPU geometry FLIP when
    /// `orderedIDs` is unchanged (e.g. sidebar collapse `158 ↔ 82 pt`), while suppressing
    /// per-frame micro-steps (`1–16 pt`) during live manual window dragging.
    public static var minimumDiscreteWidthFlipDelta: CGFloat { 22.0 }

    /// Allows deterministic unit tests to drive choreography without requiring a live `NSApplication` window.
    public var allowsHeadlessExecution = false

    public init() {}

    /// Always returns a stable per-ID `ItemSlot` so mounted views observe the exact slot mutated
    /// when `reconcileLayout` later fires on search/filter changes (prevents orphaned `settledSlot` leaks).
    public func slot(for id: ID) -> ItemSlot {
        acquireSlot(for: id)
    }

    private var canRunLiveAnimations: Bool {
        if allowsHeadlessExecution { return true }
        return NSApp != nil && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    private func acquireSlot(for id: ID) -> ItemSlot {
        if let existing = slots[id] {
            return existing
        }
        let created = ItemSlot()
        slots[id] = created
        return created
    }

    /// Triggers a single-token row-grouped cascade settle across the leading viewport cards (`<= maxItems`).
    public func triggerCascade(
        orderedIDs: [ID],
        columns: Int,
        maxItems: Int = JadeCardChoreography.defaultGridCascadeLimit,
        axis: JadeCardChoreography.CascadeAxis = .vertical(distance: 8),
        isTabEntry: Bool,
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        let resolvedRhythm = rhythm ?? JadeMotion.currentRhythm
        guard canRunLiveAnimations,
              !reduceMotion,
              resolvedRhythm != .reduced,
              !orderedIDs.isEmpty else {
            return
        }
        if isTabEntry && lastCascadeUptime > 0 && (now - lastCascadeUptime) < JadeCardChoreography.cascadeCooldownSeconds {
            return
        }
        lastCascadeUptime = now
        generation &+= 1
        let expectedGen = generation
        settleCleanupTask?.cancel()

        let cap = max(1, maxItems)
        let leading = Array(orderedIDs.prefix(cap))
        let startOffset = axis.initialOffset
        let startOpacity: Double = isTabEntry ? 0.08 : 0.18

        var snapTx = Transaction()
        snapTx.disablesAnimations = true
        snapTx.animation = nil
        withTransaction(snapTx) {
            for id in leading {
                let itemSlot = acquireSlot(for: id)
                itemSlot.activeAnimation = nil
                itemSlot.offsetX = startOffset.width
                itemSlot.offsetY = startOffset.height
                itemSlot.scale = 0.972
                itemSlot.opacity = startOpacity
                itemSlot.flightInitialOffset = .zero
                itemSlot.flightDuration = 0
            }
        }

        let baseAnim = JadeMotion.resolve(
            JadeCardChoreography.cascadeAnimation,
            reduceMotion: false,
            rhythm: resolvedRhythm
        )
        let settleBlock: @MainActor () -> Void = { [weak self] in
            guard let self, self.generation == expectedGen else { return }
            for (index, id) in leading.enumerated() {
                guard let itemSlot = self.slots[id] else { continue }
                let delay = JadeCardChoreography.cascadeDelay(
                    index: index,
                    columns: columns,
                    rhythm: resolvedRhythm,
                    maxItems: cap
                )
                itemSlot.activeAnimation = delay > 0 ? baseAnim?.delay(delay) : baseAnim
                itemSlot.offsetX = 0
                itemSlot.offsetY = 0
                itemSlot.scale = 1.0
                itemSlot.opacity = 1.0
            }
            self.scheduleSlotPruning(expectedGeneration: expectedGen, keepIDs: Set(orderedIDs.prefix(24)))
        }

        if allowsHeadlessExecution {
            settleBlock()
        } else {
            delayedSettleTask?.cancel()
            delayedSettleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let self, self.generation == expectedGen else { return }
                settleBlock()
            }
        }
    }

    /// Reconciles analytical card slot rectangles across async & sync search, tag, kind, sort,
    /// deletion, and group transitions without racing debounced SQLite queries.
    /// - When `usesLayoutPositionAnimation == true`, the enclosing `Layout` (`JadeGridListMorphLayout`
    ///   or `JadeUniformGridLayout`) already animates `(x, y)` continuously from Frame 0 with native
    ///   `C¹` interruption, so this coordinator enriches surviving moving cards with a subtle curved
    ///   sine-arc flight (`flipArcParity` `0 ↔ 1`, lateral swing, upward lift, directional tilt, and
    ///   mid-flight swell) without double-translating.
    /// - When `usesLayoutPositionAnimation == false`, surviving cards glide via analytical GPU FLIP
    ///   (`offsetX/offsetY` + `C¹` mid-flight interruption) and newly matched cards bloom softly in.
    public func reconcileLayout(
        orderedIDs: [ID],
        rectsByID: [ID: CGRect],
        isList: Bool,
        groupSignature: String,
        isTabActive: Bool = true,
        isMorphingGridList: Bool,
        usesLayoutPositionAnimation: Bool = false,
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        let resolvedRhythm = rhythm ?? JadeMotion.currentRhythm
        let previousRects = lastRectsByID
        let previousOrdered = lastOrderedIDs
        let previousIDs = Set(previousOrdered)
        let previousGroup = lastGroupSignature
        let previousIsList = lastIsList
        let previousSpanWidth = lastSpanWidth
        let previousColumnCount = lastColumnCount
        let wasPopulated = hadPopulatedBaseline

        let layoutGeometryReady = orderedIDs.isEmpty || rectsByID.values.contains(where: { $0.width > 1 })
        let currentSpanWidth = Self.inferredSpanWidth(from: rectsByID)
        let currentColumnCount = isList ? 1 : max(1, Self.inferredColumnCount(from: rectsByID))
        if layoutGeometryReady {
            lastRectsByID = rectsByID
            lastOrderedIDs = orderedIDs
            lastIsList = isList
            lastSpanWidth = currentSpanWidth
            lastColumnCount = currentColumnCount
            if !orderedIDs.isEmpty {
                hadPopulatedBaseline = true
            }
        }
        lastGroupSignature = groupSignature

        let groupChanged = previousGroup != nil && previousGroup != groupSignature
        if groupChanged {
            pendingGroupCascadeUntilUptime = now + 0.65
        }

        guard wasPopulated,
              layoutGeometryReady,
              isTabActive,
              canRunLiveAnimations,
              !isMorphingGridList,
              previousIsList == nil || previousIsList == isList,
              !reduceMotion,
              resolvedRhythm != .reduced else {
            return
        }

        let columns = currentColumnCount

        // 1. In-page group switch (Pinboard / Smart Group / Source App / Workset):
        //    if the new group shares surviving items with the previous view (e.g. "All" -> Pinboard),
        //    fall through into FLIP flight so surviving cards glide continuously into place;
        //    only run a fresh wave cascade when the new group is completely disjoint.
        if pendingGroupCascadeUntilUptime > now && (orderedIDs != previousOrdered || groupChanged) {
            if orderedIDs != previousOrdered {
                pendingGroupCascadeUntilUptime = 0
                let hasSurvivingOverlap = orderedIDs.prefix(JadeGridListMorphWave.defaultMorphWindowLimit)
                    .contains { previousIDs.contains($0) }
                if !hasSurvivingOverlap {
                    let maxItems = isList
                        ? JadeCardChoreography.defaultListCascadeLimit
                        : JadeCardChoreography.defaultGridCascadeLimit
                    triggerCascade(
                        orderedIDs: orderedIDs,
                        columns: columns,
                        maxItems: maxItems,
                        isTabEntry: false,
                        reduceMotion: reduceMotion,
                        rhythm: resolvedRhythm,
                        now: now
                    )
                    return
                }
            }
        }

        // 2. Search / Filter / Tag / Sort / Mutation Reflow, OR discrete geometry FLIP
        //    (e.g., sidebar collapse 158 ↔ 82 pt, inspector toggle, or column-count change).
        guard !orderedIDs.isEmpty else { return }
        let orderChanged = orderedIDs != previousOrdered
        let hasDiscreteGeometryShift = !orderChanged && previousSpanWidth > 1 && currentSpanWidth > 1 && (
            abs(currentSpanWidth - previousSpanWidth) >= Self.minimumDiscreteWidthFlipDelta
                || currentColumnCount != previousColumnCount
        )
        guard orderChanged || hasDiscreteGeometryShift else {
            return
        }

        generation &+= 1
        let expectedGen = generation
        settleCleanupTask?.cancel()
        delayedSettleTask?.cancel()

        // 2a. Layout-animated FLIP path: enclosing `Layout` animates `(x, y)` continuously from
        //     Frame 0; enrich moving cards with a curved sine-arc flight (`flipArcParity` 0 ↔ 1).
        if usesLayoutPositionAnimation && orderChanged {
            var arcCount = 0
            for id in orderedIDs.prefix(JadeGridListMorphWave.defaultMorphWindowLimit) {
                guard previousIDs.contains(id),
                      let oldRect = previousRects[id],
                      let newRect = rectsByID[id],
                      oldRect.width > 1,
                      newRect.width > 1 else {
                    continue
                }
                let moveDX = newRect.midX - oldRect.midX
                let moveDY = newRect.midY - oldRect.midY
                let distance = hypot(moveDX, moveDY)
                guard distance >= 16.0 else { continue }

                let strength = min(1.0, max(0.32, (distance - 16.0) / 220.0))
                let swingSign: CGFloat = abs(moveDX) >= 8.0
                    ? (moveDX > 0 ? 1.0 : -1.0)
                    : (moveDY < 0 ? 1.0 : -1.0)
                let side = swingSign * (11.0 * strength)
                let lift = -7.0 * strength
                let tilt = Double(min(max(moveDX / 140.0, -2.4), 2.4)) * Double(strength)
                let swell = 0.036 * strength
                let arcAnim = JadeMotion.resolve(
                    JadeCardChoreography.filterFlightAnimation,
                    reduceMotion: false,
                    rhythm: resolvedRhythm
                )

                let itemSlot = acquireSlot(for: id)
                itemSlot.flipArcSide = side
                itemSlot.flipArcLift = lift
                itemSlot.flipArcTilt = tilt
                itemSlot.flipArcSwell = swell
                itemSlot.flipArcAnimation = arcAnim
                itemSlot.flipArcActive = true
                itemSlot.flipArcParity = itemSlot.flipArcParity < 0.5 ? 1.0 : 0.0
                arcCount += 1
            }
            if arcCount > 0 {
                JadeTransitionActivity.shared.markTransition(duration: 0.42)
                scheduleSlotPruning(expectedGeneration: expectedGen, keepIDs: Set(orderedIDs.prefix(24)))
            }
            return
        }

        var displacedEntries: [(id: ID, distance: CGFloat)] = []
        var bloomingIDs: [(id: ID, order: Int)] = []
        var enterCounter = 0

        var snapTx = Transaction()
        snapTx.disablesAnimations = true
        snapTx.animation = nil
        withTransaction(snapTx) {
            for (index, id) in orderedIDs.prefix(JadeGridListMorphWave.defaultMorphWindowLimit).enumerated() {
                if previousIDs.contains(id),
                   let oldRect = previousRects[id],
                   let newRect = rectsByID[id],
                   oldRect.width > 1,
                   newRect.width > 1 {
                    let existingSlot = slots[id]
                    let rem: CGFloat = if let existingSlot, existingSlot.flightDuration > 0 {
                        JadeCardChoreography.remainingFlipFraction(
                            elapsed: now - existingSlot.flightStartUptime,
                            duration: existingSlot.flightDuration
                        )
                    } else {
                        0
                    }
                    let visualOldMidX = oldRect.midX + (existingSlot?.flightInitialOffset.width ?? 0) * rem
                    let visualOldMidY = oldRect.midY + (existingSlot?.flightInitialOffset.height ?? 0) * rem
                    let dx = min(max(visualOldMidX - newRect.midX, -560), 560)
                    let dy = min(max(visualOldMidY - newRect.midY, -560), 560)
                    let distance = hypot(dx, dy)
                    if distance >= JadeCardChoreography.minimumFlipDistancePoints {
                        let flightDuration = JadeMotion.distanceScaledDuration(distance: distance) * resolvedRhythm.durationScale
                        let itemSlot = acquireSlot(for: id)
                        itemSlot.activeAnimation = nil
                        itemSlot.offsetX = dx
                        itemSlot.offsetY = dy
                        itemSlot.scale = 1.0
                        itemSlot.opacity = 1.0
                        itemSlot.flightStartUptime = now
                        itemSlot.flightInitialOffset = CGSize(width: dx, height: dy)
                        itemSlot.flightDuration = flightDuration
                        displacedEntries.append((id: id, distance: distance))
                    } else if let existingSlot {
                        existingSlot.snapToRest()
                    }
                } else if orderChanged && index < JadeCardChoreography.defaultGridCascadeLimit {
                    let itemSlot = acquireSlot(for: id)
                    itemSlot.activeAnimation = nil
                    itemSlot.offsetX = 0
                    itemSlot.offsetY = 6
                    itemSlot.scale = 0.952
                    itemSlot.opacity = 0.08
                    itemSlot.flightInitialOffset = .zero
                    itemSlot.flightDuration = 0
                    bloomingIDs.append((id: id, order: enterCounter))
                    enterCounter += 1
                }
            }
        }

        guard !displacedEntries.isEmpty || !bloomingIDs.isEmpty else { return }

        let bloomBaseAnim = JadeMotion.resolve(
            JadeCardChoreography.filterBloomAnimation,
            reduceMotion: false,
            rhythm: resolvedRhythm
        )

        let settleBlock: @MainActor () -> Void = { [weak self] in
            guard let self, self.generation == expectedGen else { return }
            for entry in displacedEntries {
                guard let itemSlot = self.slots[entry.id] else { continue }
                itemSlot.activeAnimation = JadeMotion.resolveSpring(
                    JadeMotion.layoutFlightSpring(distance: entry.distance),
                    reduceMotion: false,
                    rhythm: resolvedRhythm
                )
                itemSlot.offsetX = 0
                itemSlot.offsetY = 0
                itemSlot.scale = 1.0
                itemSlot.opacity = 1.0
            }
            for entry in bloomingIDs {
                guard let itemSlot = self.slots[entry.id] else { continue }
                let delay = JadeCardChoreography.filterBloomDelay(
                    enterOrder: entry.order,
                    rhythm: resolvedRhythm
                )
                itemSlot.activeAnimation = delay > 0 ? bloomBaseAnim?.delay(delay) : bloomBaseAnim
                itemSlot.offsetX = 0
                itemSlot.offsetY = 0
                itemSlot.scale = 1.0
                itemSlot.opacity = 1.0
            }
            self.scheduleSlotPruning(expectedGeneration: expectedGen, keepIDs: Set(orderedIDs.prefix(24)))
        }

        if allowsHeadlessExecution {
            settleBlock()
        } else {
            delayedSettleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let self, self.generation == expectedGen else { return }
                settleBlock()
            }
        }
    }

    private static func inferredColumnCount(from rectsByID: [ID: CGRect]) -> Int {
        guard let minY = rectsByID.values.map(\.minY).min() else { return 1 }
        return max(1, rectsByID.values.filter { abs($0.minY - minY) < 2.0 }.count)
    }

    private static func inferredSpanWidth(from rectsByID: [ID: CGRect]) -> CGFloat {
        guard let minX = rectsByID.values.map(\.minX).min(),
              let maxX = rectsByID.values.map(\.maxX).max() else { return 0 }
        return max(0, maxX - minX)
    }

    public func resetImmediately() {
        generation &+= 1
        settleCleanupTask?.cancel()
        settleCleanupTask = nil
        delayedSettleTask?.cancel()
        delayedSettleTask = nil
        var tx = Transaction()
        tx.disablesAnimations = true
        tx.animation = nil
        withTransaction(tx) {
            for slot in slots.values {
                slot.snapToRest()
            }
        }
    }

    private func scheduleSlotPruning(expectedGeneration: UInt64, keepIDs: Set<ID>) {
        guard !allowsHeadlessExecution else { return }
        settleCleanupTask?.cancel()
        settleCleanupTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(480), tolerance: .milliseconds(40))
            guard !Task.isCancelled, let self, self.generation == expectedGeneration else { return }
            for (id, slot) in self.slots {
                slot.activeAnimation = nil
                slot.flipArcActive = false
                slot.flipArcAnimation = nil
                slot.flightDuration = 0
                slot.flightInitialOffset = .zero
                if !keepIDs.contains(id) {
                    self.slots.removeValue(forKey: id)
                }
            }
        }
    }
}

// MARK: - Lightweight Single-Token Cascade Wave (Toolbox, Captures, Flow & Weave Island)

@MainActor
@Observable
public final class JadeSimpleCascadeWave {
    public private(set) var isSettled: Bool = true
    public private(set) var startOpacity: Double = 1.0

    @ObservationIgnored private var generation: UInt64 = 0
    @ObservationIgnored private var lastTriggerUptime: TimeInterval = 0
    @ObservationIgnored public var allowsHeadlessExecution = false

    public init() {}

    public func trigger(
        isTabEntry: Bool = false,
        reduceMotion: Bool,
        rhythm: MotionRhythm? = nil,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        let resolvedRhythm = rhythm ?? JadeMotion.currentRhythm
        let canRun = allowsHeadlessExecution
            || (NSApp != nil && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil)
        guard canRun, !reduceMotion, resolvedRhythm != .reduced else {
            if !isSettled { snapSettled() }
            return
        }
        if isTabEntry && lastTriggerUptime > 0 && (now - lastTriggerUptime) < JadeCardChoreography.cascadeCooldownSeconds {
            return
        }
        lastTriggerUptime = now
        generation &+= 1
        let expectedGen = generation

        var tx = Transaction()
        tx.disablesAnimations = true
        tx.animation = nil
        withTransaction(tx) {
            startOpacity = isTabEntry ? 0.08 : 0.18
            isSettled = false
        }

        let settle: @MainActor () -> Void = { [weak self] in
            guard let self, self.generation == expectedGen else { return }
            self.isSettled = true
        }
        if allowsHeadlessExecution {
            settle()
        } else {
            DispatchQueue.main.async(execute: settle)
        }
    }

    public func snapSettled() {
        generation &+= 1
        guard !isSettled else { return }
        var tx = Transaction()
        tx.disablesAnimations = true
        tx.animation = nil
        withTransaction(tx) {
            isSettled = true
        }
    }
}

private struct JadeCardSlotChoreographyModifier<ID: Hashable & Sendable>: ViewModifier {
    let slot: JadeCardChoreographyCoordinator<ID>.ItemSlot

    func body(content: Content) -> some View {
        // Native `.scaleEffect` + `.offset` + `.opacity` lower directly to WindowServer CoreAnimation
        // `CASpringAnimation`s; `JadeGridListMorphArcModifier` adds a pure affine curved sine-arc
        // (`sin(π · p)`) during search/filter FLIP flights without triggering layout re-measurement.
        content
            .animation(slot.flipArcAnimation) { view in
                view.jadeMorphArcFlight(
                    progress: slot.flipArcParity,
                    side: slot.flipArcSide,
                    lift: slot.flipArcLift,
                    tilt: slot.flipArcTilt,
                    swell: slot.flipArcSwell
                )
            }
            .animation(slot.activeAnimation) { view in
                view
                    .scaleEffect(slot.scale)
                    .offset(x: slot.offsetX, y: slot.offsetY)
                    .opacity(slot.opacity)
            }
            .zIndex(slot.isInFlight ? 2 : 0)
    }
}

private struct JadeSimpleCardCascadeModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let wave: JadeSimpleCascadeWave
    let index: Int
    let columns: Int
    let maxItems: Int
    let axis: JadeCardChoreography.CascadeAxis

    func body(content: Content) -> some View {
        if index < 0 || index >= maxItems {
            content
        } else {
            let settled = wave.isSettled || reduceMotion
            let start = axis.initialOffset
            let delay = JadeCardChoreography.cascadeDelay(
                index: index,
                columns: columns,
                maxItems: maxItems
            )
            let anim: Animation? = settled
                ? JadeMotion.resolve(JadeCardChoreography.cascadeAnimation, reduceMotion: reduceMotion).map {
                    delay > 0 ? $0.delay(delay) : $0
                }
                : nil
            content.animation(anim) { view in
                view
                    .scaleEffect(settled ? 1.0 : 0.974)
                    .offset(
                        x: settled ? 0 : start.width,
                        y: settled ? 0 : start.height
                    )
                    .opacity(settled ? 1.0 : wave.startOpacity)
            }
        }
    }
}

// MARK: - 3-Tier Staged Page Emergence (Chrome / Primary / Inspector)

/// Semantic emergence tiers for staged page entry (replaces whole-page lateral/vertical translation).
///
/// Each tier lowers exclusively to WindowServer GPU transforms (`scaleEffect` + `offset` + `opacity`)
/// driven by the page's single-token `JadeSimpleCascadeWave`, tightened to finish inside the
/// `JadeWarmTabDeck` `170 ms` master timeline (`185 ms / bounce 0.0`, stagger `0 / 10 / 20 ms`):
/// - `.chrome`: top toolbars, search capsules, filter rails, section headers (`0 ms`, `scale 0.992`, `offsetY 4 pt`)
/// - `.primary`: leading/main list, canvas, or settings scroll body (`+10 ms`, `scale 0.988`, `offsetY 6 pt`)
/// - `.inspector`: trailing detail/preview inspector column (`+20 ms`, `scale 0.985`, `offsetX 5 pt`, `offsetY 3 pt`)
public enum JadeStageLayer: Equatable, Sendable {
    case chrome
    case primary
    case inspector

    public var delay: Double {
        switch self {
        case .chrome: 0.0
        case .primary: 0.010
        case .inspector: 0.020
        }
    }

    public var initialScale: CGFloat {
        switch self {
        case .chrome: 0.992
        case .primary: 0.988
        case .inspector: 0.985
        }
    }

    public var initialOffset: CGSize {
        switch self {
        case .chrome: CGSize(width: 0, height: 4)
        case .primary: CGSize(width: 0, height: 6)
        case .inspector: CGSize(width: 5, height: 3)
        }
    }

    public var anchor: UnitPoint {
        switch self {
        case .chrome: .top
        case .primary: .center
        case .inspector: .trailing
        }
    }

    public var minimumStartOpacity: Double {
        switch self {
        case .chrome: 0.28
        case .primary: 0.16
        case .inspector: 0.12
        }
    }
}

public enum JadeStageChoreography {
    /// Critically damped stage reveal aligned with the `170 ms` master deck timeline (zero overshoot, zero 322 ms tail).
    public static let stageAnimation: Animation = .spring(duration: 0.185, bounce: 0.0)

    @MainActor
    public static func scaledDelay(
        for layer: JadeStageLayer,
        rhythm: MotionRhythm? = nil
    ) -> Double {
        let resolvedRhythm = rhythm ?? JadeMotion.currentRhythm
        guard resolvedRhythm != .reduced else { return 0 }
        return layer.delay * resolvedRhythm.durationScale
    }

    /// In-place cross-dissolve with subtle breath (`0.986 -> 1.0`) for right-column inspector
    /// previews, metadata blocks, and Flow canvas switches when selection changes.
    public static func inspectorSwapTransition(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.986, anchor: .center)),
            removal: .opacity.combined(with: .scale(scale: 0.992, anchor: .center))
        )
    }

    /// Asymmetric spring lift from bottom for floating multi-select action bars.
    public static func floatingDockTransition(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.96, anchor: .bottom))
                .combined(with: .offset(y: 12)),
            removal: .opacity
                .combined(with: .scale(scale: 0.975, anchor: .bottom))
                .combined(with: .offset(y: 6))
        )
    }

    /// Spatial depth zoom drill-down when entering a focused workbench (e.g. Toolbox tool).
    public static func workbenchDrillTransition(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.965, anchor: .center)),
            removal: .opacity.combined(with: .scale(scale: 0.975, anchor: .center))
        )
    }

    /// Companion spatial recede transition for the overview grid behind a drilled-in workbench.
    public static func overviewZoomTransition(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 1.018, anchor: .center)),
            removal: .opacity.combined(with: .scale(scale: 1.022, anchor: .center))
        )
    }

    /// Crisp vertical bloom/collapse for Flow workflow step card insertions and removals.
    public static func stepCardTransition(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .scale(scale: 0.96, anchor: .top))
                .combined(with: .offset(y: -6)),
            removal: .opacity
                .combined(with: .scale(scale: 0.95, anchor: .center))
        )
    }

    /// Directional sibling page slide for previews and multi-file bundles (`PAT-HERO`, V3.2).
    /// `direction >= 0` slides next item in from the trailing edge; `< 0` slides previous item in from leading.
    /// Pass `animatesScale: false` when wrapping AppKit `NSScrollView` / `QLPreviewView` detail hosts.
    public static func directionalPageTransition(
        direction: Int,
        distance: CGFloat = 26,
        animatesScale: Bool = true,
        reduceMotion: Bool
    ) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        let sign: CGFloat = direction >= 0 ? 1 : -1
        let insertion = AnyTransition.opacity.combined(with: .offset(x: sign * distance))
        let removal = AnyTransition.opacity.combined(with: .offset(x: -sign * distance * 0.72))
        if animatesScale {
            return .asymmetric(
                insertion: insertion.combined(with: .scale(scale: 0.988, anchor: .center)),
                removal: removal.combined(with: .scale(scale: 0.992, anchor: .center))
            )
        }
        return .asymmetric(insertion: insertion, removal: removal)
    }
}

private struct JadeStageRevealModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let wave: JadeSimpleCascadeWave
    let layer: JadeStageLayer
    let animatesScale: Bool
    let animatesOpacity: Bool

    func body(content: Content) -> some View {
        let settled = wave.isSettled || reduceMotion
        let start = layer.initialOffset
        let delay = JadeStageChoreography.scaledDelay(for: layer)
        let anim: Animation? = settled
            ? JadeMotion.resolve(JadeStageChoreography.stageAnimation, reduceMotion: reduceMotion).map {
                delay > 0 ? $0.delay(delay) : $0
            }
            : nil
        content.animation(anim) { view in
            view
                .scaleEffect((settled || !animatesScale) ? 1.0 : layer.initialScale, anchor: layer.anchor)
                .offset(
                    x: settled ? 0 : start.width,
                    y: settled ? 0 : start.height
                )
                .opacity((settled || !animatesOpacity) ? 1.0 : max(layer.minimumStartOpacity, wave.startOpacity))
        }
    }
}

public extension View {
    /// Applies per-card analytical FLIP glide & wave cascade driven by `JadeCardChoreographyCoordinator`.
    func jadeCardChoreography<ID: Hashable & Sendable>(
        slot: JadeCardChoreographyCoordinator<ID>.ItemSlot
    ) -> some View {
        modifier(JadeCardSlotChoreographyModifier<ID>(slot: slot))
    }

    /// Applies lightweight single-token row-grouped cascade settle to the leading `maxItems` cards.
    func jadeCardCascade(
        wave: JadeSimpleCascadeWave,
        index: Int,
        columns: Int = 1,
        maxItems: Int = JadeCardChoreography.defaultGridCascadeLimit,
        axis: JadeCardChoreography.CascadeAxis = .vertical(distance: 8)
    ) -> some View {
        modifier(
            JadeSimpleCardCascadeModifier(
                wave: wave,
                index: index,
                columns: columns,
                maxItems: maxItems,
                axis: axis
            )
        )
    }

    /// Applies 3-tier staged emergence (`.chrome`, `.primary`, `.inspector`) synchronized with a
    /// page's `JadeSimpleCascadeWave` via scoped WindowServer CoreAnimation transforms.
    func jadeStageReveal(
        wave: JadeSimpleCascadeWave,
        layer: JadeStageLayer,
        animatesScale: Bool = true,
        animatesOpacity: Bool = true
    ) -> some View {
        modifier(
            JadeStageRevealModifier(
                wave: wave,
                layer: layer,
                animatesScale: animatesScale,
                animatesOpacity: animatesOpacity
            )
        )
    }

    /// Registers an interactive row or pill with an enclosing `.jadeGlidingSelectionRail(...)`.
    func jadeGlidingSelectionItem<ID: Hashable & Sendable>(
        _ id: ID,
        in coordinateSpace: String
    ) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: JadeGlidingSelectionFramesKey<ID>.self,
                    value: [id: proxy.frame(in: .named(coordinateSpace))]
                )
            }
        }
    }

    /// Hosts a single pure-GPU gliding selection indicator behind or over items registered via
    /// `.jadeGlidingSelectionItem(_:in:)` (`MOT-10` compliant: zero `.matchedGeometryEffect`).
    ///
    /// Place this modifier on the inner stack (inside any `ScrollView`) so scrolling never
    /// invalidates item coordinates in the named space. Pass `animatesChange: false` during rapid
    /// keyboard arrowing when Tier 0 instant snapping is desired, and `placement: .overlay` for
    /// opaque card lists where a single GPU selection border frame should glide over cards (`PAT-FRAME`).
    func jadeGlidingSelectionRail<ID: Hashable & Sendable, Indicator: View>(
        selection: ID?,
        in coordinateSpace: String,
        animation: Animation = JadeMotion.selectionFrame,
        fadeAnimation: Animation = JadeMotion.hover,
        animatesChange: Bool = true,
        placement: JadeGlidingRailPlacement = .background,
        @ViewBuilder indicator: @escaping (ID) -> Indicator
    ) -> some View {
        modifier(
            JadeGlidingSelectionRailModifier(
                selection: selection,
                coordinateSpace: coordinateSpace,
                animation: animation,
                fadeAnimation: fadeAnimation,
                animatesChange: animatesChange,
                placement: placement,
                indicator: indicator
            )
        )
    }
    /// Applies macOS 26+ hardware single-pass soft scroll edge fade (`ScrollEdgeEffectStyle.soft`)
    /// so cards and rows glide seamlessly beneath floating toolbars/headers with zero offscreen
    /// SwiftUI `.mask` overhead, falling back cleanly under `Reduce Transparency`.
    func jadeSoftScrollEdge(_ edges: Edge.Set = .top) -> some View {
        modifier(JadeSoftScrollEdgeModifier(edges: edges))
    }
}

private struct JadeSoftScrollEdgeModifier: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let edges: Edge.Set

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !reduceTransparency {
            content.scrollEdgeEffectStyle(.soft, for: edges)
        } else {
            content
        }
    }
}

/// Controls whether a gliding selection rail draws behind transparent rows or over opaque card tiles.
public enum JadeGlidingRailPlacement: Equatable, Sendable {
    case background
    case overlay
}

// MARK: - Zero-Blank Scroll-Aware Thumbnail Cross-Reveal (`PAT-SCROLL` / V3.2)

/// Renders a decoded `NSImage` thumbnail over an always-present recessed placeholder without ever
/// flashing blank frames. When a thumbnail finishes decoding asynchronously while stationary, it
/// performs a crisp `110 ms` pure-GPU opacity cross-reveal; when already cached on mount, during
/// active scrolling (`JadeScrollActivity.shared.isScrolling`), or under `Reduce Motion`, it swaps
/// instantaneously (`0 ms`) with zero animation debt.
public struct JadeThumbnailImageView<Placeholder: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let image: NSImage?
    public var alignment: Alignment
    public var cornerRadius: CGFloat
    @ViewBuilder public let placeholder: () -> Placeholder

    @State private var revealed: Bool
    @State private var shouldAnimateReveal = false

    public init(
        image: NSImage?,
        alignment: Alignment = .center,
        cornerRadius: CGFloat = 12,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.image = image
        self.alignment = alignment
        self.cornerRadius = cornerRadius
        self.placeholder = placeholder
        self._revealed = State(initialValue: image != nil)
    }

    public var body: some View {
        Group {
            if let image {
                // Zero-overdraw fast path: never keep `placeholder()` (which may contain `JadeGlyph`
                // Canvas or multi-line `Text`) mounted underneath an opaque decoded thumbnail.
                let effectiveAnim: Animation? = shouldAnimateReveal
                    ? JadeMotion.resolve(JadeMotion.thumbnailReveal, reduceMotion: reduceMotion)
                    : nil
                Color.clear
                    .background {
                        if !revealed {
                            JadePalette.recessedWell
                        }
                    }
                    .overlay(alignment: alignment) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .allowsHitTesting(false)
                    }
                    .animation(effectiveAnim) { view in
                        view.opacity(revealed ? 1.0 : 0.0)
                    }
                    .onAppear {
                        if !revealed {
                            shouldAnimateReveal = !reduceMotion && !JadeScrollActivity.shared.isScrolling
                            revealed = true
                        }
                    }
            } else {
                placeholder()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .clipShape(.rect(cornerRadius: cornerRadius))
        .onChange(of: image != nil) { _, hasImage in
            if hasImage {
                shouldAnimateReveal = !reduceMotion && !JadeScrollActivity.shared.isScrolling
                revealed = true
            } else {
                shouldAnimateReveal = false
                revealed = false
            }
        }
    }
}

// MARK: - Pure-GPU Gliding Selection Rail (MOT-10 Compliant)

/// Pure geometry helpers for `JadeGlidingSelectionRailModifier` (directly unit-testable).
public enum JadeGlidingSelectionGeometry {
    public static func resolvedFrame<ID: Hashable>(
        for selection: ID?,
        in frames: [ID: CGRect]
    ) -> CGRect? {
        guard let selection,
              let rect = frames[selection],
              rect.width > 0.5,
              rect.height > 0.5 else {
            return nil
        }
        return rect
    }

    public static func isSignificantlyDifferent(
        _ lhs: CGRect?,
        _ rhs: CGRect?,
        tolerance: CGFloat = 0.25
    ) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return false
        case (let a?, let b?):
            return abs(a.minX - b.minX) > tolerance
                || abs(a.minY - b.minY) > tolerance
                || abs(a.width - b.width) > tolerance
                || abs(a.height - b.height) > tolerance
        default:
            return true
        }
    }

    public static func shouldAnimateGlide(
        wasVisible: Bool,
        hasTarget: Bool,
        reduceMotion: Bool,
        animatesChange: Bool = true
    ) -> Bool {
        wasVisible && hasTarget && !reduceMotion && animatesChange
    }
}

private struct JadeGlidingSelectionFramesKey<ID: Hashable & Sendable>: PreferenceKey {
    static var defaultValue: [ID: CGRect] { [:] }

    static func reduce(value: inout [ID: CGRect], nextValue: () -> [ID: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

@MainActor
@Observable
private final class JadeGlidingRailModel<ID: Hashable & Sendable> {
    var renderedRect: CGRect?
    var renderedID: ID?
    var isVisible = false
    var glideAnimation: Animation?
    var animatesFrameSize = false
    var activeFadeAnimation: Animation?

    @ObservationIgnored var frames: [ID: CGRect] = [:]
    @ObservationIgnored var hasMountedInitialFrame = false

    func sync(
        targetID: ID?,
        animation: Animation,
        fadeAnimation: Animation,
        reduceMotion: Bool,
        animatesChange: Bool = true
    ) {
        if let targetID,
           let targetRect = JadeGlidingSelectionGeometry.resolvedFrame(for: targetID, in: frames) {
            if !hasMountedInitialFrame {
                var snapTx = Transaction()
                snapTx.disablesAnimations = true
                snapTx.animation = nil
                withTransaction(snapTx) {
                    glideAnimation = nil
                    animatesFrameSize = false
                    activeFadeAnimation = nil
                    renderedID = targetID
                    renderedRect = targetRect
                    isVisible = true
                }
                hasMountedInitialFrame = true
                return
            }

            if !isVisible {
                var snapTx = Transaction()
                snapTx.disablesAnimations = true
                snapTx.animation = nil
                withTransaction(snapTx) {
                    glideAnimation = nil
                    animatesFrameSize = false
                    renderedID = targetID
                    renderedRect = targetRect
                }
                activeFadeAnimation = JadeMotion.resolve(fadeAnimation, reduceMotion: reduceMotion)
                isVisible = true
                return
            }

            if renderedID != targetID
                || JadeGlidingSelectionGeometry.isSignificantlyDifferent(renderedRect, targetRect) {
                let previousWidth = renderedRect?.width ?? targetRect.width
                let shouldAnimate = JadeGlidingSelectionGeometry.shouldAnimateGlide(
                    wasVisible: isVisible,
                    hasTarget: true,
                    reduceMotion: reduceMotion,
                    animatesChange: animatesChange
                )
                let resolvedAnim = shouldAnimate
                    ? JadeMotion.resolve(animation, reduceMotion: reduceMotion)
                    : nil
                // Keep vertical rails (constant/near-constant width) 100% GPU `.offset`-only so
                // `.frame` never triggers 120 Hz SwiftUI layout ticks or lozenge redraws.
                animatesFrameSize = shouldAnimate && abs(previousWidth - targetRect.width) > 3.0
                glideAnimation = resolvedAnim
                renderedID = targetID
                renderedRect = targetRect
            }
        } else {
            if !frames.isEmpty {
                hasMountedInitialFrame = true
            }
            if isVisible {
                activeFadeAnimation = JadeMotion.resolve(fadeAnimation, reduceMotion: reduceMotion)
                isVisible = false
            }
        }
    }
}

private struct JadeGlidingRailIndicatorView<ID: Hashable & Sendable, Indicator: View>: View {
    let model: JadeGlidingRailModel<ID>
    @ViewBuilder let indicator: (ID) -> Indicator

    var body: some View {
        if let rect = model.renderedRect,
           let activeID = model.renderedID,
           rect.width > 0.5,
           rect.height > 0.5 {
            indicator(activeID)
                .animation(model.animatesFrameSize ? model.glideAnimation : nil) { view in
                    view.frame(width: rect.width, height: rect.height)
                }
                .animation(model.glideAnimation) { view in
                    view.offset(x: rect.minX, y: rect.minY)
                }
                .animation(model.activeFadeAnimation) { view in
                    view.opacity(model.isVisible ? 1 : 0)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct JadeGlidingSelectionRailModifier<ID: Hashable & Sendable, Indicator: View>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let selection: ID?
    let coordinateSpace: String
    let animation: Animation
    let fadeAnimation: Animation
    let animatesChange: Bool
    let placement: JadeGlidingRailPlacement
    @ViewBuilder let indicator: (ID) -> Indicator

    @State private var model = JadeGlidingRailModel<ID>()

    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: coordinateSpace)
            .background(alignment: .topLeading) {
                if placement == .background {
                    JadeGlidingRailIndicatorView(model: model, indicator: indicator)
                }
            }
            .overlay(alignment: .topLeading) {
                if placement == .overlay {
                    JadeGlidingRailIndicatorView(model: model, indicator: indicator)
                }
            }
            .onPreferenceChange(JadeGlidingSelectionFramesKey<ID>.self) { nextFrames in
                model.frames = nextFrames
                model.sync(
                    targetID: selection,
                    animation: animation,
                    fadeAnimation: fadeAnimation,
                    reduceMotion: reduceMotion,
                    animatesChange: animatesChange
                )
            }
            .onChange(of: selection) { _, nextSelection in
                model.sync(
                    targetID: nextSelection,
                    animation: animation,
                    fadeAnimation: fadeAnimation,
                    reduceMotion: reduceMotion,
                    animatesChange: animatesChange
                )
            }
    }
}

