import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

private struct WeftCardHitRectsKey: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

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

    private var activePinnedCount: Int {
        host.isSearchActive ? 0 : host.pinnedCount
    }

    var body: some View {
        let _ = host.localizationGeneration
        let sizePreset = host.weftSize
        let isFlat = host.layoutStyle == .flat
        let cardW = WeaveWeftLayout.cardWidth(size: sizePreset)
        let cardAreaH = WeaveWeftLayout.photoMaxHeight(size: sizePreset) + 90

        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let knotX = host.isSearchActive
                ? nil
                : WeaveWeftLayout.knotX(
                    pinnedCount: host.pinnedCount,
                    totalCount: host.displayedItems.count,
                    width: width,
                    size: sizePreset,
                    scrollOffset: host.scrollOffset
                )
            let scrollBounds = host.isSearchActive
                ? 0...width
                : WeaveWeftLayout.looseScrollBounds(
                    pinnedCount: host.pinnedCount,
                    totalCount: host.displayedItems.count,
                    width: width,
                    size: sizePreset,
                    scrollOffset: host.scrollOffset
                )

            ZStack(alignment: .topLeading) {
                GoldenWeftCordView(
                    width: width,
                    host: host,
                    reduceMotion: host.reduceMotion,
                    flat: isFlat,
                    usesRuyiStaffCord: host.companionMode.usesRuyiStaffProps
                )

                if host.displayedItems.isEmpty {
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
                        .position(x: width / 2, y: WeaveWeftLayout.ropeY(x: width / 2, width: width, flat: isFlat) + 38)
                        .transition(.opacity)
                }

                if let knotX {
                    WeaveKnotView()
                        .position(x: knotX, y: WeaveWeftLayout.ropeY(x: knotX, width: width, flat: isFlat) + 0.5)
                        .transition(.opacity)
                }

                let cullMargin = cardW + 140
                ForEach(Array(host.displayedItems.enumerated()), id: \.element.id) { index, asset in
                    let x = WeaveWeftLayout.itemX(
                        index: index,
                        count: host.displayedItems.count,
                        width: width,
                        size: sizePreset,
                        scrollOffset: host.scrollOffset,
                        pinnedCount: activePinnedCount
                    )
                    if x >= -cullMargin && x <= width + cullMargin {
                        let ropeY = WeaveWeftLayout.ropeY(x: x, width: width, flat: isFlat)
                        let cardLeft = x - cardW / 2
                        let cardRight = x + cardW / 2
                        let bounds = index >= activePinnedCount ? scrollBounds : nil
                        let outOfBounds = bounds.map {
                            !WeaveWeftLayout.isCardFullyVisible(centerX: x, in: $0, size: sizePreset)
                        } == true
                        let edgeFade = min(1.0, max(0.0, min(x, width - x) / 86.0))
                        let boundFade: CGFloat = {
                            guard let bounds else { return 1.0 }
                            if cardLeft < bounds.lowerBound {
                                return max(0.0, 1.0 - (bounds.lowerBound - cardLeft) / (cardW * 0.65))
                            }
                            if cardRight > bounds.upperBound {
                                return 0.32
                            }
                            return 1.0
                        }()
                        let shortcutRank = host.displayedItems.count - index
                        let effectiveOpacity = Double(edgeFade * boundFade)
                        let isInteractive = !outOfBounds && effectiveOpacity > 0.08
                        let plumbRadians = WukongWeftPendulumBank.catenaryPlumbAngleRadians(
                            x: x,
                            width: width,
                            sag: WeaveWeftLayout.sag(width: width),
                            flat: isFlat
                        )

                        WeftHangingCardView(
                            asset: asset,
                            host: host,
                            sizePreset: sizePreset,
                            plumbAngleDegrees: Double(plumbRadians * 180.0 / .pi),
                            shortcutNumber: (1...9).contains(shortcutRank) && (!host.isSearchActive || isInteractive)
                                ? shortcutRank : nil,
                            isInteractive: isInteractive,
                            interactiveClipXRange: bounds
                        )
                        .frame(width: cardW, height: cardAreaH - ropeY, alignment: .top)
                        .opacity(effectiveOpacity)
                        .allowsHitTesting(isInteractive)
                        .accessibilityHidden(host.isSearchActive && !isInteractive)
                        .zIndex(index < activePinnedCount ? 2 : 1)
                        .transition(host.reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -36)))
                        .position(
                            x: x,
                            y: ropeY - WeaveWeftLayout.pinAbove + (cardAreaH - ropeY) / 2
                        )
                        .onAppear {
                            if ThumbnailService.supportsThumbnail(for: asset) {
                                host.requestThumbnail?(asset)
                            }
                        }
                    }
                }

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
            .modifier(WeftRevealOffsetModifier(host: host, hiddenOffsetY: -(geo.size.height + 16)))
        }
        .coordinateSpace(name: "weft-window")
        .onPreferenceChange(WeftCardHitRectsKey.self) { rects in
            host.updateCardHitRects(rects)
        }
        .onPreferenceChange(WeftSearchHitRectKey.self) { rect in
            host.updateSearchHitRect(rect)
        }
        .onChange(of: host.searchFocusToken) { _, _ in
            if host.isSearchActive {
                searchFieldFocused = true
            }
        }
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
            HStack(spacing: 8) {
                JadeIcon(name: .search, size: 15.5, style: .engraved, monochromeColor: ObsidianGoldPalette.champagne)

                TextField(host.text("weft.search.placeholder"), text: $host.searchQuery)
                    .textFieldStyle(.plain)
                    .focusEffectDisabled()
                    .font(JadeTypography.body)
                    .foregroundStyle(ObsidianGoldPalette.primaryText)
                    .focused($searchFieldFocused)
                    .onSubmit {
                        let shift = NSEvent.modifierFlags.contains(.shift)
                        host.submitSearchMatch(plainTextOnly: shift)
                    }

                Text("\(host.displayedItems.count)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ObsidianGoldPalette.champagne)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(ObsidianGoldPalette.goldWashActive, in: Capsule(style: .circular))

                if !host.searchQuery.isEmpty {
                    Button {
                        host.searchQuery = ""
                    } label: {
                        JadeIcon(name: .xmark, size: 12.5, style: .engraved, monochromeColor: ObsidianGoldPalette.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("component.search.clear"), icon: .xmark)
                }

                JadeKeycapBadge("⏎")
            }
            .padding(.horizontal, 14)
            .frame(width: min(showBoardSwitcher ? 360 : 440, width - (showBoardSwitcher ? 190 : 80)), height: 38)
            .background(
                Capsule(style: .continuous)
                    .fill(ObsidianGoldPalette.tile)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(ObsidianGoldPalette.burnished.opacity(0.45), lineWidth: 1.0)
                    )
            )
            .shadow(color: .black.opacity(0.46), radius: 12, y: 5)

            if showBoardSwitcher {
                Button {
                    host.cycleSelectedBoard(forward: true)
                } label: {
                    HStack(spacing: 5) {
                        JadeIcon(
                            name: JadeIconName.resolve(activeBoard?.iconName ?? "bookmark", fallback: .bookmark),
                            size: 13.5,
                            style: .engraved,
                            monochromeColor: activeBoard != nil ? ObsidianGoldPalette.shell : ObsidianGoldPalette.champagne
                        )
                        Text(activeBoard?.name ?? host.text("clipboard.filter.all"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(activeBoard != nil ? ObsidianGoldPalette.shell : ObsidianGoldPalette.primaryText)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(
                        activeBoard != nil
                            ? AnyShapeStyle(LinearGradient(colors: [ObsidianGoldPalette.champagne, ObsidianGoldPalette.burnished], startPoint: .top, endPoint: .bottom))
                            : AnyShapeStyle(ObsidianGoldPalette.tile),
                        in: Capsule(style: .continuous)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(ObsidianGoldPalette.burnished.opacity(0.45), lineWidth: 0.9)
                    )
                }
                .buttonStyle(JadePressableStyle(scale: 0.95))
                .focusEffectDisabled()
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
            TextEditor(text: $host.editingDraftText)
                .focusEffectDisabled()
                .font(JadeTypography.code)
                .foregroundStyle(ObsidianGoldPalette.primaryText)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(height: 92)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(ObsidianGoldPalette.shell)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(ObsidianGoldPalette.warmWashHover, lineWidth: 0.8)
                        )
                )

            HStack(spacing: 8) {
                Spacer()
                Button {
                    host.cancelInlineEdit()
                } label: {
                    Text(host.text("component.action.cancel"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(ObsidianGoldPalette.secondaryText)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(ObsidianGoldPalette.warmWash, in: Capsule(style: .continuous))
                }
                .buttonStyle(JadePressableStyle(scale: 0.95))
                .focusEffectDisabled()

                Button {
                    host.commitInlineEdit()
                } label: {
                    Text(host.text("component.action.confirm"))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(ObsidianGoldPalette.shell)
                        .padding(.horizontal, 13)
                        .frame(height: 28)
                        .background(
                            LinearGradient(
                                colors: [ObsidianGoldPalette.champagne, ObsidianGoldPalette.burnished],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: Capsule(style: .continuous)
                        )
                }
                .buttonStyle(JadePressableStyle(scale: 0.95))
                .focusEffectDisabled()
            }
        }
        .padding(12)
        .frame(width: min(380, width - 60))
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(ObsidianGoldPalette.tile)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(ObsidianGoldPalette.burnished.opacity(0.45), lineWidth: 1.0)
                )
        )
        .shadow(color: .black.opacity(0.50), radius: 14, y: 6)
        .position(x: width / 2, y: yOffset)
    }
}

/// Leaf modifier isolating `host.isRevealed` so reveal/dismiss slides the entire Weft surface
/// purely on the GPU without re-evaluating all hanging cards inside `WeaveWeftView.body`.
private struct WeftRevealOffsetModifier: ViewModifier {
    let host: WeaveWeftHost
    let hiddenOffsetY: CGFloat

    func body(content: Content) -> some View {
        content
            .offset(y: host.isRevealed ? 0 : hiddenOffsetY)
    }
}

/// Parabolic warm-gold silk / Ruyi Jingu Bang weft cord (`金纬 · 如意金箍横梁`) stretching across the screen (`CLP-13`, `ADR-029`).
private struct GoldenWeftCordView: View {
    let width: CGFloat
    let host: WeaveWeftHost
    let reduceMotion: Bool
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
        let revealed = host.isRevealed
        let cordHeight = WeaveWeftLayout.ropeTop + (flat ? 0 : WeaveWeftLayout.sag(width: width)) + 24
        let warmGold = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
        let brightSilk = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
        let antiqueBronze = Color(red: 146.0 / 255.0, green: 108.0 / 255.0, blue: 46.0 / 255.0)
        let ruyiDarkIron = Color(red: 28.0 / 255.0, green: 25.0 / 255.0, blue: 31.0 / 255.0)
        let ruyiObsidianBronze = Color(red: 46.0 / 255.0, green: 37.0 / 255.0, blue: 26.0 / 255.0)

        // Single synchronous vector Canvas tightly bounded to the Ruyi Jingu Bang cord & dual golden end-hoops.
        Canvas { ctx, size in
            let hoopInset = max(28, min(56, width * 0.042))
            let leftHoopX = hoopInset
            let rightHoopX = max(leftHoopX + 40, width - hoopInset)
            let path = cordSegmentPath(from: max(6, leftHoopX - 20), to: min(width - 6, rightHoopX + 20))
            let start = CGPoint(x: max(0, leftHoopX - 20), y: 0)
            let end = CGPoint(x: min(size.width, rightHoopX + 20), y: 0)

            let outerShadow = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: Color.black.opacity(0.28), location: 0.05),
                    .init(color: Color.black.opacity(0.28), location: 0.95),
                    .init(color: .clear, location: 1)
                ]),
                startPoint: start,
                endPoint: end
            )
            let mainCord = GraphicsContext.Shading.linearGradient(
                Gradient(stops: usesRuyiStaffCord ? [
                    .init(color: warmGold, location: 0.0),
                    .init(color: warmGold, location: 0.05),
                    .init(color: ruyiDarkIron, location: 0.12),
                    .init(color: ruyiObsidianBronze, location: 0.34),
                    .init(color: warmGold.opacity(0.92), location: 0.50),
                    .init(color: ruyiObsidianBronze, location: 0.66),
                    .init(color: ruyiDarkIron, location: 0.88),
                    .init(color: warmGold, location: 0.95),
                    .init(color: warmGold, location: 1.0)
                ] : [
                    .init(color: warmGold, location: 0.0),
                    .init(color: ruyiObsidianBronze, location: 0.16),
                    .init(color: warmGold.opacity(0.94), location: 0.50),
                    .init(color: ruyiObsidianBronze, location: 0.84),
                    .init(color: warmGold, location: 1.0)
                ]),
                startPoint: start,
                endPoint: end
            )
            let dorsalGoldSheen = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [
                    .init(color: brightSilk.opacity(0.85), location: 0.0),
                    .init(color: warmGold.opacity(0.68), location: 0.25),
                    .init(color: brightSilk.opacity(0.92), location: 0.50),
                    .init(color: warmGold.opacity(0.68), location: 0.75),
                    .init(color: brightSilk.opacity(0.85), location: 1.0)
                ]),
                startPoint: start,
                endPoint: end
            )

            ctx.stroke(path.offsetBy(dx: 0, dy: 1.8), with: outerShadow, style: StrokeStyle(lineWidth: 5.2, lineCap: .round))
            ctx.stroke(path, with: mainCord, style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
            ctx.stroke(path.offsetBy(dx: 0, dy: -0.75), with: dorsalGoldSheen, style: StrokeStyle(lineWidth: 0.95, lineCap: .round))

            if width > 200 {
                drawRuyiGoldenEndHoop(
                    in: &ctx,
                    center: CGPoint(x: leftHoopX, y: WeaveWeftLayout.ropeY(x: leftHoopX, width: width, flat: flat)),
                    tangentRadians: cordTangentRadians(at: leftHoopX),
                    isLeftEnd: true,
                    brightSilk: brightSilk,
                    warmGold: warmGold,
                    antiqueBronze: antiqueBronze,
                    darkIron: ruyiDarkIron
                )
                drawRuyiGoldenEndHoop(
                    in: &ctx,
                    center: CGPoint(x: rightHoopX, y: WeaveWeftLayout.ropeY(x: rightHoopX, width: width, flat: flat)),
                    tangentRadians: cordTangentRadians(at: rightHoopX),
                    isLeftEnd: false,
                    brightSilk: brightSilk,
                    warmGold: warmGold,
                    antiqueBronze: antiqueBronze,
                    darkIron: ruyiDarkIron
                )
            }
        }
        .frame(width: width, height: cordHeight)
        .scaleEffect(x: revealed ? 1.0 : 0.14, y: 1.0, anchor: .top)
        .allowsHitTesting(false)
    }

    /// Sculpted Ruyi Jingu Bang Golden End-Hoop (`如意金箍棒双端金箍云纹箍头`):
    /// Outer flared golden drum pommel -> raised double relief collar -> engraved Ruyi cloud-scroll band -> inner clamping gold ring.
    private func drawRuyiGoldenEndHoop(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        tangentRadians: CGFloat,
        isLeftEnd: Bool,
        brightSilk: Color,
        warmGold: Color,
        antiqueBronze: Color,
        darkIron: Color
    ) {
        ctx.drawLayer { layer in
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: .radians(Double(tangentRadians)))
            if !isLeftEnd {
                layer.scaleBy(x: -1.0, y: 1.0)
            }
            // Local coordinates after mirror: `-X` points outward toward the screen edge, `+X` points inward along the staff shaft.
            let goldCylinder = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [
                    .init(color: brightSilk, location: 0.0),
                    .init(color: warmGold, location: 0.42),
                    .init(color: antiqueBronze, location: 0.86),
                    .init(color: warmGold.opacity(0.85), location: 1.0)
                ]),
                startPoint: CGPoint(x: 0, y: -5.4),
                endPoint: CGPoint(x: 0, y: 5.4)
            )
            let bronzeBarrel = GraphicsContext.Shading.linearGradient(
                Gradient(stops: [
                    .init(color: warmGold.opacity(0.95), location: 0.0),
                    .init(color: Color(red: 58.0 / 255.0, green: 44.0 / 255.0, blue: 24.0 / 255.0), location: 0.30),
                    .init(color: darkIron, location: 0.72),
                    .init(color: antiqueBronze, location: 1.0)
                ]),
                startPoint: CGPoint(x: 0, y: -4.4),
                endPoint: CGPoint(x: 0, y: 4.4)
            )

            // Soft drop shadow beneath the entire golden hoop head
            let shadowHull = Path(roundedRect: CGRect(x: -22.5, y: -4.2, width: 43.0, height: 10.6), cornerRadius: 4.5)
            layer.fill(shadowHull, with: .color(.black.opacity(0.36)))

            // 1. Outermost flared Ruyi golden drum pommel (`外端如意金顶鼓首`)
            let pommelTip = Path(roundedRect: CGRect(x: -22.5, y: -4.1, width: 4.6, height: 8.2), cornerRadius: 2.3)
            let outerFlange = Path(roundedRect: CGRect(x: -18.6, y: -5.2, width: 4.2, height: 10.4), cornerRadius: 2.0)
            layer.fill(pommelTip, with: goldCylinder)
            layer.fill(outerFlange, with: goldCylinder)

            // 2. Central engraved bronze-gold Ruyi cloud-scroll sleeve (`鎏金如意云纹箍身`)
            let sleeveRect = CGRect(x: -14.8, y: -4.3, width: 24.6, height: 8.6)
            let sleevePath = Path(roundedRect: sleeveRect, cornerRadius: 2.0)
            layer.fill(sleevePath, with: bronzeBarrel)
            layer.stroke(sleevePath, with: .color(warmGold.opacity(0.78)), lineWidth: 0.75)

            // Engraved Ruyi double cloud-scroll motif (`如意双卷金纹`) inside the hoop sleeve
            var cloudScroll = Path()
            cloudScroll.move(to: CGPoint(x: -11.2, y: 1.4))
            cloudScroll.addCurve(
                to: CGPoint(x: -2.6, y: -1.3),
                control1: CGPoint(x: -9.0, y: -3.1),
                control2: CGPoint(x: -5.2, y: 2.8)
            )
            cloudScroll.addCurve(
                to: CGPoint(x: 6.2, y: 1.2),
                control1: CGPoint(x: 0.2, y: -3.0),
                control2: CGPoint(x: 3.6, y: 2.9)
            )
            layer.stroke(
                cloudScroll,
                with: .color(brightSilk.opacity(0.88)),
                style: StrokeStyle(lineWidth: 1.05, lineCap: .round)
            )

            // 3. Raised mid & inner stepped golden箍 rings clamping the dark-iron shaft (`束棒双金箍环`)
            let midCollar = Path(roundedRect: CGRect(x: -3.6, y: -4.9, width: 3.0, height: 9.8), cornerRadius: 1.4)
            let innerFlange = Path(roundedRect: CGRect(x: 9.4, y: -5.0, width: 3.8, height: 10.0), cornerRadius: 1.8)
            let innerTaper = Path(roundedRect: CGRect(x: 13.0, y: -3.6, width: 4.4, height: 7.2), cornerRadius: 1.7)
            for ring in [midCollar, innerFlange, innerTaper] {
                layer.fill(ring, with: goldCylinder)
                layer.stroke(ring, with: .color(Color.white.opacity(0.26)), lineWidth: 0.45)
            }
        }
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

