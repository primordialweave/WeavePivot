import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveDesignSystem
import WeaveMediaUI

/// Root SwiftUI stage rendered inside `IslandPanel` (`WEAVE_ISLAND_SPEC`, `ADR-015`, `ADR-021`, `ADR-024`).
///
/// Architectural highlights (Weave Island 2.0):
/// - **Zero-Reflow Fluid Morphing**: Outer $G^2$ superellipse `NotchIslandShape` animates continuously
///   (including interactive vertical rubber-band stretch & Liquid Swallow impulse) while inner content stays
///   anchored at its target width and clips cleanly to the animated silhouette — zero text wrapping jitter.
/// - **Isolated High-Frequency Transients**: Reads `host.motion` inside a dedicated outer shell wrapper so
///   120 Hz cursor specular tracking, pull stretch, and swallow settle never invalidate Shelf/Hub/Search trees.
/// - **Three Aesthetic Personas + Full Appearance Inheritance**: `.obsidianGlass` / `.pureObsidian` / `.celadonLustre`,
///   linked to `SurfaceTranslucencyLevel`, `CornerSoftness`, `showsFiligree`, `InterfaceFontStyle`, and all 9 `JadeMaterial`s.
/// - **Native 120 Hz Multi-Jade Ripple**: Token-driven SwiftUI `Animatable` Metal shader (zero 60 Hz polling timers).
/// Non-observed geometry cache for warm-retained Island layers (`MOTION_STANDARD §7.1`):
/// recording live dimensions while visible never triggers a second SwiftUI `body` pass in `.onChange`,
/// yet preserves exact frozen geometry when a layer fades to `opacity: 0`.
@MainActor
private final class IslandWarmGeometryCache {
    var contentSize: CGSize = .zero
    var searchBarWidth: CGFloat = 0
    var searchBarHeight: CGFloat = 0
    var searchBarTopOffset: CGFloat = 0
    var expandedBodyWidth: CGFloat = 0
    var expandedBodyHeight: CGFloat = 0
    var expandedBodyTopOffset: CGFloat = 0
}

@MainActor
private final class IslandCompartmentSlotWidthCache {
    var widths: [IslandCompartment: CGFloat] = [:]
}

struct IslandStageView: View {
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency

    @Bindable var host: IslandStageHost
    @State private var copiedResultFeedback = false
    /// Warm-retained chrome, search bar, and expanded deck state (`MOTION_STANDARD §7.1`): once mounted,
    /// each layer stays alive at its frozen geometry inside a dedicated `IslandNonAnimatingCanvasBox`
    /// (`opacity: 0` when hidden) so repeat `dormant ↔ compact ↔ expanded` cycles incur zero AppKit
    /// `NSTextField` teardown/remount, zero `FocusBridge.invalidateKeyViewLoop`, and zero Bento cold-mount.
    @State private var hasMountedContentLayer = false
    @State private var hasMountedSearchBar = false
    @State private var hasMountedExpandedDeck = false
    @State private var warmGeometryCache = IslandWarmGeometryCache()

    private var effectiveReduceMotion: Bool {
        host.reduceMotion || envReduceMotion
    }

    private var effectiveReduceTransparency: Bool {
        host.reduceTransparency || envReduceTransparency
    }

    private var optics: IslandAccentOptics {
        host.effectiveIslandOptics
    }

    private func searchBarGeometry(for layout: IslandLayout, state: IslandDisplayState) -> (width: CGFloat, height: CGFloat, topOffset: CGFloat) {
        let headerHeight: CGFloat
        if layout.mode == .notchFused {
            let wingHeight = max(32, layout.safeAreaTop)
            headerHeight = state == .expanded
                ? (wingHeight + IslandExpandedContentMetrics.notchDividerHeight)
                : wingHeight
        } else {
            headerHeight = layout.detachedCollarHeight
        }
        let bottomPad: CGFloat = state == .compact ? 8 : IslandExpandedContentMetrics.searchSpacingAfter
        let height = IslandExpandedContentMetrics.searchSpacingBefore + 35 + bottomPad
        return (layout.islandRect.width, height, headerHeight)
    }

    private func expandedBodyGeometry(for layout: IslandLayout, assumesSearchBar: Bool? = nil) -> (width: CGFloat, height: CGFloat, topOffset: CGFloat) {
        let headerHeight = layout.mode == .notchFused
            ? (max(32, layout.safeAreaTop) + IslandExpandedContentMetrics.notchDividerHeight)
            : layout.detachedCollarHeight
        let searchHeight: CGFloat = (assumesSearchBar ?? host.showsSearchField)
            ? (IslandExpandedContentMetrics.searchSpacingBefore + 35 + IslandExpandedContentMetrics.searchSpacingAfter)
            : 0
        let topOffset = headerHeight + searchHeight + IslandExpandedContentMetrics.bodyPaddingBefore
        let bodyHeight = max(0, layout.islandRect.height - topOffset - IslandExpandedContentMetrics.bodyPaddingAfter)
        return (layout.islandRect.width, bodyHeight, topOffset)
    }

    private func syncWarmGeometryCaches() {
        let currentLayout = host.layout
        let currentState = host.context.state
        let hasDormantWingsGeom = currentLayout.mode != .notchFused || currentLayout.leftWingRect != nil
        let showTransientStrip = currentState == .dormant && host.showsTransientPulseActionStrip && hasDormantWingsGeom
        let showCollar = currentState == .dormant
            && (host.hasLiveDormantWings || host.isHoveringDormantIsland || host.isWeftVisible || showTransientStrip)
            && hasDormantWingsGeom
        if currentState != .dormant || showCollar {
            if !hasMountedContentLayer { hasMountedContentLayer = true }
            let size = currentLayout.islandRect.size
            if abs(warmGeometryCache.contentSize.width - size.width) > 0.5
                || abs(warmGeometryCache.contentSize.height - size.height) > 0.5 {
                warmGeometryCache.contentSize = size
            }
        }
        if host.showsSearchField {
            let sGeom = searchBarGeometry(for: currentLayout, state: currentState)
            if !hasMountedSearchBar { hasMountedSearchBar = true }
            if abs(warmGeometryCache.searchBarWidth - sGeom.width) > 0.5 { warmGeometryCache.searchBarWidth = sGeom.width }
            if abs(warmGeometryCache.searchBarHeight - sGeom.height) > 0.5 { warmGeometryCache.searchBarHeight = sGeom.height }
            if abs(warmGeometryCache.searchBarTopOffset - sGeom.topOffset) > 0.5 { warmGeometryCache.searchBarTopOffset = sGeom.topOffset }
        }
        if currentState == .expanded {
            let geom = expandedBodyGeometry(for: currentLayout)
            if !hasMountedExpandedDeck { hasMountedExpandedDeck = true }
            if abs(warmGeometryCache.expandedBodyWidth - geom.width) > 0.5 { warmGeometryCache.expandedBodyWidth = geom.width }
            if abs(warmGeometryCache.expandedBodyHeight - geom.height) > 0.5 { warmGeometryCache.expandedBodyHeight = geom.height }
            if abs(warmGeometryCache.expandedBodyTopOffset - geom.topOffset) > 0.5 { warmGeometryCache.expandedBodyTopOffset = geom.topOffset }
        }
    }

