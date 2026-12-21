import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeaveMediaUI
import WeavePluginKit
import WeaveServices

// MARK: - V4.2 Obsidian & Burnished Champagne Gold Palette (`ADR-030`, backed by `JadeObsidianPalette`)

enum ObsidianGoldPalette {
    static var shell: Color { JadeObsidianPalette.shell }
    static var tile: Color { JadeObsidianPalette.tile }
    static var tileHover: Color { JadeObsidianPalette.tileHover }
    static var stackUnderLip: Color { JadeObsidianPalette.stackUnderLip }
    static var drawerWell: Color { JadeObsidianPalette.drawerWell }
    static var badgeObsidian: Color { JadeObsidianPalette.badgeObsidian }

    static var warmWash: Color { JadeObsidianPalette.warmWash }
    static var warmWashHover: Color { JadeObsidianPalette.warmWashHover }
    static var goldWash: Color { JadeObsidianPalette.goldWash }
    static var goldWashActive: Color { JadeObsidianPalette.goldWashActive }

    static var champagne: Color { JadeObsidianPalette.champagneBright }
    static var burnished: Color { JadeObsidianPalette.burnishedGold }
    static var antiqueBronze: Color { JadeObsidianPalette.antiqueBronze }
    static var cinnabar: Color { JadeObsidianPalette.cinnabar }

    static var primaryText: Color { JadeObsidianPalette.primaryInk }
    static var secondaryText: Color { JadeObsidianPalette.secondaryInk }
    static var mutedText: Color { JadeObsidianPalette.tertiaryInk }
}

// MARK: - Top-Left Collar `金箍火眼` Visor Capsule

struct WukongCollarSlotSpacer: View {
    var body: some View {
        Color.clear
            .frame(
                width: IslandLayout.wukongCollarPillSize.width,
                height: IslandLayout.wukongCollarPillSize.height
            )
            .accessibilityHidden(true)
    }
}

struct WukongGoldenVisorCollarPill: View {
    @Bindable var host: IslandStageHost
    let state: IslandDisplayState
    var isStandaloneExternal: Bool = false
    let reduceMotion: Bool

    @State private var isHoveringWukong = false
    @FocusState private var isWukongFocused: Bool

    var body: some View {
        let expression = host.currentWukongVisorExpression
        let visorScale: CGFloat = isHoveringWukong ? 1.05 : 1.0

        Button {
            if state == .dormant && !host.isWeftVisible {
                host.handleIslandTap()
            } else {
                host.handleWukongPoke()
            }
        } label: {
            // Keep `WukongGoldenVisorView` at constant `unitScale: 1.0` so the `Canvas` backing texture
            // never reallocates/ghosts during 120 Hz open/collapse morphs; apply hover feedback via GPU scale.
            WukongGoldenVisorView(
                motion: host.motion,
                expression: expression,
                unitScale: 1.0,
                reduceMotion: reduceMotion
            )
            .frame(
                width: IslandLayout.wukongCollarPillSize.width,
                height: IslandLayout.wukongCollarPillSize.height
            )
            .scaleEffect(visorScale)
            .contentShape(Rectangle())
            .animation(WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion), value: isHoveringWukong)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focused($isWukongFocused)
        .jadeFocusRing(isWukongFocused, in: Capsule(), outset: 0)
        .onHover { hovering in
            isHoveringWukong = hovering
            if hovering && (state != .dormant || host.isWeftVisible) {
                host.handleWukongHoverGreeting()
            }
        }
        .jadeTooltip(host.text(expression.moodTitleKey))
        .accessibilityLabel(host.text(expression.moodTitleKey))
        .accessibilityIdentifier("island.collar.wukong")
    }
}

// MARK: - V4.2 Modular Draggable `4 × 2` Bento & Smart Stack Deck (`ADR-030`)

/// Isolated leaf observing `motion.galleryDrag` so hovering a dragged gallery widget over the Bento deck
/// draws an appearance-linked drop highlight without invalidating individual widgets.
private struct IslandBentoDeckGalleryDropHighlight: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var motion: IslandMotionTransientState

    var body: some View {
        let palette = JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency,
            islandSurfaceStyle: islandSurfaceStyle
        )
        if let drag = motion.galleryDrag, drag.isOverIslandDropZone, drag.hoveredTargetSlotID == nil {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    palette.accent.opacity(0.72),
                    style: StrokeStyle(lineWidth: 1.4, dash: [6, 4])
                )
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(palette.accent.opacity(0.05))
                )
                .allowsHitTesting(false)
        }
    }
}

