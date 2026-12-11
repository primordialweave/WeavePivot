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
        let showsCharacter = host.islandPreferences.companionMode.showsWukongCharacter || isHoveredOrOpen
        let visorScale: CGFloat = {
            if state == .expanded || state == .compact { return 1.04 }
            return isHoveringWukong ? 1.05 : 1.0
        }()

        Button {
            if state == .dormant {
                host.handleIslandTap()
            } else {
                host.handleWukongPoke()
            }
        } label: {
            ZStack {
                if showsCharacter {
                    WukongGoldenVisorView(
                        motion: host.motion,
                        expression: expression,
                        unitScale: visorScale,
                        reduceMotion: reduceMotion
                    )
                } else {
                    JadeIcon(
                        name: .brand,
                        size: 20,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: isHoveredOrOpen
                    )
                }
            }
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
        }
        .jadeTooltip(host.text(expression.moodTitleKey))
        .accessibilityLabel(host.text(expression.moodTitleKey))
    }
}

// MARK: - V4.2 Modular Draggable `4 × 2` Bento & Smart Stack Deck (`ADR-030`)

private struct BentoSlotFramePreferenceKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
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

                        IslandBlackGoldBentoSlotCard(
                            host: host,
                            placed: placed,
                            cardHeight: cardHeight,
                            optics: optics,
                            reduceMotion: reduceMotion,
                            isDraggingThis: isDraggingThis,
                            isStackMergeTarget: isStackTarget
                        )
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: BentoSlotFramePreferenceKey.self,
                                    value: [placed.id: geo.frame(in: .named("weave.island.bentoStage"))]
                                )
                            }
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
                        .gesture(slotDragGesture(for: placed), including: host.isBentoEditing ? .all : .subviews)
                    }
                }
                .coordinateSpace(name: "weave.island.bentoStage")
                .onPreferenceChange(BentoSlotFramePreferenceKey.self) { frames in
                    slotFrames = frames
                }
            }

            if host.isBentoEditing {
                IslandBlackGoldWidgetDrawer(host: host, reduceMotion: reduceMotion)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .move(edge: .top)),
                                removal: .opacity
                            )
                    )
            }
        }
        .padding(.horizontal, 12)
    }

    private var emptyBentoPlaceholder: some View {
        HStack(spacing: 10) {
            JadeIcon(name: .componentBlock, size: 19, style: .duoJade, material: .obsidianGold, active: true)
            Text(host.text("island.v4.drawer.emptyHint"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(ObsidianGoldPalette.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                if !host.isBentoEditing {
                    host.setBentoEditing(true)
                } else {
                    host.resetBentoToDefaultBlackGold()
                }
            } label: {
                HStack(spacing: 5) {
                    JadeIcon(name: .plus, size: 10.5, style: .engraved, monochromeColor: ObsidianGoldPalette.shell)
                    Text(host.text("island.v4.drawer.mountCTA"))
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

    private func slotDragGesture(for placed: IslandBentoPlacedSlot) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("weave.island.bentoStage"))
            .onChanged { value in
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
            .onEnded { _ in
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

// MARK: - Borderless Fill-Contrast Bento Card + Smart Stack 3D Flip + Floating Edit Badges

private struct IslandBlackGoldBentoSlotCard: View {
    @Bindable var host: IslandStageHost
    let placed: IslandBentoPlacedSlot
    let cardHeight: CGFloat
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let isDraggingThis: Bool
    let isStackMergeTarget: Bool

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

                // iPhone Smart Stack vertical champagne-gold index pills on trailing edge
                if slot.isSmartStack {
                    smartStackDots
                        .padding(.trailing, 5)
                }
            }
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

            // Floating corner customization badges (strictly outside inner content zone, zero overlap)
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
            case .clipboardVault:
                IslandSystemClipboardBentoTile(host: host, slotSize: slot.size)
            case .captureCluster:
                IslandSystemCaptureClusterTile(host: host, slotSize: slot.size)
            case .trayMini:
                IslandSystemTrayMiniTile(host: host, slotSize: slot.size)
            case .wukongStage:
                IslandSystemWukongStageTile(host: host, reduceMotion: reduceMotion)
            }
        } else {
            IslandPluginBentoTileBody(
                host: host,
                widgetID: placed.activeWidgetID,
                slot: slot,
                rowSpan: placed.rowSpan,
                optics: optics
            )
        }
    }
}

// MARK: - 4 Built-In V4.5 Black-Gold Jade System Widgets (`剪贴灵匣` / `瞬截控制簇` / `暂存叠扇` / `灵猴化身`)

private struct IslandSystemClipboardBentoTile: View {
    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize

    @State private var copiedItemID: String?
    @State private var hoveredItemID: String?

    private var displayItems: [IslandShelfItem] {
        let source = host.recentClipboardItems.isEmpty ? host.recentShelfItems : host.recentClipboardItems
        let maxRows = slotSize == .canvas2x2 ? 4 : 2
        return Array(source.prefix(maxRows))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                JadeIcon(name: .clipboard, size: 15.5, style: .duoJade, material: .obsidianGold)
                Text(host.text("island.v4.widget.clipboard"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(ObsidianGoldPalette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if host.clipboardTotalCount > 0 {
                    Text("\(host.clipboardTotalCount)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(ObsidianGoldPalette.champagne.opacity(0.88))
                        .contentTransition(.numericText())
                }
            }

            if displayItems.isEmpty {
                Button {
                    host.triggerShortcut(.showClipboard)
                } label: {
                    HStack(spacing: 7) {
                        JadeIcon(name: .goldenWeft, size: 16, style: .duoJade, material: .obsidianGold)
                        Text(host.text("island.action.clipboard"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(ObsidianGoldPalette.secondaryText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .buttonStyle(JadePressableStyle(scale: 0.96))
                .focusEffectDisabled()
            } else {
                VStack(spacing: 5) {
                    ForEach(displayItems) { item in
                        let isCopied = copiedItemID == item.id
                        let isHovered = hoveredItemID == item.id
                        let rowShape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                        Button {
                            copiedItemID = item.id
                            host.copyBentoItemWithGoldBead(item)
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(850))
                                if copiedItemID == item.id {
                                    copiedItemID = nil
                                }
                            }
                        } label: {
                            HStack(spacing: 7) {
                                JadeIcon(
                                    name: isCopied ? .checkCircle : iconForAssetKind(item.kind),
                                    size: 13.5,
                                    style: .duoJade,
                                    material: .obsidianGold,
                                    active: isCopied || isHovered
                                )
                                Text(host.mistEnabled ? MistShieldMask.fixedPlaceholder : item.title)
                                    .font(.system(size: 11.5, weight: isCopied ? .semibold : .medium))
                                    .foregroundStyle(
                                        isCopied
                                            ? ObsidianGoldPalette.champagne
                                            : ObsidianGoldPalette.primaryText.opacity(isHovered ? 0.98 : 0.90)
                                    )
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background {
                                if isCopied {
                                    JadeSelectionLozenge(radius: 9, material: .obsidianGold)
                                } else {
                                    rowShape
                                        .fill(isHovered ? ObsidianGoldPalette.warmWashHover : Color.white.opacity(0.035))
                                        .overlay(
                                            rowShape.strokeBorder(
                                                ObsidianGoldPalette.champagne.opacity(isHovered ? 0.22 : 0.08),
                                                lineWidth: 0.65
                                            )
                                        )
                                }
                            }
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.97))
                        .focusEffectDisabled()
                        .onHover { hovering in
                            hoveredItemID = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func iconForAssetKind(_ kind: AssetKind) -> JadeIconName {
        switch kind {
        case .image: .image
        case .link: .link
        case .file: .document
        case .text: .text
        }
    }
}

private struct IslandSystemCaptureClusterTile: View {
    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize

    var body: some View {
        let isWide = slotSize == .wide2x1
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                BareCaptureClusterButton(
                    icon: .capture,
                    title: host.text("island.action.capture"),
                    showLabel: isWide,
                    activeMaterial: nil
                ) {
                    host.executeQuickAction(.captureRegion)
                }
                BareCaptureClusterButton(
                    icon: .scrollCapture,
                    title: host.text("capture.scroll.short"),
                    showLabel: isWide,
                    activeMaterial: nil
                ) {
                    host.executeQuickAction(.captureScroll)
                }
            }
            HStack(spacing: 4) {
                BareCaptureClusterButton(
                    icon: .screenRecord,
                    title: host.text("capture.record.startShort"),
                    showLabel: isWide,
                    activeMaterial: host.isScreenRecordingActive ? .cinnabarRed : nil
                ) {
                    host.executeQuickAction(.captureQuickRecord)
                }
                BareCaptureClusterButton(
                    icon: .mistVeil,
                    title: host.text("island.action.mist"),
                    showLabel: isWide,
                    activeMaterial: host.mistEnabled ? .obsidianGold : nil
                ) {
                    host.executeQuickAction(.toggleMist)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct BareCaptureClusterButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let icon: JadeIconName
    let title: String
    let showLabel: Bool
    let activeMaterial: JadeMaterial?
    let action: @MainActor () -> Void

    @State private var isHovered = false

    var body: some View {
        let isActive = activeMaterial != nil
        let effectiveMaterial = activeMaterial ?? .obsidianGold
        Button(action: action) {
            HStack(spacing: 7) {
                JadeIcon(
                    name: icon,
                    size: showLabel ? 19 : 22,
                    style: .duoJade,
                    material: effectiveMaterial,
                    active: isActive || isHovered
                )
                .scaleEffect(isHovered && !reduceMotion ? 1.08 : 1.0)

                if showLabel {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(
                            isActive
                                ? (activeMaterial == .cinnabarRed ? ObsidianGoldPalette.cinnabar : ObsidianGoldPalette.champagne)
                                : ObsidianGoldPalette.primaryText.opacity(isHovered ? 0.98 : 0.88)
                        )
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if isActive {
                    Capsule()
                        .fill(activeMaterial == .cinnabarRed ? ObsidianGoldPalette.cinnabar : ObsidianGoldPalette.champagne)
                        .frame(width: 12, height: 2)
                        .offset(y: -1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .jadeTooltip(title, icon: icon)
        .accessibilityLabel(title)
    }
}

private struct IslandSystemTrayMiniTile: View {
    @Bindable var host: IslandStageHost
    let slotSize: IslandWidgetSize

    @State private var isHovered = false

    var body: some View {
        Button {
            host.selectCompartment(.shelf)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 6) {
                    JadeIcon(
                        name: .islandShelf,
                        size: 17,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: isHovered
                    )
                    Spacer(minLength: 2)
                    Text("\(host.deskTotalCount)")
                        .font(.system(size: 17.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(ObsidianGoldPalette.champagne)
                        .contentTransition(.numericText())
                }

                // Sculpted gold-jade fanned tablet stack visual
                ZStack(alignment: .bottomLeading) {
                    ForEach(0..<min(3, max(1, host.recentShelfItems.count)), id: \.self) { idx in
                        let fanShape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        fanShape
                            .fill(
                                LinearGradient(
                                    colors: idx == 0
                                        ? [ObsidianGoldPalette.champagne.opacity(0.28), ObsidianGoldPalette.burnished.opacity(0.14)]
                                        : [Color.white.opacity(0.10), Color.white.opacity(0.04)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay(
                                fanShape.strokeBorder(
                                    idx == 0
                                        ? ObsidianGoldPalette.champagne.opacity(0.42)
                                        : Color.white.opacity(0.14),
                                    lineWidth: 0.7
                                )
                            )
                            .frame(width: slotSize == .small1x1 ? 48 : 76, height: 22)
                            .rotationEffect(.degrees(Double(idx) * 4.8 - 3.2))
                            .offset(x: CGFloat(idx) * 7.5, y: -CGFloat(idx) * 2.0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)

                Text(host.text("island.compartment.shelf"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ObsidianGoldPalette.primaryText.opacity(0.76))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(JadePressableStyle(scale: 0.95))
        .focusEffectDisabled()
        .onHover { hovering in
            isHovered = hovering
        }
        .accessibilityLabel("\(host.text("island.compartment.shelf")), \(host.deskTotalCount)")
    }
}

private struct IslandSystemWukongStageTile: View {
    @Bindable var host: IslandStageHost
    let reduceMotion: Bool

    var body: some View {
        let expression = host.currentWukongVisorExpression
        Button {
            host.handleWukongPoke()
        } label: {
            VStack(spacing: 5) {
                Spacer(minLength: 0)
                WukongGoldenVisorView(
                    motion: host.motion,
                    expression: expression,
                    unitScale: 1.44,
                    reduceMotion: reduceMotion
                )
                Text(host.text(expression.moodTitleKey))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(
                        expression == .sentinel
                            ? ObsidianGoldPalette.cinnabar
                            : ObsidianGoldPalette.champagne.opacity(0.92)
                    )
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focusEffectDisabled()
        .accessibilityLabel(host.text(expression.moodTitleKey))
    }
}

// MARK: - Sculpted Declarative Plugin Widget Body (`Media` / `QuickNote` / `Calendar` / `Flow` / External)

private struct IslandPluginBentoTileBody: View {
    @Bindable var host: IslandStageHost
    let widgetID: String
    let slot: IslandBentoSlotConfig
    let rowSpan: Int
    let optics: IslandAccentOptics

    var body: some View {
        let descriptor = host.descriptor(forWidgetID: widgetID)
        let titleKey = descriptor?.displayNameKey ?? widgetID
        let pluginID = descriptor?.pluginID
        let icon = JadeIconName.resolve(descriptor?.iconName ?? "plugins", fallback: .plugins)
        let snapshot = host.widgetSnapshot(widgetID: widgetID, isCompartment: false)

        VStack(alignment: .leading, spacing: rowSpan == 1 ? 5 : 7) {
            HStack(spacing: 6) {
                JadeIcon(name: icon, size: 15, style: .duoJade, material: .obsidianGold)
                Text(host.text(titleKey, pluginID: pluginID))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(ObsidianGoldPalette.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let subtitle = snapshot?.subtitle, !subtitle.isEmpty {
                    Text(host.text(subtitle, pluginID: pluginID))
                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(ObsidianGoldPalette.secondaryText)
                        .lineLimit(1)
                }
            }

            if let snapshot, let pluginID {
                IslandObsidianDeclarativeView(
                    pluginID: pluginID,
                    surfaceID: widgetID,
                    snapshot: snapshot,
                    optics: optics,
                    compact: true,
                    resolveText: { host.text($0, pluginID: pluginID) }
                ) { event in
                    host.dispatchIslandWidgetAction(
                        event,
                        widgetID: widgetID,
                        size: slot.size,
                        isCompartment: false
                    )
                }
            } else {
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .onAppear {
            if snapshot == nil {
                host.refreshActiveIslandWidgetSnapshots()
            }
        }
    }
}

// MARK: - Slide-Down Black-Gold Jade Plugin Widget Drawer (`插件组件抽屉`)

private struct IslandBlackGoldWidgetDrawer: View {
    @Bindable var host: IslandStageHost
    let reduceMotion: Bool

    var body: some View {
        let mountedIDs = Set(host.effectiveBentoSlots.flatMap(\.stackWidgetIDs))
        let allWidgets = host.allBentoWidgetDescriptors
        let sortedWidgets = allWidgets.sorted { lhs, rhs in
            let lMounted = mountedIDs.contains(lhs.id)
            let rMounted = mountedIDs.contains(rhs.id)
            if lMounted != rMounted { return !lMounted }
            return lhs.order < rhs.order
        }

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                JadeIcon(name: .plugins, size: 14, style: .duoJade, material: .obsidianGold)
                Text(host.text("island.v4.drawer.title"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ObsidianGoldPalette.champagne)
                Spacer(minLength: 6)

                Button {
                    host.resetBentoToDefaultBlackGold()
                } label: {
                    HStack(spacing: 4) {
                        JadeIcon(name: .revertOriginal, size: 11, style: .engraved, monochromeColor: ObsidianGoldPalette.secondaryText)
                        Text(host.text("island.v4.drawer.reset"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(ObsidianGoldPalette.secondaryText)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .focusEffectDisabled()

                Button {
                    host.setBentoEditing(false)
                } label: {
                    Text(host.text("island.v4.drawer.done"))
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(ObsidianGoldPalette.shell)
                        .padding(.horizontal, 11)
                        .frame(height: 22)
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

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(sortedWidgets) { desc in
                        let isMounted = mountedIDs.contains(desc.id)
                        let icon = JadeIconName.resolve(desc.iconName, fallback: .plugins)
                        let pluginID = desc.pluginID == "builtin.system" ? nil : desc.pluginID

                        Button {
                            if !isMounted {
                                withAnimation(IslandMotion.compartmentSwitch(
                                    reduceMotion: reduceMotion,
                                    rhythm: host.appearance.motionRhythm,
                                    style: host.islandPreferences.motionStyle
                                )) {
                                    host.mountBentoWidget(desc.id)
                                }
                            }
                        } label: {
                            HStack(spacing: 7) {
                                JadeIcon(
                                    name: icon,
                                    size: 15,
                                    style: isMounted ? .engraved : .duoJade,
                                    material: .obsidianGold,
                                    monochromeColor: isMounted ? ObsidianGoldPalette.secondaryText : nil
                                )
                                Text(host.text(desc.displayNameKey, pluginID: pluginID))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isMounted ? ObsidianGoldPalette.secondaryText : ObsidianGoldPalette.primaryText)
                                    .lineLimit(1)
                                JadeIcon(
                                    name: isMounted ? .check : .plus,
                                    size: 10,
                                    style: .engraved,
                                    monochromeColor: isMounted ? ObsidianGoldPalette.burnished.opacity(0.65) : ObsidianGoldPalette.champagne
                                )
                            }
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .jadeSurface(.card, radius: 11)
                            .opacity(isMounted ? 0.58 : 1.0)
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.95))
                        .focusEffectDisabled()
                        .disabled(isMounted)
                    }
                }
            }
            .frame(height: 34)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(height: IslandExpandedContentMetrics.widgetDrawerHeight)
        .jadeSurface(.inset, radius: 15)
    }
}