    @MainActor
    private func prewarmWarmLayersWhenQuiet() async {
        guard !host.suppressesMotion, !effectiveReduceMotion else { return }
        guard !hasMountedContentLayer || !hasMountedSearchBar || !hasMountedExpandedDeck else { return }
        try? await Task.sleep(for: .milliseconds(150))
        for _ in 0..<24 {
            guard !Task.isCancelled else { return }
            if host.context.state == .dormant && JadeTransitionActivity.shared.hasBeenQuiet(for: 0.15) {
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !Task.isCancelled,
              host.context.state == .dormant,
              JadeTransitionActivity.shared.hasBeenQuiet(for: 0.15) else { return }
        let compactLayout = host.prewarmLayout(for: .compact)
        let expandedLayout = host.prewarmLayout(for: .expanded)
        if warmGeometryCache.contentSize.width <= 1 {
            warmGeometryCache.contentSize = compactLayout.islandRect.size
        }
        if warmGeometryCache.searchBarWidth <= 1 {
            let sGeom = searchBarGeometry(for: compactLayout, state: .compact)
            warmGeometryCache.searchBarWidth = sGeom.width
            warmGeometryCache.searchBarHeight = sGeom.height
            warmGeometryCache.searchBarTopOffset = sGeom.topOffset
        }
        if !hasMountedContentLayer { hasMountedContentLayer = true }
        if !hasMountedSearchBar { hasMountedSearchBar = true }
        try? await Task.sleep(for: .milliseconds(60))
        for _ in 0..<20 {
            guard !Task.isCancelled, !hasMountedExpandedDeck else { return }
            if host.context.state == .dormant && JadeTransitionActivity.shared.hasBeenQuiet(for: 0.15) {
                break
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !Task.isCancelled,
              !hasMountedExpandedDeck,
              host.context.state == .dormant,
              JadeTransitionActivity.shared.hasBeenQuiet(for: 0.15) else { return }
        if warmGeometryCache.expandedBodyWidth <= 1 {
            let eGeom = expandedBodyGeometry(for: expandedLayout, assumesSearchBar: true)
            warmGeometryCache.expandedBodyWidth = eGeom.width
            warmGeometryCache.expandedBodyHeight = eGeom.height
            warmGeometryCache.expandedBodyTopOffset = eGeom.topOffset
        }
        hasMountedExpandedDeck = true
    }

    var body: some View {
        let _ = host.localizationGeneration
        let layout = host.layout
        let state = host.context.state
        let isExpandedState = state == .expanded
        let hasDormantWingsGeometry = layout.mode != .notchFused || layout.leftWingRect != nil
        let showLiveDormantWings = state == .dormant && host.hasLiveDormantWings && !host.isWeftVisible && hasDormantWingsGeometry
        let showTransientActionStrip = state == .dormant && host.showsTransientPulseActionStrip && hasDormantWingsGeometry
        let belowNotchProgress = hasDormantWingsGeometry ? IslandWingStatusView.belowNotchProgressIndicator(for: host) : nil
        let showDormantCollar = state == .dormant
            && (host.hasLiveDormantWings || host.isHoveringDormantIsland || host.isWeftVisible || showTransientActionStrip)
            && hasDormantWingsGeometry

        let showContentLayer = state != .dormant || showDormantCollar
        let shouldMountContentLayer = showContentLayer || hasMountedContentLayer
        let warmContentSize = showContentLayer
            ? layout.islandRect.size
            : (warmGeometryCache.contentSize.width > 1 ? warmGeometryCache.contentSize : layout.islandRect.size)
        let isInteractiveContent = showContentLayer
            && (showTransientActionStrip || (!showDormantCollar && (state != .awake || host.context.isDragMagnetActive)))

        let showsSearchBar = host.showsSearchField
        let shouldMountSearchBar = showsSearchBar || hasMountedSearchBar
        let liveSearchGeom = searchBarGeometry(for: layout, state: state)
        let warmSearchWidth = showsSearchBar
            ? liveSearchGeom.width
            : (warmGeometryCache.searchBarWidth > 1 ? warmGeometryCache.searchBarWidth : liveSearchGeom.width)
        let warmSearchHeight = showsSearchBar
            ? liveSearchGeom.height
            : (warmGeometryCache.searchBarHeight > 1 ? warmGeometryCache.searchBarHeight : liveSearchGeom.height)
        let warmSearchTopOffset = showsSearchBar
            ? liveSearchGeom.topOffset
            : (warmGeometryCache.searchBarTopOffset > 1 ? warmGeometryCache.searchBarTopOffset : liveSearchGeom.topOffset)

        let liveExpandedGeom = expandedBodyGeometry(for: layout)
        let shouldMountExpandedDeck = isExpandedState || hasMountedExpandedDeck
        let warmExpandedWidth = isExpandedState
            ? liveExpandedGeom.width
            : (warmGeometryCache.expandedBodyWidth > 1 ? warmGeometryCache.expandedBodyWidth : liveExpandedGeom.width)
        let warmExpandedHeight = isExpandedState
            ? liveExpandedGeom.height
            : (warmGeometryCache.expandedBodyHeight > 1 ? warmGeometryCache.expandedBodyHeight : liveExpandedGeom.height)
        let warmExpandedTopOffset = isExpandedState
            ? liveExpandedGeom.topOffset
            : (warmGeometryCache.expandedBodyTopOffset > 1 ? warmGeometryCache.expandedBodyTopOffset : liveExpandedGeom.topOffset)

        IslandAnimatedShellContainer(
            host: host,
            motion: host.motion,
            layout: layout,
            state: state,
            showLiveDormantWings: showDormantCollar,
            contentSize: warmContentSize,
            searchBarSize: CGSize(width: warmSearchWidth, height: warmSearchHeight),
            searchBarTopOffset: warmSearchTopOffset,
            expandedBodySize: CGSize(width: warmExpandedWidth, height: warmExpandedHeight),
            expandedBodyTopOffset: warmExpandedTopOffset,
            optics: optics,
            reduceMotion: effectiveReduceMotion,
            reduceTransparency: effectiveReduceTransparency,
            content: {
                if shouldMountContentLayer {
                    islandContent(
                        layout: layout,
                        state: state,
                        showLiveDormantWings: showLiveDormantWings,
                        showTransientActionStrip: showTransientActionStrip,
                        belowNotchProgress: belowNotchProgress
                    )
                    .opacity(showContentLayer ? 1 : 0)
                    .allowsHitTesting(isInteractiveContent)
                    .accessibilityHidden(!showContentLayer)
                    .animation(
                        IslandMotion.contentChoreography(
                            isOpening: showContentLayer,
                            reduceMotion: effectiveReduceMotion,
                            style: host.islandPreferences.motionStyle
                        ),
                        value: showContentLayer
                    )
                }
            },
            warmSearchBar: {
                if shouldMountSearchBar {
                    IslandCompactSearchBarView(host: host, state: state, optics: optics)
                        .padding(.horizontal, 14)
                        .padding(.top, IslandExpandedContentMetrics.searchSpacingBefore)
                        .padding(.bottom, state == .compact ? 8 : IslandExpandedContentMetrics.searchSpacingAfter)
                        .opacity(showsSearchBar ? 1 : 0)
                        .allowsHitTesting(showsSearchBar)
                        .accessibilityHidden(!showsSearchBar)
                        .animation(
                            IslandMotion.contentChoreography(
                                isOpening: showsSearchBar,
                                reduceMotion: effectiveReduceMotion,
                                style: host.islandPreferences.motionStyle
                            ),
                            value: showsSearchBar
                        )
                }
            },
            warmExpandedBody: {
                if shouldMountExpandedDeck {
                    expandedCompartmentBody(containerWidth: warmExpandedWidth)
                        .opacity(isExpandedState ? 1 : 0)
                        .allowsHitTesting(isExpandedState)
                        .accessibilityHidden(!isExpandedState)
                        .animation(
                            IslandMotion.contentChoreography(
                                isOpening: isExpandedState,
                                reduceMotion: effectiveReduceMotion,
                                style: host.islandPreferences.motionStyle
                            ),
                            value: isExpandedState
                        )
                }
            }
        )
        .onAppear {
            syncWarmGeometryCaches()
        }
        .task {
            await prewarmWarmLayersWhenQuiet()
        }
        .onChange(of: state) { _, _ in
            syncWarmGeometryCaches()
        }
        .onChange(of: showContentLayer) { _, _ in
            syncWarmGeometryCaches()
        }
        .onChange(of: showsSearchBar) { _, _ in
            syncWarmGeometryCaches()
        }
        .onChange(of: layout.islandRect.size) { _, _ in
            syncWarmGeometryCaches()
        }
        // AppKit assigns the canvas size immediately while the SwiftUI silhouette animates.
        // Fit the root to that live viewport so an intermediate height cannot center the collar.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .environment(\.jadeAppearance, host.appearance)
        .fontDesign(host.appearance.fontStyle.swiftUIDesign)
        .environment(\.jadeTooltipActiveAlways, true)
        .environment(\.jadeTooltipVisualStyle, .obsidianGold)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, host.islandPreferences.surfaceStyle)
        .environment(
            \.jadeAccentMaterial,
            host.islandPreferences.rimPalette == .goldenWeft ? .obsidianGold : host.accentMaterial
        )
        .environment(\.jadeLanguage, host.language)
        .environment(\.jadeReduceMotionOverride, effectiveReduceMotion)
        .preferredColorScheme(.dark)
    }

    // MARK: - Root Content Layout (Fixed at Target Width, Clipped by Animated Outer Shell)

    @ViewBuilder
    private func islandContent(
        layout: IslandLayout,
        state: IslandDisplayState,
        showLiveDormantWings: Bool,
        showTransientActionStrip: Bool,
        belowNotchProgress: IslandWingStatusView.Indicator?
    ) -> some View {
        let isExpandedState = state == .expanded
        VStack(spacing: 0) {
            if layout.mode == .notchFused {
                IslandWingHeaderView(
                    host: host,
                    layout: layout,
                    state: state,
                    showLiveDormantWings: showLiveDormantWings,
                    optics: optics,
                    reduceMotion: effectiveReduceMotion
                )
                .allowsHitTesting(!showTransientActionStrip)
                if isExpandedState {
                    Color.clear
                        .frame(height: IslandExpandedContentMetrics.notchDividerHeight)
                        .accessibilityHidden(true)
                }
            } else if state != .result {
                detachedCollar(layout: layout, state: state)
                    .allowsHitTesting(!showTransientActionStrip)
            }

            ZStack(alignment: .topLeading) {
                switch state {
                case .dormant:
                    if showTransientActionStrip, let pulse = host.activeTransientPulse {
                        if let headsetCard = pulse.headsetCard {
                            IslandHeadsetPulseCardView(
                                host: host,
                                pulse: pulse,
                                card: headsetCard,
                                optics: optics,
                                reduceMotion: effectiveReduceMotion
                            )
                        } else if let agentCard = pulse.agentCard {
                            IslandAgentPulseCardView(
                                host: host,
                                pulse: pulse,
                                card: agentCard,
                                optics: optics,
                                reduceMotion: effectiveReduceMotion
                            )
                        } else {
                            IslandTransientPulseActionStripView(
                                host: host,
                                pulse: pulse,
                                optics: optics,
                                reduceMotion: effectiveReduceMotion
                            )
                        }
                    } else if !host.islandPreferences.companionMode.usesRuyiStaffProps,
                              let indicator = belowNotchProgress,
                              let progress = indicator.progress {
                        IslandBelowNotchProgressStripView(
                            progress: progress,
                            tone: indicator.tone,
                            optics: optics,
                            reduceMotion: effectiveReduceMotion
                        )
                    } else {
                        EmptyView()
                    }
                case .awake:
                    awakeBody(layout: layout)
                case .compact:
                    EmptyView()
                case .result:
                    if layout.mode == .detachedCapsule {
                        HStack(spacing: 0) {
                            WukongCollarSlotSpacer()
                            resultBody(layout: layout)
                            IslandWingStatusView(host: host, optics: optics, compact: true)
                        }
                        .padding(.horizontal, IslandLayout.detachedCollarInset)
                    } else {
                        resultBody(layout: layout)
                    }
                case .expanded:
                    // Rendered in the warm-retained `warmExpandedBody` layer inside `IslandAnimatedShellContainer`
                    // so closing/reopening the Island never cold-remounts the Bento/Shelf/Activity deck.
                    EmptyView()
                case .error:
                    IslandErrorBodyView(host: host, optics: optics)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func resultBody(layout: IslandLayout) -> some View {
        IslandResultBodyView(
            host: host,
            layout: layout,
            optics: optics,
            copiedResultFeedback: $copiedResultFeedback
        )
    }

    private func detachedCollar(layout: IslandLayout, state: IslandDisplayState) -> some View {
        // The Ruyi warning staff occupies the rightmost 18 pt of the error collar.
        let warningStaffInset: CGFloat = state == .error && host.islandPreferences.companionMode.usesRuyiStaffProps ? 18 : 0
        let hasStatus = !IslandWingStatusView.indicators(for: host).isEmpty
        return HStack(spacing: 6) {
            WukongCollarSlotSpacer()
            Spacer(minLength: 4)
            IslandWingStatusView(
                host: host,
                optics: optics,
                compact: true,
                availableWidth: state == .dormant ? max(38, layout.islandRect.width - 68) : nil
            )
            if state == .dormant && !hasStatus && (host.isHoveringDormantIsland || host.isWeftVisible) {
                let showsWeft = host.isWeftVisible || host.islandPreferences.hoverAction == .revealWeft
                let icon: JadeIconName = showsWeft ? .goldenWeft : .expand
                ZStack {
                    JadeIcon(
                        name: icon,
                        size: 17,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: host.isWeftVisible || host.context.pointerInside
                    )
                }
                .frame(width: 24, height: 24)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(host.text(showsWeft ? "menu.island.openWeft" : "menu.island.expandIsland"))
                .accessibilityIdentifier("island.collar.weft")
            } else if state == .expanded {
                let isHubActive = host.context.activePluginCompartmentID == nil && host.context.activeCompartment == .hub
                let utilityReservedWidth = IslandTopCollarUtilityCluster.requiredWidth(isHubActive: isHubActive) + 6
                let statusReservedWidth: CGFloat = hasStatus ? 40 : 0
                let leadingReserved = IslandLayout.detachedCollarInset * 2
                    + IslandLayout.wukongCollarPillSize.width
                    + 16
                let switcherBudget = max(0, layout.islandRect.width - leadingReserved - utilityReservedWidth - statusReservedWidth)
                IslandCompartmentSwitcher(
                    host: host,
                    optics: optics,
                    reduceMotion: effectiveReduceMotion,
                    availableWidth: switcherBudget
                )
                .fixedSize()
            }
            if state == .expanded || state == .compact {
                IslandTopCollarUtilityCluster(host: host, state: state, optics: optics)
                    .fixedSize()
                    .layoutPriority(1)
            } else if state == .awake && !host.context.isDragMagnetActive {
                JadeIcon(name: .expand, size: 14, style: .engraved, monochromeColor: optics.crown)
            }
        }
        .padding(.trailing, warningStaffInset)
        .padding(.horizontal, IslandLayout.detachedCollarInset)
        .frame(maxWidth: .infinity)
        .frame(height: layout.detachedCollarHeight)
    }

    @ViewBuilder
    private func awakeBody(layout: IslandLayout) -> some View {
        if host.context.isDragMagnetActive {
            IslandDropDockView(
                host: host,
                layout: layout,
                optics: optics,
                reduceMotion: effectiveReduceMotion
            )
        }
    }

    private func expandedCompartmentBody(containerWidth: CGFloat) -> some View {
        let hasQuery = host.showsSearchField
            && !host.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let activeKey: IslandCompartmentDeckKey = host.context.activePluginCompartmentID.map { .plugin($0) }
            ?? .builtIn(host.context.activeCompartment)
        let isDeckVisible = host.context.state == .expanded && !hasQuery
        return ZStack(alignment: .topLeading) {
            IslandWarmCompartmentDeckContainer(
                host: host,
                motion: host.motion,
                activeKey: activeKey,
                isDeckVisible: isDeckVisible,
                containerWidth: containerWidth,
                transitionDirection: host.context.compartmentTransitionDirection,
                optics: optics,
                reduceMotion: effectiveReduceMotion
            )
            .opacity(hasQuery ? 0 : 1)
            .allowsHitTesting(!hasQuery)
            .accessibilityHidden(hasQuery)

            if hasQuery {
                IslandSearchResultsView(host: host, optics: optics)
                    .padding(.horizontal, 14)
                    .transition(.opacity)
            }
        }
        .animation(
            effectiveReduceMotion ? nil : .easeOut(duration: 0.14),
            value: hasQuery
        )
    }
}

private enum IslandCompartmentDeckKey: Hashable, Sendable {
    case builtIn(IslandCompartment)
    case plugin(String)
}

/// Strictly appearance/locale token — never contains per-compartment layout metrics like `needsVerticalScroll`,
/// so warm compartment slots NEVER rebuild `NSHostingView.rootView` during compartment switches.
struct IslandCompartmentDeckToken: Equatable {
    let appearance: AppearancePreferences
    let surfaceStyle: IslandSurfaceStyle
    let rimPalette: IslandRimPaletteMode
    let accentMaterial: JadeMaterial
    let language: ShellLanguage
    let localizationGeneration: UInt64
    let reduceMotion: Bool
}

/// Pure SwiftUI lazy-warm compartment deck (`MOTION_STANDARD §7.1`):
/// - Mounts only the active built-in compartment on open (cutting cold `.expanded` mount cost), then keeps
///   every visited built-in compartment warm inside a single `ZStack` while expanded.
/// - Freezes each inactive compartment at its own recorded natural width (`slotWidths`) so switching
///   `.hub (636 pt) ↔ .shelf (560 pt) ↔ .activity (476 pt)` NEVER triggers horizontal layout reflow or
///   card re-rasterization on inactive slots — only GPU `opacity` + `offset` transitions.
private struct IslandWarmCompartmentDeckContainer: View {
    @Bindable var host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let activeKey: IslandCompartmentDeckKey
    let isDeckVisible: Bool
    let containerWidth: CGFloat
    let transitionDirection: Int
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    @State private var mountedBuiltInCompartments: Set<IslandCompartment> = []
    @State private var slotWidthCache = IslandCompartmentSlotWidthCache()
    @State private var hubSlotActivity = JadeWarmTabSlotActivity(isActive: false)
    @State private var shelfSlotActivity = JadeWarmTabSlotActivity(isActive: false)
    @State private var activitySlotActivity = JadeWarmTabSlotActivity(isActive: false)
    @State private var pluginSlotActivity = JadeWarmTabSlotActivity(isActive: false)

    private static let builtInOrder: [IslandCompartment] = [.hub, .shelf, .activity]

    private func slotActivity(for compartment: IslandCompartment) -> JadeWarmTabSlotActivity {
        switch compartment {
        case .hub: hubSlotActivity
        case .shelf: shelfSlotActivity
        case .activity: activitySlotActivity
        }
    }

    private func syncSlotActivities() {
        for compartment in Self.builtInOrder {
            let active = isDeckVisible && activeKey == .builtIn(compartment)
            slotActivity(for: compartment).setActive(active)
        }
        let isPluginVisible: Bool
        if case .plugin = activeKey {
            isPluginVisible = isDeckVisible
        } else {
            isPluginVisible = false
        }
        pluginSlotActivity.setActive(isPluginVisible)
    }

    private func builtInIndex(for compartment: IslandCompartment) -> Int {
        Self.builtInOrder.firstIndex(of: compartment) ?? 0
    }

    private func isMounted(_ compartment: IslandCompartment) -> Bool {
        if case .builtIn(let active) = activeKey, active == compartment {
            return true
        }
        return mountedBuiltInCompartments.contains(compartment)
    }

    private func resolvedWidth(for compartment: IslandCompartment) -> CGFloat {
        if case .builtIn(let active) = activeKey, active == compartment {
            return containerWidth
        }
        return slotWidthCache.widths[compartment] ?? containerWidth
    }

    private var isSwipeDrivenCompartmentMotion: Bool {
        abs(motion.swipeScrubOffset) > 0.5 || abs(host.lastCompartmentReleaseVelocity) > 40
    }

    private func slotOffsetX(for compartment: IslandCompartment) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let scrub = motion.swipeScrubOffset
        switch activeKey {
        case .builtIn(let active):
            if active == compartment {
                return scrub
            }
            guard isSwipeDrivenCompartmentMotion else { return 0 }
            let activeIdx = builtInIndex(for: active)
            let slotIdx = builtInIndex(for: compartment)
            let side: CGFloat = slotIdx < activeIdx ? -1 : 1
            return side * 16 + scrub * 0.65
        case .plugin:
            return isSwipeDrivenCompartmentMotion ? (-16 + scrub * 0.65) : 0
        }
    }

    private func recordActiveSlotState() {
        if case .builtIn(let active) = activeKey {
            if !mountedBuiltInCompartments.contains(active) {
                mountedBuiltInCompartments.insert(active)
            }
            if containerWidth > 1, slotWidthCache.widths[active] != containerWidth {
                slotWidthCache.widths[active] = containerWidth
            }
        }
    }

    var body: some View {
        let remainingHorizontalSpan = max(8.0, 16.0 - min(12.0, abs(motion.swipeScrubOffset)))
        let switchAnimation = IslandMotion.compartmentSwitch(
            reduceMotion: reduceMotion,
            style: host.islandPreferences.motionStyle,
            initialVelocityNormalized: MotionVelocityTracker.normalizedSpringVelocity(
                velocityPtPerSec: host.lastCompartmentReleaseVelocity,
                remainingDistancePt: remainingHorizontalSpan
            )
        )
        ZStack(alignment: .topLeading) {
            if isMounted(.hub) {
                builtInSlot(.hub) {
                    IslandCompartmentScrollSlot(host: host, compartment: .hub) {
                        IslandBlackGoldBentoDeckView(
                            host: host,
                            optics: optics,
                            reduceMotion: reduceMotion
                        )
                    }
                }
            }

            if isMounted(.shelf) {
                builtInSlot(.shelf) {
                    IslandCompartmentScrollSlot(host: host, compartment: .shelf) {
                        IslandWarmShelfCompartmentSlot(host: host, optics: optics)
                    }
                }
            }

            if isMounted(.activity) {
                builtInSlot(.activity) {
                    IslandActivityCompartmentView(host: host, optics: optics)
                }
            }

            if case .plugin(let widgetID) = activeKey {
                IslandNonAnimatingWidthBox(width: containerWidth) {
                    IslandPluginCompartmentView(
                        host: host,
                        widgetID: widgetID,
                        optics: optics,
                        containerWidth: containerWidth
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .environment(\.jadeWarmTabActivity, pluginSlotActivity)
                }
                .id(widgetID)
                .transition(
                    isSwipeDrivenCompartmentMotion
                        ? IslandMotion.compartmentSlideTransition(
                            direction: transitionDirection,
                            reduceMotion: reduceMotion
                        )
                        : IslandMotion.compartmentDepthTransition(reduceMotion: reduceMotion)
                )
                .offset(x: reduceMotion ? 0 : motion.swipeScrubOffset)
                .zIndex(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(switchAnimation, value: activeKey)
        .onAppear {
            recordActiveSlotState()
            syncSlotActivities()
        }
        .onChange(of: activeKey) { _, _ in
            recordActiveSlotState()
            syncSlotActivities()
        }
        .onChange(of: isDeckVisible) { _, _ in
            syncSlotActivities()
        }
        .onChange(of: containerWidth) { _, _ in
            recordActiveSlotState()
        }
    }

    @ViewBuilder
    private func builtInSlot<Content: View>(
        _ compartment: IslandCompartment,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isActive = activeKey == .builtIn(compartment)
        let slotWidth = resolvedWidth(for: compartment)
        IslandNonAnimatingWidthBox(width: slotWidth, reportedWidth: containerWidth) {
            content()
                .environment(\.jadeWarmTabActivity, slotActivity(for: compartment))
        }
        .opacity(isActive ? 1 : 0)
        .scaleEffect(isActive || reduceMotion ? 1.0 : 0.985, anchor: .top)
        .offset(x: slotOffsetX(for: compartment))
        .allowsHitTesting(isActive)
        .accessibilityHidden(!isActive)
        .zIndex(isActive ? 1 : 0)
    }
}

/// Wraps a warm compartment slot in a lightweight vertical `ScrollView` without `JadeScrollViewport`'s
/// continuous `.onScrollGeometryChange` preference-key propagation, so inactive warm slots never trigger
/// `ScrollGeometryPreferenceKey` graph storms during 120 Hz shell morphs (`MOTION_STANDARD §7.1`).
private struct IslandCompartmentScrollSlot<Content: View>: View {
    let host: IslandStageHost
    let compartment: IslandCompartment
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content().fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Self-contained Shelf slot holding local copy-feedback state so Shelf item actions stay isolated inside the warm slot.
private struct IslandWarmShelfCompartmentSlot: View {
    let host: IslandStageHost
    let optics: IslandAccentOptics
    @State private var copiedShelfItemID: String?

    var body: some View {
        IslandShelfCompartmentView(
            host: host,
            optics: optics,
            copiedShelfItemID: $copiedShelfItemID,
            onCopyShelfItem: triggerShelfItemCopy,
            contextMenuBuilder: shelfContextMenu(for:)
        )
    }

    private func triggerShelfItemCopy(_ item: IslandShelfItem) {
        host.selectShelfItem(item)
        copiedShelfItemID = item.id
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.9))
            if copiedShelfItemID == item.id {
                copiedShelfItemID = nil
            }
        }
    }

    private func shelfContextMenu(for item: IslandShelfItem) -> [JadeMenuEntry] {
        var entries: [JadeMenuEntry] = [
            .item(host.text("capture.action.copy"), icon: .copy) {
                triggerShelfItemCopy(item)
            }
        ]
        if item.assetUUID != nil {
            entries.append(
                .item(
                    host.text(item.isPinned ? "island.shelf.unpin" : "island.shelf.pin"),
                    icon: item.isPinned ? .pinFilled : .pin
                ) {
                    host.togglePinShelfItem(item)
                }
            )
            entries.append(
                .item(host.text("island.action.desk"), icon: .saveToDesk) {
                    host.promoteShelfItemToDesk(item)
                }
            )
            if !host.mistEnabled {
                entries.append(
                    .item(host.text("island.result.open"), icon: .eye) {
                        host.quickLookShelfItem(item)
                    }
                )
            }
            entries.append(.divider())
            entries.append(
                .item(host.text("island.shelf.remove"), icon: .trash, role: .destructive) {
                    host.removeShelfItem(item)
                }
            )
        }
        return entries
    }
}

/// Dedicated shell view isolating high-frequency `@Observable` motion transients (`pullDeltaY`,
/// `swallowHeightDelta`, `rippleToken`) from the inner content hierarchy.
/// Stores pre-evaluated `content: Content` (never a `@ViewBuilder` closure) and delegates
/// 120 Hz `cursorSpecularX` hover tracking to `IslandCursorSpecularLeaf` so pointer motion
/// never invalidates `IslandObsidianSurface`, `GlassEffectContainer`, or inner compartments.
private struct IslandAnimatedShellContainer<Content: View, WarmSearchBar: View, WarmExpandedBody: View>: View {
    let host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let layout: IslandLayout
    let state: IslandDisplayState
    let showLiveDormantWings: Bool
    let contentSize: CGSize
    let searchBarSize: CGSize
    let searchBarTopOffset: CGFloat
    let expandedBodySize: CGSize
    let expandedBodyTopOffset: CGFloat
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let content: Content
    let warmSearchBar: WarmSearchBar
    let warmExpandedBody: WarmExpandedBody

    init(
        host: IslandStageHost,
        motion: IslandMotionTransientState,
        layout: IslandLayout,
        state: IslandDisplayState,
        showLiveDormantWings: Bool,
        contentSize: CGSize,
        searchBarSize: CGSize,
        searchBarTopOffset: CGFloat,
        expandedBodySize: CGSize,
        expandedBodyTopOffset: CGFloat,
        optics: IslandAccentOptics,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        @ViewBuilder content: () -> Content,
        @ViewBuilder warmSearchBar: () -> WarmSearchBar,
        @ViewBuilder warmExpandedBody: () -> WarmExpandedBody
    ) {
        self.host = host
        self.motion = motion
        self.layout = layout
        self.state = state
        self.showLiveDormantWings = showLiveDormantWings
        self.contentSize = contentSize
        self.searchBarSize = searchBarSize
        self.searchBarTopOffset = searchBarTopOffset
        self.expandedBodySize = expandedBodySize
        self.expandedBodyTopOffset = expandedBodyTopOffset
        self.optics = optics
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.content = content()
        self.warmSearchBar = warmSearchBar()
        self.warmExpandedBody = warmExpandedBody()
    }

    var body: some View {
        let stretchWidth = reduceMotion ? 0 : (motion.pullWidthDelta + motion.swallowWidthDelta)
        let stretchHeight = reduceMotion ? 0 : (motion.pullDeltaY + motion.swallowHeightDelta)
        let isAutoHideThread = state == .dormant
            && !showLiveDormantWings
            && layout.mode == .detachedCapsule
            && host.islandPreferences.detachedStyle == .autoHideThread
            && stretchHeight <= 1
        let maxAllowedHeight = max(layout.islandRect.height, layout.panelFrame.height - 10)
        let minAllowedHeight: CGFloat = isAutoHideThread
            ? 4
            : (layout.mode == .notchFused ? max(layout.safeAreaTop, 28) : 24)
        let minAllowedWidth: CGFloat = isAutoHideThread
            ? 84
            : ((layout.mode == .notchFused ? layout.cameraExclusionRect?.width : nil) ?? 110)
        let liveWidth = max(minAllowedWidth, min(layout.panelFrame.width - 2 * layout.earRadius - 8, layout.islandRect.width + stretchWidth))
        let liveHeight = max(minAllowedHeight, min(maxAllowedHeight, layout.islandRect.height + stretchHeight))
        let liveMidX = layout.islandRect.midX
        let liveEarRadius = (state == .dormant && !showLiveDormantWings && stretchHeight > 2 && layout.isTopDocked)
            ? min(IslandLayoutEngine.earRadius, stretchHeight * 0.45)
            : layout.earRadius
        let liveBottomRadius = isAutoHideThread
            ? 2
            : ((state == .dormant && stretchHeight > 2)
                ? max(layout.bottomRadius, min(20, layout.bottomRadius + stretchHeight * 0.25))
                : layout.bottomRadius)

        let liveShape = NotchIslandShape(
            midX: liveMidX,
            width: liveWidth,
            height: liveHeight,
            earRadius: liveEarRadius,
            bottomRadius: liveBottomRadius,
            isNotchFused: layout.isTopDocked
        )
        let rippleOrigin = CGPoint(x: liveMidX, y: max(layout.safeAreaTop + 6, liveHeight - 6))
        let showExpandedSheen = state != .dormant || host.isHoveringDormantIsland || stretchHeight > 2
        let showJadeBeam = host.showsJadeBorderBeam
        let showMediaGoldBeam = !showJadeBeam && showExpandedSheen && host.showsMediaGoldRimBeam
        let liveIslandRect = CGRect(
            x: liveMidX - liveWidth * 0.5,
            y: layout.islandRect.minY,
            width: liveWidth,
            height: liveHeight
        )

        ZStack(alignment: .topLeading) {
            IslandObsidianSurface(
                shape: liveShape,
                bloomAmount: 0,
                safeAreaTop: layout.safeAreaTop,
                canvasHeight: layout.panelFrame.height,
                showSheen: showExpandedSheen,
                surfaceStyle: host.surfaceStyle,
                translucency: host.appearance.surfaceTranslucency,
                showsFiligree: host.appearance.showsFiligree,
                cursorSpecularX: nil,
                showDormantGoldRim: !showJadeBeam && !showMediaGoldBeam && (isAutoHideThread || (host.goldRimStyle != .hidden && (state != .dormant || !host.isWeftVisible))),
                rimPalette: host.islandPreferences.rimPalette,
                useGPUAmbientGoldRim: host.usesGPUGoldRim,
                goldRimAmbientActive: host.goldRimAmbientActive,
                goldRimAmbientCycleDuration: host.goldRimAmbientCycleDuration,
                goldRimPulseToken: host.goldRimPulseToken,
                reduceMotion: reduceMotion,
                reduceTransparency: reduceTransparency,
                accentColor: optics.body,
                accentHighlightColor: optics.crown
            )
            .weaveAnimatedJadeRipple(
                in: liveShape,
                origin: rippleOrigin,
                token: motion.rippleToken,
                safeTop: layout.mode == .notchFused ? layout.safeAreaTop : 0,
                maxRadius: max(liveWidth * 0.68, 190),
                accentColor: optics.body,
                accentHighlight: optics.crown,
                accentRGB: optics.shaderRGB,
                reduceMotion: reduceMotion
            )
            .contentShape(liveShape)
            .onTapGesture {
                if !host.showsTransientPulseActionStrip {
                    host.handleIslandTap()
                }
            }

            if showExpandedSheen && !reduceMotion && !reduceTransparency {
                IslandCursorSpecularLeaf(
                    motion: motion,
                    shape: liveShape,
                    safeAreaTop: layout.safeAreaTop,
                    accentHighlightColor: optics.crown
                )
                .allowsHitTesting(false)
            }

            // Inner chrome, persistent search bar, and warm-retained expanded deck sit on a constant-size
            // `panelFrame` canvas clipped by `IslandAnimatedRoundedClipShape`. Because `ProposedViewSize`
            // stays fixed at `panelFrame` across all 120 Hz spring frames, inner subtrees incur zero
            // `NSWindow._layoutViewTree` reflow while the GPU render-phase clip silhouette morphs smoothly.
            let clipTopExtend: CGFloat = layout.isTopDocked ? liveBottomRadius : 0
            ZStack(alignment: .topLeading) {
                IslandNonAnimatingCanvasBox(
                    canvasWidth: layout.panelFrame.width,
                    canvasHeight: layout.panelFrame.height,
                    midX: liveMidX,
                    minY: liveIslandRect.minY,
                    contentWidth: contentSize.width,
                    contentHeight: contentSize.height
                ) {
                    content
                }

                IslandNonAnimatingCanvasBox(
                    canvasWidth: layout.panelFrame.width,
                    canvasHeight: layout.panelFrame.height,
                    midX: liveMidX,
                    minY: liveIslandRect.minY + searchBarTopOffset,
                    contentWidth: searchBarSize.width,
                    contentHeight: searchBarSize.height
                ) {
                    warmSearchBar
                }

                IslandNonAnimatingCanvasBox(
                    canvasWidth: layout.panelFrame.width,
                    canvasHeight: layout.panelFrame.height,
                    midX: liveMidX,
                    minY: liveIslandRect.minY + expandedBodyTopOffset,
                    contentWidth: expandedBodySize.width,
                    contentHeight: expandedBodySize.height
                ) {
                    warmExpandedBody
                }
            }
            .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)
            .clipShape(
                IslandAnimatedRoundedClipShape(
                    midX: liveMidX,
                    minY: liveIslandRect.minY,
                    width: liveWidth,
                    height: liveHeight,
                    cornerRadius: liveBottomRadius,
                    topExtend: clipTopExtend
                )
            )

            // Four-layer Diegetic Wukong Companion, Somersault Cloud, Hair Clones & Conserved Ruyi Staff (`ADR-029`).
            // Rendered outside `clipShape(liveShape)` inside the full transparent `IslandPanel` canvas so Wukong's
            // ears, golden fillet, tail, cloud base, and mini clones break the frame naturally without extra windows.
            IslandWukongStageOverlay(
                host: host,
                motion: motion,
                layout: layout,
                liveIslandRect: liveIslandRect,
                state: state,
                optics: optics,
                reduceMotion: reduceMotion,
                reduceTransparency: reduceTransparency
            )
            .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)

            // Unclipped standalone left-of-notch Wukong companion & 120 Hz 360° backflip wing-vault overlay (`ADR-030` V4.4).
            IslandFloatingWukongCollarOverlay(
                host: host,
                motion: motion,
                layout: layout,
                liveIslandRect: liveIslandRect,
                state: state,
                showDormantCollar: showLiveDormantWings,
                reduceMotion: reduceMotion
            )
            .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)

            // GPU-composited CoreAnimation「游龙玉丝 / 加速金线」contour beam tracing the curved island perimeter
            // whenever background tasks, Settings preview beam, or active audio playback flow are active (0% idle CPU).
            if showJadeBeam || showMediaGoldBeam {
                let useGoldRimPalette = showMediaGoldBeam && host.islandPreferences.rimPalette == .goldenWeft
                let beamBodyColor = useGoldRimPalette
                    ? DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.burnishedGoldRGB)
                    : optics.body
                let beamHighlightColor = useGoldRimPalette
                    ? DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.luminousGoldRGB)
                    : optics.crown
                IslandJadeBorderBeamLayerView(
                    shape: liveShape,
                    isActive: true,
                    cycleDuration: host.borderBeamCycleDuration,
                    reduceMotion: reduceMotion,
                    flat: reduceTransparency,
                    accentColor: beamBodyColor,
                    accentHighlightColor: beamHighlightColor
                )
                .frame(width: layout.panelFrame.width, height: layout.panelFrame.height)
                .allowsHitTesting(false)
            }

            // macOS 26 Liquid Glass satellite pearl (`GlassEffectContainer` + `glassEffectID`, `ADR-024` Phase 3).
            // Always derive `satelliteRect` from the exact same `layout` + `liveIslandRect` snapshot so the orb
            // and its golden hair-silk tether can never detach from the rendered island edge during cold launch.
            let satelliteBadge = host.activeSatelliteBadge
            let liveSatelliteRect = layout.satelliteOrbRect(
                hasBadge: satelliteBadge != nil,
                isDragMagnetActive: host.context.isDragMagnetActive,
                overrideIslandRect: liveIslandRect
            )
            IslandLiquidSatelliteOverlay(
                islandRect: liveIslandRect,
                satelliteRect: liveSatelliteRect,
                badge: satelliteBadge,
                surfaceStyle: host.surfaceStyle,
                accentColor: optics.body,
                accentHighlightColor: optics.crown,
                reduceMotion: reduceMotion,
                reduceTransparency: reduceTransparency,
                accessibilityLabel: satelliteBadge.map { host.satelliteAccessibilityLabel(for: $0) },
                onTap: {
                    host.handleSatelliteTap()
                }
            )
            .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)

            // Detached below-Island two-tier plugin widget gallery card (`L2 .shell`, rendered outside `clipShape`).
            if state == .expanded,
               host.isBentoEditing,
               let accessoryRect = layout.belowAccessoryRect {
                IslandBelowWidgetGalleryCard(
                    host: host,
                    optics: optics,
                    reduceMotion: reduceMotion
                )
                .frame(width: accessoryRect.width, height: accessoryRect.height)
                .offset(
                    x: accessoryRect.minX,
                    y: liveIslandRect.maxY + IslandExpandedContentMetrics.widgetDrawerGap
                )
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.97, anchor: .top)),
                            removal: .opacity
                        )
                )
            }