/// Isolated per-slot drop highlight when a candidate widget from the below-Island gallery hovers over this Bento tile.
private struct IslandBentoSlotGalleryDropOverlay: View {
    @Bindable var motion: IslandMotionTransientState
    let slotID: String
    let cornerRadius: CGFloat
    let accentColor: Color

    var body: some View {
        if let drag = motion.galleryDrag,
           drag.isOverIslandDropZone,
           drag.hoveredTargetSlotID == slotID,
           let intent = drag.hoveredDropIntent {
            switch intent {
            case .stackMerge:
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(accentColor, lineWidth: 1.6)
                    .background(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(accentColor.opacity(0.08))
                    )
                    .allowsHitTesting(false)
            case .reorderBefore:
                HStack(spacing: 0) {
                    Capsule(style: .circular)
                        .fill(accentColor)
                        .frame(width: 3)
                        .padding(.vertical, 8)
                        .offset(x: -5)
                    Spacer(minLength: 0)
                }
                .allowsHitTesting(false)
            case .reorderAfter:
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Capsule(style: .circular)
                        .fill(accentColor)
                        .frame(width: 3)
                        .padding(.vertical, 8)
                        .offset(x: 5)
                }
                .allowsHitTesting(false)
            }
        }
    }
}

struct IslandBlackGoldBentoDeckView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    @State private var slotFrames: [String: CGRect] = [:]
    @State private var draggingSlotID: String?
    @State private var dragTranslation: CGSize = .zero
    @State private var dragVelocityTilt: Double = 0
    @State private var lastDragSample: (x: CGFloat, time: TimeInterval)?
    @State private var stackMergeTargetSlotID: String?
    @State private var lastReorderTargetKey: String?
    @State private var cascadeWave = JadeSimpleCascadeWave()

    @ViewBuilder
    private func bentoSlotFrameReporter(slotID: String) -> some View {
        if host.isBentoEditing {
            Color.clear
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named("weave.island.bentoStage"))
                } action: { rect in
                    slotFrames[slotID] = rect
                }
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(IslandCanvasCoordinateSpace.name))
                } action: { rect in
                    host.motion.bentoSlotCanvasFrames[slotID] = rect
                }
                .onDisappear {
                    slotFrames.removeValue(forKey: slotID)
                    host.motion.bentoSlotCanvasFrames.removeValue(forKey: slotID)
                }
        }
    }

    @ViewBuilder
    private var bentoDeckFrameReporter: some View {
        if host.isBentoEditing {
            Color.clear
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named(IslandCanvasCoordinateSpace.name))
                } action: { deckRect in
                    if deckRect != .zero {
                        host.motion.bentoDeckCanvasRect = deckRect
                    }
                }
        }
    }

    var body: some View {
        let deck = host.bentoDeckSolution
        let unitCell = CGFloat(deck.gridSolution.unitCellSize)
        let cellSpacing = CGFloat(deck.gridSolution.cellSpacing)
        VStack(spacing: 10) {
            if deck.isEmpty {
                emptyBentoPlaceholder
            } else {
                IslandBlackGold2DBentoLayout(
                    placedSlots: deck.placedSlots,
                    columns: deck.gridSolution.columnBudget,
                    rows: max(1, deck.gridSolution.usedRows),
                    unitCellSize: unitCell,
                    spacing: cellSpacing
                ) {
                    ForEach(Array(deck.placedSlots.enumerated()), id: \.element.id) { slotIndex, placed in
                        let isDraggingThis = draggingSlotID == placed.id
                        let isStackTarget = stackMergeTargetSlotID == placed.id
                        let jiggleSeed = placed.id.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
                        let jiggleAmplitude: Double = placed.columnSpan >= 2 ? 0.55 : 0.85

                        IslandBlackGoldBentoSlotCard(
                            host: host,
                            motion: host.motion,
                            placed: placed,
                            optics: optics,
                            reduceMotion: reduceMotion,
                            isDraggingThis: isDraggingThis,
                            isStackMergeTarget: isStackTarget,
                            onDragChanged: { value in
                                handleSlotDragChanged(for: placed, value: value)
                            },
                            onDragEnded: {
                                handleSlotDragEnded(for: placed)
                            }
                        )
                        .background(bentoSlotFrameReporter(slotID: placed.id))
                        .jadeEditJiggle(
                            isActive: host.isBentoEditing && !isDraggingThis,
                            seed: jiggleSeed,
                            amplitudeDegrees: jiggleAmplitude,
                            reduceMotion: reduceMotion
                        )
                        .scaleEffect(isDraggingThis && !reduceMotion ? 1.045 : (isStackTarget && !reduceMotion ? 1.022 : 1.0))
                        .rotationEffect(.degrees(isDraggingThis && !reduceMotion ? dragVelocityTilt : 0))
                        .offset(isDraggingThis ? dragTranslation : .zero)
                        .shadow(
                            color: Color.black.opacity(isDraggingThis ? 0.52 : 0),
                            radius: isDraggingThis ? 16 : 0,
                            x: 0,
                            y: isDraggingThis ? 10 : 0
                        )
                        .jadeCardCascade(
                            wave: cascadeWave,
                            index: slotIndex,
                            columns: max(1, deck.gridSolution.columnBudget),
                            maxItems: JadeCardChoreography.defaultIslandCascadeLimit,
                            axis: .vertical(distance: 7)
                        )
                        .zIndex(isDraggingThis ? 50 : (host.isBentoEditing ? 10 : 1))
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.38)
                                .onEnded { _ in
                                    if !host.isBentoEditing {
                                        host.setBentoEditing(true)
                                    }
                                }
                        )
                    }
                }
                .coordinateSpace(name: "weave.island.bentoStage")
            }
        }
        .background(bentoDeckFrameReporter)
        .overlay {
            if host.isBentoEditing {
                IslandBentoDeckGalleryDropHighlight(motion: host.motion)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, IslandExpandedContentMetrics.bentoTopGutter)
        .padding(.bottom, IslandExpandedContentMetrics.bentoBottomGutter)
        .onJadeWarmTabActiveChange { active in
            if active {
                if !host.isBentoEditing && !host.mistEnabled && host.liveMonitoringEnabled {
                    cascadeWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                }
            } else {
                cascadeWave.snapSettled()
            }
        }
        .onChange(of: host.isBentoEditing) { _, editing in
            if !editing {
                slotFrames = [:]
                host.motion.bentoSlotCanvasFrames = [:]
                host.motion.bentoDeckCanvasRect = .zero
                draggingSlotID = nil
                dragTranslation = .zero
                dragVelocityTilt = 0
                stackMergeTargetSlotID = nil
                lastDragSample = nil
                lastReorderTargetKey = nil
            }
        }
    }

    private var emptyBentoPlaceholder: some View {
        let isEditing = host.isBentoEditing
        return HStack(spacing: 10) {
            JadeIcon(name: .componentBlock, size: 19, style: .duoJade, material: .obsidianGold, active: true)
            Text(host.text("island.v4.drawer.emptyHint"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(ObsidianGoldPalette.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                if !isEditing {
                    host.setBentoEditing(true)
                } else {
                    host.resetBentoToDefaultBlackGold()
                }
            } label: {
                HStack(spacing: 5) {
                    JadeIcon(
                        name: isEditing ? .revertOriginal : .plus,
                        size: 10.5,
                        style: .engraved,
                        monochromeColor: ObsidianGoldPalette.shell
                    )
                    Text(host.text(isEditing ? "island.v4.drawer.reset" : "island.v4.drawer.mountCTA"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ObsidianGoldPalette.shell)
                }
                .padding(.horizontal, 11)
                .frame(height: 25)
                .background(
                    LinearGradient(
                        colors: [ObsidianGoldPalette.champagne, ObsidianGoldPalette.burnished],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Capsule(style: .circular)
                )
            }
            .buttonStyle(JadePressableStyle(scale: 0.94))
            .focusEffectDisabled()
        }
        .padding(.horizontal, 14)
        .frame(height: 62)
        .jadeSurface(.inset, radius: 15)
    }

    private func handleSlotDragChanged(for placed: IslandBentoPlacedSlot, value: DragGesture.Value) {
        guard host.isBentoEditing else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if draggingSlotID != placed.id {
            draggingSlotID = placed.id
            lastDragSample = (value.location.x, now)
            lastReorderTargetKey = nil
            host.performHaptic(.alignment)
        }
        dragTranslation = value.translation

        if let prev = lastDragSample {
            let dt = now - prev.time
            if dt >= 0.008 {
                let vx = (value.location.x - prev.x) / CGFloat(dt)
                let targetTilt = WukongBentoDragPhysics.velocityTiltDegrees(horizontalVelocityPtPerSec: vx)
                dragVelocityTilt = dragVelocityTilt * 0.58 + targetTilt * 0.42
                lastDragSample = (value.location.x, now)
            }
        } else {
            lastDragSample = (value.location.x, now)
        }

        evaluateDragHover(movingSlot: placed.slot, pointer: value.location)
    }

    private func handleSlotDragEnded(for placed: IslandBentoPlacedSlot) {
        guard host.isBentoEditing, draggingSlotID == placed.id else { return }
        let mergeTarget = stackMergeTargetSlotID
        withAnimation(IslandMotion.compartmentSwitch(
            reduceMotion: reduceMotion,
            rhythm: host.appearance.motionRhythm,
            style: host.islandPreferences.motionStyle
        )) {
            if let mergeTarget, mergeTarget != placed.id {
                host.mergeBentoSmartStack(sourceSlotID: placed.id, targetSlotID: mergeTarget)
            }
            draggingSlotID = nil
            dragTranslation = .zero
            dragVelocityTilt = 0
            stackMergeTargetSlotID = nil
            lastDragSample = nil
            lastReorderTargetKey = nil
        }
    }

    private func evaluateDragHover(movingSlot: IslandBentoSlotConfig, pointer: CGPoint) {
        guard let targetEntry = slotFrames.first(where: { slotID, rect in
            slotID != movingSlot.id && rect.contains(pointer)
        }) else {
            stackMergeTargetSlotID = nil
            return
        }

        let targetSlotID = targetEntry.key
        let rect = targetEntry.value
        let targetSlot = host.effectiveBentoSlots.first(where: { $0.id == targetSlotID })
        let canMerge = (targetSlot?.stackWidgetIDs.count ?? 3) + movingSlot.stackWidgetIDs.count <= IslandBentoSlotConfig.maxStackDepth
        let localPt = CGPoint(x: pointer.x - rect.minX, y: pointer.y - rect.minY)
        let intent = WukongBentoDragPhysics.classifyDropIntent(
            pointerInTile: localPt,
            tileSize: rect.size,
            canMergeStack: canMerge
        )

        switch intent {
        case .stackMerge:
            if stackMergeTargetSlotID != targetSlotID {
                stackMergeTargetSlotID = targetSlotID
                host.performHaptic(.alignment)
            }
        case .reorderBefore, .reorderAfter:
            stackMergeTargetSlotID = nil
            let insertAfter = intent == .reorderAfter
            let dedupKey = "\(targetSlotID):\(insertAfter)"
            guard lastReorderTargetKey != dedupKey else { return }
            lastReorderTargetKey = dedupKey
            withAnimation(IslandMotion.compartmentSwitch(
                reduceMotion: reduceMotion,
                rhythm: host.appearance.motionRhythm,
                style: host.islandPreferences.motionStyle
            )) {
                host.reorderBentoSlot(
                    movingSlotID: movingSlot.id,
                    targetSlotID: targetSlotID,
                    insertAfter: insertAfter
                )
            }
        }
    }
}

private struct IslandBlackGold2DBentoLayout: Layout {
    let placedSlots: [IslandBentoPlacedSlot]
    let columns: Int
    let rows: Int
    let unitCellSize: CGFloat
    let spacing: CGFloat

    private func resolvedCellSize(forWidth width: CGFloat) -> CGFloat {
        let safeCols = max(1, columns)
        let maxCellFromWidth = max(1, (width - spacing * CGFloat(safeCols - 1)) / CGFloat(safeCols))
        return min(unitCellSize, maxCellFromWidth)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let safeCols = max(1, columns)
        let safeRows = max(1, rows)
        let naturalWidth = CGFloat(safeCols) * unitCellSize + CGFloat(safeCols - 1) * spacing
        let width = proposal.width ?? naturalWidth
        let cell = resolvedCellSize(forWidth: width)
        let height = CGFloat(safeRows) * cell + CGFloat(safeRows - 1) * spacing
        return CGSize(width: width, height: height)
    }

    /// Explicitly opt out of recursive child alignment probing: Bento cards use uniform grid geometry,
    /// so SwiftUI's default `Layout.explicitAlignment` fallback would otherwise invoke `placeSubviews`
    /// (and re-measure every widget card) on every parent layout/overlay query.
    func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? { nil }

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? { nil }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let safeCols = max(1, columns)
        let cell = resolvedCellSize(forWidth: bounds.width)
        let totalGridWidth = CGFloat(safeCols) * cell + CGFloat(safeCols - 1) * spacing
        let startX = bounds.minX + max(0, (bounds.width - totalGridWidth) * 0.5)
        for (index, subview) in subviews.enumerated() {
            guard index < placedSlots.count else { continue }
            let item = placedSlots[index]
            let x = startX + CGFloat(item.column) * (cell + spacing)
            let y = bounds.minY + CGFloat(item.row) * (cell + spacing)
            let w = CGFloat(item.columnSpan) * cell + CGFloat(max(0, item.columnSpan - 1)) * spacing
            let h = CGFloat(item.rowSpan) * cell + CGFloat(max(0, item.rowSpan - 1)) * spacing
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: w, height: h)
            )
        }
    }
}

