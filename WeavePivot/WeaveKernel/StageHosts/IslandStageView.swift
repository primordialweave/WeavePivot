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
    @Namespace private var compartmentNamespace
    @State private var copiedShelfItemID: String?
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
        let showLiveDormantWings = state == .dormant && host.hasLiveDormantWings && !host.isWeftVisible
        let showDormantCollar = state == .dormant
            && (host.hasLiveDormantWings || host.isHoveringDormantIsland)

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
            if state != .dormant || showDormantCollar {
                islandContent(
                    layout: layout,
                    state: state,
                    showLiveDormantWings: showLiveDormantWings,
                    showDormantCollar: showDormantCollar
                )
                .frame(width: layout.islandRect.width, height: layout.islandRect.height, alignment: .top)
                .allowsHitTesting(!showDormantCollar && (state != .awake || host.context.isDragMagnetActive))
                .transition(IslandMotion.contentRevealTransition(reduceMotion: effectiveReduceMotion))
            }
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
        showDormantCollar: Bool
    ) -> some View {
        VStack(spacing: 0) {
            if layout.mode == .notchFused {
                IslandWingHeaderView(
                    host: host,
                    layout: layout,
                    state: state,
                    showLiveDormantWings: showLiveDormantWings,
                    optics: optics,
                    reduceMotion: effectiveReduceMotion,
                    compartmentNamespace: compartmentNamespace
                )
                if state == .expanded {
                    JadeDivider()
                        .frame(height: IslandExpandedContentMetrics.notchDividerHeight)
                        .padding(.horizontal, 16)
                        .opacity(0.68)
                }
            } else if showDormantCollar {
                detachedDormantLiveBar
            } else if state == .expanded {
                detachedExpandedHeader
            }

            if host.showsSearchField {
                // Keep the same responder field above every compartment and the transient search results.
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
                    EmptyView()
                case .awake:
                    awakeBody(layout: layout)
                case .compact:
                    EmptyView()
                case .result:
                    IslandResultBodyView(
                        host: host,
                        layout: layout,
                        optics: optics,
                        copiedResultFeedback: $copiedResultFeedback
                    )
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

    private var detachedExpandedHeader: some View {
        HStack(spacing: 6) {
            WukongCollarSlotSpacer()
            Spacer(minLength: 4)
            IslandCompartmentSwitcher(
                host: host,
                optics: optics,
                reduceMotion: effectiveReduceMotion,
                namespace: compartmentNamespace
            )
            IslandTopCollarUtilityCluster(host: host, state: .expanded, optics: optics)
        }
        .frame(height: IslandExpandedContentMetrics.detachedHeaderHeight - 8)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    private var detachedDormantLiveBar: some View {
        HStack(spacing: 8) {
            if host.islandPreferences.companionMode.showsWukongCharacter || host.isHoveringDormantIsland || host.context.pointerInside {
                WukongCollarSlotSpacer()
            }
            Spacer(minLength: 4)
            if !host.mistEnabled,
               host.context.activeTasks == 0,
               !host.pasteQueueActive,
               let wing = host.activeWidgetLiveWing {
                let wingAccent = wing.priority >= 20 ? ObsidianGoldPalette.champagne : optics.crown
                JadeIcon(
                    name: JadeIconName.resolve(wing.iconName, fallback: .plugins),
                    size: 13,
                    style: .engraved,
                    monochromeColor: wingAccent
                )
                if let leftLabel = wing.leftLabel, !leftLabel.isEmpty {
                    Text(leftLabel)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(1)
                }
                if let rightLabel = wing.rightLabel, !rightLabel.isEmpty {
                    Text(rightLabel)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(wingAccent)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
            } else {
                if host.mistEnabled {
                    JadeIcon(
                        name: .mistVeil,
                        size: 13.5,
                        style: .engraved,
                        monochromeColor: optics.crown
                    )
                } else if !host.islandPreferences.companionMode.showsWukongCharacter && !host.context.pointerInside {
                    JadeIcon(
                        name: .brand,
                        size: 13.5,
                        style: .engraved,
                        monochromeColor: optics.crown
                    )
                }
                if host.context.activeTasks > 0 {
                    HStack(spacing: 4) {
                        Circle().fill(optics.crown).frame(width: 5.5, height: 5.5)
                        Text("\(host.context.activeTasks)")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.92))
                            .contentTransition(.numericText())
                    }
                } else if host.pasteQueueActive {
                    HStack(spacing: 3) {
                        JadeIcon(name: .queue, size: 12.5, style: .engraved, monochromeColor: ObsidianGoldPalette.champagne)
                        Text("\(host.pasteQueueCount)")
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.92))
                            .contentTransition(.numericText())
                    }
                } else {
                    JadeIcon(
                        name: .expand,
                        size: 12.5,
                        style: .engraved,
                        monochromeColor: ObsidianGoldPalette.champagne.opacity(host.context.pointerInside ? 0.92 : 0.62)
                    )
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        } else if layout.mode == .detachedCapsule {
            HStack(spacing: 8) {
                WukongCollarSlotSpacer()
                Text(host.text("app.name"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(ObsidianGoldPalette.primaryText)
                Spacer(minLength: 4)
                JadeIcon(name: .expand, size: 13.5, style: .engraved, monochromeColor: optics.crown)
            }
            .padding(.horizontal, 14)
            .frame(maxHeight: .infinity)
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private var expandedCompartmentBody: some View {
        if !host.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            IslandSearchResultsView(host: host, optics: optics)
                .padding(.horizontal, 14)
        } else {
            Group {
                if let activePluginID = host.context.activePluginCompartmentID {
                    IslandPluginCompartmentView(host: host, widgetID: activePluginID, optics: optics)
                } else {
                    switch host.context.activeCompartment {
                    case .hub:
                        sizedCompartment {
                            IslandBlackGoldBentoDeckView(
                                host: host,
                                optics: optics,
                                reduceMotion: effectiveReduceMotion
                            )
                        }
                    case .shelf:
                        sizedCompartment {
                            IslandShelfCompartmentView(
                                host: host,
                                optics: optics,
                                copiedShelfItemID: $copiedShelfItemID,
                                onCopyShelfItem: triggerShelfItemCopy,
                                contextMenuBuilder: shelfContextMenu(for:)
                            )
                        }
                    case .activity:
                        IslandActivityCompartmentView(host: host, optics: optics)
                    }
                }
            }
            .id(host.context.activePluginCompartmentID ?? host.context.activeCompartment.rawValue)
            .transition(
                IslandMotion.compartmentSlideTransition(
                    direction: host.context.compartmentTransitionDirection,
                    reduceMotion: effectiveReduceMotion
                )
            )
            .modifier(IslandSwipeScrubModifier(motion: host.motion, reduceMotion: effectiveReduceMotion))
        }
    }

    @ViewBuilder
    private func sizedCompartment<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let preferredHeight = host.expandedContentMetrics(for: host.context).belowNeckHeight
            - IslandExpandedContentMetrics.chromeHeight(for: .notchFused)
        let availableHeight = host.layout.bodyRect.height
            - IslandExpandedContentMetrics.chromeHeight(for: host.layout.mode)
        if preferredHeight > availableHeight + 0.5 {
            JadeScrollViewport { content().fixedSize(horizontal: false, vertical: true) }
        } else {
            content()
        }
    }

    // MARK: - Shelf Actions & Context Menu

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

/// Isolated `ViewModifier` reading `motion.swipeScrubOffset` so 120 Hz horizontal two-finger
/// scrubbing translates the active compartment cleanly without re-evaluating its inner subtree (`MOTION_STANDARD V2.0`).
private struct IslandSwipeScrubModifier: ViewModifier {
    let motion: IslandMotionTransientState
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        content
            .offset(x: reduceMotion ? 0 : motion.swipeScrubOffset)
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
                showDormantGoldRim: !showExpandedSheen && !showJadeBeam && (isAutoHideThread || (host.goldRimStyle != .hidden && !host.isWeftVisible)),
                rimPalette: host.islandPreferences.rimPalette,
                useGPUAmbientGoldRim: host.usesGPUGoldRim,
                goldRimAmbientActive: host.goldRimAmbientActive,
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
                host.handleIslandTap()
            }
            .jadeContextMenu {
                host.islandShellContextMenuEntries()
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

            // Inner content stays anchored at its target layout width and clips cleanly inside `liveShape`
            // so opening/closing/pulling never squeezes buttons or triggers text wrapping jitter.
            content
                .offset(x: layout.islandRect.minX, y: layout.islandRect.minY)
                .clipShape(liveShape)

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

            // GPU-composited CoreAnimation「游龙玉丝」contour beam tracing the curved island perimeter
            // whenever background tasks or Settings preview beam are active (`ADR-024` Phase 3, 0% idle CPU).
            if showJadeBeam {
                IslandJadeBorderBeamLayerView(
                    shape: liveShape,
                    isActive: true,
                    reduceMotion: reduceMotion,
                    flat: reduceTransparency,
                    accentColor: optics.body,
                    accentHighlightColor: optics.crown
                )
                .frame(width: layout.panelFrame.width, height: layout.panelFrame.height)
                .allowsHitTesting(false)
            }

            // macOS 26 Liquid Glass satellite pearl (`GlassEffectContainer` + `glassEffectID`, `ADR-024` Phase 3).
            IslandLiquidSatelliteOverlay(
                islandRect: liveIslandRect,
                satelliteRect: host.activeSatelliteCanvasRect,
                badge: host.activeSatelliteBadge,
                surfaceStyle: host.surfaceStyle,
                accentColor: optics.body,
                accentHighlightColor: optics.crown,
                reduceMotion: reduceMotion,
                reduceTransparency: reduceTransparency,
                onTap: {
                    host.handleSatelliteTap()
                }
            )
            .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)
        }
    }
}

/// Tiny leaf isolating 120 Hz `motion.cursorSpecularX` pointer updates from the entire Island view tree.
private struct IslandCursorSpecularLeaf: View {
    let motion: IslandMotionTransientState
    let shape: NotchIslandShape
    let safeAreaTop: CGFloat
    let accentHighlightColor: Color

    var body: some View {
        let bodyBox = shape.bodyRect
        if let rawX = motion.cursorSpecularX, bodyBox.width > 20 {
            let focus = min(0.95, max(0.05, Double(rawX)))
            let startLoc = max(0, focus - 0.20)
            let endLoc = min(1, focus + 0.20)
            shape
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .clear, location: startLoc),
                            .init(color: accentHighlightColor.opacity(0.85), location: focus),
                            .init(color: .clear, location: endLoc),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: UnitPoint(x: bodyBox.minX / max(bodyBox.maxX, 1), y: 1),
                        endPoint: UnitPoint(x: 1, y: 1)
                    ),
                    lineWidth: 1.4
                )
                .mask(alignment: .top) {
                    Rectangle().padding(.top, shape.isNotchFused ? safeAreaTop + 2 : 0)
                }
        }
    }
}
