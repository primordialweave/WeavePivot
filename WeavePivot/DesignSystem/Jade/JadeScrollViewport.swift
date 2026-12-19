import AppKit
import Observation
import SwiftUI

/// Isolated observable holder for scroll geometry so 60–120 Hz scroll ticks ONLY invalidate
/// `JadeScrollThumb` and never re-evaluate `JadeScrollViewport.body` or its child `content`.
@Observable
@MainActor
private final class JadeScrollViewportStore {
    var metrics = JadeScrollMetrics(viewport: 0, content: 0, offset: 0)
}

/// Vertical scrolling with a Jade track and thumb. ScrollView retains wheel, keyboard,
/// accessibility, and ScrollViewReader behavior.
public struct JadeScrollViewport<Content: View>: View {
    @State private var position = ScrollPosition(edge: .top)
    @State private var store = JadeScrollViewportStore()
    private let reservesTrailingGutter: Bool
    private let content: Content

    public init(
        reservesTrailingGutter: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.reservesTrailingGutter = reservesTrailingGutter
        self.content = content()
    }

    public var body: some View {
        ScrollView {
            content.padding(.trailing, reservesTrailingGutter ? 9 : 0)
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .onScrollGeometryChange(for: JadeScrollMetrics.self) { geometry in
            let insets = geometry.contentInsets
            return JadeScrollMetrics(
                viewport: geometry.containerSize.height,
                content: geometry.contentSize.height + insets.top + insets.bottom,
                offset: geometry.contentOffset.y + insets.top
            )
        } action: { _, newMetrics in
            if store.metrics != newMetrics {
                store.metrics = newMetrics
            }
        }
        .overlay(alignment: .trailing) {
            JadeScrollThumb(store: store) { fraction in
                position.scrollTo(y: store.metrics.offset(at: fraction))
            }
            .padding(.vertical, 4)
            .accessibilityHidden(true)
        }
    }
}

struct JadeScrollMetrics: Equatable {
    let viewport: CGFloat
    let content: CGFloat
    let offset: CGFloat

    var maximumOffset: CGFloat {
        guard viewport > 0, content.isFinite, viewport.isFinite else { return 0 }
        return max(0, content - viewport)
    }

    var fraction: CGFloat {
        guard maximumOffset > 0, offset.isFinite else { return 0 }
        return min(1, max(0, offset / maximumOffset))
    }

    func thumbLength(for trackLength: CGFloat) -> CGFloat {
        guard maximumOffset > 0, trackLength > 0, trackLength.isFinite else { return 0 }
        return min(trackLength, max(18, trackLength * viewport / content))
    }

    func offset(at fraction: CGFloat) -> CGFloat {
        guard fraction.isFinite else { return 0 }
        return maximumOffset * min(1, max(0, fraction))
    }
}

private struct JadeScrollThumb: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accent
    @State private var dragStart: CGFloat?
    let store: JadeScrollViewportStore
    let onSeek: (CGFloat) -> Void

    var body: some View {
        let metrics = store.metrics
        if metrics.maximumOffset > 0 {
            GeometryReader { geometry in
                let height = geometry.size.height
                let thumbHeight = metrics.thumbLength(for: height)
                let travel = max(0, height - thumbHeight)
                ZStack(alignment: .top) {
                    Capsule()
                        .fill(JadePalette.secondaryInk.opacity(0.16))
                        .frame(width: 3)
                        .allowsHitTesting(false)

                    Capsule()
                        .fill(accent.resolvedSpec(for: colorScheme).crown.opacity(dragStart == nil ? 0.8 : 1))
                        .frame(width: 4, height: thumbHeight)
                        .frame(width: 14)
                        .contentShape(Rectangle())
                        .offset(y: travel * metrics.fraction)
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                                .onChanged { value in
                                    guard travel > 0 else { return }
                                    if dragStart == nil { dragStart = metrics.fraction }
                                    onSeek((dragStart ?? metrics.fraction) + value.translation.height / travel)
                                }
                                .onEnded { _ in dragStart = nil }
                        )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(width: 14)
        }
    }
}

// MARK: - Progressive Viewport-First Hydration

/// Pure, deterministic viewport-first hydration schedule for eager (`≤ 200` item) scroll containers.
///
/// Cold mounting mounts only `initialCount` items so Frame 0 completes in milliseconds and 120 Hz
/// tab entrance springs start unblocked; once active, remaining items hydrate in short slices so
/// subsequent scrolling remains 100% pure-GPU eager without `LazyVStack`/`LazyVGrid` cell churn.
public struct JadeProgressiveHydrationPlan: Equatable, Sendable {
    public let initialCount: Int
    public let batchSize: Int
    public let initialDelayNanoseconds: UInt64
    public let batchIntervalNanoseconds: UInt64

