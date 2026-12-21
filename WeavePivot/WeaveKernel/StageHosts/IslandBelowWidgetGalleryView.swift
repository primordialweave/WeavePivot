import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeaveMediaUI
import WeavePluginKit
import WeaveServices


// MARK: - Detached Below-Island Two-Tier Plugin Widget Gallery (`插件小组件画廊浮卡`)

private struct GalleryCardCanvasFramePreferenceKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

/// Detached floating `L2 .shell` card anchored below `NotchIslandShape` when editing Island widgets:
/// - Row 1: horizontal plugin selector strip (`系统` + each plugin declaring Island widgets) + Reset / Done actions.
/// - Row 2: full-row 1:1 true-scale showcase displaying ONE `(widget, size)` card at a time at its exact Bento pixel size,
///   directly draggable upward onto the Island Bento grid (with click-to-mount fallback and `‹` / `›` + size switching).
struct IslandBelowWidgetGalleryCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    private var palette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency,
            islandSurfaceStyle: islandSurfaceStyle
        )
    }

    var body: some View {
        let p = palette
        let shellRadius: CGFloat = 26
        let shellShape = RoundedRectangle(cornerRadius: shellRadius, style: .continuous)
        let groups = host.islandWidgetPluginGroups
        let activeGroup = host.activeGalleryPluginGroup
        let items = host.activeGalleryShowcaseItems
        let activeIndex = host.activeGalleryShowcaseIndex
        let activeItem = host.activeGalleryShowcaseItem
        let mountedSizes = mountedWidgetSizeMap

        VStack(alignment: .leading, spacing: 7) {
            pluginSelectorRow(groups: groups, activePluginID: activeGroup?.id, palette: p)
            JadeDivider()
                .opacity(0.30)
            singleSizeShowcaseRow(
                items: items,
                activeIndex: activeIndex,
                activeItem: activeItem,
                mountedSizes: mountedSizes,
                palette: p
            )
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            IslandObsidianFloatingDrawerSurface(
                cornerRadius: 26,
                surfaceStyle: islandSurfaceStyle,
                translucency: host.appearance.surfaceTranslucency,
                accentColor: p.accent
            )
        }
        .clipShape(shellShape)
        .shadow(
            color: Color.black.opacity(islandSurfaceStyle == .pureObsidian ? 0.50 : 0.34),
            radius: 18,
            x: 0,
            y: 10
        )
        .onAppear {
            if let activeGroup {
                host.refreshGalleryPreviewSnapshots(for: activeGroup.id)
            }
        }
    }

    private var mountedWidgetSizeMap: [String: IslandWidgetSize] {
        var map: [String: IslandWidgetSize] = [:]
        for slot in host.effectiveBentoSlots {
            for id in slot.stackWidgetIDs {
                map[id] = slot.size
            }
        }
        return map
    }

    /// Exact 1:1 square Bento tile dimensions matching `IslandBlackGold2DBentoLayout` above.
    private func exactBentoCardSize(for size: IslandWidgetSize) -> CGSize {
        let grid = host.bentoDeckSolution.gridSolution
        let unit = CGFloat(grid.unitCellSize)
        let spacing = CGFloat(grid.cellSpacing)
        let width = CGFloat(size.columnSpan) * unit + CGFloat(max(0, size.columnSpan - 1)) * spacing
        let height = CGFloat(size.rowSpan) * unit + CGFloat(max(0, size.rowSpan - 1)) * spacing
        return CGSize(
            width: width.rounded(.toNearestOrAwayFromZero),
            height: height.rounded(.toNearestOrAwayFromZero)
        )
    }

    private func pluginSelectorRow(
        groups: [IslandWidgetPluginGroup],
        activePluginID: String?,
        palette: JadeDeckPalette
    ) -> some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(groups) { group in
                        let isSelected = group.id == activePluginID
                        Button {
                            withAnimation(IslandMotion.compartmentSwitch(
                                reduceMotion: reduceMotion,
                                rhythm: host.appearance.motionRhythm,
                                style: host.islandPreferences.motionStyle
                            )) {
                                host.selectGalleryPlugin(group.id)
                            }
                        } label: {
                            HStack(spacing: 4.5) {
                                JadeIcon(
                                    name: JadeIconName.resolve(group.iconName, fallback: .plugins),
                                    size: 12.5,
                                    style: isSelected ? .duoJade : .engraved,
                                    material: palette.iconAccentMaterial,
                                    monochromeColor: isSelected ? nil : palette.secondaryInk.opacity(0.84),
                                    active: isSelected
                                )
                                Text(group.displayName)
                                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(
                                        isSelected ? palette.accentBright : palette.secondaryInk.opacity(0.86)
                                    )
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9.5)
                            .frame(height: 25)
                            .background {
                                if isSelected {
                                    Capsule(style: .continuous)
                                        .fill(palette.accent.opacity(reduceTransparency ? 0.24 : 0.15))
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(palette.accent.opacity(0.42), lineWidth: 0.72)
                                        )
                                } else {
                                    Capsule(style: .continuous)
                                        .fill(Color.white.opacity(0.025))
                                }
                            }
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.95))
                        .focusEffectDisabled()
                    }
                }
            }
            .frame(height: 26)

            Button {
                withAnimation(IslandMotion.compartmentSwitch(
                    reduceMotion: reduceMotion,
                    rhythm: host.appearance.motionRhythm,
                    style: host.islandPreferences.motionStyle
                )) {
                    host.resetBentoToDefaultBlackGold()
                }
            } label: {
                JadeIcon(
                    name: .revertOriginal,
                    size: 11.5,
                    style: .engraved,
                    monochromeColor: palette.secondaryInk.opacity(0.88)
                )
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.055), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.11), lineWidth: 0.65))
            }
            .buttonStyle(JadePressableStyle(scale: 0.92))
            .focusEffectDisabled()
            .jadeTooltip(host.text("island.v4.drawer.reset"), icon: .revertOriginal)
            .accessibilityLabel(host.text("island.v4.drawer.reset"))

            Button {
                host.setBentoEditing(false)
            } label: {
                Text(host.text("island.v4.drawer.done"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.onAccentGlyph)
                    .padding(.horizontal, 11.5)
                    .frame(height: 24)
                    .background(
                        LinearGradient(
                            colors: [palette.accentBright, palette.burnishedAccent],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: Capsule(style: .circular)
                    )
            }
            .buttonStyle(JadePressableStyle(scale: 0.94))
            .focusEffectDisabled()
        }
    }

    @ViewBuilder
    private func singleSizeShowcaseRow(
        items: [IslandGalleryShowcaseItem],
        activeIndex: Int,
        activeItem: IslandGalleryShowcaseItem?,
        mountedSizes: [String: IslandWidgetSize],
        palette: JadeDeckPalette
    ) -> some View {
        let drawerHeight = host.layout.belowAccessoryRect?.height ?? IslandExpandedContentMetrics.widgetDrawerHeight
        let availableStageHeight = max(140, drawerHeight - 96)

        if let item = activeItem {
            let canStep = items.count > 1
            let exactSize = exactBentoCardSize(for: item.size)
            let previewScale: CGFloat = exactSize.height > availableStageHeight
                ? max(0.66, (availableStageHeight - 6) / exactSize.height)
                : 1.0
            let pluginID = item.widget.pluginID == "builtin.system" ? nil : item.widget.pluginID
            let isMountedAtExactSize = mountedSizes[item.widget.id] == item.size

            VStack(spacing: 8) {
                HStack(spacing: 12) {
                    showcaseStepButton(
                        icon: .arrowLeft,
                        accessibilityLabel: host.text("island.v4.gallery.previousWidget"),
                        enabled: canStep,
                        palette: palette
                    ) {
                        withAnimation(IslandMotion.compartmentSwitch(
                            reduceMotion: reduceMotion,
                            rhythm: host.appearance.motionRhythm,
                            style: host.islandPreferences.motionStyle
                        )) {
                            host.stepGalleryShowcase(delta: -1)
                        }
                    }

                    ZStack {
                        IslandGalleryTrueScaleCard(
                            host: host,
                            motion: host.motion,
                            item: item,
                            exactSize: exactSize,
                            isMountedAtExactSize: isMountedAtExactSize,
                            optics: optics,
                            palette: palette,
                            reduceMotion: reduceMotion
                        )
                        .scaleEffect(previewScale)
                        .id(item.id)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .opacity.combined(with: .scale(scale: 0.96))
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    showcaseStepButton(
                        icon: .arrowRight,
                        accessibilityLabel: host.text("island.v4.gallery.nextWidget"),
                        enabled: canStep,
                        palette: palette
                    ) {
                        withAnimation(IslandMotion.compartmentSwitch(
                            reduceMotion: reduceMotion,
                            rhythm: host.appearance.motionRhythm,
                            style: host.islandPreferences.motionStyle
                        )) {
                            host.stepGalleryShowcase(delta: 1)
                        }
                    }
                }
                .frame(maxHeight: .infinity)

                HStack(spacing: 8) {
                    Text(host.text(item.widget.displayNameKey, pluginID: pluginID))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.primaryInk.opacity(0.90))
                        .lineLimit(1)

                    if items.count > 1 {
                        Text("\(activeIndex + 1)/\(items.count)")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(palette.secondaryInk.opacity(0.72))
                    }

                    Spacer(minLength: 6)

                    // Unified recessed pill track for 1×1 / 2×1 / 2×2 selection
                    HStack(spacing: 2) {
                        ForEach(item.widget.interactiveSupportedSizes, id: \.self) { sizeOption in
                            let isActive = sizeOption == item.size
                            Button {
                                withAnimation(IslandMotion.compartmentSwitch(
                                    reduceMotion: reduceMotion,
                                    rhythm: host.appearance.motionRhythm,
                                    style: host.islandPreferences.motionStyle
                                )) {
                                    host.selectGalleryShowcase(widgetID: item.widget.id, size: sizeOption)
                                }
                            } label: {
                                Text(sizeOption.shortGridLabel)
                                    .font(.system(size: 10, weight: isActive ? .semibold : .medium).monospacedDigit())
                                    .foregroundStyle(
                                        isActive ? palette.onAccentGlyph : palette.secondaryInk.opacity(0.84)
                                    )
                                    .padding(.horizontal, 8)
                                    .frame(height: 19)
                                    .background(
                                        isActive
                                            ? AnyShapeStyle(
                                                LinearGradient(
                                                    colors: [palette.accentBright, palette.burnishedAccent],
                                                    startPoint: .top,
                                                    endPoint: .bottom
                                                )
                                            )
                                            : AnyShapeStyle(Color.clear),
                                        in: Capsule(style: .circular)
                                    )
                            }
                            .buttonStyle(JadePressableStyle(scale: 0.93))
                            .focusEffectDisabled()
                        }
                    }
                    .padding(2)
                    .background(
                        Color.black.opacity(reduceTransparency ? 0.42 : 0.28),
                        in: Capsule(style: .continuous)
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.65)
                    )
                }
                .frame(height: 23)
                .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            Spacer(minLength: 0)
        }
    }

    private func showcaseStepButton(
        icon: JadeIconName,
        accessibilityLabel: String,
        enabled: Bool,
        palette: JadeDeckPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: 11.5,
                style: .engraved,
                monochromeColor: enabled ? palette.primaryInk.opacity(0.86) : palette.secondaryInk.opacity(0.28)
            )
            .frame(width: 26, height: 26)
            .background(Color.white.opacity(enabled ? 0.065 : 0.02), in: Circle())
            .overlay(
                Circle()
                    .strokeBorder(
                        Color.white.opacity(enabled ? 0.14 : 0.05),
                        lineWidth: 0.65
                    )
            )
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .accessibilityLabel(accessibilityLabel)
        .disabled(!enabled)
    }
}

