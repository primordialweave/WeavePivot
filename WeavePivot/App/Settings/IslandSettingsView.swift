import SwiftUI
import WeavePluginKit
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

/// Dedicated top-level Weave Island 2.0 customization tab (`ADR-024`):
/// - WYSIWYG top-edge real-notch Live Preview Lock + 120 Hz Ripple / Return-Flight test triggers
/// - Three visual persona cards (`obsidianGlass` / `pureObsidian` / `celadonLustre`) + 3 one-click scenario bundles
/// - Full motion, hover/click/gesture triggers, customizable 3–5 quick tiles, multi-display, notchless & capture stealth controls
struct IslandSettingsView: View {
    let controller: ApplicationController

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private static let quickActionGridColumns: [GridItem] = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        let appearanceState = controller.appearanceState
        let prefs = appearanceState.islandPreferences
        let density = appearanceState.appearancePreferences.density
        let previewMode = controller.islandHost.livePreviewMode

        return VStack(alignment: .leading, spacing: density.sectionSpacing) {
            // MARK: 1. Real-Notch Live Preview Lock
            JadeSectionHeader(controller.text("settings.island.preview.section"), showsRule: true)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    JadeSegmentedControl(
                        titles: IslandLivePreviewMode.allCases.map(previewModeLabel),
                        selection: Binding(
                            get: { IslandLivePreviewMode.allCases.firstIndex(of: previewMode) ?? 0 },
                            set: { idx in
                                guard IslandLivePreviewMode.allCases.indices.contains(idx) else { return }
                                controller.islandHost.setLivePreviewMode(IslandLivePreviewMode.allCases[idx])
                            }
                        ),
                        style: .celadon,
                        height: 30,
                        fontSize: 12.5,
                        maxWidth: 440
                    )
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    JadePill(
                        controller.text("settings.island.preview.testRipple"),
                        icon: .feedbackWave,
                        emphasis: .soft,
                        height: 30
                    ) {
                        controller.islandHost.previewTriggerRipple()
                    }
                    .accessibilityIdentifier("settings.island.preview.ripple")

                    JadePill(
                        controller.text("settings.island.preview.testFlight"),
                        icon: .returnFlight,
                        emphasis: .soft,
                        height: 30
                    ) {
                        controller.islandHost.previewTriggerReturnFlight()
                    }
                    .accessibilityIdentifier("settings.island.preview.flight")

                    JadePill(
                        controller.text("settings.island.preview.testBeam"),
                        icon: .bolt,
                        emphasis: .soft,
                        height: 30
                    ) {
                        controller.islandHost.previewTriggerTaskBeam()
                    }
                    .accessibilityIdentifier("settings.island.preview.beam")

                    Spacer(minLength: 0)

                    if previewMode != .off {
                        JadeTagPill(
                            title: appearanceState.text("settings.island.preview.lockedBadge"),
                            icon: .weaveIsland,
                            material: appearanceState.accentMaterial,
                            emphasis: .soft
                        )
                    }
                }
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 2. Persona & Visual Geometry
            JadeSectionHeader(appearanceState.text("settings.island.persona.section"), showsRule: true)
            VStack(alignment: .leading, spacing: density.rowSpacing + 2) {
                HStack(spacing: 10) {
                    ForEach(IslandSurfaceStyle.allCases) { style in
                        IslandPersonaPreviewCard(
                            style: style,
                            title: surfaceStyleLabel(style),
                            selected: prefs.surfaceStyle == style,
                            accentMaterial: appearanceState.accentMaterial,
                            rimPalette: prefs.rimPalette,
                            translucency: appearanceState.appearancePreferences.surfaceTranslucency,
                            showsFiligree: appearanceState.appearancePreferences.showsFiligree,
                            reduceMotion: reduceMotion,
                            reduceTransparency: reduceTransparency
                        ) {
                            controller.updateIslandPreferences { $0.surfaceStyle = style }
                        }
                    }
                }

                JadeDivider(opacity: 0.22)

                HStack(spacing: 8) {
                    Text(controller.text("settings.island.scenario.label"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink)
                    Spacer(minLength: 8)
                    ForEach(IslandScenarioPreset.allCases) { scenario in
                        JadePill(
                            scenarioLabel(scenario),
                            emphasis: .soft,
                            height: 29
                        ) {
                            controller.applyIslandScenarioPreset(scenario)
                        }
                    }
                }

                JadeDivider(opacity: 0.22)

                SettingsSegmentedRow(
                    title: controller.text("settings.island.companion.mode"),
                    options: IslandCompanionMode.allCases.map(companionModeLabel),
                    selection: Binding(
                        get: { IslandCompanionMode.allCases.firstIndex(of: prefs.companionMode) ?? 0 },
                        set: { idx in
                            guard IslandCompanionMode.allCases.indices.contains(idx) else { return }
                            controller.updateIslandPreferences { $0.companionMode = IslandCompanionMode.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 268
                )

                if prefs.companionMode == .wukong {
                    SettingsSegmentedRow(
                        title: controller.text("settings.island.companion.liveliness"),
                        options: IslandCompanionLiveliness.allCases.map(companionLivelinessLabel),
                        selection: Binding(
                            get: { IslandCompanionLiveliness.allCases.firstIndex(of: prefs.companionLiveliness) ?? 1 },
                            set: { idx in
                                guard IslandCompanionLiveliness.allCases.indices.contains(idx) else { return }
                                controller.updateIslandPreferences {
                                    $0.companionLiveliness = IslandCompanionLiveliness.allCases[idx]
                                }
                            }
                        ),
                        controlMaxWidth: 224
                    )
                }

                JadeDivider(opacity: 0.22)

                SettingsSegmentedRow(
                    title: controller.text("settings.island.sizePreset"),
                    options: IslandSizePreset.allCases.map(sizePresetLabel),
                    selection: Binding(
                        get: { IslandSizePreset.allCases.firstIndex(of: prefs.sizePreset) ?? 1 },
                        set: { idx in
                            guard IslandSizePreset.allCases.indices.contains(idx) else { return }
                            controller.updateIslandPreferences { $0.sizePreset = IslandSizePreset.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )

                SettingsDropdownRow(
                    title: controller.text("settings.weft.goldRimStyle"),
                    selection: Binding(
                        get: { rimStyleLabel(prefs.rimStyle) },
                        set: { selected in
                            let chosen = DormantGoldRimStyle.allCases.first { rimStyleLabel($0) == selected } ?? .pulseOnEvent
                            controller.updateIslandPreferences { $0.rimStyle = chosen }
                        }
                    ),
                    options: DormantGoldRimStyle.allCases.map(rimStyleLabel),
                    controlMaxWidth: 224
                )

                    SettingsSegmentedRow(
                        title: controller.text("settings.island.rimPalette"),
                        options: IslandRimPaletteMode.allCases.map(rimPaletteLabel),
                        selection: Binding(
                            get: { IslandRimPaletteMode.allCases.firstIndex(of: prefs.rimPalette) ?? 0 },
                            set: { idx in
                                guard IslandRimPaletteMode.allCases.indices.contains(idx) else { return }
                                controller.updateIslandPreferences { $0.rimPalette = IslandRimPaletteMode.allCases[idx] }
                            }
                        ),
                        controlMaxWidth: 224
                    )

                    JadeDivider(opacity: 0.22)

                    SettingsSegmentedRow(
                        title: controller.text("settings.appearance.weftCardStyle"),
                        options: WeftCardStyle.allCases.map(weftCardStyleLabel),
                        selection: Binding(
                            get: {
                                WeftCardStyle.allCases.firstIndex(of: appearanceState.appearancePreferences.weftCardStyle) ?? 0
                            },
                            set: { idx in
                                guard WeftCardStyle.allCases.indices.contains(idx) else { return }
                                controller.updateAppearance { $0.weftCardStyle = WeftCardStyle.allCases[idx] }
                            }
                        ),
                        controlMaxWidth: 224
                    )

                    SettingsSegmentedRow(
                        title: controller.text("settings.appearance.weftLayout"),
                        options: WeftLayoutStyle.allCases.map(weftLayoutLabel),
                        selection: Binding(
                            get: {
                                WeftLayoutStyle.allCases.firstIndex(of: appearanceState.appearancePreferences.weftLayoutStyle) ?? 0
                            },
                            set: { idx in
                                guard WeftLayoutStyle.allCases.indices.contains(idx) else { return }
                                controller.updateAppearance { $0.weftLayoutStyle = WeftLayoutStyle.allCases[idx] }
                            }
                        ),
                        controlMaxWidth: 224
                    )

                    SettingsSegmentedRow(
                        title: appearanceState.text("settings.weft.size"),
                        options: WeaveWeftSize.allCases.map(weftSizeLabel),
                        selection: Binding(
                            get: { WeaveWeftSize.allCases.firstIndex(of: appearanceState.weftSize) ?? 1 },
                            set: { idx in
                                guard WeaveWeftSize.allCases.indices.contains(idx) else { return }
                                var updated = controller.currentUserSettings
                                updated.weftSize = WeaveWeftSize.allCases[idx]
                                controller.updateClipboardSettings(updated)
                            }
                        ),
                        controlMaxWidth: 224
                    )
                }
                .padding(density.cardPadding)
                .jadeSurface(.card, radius: 16)

            // MARK: 3. Motion & Interaction Triggers
            JadeSectionHeader(controller.text("settings.island.interaction.section"), showsRule: true)
            VStack(spacing: density.rowSpacing) {
                SettingsDropdownRow(
                    title: controller.text("settings.island.motionStyle"),
                    selection: Binding(
                        get: { motionStyleLabel(prefs.motionStyle) },
                        set: { selected in
                            let chosen = IslandMotionStyle.allCases.first { motionStyleLabel($0) == selected } ?? .fluidSpring
                            controller.updateIslandPreferences { $0.motionStyle = chosen }
                        }
                    ),
                    options: IslandMotionStyle.allCases.map(motionStyleLabel),
                    controlMaxWidth: 224
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.island.hoverAction"),
                    options: IslandHoverAction.allCases.map(hoverActionLabel),
                    selection: Binding(
                        get: { IslandHoverAction.allCases.firstIndex(of: prefs.hoverAction) ?? 0 },
                        set: { idx in
                            guard IslandHoverAction.allCases.indices.contains(idx) else { return }
                            controller.updateIslandPreferences { $0.hoverAction = IslandHoverAction.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 292
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.island.hoverDelay"),
                    options: IslandPreferences.allowedHoverDelayMilliseconds.map(hoverDelayLabel),
                    selection: Binding(
                        get: {
                            IslandPreferences.allowedHoverDelayMilliseconds.firstIndex(of: prefs.hoverDelayMilliseconds) ?? 1
                        },
                        set: { idx in
                            guard IslandPreferences.allowedHoverDelayMilliseconds.indices.contains(idx) else { return }
                            controller.updateIslandPreferences {
                                $0.hoverDelayMilliseconds = IslandPreferences.allowedHoverDelayMilliseconds[idx]
                            }
                        }
                    ),
                    controlMaxWidth: 244
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.island.clickAction"),
                    options: IslandClickAction.allCases.map(clickActionLabel),
                    selection: Binding(
                        get: { IslandClickAction.allCases.firstIndex(of: prefs.clickAction) ?? 0 },
                        set: { idx in
                            guard IslandClickAction.allCases.indices.contains(idx) else { return }
                            controller.updateIslandPreferences { $0.clickAction = IslandClickAction.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.island.sneakPeekStyle"),
                    options: IslandSneakPeekStyle.allCases.map(sneakPeekLabel),
                    selection: Binding(
                        get: { IslandSneakPeekStyle.allCases.firstIndex(of: prefs.sneakPeekStyle) ?? 0 },
                        set: { idx in
                            guard IslandSneakPeekStyle.allCases.indices.contains(idx) else { return }
                            controller.updateIslandPreferences { $0.sneakPeekStyle = IslandSneakPeekStyle.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 268
                )

                JadeDivider(opacity: 0.22)

                SettingsToggleCardRow(
                    title: controller.text("settings.island.verticalSwipe"),
                    isOn: Binding(
                        get: { prefs.verticalSwipeEnabled },
                        set: { enabled in controller.updateIslandPreferences { $0.verticalSwipeEnabled = enabled } }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.island.dragMagnet"),
                    isOn: Binding(
                        get: { prefs.dragMagnetEnabled },
                        set: { enabled in controller.updateIslandPreferences { $0.dragMagnetEnabled = enabled } }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.island.cursorShakePouch"),
                    isOn: Binding(
                        get: { prefs.cursorShakePouchEnabled },
                        set: { enabled in controller.updateIslandPreferences { $0.cursorShakePouchEnabled = enabled } }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.island.returnFlight"),
                    isOn: Binding(
                        get: { prefs.returnFlightEnabled },
                        set: { enabled in controller.updateIslandPreferences { $0.returnFlightEnabled = enabled } }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.island.jadeRipple"),
                    isOn: Binding(
                        get: { prefs.jadeRippleEnabled },
                        set: { enabled in controller.updateIslandPreferences { $0.jadeRippleEnabled = enabled } }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.island.cursorSpecular"),
                    isOn: Binding(
                        get: { prefs.cursorSpecularEnabled },
                        set: { enabled in controller.updateIslandPreferences { $0.cursorSpecularEnabled = enabled } }
                    )
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.island.haptics"),
                    isOn: Binding(
                        get: { prefs.hapticsEnabled },
                        set: { enabled in controller.updateIslandPreferences { $0.hapticsEnabled = enabled } }
                    )
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 4. Quick Tiles & Compartments
            JadeSectionHeader(controller.text("settings.island.modules.section"), showsRule: true)
            VStack(alignment: .leading, spacing: density.rowSpacing + 2) {
                SettingsSegmentedRow(
                    title: controller.text("settings.island.defaultCompartment"),
                    options: IslandCompartment.allCases.map(compartmentLabel),
                    selection: Binding(
                        get: { IslandCompartment.allCases.firstIndex(of: prefs.defaultCompartment) ?? 0 },
                        set: { idx in
                            guard IslandCompartment.allCases.indices.contains(idx) else { return }
                            let chosen = IslandCompartment.allCases[idx]
                            controller.updateIslandPreferences { next in
                                if !next.enabledCompartments.contains(chosen) {
                                    next.enabledCompartments.append(chosen)
                                }
                                next.defaultCompartment = chosen
                            }
                        }
                    ),
                    controlMaxWidth: 236
                )

                SettingsToggleCardRow(
                    title: controller.text("settings.island.dormantLiveWings"),
                    isOn: Binding(
                        get: { prefs.showsDormantLiveWings },
                        set: { enabled in controller.updateIslandPreferences { $0.showsDormantLiveWings = enabled } }
                    )
                )

                JadeDivider(opacity: 0.22)

                HStack {
                    Text(controller.text("settings.island.quickActions"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink)
                    Spacer(minLength: 8)
                    JadeTagPill(
                        title: "\(prefs.quickActionIDs.count) / \(IslandPreferences.maxQuickActions)",
                        material: controller.accentMaterial,
                        emphasis: .soft
                    )
                }

                // Active ordered quick actions bar with single-click left/right reorder arrows.
                HStack(spacing: 6) {
                    ForEach(Array(prefs.quickActionIDs.enumerated()), id: \.element.id) { index, action in
                        activeQuickActionPill(
                            action: action,
                            index: index,
                            total: prefs.quickActionIDs.count
                        )
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .jadeSurface(.inset, radius: 12)

                // Full 9-action toggle picker grid (enforces 3–5 bounds).
                LazyVGrid(columns: Self.quickActionGridColumns, spacing: 8) {
                    ForEach(IslandQuickActionID.allCases) { action in
                        let isSelected = prefs.quickActionIDs.contains(action)
                        let canToggle = isSelected
                            ? prefs.quickActionIDs.count > IslandPreferences.minQuickActions
                            : prefs.quickActionIDs.count < IslandPreferences.maxQuickActions
                        Button {
                            toggleQuickAction(action)
                        } label: {
                            HStack(spacing: 7) {
                                JadeIcon(
                                    name: action.jadeIcon,
                                    size: 16,
                                    style: isSelected ? .relief : .duoJade,
                                    useSemanticMaterial: true
                                )
                                Text(controller.text(action.titleKey))
                                    .font(JadeTypography.caption)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                if isSelected {
                                    JadeIcon(name: .check, size: 12, style: .engraved)
                                }
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .jadeSurface(.inset, radius: 10, selected: isSelected)
                            .opacity(canToggle || isSelected ? 1.0 : 0.48)
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.97))
                        .disabled(!canToggle && !isSelected)
                        .jadeHoverTrigger()
                        .accessibilityLabel(controller.text(action.titleKey))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }

                JadeDivider(opacity: 0.22)

                islandPluginWidgetsEditor(prefs: prefs)
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            // MARK: 5. Multi-Display, Notchless & Capture Privacy
            JadeSectionHeader(controller.text("settings.island.displayPrivacy.section"), showsRule: true)
            VStack(spacing: density.rowSpacing) {
                SettingsDropdownRow(
                    title: controller.text("settings.island.displayPolicy"),
                    selection: Binding(
                        get: { displayPolicyLabel(prefs.displayPolicy) },
                        set: { selected in
                            let chosen = IslandDisplayPolicy.allCases.first { displayPolicyLabel($0) == selected } ?? .followActivePointer
                            controller.updateIslandPreferences { $0.displayPolicy = chosen }
                        }
                    ),
                    options: IslandDisplayPolicy.allCases.map(displayPolicyLabel),
                    controlMaxWidth: 224
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.island.detachedStyle"),
                    options: DetachedIslandStyle.allCases.map(detachedStyleLabel),
                    selection: Binding(
                        get: { DetachedIslandStyle.allCases.firstIndex(of: prefs.detachedStyle) ?? 0 },
                        set: { idx in
                            guard DetachedIslandStyle.allCases.indices.contains(idx) else { return }
                            controller.updateIslandPreferences { $0.detachedStyle = DetachedIslandStyle.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 272
                )

                SettingsSegmentedRow(
                    title: controller.text("settings.appearance.detachedPosition"),
                    options: DetachedCapsulePosition.allCases.map(detachedPositionLabel),
                    selection: Binding(
                        get: { DetachedCapsulePosition.allCases.firstIndex(of: prefs.detachedPosition) ?? 1 },
                        set: { idx in
                            guard DetachedCapsulePosition.allCases.indices.contains(idx) else { return }
                            controller.updateIslandPreferences { $0.detachedPosition = DetachedCapsulePosition.allCases[idx] }
                        }
                    ),
                    controlMaxWidth: 236
                )

                SettingsDropdownRow(
                    title: controller.text("settings.island.fullScreenPolicy"),
                    selection: Binding(
                        get: { fullScreenPolicyLabel(prefs.fullScreenPolicy) },
                        set: { selected in
                            let chosen = IslandFullScreenPolicy.allCases.first { fullScreenPolicyLabel($0) == selected } ?? .suppressHoverKeepHotkey
                            controller.updateIslandPreferences { $0.fullScreenPolicy = chosen }
                        }
                    ),
                    options: IslandFullScreenPolicy.allCases.map(fullScreenPolicyLabel),
                    controlMaxWidth: 224
                )

                JadeDivider(opacity: 0.22)

                SettingsToggleCardRow(
                    title: controller.text("settings.island.hideInCapture"),
                    isOn: Binding(
                        get: { prefs.hideInScreenCaptureAndSharing },
                        set: { enabled in controller.updateIslandPreferences { $0.hideInScreenCaptureAndSharing = enabled } }
                    )
                )
            }
            .padding(density.cardPadding)
            .jadeSurface(.card, radius: 16)

            HStack {
                Spacer(minLength: 0)
                JadePill(
                    controller.text("settings.appearance.resetDefaults"),
                    icon: .refresh,
                    emphasis: .soft,
                    height: 34
                ) {
                    controller.resetIslandPreferencesToDefaults()
                }
                .accessibilityIdentifier("settings.island.reset")
            }
            .padding(.top, 2)
        }
        .onJadeWarmTabActiveChange { active in
            if !active && controller.islandHost.livePreviewMode != .off {
                controller.islandHost.setLivePreviewMode(.off)
            }
        }
        .onDisappear {
            if controller.islandHost.livePreviewMode != .off {
                controller.islandHost.setLivePreviewMode(.off)
            }
        }
    }

    // MARK: - Quick Actions Reorder Controls

    private func activeQuickActionPill(action: IslandQuickActionID, index: Int, total: Int) -> some View {
        HStack(spacing: 4) {
            if index > 0 {
                Button {
                    moveQuickAction(from: index, to: index - 1)
                } label: {
                    JadeIcon(
                        name: .arrowLeft,
                        size: 10,
                        style: .engraved,
                        monochromeColor: JadePalette.secondaryInk
                    )
                    .frame(width: 16, height: 16)
                }
                .buttonStyle(JadePressableStyle(scale: 0.9))
                .accessibilityLabel(controller.text("settings.island.quickAction.moveLeft"))
            }

            JadeIcon(name: action.jadeIcon, size: 13, style: .duoJade, useSemanticMaterial: true)
            Text(controller.text(action.titleKey))
                .font(JadeTypography.micro)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(1)

            if index < total - 1 {
                Button {
                    moveQuickAction(from: index, to: index + 1)
                } label: {
                    JadeIcon(
                        name: .arrowRight,
                        size: 10,
                        style: .engraved,
                        monochromeColor: JadePalette.secondaryInk
                    )
                    .frame(width: 16, height: 16)
                }
                .buttonStyle(JadePressableStyle(scale: 0.9))
                .accessibilityLabel(controller.text("settings.island.quickAction.moveRight"))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 29)
        .jadeSurface(.card, radius: 9, selected: true)
    }

    private func toggleQuickAction(_ action: IslandQuickActionID) {
        controller.updateIslandPreferences { prefs in
            if let existing = prefs.quickActionIDs.firstIndex(of: action) {
                guard prefs.quickActionIDs.count > IslandPreferences.minQuickActions else { return }
                prefs.quickActionIDs.remove(at: existing)
            } else {
                guard prefs.quickActionIDs.count < IslandPreferences.maxQuickActions else { return }
                prefs.quickActionIDs.append(action)
            }
        }
    }

    private func moveQuickAction(from source: Int, to destination: Int) {
        controller.updateIslandPreferences { prefs in
            guard prefs.quickActionIDs.indices.contains(source),
                  prefs.quickActionIDs.indices.contains(destination),
                  source != destination else { return }
            let item = prefs.quickActionIDs.remove(at: source)
            prefs.quickActionIDs.insert(item, at: destination)
        }
    }

    // MARK: - Modular Island Plugin Widgets Editor (`ADR-025`)

    @ViewBuilder
    private func islandPluginWidgetsEditor(prefs: IslandPreferences) -> some View {
        let descriptors = controller.islandHost.registeredIslandWidgets
        let activeCount = prefs.widgetPlacements.filter(\.enabled).count
        let hubSolution = controller.islandHost.hubBentoSolution
        let deckSolution = controller.islandHost.bentoDeckSolution
        let capacityLabel = deckSolution.occupiedCells > 0
            ? String(format: controller.text("settings.island.widgets.capacityFormat"), deckSolution.occupiedCells)
            : "\(activeCount) / \(descriptors.count)"

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(controller.text("settings.island.widgets.title"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 8)
                JadePill(
                    controller.text("island.v4.settings.customizeOnIsland"),
                    icon: .componentBlock,
                    emphasis: .soft,
                    height: 27
                ) {
                    controller.islandHost.setLivePreviewMode(.expanded)
                    controller.islandHost.selectCompartment(.hub)
                    controller.islandHost.setBentoEditing(true)
                }
                JadeTagPill(
                    title: capacityLabel,
                    material: deckSolution.overflowSlotIDs.isEmpty ? controller.appearanceState.accentMaterial : .amberHoney,
                    emphasis: .soft
                )
            }

            if descriptors.isEmpty {
                HStack(spacing: 8) {
                    JadeIcon(name: .plugins, size: 15, style: .engraved, monochromeColor: JadePalette.muted)
                    Text(controller.text("settings.island.widgets.empty"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                .jadeSurface(.inset, radius: 10)
            } else {
                VStack(spacing: 8) {
                    ForEach(descriptors) { desc in
                        let placement = resolvedPlacement(for: desc, in: prefs)
                        let isOverflow = hubSolution.overflowWidgetIDs.contains(desc.id)
                        islandWidgetConfigRow(desc: desc, placement: placement, isHubOverflow: isOverflow)
                    }
                }
            }
        }
    }

    private func islandWidgetConfigRow(
        desc: IslandWidgetDescriptor,
        placement: IslandWidgetPlacementConfig,
        isHubOverflow: Bool
    ) -> some View {
        let icon = JadeIconName.resolve(desc.iconName, fallback: .plugins)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                JadeIcon(name: icon, size: 16, style: placement.enabled ? .relief : .duoJade, useSemanticMaterial: true)
                Text(controller.localizedPluginText(desc.displayNameKey, pluginID: desc.pluginID))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                if isHubOverflow {
                    JadeTagPill(
                        title: controller.text("settings.island.widgets.hubOverflow"),
                        material: .amberHoney,
                        emphasis: .soft
                    )
                }
                Spacer(minLength: 8)
                Toggle(controller.localizedPluginText(desc.displayNameKey, pluginID: desc.pluginID), isOn: Binding(
                    get: { placement.enabled },
                    set: { enabled in
                        updateWidgetPlacement(for: desc) { item in
                            item.enabled = enabled
                            if enabled && !item.showInHub && !item.showAsCompartment {
                                item.showInHub = desc.placement.allowsHubGrid
                                item.showAsCompartment = !item.showInHub && desc.placement.allowsDedicatedCompartment
                            }
                        }
                    }
                ))
                .toggleStyle(.jadeSwitch)
                .labelsHidden()
            }

            if placement.enabled {
                HStack(spacing: 6) {
                    if desc.placement.allowsHubGrid {
                        JadePill(
                            controller.text("settings.island.widgets.modeHub"),
                            icon: placement.showInHub ? .check : nil,
                            selected: placement.showInHub,
                            emphasis: placement.showInHub ? .prominent : .soft,
                            height: 26,
                            horizontalPadding: 9
                        ) {
                            updateWidgetPlacement(for: desc) { item in
                                let next = !item.showInHub
                                if next || item.showAsCompartment {
                                    item.showInHub = next
                                }
                            }
                        }
                        .accessibilityIdentifier("settings.island.widget.\(desc.id).hub")
                    }

                    if desc.placement.allowsDedicatedCompartment {
                        JadePill(
                            controller.text("settings.island.widgets.modeCompartment"),
                            icon: placement.showAsCompartment ? .check : nil,
                            selected: placement.showAsCompartment,
                            emphasis: placement.showAsCompartment ? .prominent : .soft,
                            height: 26,
                            horizontalPadding: 9
                        ) {
                            updateWidgetPlacement(for: desc) { item in
                                let next = !item.showAsCompartment
                                if next || item.showInHub {
                                    item.showAsCompartment = next
                                }
                            }
                        }
                        .accessibilityIdentifier("settings.island.widget.\(desc.id).compartment")
                    }

                    Spacer(minLength: 4)

                    if placement.showInHub && desc.supportedSizes.count > 1 {
                        HStack(spacing: 4) {
                            ForEach(desc.supportedSizes) { size in
                                JadePill(
                                    widgetSizeShortLabel(size),
                                    selected: placement.size == size,
                                    emphasis: placement.size == size ? .prominent : .soft,
                                    height: 24,
                                    horizontalPadding: 7
                                ) {
                                    updateWidgetPlacement(for: desc) { item in
                                        item.size = size
                                    }
                                }
                                .accessibilityIdentifier("settings.island.widget.\(desc.id).size.\(size.rawValue)")
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .jadeSurface(.inset, radius: 11, selected: placement.enabled)
    }

    private func resolvedPlacement(
        for desc: IslandWidgetDescriptor,
        in prefs: IslandPreferences
    ) -> IslandWidgetPlacementConfig {
        if let existing = prefs.widgetPlacements.first(where: { $0.widgetID == desc.id }) {
            return existing
        }
        return IslandWidgetPlacementConfig(
            widgetID: desc.id,
            pluginID: desc.pluginID,
            enabled: false,
            size: desc.defaultSize,
            showInHub: desc.placement.allowsHubGrid,
            showAsCompartment: !desc.placement.allowsHubGrid && desc.placement.allowsDedicatedCompartment
        )
    }

    private func updateWidgetPlacement(
        for desc: IslandWidgetDescriptor,
        mutate: @escaping (inout IslandWidgetPlacementConfig) -> Void
    ) {
        controller.updateIslandPreferences { prefs in
            if let idx = prefs.widgetPlacements.firstIndex(where: { $0.widgetID == desc.id }) {
                mutate(&prefs.widgetPlacements[idx])
            } else {
                var created = IslandWidgetPlacementConfig(
                    widgetID: desc.id,
                    pluginID: desc.pluginID,
                    enabled: false,
                    size: desc.defaultSize,
                    showInHub: desc.placement.allowsHubGrid,
                    showAsCompartment: !desc.placement.allowsHubGrid && desc.placement.allowsDedicatedCompartment
                )
                mutate(&created)
                prefs.widgetPlacements.append(created)
            }
        }
    }

    private func widgetSizeShortLabel(_ size: IslandWidgetSize) -> String {
        switch size {
        case .small1x1: "1×1"
        case .wide2x1: "2×1"
        case .tall1x2: "1×2"
        case .canvas2x2: "2×2"
        }
    }

    // MARK: - Localized Labels

    private func previewModeLabel(_ mode: IslandLivePreviewMode) -> String {
        switch mode {
        case .off: controller.text("settings.island.preview.off")
        case .dormantRim: controller.text("settings.island.preview.dormantRim")
        case .compact: controller.text("settings.island.preview.compact")
        case .expanded: controller.text("settings.island.preview.expanded")
        case .dropDock: controller.text("settings.island.preview.dropDock")
        case .sneakPeek: controller.text("settings.island.preview.sneakPeek")
        }
    }

    private func surfaceStyleLabel(_ style: IslandSurfaceStyle) -> String {
        switch style {
        case .obsidianGlass: controller.text("settings.island.surface.obsidianGlass")
        case .pureObsidian: controller.text("settings.island.surface.pureObsidian")
        case .celadonLustre: controller.text("settings.island.surface.celadonLustre")
        }
    }

    private func scenarioLabel(_ preset: IslandScenarioPreset) -> String {
        switch preset {
        case .minimalFocus: controller.text("settings.island.scenario.minimalFocus")
        case .warmJade: controller.text("settings.island.scenario.warmJade")
        case .powerCollector: controller.text("settings.island.scenario.powerCollector")
        }
    }

    private func companionModeLabel(_ mode: IslandCompanionMode) -> String {
        switch mode {
        case .wukong: controller.text("settings.island.companion.wukong")
        case .goldenZen: controller.text("settings.island.companion.goldenZen")
        case .classic: controller.text("settings.island.companion.classic")
        }
    }

    private func companionLivelinessLabel(_ liveliness: IslandCompanionLiveliness) -> String {
        switch liveliness {
        case .serene: controller.text("settings.island.companion.serene")
        case .lively: controller.text("settings.island.companion.lively")
        case .playful: controller.text("settings.island.companion.playful")
        }
    }

    private func sizePresetLabel(_ preset: IslandSizePreset) -> String {
        switch preset {
        case .compact: controller.text("settings.island.size.compact")
        case .standard: controller.text("settings.island.size.standard")
        case .spacious: controller.text("settings.island.size.spacious")
        }
    }

    private func rimStyleLabel(_ style: DormantGoldRimStyle) -> String {
        switch style {
        case .pulseOnEvent: controller.text("settings.weft.goldRim.pulse")
        case .ambientFlow: controller.text("settings.weft.goldRim.ambient")
        case .hidden: controller.text("settings.weft.goldRim.hidden")
        }
    }

    private func rimPaletteLabel(_ mode: IslandRimPaletteMode) -> String {
        switch mode {
        case .goldenWeft: controller.text("settings.island.rimPalette.goldenWeft")
        case .followAccent: controller.text("settings.island.rimPalette.followAccent")
        }
    }

    private func weftCardStyleLabel(_ style: WeftCardStyle) -> String {
        switch style {
        case .artifact: controller.text("settings.appearance.weftCardStyle.artifact")
        case .classic: controller.text("settings.appearance.weftCardStyle.classic")
        }
    }

    private func weftLayoutLabel(_ layout: WeftLayoutStyle) -> String {
        switch layout {
        case .catenary: controller.text("settings.appearance.weftLayout.catenary")
        case .flat: controller.text("settings.appearance.weftLayout.flat")
        }
    }

    private func weftSizeLabel(_ size: WeaveWeftSize) -> String {
        switch size {
        case .small: controller.text("settings.weft.size.small")
        case .medium: controller.text("settings.weft.size.medium")
        case .large: controller.text("settings.weft.size.large")
        }
    }

    private func motionStyleLabel(_ style: IslandMotionStyle) -> String {
        switch style {
        case .fluidSpring: controller.text("settings.island.motion.fluidSpring")
        case .snappy: controller.text("settings.island.motion.snappy")
        case .inkCalm: controller.text("settings.island.motion.inkCalm")
        case .followSystem: controller.text("settings.island.motion.followSystem")
        }
    }

    private func hoverActionLabel(_ action: IslandHoverAction) -> String {
        switch action {
        case .revealWeft: controller.text("settings.island.hover.revealWeft")
        case .peekIsland: controller.text("settings.island.hover.peekIsland")
        case .rimShimmerOnly: controller.text("settings.island.hover.rimShimmerOnly")
        }
    }

    private func hoverDelayLabel(_ ms: Int) -> String {
        switch ms {
        case ..<130: controller.text("settings.island.hoverDelay.fast")
        case 130...210: controller.text("settings.island.hoverDelay.standard")
        default: controller.text("settings.island.hoverDelay.safe")
        }
    }

    private func clickActionLabel(_ action: IslandClickAction) -> String {
        switch action {
        case .openCompact: controller.text("settings.island.click.openCompact")
        case .openExpanded: controller.text("settings.island.click.openExpanded")
        }
    }

    private func sneakPeekLabel(_ style: IslandSneakPeekStyle) -> String {
        switch style {
        case .slimTag: controller.text("settings.island.sneakPeek.slimTag")
        case .inlineWings: controller.text("settings.island.sneakPeek.inlineWings")
        case .off: controller.text("settings.island.sneakPeek.off")
        }
    }

    private func compartmentLabel(_ compartment: IslandCompartment) -> String {
        switch compartment {
        case .hub: controller.text("island.compartment.hub")
        case .shelf: controller.text("island.compartment.shelf")
        case .activity: controller.text("island.compartment.activity")
        }
    }

    private func displayPolicyLabel(_ policy: IslandDisplayPolicy) -> String {
        switch policy {
        case .followActivePointer: controller.text("settings.island.display.followPointer")
        case .builtInNotchOnly: controller.text("settings.island.display.builtInOnly")
        case .primaryDisplayOnly: controller.text("settings.island.display.primaryOnly")
        }
    }

    private func detachedStyleLabel(_ style: DetachedIslandStyle) -> String {
        switch style {
        case .floatingPill: controller.text("settings.island.detachedStyle.floatingPill")
        case .autoHideThread: controller.text("settings.island.detachedStyle.autoHideThread")
        case .topDockedNotch: controller.text("settings.island.detachedStyle.topDockedNotch")
        }
    }

    private func detachedPositionLabel(_ position: DetachedCapsulePosition) -> String {
        switch position {
        case .leading: controller.text("settings.appearance.detachedPosition.leading")
        case .center: controller.text("settings.appearance.detachedPosition.center")
        case .trailing: controller.text("settings.appearance.detachedPosition.trailing")
        }
    }

    private func fullScreenPolicyLabel(_ policy: IslandFullScreenPolicy) -> String {
        switch policy {
        case .suppressHoverKeepHotkey: controller.text("settings.island.fullScreen.suppressHover")
        case .hideCompletely: controller.text("settings.island.fullScreen.hideCompletely")
        case .keepActive: controller.text("settings.island.fullScreen.keepActive")
        }
    }
}

/// Visual miniature top-edge notch card showcasing each of the three Weave Island 2.0 personas.
private struct IslandPersonaPreviewCard: View {
    let style: IslandSurfaceStyle
    let title: String
    let selected: Bool
    let accentMaterial: JadeMaterial
    let rimPalette: IslandRimPaletteMode
    let translucency: SurfaceTranslucencyLevel
    let showsFiligree: Bool
    let reduceMotion: Bool
    let reduceTransparency: Bool
    let action: () -> Void

    var body: some View {
        let optics = IslandAccentOptics.resolve(for: .amberHoney)
        let champagne = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
        let warmGold = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
        let miniShape = NotchIslandShape(
            midX: 74,
            width: 118,
            height: 50,
            earRadius: 7,
            bottomRadius: 14,
            isNotchFused: true
        )

        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .top) {
                    // Warm obsidian-dusk & champagne-sunlight backdrop so black-gold glass refraction,
                    // opaque pure obsidian, and gilded lustre read clearly at thumbnail scale.
                    LinearGradient(
                        colors: [
                            Color(red: 0.24, green: 0.21, blue: 0.18),
                            Color(red: 0.13, green: 0.12, blue: 0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    RadialGradient(
                        colors: [
                            champagne.opacity(0.62),
                            warmGold.opacity(0.28),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.66),
                        startRadius: 6,
                        endRadius: 64
                    )

                    // Simulated menu bar strip + top-anchored miniature Black-Gold Weave Island.
                    Rectangle()
                        .fill(Color.white.opacity(0.14))
                        .frame(height: 11)

                    ZStack(alignment: .topLeading) {
                        IslandObsidianSurface(
                            shape: miniShape,
                            bloomAmount: 0,
                            safeAreaTop: 8,
                            canvasHeight: 70,
                            showSheen: true,
                            surfaceStyle: style,
                            translucency: translucency,
                            showsFiligree: showsFiligree,
                            cursorSpecularX: style == .pureObsidian ? nil : 0.62,
                            showDormantGoldRim: false,
                            rimPalette: rimPalette,
                            reduceMotion: reduceMotion,
                            reduceTransparency: reduceTransparency,
                            accentColor: optics.body,
                            accentHighlightColor: optics.crown
                        )
                        // Mini resident Wukong golden visor on left + camera cutout + top-right icons + Bento tiles.
                        VStack(spacing: 5) {
                            HStack(spacing: 4) {
                                Capsule(style: .continuous)
                                    .fill(LinearGradient(colors: [champagne, warmGold], startPoint: .top, endPoint: .bottom))
                                    .frame(width: 9, height: 4.5)
                                Spacer(minLength: 2)
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(style == .pureObsidian ? 0.14 : 0.22))
                                    .frame(width: 22, height: 3)
                                Spacer(minLength: 2)
                                HStack(spacing: 2) {
                                    Circle().fill(warmGold.opacity(0.85)).frame(width: 4, height: 4)
                                    Circle().fill(Color.white.opacity(0.32)).frame(width: 4, height: 4)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 3)

                            HStack(spacing: 4) {
                                ForEach(0..<3, id: \.self) { idx in
                                    let tileFill: Color = {
                                        switch style {
                                        case .pureObsidian:
                                            return idx == 0 ? Color.white.opacity(0.12) : Color.white.opacity(0.06)
                                        case .obsidianGlass:
                                            return idx == 0 ? warmGold.opacity(0.26) : Color.white.opacity(0.09)
                                        case .celadonLustre:
                                            return idx == 0 ? champagne.opacity(0.36) : warmGold.opacity(0.18)
                                        }
                                    }()
                                    let tileBorder: Color = {
                                        switch style {
                                        case .pureObsidian:
                                            return Color.white.opacity(idx == 0 ? 0.22 : 0.10)
                                        case .obsidianGlass:
                                            return idx == 0 ? champagne.opacity(0.58) : warmGold.opacity(0.20)
                                        case .celadonLustre:
                                            return idx == 0 ? champagne.opacity(0.88) : champagne.opacity(0.38)
                                        }
                                    }()
                                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                        .fill(tileFill)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                                .strokeBorder(tileBorder, lineWidth: 0.6)
                                        )
                                        .frame(width: 30, height: 21)
                                }
                            }
                        }
                        .frame(width: 118, height: 50, alignment: .top)
                        .offset(x: 74 - 59, y: 0)
                        .clipShape(miniShape)
                    }
                    .frame(width: 148, height: 70, alignment: .topLeading)
                }
                .frame(height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if selected {
                        JadeCheckBadge(selected: true, size: 18)
                            .padding(5)
                    }
                }

                Text(title)
                    .font(JadeTypography.caption.weight(selected ? .semibold : .medium))
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .jadeSurface(.inset, radius: 13, selected: selected)
        }
        .buttonStyle(JadePressableStyle(scale: 0.98))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