// MARK: - Concentric Smoked-Crystal Bento Vitrines (`墨玉天枢 · 20pt 同心圆角烟晶器皿`)

/// Deterministic concentric geometry & optical tokens for rounded Island Bento vitrines across all three
/// Island base personas (`obsidianGlass` / `pureObsidian` / `celadonLustre`).
/// Outer Island shell bottom radius (`32 pt`) − horizontal deck inset (`12 pt`) = `20 pt` exact concentricity.
public struct IslandVitrineSurfaceProfile: Equatable, Sendable {
    public static let concentricCardRadius: CGFloat = 20
    public static let outerShellRadius: CGFloat = 32
    public static let deckHorizontalInset: CGFloat = 12

    public let topFillAlpha: Double
    public let bottomFillAlpha: Double
    public let topRimAlpha: Double
    public let bottomRimAlpha: Double
    public let rimWidth: CGFloat

    public static func resolve(
        surfaceStyle: IslandSurfaceStyle,
        isHovered: Bool,
        isEditing: Bool,
        reduceTransparency: Bool
    ) -> IslandVitrineSurfaceProfile {
        if reduceTransparency {
            return IslandVitrineSurfaceProfile(
                topFillAlpha: 1.0,
                bottomFillAlpha: 1.0,
                topRimAlpha: isHovered ? 0.52 : 0.34,
                bottomRimAlpha: isHovered ? 0.34 : 0.20,
                rimWidth: 0.9
            )
        }
        switch surfaceStyle {
        case .obsidianGlass:
            let top = isEditing ? 0.62 : (isHovered ? 0.62 : 0.52)
            let bottom = isEditing ? 0.50 : (isHovered ? 0.48 : 0.38)
            return IslandVitrineSurfaceProfile(
                topFillAlpha: top,
                bottomFillAlpha: bottom,
                topRimAlpha: isHovered ? 0.24 : 0.145,
                bottomRimAlpha: isHovered ? 0.12 : 0.055,
                rimWidth: 0.75
            )
        case .pureObsidian:
            return IslandVitrineSurfaceProfile(
                topFillAlpha: isHovered ? 0.96 : 0.92,
                bottomFillAlpha: isHovered ? 0.94 : 0.88,
                topRimAlpha: isHovered ? 0.14 : 0.085,
                bottomRimAlpha: isHovered ? 0.07 : 0.035,
                rimWidth: 0.68
            )
        case .celadonLustre:
            let top = isEditing ? 0.64 : (isHovered ? 0.60 : 0.50)
            let bottom = isEditing ? 0.48 : (isHovered ? 0.44 : 0.36)
            return IslandVitrineSurfaceProfile(
                topFillAlpha: top,
                bottomFillAlpha: bottom,
                topRimAlpha: isHovered ? 0.34 : 0.22,
                bottomRimAlpha: isHovered ? 0.16 : 0.085,
                rimWidth: 0.82
            )
        }
    }
}