/// Exact 1:1 true-scale widget card inside Row 2 supporting direct upward drag-and-drop onto the Island Bento grid
/// as well as single-click mount/resize fallback.
private struct IslandGalleryTrueScaleCard: View {
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Bindable var host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let item: IslandGalleryShowcaseItem
    let exactSize: CGSize
    let isMountedAtExactSize: Bool
    let optics: IslandAccentOptics
    let palette: JadeDeckPalette
    let reduceMotion: Bool

    @State private var isHovered = false
    @State private var cardCanvasFrame: CGRect = .zero
    @State private var lastDragSample: (x: CGFloat, time: TimeInterval)?
    @State private var lastVelocityTilt: Double = 0

    private var isDraggingThis: Bool {
        guard let drag = motion.galleryDrag else { return false }
        return drag.widgetID == item.widget.id && drag.size == item.size
    }

    var body: some View {
        let cardRadius: CGFloat = IslandVitrineSurfaceProfile.concentricCardRadius
        let cardShape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
        let pluginID = item.widget.pluginID == "builtin.system" ? nil : item.widget.pluginID

        let isFullBleedHorologicalCard: Bool = {
            if IslandSystemWidgetID(rawValue: item.widget.id) != nil {
                return true
            }
            guard let snapshot = host.widgetSnapshot(
                widgetID: item.widget.id,
                size: item.size,
                mode: .preview,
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

        IslandWidgetContentBody(
            host: host,
            widgetID: item.widget.id,
            size: item.size,
            mode: .preview,
            optics: optics,
            reduceMotion: reduceMotion
        )
        .padding(.horizontal, isFullBleedHorologicalCard ? 0 : 11)
        .padding(.vertical, isFullBleedHorologicalCard ? 0 : 10)
        .frame(width: exactSize.width, height: exactSize.height, alignment: .topLeading)
        .background {
            IslandSmokedVitrineFill(
                surfaceStyle: islandSurfaceStyle,
                palette: palette,
                cornerRadius: cardRadius,
                isHovered: isHovered && !isDraggingThis,
                isEditing: isDraggingThis,
                isSelected: isMountedAtExactSize,
                reduceTransparency: reduceTransparency
            )
        }
        .clipShape(cardShape)
        .allowsHitTesting(false)
        .overlay {
            if isDraggingThis {
                cardShape.strokeBorder(
                    palette.accent.opacity(0.32),
                    style: StrokeStyle(lineWidth: 1.0, dash: [5, 4])
                )
            }
        }
        .overlay(alignment: .topTrailing) {
            if !isDraggingThis {
                JadeIcon(
                    name: isMountedAtExactSize ? .checkCircle : .plus,
                    size: 11.5,
                    style: isMountedAtExactSize ? .duoJade : .engraved,
                    material: palette.iconAccentMaterial,
                    monochromeColor: isMountedAtExactSize ? nil : palette.accentBright,
                    active: isMountedAtExactSize || isHovered
                )
                .frame(width: 20, height: 20)
                .background(ObsidianGoldPalette.badgeObsidian, in: Circle())
                .overlay(Circle().strokeBorder(palette.accent.opacity(0.38), lineWidth: 0.7))
                .offset(x: 5, y: -5)
            }
        }
        .opacity(isDraggingThis ? 0.26 : 1.0)
        .scaleEffect(isHovered && !isDraggingThis && !reduceMotion ? 1.012 : 1.0)
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: GalleryCardCanvasFramePreferenceKey.self,
                    value: geo.frame(in: .named(IslandCanvasCoordinateSpace.name))
                )
            }
        )
        .onPreferenceChange(GalleryCardCanvasFramePreferenceKey.self) { frame in
            cardCanvasFrame = frame
        }
        .contentShape(cardShape)
        .jadeCursor(.grabbing, isActive: isDraggingThis)
        .onTapGesture {
            withAnimation(IslandMotion.compartmentSwitch(
                reduceMotion: reduceMotion,
                rhythm: host.appearance.motionRhythm,
                style: host.islandPreferences.motionStyle
            )) {
                host.mountBentoWidget(item.widget.id, size: item.size)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .named(IslandCanvasCoordinateSpace.name))
                .onChanged { value in
                    updateGalleryDrag(value: value)
                }
                .onEnded { value in
                    finishGalleryDrag(value: value)
                }
        )
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .accessibilityLabel(host.text(item.widget.displayNameKey, pluginID: pluginID))
    }

    private func updateGalleryDrag(value: DragGesture.Value) {
        let now = ProcessInfo.processInfo.systemUptime
        let pointer = value.location
        let previousSession = motion.galleryDrag
        let grabOffset: CGSize
        if let existing = previousSession, existing.widgetID == item.widget.id, existing.size == item.size {
            grabOffset = existing.grabOffset
        } else {
            let center = cardCanvasFrame.isEmpty
                ? value.startLocation
                : CGPoint(x: cardCanvasFrame.midX, y: cardCanvasFrame.midY)
            grabOffset = CGSize(
                width: center.x - value.startLocation.x,
                height: center.y - value.startLocation.y
            )
            lastDragSample = (pointer.x, now)
            lastVelocityTilt = 0
            host.performHaptic(.alignment)
        }

        if let prev = lastDragSample {
            let dt = now - prev.time
            if dt >= 0.008 {
                let vx = (pointer.x - prev.x) / CGFloat(dt)
                let targetTilt = WukongBentoDragPhysics.velocityTiltDegrees(horizontalVelocityPtPerSec: vx)
                lastVelocityTilt = lastVelocityTilt * 0.58 + targetTilt * 0.42
                lastDragSample = (pointer.x, now)
            }
        } else {
            lastDragSample = (pointer.x, now)
        }

        let target = resolveDropTarget(at: pointer)
        if previousSession?.isOverIslandDropZone != target.isOverIsland
            || previousSession?.hoveredTargetSlotID != target.slotID {
            if target.isOverIsland {
                host.performHaptic(.alignment)
            }
        }

        motion.galleryDrag = IslandGalleryDragSession(
            widgetID: item.widget.id,
            size: item.size,
            cardSize: exactSize,
            pointerInCanvas: pointer,
            grabOffset: grabOffset,
            isOverIslandDropZone: target.isOverIsland,
            hoveredTargetSlotID: target.slotID,
            hoveredDropIntent: target.intent,
            velocityTilt: lastVelocityTilt
        )
    }

    private func finishGalleryDrag(value: DragGesture.Value) {
        let target = resolveDropTarget(at: value.location)
        lastDragSample = nil
        lastVelocityTilt = 0

        withAnimation(IslandMotion.compartmentSwitch(
            reduceMotion: reduceMotion,
            rhythm: host.appearance.motionRhythm,
            style: host.islandPreferences.motionStyle
        )) {
            motion.galleryDrag = nil
            if target.isOverIsland {
                let insertAfter = target.intent == .reorderAfter
                let mergeIntoSlot = target.intent == .stackMerge
                host.dropGalleryWidget(
                    item.widget.id,
                    size: item.size,
                    targetSlotID: target.slotID,
                    insertAfter: insertAfter,
                    mergeIntoTargetSlot: mergeIntoSlot
                )
            }
        }
    }

    private func resolveDropTarget(
        at pointer: CGPoint
    ) -> (isOverIsland: Bool, slotID: String?, intent: WukongBentoDragPhysics.DropIntent?) {
        let islandRect = host.layout.islandRect
        let deckRect = motion.bentoDeckCanvasRect
        let dropZone = deckRect.isEmpty
            ? islandRect.insetBy(dx: -14, dy: -12)
            : islandRect.union(deckRect).insetBy(dx: -14, dy: -12)
        guard dropZone.contains(pointer) else {
            return (false, nil, nil)
        }

        if let hit = motion.bentoSlotCanvasFrames.first(where: { _, rect in rect.contains(pointer) }) {
            let targetSlotID = hit.key
            let rect = hit.value
            let targetSlot = host.effectiveBentoSlots.first(where: { $0.id == targetSlotID })
            let alreadyContains = targetSlot?.stackWidgetIDs.contains(item.widget.id) ?? false
            let canMerge = !alreadyContains
                && (targetSlot?.stackWidgetIDs.count ?? IslandBentoSlotConfig.maxStackDepth) < IslandBentoSlotConfig.maxStackDepth
            let localPt = CGPoint(x: pointer.x - rect.minX, y: pointer.y - rect.minY)
            let intent = WukongBentoDragPhysics.classifyDropIntent(
                pointerInTile: localPt,
                tileSize: rect.size,
                canMergeStack: canMerge
            )
            return (true, targetSlotID, intent)
        }

        return (true, nil, nil)
    }
}

