import AppKit
import SwiftUI
import WeavePluginKit
import WeaveServices
import WeaveDesignSystem

// MARK: - Top Collar Wings (Protected Around Hardware Camera Cutout)

struct IslandWingHeaderView: View {
    @Bindable var host: IslandStageHost
    let layout: IslandLayout
    let state: IslandDisplayState
    let showLiveDormantWings: Bool
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let compartmentNamespace: Namespace.ID

    var body: some View {
        let exclusionWidth = layout.cameraExclusionRect?.width ?? 0
        let collarHeight = max(32, layout.safeAreaTop)
        HStack(spacing: 0) {
            leftWingContent
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, state == .dormant ? 10 : 14)

            if exclusionWidth > 0 {
                Spacer()
                    .frame(width: exclusionWidth + 10)
            }

            rightWingContent
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, state == .dormant ? 10 : 14)
        }
        .frame(height: collarHeight)
    }

    private var showsLeftWukong: Bool {
        host.islandPreferences.companionMode.showsWukongCharacter || host.isHoveringDormantIsland || host.context.pointerInside
    }

    @ViewBuilder
    private var leftWingContent: some View {
        if state == .awake && host.context.isDragMagnetActive {
            HStack(spacing: 6) {
                if showsLeftWukong {
                    WukongCollarSlotSpacer()
                } else {
                    JadeIcon(name: .desk, size: 18, style: .duoJade, material: .obsidianGold, active: true)
                }
                Text(host.text("island.drop.deskZone"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(host.context.hoveredDropZone == .desk ? 0.96 : 0.74))
                    .lineLimit(1)
            }
        } else if showLiveDormantWings {
            HStack(spacing: 6) {
                if showsLeftWukong {
                    WukongCollarSlotSpacer()
                }
                if host.mistEnabled {
                    JadeIcon(name: .mistVeil, size: 17.5, style: .duoJade, material: .obsidianGold, active: true)
                } else if host.pasteQueueActive {
                    if !showsLeftWukong {
                        JadeIcon(name: .brand, size: 18, style: .duoJade, material: .obsidianGold)
                    }
                    Text("\(host.pasteQueueCount)")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.94))
                        .contentTransition(.numericText())
                } else if host.context.activeTasks == 0, let wing = host.activeWidgetLiveWing {
                    JadeIcon(
                        name: JadeIconName.resolve(wing.iconName, fallback: .plugins),
                        size: 17.5,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: wing.priority >= 20
                    )
                    if layout.mode == .detachedCapsule, let label = wing.leftLabel, !label.isEmpty {
                        Text(label)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .lineLimit(1)
                    }
                } else if !showsLeftWukong {
                    JadeIcon(name: .brand, size: 18, style: .duoJade, material: .obsidianGold)
                }
            }
        } else if state == .expanded || state == .compact || state == .dormant || state == .awake {
            HStack(spacing: 6) {
                if showsLeftWukong {
                    WukongCollarSlotSpacer()
                } else {
                    JadeIcon(name: .brand, size: 18.5, style: .duoJade, material: .obsidianGold)
                }
                if host.mistEnabled {
                    JadeIcon(name: .mistVeil, size: 17, style: .duoJade, material: .obsidianGold, active: true)
                } else if let claim = host.wingResult.activeLeft, state == .awake {
                    Text(claim.label)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(1)
                }
            }
        } else if state == .result {
            let destKey: String = {
                switch host.latestResultPreview?.destination {
                case .weft: return "island.result.hungToWeft"
                case .flow: return "island.result.flowStarted"
                case .desk, .none: return "island.result.collected"
                }
            }()
            HStack(spacing: 6) {
                if showsLeftWukong {
                    WukongCollarSlotSpacer()
                } else {
                    JadeIcon(name: .checkCircle, size: 18, style: .duoJade, material: .obsidianGold, active: true)
                }
                if host.context.resultPresentation == .expandedActionStrip || host.context.resultPresentation == .inlineWings {
                    Text(host.text(destKey))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.95))
                        .lineLimit(1)
                }
            }
        } else if state == .error {
            HStack(spacing: 6) {
                JadeIcon(name: .errorCircle, size: 18, style: .duoJade, material: .cinnabarRed, active: true)
                Text(host.text("app.name"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var rightWingContent: some View {
        if showLiveDormantWings {
            HStack(spacing: 7) {
                if host.context.activeTasks > 0 {
                    Circle()
                        .fill(optics.crown)
                        .frame(width: 6, height: 6)
                    Text("\(host.context.activeTasks)")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(optics.crown)
                        .contentTransition(.numericText())
                } else if host.pasteQueueActive {
                    JadeIcon(name: .queue, size: 17.5, style: .duoJade, material: .obsidianGold, active: true)
                } else if !host.mistEnabled, let wing = host.activeWidgetLiveWing {
                    let wingAccent = wing.priority >= 20 ? ObsidianGoldPalette.champagne : optics.crown
                    if let rightLabel = wing.rightLabel, !rightLabel.isEmpty {
                        Text(rightLabel)
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundStyle(wingAccent)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    } else {
                        Circle()
                            .fill(wingAccent)
                            .frame(width: 6, height: 6)
                    }
                }
                if host.context.pointerInside {
                    JadeIcon(name: .expand, size: 18.5, style: .duoJade, material: .obsidianGold, active: true)
                        .frame(width: 26, height: 26)
                        .transition(.scale(scale: 0.82).combined(with: .opacity))
                }
            }
        } else if state == .dormant {
            HStack(spacing: 7) {
                if host.isHoveringDormantIsland {
                    JadeIcon(
                        name: .goldenWeft,
                        size: 19,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: host.isWeftVisible
                    )
                    .frame(width: 26, height: 26)

                    JadeIcon(
                        name: .expand,
                        size: 18.5,
                        style: .duoJade,
                        material: .obsidianGold
                    )
                    .frame(width: 26, height: 26)
                } else {
                    Circle()
                        .fill(optics.crown.opacity(0.75))
                        .frame(width: 5.5, height: 5.5)
                        .padding(.trailing, 4)
                }
            }
            .animation(WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion), value: host.isHoveringDormantIsland)
            .animation(WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion), value: host.isWeftVisible)
        } else if state == .awake && host.context.isDragMagnetActive {
            HStack(spacing: 6) {
                Text(host.text("island.drop.weftZone"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(
                        host.context.hoveredDropZone == .weft
                            ? ObsidianGoldPalette.champagne
                            : Color.white.opacity(0.68)
                    )
                    .lineLimit(1)
                JadeIcon(
                    name: .goldenWeft,
                    size: 18.5,
                    style: .duoJade,
                    material: .obsidianGold,
                    active: host.context.hoveredDropZone == .weft
                )
            }
        } else if state == .result {
            if host.context.resultPresentation == .expandedActionStrip {
                IslandResultOpenButton(host: host, optics: optics)
            } else if host.context.resultPresentation == .inlineWings {
                let summary = host.mistEnabled
                    ? MistShieldMask.fixedPlaceholder
                    : (host.context.resultSummary ?? host.text("island.result.collected"))
                Text(summary)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(optics.crown)
                    .lineLimit(1)
            } else {
                Circle()
                    .fill(optics.crown)
                    .frame(width: 6.5, height: 6.5)
            }
        } else if state == .expanded || state == .compact {
            HStack(spacing: 8) {
                if state == .expanded {
                    IslandCompartmentSwitcher(
                        host: host,
                        optics: optics,
                        reduceMotion: reduceMotion,
                        namespace: compartmentNamespace
                    )
                }
                IslandTopCollarUtilityCluster(
                    host: host,
                    state: state,
                    optics: optics
                )
            }
        } else if let claim = host.wingResult.activeRight, state != .error {
            HStack(spacing: 5) {
                Text(claim.label)
                    .font(JadeTypography.islandCompactDigits)
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                JadeIcon(
                    name: JadeIconName.resolve(claim.symbolName, fallback: .plugins),
                    size: 17.5,
                    style: .duoJade,
                    material: .obsidianGold
                )
            }
        } else if state == .awake {
            HStack(spacing: 7) {
                JadeIcon(name: .search, size: 18.5, style: .duoJade, material: .obsidianGold)
                    .frame(width: 26, height: 26)
                JadeIcon(name: .expand, size: 18.5, style: .duoJade, material: .obsidianGold, active: true)
                    .frame(width: 26, height: 26)
            }
        }
    }
}

// MARK: - Backgroundless Enlarged Sculpted Jade Icon Button (`ADR-030` V4.5)

struct IslandBareJadeIconButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let icon: JadeIconName
    let title: String
    var shortcut: String? = nil
    var iconSize: CGFloat = 19
    var hitSize: CGFloat = 28
    var material: JadeMaterial = .obsidianGold
    var isActive: Bool = false
    let action: @MainActor () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottom) {
                JadeIcon(
                    name: icon,
                    size: iconSize,
                    style: .duoJade,
                    material: material,
                    active: isActive || isHovered
                )
                .scaleEffect(isHovered && !reduceMotion ? 1.09 : 1.0)
                .opacity(isActive || isHovered ? 1.0 : 0.88)
                .frame(width: hitSize, height: hitSize)

                if isActive {
                    Capsule(style: .circular)
                        .fill(ObsidianGoldPalette.champagne)
                        .frame(width: 8, height: 2)
                        .offset(y: 0.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.91))
        .focusEffectDisabled()
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .jadeTooltip(title, icon: icon, shortcut: shortcut)
        .accessibilityLabel(title)
    }
}

// MARK: - Top Collar Backgroundless Utility Cluster (`⌕` Search / `✦` Customize / `⚙` Settings)

struct IslandTopCollarUtilityCluster: View {
    @Bindable var host: IslandStageHost
    let state: IslandDisplayState
    let optics: IslandAccentOptics

    var body: some View {
        HStack(spacing: 4) {
            if state == .compact {
                IslandBareJadeIconButton(
                    icon: .expand,
                    title: host.text("island.compartment.hub"),
                    iconSize: 19.5,
                    hitSize: 28,
                    isActive: false
                ) {
                    host.selectCompartment(.hub)
                }
            } else if state == .expanded {
                IslandBareJadeIconButton(
                    icon: .search,
                    title: host.text("island.search.placeholder"),
                    shortcut: "⌘F",
                    iconSize: 19,
                    hitSize: 28,
                    isActive: host.isExpandedSearchRevealed || !host.queryText.isEmpty
                ) {
                    host.toggleExpandedSearch()
                }

                if host.context.activePluginCompartmentID == nil && host.context.activeCompartment == .hub {
                    IslandBareJadeIconButton(
                        icon: .componentBlock,
                        title: host.text("island.v4.drawer.title"),
                        iconSize: 19,
                        hitSize: 28,
                        isActive: host.isBentoEditing
                    ) {
                        host.toggleBentoEditing()
                    }
                }

                IslandBareJadeIconButton(
                    icon: .settings,
                    title: host.text("settings.title"),
                    shortcut: "⌘,",
                    iconSize: 19,
                    hitSize: 28,
                    isActive: false
                ) {
                    host.openSettingsFromIsland()
                }
            }
        }
    }
}

// MARK: - Matched-Geometry Black-Gold Jade Compartment Switcher (Bare Enlarged Icons + Jade Lozenge)

struct IslandCompartmentSwitcher: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let namespace: Namespace.ID

    var body: some View {
        let compartments = host.availableCompartments
        let pluginCompartments = host.activePluginCompartmentDescriptors
        let totalTabs = compartments.count + pluginCompartments.count
        let activeTabID = host.context.activePluginCompartmentID ?? host.context.activeCompartment.rawValue
        if totalTabs > 1 {
            HStack(spacing: 3) {
                ForEach(compartments) { compartment in
                    let active = host.context.activePluginCompartmentID == nil
                        && host.context.activeCompartment == compartment
                    compartmentBeadButton(
                        title: host.text(titleKey(for: compartment)),
                        icon: icon(for: compartment),
                        active: active,
                        showsDot: compartment == .activity && host.shouldShowActivityBadge && !active
                    ) {
                        host.selectCompartment(compartment)
                    }
                }

                if !pluginCompartments.isEmpty {
                    Circle()
                        .fill(ObsidianGoldPalette.champagne.opacity(0.32))
                        .frame(width: 3, height: 3)
                        .padding(.horizontal, 1)

                    ForEach(pluginCompartments) { desc in
                        let active = host.context.activePluginCompartmentID == desc.id
                        let resolvedIcon = JadeIconName.resolve(desc.iconName, fallback: .plugins)
                        compartmentBeadButton(
                            title: host.text(desc.displayNameKey, pluginID: desc.pluginID),
                            icon: resolvedIcon,
                            active: active,
                            showsDot: false
                        ) {
                            host.selectPluginCompartment(desc.id)
                        }
                    }
                }
            }
            .animation(
                IslandMotion.compartmentSwitch(reduceMotion: reduceMotion, style: host.islandPreferences.motionStyle),
                value: activeTabID
            )
        }
    }

    private func compartmentBeadButton(
        title: String,
        icon: JadeIconName,
        active: Bool,
        showsDot: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                JadeIcon(
                    name: icon,
                    size: 18,
                    style: .duoJade,
                    material: .obsidianGold,
                    active: active
                )
                .opacity(active ? 1.0 : 0.78)
                if showsDot {
                    Circle()
                        .fill(optics.crown)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, active ? 9.5 : 7)
            .frame(height: 26)
            .background {
                if active {
                    JadeSelectionLozenge(
                        radius: 13,
                        material: .obsidianGold
                    )
                    .matchedGeometryEffect(id: "island.compartment.bead", in: namespace)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.93))
        .focusEffectDisabled()
        .jadeTooltip(title, icon: icon)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func icon(for compartment: IslandCompartment) -> JadeIconName {
        switch compartment {
        case .hub: .grid
        case .shelf: .islandShelf
        case .activity: .activityPulse
        }
    }

    private func titleKey(for compartment: IslandCompartment) -> String {
        switch compartment {
        case .hub: "island.compartment.hub"
        case .shelf: "island.compartment.shelf"
        case .activity: "island.compartment.activity"
        }
    }
}

// MARK: - Persistent Single-Instance Compact / Expanded Search Bar

struct IslandCompactSearchBarView: View {
    @Bindable var host: IslandStageHost
    let state: IslandDisplayState
    let optics: IslandAccentOptics

    private var accentNSColor: NSColor {
        NSColor(optics.crown)
    }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: .search,
                    size: 17,
                    style: .duoJade,
                    material: .obsidianGold,
                    active: host.context.holdsKey
                )

                IslandSearchTextField(
                    placeholder: host.text("island.search.placeholder"),
                    text: $host.queryText,
                    focusToken: host.focusToken,
                    shouldHoldFocus: host.context.holdsKey && (state == .compact || state == .expanded),
                    accentColor: accentNSColor,
                    onMoveSelection: { delta in host.moveSearchSelection(delta: delta) },
                    onSubmit: { host.submitCurrentSearchSelection() },
                    onEscape: { _ = host.handleEscape() }
                )
                .frame(height: 20)

                if !host.queryText.isEmpty {
                    Button {
                        host.queryText = ""
                    } label: {
                        JadeIcon(
                            name: .xmark,
                            size: 15,
                            style: .duoJade,
                            material: .obsidianGold,
                            active: true
                        )
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.90))
                    .focusEffectDisabled()
                    .accessibilityLabel(host.text("component.search.clear"))
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .jadeSurface(.inset, radius: 16, selected: host.context.holdsKey && !host.queryText.isEmpty)

            if state == .compact {
                HStack(spacing: 4) {
                    IslandBareJadeIconButton(
                        icon: .clipboard,
                        title: host.text("island.action.clipboard"),
                        shortcut: host.shortcutHint(for: .showClipboard),
                        iconSize: 21,
                        hitSize: 30
                    ) {
                        host.triggerShortcut(.showClipboard)
                    }
                    IslandBareJadeIconButton(
                        icon: .capture,
                        title: host.text("island.action.capture"),
                        shortcut: host.shortcutHint(for: .captureRegion),
                        iconSize: 21,
                        hitSize: 30
                    ) {
                        host.triggerShortcut(.captureRegion)
                    }
                    IslandBareJadeIconButton(
                        icon: .desk,
                        title: host.text("island.action.desk"),
                        shortcut: host.shortcutHint(for: .openHub),
                        iconSize: 21.5,
                        hitSize: 30,
                        isActive: true
                    ) {
                        host.triggerShortcut(.openHub)
                    }
                }
            }
        }
    }
}

