import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem

/// Liquid Celadon Jade Menu Bar Control Center inspired by macOS 26 / iOS Control Center (`ADR-039`).
/// Strictly plugin-decoupled (`BKD-08`): discovers controls and dispatches interactions exclusively through
/// `ControlCenterControlDescriptor` / `ApplicationController` / `PluginRegistry`.
struct ShellControlCenterView: View {
    let controller: ApplicationController
    let initialEditMode: Bool
    let onDismiss: @MainActor () -> Void

    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var isEditing: Bool
    @State private var activeDrillDownDescriptor: ControlCenterControlDescriptor?
    @State private var statesByControlID: [String: ControlCenterControlState] = [:]
    @State private var refreshGeneration: UInt64 = 0
    @State private var isBrandHovered = false
    @State private var isProfilePillHovered = false

    // Edit-mode live drag-to-reorder state (pixel-locked to pointer in grid space)
    @State private var draggedControlID: String?
    @State private var dragGrabOffset: CGSize = .zero
    @State private var dragCurrentPointer: CGPoint = .zero

    // Edit-mode live corner drag-to-stretch state (reflow-invariant grid-space displacement)
    @State private var resizingControlID: String?
    @State private var resizeStartPointer: CGPoint = .zero
    @State private var resizeStartSize: CGSize = .zero
    @State private var resizePreviewSize: CGSize?

    private static let gridCoordinateSpace = "controlCenterGrid"

    init(
        controller: ApplicationController,
        initialEditMode: Bool = false,
        initialDrillDownControlID: String? = nil,
        preloadedStates: [String: ControlCenterControlState]? = nil,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.controller = controller
        self.initialEditMode = initialEditMode
        self.onDismiss = onDismiss
        self._isEditing = State(initialValue: initialEditMode)
        var seed = preloadedStates ?? controller.initialControlCenterStates(for: controller.resolvedControlCenterPlacements)
        if initialEditMode {
            let unpinnedPlacements = controller.availableControlCenterDescriptors
                .filter { seed[$0.id] == nil }
                .map { ControlCenterPlacementConfig(controlID: $0.id, pluginID: $0.pluginID, size: $0.defaultSize) }
            let extraUnpinned = controller.initialControlCenterStates(for: unpinnedPlacements)
            for (id, state) in extraUnpinned where seed[id] == nil {
                seed[id] = state
            }
        }
        let initialDrill = initialDrillDownControlID.flatMap { targetID in
            controller.availableControlCenterDescriptors.first(where: { $0.id == targetID })
        }
        if let initialDrill, seed[initialDrill.id] == nil {
            let extra = controller.initialControlCenterStates(for: [
                ControlCenterPlacementConfig(
                    controlID: initialDrill.id,
                    pluginID: initialDrill.pluginID,
                    size: initialDrill.defaultSize
                )
            ])
            if let resolved = extra[initialDrill.id] {
                seed[initialDrill.id] = resolved
            }
        }
        self._activeDrillDownDescriptor = State(initialValue: initialDrill)
        self._statesByControlID = State(initialValue: seed)
    }

    private var catalogByID: [String: ControlCenterControlDescriptor] {
        Dictionary(uniqueKeysWithValues: controller.availableControlCenterDescriptors.map { ($0.id, $0) })
    }

    private var placements: [ControlCenterPlacementConfig] {
        controller.resolvedControlCenterPlacements
    }

    private var gridSolution: ControlCenterGridSolution {
        ControlCenterGridSolver.solve(placements: placements)
    }

    private var stateRefreshKey: String {
        let ids = placements.map { "\($0.controlID):\($0.size.rawValue)" }.joined(separator: ",")
        let mist = controller.clipboardStore.mistEnabled
        let theme = controller.appearancePreferences.themeMode.rawValue
        let profile = controller.activeWorkspaceProfile?.rawValue ?? controller.activeCustomProfileID?.uuidString ?? "default"
        return "\(ids)|\(mist)|\(theme)|\(profile)|\(isEditing ? "edit" : "view")|\(refreshGeneration)"
    }