/// Shared 20pt concentric smoked-crystal rounded vitrine surface used by mounted Island Bento slots,
/// below-Island gallery preview cards, and floating drag ghosts for 1:1 visual parity.
struct IslandSmokedVitrineFill: View {
    let surfaceStyle: IslandSurfaceStyle
    let palette: JadeDeckPalette
    let cornerRadius: CGFloat
    let isHovered: Bool
    let isEditing: Bool
    let isSelected: Bool
    let reduceTransparency: Bool

    var body: some View {
        let profile = IslandVitrineSurfaceProfile.resolve(
            surfaceStyle: surfaceStyle,
            isHovered: isHovered,
            isEditing: isEditing,
            reduceTransparency: reduceTransparency
        )
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        ZStack {
            if reduceTransparency {
                shape.fill(isHovered ? ObsidianGoldPalette.tileHover : palette.tileFill)
            } else {
                switch surfaceStyle {
                case .obsidianGlass:
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.045, green: 0.052, blue: 0.062).opacity(profile.topFillAlpha),
                                Color(red: 0.062, green: 0.074, blue: 0.088).opacity(profile.bottomFillAlpha)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                case .pureObsidian:
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.074, green: 0.078, blue: 0.084).opacity(profile.topFillAlpha),
                                Color(red: 0.058, green: 0.061, blue: 0.067).opacity(profile.bottomFillAlpha)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                case .celadonLustre:
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.058, green: 0.132, blue: 0.118).opacity(profile.topFillAlpha),
                                Color(red: 0.042, green: 0.095, blue: 0.088).opacity(profile.bottomFillAlpha)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }

