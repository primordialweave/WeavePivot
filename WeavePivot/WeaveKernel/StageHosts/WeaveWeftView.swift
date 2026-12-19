import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

private struct WeftSearchHitRectKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if !next.isEmpty { value = next }
    }
}

/// Top-edge Golden Weft (`金纬`) SwiftUI stage (`ADR-021`, `CLP-13`..`CLP-16`).
/// Unfurls from the dormant golden Island rim into a parabolic golden silk cord carrying
/// screenshots, Xuan-paper notes, links, and files on Jade Clasps separated by a Weave Knot.
struct WeaveWeftView: View {
    @Bindable var host: WeaveWeftHost
    @FocusState private var searchFieldFocused: Bool

    var body: some View {
        let _ = host.localizationGeneration
        let sizePreset = host.weftSize
        let cardAreaH = WeaveWeftLayout.photoMaxHeight(size: sizePreset) + 90

        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let assets = host.displayedItems
            let layout = host.trackLayout(width: width)

            ZStack(alignment: .topLeading) {
                GoldenWeftCordView(
                    width: width,
                    flat: layout.isFlat,
                    usesRuyiStaffCord: host.companionMode.usesRuyiStaffProps
                )

                if assets.isEmpty {
                    Text(host.text(host.isSearchActive ? "component.results.none" : "weft.empty.hint"))
                        .font(JadeTypography.captionMedium)
                        .foregroundStyle(ObsidianGoldPalette.primaryText)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 8.5)
                        .background(
                            Capsule(style: .continuous)
                                .fill(ObsidianGoldPalette.tile)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(ObsidianGoldPalette.burnished.opacity(0.42), lineWidth: 0.9)
                                )
                        )
                        .shadow(color: .black.opacity(0.42), radius: 10, y: 4)
                        .position(x: width / 2, y: WeaveWeftLayout.ropeY(x: width / 2, width: width, flat: layout.isFlat) + 38)
                        .transition(.opacity)
                }

                if let knotX = WeaveWeftLayout.knotX(
                    pinnedCount: layout.pinnedCount,
                    totalCount: layout.count,
                    width: width,
                    size: sizePreset,
                    scrollOffset: 0
                ) {
                    WeaveKnotView()
                        .modifier(WeftKnotTrackModifier(x: knotX, layout: layout, scrollPosition: host.scrollPosition))
                        .transition(.opacity)
                }

                WeftCardTrack(host: host, assets: assets, layout: layout, cardAreaHeight: cardAreaH)

                if host.isSearchActive {
                    searchBar(width: width, yOffset: cardAreaH + 8)
                        .transition(host.reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }

                if host.isInlineEditorVisible {
                    inlineEditOverlay(width: width, yOffset: cardAreaH * 0.45)
                        .zIndex(10)
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                }
            }
            .animation(
                JadeMotion.resolve(
                    JadeMotion.spatial,
                    reduceMotion: host.reduceMotion,
                    rhythm: host.appearancePreferences.motionRhythm
                ),
                value: host.itemsOrderGeneration
            )
            .animation(
                JadeMotion.resolve(
                    JadeMotion.spatial,
                    reduceMotion: host.reduceMotion,
                    rhythm: host.appearancePreferences.motionRhythm
                ),
                value: host.pinnedCount
            )
            .animation(
                JadeMotion.resolve(
                    JadeCardChoreography.filterReflowAnimation,
                    reduceMotion: host.reduceMotion,
                    rhythm: host.appearancePreferences.motionRhythm
                ),
                value: assets.map(\.id)
            )
        }
        .coordinateSpace(name: "weft-window")
        .onPreferenceChange(WeftSearchHitRectKey.self) { rect in
            host.updateSearchHitRect(rect)
        }
        .onChange(of: host.searchFocusToken, initial: true) { _, _ in
            if host.isSearchActive {
                searchFieldFocused = true
            }
        }
        .environment(\.jadeWarmTabActivity, host.stageActivity)
        .environment(\.jadeTooltipActiveAlways, true)
        .environment(\.jadeTooltipVisualStyle, .obsidianGold)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.jadeAccentMaterial, .obsidianGold)
        .environment(\.jadeAppearance, host.appearancePreferences)
        .environment(\.jadeTypography, JadeTypographyScale(preferences: host.appearancePreferences))
        .environment(\.colorScheme, .dark)
        .fontDesign(host.appearancePreferences.fontStyle.swiftUIDesign)
    }

    private func searchBar(width: CGFloat, yOffset: CGFloat) -> some View {
        let activeBoard = (!host.mistEnabled)
            ? host.pinboards.first(where: { $0.id == host.selectedBoardID })
            : nil
        let showBoardSwitcher = !host.mistEnabled && !host.pinboards.isEmpty
        return HStack(spacing: 8) {
            JadeSearchCapsule(
                hasQuery: !host.searchQuery.isEmpty,
                focused: searchFieldFocused,
                clearLabel: host.text("component.search.clear"),
                clear: {
                    host.searchQuery = ""
                    searchFieldFocused = true
                }
            ) {
                HStack(spacing: 8) {
                    JadeTextField(
                        placeholder: host.text("weft.search.placeholder"),
                        text: $host.searchQuery,
                        showsSurface: false,
                        focus: $searchFieldFocused,
                        onSubmit: { host.submitSearchMatch(plainTextOnly: NSEvent.modifierFlags.contains(.shift)) }
                    )
                    JadeBadge(count: host.displayedItems.count, style: .selected, compact: true, maxCount: nil)
                    JadeKeycapBadge("⏎")
                }
            }
            .frame(width: max(1, min(showBoardSwitcher ? 360 : 440, width - (showBoardSwitcher ? 190 : 80))), height: 35)
            .shadow(color: .black.opacity(0.46), radius: 12, y: 5)

            if showBoardSwitcher {
                WeftBoardSwitcherPill(
                    title: activeBoard?.name ?? host.text("clipboard.filter.all"),
                    icon: JadeIconName.resolve(activeBoard?.iconName ?? "bookmark", fallback: .bookmark),
                    isActive: activeBoard != nil,
                    tooltip: host.text("clipboard.boards.section")
                ) {
                    host.cycleSelectedBoard(forward: true)
                }
            }
        }
        .background(
            GeometryReader { g in
                Color.clear.preference(key: WeftSearchHitRectKey.self, value: g.frame(in: .named("weft-window")))
            }
        )
        .position(x: width / 2, y: yOffset)
    }

    private func inlineEditOverlay(width: CGFloat, yOffset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            JadeTextArea(text: $host.editingDraftText, monospaced: true, minHeight: 92, radius: 10)
                .accessibilityLabel(host.text("clipboard.action.edit"))
                .scrollIndicators(.hidden)
                .frame(height: 92)

            HStack(spacing: 8) {
                Spacer()
                JadePill(host.text("component.action.cancel"), emphasis: .regular, height: 28, horizontalPadding: 12) {
                    host.cancelInlineEdit()
                }

                JadePill(host.text("component.action.confirm"), emphasis: .prominent, height: 28, horizontalPadding: 13) {
                    host.commitInlineEdit()
                }
            }
        }
        .padding(12)
        .frame(width: min(380, width - 60))
        .jadeSurface(.shell, radius: 21)
        .shadow(color: .black.opacity(0.50), radius: 14, y: 6)
        .position(x: width / 2, y: yOffset)
    }
}