/// Unclipped floating 1:1 ghost rendered atop `IslandAnimatedShellContainer` while dragging a widget
/// from the below-Island gallery across the gap onto the Island Bento deck.
struct IslandGalleryDragOverlay: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.islandSurfaceStyle) private var islandSurfaceStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    let host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    var body: some View {
        if let drag = motion.galleryDrag {
            let palette = JadeDeckPalette.resolve(
                surfacePalette: surfacePalette,
                colorScheme: colorScheme,
                accentMaterial: accentMaterial,
                reduceTransparency: reduceTransparency,
                islandSurfaceStyle: islandSurfaceStyle
            )
            let cardRadius: CGFloat = 20
            let cardShape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
            let centerX = drag.pointerInCanvas.x + drag.grabOffset.width
            let centerY = drag.pointerInCanvas.y + drag.grabOffset.height

            let isFullBleedHorologicalCard: Bool = {
                if IslandSystemWidgetID(rawValue: drag.widgetID) != nil {
                    return true
                }
                guard let snapshot = host.widgetSnapshot(
                    widgetID: drag.widgetID,
                    size: drag.size,
                    mode: .preview,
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

            IslandWidgetContentBody(
                host: host,
                widgetID: drag.widgetID,
                size: drag.size,
                mode: .preview,
                optics: optics,
                reduceMotion: reduceMotion
            )
            .padding(.horizontal, isFullBleedHorologicalCard ? 0 : 11)
            .padding(.vertical, isFullBleedHorologicalCard ? 0 : 10)
            .frame(width: drag.cardSize.width, height: drag.cardSize.height, alignment: .topLeading)
            .background {
                IslandSmokedVitrineFill(
                    surfaceStyle: islandSurfaceStyle,
                    palette: palette,
                    cornerRadius: cardRadius,
                    isHovered: true,
                    isEditing: false,
                    isSelected: drag.isOverIslandDropZone,
                    reduceTransparency: reduceTransparency
                )
            }
            .clipShape(cardShape)
            .overlay(
                cardShape.strokeBorder(
                    palette.accent.opacity(drag.isOverIslandDropZone ? 0.90 : 0.45),
                    lineWidth: drag.isOverIslandDropZone ? 1.4 : 0.9
                )
            )
            .scaleEffect(reduceMotion ? 1.0 : (drag.isOverIslandDropZone ? 1.02 : 1.04))
            .rotationEffect(.degrees(reduceMotion ? 0 : drag.velocityTilt))
            .shadow(
                color: Color.black.opacity(0.56),
                radius: 18,
                x: 0,
                y: 12
            )
            .position(x: centerX, y: centerY)
            .allowsHitTesting(false)
        }
    }
}

