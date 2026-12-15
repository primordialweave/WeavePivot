import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeaveMediaUI
import WeavePluginKit
import WeaveServices

// MARK: - V4.2 Obsidian & Burnished Champagne Gold Palette (`ADR-030`, Zero Green, Zero Nested Card Borders)

enum ObsidianGoldPalette {
    static let shell = Color(red: 9.0 / 255.0, green: 9.0 / 255.0, blue: 11.0 / 255.0)
    static let tile = Color(red: 19.0 / 255.0, green: 19.0 / 255.0, blue: 23.0 / 255.0)
    static let tileHover = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 30.0 / 255.0)
    static let stackUnderLip = Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0)
    static let drawerWell = Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 17.0 / 255.0)
    static let badgeObsidian = Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 34.0 / 255.0)

    static let warmWash = Color(red: 1.0, green: 246.0 / 255.0, blue: 228.0 / 255.0).opacity(0.068)
    static let warmWashHover = Color(red: 1.0, green: 246.0 / 255.0, blue: 228.0 / 255.0).opacity(0.118)
    static let goldWash = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0).opacity(0.18)
    static let goldWashActive = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0).opacity(0.28)

    static let champagne = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    static let burnished = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
    static let antiqueBronze = Color(red: 158.0 / 255.0, green: 123.0 / 255.0, blue: 59.0 / 255.0)
    static let cinnabar = Color(red: 224.0 / 255.0, green: 86.0 / 255.0, blue: 59.0 / 255.0)

    static let primaryText = Color(red: 247.0 / 255.0, green: 243.0 / 255.0, blue: 234.0 / 255.0)
    static let secondaryText = Color(red: 247.0 / 255.0, green: 243.0 / 255.0, blue: 234.0 / 255.0).opacity(0.56)
    static let mutedText = Color(red: 247.0 / 255.0, green: 243.0 / 255.0, blue: 234.0 / 255.0).opacity(0.34)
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

    var body: some View {
        let expression = host.currentWukongVisorExpression
        let isHoveredOrOpen = state != .dormant || host.isHoveringDormantIsland || isHoveringWukong
        let visorScale: CGFloat = {
            if state == .expanded || state == .compact { return 1.04 }
            return isHoveringWukong ? 1.05 : 1.0
        }()

        Button {
            if state == .dormant && !host.isWeftVisible {
                host.handleIslandTap()
            } else {
                host.handleWukongPoke()
            }
        } label: {
            WukongGoldenVisorView(
                motion: host.motion,
                expression: expression,
                unitScale: visorScale,
                reduceMotion: reduceMotion
            )
            .frame(
                width: IslandLayout.wukongCollarPillSize.width,
                height: IslandLayout.wukongCollarPillSize.height
            )
            .contentShape(Rectangle())
            .animation(WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion), value: isStandaloneExternal)
            .animation(WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion), value: isHoveredOrOpen)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focusEffectDisabled()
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

private struct BentoSlotFramePreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct BentoSlotCanvasFramePreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
    }
}

private struct BentoDeckCanvasFramePreferenceKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

/// Isolated leaf observing `motion.galleryDrag` so hovering a dragged gallery widget over the Bento deck
/// draws a warm champagne drop highlight without invalidating individual widgets.
private struct IslandBentoDeckGalleryDropHighlight: View {
    @Bindable var motion: IslandMotionTransientState