// MARK: - Dual-Zone Magnetic Jade Pool Drop Dock (SIG-05 + ADR-023 Flow Slots)

struct IslandDropDockView: View {
    @Bindable var host: IslandStageHost
    let layout: IslandLayout
    let optics: IslandAccentOptics
    let reduceMotion: Bool

    var body: some View {
        let deskActive = host.context.hoveredDropZone == .desk
            || (host.context.isDropHovered && host.context.hoveredDropZone == nil)
        let weftActive = host.context.hoveredDropZone == .weft
        let anyPoolActive = deskActive || weftActive || {
            if case .flow = host.context.hoveredDropZone { return true }
            return false
        }()
        let goldAccent = Color(red: 235.0 / 255.0, green: 196.0 / 255.0, blue: 114.0 / 255.0)
        let flowSlots = host.pinnedDropFlows

        GeometryReader { geo in
            let spacing: CGFloat = 8
            let topPad: CGFloat = layout.mode == .notchFused ? 4 : 8
            let bottomPad: CGFloat = 10
            let flowStripHeight: CGFloat = flowSlots.isEmpty ? 0 : 36
            let flowStripGap: CGFloat = flowSlots.isEmpty ? 0 : 8
            let usableWidth = max(120, geo.size.width - 28 - spacing)
            let cardHeight = max(56, geo.size.height - topPad - bottomPad - flowStripHeight - flowStripGap)
            let deskWidth = usableWidth * 0.60
            let weftWidth = usableWidth - deskWidth

            VStack(spacing: flowStripGap) {
                HStack(spacing: spacing) {
                    magneticPoolCard(
                        title: host.text("island.drop.deskZone"),
                        icon: .desk,
                        accent: optics.crown,
                        bodyTint: optics.body,
                        isActive: deskActive,
                        isYielding: anyPoolActive && !deskActive
                    )
                    .frame(width: deskWidth, height: cardHeight)

                    magneticPoolCard(
                        title: host.text("island.drop.weftZone"),
                        icon: .goldenWeft,
                        accent: goldAccent,
                        bodyTint: Color(red: 196.0 / 255.0, green: 140.0 / 255.0, blue: 48.0 / 255.0),
                        isActive: weftActive,
                        isYielding: anyPoolActive && !weftActive
                    )
                    .frame(width: weftWidth, height: cardHeight)
                }

                if !flowSlots.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(flowSlots) { slot in
                            let isActive = host.context.hoveredDropZone == .flow(slot.id)
                            flowDropSlotPill(slot: slot, isActive: isActive, isYielding: anyPoolActive && !isActive)
                        }
                    }
                    .frame(height: flowStripHeight)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, topPad)
            .padding(.bottom, bottomPad)
        }
    }

    private func magneticPoolCard(
        title: String,
        icon: JadeIconName,
        accent: Color,
        bodyTint: Color,
        isActive: Bool,
        isYielding: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(spacing: 6) {
            JadeIcon(
                name: icon,
                size: 20,
                style: .engraved,
                monochromeColor: isActive ? accent : Color.white.opacity(0.76)
            )
            .scaleEffect(isActive && !reduceMotion ? 1.08 : 1.0)

            Text(title)
                .font(JadeTypography.islandCompact.weight(.semibold))
                .foregroundStyle(Color.white.opacity(isActive ? 0.98 : 0.72))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            shape.fill(
                LinearGradient(
                    colors: isActive
                        ? [accent.opacity(0.26), bodyTint.opacity(0.14)]
                        : [Color.white.opacity(0.07), Color.white.opacity(0.03)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        )
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isActive
                        ? [accent.opacity(0.90), bodyTint.opacity(0.45)]
                        : [Color.white.opacity(0.18), Color.white.opacity(0.06)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: isActive ? 1.35 : 0.85
            )
        )
        .opacity(isYielding ? 0.68 : 1.0)
        .scaleEffect(isActive && !reduceMotion ? 1.018 : 1.0)
        .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isActive)
    }

    private func flowDropSlotPill(slot: IslandDropFlowSlot, isActive: Bool, isYielding: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let icon = JadeIconName.resolve(slot.iconName, fallback: .flow)
        return HStack(spacing: 5) {
            JadeIcon(
                name: icon,
                size: 13,
                style: .engraved,
                monochromeColor: isActive ? optics.crown : Color.white.opacity(0.76)
            )
            Text(host.mistEnabled ? MistShieldMask.fixedPlaceholder : slot.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(isActive ? 0.96 : 0.78))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            shape.fill(isActive ? optics.crown.opacity(0.24) : Color.white.opacity(0.06))
        )
        .overlay(
            shape.strokeBorder(
                isActive ? optics.crown.opacity(0.88) : Color.white.opacity(0.14),
                lineWidth: isActive ? 1.25 : 0.8
            )
        )
        .opacity(isYielding ? 0.70 : 1.0)
        .scaleEffect(isActive && !reduceMotion ? 1.02 : 1.0)
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isActive)
    }
}