/// Single hanging artifact card (screenshot glass frame / Xuan-paper note slip / link tag / file plaque)
/// complete with damped pendulum swing, breeze, press-and-hold, multi-select, drag-out, and context menu (`CLP-13`..`CLP-17`).
private struct WeftHangingCardView: View {
    let asset: WeaveAsset
    @Bindable var host: WeaveWeftHost
    let sizePreset: WeaveWeftSize
    var plumbAngleDegrees: Double = 0
    let shortcutNumber: Int?
    let isInteractive: Bool
    let interactiveClipXRange: ClosedRange<CGFloat>?

    @State private var arrived = false
    @State private var pressing = false

    private var hovering: Bool { host.isRevealed && host.hoveredAssetID == asset.id }
    private var isSelected: Bool { host.selectedIDs.contains(asset.id) }
    private var isCopied: Bool { host.copiedIDs.contains(asset.id) }
    private var isHeld: Bool { host.heldAssetIDs.contains(asset.id) }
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

    var body: some View {
        let _ = host.thumbnailRevision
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

        VStack(spacing: -12) {
            JadeClaspView(pinned: asset.isPinned)
                .zIndex(2)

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
                        isHovering: hovering,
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
                                    colors: hovering
                                        ? [ObsidianGoldPalette.tileHover, ObsidianGoldPalette.tile]
                                        : [ObsidianGoldPalette.tile, Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)],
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
                                            colors: [
                                                champagne.opacity(hovering ? 0.52 : 0.28),
                                                warmGold.opacity(hovering ? 0.30 : 0.14)
                                            ],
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
                .saturation(isHeld ? 0.1 : 1.0)
                .opacity(isHeld ? 0.34 : 1.0)
                // Measure card hit rects BEFORE `.scaleEffect(...)` so hover scaling never shifts
                // the unscaled hit-test baseline on hover enter/exit (exit overhang is handled
                // deterministically by `expandedHoverExitRect` in `WeaveWeftHost`).
                .background(
                    GeometryReader { g in
                        let rawFrame = g.frame(in: .named("weft-window"))
                        let publishedRects: [UUID: CGRect] = {
                            guard isInteractive, rawFrame.width > 1, rawFrame.height > 1 else {
                                return [:]
                            }
                            if let clipX = interactiveClipXRange {
                                let clampedMinX = max(rawFrame.minX, clipX.lowerBound)
                                let clampedMaxX = min(rawFrame.maxX, clipX.upperBound)
                                guard clampedMaxX - clampedMinX > 2 else { return [:] }
                                let clipped = CGRect(
                                    x: clampedMinX,
                                    y: rawFrame.minY,
                                    width: clampedMaxX - clampedMinX,
                                    height: rawFrame.height
                                )
                                return [asset.id: clipped]
                            }
                            return [asset.id: rawFrame]
                        }()
                        Color.clear.preference(
                            key: WeftCardHitRectsKey.self,
                            value: publishedRects
                        )
                    }
                )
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
                    if hovering && !isHeld && isInteractive {
                        Button {
                            host.takeDown(asset)
                        } label: {
                            JadeIcon(
                                name: asset.isPinned ? .pinFilled : .xmark,
                                size: 11,
                                style: .engraved,
                                monochromeColor: asset.isPinned ? champagne : ObsidianGoldPalette.primaryText
                            )
                            .frame(width: 21, height: 21)
                            .background(ObsidianGoldPalette.badgeObsidian.opacity(0.95), in: Circle())
                            .overlay(Circle().strokeBorder(warmGold.opacity(0.55), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .jadeTooltip(
                            host.text(asset.isPinned ? "component.asset.unpin" : "weft.action.takedown"),
                            icon: asset.isPinned ? .pinFilled : .xmark
                        )
                        .padding(6)
                        .transition(host.reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.65)))
                    }
                }
                .overlay(alignment: .topTrailing) {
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
                        .padding(6)
                    } else if let ordinal = host.queueOrdinalByID[asset.id] {
                        Text(ClipboardPasteQueue.circledBadge(for: ordinal))
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(ObsidianGoldPalette.shell)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(champagne.opacity(0.95), in: Capsule())
                            .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
                            .padding(6)
                    } else if let shortcutNumber, host.isSearchActive {
                        JadeKeycapBadge("⌘\(shortcutNumber)")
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
                host.setCardHovering(asset, hovering: inside)
            }
            .jadeContextMenu { host.contextMenuEntries(for: asset) }
        }
        .modifier(
            WeftPendulumSwayModifier(
                channel: host.pendulumPhysics.channel(for: asset.id),
                plumbAngleDegrees: plumbAngleDegrees,
                reduceMotion: host.reduceMotion
            )
        )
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
        // When cards mount while the Weft container itself is hidden (`!host.isRevealed`) or
        // sliding down as a whole, let the container reveal carry them smoothly in ONE motion
        // instead of stacking a second `-40 pt` drop + pendulum bounce on top of the reveal.
        guard !host.reduceMotion, host.isRevealed else {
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