                // Whisper top-left specular bevel catch-light
                shape.fill(
                    LinearGradient(
                        colors: [
                            (surfaceStyle == .celadonLustre ? palette.accent : Color.white)
                                .opacity(isHovered ? 0.055 : 0.028),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
            }
        }
        .overlay {
            if !isEditing {
                let topStroke: Color = if isSelected {
                    palette.accent.opacity(0.46)
                } else if surfaceStyle == .celadonLustre {
                    palette.accent.opacity(profile.topRimAlpha)
                } else {
                    Color.white.opacity(profile.topRimAlpha)
                }
                let bottomStroke: Color = isSelected
                    ? palette.burnishedAccent.opacity(0.24)
                    : palette.accent.opacity(profile.bottomRimAlpha)

                shape.strokeBorder(
                    LinearGradient(
                        colors: [topStroke, Color.white.opacity(profile.bottomRimAlpha * 0.65), bottomStroke],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isSelected ? 0.95 : profile.rimWidth
                )
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Concentric Smoked-Crystal Bento Slot + Smart Stack 3D Flip + Floating Edit Badges

private struct IslandBlackGoldBentoSlotCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var host: IslandStageHost
    let motion: IslandMotionTransientState
    let placed: IslandBentoPlacedSlot
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let isDraggingThis: Bool
    let isStackMergeTarget: Bool
    let onDragChanged: (DragGesture.Value) -> Void
    let onDragEnded: () -> Void

    @State private var isHovered = false

    private var palette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency,
            islandSurfaceStyle: islandSurfaceStyle
        )
    }

    private var slot: IslandBentoSlotConfig { placed.slot }

    private var sizeLabel: String {
        switch slot.size {
        case .small1x1: "1×1"
        case .wide2x1: "2×1"
        case .tall1x2: "1×2"
        case .canvas2x2: "2×2"
        }
    }

    private var supportsResize: Bool {
        guard let desc = host.anyBentoDescriptor(forWidgetID: placed.activeWidgetID) else { return true }
        return desc.interactiveSupportedSizes.count > 1
    }

    var body: some View {
        let p = palette
        let flipDirection = host.bentoStackFlipDirection[slot.id] ?? 1
        let flipRev = host.bentoStackFlipRevision[slot.id] ?? 0
        let cardRadius: CGFloat = IslandVitrineSurfaceProfile.concentricCardRadius
        let cardShape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
        let isEditingSurface = host.isBentoEditing || isDraggingThis || isStackMergeTarget

        let isFullBleedHorologicalCard: Bool = {
            if IslandSystemWidgetID(rawValue: placed.activeWidgetID) != nil {
                return true
            }
            guard let snapshot = host.widgetSnapshot(
                widgetID: placed.activeWidgetID,
                size: slot.size,
                mode: .live,
                isCompartment: false
            ), snapshot.nodes.count == 1 else {
                return false
            }
            switch snapshot.nodes[0] {
            case .mediaDeck, .noteDeck, .calendarDeck, .weatherDeck, .livePulseDeck, .menuBarDeck, .flowDeck, .translateDeck:
                return true
            default:
                return false
            }
        }()

        ZStack(alignment: .topLeading) {
            // 20pt concentric smoked-crystal rounded vitrine linked to Island base persona.
            // Anchor geometry on `Color.clear` so `IslandBlackGold2DBentoLayout`'s exact proposed `(w, h)`
            // cell size is strictly respected and no widget's intrinsic min-width can ever widen a `1:1` tile.
            Color.clear
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .overlay {
                    ZStack(alignment: .trailing) {
                        activeWidgetBody
                            .id("\(slot.id)::\(placed.activeWidgetID)::\(flipRev)")
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .asymmetric(
                                        insertion: .opacity
                                            .combined(with: .scale(scale: 0.94))
                                            .combined(with: .offset(y: flipDirection > 0 ? 10 : -10)),
                                        removal: .opacity
                                            .combined(with: .scale(scale: 0.95))
                                            .combined(with: .offset(y: flipDirection > 0 ? -10 : 10))
                                    )
                            )
                            .padding(.leading, isFullBleedHorologicalCard ? 0 : 11)
                            .padding(.trailing, isFullBleedHorologicalCard ? (slot.isSmartStack ? 12 : 0) : (slot.isSmartStack ? 18 : 11))
                            .padding(.vertical, isFullBleedHorologicalCard ? 0 : 10)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                            .allowsHitTesting(!host.isBentoEditing)

                        // iPhone Smart Stack vertical appearance-linked index pills on trailing edge
                        if slot.isSmartStack {
                            smartStackDots(palette: p)
                                .padding(.trailing, 4)
                                .allowsHitTesting(!host.isBentoEditing)
                        }
                    }
                }
                .background {
                    IslandSmokedVitrineFill(
                        surfaceStyle: islandSurfaceStyle,
                        palette: p,
                        cornerRadius: cardRadius,
                        isHovered: isHovered || isDraggingThis,
                        isEditing: isEditingSurface,
                        isSelected: false,
                        reduceTransparency: reduceTransparency
                    )
                }
                .clipShape(cardShape)
            .overlay {
                if isStackMergeTarget {
                    cardShape.strokeBorder(p.accent, lineWidth: 1.5)
                } else if host.isBentoEditing {
                    cardShape.strokeBorder(
                        p.burnishedAccent.opacity(isDraggingThis ? 0.88 : 0.44),
                        style: StrokeStyle(lineWidth: 0.95, dash: isDraggingThis ? [] : [4, 3])
                    )
                }
            }
            .overlay {
                if host.isBentoEditing {
                    IslandBentoSlotGalleryDropOverlay(
                        motion: motion,
                        slotID: slot.id,
                        cornerRadius: cardRadius,
                        accentColor: p.accent
                    )
                }
            }
            .contentShape(cardShape)
            .jadeCursor(.grabbing, isActive: host.isBentoEditing && isDraggingThis)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("weave.island.bentoStage"))
                    .onChanged(onDragChanged)
                    .onEnded { _ in onDragEnded() },
                including: host.isBentoEditing ? .all : .subviews
            )

            // Floating corner customization badges sit above the drag surface so `-` and resize taps never compete with drag.
            if host.isBentoEditing {
                floatingEditBadges(palette: p)
            }
        }
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .animation(
            IslandMotion.compartmentSwitch(
                reduceMotion: reduceMotion,
                rhythm: host.appearance.motionRhythm,
                style: host.islandPreferences.motionStyle
            ),
            value: placed.activeWidgetID
        )
    }

    private func smartStackDots(palette: JadeDeckPalette) -> some View {
        VStack(spacing: 4) {
            ForEach(Array(slot.stackWidgetIDs.enumerated()), id: \.offset) { idx, _ in
                let isCurrent = idx == slot.activeStackIndex
                Button {
                    if isCurrent {
                        host.stepBentoSmartStack(slotID: slot.id, delta: 1)
                    } else {
                        host.selectBentoSmartStackIndex(slotID: slot.id, index: idx)
                    }
                } label: {
                    Capsule(style: .circular)
                        .fill(isCurrent ? palette.accent : palette.subtleCellStroke)
                        .frame(width: 4, height: isCurrent ? 11 : 4)
                        .frame(width: 10, height: 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel("\(idx + 1) / \(slot.stackWidgetIDs.count)")
            }
        }
    }

    private func floatingEditBadges(palette: JadeDeckPalette) -> some View {
        ZStack {
            HStack {
                Button {
                    host.removeBentoSlotOrActiveWidget(slotID: slot.id)
                } label: {
                    JadeIcon(name: .minus, size: 9, style: .engraved, monochromeColor: palette.cinnabar)
                        .frame(width: 18, height: 18)
                        .background(ObsidianGoldPalette.badgeObsidian, in: Circle())
                        .overlay(Circle().strokeBorder(palette.cinnabar.opacity(0.55), lineWidth: 0.8))
                }
                .buttonStyle(JadePressableStyle(scale: 0.92))
                .focusEffectDisabled()
                .accessibilityLabel(host.text("island.shelf.remove"))
                .offset(x: -4, y: -4)

                Spacer(minLength: 0)

                if supportsResize {
                    Button {
                        host.cycleBentoSlotSize(slotID: slot.id)
                    } label: {
                        Text(sizeLabel)
                            .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(ObsidianGoldPalette.badgeObsidian, in: Capsule(style: .circular))
                            .overlay(
                                Capsule(style: .circular)
                                    .strokeBorder(palette.burnishedAccent.opacity(0.50), lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.92))
                    .focusEffectDisabled()
                    .accessibilityLabel(sizeLabel)
                    .offset(x: 4, y: -4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .zIndex(30)
    }

    @ViewBuilder
    private var activeWidgetBody: some View {
        if let systemWidget = IslandSystemWidgetID(rawValue: placed.activeWidgetID) {
            switch systemWidget {
            case .clipboardVault, .captureCluster, .trayMini, .wukongStage:
                IslandWidgetContentBody(
                    host: host,
                    widgetID: placed.activeWidgetID,
                    size: slot.size,
                    mode: .live,
                    optics: optics,
                    reduceMotion: reduceMotion
                )
            }
        } else {
            IslandWidgetContentBody(
                host: host,
                widgetID: placed.activeWidgetID,
                size: slot.size,
                mode: .live,
                optics: optics,
                reduceMotion: reduceMotion
            )
        }
    }
}

/// Shared chromeless content renderer used by both mounted Bento tiles (`.live`)
/// and below-Island plugin widget gallery preview cards (`.preview`), ensuring 1:1
/// layout parity across all four `IslandWidgetSize` families.
struct IslandWidgetContentBody: View {
    @Bindable var host: IslandStageHost
    let widgetID: String
    let size: IslandWidgetSize
    let mode: IslandWidgetRenderMode
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    var body: some View {
        if let systemID = IslandSystemWidgetID(rawValue: widgetID) {
            switch systemID {
            case .clipboardVault:
                IslandSystemClipboardBentoTile(host: host, slotSize: size, isPreview: mode == .preview)
            case .captureCluster:
                IslandSystemCaptureClusterTile(host: host, slotSize: size)
            case .trayMini:
                IslandSystemTrayMiniTile(host: host, slotSize: size, isPreview: mode == .preview)
            case .wukongStage:
                IslandSystemWukongStageTile(host: host, slotSize: size, reduceMotionOverride: reduceMotion)
            }
        } else {
            IslandPluginBentoTileBody(
                host: host,
                widgetID: widgetID,
                size: size,
                mode: mode,
                optics: optics
            )
        }
    }
}

// MARK: - Chromeless Declarative Plugin Widget Body (`Media` / `QuickNote` / `Calendar` / `Flow` / External)

private struct IslandPluginBentoTileBody: View {
    @Bindable var host: IslandStageHost
    let widgetID: String
    let size: IslandWidgetSize
    let mode: IslandWidgetRenderMode
    let optics: IslandAccentOptics

    var body: some View {
        let descriptor = host.descriptor(forWidgetID: widgetID)
        let titleKey = descriptor?.displayNameKey ?? widgetID
        let pluginID = descriptor?.pluginID
        let snapshot = host.widgetSnapshot(
            widgetID: widgetID,
            size: size,
            mode: mode,
            isCompartment: false
        )

        let isFullHeightDeck: Bool = {
            guard let nodes = snapshot?.nodes, nodes.count == 1 else {
                return false
            }
            switch nodes[0] {
            case .mediaDeck, .noteDeck, .calendarDeck, .weatherDeck, .livePulseDeck, .flowDeck, .translateDeck:
                return true
            default:
                return false
            }
        }()

        VStack(alignment: .leading, spacing: 0) {
            if let snapshot, let pluginID {
                IslandObsidianDeclarativeView(
                    pluginID: pluginID,
                    surfaceID: widgetID,
                    snapshot: snapshot,
                    optics: optics,
                    compact: true,
                    resolveText: { host.text($0, pluginID: pluginID) }
                ) { event in
                    guard mode == .live else { return }
                    host.dispatchIslandWidgetAction(
                        event,
                        widgetID: widgetID,
                        size: size,
                        isCompartment: false
                    )
                }
            } else {
                Spacer(minLength: 0)
            }
            if !isFullHeightDeck {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityLabel(host.text(titleKey, pluginID: pluginID))
        .onAppear {
            if snapshot == nil {
                if mode == .live {
                    host.refreshActiveIslandWidgetSnapshots()
                } else if let descriptor {
                    host.refreshSingleGalleryPreviewSnapshot(descriptor: descriptor, size: size)
                }
            }
        }
    }
}