    public init(
        initialCount: Int,
        batchSize: Int,
        initialDelayMilliseconds: UInt64 = 260,
        batchIntervalMilliseconds: UInt64 = 20
    ) {
        self.initialCount = max(1, initialCount)
        self.batchSize = max(1, batchSize)
        self.initialDelayNanoseconds = initialDelayMilliseconds * 1_000_000
        self.batchIntervalNanoseconds = batchIntervalMilliseconds * 1_000_000
    }

    public func clampedLimit(currentLimit: Int, totalCount: Int) -> Int {
        guard totalCount > 0 else { return 0 }
        return min(totalCount, max(initialCount, currentLimit))
    }

    public func nextLimit(after currentLimit: Int, totalCount: Int) -> Int {
        guard totalCount > 0 else { return 0 }
        return min(totalCount, max(initialCount, currentLimit) + batchSize)
    }

    /// Slices grouped sections across a single shared item budget while preserving section order
    /// and dropping trailing empty sections until their items enter the hydrated prefix.
    public static func sliceSections<Header, Item>(
        _ sections: [(header: Header, items: [Item])],
        limit: Int
    ) -> [(header: Header, items: [Item])] {
        guard limit > 0 else { return [] }
        var remaining = limit
        var output: [(header: Header, items: [Item])] = []
        output.reserveCapacity(sections.count)
        for section in sections {
            guard remaining > 0 else { break }
            guard !section.items.isEmpty else { continue }
            if section.items.count <= remaining {
                output.append(section)
                remaining -= section.items.count
            } else {
                output.append((section.header, Array(section.items.prefix(remaining))))
                remaining = 0
            }
        }
        return output
    }
}

@MainActor
private final class JadeProgressiveHydrationTaskBox {
    var task: Task<Void, Never>?
    var latestTotalCount: Int = 0

    func cancel() {
        task?.cancel()
        task = nil
    }
}

private struct JadeProgressiveHydrationModifier<ResetKey: Equatable>: ViewModifier {
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @Binding var visibleLimit: Int
    let totalCount: Int
    let resetKey: ResetKey
    let plan: JadeProgressiveHydrationPlan
    @State private var taskBox = JadeProgressiveHydrationTaskBox()

    func body(content: Content) -> some View {
        content
            .onAppear {
                taskBox.latestTotalCount = totalCount
                normalizeVisibleLimit(for: totalCount)
                syncHydration(
                    isActive: warmTabActivity.isActive,
                    targetTotal: totalCount,
                    skipInitialDelay: false
                )
            }
            .onDisappear {
                taskBox.cancel()
            }
            .onJadeWarmTabActiveChange { active in
                syncHydration(
                    isActive: active,
                    targetTotal: taskBox.latestTotalCount,
                    skipInitialDelay: false
                )
            }
            .onChange(of: resetKey) { _, _ in
                taskBox.latestTotalCount = totalCount
                taskBox.cancel()
                let initial = min(totalCount, plan.initialCount)
                if visibleLimit != initial {
                    visibleLimit = initial
                }
                syncHydration(
                    isActive: warmTabActivity.isActive,
                    targetTotal: totalCount,
                    skipInitialDelay: false
                )
            }
            .onChange(of: totalCount) { _, newTotal in
                let hadRunningTask = taskBox.task != nil
                taskBox.latestTotalCount = newTotal
                normalizeVisibleLimit(for: newTotal)
                syncHydration(
                    isActive: warmTabActivity.isActive,
                    targetTotal: newTotal,
                    skipInitialDelay: hadRunningTask
                )
            }
    }