/// Companion 3D Obsidian Gold board switcher paired with `JadeSearchCapsule` (matched 35 pt height,
/// sculpted cabochon nephrite/imperial-gold stone, champagne rim, and Song-dynasty filigree).
private struct WeftBoardSwitcherPill: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeAppearance) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let icon: JadeIconName
    let isActive: Bool
    let tooltip: String
    let action: () -> Void

    var body: some View {
        let highContrast = contrast == .increased
        let cornerRadius = min(20, max(6, 18 * CGFloat(appearance.cornerSoftness.radiusMultiplier)))
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let labelColor: Color = isActive
            ? JadeObsidianPalette.obsidianGlyph
            : (isHovered ? JadeObsidianPalette.primaryInk : JadeObsidianPalette.secondaryInk)
        let cueColor: Color = isActive
            ? JadeObsidianPalette.obsidianGlyph.opacity(0.68)
            : (isHovered ? JadeObsidianPalette.champagne : JadeObsidianPalette.tertiaryInk)
        let rimColor: Color = if highContrast {
            JadeObsidianPalette.champagne
        } else if isHovered {
            JadeObsidianPalette.specularRimHover
        } else {
            JadeObsidianPalette.specularRim
        }

        Button(action: action) {
            HStack(spacing: 5.5) {
                JadeIcon(
                    name: icon,
                    size: 15,
                    style: .engraved,
                    monochromeColor: isActive
                        ? JadeObsidianPalette.obsidianGlyph
                        : (isHovered ? JadeObsidianPalette.champagne : JadeObsidianPalette.secondaryInk)
                )
                Text(title)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(labelColor)
                    .lineLimit(1)
                JadeIcon(
                    name: .swapHorizontal,
                    size: 10.5,
                    style: .engraved,
                    monochromeColor: cueColor
                )
            }
            .padding(.horizontal, 12)
            .frame(height: 35)
            .background {
                JadeObsidianSculptedSurface(
                    shape: shape,
                    tone: isActive ? .prominent : .regular,
                    hovered: isHovered,
                    elevation: isActive ? 0.92 : 0.72
                )
            }
            .overlay {
                if !isActive {
                    shape
                        .strokeBorder(rimColor, lineWidth: highContrast ? 1.8 : 0.85)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(shape)
            .environment(\.jadeIconHovered, isHovered)
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focusEffectDisabled()
        .shadow(color: .black.opacity(0.46), radius: 12, y: 5)
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isActive)
        .jadeTooltip(tooltip, shortcut: "⇥")
        .accessibilityLabel(tooltip)
        .accessibilityValue(title)
    }
}

private struct WeftCardTrack: View {
    let host: WeaveWeftHost
    let assets: [WeaveAsset]
    let layout: WeftTrackLayout
    let cardAreaHeight: CGFloat

    var body: some View {
        let placedAssets = layout.retainedIndices(in: host.scrollPosition.windowStep).map {
            (index: $0, asset: assets[$0])
        }
        ForEach(placedAssets, id: \.asset.id) { index, asset in
            let rank = layout.count - index
            WeftHangingCardView(
                asset: asset,
                host: host,
                sizePreset: layout.size,
                shortcutNumber: (1...9).contains(rank) ? rank : nil
            )
            .modifier(WeftPendulumSwayModifier(
                layout: layout,
                index: index,
                cardAreaHeight: cardAreaHeight,
                hidesClippedCardsFromAccessibility: host.isSearchActive,
                scrollPosition: host.scrollPosition,
                channel: host.pendulumPhysics.channel(for: asset.id),
                reduceMotion: host.reduceMotion
            ))
            .zIndex(index < layout.pinnedCount ? 2 : 1)
            .transition(
                .asymmetric(
                    insertion: host.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -18)),
                    removal: host.reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .offset(y: -14)).combined(with: .scale(scale: 0.94, anchor: .top))
                )
            )
            .onAppear {
                if ThumbnailService.supportsThumbnail(for: asset) {
                    host.requestThumbnail?(asset)
                }
            }
        }
    }
}