            // Unclipped floating 1:1 widget ghost lifted from the below-Island gallery across the gap onto the Bento deck.
            IslandGalleryDragOverlay(
                host: host,
                motion: motion,
                optics: optics,
                reduceMotion: reduceMotion
            )
            .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)
            .allowsHitTesting(false)
            .zIndex(200)
        }
        .coordinateSpace(name: IslandCanvasCoordinateSpace.name)
    }
}

/// Tiny leaf isolating 120 Hz `motion.cursorSpecularX` pointer updates from the entire Island view tree.
/// Renders as a pure-GPU `CAGradientLayer` specular sweep along the bottom rim (zero `PaintShapeLayer`/`.mask`).
private struct IslandCursorSpecularLeaf: View {
    let motion: IslandMotionTransientState
    let shape: NotchIslandShape
    let safeAreaTop: CGFloat
    let accentHighlightColor: Color

    var body: some View {
        let bodyBox = shape.bodyRect
        if let rawX = motion.cursorSpecularX, bodyBox.width > 40 {
            let inset = min(shape.bottomRadius * 0.72, bodyBox.width * 0.22)
            let trackWidth = max(12, bodyBox.width - inset * 2)
            let glowWidth = min(trackWidth, max(48, trackWidth * 0.28))
            let focus = min(0.95, max(0.05, CGFloat(rawX)))
            let centerX = bodyBox.minX + inset + trackWidth * focus
            let clampedX = min(bodyBox.maxX - inset - glowWidth * 0.5, max(bodyBox.minX + inset + glowWidth * 0.5, centerX))

            LinearGradient(
                colors: [.clear, accentHighlightColor.opacity(0.56), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: glowWidth, height: 1.1)
            .offset(x: clampedX - glowWidth * 0.5, y: max(0, bodyBox.maxY - 1.25))
        }
    }
}

/// Non-animating fixed-width box (`EmptyAnimatableData` `Layout`) for warm compartment slots.
/// Replaces `.frame(width: slotWidth)` so compartment switches never run `AnimatableFrameAttribute`
/// or recursive `explicitAlignment` queries across inactive Bento/Shelf/Activity subtrees.
/// When `reportedWidth` is supplied (the live `containerWidth`), `sizeThatFits` reports `reportedWidth`
/// so a wider inactive warm slot (e.g. `.hub` at 650 pt) never inflates the enclosing `ZStack` and
/// over-proposes width to a narrower active plugin compartment or search-results overlay, while the
/// inactive child still receives its frozen `width` centered horizontally with zero reflow.
private struct IslandNonAnimatingWidthBox: Layout {
    let width: CGFloat
    var reportedWidth: CGFloat? = nil

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let childWidth = max(0, width)
        let boxWidth = max(0, reportedWidth ?? childWidth)
        let resolvedHeight: CGFloat
        if let proposedHeight = proposal.height {
            // For active non-frozen slots (`reportedWidth == nil`, e.g. plugin compartments),
            // propagate the concrete width proposal through `sizeThatFits` as well as `placeSubviews`
            // so AppKit-backed `ScrollView` hosts resize deterministically on macOS 26 even during
            // width-only updates where height stays constant. Frozen warm slots (`reportedWidth != nil`)
            // intentionally skip child probing so hidden decks never reflow.
            if reportedWidth == nil {
                _ = subviews.first?.sizeThatFits(
                    ProposedViewSize(width: childWidth, height: proposedHeight)
                )
            }
            resolvedHeight = proposedHeight
        } else {
            resolvedHeight = subviews.first?.sizeThatFits(
                ProposedViewSize(width: childWidth, height: nil)
            ).height ?? 0
        }
        return CGSize(width: boxWidth, height: max(0, resolvedHeight))
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let childWidth = max(0, width)
        let origin = CGPoint(
            x: bounds.minX + (bounds.width - childWidth) * 0.5,
            y: bounds.minY
        )
        let childProposal = ProposedViewSize(width: childWidth, height: bounds.height)
        for subview in subviews {
            subview.place(at: origin, anchor: .topLeading, proposal: childProposal)
        }
    }

    func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }
}
