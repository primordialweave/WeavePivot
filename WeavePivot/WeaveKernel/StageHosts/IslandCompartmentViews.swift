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
        HStack(spacing: 0) {
            leftWingContent
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)

            if exclusionWidth > 0 {
                Spacer()
                    .frame(width: exclusionWidth + 10)
            }

            rightWingContent
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 14)
        }
        .frame(height: max(28, layout.safeAreaTop))
    }

    @ViewBuilder
    private var leftWingContent: some View {
        if showLiveDormantWings {
            HStack(spacing: 5) {
                if host.mistEnabled {
                    JadeIcon(name: .mistVeil, size: 12, style: .engraved, monochromeColor: optics.crown)
                } else if host.pasteQueueActive {
                    JadeIcon(name: .brand, size: 12, style: .engraved, monochromeColor: optics.crown)
                    Text("\(host.pasteQueueCount)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.92))
                        .contentTransition(.numericText())
                } else if host.context.activeTasks == 0, let wing = host.activeWidgetLiveWing {
                    let wingAccent = wing.priority >= 20 ? JadeMaterial.amberHoney.spec.crown : optics.crown
                    JadeIcon(
                        name: JadeIconName.resolve(wing.iconName, fallback: .plugins),
                        size: 12,
                        style: .engraved,
                        monochromeColor: wingAccent
                    )
                    if layout.mode == .detachedCapsule, let label = wing.leftLabel, !label.isEmpty {
                        Text(label)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.90))
                            .lineLimit(1)
                    }
                } else {
                    JadeIcon(name: .brand, size: 12, style: .engraved, monochromeColor: optics.crown)
                }
            }
        } else if state == .expanded {
            IslandCompartmentSwitcher(
                host: host,
                optics: optics,
                reduceMotion: reduceMotion,
                namespace: compartmentNamespace
            )
        } else if state == .result {
            let destKey: String = {
                switch host.latestResultPreview?.destination {
                case .weft: return "island.result.hungToWeft"
                case .flow: return "island.result.flowStarted"
                case .desk, .none: return "island.result.collected"
                }
            }()
            HStack(spacing: 5) {
                JadeIcon(name: .checkCircle, size: 12, style: .engraved, monochromeColor: optics.crown)
                if host.context.resultPresentation == .expandedActionStrip || host.context.resultPresentation == .inlineWings {
                    Text(host.text(destKey))
                        .font(JadeTypography.islandCompact.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                        .lineLimit(1)
                }
            }
        } else if state == .awake && host.context.isDragMagnetActive {
            HStack(spacing: 5) {
                JadeIcon(name: .desk, size: 12, style: .engraved, monochromeColor: optics.crown)
                Text(host.text("island.drop.deskZone"))
                    .font(JadeTypography.islandCompact.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(host.context.hoveredDropZone == .desk ? 0.96 : 0.72))
                    .lineLimit(1)
            }
        } else if let claim = host.wingResult.activeLeft, state != .error {
            HStack(spacing: 5) {
                JadeIcon(
                    name: JadeIconName.resolve(claim.symbolName, fallback: .plugins),
                    size: 12,
                    style: .engraved,
                    monochromeColor: optics.crown
                )
                Text(claim.label)
                    .font(JadeTypography.islandCompact)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
            }
        } else if state == .error {
            HStack(spacing: 5) {
                JadeIcon(name: .errorCircle, size: 12, style: .engraved, monochromeColor: JadeMaterial.cinnabarRed.spec.crown)
                Text(host.text("app.name"))
                    .font(JadeTypography.islandCompact.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 5) {
                JadeIcon(name: .brand, size: 13, style: .engraved, monochromeColor: optics.crown)
                if state == .compact {
                    Text(host.text("app.name"))
                        .font(JadeTypography.islandCompact.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var rightWingContent: some View {
        if showLiveDormantWings {
            HStack(spacing: 5) {
                if host.context.activeTasks > 0 {
                    Circle()
                        .fill(optics.crown)
                        .frame(width: 5, height: 5)
                    Text("\(host.context.activeTasks)")
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(optics.crown)
                        .contentTransition(.numericText())
                } else if host.pasteQueueActive {
                    JadeIcon(name: .queue, size: 11, style: .engraved, monochromeColor: JadeMaterial.amberHoney.spec.crown)
                } else if !host.mistEnabled, let wing = host.activeWidgetLiveWing {
                    let wingAccent = wing.priority >= 20 ? JadeMaterial.amberHoney.spec.crown : optics.crown
                    if let rightLabel = wing.rightLabel, !rightLabel.isEmpty {
                        Text(rightLabel)
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(wingAccent)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    } else {
                        Circle()
                            .fill(wingAccent)
                            .frame(width: 5, height: 5)
                    }
                }
            }
        } else if state == .awake && host.context.isDragMagnetActive {
            HStack(spacing: 5) {
                Text(host.text("island.drop.weftZone"))
                    .font(JadeTypography.islandCompact.weight(.semibold))
                    .foregroundStyle(
                        host.context.hoveredDropZone == .weft
                            ? Color(red: 245.0 / 255.0, green: 214.0 / 255.0, blue: 146.0 / 255.0)
                            : Color.white.opacity(0.68)
                    )
                    .lineLimit(1)
                JadeIcon(
                    name: .goldenWeft,
                    size: 12,
                    style: .engraved,
                    monochromeColor: Color(red: 235.0 / 255.0, green: 196.0 / 255.0, blue: 114.0 / 255.0)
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
                    .font(JadeTypography.islandCompact.weight(.medium))
                    .foregroundStyle(optics.crown)
                    .lineLimit(1)
            } else {
                Circle()
                    .fill(optics.crown)
                    .frame(width: 6, height: 6)
            }
        } else if state == .expanded || state == .compact {
            HStack(spacing: 5) {
                if host.context.activeTasks > 0 {
                    Button {
                        host.selectCompartment(.activity)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(optics.crown)
                                .frame(width: 5, height: 5)
                            Text("\(host.context.activeTasks)")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(optics.crown)
                                .contentTransition(.numericText())
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 20)
                        .background(optics.body.opacity(0.22), in: Capsule())
                        .overlay(Capsule().strokeBorder(optics.crown.opacity(0.35), lineWidth: 0.6))
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("island.compartment.activity"), icon: .activityPulse)
                    .accessibilityLabel("\(host.text("island.compartment.activity")), \(host.context.activeTasks)")
                }

                if state == .compact {
                    Button {
                        host.selectCompartment(.hub)
                    } label: {
                        JadeIcon(name: .expand, size: 11, style: .engraved, monochromeColor: Color.white.opacity(0.82))
                            .frame(width: 20, height: 20)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("island.compartment.hub"), icon: .expand)
                    .accessibilityLabel(host.text("island.compartment.hub"))
                }

                Button {
                    host.triggerShortcut(.toggleMist)
                } label: {
                    JadeIcon(
                        name: .mistVeil,
                        size: 11,
                        style: .engraved,
                        monochromeColor: host.mistEnabled ? optics.crown : Color.white.opacity(0.72)
                    )
                    .frame(width: 20, height: 20)
                    .background(
                        host.mistEnabled ? optics.body.opacity(0.28) : Color.white.opacity(0.08),
                        in: Circle()
                    )
                    .overlay(
                        Circle().strokeBorder(
                            host.mistEnabled ? optics.crown.opacity(0.45) : Color.white.opacity(0.08),
                            lineWidth: 0.6
                        )
                    )
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .focusEffectDisabled()
                .jadeTooltip(host.text("island.action.mist"), icon: .mistVeil, shortcut: host.shortcutHint(for: .toggleMist))
                .accessibilityLabel(host.text("island.action.mist"))

                if state == .expanded {
                    Button {
                        host.openSettingsFromIsland()
                    } label: {
                        JadeIcon(name: .settings, size: 11, style: .engraved, monochromeColor: Color.white.opacity(0.76))
                            .frame(width: 20, height: 20)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("settings.title"), icon: .settings, shortcut: "⌘,")
                    .accessibilityLabel(host.text("settings.title"))
                }
            }
        } else if let claim = host.wingResult.activeRight, state != .error {
            HStack(spacing: 5) {
                Text(claim.label)
                    .font(JadeTypography.islandCompactDigits)
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                JadeIcon(
                    name: JadeIconName.resolve(claim.symbolName, fallback: .plugins),
                    size: 11,
                    style: .engraved,
                    monochromeColor: optics.crown
                )
            }
        } else if state == .awake {
            Circle()
                .fill(optics.crown)
                .frame(width: 6, height: 6)
        }
    }
}

// MARK: - Matched-Geometry Jade Pearl Compartment Switcher (Pure Icon Beads — Never Crowds Notch Wing)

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
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 2.5, height: 2.5)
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
            .padding(2)
            .background(Color.white.opacity(0.06), in: Capsule(style: .circular))
            .overlay(
                Capsule(style: .circular).strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.14), Color.white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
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
            HStack(spacing: 3) {
                JadeIcon(
                    name: icon,
                    size: 11,
                    style: .engraved,
                    monochromeColor: active ? optics.crown : Color.white.opacity(0.62)
                )
                if showsDot {
                    Circle()
                        .fill(optics.crown)
                        .frame(width: 4.5, height: 4.5)
                }
            }
            .padding(.horizontal, active ? 9 : 6.5)
            .frame(height: 20)
            .background {
                if active {
                    Capsule(style: .circular)
                        .fill(
                            LinearGradient(
                                colors: [optics.crown.opacity(0.32), optics.body.opacity(0.20)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            Capsule(style: .circular)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [optics.crown.opacity(0.66), optics.body.opacity(0.34)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.8
                                )
                        )
                        .matchedGeometryEffect(id: "island.compartment.bead", in: namespace)
                }
            }
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focusEffectDisabled()
        .jadeTooltip(title, icon: icon)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func icon(for compartment: IslandCompartment) -> JadeIconName {
        switch compartment {
        case .hub: .brand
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
        HStack(spacing: 7) {
            HStack(spacing: 7) {
                JadeIcon(
                    name: .search,
                    size: 13,
                    style: .engraved,
                    monochromeColor: host.context.holdsKey ? optics.crown : Color.white.opacity(0.56)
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
                .frame(height: 18)

                if !host.queryText.isEmpty {
                    Button {
                        host.queryText = ""
                    } label: {
                        JadeIcon(name: .xmark, size: 10, style: .engraved, monochromeColor: Color.white.opacity(0.75))
                            .frame(width: 17, height: 17)
                            .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.92))
                    .focusEffectDisabled()
                    .accessibilityLabel(host.text("component.search.clear"))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background {
                IslandObsidianSlotBackground(
                    accentColor: optics.body,
                    accentHighlight: optics.crown,
                    isHighlighted: host.context.holdsKey && !host.queryText.isEmpty,
                    isCapsule: true
                )
            }

            if state == .compact {
                HStack(spacing: 5) {
                    compactIconButton(
                        icon: .clipboard,
                        title: host.text("island.action.clipboard"),
                        shortcut: host.shortcutHint(for: .showClipboard)
                    ) {
                        host.triggerShortcut(.showClipboard)
                    }
                    compactIconButton(
                        icon: .capture,
                        title: host.text("island.action.capture"),
                        shortcut: host.shortcutHint(for: .captureRegion)
                    ) {
                        host.triggerShortcut(.captureRegion)
                    }
                    compactIconButton(
                        icon: .desk,
                        title: host.text("island.action.desk"),
                        shortcut: host.shortcutHint(for: .openHub),
                        prominent: true
                    ) {
                        host.triggerShortcut(.openHub)
                    }
                }
            }
        }
    }

    private func compactIconButton(
        icon: JadeIconName,
        title: String,
        shortcut: String?,
        prominent: Bool = false,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: 13,
                style: .engraved,
                monochromeColor: prominent ? optics.buttonForeground : Color.white.opacity(0.90)
            )
            .frame(width: 28, height: 28)
            .background(
                prominent
                    ? AnyShapeStyle(LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom))
                    : AnyShapeStyle(Color.white.opacity(0.08)),
                in: Circle()
            )
            .overlay(
                Circle().strokeBorder(
                    prominent ? Color.white.opacity(0.28) : Color.white.opacity(0.11),
                    lineWidth: 0.75
                )
            )
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focusEffectDisabled()
        .jadeTooltip(title, icon: icon, shortcut: shortcut)
        .accessibilityLabel(title)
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