/// Read the scroll and pendulum channels here, so a frame changes only a fixed-size
/// card's transform and edge visibility. Card bodies receive stable inputs during travel.
private struct WeftPendulumSwayModifier: ViewModifier {
    let layout: WeftTrackLayout
    let index: Int
    let cardAreaHeight: CGFloat
    let hidesClippedCardsFromAccessibility: Bool
    let scrollPosition: WeftScrollPosition
    let channel: WeftPendulumCardChannel
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        let baseX = layout.unscrolledCenterX(at: index)
        let travel = layout.movesWithScroll(index) ? scrollPosition.offset : 0
        let x = baseX + travel
        let ropeY = WeaveWeftLayout.ropeY(x: x, width: layout.width, flat: layout.isFlat)
        let clipX = index >= layout.pinnedCount ? layout.scrollBounds : nil
        let edgeFade = min(1, max(0, min(x, layout.width - x) / 86))
        let opacity = Double(edgeFade * boundFade(x: x, clipX: clipX))
        let isFullyVisible = clipX.map {
            WeaveWeftLayout.isCardFullyVisible(centerX: x, in: $0, size: layout.size)
        } ?? true
        let isInteractive = isFullyVisible && opacity > 0.08

        content
            .offset(y: reduceMotion ? 0 : channel.offsetY)
            .rotationEffect(.degrees(reduceMotion ? 0 : rotation(x: x)), anchor: .top)
            .frame(width: layout.cardWidth, height: cardAreaHeight, alignment: .top)
            .offset(x: travel, y: ropeY - WeaveWeftLayout.pinAbove)
            .opacity(opacity)
            .allowsHitTesting(isInteractive)
            .accessibilityHidden(hidesClippedCardsFromAccessibility && !isInteractive)
            .position(x: baseX, y: cardAreaHeight / 2)
    }

    private func rotation(x: CGFloat) -> Double {
        let plumb = WukongWeftPendulumBank.catenaryPlumbAngleRadians(
            x: x, width: layout.width, sag: WeaveWeftLayout.sag(width: layout.width), flat: layout.isFlat
        )
        return min(14, max(-14, Double(plumb * 180 / .pi) + channel.angleDegrees))
    }

    private func boundFade(x: CGFloat, clipX: ClosedRange<CGFloat>?) -> CGFloat {
        guard let clipX else { return 1 }
        let halfWidth = layout.cardWidth / 2
        let leftOverflow = clipX.lowerBound - (x - halfWidth)
        if leftOverflow > 0 {
            return max(0, 1 - leftOverflow / (layout.cardWidth * 0.65))
        }
        return x + halfWidth > clipX.upperBound ? 0.32 : 1
    }
}

private struct WeftKnotTrackModifier: ViewModifier {
    let x: CGFloat
    let layout: WeftTrackLayout
    let scrollPosition: WeftScrollPosition

    func body(content: Content) -> some View {
        let travel = layout.movesWithScroll(0) ? scrollPosition.offset : 0
        let baseY = WeaveWeftLayout.ropeY(x: x, width: layout.width, flat: layout.isFlat)
        let y = WeaveWeftLayout.ropeY(x: x + travel, width: layout.width, flat: layout.isFlat)
        content.offset(x: travel, y: y - baseY).position(x: x, y: baseY + 0.5)
    }
}

/// Parabolic warm-gold silk / Ruyi Jingu Bang weft cord (`金纬 · 如意金箍横梁`) stretching across the screen (`CLP-13`, `ADR-029`).
private struct GoldenWeftCordView: View {
    let width: CGFloat
    var flat: Bool = false
    var usesRuyiStaffCord: Bool = true

    private func cordSegmentPath(from minX: CGFloat, to maxX: CGFloat) -> Path {
        Path { p in
            let steps = 48
            for step in 0...steps {
                let t = CGFloat(step) / CGFloat(steps)
                let x = minX + (maxX - minX) * t
                let y = WeaveWeftLayout.ropeY(x: x, width: width, flat: flat)
                if step == 0 {
                    p.move(to: CGPoint(x: x, y: y))
                } else {
                    p.addLine(to: CGPoint(x: x, y: y))
                }
            }
        }
    }

    private func cordTangentRadians(at x: CGFloat) -> CGFloat {
        guard !flat, width > 1 else { return 0 }
        let dx: CGFloat = 3.0
        let y0 = WeaveWeftLayout.ropeY(x: x - dx, width: width, flat: false)
        let y1 = WeaveWeftLayout.ropeY(x: x + dx, width: width, flat: false)
        return atan2(y1 - y0, dx * 2.0)
    }