    var body: some View {
        if let drag = motion.galleryDrag, drag.isOverIslandDropZone, drag.hoveredTargetSlotID == nil {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(
                    ObsidianGoldPalette.champagne.opacity(0.72),
                    style: StrokeStyle(lineWidth: 1.4, dash: [6, 4])
                )
                .background(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .fill(ObsidianGoldPalette.champagne.opacity(0.05))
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

    var body: some View {
        if let drag = motion.galleryDrag,
           drag.isOverIslandDropZone,
           drag.hoveredTargetSlotID == slotID,
           let intent = drag.hoveredDropIntent {
            switch intent {
            case .stackMerge:
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(ObsidianGoldPalette.champagne, lineWidth: 1.6)
                    .background(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(ObsidianGoldPalette.champagne.opacity(0.08))
                    )
                    .allowsHitTesting(false)
            case .reorderBefore:
                HStack(spacing: 0) {
                    Capsule(style: .circular)
                        .fill(ObsidianGoldPalette.champagne)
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
                        .fill(ObsidianGoldPalette.champagne)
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

    @ViewBuilder
    private func bentoSlotFrameReporter(slotID: String) -> some View {
        if host.isBentoEditing {
            GeometryReader { geo in
                Color.clear
                    .preference(
                        key: BentoSlotFramePreferenceKey.self,
                        value: [slotID: geo.frame(in: .named("weave.island.bentoStage"))]
                    )
                    .preference(
                        key: BentoSlotCanvasFramePreferenceKey.self,
                        value: [slotID: geo.frame(in: .named(IslandCanvasCoordinateSpace.name))]
                    )
            }
        }
    }

    @ViewBuilder
    private var bentoDeckFrameReporter: some View {
        if host.isBentoEditing {
            GeometryReader { geo in
                Color.clear.preference(
                    key: BentoDeckCanvasFramePreferenceKey.self,
                    value: geo.frame(in: .named(IslandCanvasCoordinateSpace.name))
                )
            }
        }
    }

    var body: some View {
        let deck = host.bentoDeckSolution
        VStack(spacing: 10) {
            if deck.isEmpty {
                emptyBentoPlaceholder
            } else {
                IslandBlackGold2DBentoLayout(
                    placedSlots: deck.placedSlots,
                    columns: deck.gridSolution.columnBudget,
                    rows: max(1, deck.gridSolution.usedRows),
                    unitRowHeight: CGFloat(IslandBentoGridSolver.unitCellHeight),
                    colSpacing: CGFloat(IslandBentoGridSolver.columnSpacing),
                    rowSpacing: CGFloat(IslandBentoGridSolver.rowSpacing)
                ) {
                    ForEach(deck.placedSlots) { placed in
                        let cardHeight = CGFloat(placed.rowSpan) * CGFloat(IslandBentoGridSolver.unitCellHeight)
                            + CGFloat(max(0, placed.rowSpan - 1)) * CGFloat(IslandBentoGridSolver.rowSpacing)
                        let isDraggingThis = draggingSlotID == placed.id
                        let isStackTarget = stackMergeTargetSlotID == placed.id
                        let jiggleSeed = placed.id.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
                        let jiggleAmplitude: Double = placed.columnSpan >= 2 ? 0.55 : 0.85

                        IslandBlackGoldBentoSlotCard(
                            host: host,
                            motion: host.motion,
                            placed: placed,
                            cardHeight: cardHeight,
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
                .onPreferenceChange(BentoSlotFramePreferenceKey.self) { frames in
                    slotFrames = frames
                }
                .onPreferenceChange(BentoSlotCanvasFramePreferenceKey.self) { canvasFrames in
                    host.motion.bentoSlotCanvasFrames = canvasFrames
                }
            }
        }
        .background(bentoDeckFrameReporter)
        .onPreferenceChange(BentoDeckCanvasFramePreferenceKey.self) { deckRect in
            host.motion.bentoDeckCanvasRect = deckRect
        }
        .overlay {
            IslandBentoDeckGalleryDropHighlight(motion: host.motion)
        }
        .padding(.horizontal, 12)
        .onChange(of: host.isBentoEditing) { _, editing in
            if !editing {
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
    let unitRowHeight: CGFloat
    let colSpacing: CGFloat
    let rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 616
        let height = CGFloat(max(1, rows)) * unitRowHeight + CGFloat(max(0, rows - 1)) * rowSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let safeCols = max(1, columns)
        let unitWidth = max(1, (bounds.width - colSpacing * CGFloat(safeCols - 1)) / CGFloat(safeCols))
        for (index, subview) in subviews.enumerated() {
            guard index < placedSlots.count else { continue }
            let item = placedSlots[index]
            let x = bounds.minX + CGFloat(item.column) * (unitWidth + colSpacing)
            let y = bounds.minY + CGFloat(item.row) * (unitRowHeight + rowSpacing)
            let w = CGFloat(item.columnSpan) * unitWidth + CGFloat(max(0, item.columnSpan - 1)) * colSpacing
            let h = CGFloat(item.rowSpan) * unitRowHeight + CGFloat(max(0, item.rowSpan - 1)) * rowSpacing
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: w, height: h)
            )
        }
    }
}

// MARK: - Gold-Rimmed Bento Card + Smart Stack 3D Flip + Floating Edit Badges

private struct IslandBlackGoldBentoSlotCard: View {
    @Bindable var host: IslandStageHost
    let motion: IslandMotionTransientState
    let placed: IslandBentoPlacedSlot
    let cardHeight: CGFloat
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let isDraggingThis: Bool
    let isStackMergeTarget: Bool
    let onDragChanged: (DragGesture.Value) -> Void
    let onDragEnded: () -> Void

    @State private var isHovered = false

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
        return desc.supportedSizes.count > 1
    }

    var body: some View {
        let flipDirection = host.bentoStackFlipDirection[slot.id] ?? 1
        let flipRev = host.bentoStackFlipRevision[slot.id] ?? 0
        let cardRadius: CGFloat = 15
        let cardShape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)

        ZStack(alignment: .topLeading) {
            // Sculpted Smart Stack double-jade tablet under-lip below stacked slots
            if slot.isSmartStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.130, green: 0.118, blue: 0.100),
                                ObsidianGoldPalette.stackUnderLip
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(ObsidianGoldPalette.burnished.opacity(0.28), lineWidth: 0.7)
                    )
                    .padding(.horizontal, 7)
                    .offset(y: 4)
            }

            // Shared L4 inset and its configurable filigree across all widget footprints.
            // During edit mode, disable inner widget hit-testing so pressing anywhere on the card
            // immediately initiates direct drag-to-reorder / Smart Stack merge without button interception.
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
                    .padding(.leading, 12)
                    .padding(.trailing, slot.isSmartStack ? 19 : 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: cardHeight, maxHeight: cardHeight, alignment: .topLeading)
                    .allowsHitTesting(!host.isBentoEditing)

                // iPhone Smart Stack vertical champagne-gold index pills on trailing edge
                if slot.isSmartStack {
                    smartStackDots
                        .padding(.trailing, 5)
                        .allowsHitTesting(!host.isBentoEditing)
                }
            }
            .clipShape(cardShape)
            .jadeSurface(
                .inset,
                radius: cardRadius,
                selected: isStackMergeTarget,
                hovered: isHovered || isDraggingThis,
                allowsCompactFiligree: true
            )
            .overlay {
                if isStackMergeTarget {
                    cardShape.strokeBorder(ObsidianGoldPalette.champagne, lineWidth: 1.5)
                } else if host.isBentoEditing {
                    cardShape.strokeBorder(
                        ObsidianGoldPalette.burnished.opacity(isDraggingThis ? 0.85 : 0.34),
                        style: StrokeStyle(lineWidth: 0.95, dash: isDraggingThis ? [] : [4, 3])
                    )
                }
            }
            .overlay {
                IslandBentoSlotGalleryDropOverlay(
                    motion: motion,
                    slotID: slot.id,
                    cornerRadius: cardRadius
                )
            }
            .contentShape(cardShape)
            .jadeCursor(isDraggingThis ? .grabbing : .grab, isActive: host.isBentoEditing)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .named("weave.island.bentoStage"))
                    .onChanged(onDragChanged)
                    .onEnded { _ in onDragEnded() },
                including: host.isBentoEditing ? .all : .subviews
            )

            // Floating corner customization badges sit above the drag surface so `-` and resize taps never compete with drag.
            if host.isBentoEditing {
                floatingEditBadges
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

    private var smartStackDots: some View {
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
                        .fill(isCurrent ? ObsidianGoldPalette.champagne : ObsidianGoldPalette.warmWashHover)
                        .frame(width: 4, height: isCurrent ? 11 : 4)
                        .frame(width: 10, height: 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .accessibilityLabel("\(idx + 1) / \(slot.stackWidgetIDs.count)")
            }
        }
    }

    private var floatingEditBadges: some View {
        ZStack {
            HStack {
                Button {
                    host.removeBentoSlotOrActiveWidget(slotID: slot.id)
                } label: {
                    JadeIcon(name: .minus, size: 9, style: .engraved, monochromeColor: ObsidianGoldPalette.cinnabar)
                        .frame(width: 18, height: 18)
                        .background(ObsidianGoldPalette.badgeObsidian, in: Circle())
                        .overlay(Circle().strokeBorder(ObsidianGoldPalette.cinnabar.opacity(0.55), lineWidth: 0.8))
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
                            .foregroundStyle(ObsidianGoldPalette.champagne)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(ObsidianGoldPalette.badgeObsidian, in: Capsule(style: .circular))
                            .overlay(
                                Capsule(style: .circular)
                                    .strokeBorder(ObsidianGoldPalette.burnished.opacity(0.50), lineWidth: 0.8)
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
            case .mediaDeck, .noteDeck, .calendarDeck, .weatherDeck, .livePulseDeck, .flowDeck:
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
