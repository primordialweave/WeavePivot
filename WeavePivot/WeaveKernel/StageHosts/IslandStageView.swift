import AppKit
import SwiftUI
import WeavePluginKit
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
struct IslandStageView: View {
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(\.accessibilityReduceTransparency) private var envReduceTransparency

    @Bindable var host: IslandStageHost
    @State private var copiedResultFeedback = false

    private var effectiveReduceMotion: Bool {
        host.reduceMotion || envReduceMotion
    }

    private var effectiveReduceTransparency: Bool {
        host.reduceTransparency || envReduceTransparency
    }

    private var optics: IslandAccentOptics {
        host.effectiveIslandOptics
    }

    var body: some View {
        let _ = host.localizationGeneration
        let layout = host.layout
        let state = host.context.state
        let hasDormantWingsGeometry = layout.mode != .notchFused || layout.leftWingRect != nil
        let showLiveDormantWings = state == .dormant && host.hasLiveDormantWings && !host.isWeftVisible && hasDormantWingsGeometry
        let showTransientActionStrip = state == .dormant && host.showsTransientPulseActionStrip && hasDormantWingsGeometry
        let belowNotchProgress = hasDormantWingsGeometry ? IslandWingStatusView.belowNotchProgressIndicator(for: host) : nil
        let showDormantCollar = state == .dormant
            && (host.hasLiveDormantWings || host.isHoveringDormantIsland || host.isWeftVisible || showTransientActionStrip)
            && hasDormantWingsGeometry

        IslandAnimatedShellContainer(
            host: host,
            motion: host.motion,
            layout: layout,
            state: state,
            showLiveDormantWings: showDormantCollar,
            optics: optics,
            reduceMotion: effectiveReduceMotion,
            reduceTransparency: effectiveReduceTransparency
        ) {
            ZStack(alignment: .top) {
                if state != .dormant || showDormantCollar {
                    islandContent(
                        layout: layout,
                        state: state,
                        showLiveDormantWings: showLiveDormantWings,
                        showTransientActionStrip: showTransientActionStrip,
                        belowNotchProgress: belowNotchProgress
                    )
                    .allowsHitTesting(showTransientActionStrip || (!showDormantCollar && (state != .awake || host.context.isDragMagnetActive)))
                    .transition(IslandMotion.contentRevealTransition(reduceMotion: effectiveReduceMotion))
                }
            }
            .animation(
                IslandMotion.expand(
                    isFullExpand: state == .expanded,
                    reduceMotion: effectiveReduceMotion,
                    style: host.islandPreferences.motionStyle
                ),
                value: state != .dormant || showDormantCollar
            )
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
        .environment(
            \.jadeAccentMaterial,
            host.islandPreferences.rimPalette == .goldenWeft ? .obsidianGold : host.accentMaterial
        )
        .environment(\.jadeLanguage, host.language)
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
                if state == .expanded {
                    JadeDivider()
                        .frame(height: IslandExpandedContentMetrics.notchDividerHeight)
                        .padding(.horizontal, 16)
                        .opacity(0.68)
                }
            } else if state != .result {
                detachedCollar(layout: layout, state: state)
                    .allowsHitTesting(!showTransientActionStrip)
            }

            if host.showsSearchField {
                // Keep the same responder field across compact search and the three built-in compartments.
                IslandCompactSearchBarView(host: host, state: state, optics: optics)
                    .padding(.horizontal, 14)
                    .padding(.top, IslandExpandedContentMetrics.searchSpacingBefore)
                    .padding(.bottom, state == .compact ? 8 : IslandExpandedContentMetrics.searchSpacingAfter)
                    .transition(
                        effectiveReduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .top))
                    )
            }

            Group {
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
                    expandedCompartmentBody
                        .padding(.top, IslandExpandedContentMetrics.bodyPaddingBefore)
                        .padding(.bottom, IslandExpandedContentMetrics.bodyPaddingAfter)
                case .error:
                    IslandErrorBodyView(host: host, optics: optics)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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

    private var expandedCompartmentBody: some View {
        let hasQuery = host.showsSearchField
            && !host.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let activeKey: IslandCompartmentDeckKey = host.context.activePluginCompartmentID.map { .plugin($0) }
            ?? .builtIn(host.context.activeCompartment)
        return ZStack(alignment: .top) {
            IslandWarmCompartmentDeckContainer(
                host: host,
                motion: host.motion,
                activeKey: activeKey,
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

/// Isolated container rendering the active expanded Weave Island compartment directly in SwiftUI
/// with directional slide transitions and 120 Hz two-finger horizontal scrubbing.
/// Avoids nesting `NSHostingView` inside `IslandPanel`'s live-morphing `NSHostingView`, which
/// triggers `AttributeGraph` re-entrant layout cycles on macOS 26/27 and stalls compartment switches.
private struct IslandWarmCompartmentDeckContainer: View {
    @Bindable var host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let activeKey: IslandCompartmentDeckKey
    let transitionDirection: Int
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    var body: some View {
        compartmentSlot(for: activeKey)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .id(activeKey)
            .transition(
                IslandMotion.compartmentSlideTransition(
                    direction: transitionDirection,
                    reduceMotion: reduceMotion
                )
            )
            .offset(x: reduceMotion ? 0 : motion.swipeScrubOffset)
            .animation(
                IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    style: host.islandPreferences.motionStyle
                ),
                value: activeKey
            )
    }

    @ViewBuilder
    private func compartmentSlot(for key: IslandCompartmentDeckKey) -> some View {
        switch key {
        case .plugin(let widgetID):
            IslandPluginCompartmentView(host: host, widgetID: widgetID, optics: optics)
        case .builtIn(.hub):
            IslandCompartmentScrollSlot(host: host, compartment: .hub) {
                IslandBlackGoldBentoDeckView(
                    host: host,
                    optics: optics,
                    reduceMotion: reduceMotion
                )
            }
        case .builtIn(.shelf):
            IslandCompartmentScrollSlot(host: host, compartment: .shelf) {
                IslandWarmShelfCompartmentSlot(host: host, optics: optics)
            }
        case .builtIn(.activity):
            IslandActivityCompartmentView(host: host, optics: optics)
        }
    }
}

/// Wraps a warm compartment slot in `JadeScrollViewport` without reading `host.context` or
/// `host.layout` inside the isolated `NSHostingView`, preventing `AttributeGraph` cycles and
/// cross-slot re-evaluation during compartment switches.
private struct IslandCompartmentScrollSlot<Content: View>: View {
    let host: IslandStageHost
    let compartment: IslandCompartment
    @ViewBuilder let content: () -> Content

    var body: some View {
        JadeScrollViewport {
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
private struct IslandAnimatedShellContainer<Content: View>: View {
    let host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let layout: IslandLayout
    let state: IslandDisplayState
    let showLiveDormantWings: Bool
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let content: Content

    init(
        host: IslandStageHost,
        motion: IslandMotionTransientState,
        layout: IslandLayout,
        state: IslandDisplayState,
        showLiveDormantWings: Bool,
        optics: IslandAccentOptics,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        @ViewBuilder content: () -> Content
    ) {
        self.host = host
        self.motion = motion
        self.layout = layout
        self.state = state
        self.showLiveDormantWings = showLiveDormantWings
        self.optics = optics
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.content = content()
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
            .jadeCursor(.pointer, isActive: (state == .dormant && !host.showsTransientPulseActionStrip) || (state == .awake && !host.context.isDragMagnetActive))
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

            // Inner content snaps ONCE to its target layout width/height (`.transaction { $0.animation = nil }`
            // prevents 35× per-frame `NSHostingView` resize storms inside `JadeWarmTabDeck` during height morphs)
            // while CoreAnimation's native `CALayer.cornerRadius` clips the outer silhouette smoothly at 120 Hz.
            let clipTopExtend: CGFloat = layout.isTopDocked ? liveBottomRadius : 0
            Color.clear
                .frame(width: liveWidth, height: liveHeight + clipTopExtend)
                .overlay(alignment: .top) {
                    content
                        .frame(width: layout.islandRect.width, height: layout.islandRect.height, alignment: .top)
                        .animation(nil, value: layout.islandRect.size)
                        .offset(y: clipTopExtend)
                }
                .clipShape(RoundedRectangle(cornerRadius: liveBottomRadius, style: .continuous))
                .offset(y: liveIslandRect.minY - clipTopExtend)
                .modifier(IslandMidXPinEffect(midX: liveMidX))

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
            let glowWidth = min(trackWidth, max(56, trackWidth * 0.42))
            let focus = min(0.95, max(0.05, CGFloat(rawX)))
            let centerX = bodyBox.minX + inset + trackWidth * focus
            let clampedX = min(bodyBox.maxX - inset - glowWidth * 0.5, max(bodyBox.minX + inset + glowWidth * 0.5, centerX))

            LinearGradient(
                colors: [.clear, accentHighlightColor.opacity(0.82), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: glowWidth, height: 1.4)
            .offset(x: clampedX - glowWidth * 0.5, y: max(0, bodyBox.maxY - 1.4))
        }
    }
}