    var body: some View {
        let cordHeight = WeaveWeftLayout.ropeTop + (flat ? 0 : WeaveWeftLayout.sag(width: width)) + 26

        // Single synchronous vector Canvas delegating directly to the shared `RuyiStaffCanvasRenderer`
        // so Golden Weft's beam & dual sculpted end-hoops stay 100% unified with Weave Island's Ruyi staff.
        Canvas(rendersAsynchronously: false) { ctx, size in
            let hoopInset = max(28, min(56, width * 0.042))
            let leftHoopX = hoopInset
            let rightHoopX = max(leftHoopX + 40, width - hoopInset)
            let startX = max(6, leftHoopX - 20)
            let endX = min(size.width - 6, rightHoopX + 20)
            let path = cordSegmentPath(from: startX, to: endX)

            if width > 200 {
                RuyiStaffCanvasRenderer.drawCurvedWeftStaff(
                    in: &ctx,
                    path: path,
                    startX: startX,
                    endX: endX,
                    leftEnd: CGPoint(x: leftHoopX, y: WeaveWeftLayout.ropeY(x: leftHoopX, width: width, flat: flat)),
                    leftTangent: cordTangentRadians(at: leftHoopX),
                    rightEnd: CGPoint(x: rightHoopX, y: WeaveWeftLayout.ropeY(x: rightHoopX, width: width, flat: flat)),
                    rightTangent: cordTangentRadians(at: rightHoopX),
                    usesRuyiStaff: usesRuyiStaffCord,
                    shaftThickness: 4.0,
                    ferruleLength: 36.0,
                    ferruleRadius: 5.5
                )
            } else {
                RuyiStaffCanvasRenderer.drawStraightStaff(
                    in: &ctx,
                    from: CGPoint(x: startX, y: WeaveWeftLayout.ropeTop),
                    to: CGPoint(x: endX, y: WeaveWeftLayout.ropeTop),
                    shaftThickness: 3.4,
                    ferruleLength: 18.0,
                    ferruleRadius: 3.8
                )
            }
        }
        .frame(width: width, height: cordHeight)
        .allowsHitTesting(false)
    }
}

/// Obsidian-Gold braided Ruyi Weave Knot (`玄金如意结`) separating pinned (left) from loose scrolling items (right) (`CLP-14`).
private struct WeaveKnotView: View {
    var body: some View {
        let champagne = ObsidianGoldPalette.champagne
        let burnished = ObsidianGoldPalette.burnished
        let obsidian = ObsidianGoldPalette.tile

        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 4.0, y: 4.0))
                p.addQuadCurve(to: CGPoint(x: 1.4, y: 13.5), control: CGPoint(x: 4.2, y: 8.5))
                p.move(to: CGPoint(x: 6.0, y: 4.0))
                p.addQuadCurve(to: CGPoint(x: 8.6, y: 12.5), control: CGPoint(x: 6.2, y: 8.0))
            }
            .stroke(burnished.opacity(0.92), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            .frame(width: 10, height: 15)
            .offset(y: 6.5)

            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [obsidian, Color(red: 36.0 / 255.0, green: 30.0 / 255.0, blue: 20.0 / 255.0)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 10, height: 7.5)
                .overlay(
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [champagne, burnished], startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.95
                        )
                )
                .shadow(color: .black.opacity(0.42), radius: 2.5, y: 1)
        }
        .allowsHitTesting(false)
    }
}

/// Sculpted Obsidian-Gold Ruyi Staff Clasp (`玄铁鎏金箍扣` for loose items; `如意紧箍金扣` for pinned items).
private struct JadeClaspView: View {
    let pinned: Bool