    @MainActor
    private func normalizeVisibleLimit(for targetTotal: Int) {
        if targetTotal <= 0 {
            if visibleLimit != 0 {
                visibleLimit = 0
            }
        } else if visibleLimit > targetTotal {
            visibleLimit = targetTotal
        } else if visibleLimit == 0 {
            visibleLimit = min(targetTotal, plan.initialCount)
        }
    }

    @MainActor
    private func syncHydration(
        isActive: Bool,
        targetTotal: Int,
        skipInitialDelay: Bool
    ) {
        guard targetTotal > 0 else {
            taskBox.cancel()
            if visibleLimit != 0 {
                visibleLimit = 0
            }
            return
        }

        let minimumVisible = min(targetTotal, plan.initialCount)
        if visibleLimit < minimumVisible {
            visibleLimit = minimumVisible
        }

        // Off-screen prewarmed tab slots mount only the first viewport slice so
        // background prewarming costs a few milliseconds and never stalls active input.
        guard isActive, visibleLimit < targetTotal else {
            taskBox.cancel()
            return
        }

        taskBox.cancel()
        let activePlan = plan
        let box = taskBox
        let limitBinding = $visibleLimit
        box.task = Task { @MainActor in
            if !skipInitialDelay, activePlan.initialDelayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: activePlan.initialDelayNanoseconds)
                guard !Task.isCancelled else { return }
            }

            while !Task.isCancelled {
                while !Task.isCancelled &&
                    (JadeScrollActivity.shared.isScrolling
                     || JadeTransitionActivity.shared.isTransitioning
                     || !JadeTransitionActivity.shared.hasBeenQuiet(for: 0.35)) {
                    try? await Task.sleep(for: .milliseconds(48), tolerance: .milliseconds(10))
                }
                guard !Task.isCancelled else { break }
                let current = limitBinding.wrappedValue
                guard current < targetTotal else { break }
                let next = activePlan.nextLimit(after: current, totalCount: targetTotal)
                limitBinding.wrappedValue = next
                guard next < targetTotal else { break }
                if activePlan.batchIntervalNanoseconds > 0 {
                    try? await Task.sleep(nanoseconds: activePlan.batchIntervalNanoseconds)
                } else {
                    await Task.yield()
                }
            }
            if !Task.isCancelled {
                box.task = nil
            }
        }
    }
}

public extension View {
    /// Progressively hydrates an eager list/grid from a fast first-viewport slice (`plan.initialCount`)
    /// up to `totalCount` once the hosting tab is active.
    func jadeProgressiveHydration<ResetKey: Equatable>(
        visibleLimit: Binding<Int>,
        totalCount: Int,
        resetKey: ResetKey,
        plan: JadeProgressiveHydrationPlan
    ) -> some View {
        modifier(
            JadeProgressiveHydrationModifier(
                visibleLimit: visibleLimit,
                totalCount: totalCount,
                resetKey: resetKey,
                plan: plan
            )
        )
    }
}

/// AppKit overlay scroller styled with the active Jade accent crown and transparent slot.
@MainActor
public final class JadeOverlayScroller: NSScroller {
    public override class var isCompatibleWithOverlayScrollers: Bool { true }

    public override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {
        // Transparent slot matching JadeScrollViewport minimalism.
    }

    public override func drawKnob() {
        let knob = rect(for: .knob)
        guard knob.width > 0, knob.height > 0 else { return }
        let isHorizontal = knob.width > knob.height
        let insetRect = isHorizontal
            ? knob.insetBy(dx: 2, dy: max(0, (knob.height - 4.5) * 0.5))
            : knob.insetBy(dx: max(0, (knob.width - 4.5) * 0.5), dy: 2)
        guard insetRect.width > 0, insetRect.height > 0 else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let crown = JadeMaterial.imperialEmerald
            .resolvedSpec(for: isDark ? .dark : .light)
            .crown
        let radius = min(insetRect.width, insetRect.height) * 0.5
        NSColor(crown).withAlphaComponent(0.8).setFill()
        NSBezierPath(roundedRect: insetRect, xRadius: radius, yRadius: radius).fill()
    }
}