    var body: some View {
        let hasDropdownOverlay = activeDrillDownDescriptor != nil
        let isDark = colorScheme == .dark

        ZStack {
            // Base Control Center stays mounted in place — gently dims & settles behind in-place dropdowns.
            VStack(alignment: .leading, spacing: 10) {
                headerBar
                mainGridArea
                if isEditing {
                    JadeDivider(opacity: 0.22)
                    ShellControlCenterEditLibraryView(
                        controller: controller,
                        pinnedControlIDs: Set(placements.map(\.controlID)),
                        statesByControlID: statesByControlID
                    )
                }
                footerBar
            }
            .padding(.horizontal, CGFloat(ControlCenterGridSolver.outerPadding))
            .padding(.vertical, 15)
            .scaleEffect(hasDropdownOverlay ? 0.978 : 1.0)
            .opacity(hasDropdownOverlay ? 0.40 : 1.0)
            .allowsHitTesting(!hasDropdownOverlay)
            .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: hasDropdownOverlay)

            // Full-bleed dimmed backdrop + floating Liquid Celadon dropdown card directly over the original UI.
            if let drillDescriptor = activeDrillDownDescriptor {
                (isDark ? Color.black.opacity(0.46) : JadePalette.ink.opacity(0.22))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        dismissDrillDown()
                    }
                    .transition(.opacity)
                    .zIndex(10)

                inPlaceDropdownCard(for: drillDescriptor)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .scale(scale: 0.93, anchor: .top).combined(with: .opacity)
                    )
                    .zIndex(20)
            }
        }
        .frame(width: CGFloat(ControlCenterGridSolver.panelWidth))
        .fixedSize(horizontal: false, vertical: true)
        .task(id: stateRefreshKey) {
            await refreshVisibleStates()
        }
        .onAppear {
            syncEscapeInterceptor()
        }
        .onChange(of: activeDrillDownDescriptor?.id) { _, _ in
            syncEscapeInterceptor()
        }
        .onChange(of: isEditing) { _, editing in
            if !editing {
                clearEditInteractionState()
            }
            syncEscapeInterceptor()
        }
        .onDisappear {
            clearEditInteractionState()
            JadePopoverPresenter.shared.onEscapeIntercept = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("controlCenter.root")
    }

    // MARK: - Top Chrome

    private var activeProfileTitle: String {
        if let customID = controller.activeCustomProfileID,
           let custom = controller.customWorkspaceProfiles.first(where: { $0.id == customID }) {
            return custom.name
        }
        let profile = controller.activeWorkspaceProfile ?? .allRound
        return controller.text(profile.localizationKey)
    }

    private var headerBar: some View {
        let isDark = colorScheme == .dark
        return HStack(spacing: 8) {
            Button {
                onDismiss()
                controller.openHubAtPreferredTab()
            } label: {
                HStack(spacing: 6) {
                    JadeIcon(name: .brand, size: 16.5, style: .relief, useSemanticMaterial: true)
                    Text(controller.text("app.name"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(JadePalette.ink)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            isBrandHovered
                                ? (isDark ? Color.white.opacity(0.09) : Color.white.opacity(0.55))
                                : Color.clear
                        )
                )
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isBrandHovered = $0 }
            .jadeTooltip("\(controller.text("shell.open")) · ⌘O")

            Spacer(minLength: 4)

            Button {
                if let profileDesc = catalogByID[ControlCenterBuiltInID.workspaceProfile] {
                    openDrillDown(for: profileDesc)
                }
            } label: {
                HStack(spacing: 5) {
                    JadeIcon(
                        name: .workspaceProfiles,
                        size: 12,
                        style: .duoJade,
                        material: accentMaterial
                    )
                    Text(activeProfileTitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(JadePalette.secondaryInk)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background {
                    JadeInstrumentCeladonShell(
                        shape: Capsule(style: .circular),
                        palette: .celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency),
                        isHighlighted: isProfilePillHovered,
                        rimThickness: 3.0
                    )
                }
                .contentShape(Capsule(style: .circular))
            }
            .buttonStyle(.plain)
            .onHover { isProfilePillHovered = $0 }
            .jadeTooltip(controller.text("controlCenter.system.profile"))

            JadeIconButton(
                icon: .settings,
                title: controller.text("settings.title"),
                size: .small,
                standAlone: false,
                shortcut: "⌘,"
            ) {
                onDismiss()
                controller.openSettings(nil)
            }
        }
        .frame(height: 28)
    }

    // MARK: - Main 4-Column Modular Grid

    @ViewBuilder
    private var mainGridArea: some View {
        let solution = gridSolution
        if solution.isEmpty {
            VStack(spacing: 8) {
                JadeIcon(name: .sliders, size: 22, style: .duoJade, material: accentMaterial)
                Text(controller.text("controlCenter.empty.title"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
            .frame(maxWidth: .infinity, minHeight: 88)
            .jadeSurface(.inset, radius: 16, filigree: false)
        } else {
            let editBleedY: CGFloat = isEditing ? 6 : 0
            let totalCanvasHeight = CGFloat(solution.contentHeight) + editBleedY * 2
            let maxGridViewportHeight: CGFloat = isEditing ? 304 : 460
            let needsScroll = totalCanvasHeight > maxGridViewportHeight
            if needsScroll {
                JadeScrollViewport {
                    gridCanvas(solution: solution)
                        .padding(.leading, 6)
                        .padding(.trailing, 2)
                        .padding(.vertical, isEditing ? 6 : 2)
                }
                .frame(height: maxGridViewportHeight)
                .padding(.leading, -6)
                .padding(.trailing, -11)
            } else {
                gridCanvas(solution: solution)
                    .padding(.vertical, editBleedY)
            }
        }
    }

    private func gridCanvas(solution: ControlCenterGridSolution) -> some View {
        let totalCount = placements.count
        let activeDragOffset: CGSize = {
            guard let draggedControlID,
                  let currentTile = solution.tiles.first(where: { $0.placement.controlID == draggedControlID }) else {
                return .zero
            }
            return CGSize(
                width: dragCurrentPointer.x - dragGrabOffset.width - CGFloat(currentTile.rect.x),
                height: dragCurrentPointer.y - dragGrabOffset.height - CGFloat(currentTile.rect.y)
            )
        }()

        return JadeControlCenterGridCanvas(
            solution: solution,
            coordinateSpaceName: Self.gridCoordinateSpace,
            activeDraggingControlID: draggedControlID,
            activeDraggingOffset: activeDragOffset,
            activeResizingControlID: resizingControlID,
            activeResizePreviewSize: resizePreviewSize,
            showsTileOverlays: isEditing,
            tileContent: { placed, _ in
                if let descriptor = catalogByID[placed.placement.controlID] {
                    tileBody(for: descriptor, size: placed.placement.size)
                        .allowsHitTesting(!isEditing)
                }
            },
            tileOverlay: { placed, index in
                if isEditing, let descriptor = catalogByID[placed.placement.controlID] {
                    let isDraggingThis = draggedControlID == descriptor.id
                    let isResizingThis = resizingControlID == descriptor.id
                    JadeControlEditOverlay(
                        currentSize: placed.placement.size,
                        supportedSizes: descriptor.supportedSizes,
                        gridCoordinateSpaceName: Self.gridCoordinateSpace,
                        isDragging: isDraggingThis,
                        isResizing: isResizingThis,
                        canMoveBackward: index > 0,
                        canMoveForward: index + 1 < totalCount,
                        removeTooltip: controller.text("controlCenter.edit.remove"),
                        cycleSizeTooltip: controller.text("controlCenter.edit.resize"),
                        onRemove: {
                            clearEditInteractionState()
                            controller.removeControlCenterControl(controlID: descriptor.id)
                        },
                        onCycleSize: {
                            withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
                                controller.cycleControlCenterControlSize(controlID: descriptor.id)
                            }
                        },
                        onMoveBackward: {
                            withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
                                controller.moveControlCenterControl(controlID: descriptor.id, delta: -1)
                            }
                        },
                        onMoveForward: {
                            withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
                                controller.moveControlCenterControl(controlID: descriptor.id, delta: 1)
                            }
                        },
                        onDragChanged: { startLocation, currentLocation in
                            handleTileDragChanged(
                                controlID: descriptor.id,
                                placed: placed,
                                startLocation: startLocation,
                                currentLocation: currentLocation
                            )
                        },
                        onDragEnded: {
                            handleTileDragEnded()
                        },
                        onResizeChanged: { startLocation, currentLocation in
                            handleTileResizeChanged(
                                descriptor: descriptor,
                                placed: placed,
                                startLocation: startLocation,
                                currentLocation: currentLocation
                            )
                        },
                        onResizeEnded: {
                            handleTileResizeEnded()
                        }
                    )
                }
            }
        )
    }

    @ViewBuilder
    private func tileBody(
        for descriptor: ControlCenterControlDescriptor,
        size: ControlCenterTileSize
    ) -> some View {
        let state = statesByControlID[descriptor.id] ?? ControlCenterControlState(controlID: descriptor.id)
        let title = state.titleOverride ?? controller.controlCenterTitle(for: descriptor)
        let iconName = JadeIconName.resolve(state.iconOverride ?? descriptor.iconName, fallback: .plugins)
        let tone = state.accentToneOverride ?? descriptor.accentTone
        let resolvedMaterial = tone.resolvedJadeMaterial(fallbackAccent: accentMaterial)
        let mistRedacted = state.isMistRedacted || (controller.clipboardStore.mistEnabled && descriptor.isSensitive)

        switch descriptor.kind {
        case .slider:
            JadeControlSliderTile(
                title: title,
                value: state.sliderValue ?? 0.5,
                displayValue: state.sliderDisplayValue,
                minIcon: JadeIconName.resolve(state.sliderMinIconName ?? descriptor.iconName, fallback: .volume),
                maxIcon: JadeIconName.resolve(state.sliderMaxIconName ?? descriptor.iconName, fallback: .volume),
                isEnabled: state.isEnabled && !mistRedacted,
                activeMaterial: resolvedMaterial
            ) { nextValue in
                // Optimistically reflect scrubbing while dispatching to plugin
                statesByControlID[descriptor.id] = ControlCenterControlState(
                    controlID: state.controlID,
                    titleOverride: state.titleOverride,
                    subtitle: state.subtitle,
                    iconOverride: state.iconOverride,
                    isActive: nextValue > 0.01,
                    isEnabled: state.isEnabled,
                    accentToneOverride: state.accentToneOverride,
                    sliderValue: nextValue,
                    sliderDisplayValue: "\(Int((nextValue * 100).rounded()))%",
                    sliderMinIconName: state.sliderMinIconName,
                    sliderMaxIconName: state.sliderMaxIconName,
                    detailOptions: state.detailOptions,
                    cardSnapshot: state.cardSnapshot,
                    isMistRedacted: state.isMistRedacted
                )
                Task { @MainActor in
                    if let updated = await controller.performControlCenterAction(
                        .setSlider(nextValue),
                        descriptor: descriptor,
                        size: size
                    ) {
                        statesByControlID[descriptor.id] = updated
                    }
                }
            }

        case .widgetCard:
            let cardCornerRadius: CGFloat = (size == .pill2x1 || size == .bar4x1) ? 32 : 20
            let isYujianMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.quickNoteCard
            let isYuelingMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.calendarAgenda
            let isZhiweiMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.zhiweiLivePulse
            let isLianxingMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.menuBarDrawer
            let isZhiliuMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.flowCard
            let isYishuMistShutter = mistRedacted && descriptor.id == ControlCenterBuiltInID.translateCard
            JadeControlCardContainer(
                cornerRadius: cardCornerRadius,
                isMistRedacted: mistRedacted && !isYujianMistShutter && !isYuelingMistShutter && !isZhiweiMistShutter && !isLianxingMistShutter && !isZhiliuMistShutter && !isYishuMistShutter,
                mistTitle: controller.text("island.action.mist")
            ) {
                if isYujianMistShutter {
                    JadeObsidianNoteDeckView(
                        pluginID: descriptor.pluginID,
                        surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                        model: JadeNoteDeckModel(
                            layout: size == .card2x2 ? .compact1x1 : .wide2x1,
                            status: .mistRedacted,
                            title: descriptor.titleKey,
                            controlCenterTileSize: size
                        ),
                        compactControlCenterCard: true,
                        resolveText: { key in
                            controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                        },
                        onAction: { _ in }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isYuelingMistShutter {
                    JadeObsidianCalendarDeckView(
                        pluginID: descriptor.pluginID,
                        surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                        model: JadeCalendarDeckModel(
                            layout: size == .card2x2 ? .compact1x1 : .wide2x1,
                            status: .mistRedacted,
                            title: descriptor.titleKey,
                            todayDayNumber: "\(Calendar.current.component(.day, from: Date()))",
                            controlCenterTileSize: size
                        ),
                        compactControlCenterCard: true,
                        resolveText: { key in
                            controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                        },
                        onAction: { _ in }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isZhiweiMistShutter {
                    JadeObsidianLivePulseDeckView(
                        pluginID: descriptor.pluginID,
                        surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                        model: JadeLivePulseDeckModel(
                            layout: size == .card2x2 ? .compact1x1 : .wide2x1,
                            status: .mistRedacted,
                            title: descriptor.titleKey,
                            controlCenterTileSize: size
                        ),
                        compactControlCenterCard: true,
                        resolveText: { key in
                            controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                        },
                        onAction: { _ in }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isLianxingMistShutter {
                    JadeObsidianMenuBarDeckView(
                        pluginID: descriptor.pluginID,
                        surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                        model: JadeMenuBarDeckModel(
                            status: .mistRedacted,
                            titleKey: descriptor.titleKey,
                            layout: size == .card2x2 ? .compact1x1 : .wide2x1,
                            controlCenterTileSize: size
                        ),
                        compactControlCenterCard: true,
                        resolveText: { key in
                            controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                        },
                        onAction: { _ in }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isZhiliuMistShutter {
                    JadeObsidianFlowDeckView(
                        pluginID: descriptor.pluginID,
                        surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                        model: JadeFlowDeckModel(
                            layout: size == .card2x2 ? .compact1x1 : .wide2x1,
                            status: .mistRedacted,
                            title: descriptor.titleKey,
                            controlCenterTileSize: size
                        ),
                        compactControlCenterCard: true,
                        resolveText: { key in
                            controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                        },
                        onAction: { _ in }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isYishuMistShutter {
                    JadeObsidianTranslateDeckView(
                        pluginID: descriptor.pluginID,
                        surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                        model: JadeTranslateDeckModel(
                            layout: size == .card2x2 ? .compact1x1 : .wide2x1,
                            status: .mistRedacted,
                            title: descriptor.titleKey,
                            controlCenterTileSize: size
                        ),
                        compactControlCenterCard: true,
                        resolveText: { key in
                            controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                        },
                        onAction: { _ in }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let snapshot = state.cardSnapshot {
                    JadeDeclarativeViewRenderer(
                        pluginID: descriptor.pluginID,
                        surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                        snapshot: snapshot,
                        embedDeckFrame: false,
                        resolveText: { key in
                            controller.localizedPluginText(key, pluginID: descriptor.pluginID)
                        },
                        onAction: { event in
                            Task { @MainActor in
                                if let updated = await controller.performControlCenterAction(
                                    .declarativeEvent(event),
                                    descriptor: descriptor,
                                    size: size
                                ) {
                                    statesByControlID[descriptor.id] = updated
                                    if let deferredActionID = updated.cardSnapshot?.deferredActionID,
                                       !deferredActionID.isEmpty {
                                        let deferredEvent = JadeDeclarativeActionEvent(
                                            pluginID: descriptor.pluginID,
                                            surfaceID: descriptor.linkedIslandWidgetID ?? descriptor.id,
                                            actionID: deferredActionID
                                        )
                                        if let settled = await controller.performControlCenterAction(
                                            .declarativeEvent(deferredEvent),
                                            descriptor: descriptor,
                                            size: size
                                        ) {
                                            statesByControlID[descriptor.id] = settled
                                        }
                                    }
                                }
                            }
                        }
                    )
                    .padding(snapshot.nodes.count == 1 && isSelfFramedDeckNode(snapshot.nodes[0]) ? 0 : 10)
                } else {
                    VStack(spacing: 6) {
                        JadeIcon(name: iconName, size: 22, style: .duoJade, material: resolvedMaterial)
                        Text(title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(JadePalette.secondaryInk)
                            .lineLimit(1)
                    }
                    .padding(10)
                }
            }

        case .toggle, .action, .menuModule:
            let zhiweiToggleKind: ZhiweiControlCenterToggleKind? = {
                guard descriptor.kind == .toggle, !mistRedacted else { return nil }
                switch descriptor.id {
                case ControlCenterBuiltInID.zhiweiMicMute: return .micMute
                case ControlCenterBuiltInID.zhiweiFocusQuiet: return .focusQuiet
                case ControlCenterBuiltInID.zhiweiTimer: return .pomodoro
                default: return nil
                }
            }()
            let lianxingTileKind: LianxingControlCenterTileKind? = {
                guard !mistRedacted else { return nil }
                switch descriptor.id {
                case ControlCenterBuiltInID.menuBarReveal: return .revealIris
                case ControlCenterBuiltInID.menuBarScan: return .scanDial
                default: return nil
                }
            }()
            let systemInstrumentKind: JadeSystemMicroInstrumentKind? = {
                switch descriptor.id {
                case ControlCenterBuiltInID.mistShield: return .mistShield
                case ControlCenterBuiltInID.themeToggle: return .themeToggle
                case ControlCenterBuiltInID.island: return .island
                case ControlCenterBuiltInID.weft: return .weft
                case ControlCenterBuiltInID.openDesk: return .openDesk
                case ControlCenterBuiltInID.workspaceProfile: return .workspaceProfile
                default: return nil
                }
            }()
            let pluginInstrumentKind: JadePluginMicroInstrumentKind? = {
                switch descriptor.id {
                case ControlCenterBuiltInID.captureModule: return .captureAperture
                case ControlCenterBuiltInID.captureScroll: return .captureScroll
                case ControlCenterBuiltInID.captureRecord: return .captureRecord
                case ControlCenterBuiltInID.clipboardModule: return .clipboardLedger
                case ControlCenterBuiltInID.clipboardSkipNext: return .clipboardSkipNext
                case ControlCenterBuiltInID.toolboxOpen: return .toolboxCasket
                case ControlCenterBuiltInID.toolboxOCR: return .toolboxOCR
                default: return nil
                }
            }()
            if let systemInstrumentKind {
                let hasDrillDown = descriptor.kind == .menuModule && !mistRedacted && !isEditing
                JadeSystemControlInstrumentTile(
                    kind: systemInstrumentKind,
                    title: title,
                    subtitle: mistRedacted ? controller.text("island.action.mist") : state.subtitle,
                    iconOverride: state.iconOverride,
                    size: size,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: state.isEnabled && !mistRedacted,
                    action: {
                        if descriptor.dismissesOnTrigger {
                            onDismiss()
                        }
                        Task { @MainActor in
                            if let updated = await controller.performControlCenterAction(
                                .trigger,
                                descriptor: descriptor,
                                size: size
                            ) {
                                statesByControlID[descriptor.id] = updated
                            }
                            refreshGeneration &+= 1
                        }
                    },
                    onDrillDown: hasDrillDown ? { @MainActor in openDrillDown(for: descriptor) } : nil
                )
            } else if let pluginInstrumentKind {
                let hasDrillDown = descriptor.kind == .menuModule && !mistRedacted && !isEditing
                JadePluginControlCenterInstrumentTile(
                    kind: pluginInstrumentKind,
                    title: title,
                    subtitle: mistRedacted ? controller.text("island.action.mist") : state.subtitle,
                    size: size,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: state.isEnabled && !mistRedacted,
                    isMistRedacted: mistRedacted,
                    action: {
                        if descriptor.dismissesOnTrigger {
                            onDismiss()
                        }
                        Task { @MainActor in
                            if let updated = await controller.performControlCenterAction(
                                .trigger,
                                descriptor: descriptor,
                                size: size
                            ) {
                                statesByControlID[descriptor.id] = updated
                            }
                            refreshGeneration &+= 1
                        }
                    },
                    onDrillDown: hasDrillDown ? { @MainActor in openDrillDown(for: descriptor) } : nil
                )
            } else if let zhiweiToggleKind {
                ZhiweiControlCenterToggleTile(
                    kind: zhiweiToggleKind,
                    title: title,
                    subtitle: state.subtitle,
                    size: size,
                    isActive: state.isActive,
                    isEnabled: state.isEnabled,
                    action: {
                        if descriptor.dismissesOnTrigger {
                            onDismiss()
                        }
                        Task { @MainActor in
                            if let updated = await controller.performControlCenterAction(
                                .trigger,
                                descriptor: descriptor,
                                size: size
                            ) {
                                statesByControlID[descriptor.id] = updated
                            }
                        }
                    }
                )
            } else if let lianxingTileKind {
                LianxingControlCenterTile(
                    kind: lianxingTileKind,
                    title: title,
                    subtitle: state.subtitle,
                    size: size,
                    isActive: state.isActive,
                    isEnabled: state.isEnabled,
                    action: {
                        if descriptor.dismissesOnTrigger {
                            onDismiss()
                        }
                        Task { @MainActor in
                            if let updated = await controller.performControlCenterAction(
                                .trigger,
                                descriptor: descriptor,
                                size: size
                            ) {
                                statesByControlID[descriptor.id] = updated
                            }
                        }
                    }
                )
            } else if descriptor.id == ControlCenterBuiltInID.flowQuickRun {
                let hasDrillDown = descriptor.kind == .menuModule && !mistRedacted && !isEditing
                ZhiliuControlCenterTile(
                    title: title,
                    subtitle: mistRedacted ? controller.text("island.action.mist") : state.subtitle,
                    size: size,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: state.isEnabled && !mistRedacted,
                    isMistRedacted: mistRedacted,
                    action: {
                        if descriptor.dismissesOnTrigger {
                            onDismiss()
                        }
                        Task { @MainActor in
                            if let updated = await controller.performControlCenterAction(
                                .trigger,
                                descriptor: descriptor,
                                size: size
                            ) {
                                statesByControlID[descriptor.id] = updated
                            }
                        }
                    },
                    onDrillDown: hasDrillDown ? { @MainActor in openDrillDown(for: descriptor) } : nil
                )
            } else if descriptor.id == ControlCenterBuiltInID.translateQuick {
                let hasDrillDown = descriptor.kind == .menuModule && !mistRedacted && !isEditing
                YishuControlCenterTile(
                    title: title,
                    subtitle: mistRedacted ? controller.text("island.action.mist") : state.subtitle,
                    engineIconName: state.iconOverride ?? descriptor.iconName,
                    size: size,
                    isActive: state.isActive && !mistRedacted,
                    isEnabled: state.isEnabled && !mistRedacted,
                    isMistRedacted: mistRedacted,
                    action: {
                        if descriptor.dismissesOnTrigger {
                            onDismiss()
                        }
                        Task { @MainActor in
                            if let updated = await controller.performControlCenterAction(
                                .trigger,
                                descriptor: descriptor,
                                size: size
                            ) {
                                statesByControlID[descriptor.id] = updated
                            }
                        }
                    },
                    onDrillDown: hasDrillDown ? { @MainActor in openDrillDown(for: descriptor) } : nil
                )
            } else {
                let hasDrillDown = descriptor.kind == .menuModule && !mistRedacted
                let drillHandler: (@MainActor () -> Void)? = hasDrillDown
                    ? { @MainActor in openDrillDown(for: descriptor) }
                    : nil
                JadeControlTileButton(
                    title: title,
                    subtitle: mistRedacted ? controller.text("island.action.mist") : state.subtitle,
                    iconName: iconName,
                    size: size,
                    isActive: state.isActive && !mistRedacted,
                    tintShellWhenActive: descriptor.id == ControlCenterBuiltInID.mistShield,
                    isEnabled: state.isEnabled && !mistRedacted,
                    showsChevron: hasDrillDown && !isEditing,
                    isMistRedacted: mistRedacted,
                    activeMaterial: resolvedMaterial,
                    action: {
                        if descriptor.kind == .menuModule && descriptor.id == ControlCenterBuiltInID.workspaceProfile {
                            openDrillDown(for: descriptor)
                            return
                        }
                        if descriptor.dismissesOnTrigger {
                            onDismiss()
                        }
                        Task { @MainActor in
                            if let updated = await controller.performControlCenterAction(
                                .trigger,
                                descriptor: descriptor,
                                size: size
                            ) {
                                statesByControlID[descriptor.id] = updated
                            }
                            if descriptor.id == ControlCenterBuiltInID.mistShield
                                || descriptor.id == ControlCenterBuiltInID.themeToggle {
                                refreshGeneration &+= 1
                            }
                        }
                    },
                    onDrillDown: drillHandler
                )
            }
        }
    }

    // MARK: - In-Place Dimmed-Backdrop Floating Dropdown Card

    private func inPlaceDropdownCard(for descriptor: ControlCenterControlDescriptor) -> some View {
        let state = statesByControlID[descriptor.id] ?? ControlCenterControlState(controlID: descriptor.id)
        let title = state.titleOverride ?? controller.controlCenterTitle(for: descriptor)
        let iconName = JadeIconName.resolve(state.iconOverride ?? descriptor.iconName, fallback: .plugins)
        let cardShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let needsScroll = state.detailOptions.count > 7

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                JadeIcon(name: iconName, size: 15.5, style: .duoJade, material: accentMaterial)
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                JadeIconButton(
                    icon: .xmark,
                    title: controller.text("controlCenter.back"),
                    size: .small,
                    standAlone: false
                ) {
                    dismissDrillDown()
                }
            }
            .frame(height: 26)

            JadeDivider(opacity: 0.24)

            if state.detailOptions.isEmpty {
                Text(controller.text("controlCenter.empty.title"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .frame(maxWidth: .infinity, minHeight: 52)
            } else if needsScroll {
                JadeScrollViewport {
                    dropdownOptionsStack(for: descriptor, options: state.detailOptions)
                        .padding(.vertical, 1)
                }
                .frame(maxHeight: 248)
            } else {
                dropdownOptionsStack(for: descriptor, options: state.detailOptions)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            JadeInstrumentCeladonShell(
                shape: cardShape,
                palette: .celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency),
                isHighlighted: true,
                showsCornerBolts: true,
                boltDiameter: 5.0,
                rimThickness: 4.4
            )
        }
    }

    private func dropdownOptionsStack(
        for descriptor: ControlCenterControlDescriptor,
        options: [ControlCenterDetailOption]
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(options, id: \.id) { option in
                if option.isDivider {
                    JadeDivider(opacity: 0.20)
                        .padding(.vertical, 3)
                } else if option.isSectionHeader {
                    Text(option.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(JadePalette.muted)
                        .padding(.horizontal, 8)
                        .padding(.top, 4)
                } else {
                    JadeSelectableRow(
                        option.title,
                        selected: option.isSelected,
                        height: 32,
                        radius: 11,
                        fontSize: 12.5,
                        horizontalPadding: 9,
                        action: {
                            guard option.isEnabled else { return }
                            if option.dismissesOnSelect {
                                onDismiss()
                            } else if descriptor.id == ControlCenterBuiltInID.workspaceProfile {
                                dismissDrillDown()
                            }
                            Task { @MainActor in
                                let size = placements.first(where: { $0.controlID == descriptor.id })?.size ?? descriptor.defaultSize
                                if let updated = await controller.performControlCenterAction(
                                    .selectDetailOption(optionID: option.id),
                                    descriptor: descriptor,
                                    size: size
                                ) {
                                    statesByControlID[descriptor.id] = updated
                                }
                                if !option.dismissesOnSelect {
                                    refreshGeneration &+= 1
                                }
                            }
                        },
                        leading: {
                            if let rawIcon = option.iconName, !rawIcon.isEmpty {
                                JadeIcon(
                                    name: JadeIconName.resolve(rawIcon, fallback: .plugins),
                                    size: 14,
                                    style: option.isSelected ? .relief : .duoJade,
                                    material: option.isDestructive ? .cinnabarRed : accentMaterial,
                                    active: option.isSelected
                                )
                            }
                        },
                        trailing: {
                            HStack(spacing: 6) {
                                if let shortcut = option.shortcut, !shortcut.isEmpty {
                                    JadeKeycapBadge(shortcut)
                                }
                                if option.isSelected {
                                    JadeIcon(name: .check, size: 11.5, style: .engraved, material: accentMaterial)
                                }
                            }
                        }
                    )
                    .opacity(option.isEnabled ? 1.0 : 0.48)
                }
            }
        }
    }

    // MARK: - Footer Chrome

    private var footerBar: some View {
        HStack(spacing: 8) {
            if isEditing {
                JadePill(
                    controller.text("controlCenter.edit.reset"),
                    emphasis: .soft,
                    height: 28,
                    horizontalPadding: 11,
                    fontSize: 11.5
                ) {
                    controller.resetControlCenterPreferences()
                }
                Spacer(minLength: 4)
                JadePill(
                    controller.text("controlCenter.edit.done"),
                    emphasis: .prominent,
                    height: 28,
                    horizontalPadding: 14,
                    fontSize: 11.5
                ) {
                    isEditing = false
                }
            } else {
                Spacer(minLength: 4)
                JadePill(
                    controller.text("controlCenter.edit"),
                    emphasis: .soft,
                    height: 28,
                    horizontalPadding: 16,
                    fontSize: 11.5
                ) {
                    isEditing = true
                }
                Spacer(minLength: 4)
            }
        }
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private func openDrillDown(for descriptor: ControlCenterControlDescriptor) {
        if statesByControlID[descriptor.id] == nil {
            let extra = controller.initialControlCenterStates(for: [
                ControlCenterPlacementConfig(
                    controlID: descriptor.id,
                    pluginID: descriptor.pluginID,
                    size: descriptor.defaultSize
                )
            ])
            if let seeded = extra[descriptor.id] {
                statesByControlID[descriptor.id] = seeded
            }
        }
        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
            isEditing = false
            activeDrillDownDescriptor = descriptor
        }
        Task { @MainActor in
            let size = placements.first(where: { $0.controlID == descriptor.id })?.size ?? descriptor.defaultSize
            let fresh = await controller.resolveControlCenterState(for: descriptor, size: size)
            statesByControlID[descriptor.id] = fresh
        }
    }

    private func dismissDrillDown() {
        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
            activeDrillDownDescriptor = nil
        }
    }

    private func clearEditInteractionState() {
        draggedControlID = nil
        dragGrabOffset = .zero
        dragCurrentPointer = .zero
        resizingControlID = nil
        resizeStartPointer = .zero
        resizeStartSize = .zero
        resizePreviewSize = nil
    }

    private func handleTileDragChanged(
        controlID: String,
        placed: ControlCenterPlacedTile,
        startLocation: CGPoint,
        currentLocation: CGPoint
    ) {
        guard isEditing, resizingControlID == nil else { return }
        if draggedControlID != controlID {
            draggedControlID = controlID
            dragGrabOffset = CGSize(
                width: startLocation.x - CGFloat(placed.rect.x),
                height: startLocation.y - CGFloat(placed.rect.y)
            )
        }
        dragCurrentPointer = currentLocation

        let dragCenterX = Double(currentLocation.x - dragGrabOffset.width) + placed.rect.width * 0.5
        let dragCenterY = Double(currentLocation.y - dragGrabOffset.height) + placed.rect.height * 0.5
        if let reorderAction = ControlCenterGridSolver.targetReorderAction(
            for: controlID,
            pointX: dragCenterX,
            pointY: dragCenterY,
            placements: placements
        ) {
            withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
                controller.applyControlCenterReorderAction(
                    reorderAction,
                    for: controlID,
                    persist: false
                )
            }
        }
    }

    private func handleTileDragEnded() {
        guard draggedControlID != nil else { return }
        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
            draggedControlID = nil
            dragGrabOffset = .zero
            dragCurrentPointer = .zero
        }
        controller.persistControlCenterPreferences()
    }

    private func handleTileResizeChanged(
        descriptor: ControlCenterControlDescriptor,
        placed: ControlCenterPlacedTile,
        startLocation: CGPoint,
        currentLocation: CGPoint
    ) {
        guard isEditing, draggedControlID == nil, descriptor.supportedSizes.count > 1 else { return }
        if resizingControlID != descriptor.id {
            resizingControlID = descriptor.id
            resizeStartPointer = startLocation
            resizeStartSize = CGSize(width: CGFloat(placed.rect.width), height: CGFloat(placed.rect.height))
        }
        let dx = currentLocation.x - resizeStartPointer.x
        let dy = currentLocation.y - resizeStartPointer.y
        let rawWidth = max(56, min(CGFloat(ControlCenterGridSolver.gridContentWidth), resizeStartSize.width + dx))
        let rawHeight = max(52, min(180, resizeStartSize.height + dy))
        resizePreviewSize = CGSize(width: rawWidth, height: rawHeight)

        let candidateSize = ControlCenterGridSolver.nearestSupportedSize(
            forWidth: Double(rawWidth),
            height: Double(rawHeight),
            currentSize: placed.placement.size,
            supported: descriptor.supportedSizes
        )
        if candidateSize != placed.placement.size {
            withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
                controller.setControlCenterControlSize(
                    controlID: descriptor.id,
                    size: candidateSize,
                    persist: false
                )
            }
        }
    }

    private func handleTileResizeEnded() {
        guard resizingControlID != nil else { return }
        withAnimation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion)) {
            resizingControlID = nil
            resizeStartPointer = .zero
            resizeStartSize = .zero
            resizePreviewSize = nil
        }
        controller.persistControlCenterPreferences()
    }

    private func refreshVisibleStates() async {
        let catalog = catalogByID
        let currentPlacements = placements
        var targets: [(ControlCenterControlDescriptor, ControlCenterTileSize)] = currentPlacements.compactMap { placement in
            guard let desc = catalog[placement.controlID] else { return nil }
            return (desc, placement.size)
        }
        if let drill = activeDrillDownDescriptor, !targets.contains(where: { $0.0.id == drill.id }) {
            targets.append((drill, drill.defaultSize))
        }
        if isEditing {
            let existingIDs = Set(targets.map(\.0.id))
            for descriptor in controller.availableControlCenterDescriptors where !existingIDs.contains(descriptor.id) {
                targets.append((descriptor, descriptor.defaultSize))
            }
        }
        for (descriptor, size) in targets {
            guard !Task.isCancelled else { return }
            let state = await controller.resolveControlCenterState(for: descriptor, size: size)
            statesByControlID[descriptor.id] = state
        }
    }

    private func syncEscapeInterceptor() {
        let shouldIntercept = activeDrillDownDescriptor != nil || isEditing
        if shouldIntercept {
            JadePopoverPresenter.shared.onEscapeIntercept = {
                if activeDrillDownDescriptor != nil {
                    activeDrillDownDescriptor = nil
                    return true
                }
                if isEditing {
                    isEditing = false
                    return true
                }
                return false
            }
        } else {
            JadePopoverPresenter.shared.onEscapeIntercept = nil
        }
    }

    private func isSelfFramedDeckNode(_ node: JadeDeclarativeNode) -> Bool {
        switch node {
        case .mediaDeck, .noteDeck, .menuBarDeck, .calendarDeck, .weatherDeck, .livePulseDeck, .flowDeck, .translateDeck:
            return true
        default:
            return false
        }
    }
}