    var body: some View {
        let champagne = ObsidianGoldPalette.champagne
        let burnished = ObsidianGoldPalette.burnished
        let antiqueBronze = ObsidianGoldPalette.antiqueBronze

        let looseObsidianIronFill = LinearGradient(
            colors: [
                Color(red: 36.0 / 255.0, green: 34.0 / 255.0, blue: 40.0 / 255.0),
                Color(red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 22.0 / 255.0),
                Color(red: 30.0 / 255.0, green: 27.0 / 255.0, blue: 24.0 / 255.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        let pinnedBurnishedGoldFill = LinearGradient(
            colors: [
                champagne,
                burnished,
                antiqueBronze
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 4.0, style: .continuous)
                .fill(pinned ? pinnedBurnishedGoldFill : looseObsidianIronFill)
                .frame(width: 11, height: 26)
                .overlay(
                    RoundedRectangle(cornerRadius: 4.0, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    pinned ? Color.white.opacity(0.75) : champagne.opacity(0.72),
                                    pinned ? antiqueBronze : burnished.opacity(0.34)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                )

            // Upper & mid Ruyi hoop bands (`金箍双环卡扣`)
            VStack(spacing: 3.5) {
                Capsule(style: .circular)
                    .fill(pinned ? ObsidianGoldPalette.shell.opacity(0.72) : champagne.opacity(0.88))
                    .frame(width: 7.5, height: 1.8)
                Capsule(style: .circular)
                    .fill(pinned ? ObsidianGoldPalette.shell.opacity(0.50) : burnished.opacity(0.65))
                    .frame(width: 6.0, height: 1.4)
            }
            .padding(.top, 6.5)
        }
        .shadow(color: .black.opacity(0.40), radius: 2.6, y: 1.6)
        .allowsHitTesting(false)
    }
}

/// Full-screen click-through stage view hosting detached Golden Weft cards (`WeaveWeftFreeFallPanel`)
/// so free-falling cards travel smoothly from the top weft cord all the way to the bottom edge of the screen.
struct WeftFreeFallStageView: View {
    @Bindable var host: WeaveWeftHost

    var body: some View {
        let _ = host.localizationGeneration

        ZStack(alignment: .topLeading) {
            Color.clear
            if !host.fallingCards.isEmpty {
                WeftFreeFallOverlay(host: host)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .environment(\.jadeTooltipActiveAlways, true)
        .environment(\.jadeTooltipVisualStyle, .obsidianGold)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.jadeAccentMaterial, .obsidianGold)
        .environment(\.jadeAppearance, host.appearancePreferences)
        .environment(\.jadeTypography, JadeTypographyScale(preferences: host.appearancePreferences))
        .environment(\.colorScheme, .dark)
        .fontDesign(host.appearancePreferences.fontStyle.swiftUIDesign)
    }
}

/// Renders detached Golden Weft cards undergoing 120 Hz rigid-body free-fall (`takeDown`).
/// Each card reads ONLY its own `WeftFreeFallCardChannel` so gravity acceleration & tumble
/// mutate GPU transforms without invalidating hanging cards on the cord.
private struct WeftFreeFallOverlay: View {
    let host: WeaveWeftHost

    var body: some View {
        ForEach(host.fallingCards) { snapshot in
            WeftFreeFallCardView(
                snapshot: snapshot,
                host: host
            )
        }
    }
}

private struct WeftFreeFallCardView: View {
    let snapshot: WeftFreeFallCardSnapshot
    let host: WeaveWeftHost

    var body: some View {
        let channel = snapshot.channel
        let cardAreaHeight = WeaveWeftLayout.photoMaxHeight(size: snapshot.sizePreset) + 90
        let baseY = snapshot.ropeY - WeaveWeftLayout.pinAbove
        let claspPop = channel.claspReleaseProgress

        ZStack(alignment: .top) {
            // Detached jade clasp briefly recoils upward off the silk cord and dissolves.
            if !host.reduceMotion && claspPop < 0.995 {
                JadeClaspView(pinned: snapshot.asset.isPinnedInClipboard)
                    .offset(y: -10.0 * claspPop)
                    .scaleEffect(1.0 + 0.08 * claspPop, anchor: .bottom)
                    .opacity(max(0, 1.0 - claspPop * claspPop))
                    .zIndex(2)
            }

            // Detached card body accelerates downward under real gravity with C¹ pendulum handoff.
            WeftHangingCardView(
                asset: snapshot.asset,
                host: host,
                sizePreset: snapshot.sizePreset,
                shortcutNumber: nil,
                isFreeFallDetached: true,
                detachedSelected: snapshot.wasSelected
            )
            .padding(.top, 14)
            .scaleEffect(channel.scale, anchor: .center)
            .rotationEffect(.degrees(channel.angleDegrees), anchor: .top)
            .offset(x: channel.offsetX, y: channel.offsetY)
            .opacity(channel.opacity)
        }
        .frame(width: snapshot.cardWidth, height: cardAreaHeight, alignment: .top)
        .offset(y: baseY)
        .position(x: snapshot.startX, y: cardAreaHeight / 2)
    }
}

/// Single hanging artifact card (screenshot glass frame / Xuan-paper note slip / link tag / file plaque)
/// complete with damped pendulum swing, breeze, press-and-hold, multi-select, drag-out, and context menu (`CLP-13`..`CLP-17`).
private struct WeftHangingCardView: View {
    let asset: WeaveAsset
    let host: WeaveWeftHost
    let sizePreset: WeaveWeftSize
    let shortcutNumber: Int?
    let isFreeFallDetached: Bool
    let detachedSelected: Bool

    @State private var arrived: Bool
    @State private var pressing = false

    init(
        asset: WeaveAsset,
        host: WeaveWeftHost,
        sizePreset: WeaveWeftSize,
        shortcutNumber: Int?,
        isFreeFallDetached: Bool = false,
        detachedSelected: Bool = false
    ) {
        self.asset = asset
        self.host = host
        self.sizePreset = sizePreset
        self.shortcutNumber = shortcutNumber
        self.isFreeFallDetached = isFreeFallDetached
        self.detachedSelected = detachedSelected
        _arrived = State(initialValue: isFreeFallDetached || !host.arrivingCardIDs.contains(asset.id))
    }

    private var hovering: Bool { !isFreeFallDetached && host.isRevealed && host.hoveredAssetID == asset.id }
    private var isSelected: Bool { isFreeFallDetached ? detachedSelected : host.selectedIDs.contains(asset.id) }
    private var isCopied: Bool { !isFreeFallDetached && host.copiedIDs.contains(asset.id) }
    private var isHeld: Bool { !isFreeFallDetached && host.heldAssetIDs.contains(asset.id) }
    private var isMasked: Bool { host.mistEnabled && !hovering }

    private var naturalContentSize: CGSize {
        let icon = JadeIconName.forAsset(asset)
        if !host.mistEnabled,
           SourceCodeLanguage.infer(for: asset) == nil,
           !asset.isMultiFileBundle,
           (asset.kind == .image || icon == .image || icon == .video),
           let thumb = host.thumbnailProvider?(asset.id) {
            return thumb.size
        }
        return CGSize(width: 148, height: 102)
    }

    private var contentSize: CGSize {
        WeaveWeftLayout.fittedContentSize(for: naturalContentSize, size: sizePreset)
    }

    @ViewBuilder
    private var cardBody: some View {
        let inset = WeaveWeftLayout.cardFrameInset
        let corner = WeaveWeftLayout.cardCornerRadius
        let innerCorner = max(6, corner - inset)
        let warmGold = ObsidianGoldPalette.burnished
        let champagne = ObsidianGoldPalette.champagne
        let resolvedThumb = isMasked ? nil : host.thumbnailProvider?(asset.id)
        let resolvedBundleThumbs: [String: NSImage] = {
            guard !isMasked, asset.isMultiFileBundle, let provider = host.filePathThumbnailProvider else {
                return [:]
            }
            var map: [String: NSImage] = [:]
            for path in asset.allExternalFilePaths.prefix(3) {
                if let img = provider(path) {
                    map[path] = img
                }
            }
            return map
        }()

        Group {
            if host.cardStyle == .artifact {
                WeftArtifactBodyView(
                    asset: asset,
                    form: host.cachedArtifactForm(
                        for: asset,
                        hasThumbnail: resolvedThumb != nil
                    ),
                    contentSize: contentSize,
                    thumbnail: resolvedThumb,
                    bundleThumbnails: resolvedBundleThumbs,
                    isMasked: isMasked,
                    isSelected: isSelected,
                    isHovering: false,
                    reduceTransparency: host.reduceTransparency
                )
            } else {
                // Obsidian-Gold Classic Plaque (`玄金经典笺`)
                let innerShape = RoundedRectangle(cornerRadius: innerCorner, style: .continuous)
                let outerShape = RoundedRectangle(cornerRadius: corner, style: .continuous)

                cardContent
                    .frame(width: contentSize.width, height: contentSize.height)
                    .background(ObsidianGoldPalette.shell)
                    .clipShape(innerShape)
                    .overlay {
                        innerShape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.55), warmGold.opacity(0.18)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.85
                            )
                            .allowsHitTesting(false)
                    }
                    .padding(inset)
                    .background(
                        outerShape.fill(
                            LinearGradient(
                                colors: [ObsidianGoldPalette.tile, Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    )
                    .overlay {
                        outerShape
                            .strokeBorder(
                                isSelected
                                    ? LinearGradient(
                                        colors: [champagne, warmGold, ObsidianGoldPalette.antiqueBronze],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                    : LinearGradient(
                                        colors: [champagne.opacity(0.28), warmGold.opacity(0.14)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                lineWidth: isSelected ? 2.2 : 0.95
                            )
                            .allowsHitTesting(false)
                    }
                    .shadow(color: Color.black.opacity(0.46), radius: 9.5, x: 0, y: 4.5)
            }
        }
        // Flatten multi-layer card artwork + static cast shadow into one Metal texture so
        // 120Hz horizontal scrolling, hover sweeps, pendulum sway, and free-fall only mutate GPU layer transforms.
        .padding(20)
        .drawingGroup(opaque: false, colorMode: .nonLinear)
        .padding(-20)
    }

    var body: some View {
        let _ = host.thumbnailRevision
        let corner = WeaveWeftLayout.cardCornerRadius
        let warmGold = ObsidianGoldPalette.burnished
        let champagne = ObsidianGoldPalette.champagne

        if isFreeFallDetached {
            cardBody
        } else {
            VStack(spacing: -12) {
                JadeClaspView(pinned: asset.isPinnedInClipboard)
                    .zIndex(2)

                cardBody
                    // Cheap GPU hover specular rim outside `.drawingGroup()` so sweeping the pointer
                    // across cards never invalidates or re-rasterizes card Metal textures.
                    .overlay {
                        if hovering && !isSelected && !isHeld {
                            RoundedRectangle(cornerRadius: corner, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [champagne.opacity(0.48), warmGold.opacity(0.24)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1.0
                                )
                                .allowsHitTesting(false)
                        }
                    }
                    .saturation(isHeld ? 0.1 : 1.0)
                .opacity(isHeld ? 0.34 : 1.0)
                .scaleEffect(pressing ? 0.95 : (hovering ? 1.035 : 1.0), anchor: .top)
                .animation(
                    JadeMotion.resolve(
                        pressing ? JadeMotion.interactive : JadeMotion.selection,
                        reduceMotion: host.reduceMotion,
                        rhythm: host.appearancePreferences.motionRhythm
                    ),
                    value: pressing
                )
                .animation(
                    JadeMotion.resolve(
                        JadeMotion.hover,
                        reduceMotion: host.reduceMotion,
                        rhythm: host.appearancePreferences.motionRhythm
                    ),
                    value: hovering
                )
                .overlay(alignment: .topLeading) {
                    if hovering && !isHeld && !asset.isPinnedInClipboard {
                        Button {
                            host.takeDown(asset)
                        } label: {
                            JadeIcon(
                                name: .xmark,
                                size: 11,
                                style: .engraved,
                                monochromeColor: ObsidianGoldPalette.primaryText
                            )
                            .frame(width: 21, height: 21)
                            .background(ObsidianGoldPalette.badgeObsidian.opacity(0.95), in: Circle())
                            .overlay(Circle().strokeBorder(warmGold.opacity(0.55), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .jadeTooltip(
                            host.text("weft.action.takedown"),
                            icon: .xmark
                        )
                        .padding(6)
                        .transition(host.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.65)))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    let hasStatusBadge = isSelected
                        || host.queueOrdinalByID[asset.id] != nil
                        || (shortcutNumber != nil && host.isSearchActive)
                    let showClaspButton = hovering && !isHeld

                    if hasStatusBadge || showClaspButton {
                        HStack(spacing: 4) {
                            if isSelected {
                                ZStack {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: [champagne, warmGold],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                    JadeIcon(name: .check, size: 11, style: .engraved, monochromeColor: ObsidianGoldPalette.shell, strokeScale: 1.25)
                                }
                                .frame(width: 20, height: 20)
                                .shadow(color: .black.opacity(0.32), radius: 2, y: 1)
                            } else if let ordinal = host.queueOrdinalByID[asset.id] {
                                Text(ClipboardPasteQueue.circledBadge(for: ordinal))
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(ObsidianGoldPalette.shell)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(champagne.opacity(0.95), in: Capsule())
                                    .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                            } else if let shortcutNumber, host.isSearchActive {
                                JadeKeycapBadge("⌘\(shortcutNumber)")
                            }

                            if showClaspButton {
                                Button {
                                    host.togglePin(asset)
                                } label: {
                                    JadeIcon(
                                        name: asset.isPinnedInClipboard ? .pinFilled : .pin,
                                        size: 11,
                                        style: .engraved,
                                        monochromeColor: asset.isPinnedInClipboard ? ObsidianGoldPalette.shell : champagne
                                    )
                                    .frame(width: 21, height: 21)
                                    .background {
                                        if asset.isPinnedInClipboard {
                                            Circle().fill(
                                                LinearGradient(
                                                    colors: [champagne, warmGold],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                        } else {
                                            Circle().fill(ObsidianGoldPalette.badgeObsidian.opacity(0.95))
                                        }
                                    }
                                    .overlay(
                                        Circle().strokeBorder(
                                            asset.isPinnedInClipboard ? champagne.opacity(0.85) : warmGold.opacity(0.55),
                                            lineWidth: 0.85
                                        )
                                    )
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()
                                .jadeTooltip(
                                    host.text(asset.isPinnedInClipboard ? "component.asset.unpin" : "weft.action.pin"),
                                    icon: asset.isPinnedInClipboard ? .pinFilled : .pin
                                )
                                .transition(host.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.65)))
                            }
                        }
                        .padding(6)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if hovering, let sourceIcon = SourceAppMetadataResolver.shared.resolve(
                        bundleID: asset.sourceBundleID,
                        fallbackName: ""
                    ).icon {
                        Image(nsImage: sourceIcon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 15, height: 15)
                            .padding(5)
                            .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .bottom) {
                    if isCopied {
                        let key = host.copiedFeedbackByID[asset.id] ?? "clipboard.copied"
                        HStack(spacing: 4) {
                            JadeIcon(
                                name: .check,
                                size: 11,
                                style: .engraved,
                                monochromeColor: champagne
                            )
                            Text(host.text(key))
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(champagne)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(ObsidianGoldPalette.badgeObsidian.opacity(0.96), in: Capsule())
                        .overlay(Capsule().strokeBorder(warmGold.opacity(0.65), lineWidth: 0.85))
                        .shadow(color: .black.opacity(0.36), radius: 6, y: 2)
                        .offset(y: 16)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .jadeCursor(.grabbing, isActive: !isHeld && host.isDraggingCard)
                .onTapGesture(count: 2) {
                    host.handleCardDoubleClick(asset)
                }
                .onTapGesture(count: 1) {
                    let shift = NSEvent.modifierFlags.contains(.shift)
                    let option = NSEvent.modifierFlags.contains(.option)
                    if option && !shift {
                        host.handleCardPlainTextCopy(asset)
                    } else {
                        host.handleCardClick(asset, shiftHeld: shift)
                    }
                }
                .onLongPressGesture(minimumDuration: 0.45, pressing: { isDown in
                    pressing = isDown
                }, perform: {
                    pressing = false
                    host.handleCardLongPress(asset)
                })
            .onHover { inside in
                guard host.isRevealed else { return }
                host.setCardHovering(asset, hovering: inside)
            }
        }
            .offset(y: arrived || host.reduceMotion ? 0 : -40)
            .opacity(arrived || host.reduceMotion ? 1 : 0)
            .onAppear { arrive() }
            .onChange(of: isCopied) { _, copied in
                if copied {
                    host.pendulumPhysics.nudge(
                        cardID: asset.id,
                        angularVelocityDelta: 56.0,
                        verticalVelocityDelta: 16.0,
                        reduceMotion: host.reduceMotion,
                        window: host.panel
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        if isMasked {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 20.0 / 255.0, green: 19.0 / 255.0, blue: 24.0 / 255.0),
                        Color(red: 12.0 / 255.0, green: 12.0 / 255.0, blue: 15.0 / 255.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(spacing: 5) {
                    JadeIcon(name: .mistVeil, size: 23, style: .engraved, monochromeColor: ObsidianGoldPalette.champagne)
                    Text(MistShieldMask.fixedPlaceholder)
                        .font(JadeTypography.micro)
                        .foregroundStyle(ObsidianGoldPalette.secondaryText)
                        .lineLimit(1)
                }
                .padding(8)
            }
        } else if SourceCodeLanguage.infer(for: asset) != nil {
            WeftSourceExcerptView(asset: asset, limit: 4_096, isMasked: false) { preview in
                switch preview {
                case .media:
                    classicThumbnailContent(isTransportStream: true)
                case .source(let excerpt):
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            JadeIcon(name: .code, size: 11, style: .engraved, monochromeColor: ObsidianGoldPalette.champagne)
                            Text(asset.preferredDisplayTitle)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(ObsidianGoldPalette.champagne)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if let excerpt, !excerpt.isEmpty {
                            Text(excerpt)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(ObsidianGoldPalette.primaryText.opacity(0.88))
                                .lineLimit(4)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(9)
                    .background(ObsidianGoldPalette.shell)
                }
            }
        } else if (asset.kind == .image || asset.kind == .file),
                  host.thumbnailProvider?(asset.id) != nil {
            classicThumbnailContent()
        } else if asset.kind == .link {
            linkSlipContent
        } else if asset.kind == .file {
            filePlaqueContent
        } else {
            noteSlipContent
        }
    }

    private func classicObsidianTitleBadge(_ text: String, maxWidth: CGFloat? = nil) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(ObsidianGoldPalette.primaryText)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .frame(maxWidth: maxWidth)
            .background(ObsidianGoldPalette.badgeObsidian.opacity(0.92), in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(ObsidianGoldPalette.burnished.opacity(0.40), lineWidth: 0.7)
            )
    }

    @ViewBuilder
    private func classicThumbnailContent(isTransportStream: Bool = false) -> some View {
        if let thumb = host.thumbnailProvider?(asset.id) {
            let icon = JadeIconName.forAsset(asset)
            let isVideo = isTransportStream || icon == .video
            let isDocumentCrop = asset.kind == .file && !isVideo && icon != .image
            ZStack(alignment: .bottom) {
                Image(nsImage: thumb)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(
                        width: contentSize.width,
                        height: contentSize.height,
                        alignment: isDocumentCrop ? .top : .center
                    )
                    .clipped()
                if isVideo {
                    JadeVideoPlayBadge(diameter: 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if asset.kind == .file {
                    classicObsidianTitleBadge(
                        asset.preferredDisplayTitle,
                        maxWidth: max(20, contentSize.width - 14)
                    )
                    .padding(.bottom, 5)
                }
            }
        } else {
            filePlaqueContent
        }
    }

    private var noteSlipContent: some View {
        let raw = asset.readableText ?? asset.defaultDisplayTitle
        let hint = AssetContextDetector.detect(in: raw)
        let lines = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)
        let titleLine = asset.customAlias ?? lines.first ?? asset.defaultDisplayTitle
        let bodyText = asset.customAlias != nil ? raw : lines.dropFirst().joined(separator: "\n")

        return VStack(alignment: .leading, spacing: 4) {
            if case .hexColor(_, let rgba) = hint {
                Rectangle()
                    .fill(rgba.swiftUIColor)
                    .frame(height: 10)
                    .frame(maxWidth: .infinity)
            } else {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [ObsidianGoldPalette.champagne.opacity(0.65), ObsidianGoldPalette.burnished.opacity(0.18)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 1.5)
                    .frame(maxWidth: .infinity)
            }
            VStack(alignment: .leading, spacing: 3.5) {
                Text(titleLine)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(ObsidianGoldPalette.primaryText)
                    .lineLimit(bodyText.isEmpty ? 4 : 2)
                if !bodyText.isEmpty {
                    Text(bodyText)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(ObsidianGoldPalette.secondaryText)
                        .lineLimit(4)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 21.0 / 255.0, green: 20.0 / 255.0, blue: 26.0 / 255.0),
                    ObsidianGoldPalette.shell
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var linkSlipContent: some View {
        let raw = asset.readableText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? asset.defaultDisplayTitle
        let url = URL(string: raw)
        let domain = url?.host ?? raw
        let path = url?.path ?? ""

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                JadeIcon(name: .link, size: 15, style: .engraved, monochromeColor: ObsidianGoldPalette.champagne)
                    .frame(width: 24, height: 24)
                    .background(ObsidianGoldPalette.goldWashActive, in: Circle())
                classicObsidianTitleBadge(domain)
            }
            if !path.isEmpty && path != "/" {
                Text(path)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ObsidianGoldPalette.secondaryText)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 21.0 / 255.0, green: 20.0 / 255.0, blue: 26.0 / 255.0),
                    ObsidianGoldPalette.shell
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var filePlaqueContent: some View {
        let path: String = {
            if case .externalReference(_, let last) = asset.payloadLocation { return last }
            return asset.defaultDisplayTitle
        }()
        let fileIcon = JadeFileIconCache.shared.icon(forFilePath: path)
        return VStack(spacing: 7) {
            Image(nsImage: fileIcon)
                .resizable()
                .scaledToFit()
                .frame(width: 34, height: 34)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1.5)
            classicObsidianTitleBadge(asset.preferredDisplayTitle)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 21.0 / 255.0, green: 20.0 / 255.0, blue: 26.0 / 255.0),
                    ObsidianGoldPalette.shell
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func arrive() {
        let isNewArrival = host.arrivingCardIDs.remove(asset.id) != nil
        guard !host.reduceMotion, host.isRevealed, isNewArrival else {
            arrived = true
            return
        }
        let enterAnim = JadeMotion.resolve(
            JadeMotion.enter,
            reduceMotion: false,
            rhythm: host.appearancePreferences.motionRhythm
        )
        withAnimation(enterAnim) {
            arrived = true
        }
        host.pendulumPhysics.nudge(
            cardID: asset.id,
            angularVelocityDelta: 68.0,
            verticalVelocityDelta: 12.0,
            reduceMotion: false,
            window: host.panel
        )
    }
}
