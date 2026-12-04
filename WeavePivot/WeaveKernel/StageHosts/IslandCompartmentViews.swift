import AppKit
import SwiftUI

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
                        .font(WeaveTypography.compactLabel.font.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                        .lineLimit(1)
                }
            }
        } else if state == .awake && host.context.isDragMagnetActive {
            HStack(spacing: 5) {
                JadeIcon(name: .desk, size: 12, style: .engraved, monochromeColor: optics.crown)
                Text(host.text("island.drop.deskZone"))
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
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
                    .font(WeaveTypography.compactLabel.font)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
            }
        } else if state == .error {
            HStack(spacing: 5) {
                JadeIcon(name: .errorCircle, size: 12, style: .engraved, monochromeColor: JadeMaterial.cinnabarRed.spec.crown)
                Text(host.text("app.name"))
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 5) {
                JadeIcon(name: .brand, size: 13, style: .engraved, monochromeColor: optics.crown)
                if state == .compact {
                    Text(host.text("app.name"))
                        .font(WeaveTypography.compactLabel.font.weight(.semibold))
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
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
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
                    .font(WeaveTypography.compactLabel.font.weight(.medium))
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
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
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
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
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
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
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
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("settings.title"), icon: .settings, shortcut: "⌘,")
                    .accessibilityLabel(host.text("settings.title"))
                }
            }
        } else if let claim = host.wingResult.activeRight, state != .error {
            HStack(spacing: 5) {
                Text(claim.label)
                    .font(WeaveTypography.compactLabel.monospacedDigitFont)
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
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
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
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.92))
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
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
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
                .font(WeaveTypography.compactLabel.font.weight(.semibold))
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

// MARK: - Compartment 1: Hub (Launchpad + Mini Recent Shelf)

extension IslandQuickActionID {
    /// Dedicated, unique Liquid-Glass Jade icon per quick action (`JUI-15`).
    var jadeIcon: JadeIconName {
        switch self {
        case .clipboard: .clipboard
        case .captureRegion: .capture
        case .captureScroll: .scrollCapture
        case .captureQuickRecord: .screenRecord
        case .pasteToDesk: .saveToDesk
        case .openHub: .desk
        case .toggleMist: .mistVeil
        case .openToolbox: .toolbox
        case .pinnedFlow: .flow
        }
    }

    var titleKey: String {
        switch self {
        case .clipboard: "island.action.clipboard"
        case .captureRegion: "island.action.capture"
        case .captureScroll: "capture.scroll.short"
        case .captureQuickRecord: "capture.record.startShort"
        case .pasteToDesk: "desk.action.pasteToDesk"
        case .openHub: "island.action.desk"
        case .toggleMist: "island.action.mist"
        case .openToolbox: "toolbox.sidebar.title"
        case .pinnedFlow: "flow.sidebar.title"
        }
    }

    var shortcutAction: GlobalShortcutAction? {
        switch self {
        case .clipboard: .showClipboard
        case .captureRegion: .captureRegion
        case .captureScroll: .captureScrolling
        case .captureQuickRecord: .captureQuickRecord
        case .pasteToDesk: nil
        case .openHub: .openHub
        case .toggleMist: .toggleMist
        case .openToolbox: nil
        case .pinnedFlow: nil
        }
    }
}

// MARK: - Compartment 1: Hub (Quick Actions + Elastic Modular Plugin Bento Grid, ADR-025)

struct IslandHubCompartmentView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        let actions = host.islandPreferences.quickActionIDs
        let bento = host.hubBentoSolution
        VStack(spacing: 8) {
            HStack(spacing: actions.count >= 5 ? 5 : 7) {
                ForEach(actions) { actionID in
                    IslandActionTile(
                        title: host.text(actionID.titleKey),
                        jadeIcon: actionID.jadeIcon,
                        shortcutHint: actionID.shortcutAction.flatMap { host.shortcutHint(for: $0) },
                        badgeText: badgeText(for: actionID)
                    ) {
                        host.executeQuickAction(actionID)
                    }
                }
            }

            if !bento.isEmpty {
                IslandHubBentoGridView(
                    host: host,
                    solution: bento,
                    optics: optics
                )
            }
        }
        .padding(.horizontal, 12)
    }

    private func badgeText(for actionID: IslandQuickActionID) -> String? {
        switch actionID {
        case .clipboard:
            return host.clipboardTotalCount > 0 ? "\(host.clipboardTotalCount)" : nil
        case .openHub:
            return host.deskTotalCount > 0 ? "\(host.deskTotalCount)" : nil
        default:
            return nil
        }
    }
}

/// iPhone-inspired 2D horizontal Bento widget grid hosted inside the Hub compartment (`ADR-025`).
/// Strict max height = `2` rows, max width = `4` columns (up to 4 width-2 widgets side-by-side, zero vertical scroll).
private struct IslandHubBentoGridView: View {
    @Bindable var host: IslandStageHost
    let solution: IslandBentoGridSolution
    let optics: IslandAccentOptics

    var body: some View {
        IslandBento2DGridLayout(
            placements: solution.placements,
            columns: solution.columnBudget,
            rows: max(1, solution.usedRows),
            unitRowHeight: CGFloat(IslandBentoGridSolver.unitCellHeight),
            colSpacing: CGFloat(IslandBentoGridSolver.columnSpacing),
            rowSpacing: CGFloat(IslandBentoGridSolver.rowSpacing)
        ) {
            ForEach(solution.placements) { placed in
                let cardHeight = CGFloat(placed.rowSpan) * CGFloat(IslandBentoGridSolver.unitCellHeight)
                    + CGFloat(max(0, placed.rowSpan - 1)) * CGFloat(IslandBentoGridSolver.rowSpacing)
                IslandObsidianWidgetCard(
                    host: host,
                    placement: placed.placement,
                    cardHeight: cardHeight,
                    rowSpan: placed.rowSpan,
                    optics: optics
                )
            }
        }
    }
}

/// True 2D SwiftUI `Layout` placing each Bento widget at its exact `(col, row, colSpan, rowSpan)` cell rect
/// so `2×2` cards seamlessly sit beside stacked `2×1` or `1×1` cards just like iPhone Home Screen / StandBy widgets.
private struct IslandBento2DGridLayout: Layout {
    let placements: [IslandBentoPlacedWidget]
    let columns: Int
    let rows: Int
    let unitRowHeight: CGFloat
    let colSpacing: CGFloat
    let rowSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 412
        let height = CGFloat(max(1, rows)) * unitRowHeight + CGFloat(max(0, rows - 1)) * rowSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let safeCols = max(1, columns)
        let unitWidth = max(1, (bounds.width - colSpacing * CGFloat(safeCols - 1)) / CGFloat(safeCols))
        for (index, subview) in subviews.enumerated() {
            guard index < placements.count else { continue }
            let item = placements[index]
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

/// Dark-obsidian iPhone-proportioned Liquid Jade card hosting one declarative plugin widget inside Hub Bento (`ADR-025`).
private struct IslandObsidianWidgetCard: View {
    @Bindable var host: IslandStageHost
    let placement: IslandWidgetPlacementConfig
    let cardHeight: CGFloat
    let rowSpan: Int
    let optics: IslandAccentOptics

    var body: some View {
        let descriptor = host.descriptor(forWidgetID: placement.widgetID)
        let titleKey = descriptor?.displayNameKey ?? placement.widgetID
        let icon = JadeIconName.resolve(descriptor?.iconName ?? "plugins", fallback: .plugins)
        let snapshot = host.widgetSnapshot(widgetID: placement.widgetID, isCompartment: false)
        let innerPad: CGFloat = rowSpan == 1 ? 8 : 9

        VStack(alignment: .leading, spacing: rowSpan == 1 ? 4 : 6) {
            HStack(spacing: 5) {
                JadeIcon(name: icon, size: 11, style: .engraved, monochromeColor: optics.crown)
                Text(host.text(titleKey, pluginID: placement.pluginID))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let subtitle = snapshot?.subtitle, !subtitle.isEmpty {
                    Text(host.text(subtitle, pluginID: placement.pluginID))
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(1)
                }
            }

            if let snapshot {
                IslandObsidianDeclarativeView(
                    pluginID: placement.pluginID,
                    surfaceID: placement.widgetID,
                    snapshot: snapshot,
                    optics: optics,
                    compact: true,
                    resolveText: { host.text($0, pluginID: placement.pluginID) }
                ) { event in
                    host.dispatchIslandWidgetAction(
                        event,
                        widgetID: placement.widgetID,
                        size: placement.size,
                        isCompartment: false
                    )
                }
            } else {
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(innerPad)
        .frame(maxWidth: .infinity, minHeight: cardHeight, maxHeight: cardHeight, alignment: .topLeading)
        .clipped()
        .background {
            IslandObsidianSlotBackground(
                cornerRadius: 15,
                accentColor: optics.body,
                accentHighlight: optics.crown
            )
        }
        .onAppear {
            if snapshot == nil {
                host.refreshActiveIslandWidgetSnapshots()
            }
        }
        .onChange(of: placement.size) { _, _ in
            host.refreshActiveIslandWidgetSnapshots()
        }
    }
}

/// Dedicated elastic top-wing compartment view for a plugin widget (`ADR-025` dual-form architecture).
struct IslandPluginCompartmentView: View {
    @Bindable var host: IslandStageHost
    let widgetID: String
    let optics: IslandAccentOptics

    var body: some View {
        let desc = host.descriptor(forWidgetID: widgetID)
        let size = host.islandPreferences.widgetPlacements.first(where: { $0.widgetID == widgetID })?.size
            ?? desc?.defaultSize
            ?? .canvas2x2
        let snapshot = host.widgetSnapshot(widgetID: widgetID, isCompartment: true)
        let titleKey = desc?.displayNameKey ?? widgetID
        let icon = JadeIconName.resolve(desc?.iconName ?? "plugins", fallback: .plugins)

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    JadeIcon(name: icon, size: 13, style: .engraved, monochromeColor: optics.crown)
                    Text(host.text(titleKey, pluginID: desc?.pluginID))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                    Spacer(minLength: 0)
                    if let subtitle = snapshot?.subtitle, !subtitle.isEmpty {
                        Text(host.text(subtitle, pluginID: desc?.pluginID))
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Color.white.opacity(0.56))
                    }
                }

                if let snapshot, let desc {
                    IslandObsidianDeclarativeView(
                        pluginID: desc.pluginID,
                        surfaceID: widgetID,
                        snapshot: snapshot,
                        optics: optics,
                        compact: false,
                        resolveText: { host.text($0, pluginID: desc.pluginID) }
                    ) { event in
                        host.dispatchIslandWidgetAction(
                            event,
                            widgetID: widgetID,
                            size: size,
                            isCompartment: true
                        )
                    }
                } else {
                    Text(host.text("island.widget.loading"))
                        .font(WeaveTypography.compactLabel.font)
                        .foregroundStyle(Color.white.opacity(0.56))
                        .frame(maxWidth: .infinity, minHeight: 72)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                IslandObsidianSlotBackground(
                    cornerRadius: 14,
                    accentColor: optics.body,
                    accentHighlight: optics.crown
                )
            }
            .padding(.horizontal, 14)
        }
        .onAppear {
            if snapshot == nil {
                host.refreshActiveIslandWidgetSnapshots()
            }
        }
        .onChange(of: size) { _, _ in
            host.refreshActiveIslandWidgetSnapshots()
        }
    }
}

/// Dark-obsidian Liquid Jade renderer for `JadeDeclarativeViewSnapshot` trees hosted inside Weave Island (`ADR-025`).
/// Ensures every native or external plugin widget inherits high-contrast obsidian slots, celadon jade optics,
/// Reduce Motion, and WCAG legibility with zero raw system controls (`JUI-01..15`).
struct IslandObsidianDeclarativeView: View {
    let pluginID: String
    let surfaceID: String
    let snapshot: JadeDeclarativeViewSnapshot
    let optics: IslandAccentOptics
    let compact: Bool
    let resolveText: (String) -> String
    let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @State private var fieldValues: [String: PluginSettingValue] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 7) {
            ForEach(snapshot.nodes) { node in
                renderNode(node, compactButtonWidth: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .onAppear {
            syncFieldValuesFromSnapshot()
        }
        .onChange(of: snapshot.revision) { _, _ in
            syncFieldValuesFromSnapshot()
        }
    }

    private func syncFieldValuesFromSnapshot() {
        var next: [String: PluginSettingValue] = [:]
        func collect(_ nodes: [JadeDeclarativeNode]) {
            for node in nodes {
                switch node {
                case .textInput(_, let fieldID, _, _, let value, _):
                    next[fieldID] = .string(value)
                case .toggleInput(_, let fieldID, _, let isOn):
                    next[fieldID] = .bool(isOn)
                case .vstack(_, _, let children),
                     .hstack(_, _, let children),
                     .section(_, _, let children),
                     .card(_, _, _, _, let children):
                    collect(children)
                default:
                    break
                }
            }
        }
        collect(snapshot.nodes)
        fieldValues = next
    }

    private func renderNode(_ node: JadeDeclarativeNode, compactButtonWidth: Bool) -> AnyView {
        switch node {
        case .vstack(_, let spacing, let children):
            return AnyView(
                VStack(alignment: .leading, spacing: CGFloat(max(2, min(18, spacing)))) {
                    ForEach(children) { child in renderNode(child, compactButtonWidth: false) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            )
        case .hstack(_, let spacing, let children):
            let hasFlexibleInputOrMeta = children.contains { child in
                switch child {
                case .textInput, .keyValue, .text: return true
                default: return false
                }
            }
            return AnyView(
                HStack(alignment: .center, spacing: CGFloat(max(2, min(14, spacing)))) {
                    ForEach(children) { child in
                        renderNode(child, compactButtonWidth: hasFlexibleInputOrMeta)
                    }
                }
            )
        case .section(_, let title, let children):
            return AnyView(
                VStack(alignment: .leading, spacing: 5) {
                    Text(resolveText(title))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(optics.crown.opacity(0.92))
                    ForEach(children) { child in renderNode(child, compactButtonWidth: false) }
                }
            )
        case .card(_, let title, let subtitle, let iconName, let children):
            return AnyView(
                VStack(alignment: .leading, spacing: 6) {
                    if title != nil || subtitle != nil {
                        HStack(spacing: 6) {
                            if let iconName {
                                JadeIcon(
                                    name: JadeIconName.resolve(iconName, fallback: .plugins),
                                    size: 12,
                                    style: .engraved,
                                    monochromeColor: optics.crown
                                )
                            }
                            if let title {
                                Text(resolveText(title))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.94))
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if let subtitle {
                                Text(resolveText(subtitle))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.56))
                                    .lineLimit(1)
                            }
                        }
                    }
                    ForEach(children) { child in renderNode(child, compactButtonWidth: false) }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            )
        case .text(_, let content, let style):
            let size: CGFloat = switch style {
            case .title: 13
            case .sectionHeader: 11.5
            case .body: compact ? 11 : 12
            case .caption: 10.5
            case .code: 10.5
            }
            return AnyView(
                Text(resolveText(content))
                    .font(style == .code ? .system(size: size, design: .monospaced) : .system(size: size, weight: style == .title ? .semibold : .regular))
                    .foregroundStyle(style == .caption ? Color.white.opacity(0.62) : Color.white.opacity(0.92))
                    .lineLimit(compact ? 2 : 6)
            )
        case .keyValue(_, let label, let value, let monospaced):
            return AnyView(
                HStack(spacing: 8) {
                    Text(resolveText(label))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(value)
                        .font(monospaced ? .system(size: 10.5, weight: .medium, design: .monospaced) : .system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.94))
                        .lineLimit(1)
                }
            )
        case .badge(_, let title, let iconName, let tone):
            let badgeColor: Color = switch tone {
            case .amber: JadeMaterial.amberHoney.spec.crown
            case .blue: JadeMaterial.blueWater.spec.crown
            case .destructive: JadeMaterial.cinnabarRed.spec.crown
            case .muted: Color.white.opacity(0.66)
            case .jade, .emerald: optics.crown
            }
            return AnyView(
                HStack(spacing: 4) {
                    if let iconName, !iconName.isEmpty {
                        JadeIcon(name: JadeIconName.resolve(iconName, fallback: .plugins), size: 10, style: .engraved, monochromeColor: badgeColor)
                    }
                    Text(resolveText(title))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(badgeColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(badgeColor.opacity(0.16), in: Capsule(style: .circular))
            )
        case .progress(_, let label, let fraction):
            let clamped = min(1.0, max(0.0, fraction))
            return AnyView(
                VStack(alignment: .leading, spacing: 4) {
                    if let label {
                        HStack {
                            Text(resolveText(label))
                                .font(.system(size: 10))
                                .foregroundStyle(Color.white.opacity(0.68))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(Int((clamped * 100).rounded()))%")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(optics.crown)
                        }
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.12))
                            Capsule()
                                .fill(LinearGradient(colors: [optics.crown, optics.body], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(4, proxy.size.width * clamped))
                        }
                    }
                    .frame(height: 4)
                }
            )
        case .actionButton(_, let title, let iconName, let actionID, let emphasis):
            let isPrimary = emphasis == .primary
            let resolvedTitle = title.isEmpty ? "" : resolveText(title)
            let resolvedIcon = iconName.flatMap { $0.isEmpty ? nil : JadeIconName.resolve($0, fallback: .plugins) }
            let accessibilityLabel: String = {
                if !resolvedTitle.isEmpty { return resolvedTitle }
                if let resolvedIcon {
                    return resolveText("designSystem.icon.\(resolvedIcon.rawValue)")
                }
                return actionID
            }()
            return AnyView(
                Button {
                    onAction(
                        JadeDeclarativeActionEvent(
                            pluginID: pluginID,
                            surfaceID: surfaceID,
                            actionID: actionID,
                            fieldValues: fieldValues
                        )
                    )
                } label: {
                    HStack(spacing: resolvedTitle.isEmpty ? 0 : (compact ? 3.5 : 5)) {
                        if let resolvedIcon {
                            JadeIcon(
                                name: resolvedIcon,
                                size: resolvedTitle.isEmpty ? (compact ? 12 : 13) : (compact ? 10.5 : 11),
                                style: .engraved,
                                monochromeColor: isPrimary ? optics.buttonForeground : optics.crown
                            )
                        }
                        if !resolvedTitle.isEmpty {
                            Text(resolvedTitle)
                                .font(.system(size: compact ? 10.5 : 11, weight: .semibold))
                                .foregroundStyle(isPrimary ? optics.buttonForeground : Color.white.opacity(0.92))
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, compact ? 5 : 9)
                    .frame(maxWidth: compactButtonWidth ? nil : .infinity, minHeight: compact ? 22 : 28)
                    .background(
                        isPrimary
                            ? AnyShapeStyle(LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom))
                            : AnyShapeStyle(Color.white.opacity(0.08)),
                        in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .strokeBorder(
                                isPrimary ? optics.crown.opacity(0.65) : Color.white.opacity(0.12),
                                lineWidth: 0.7
                            )
                    )
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
                .focusEffectDisabled()
                .accessibilityLabel(accessibilityLabel)
                .fixedSize(horizontal: compactButtonWidth, vertical: false)
            )
        case .textInput(_, let fieldID, let label, let placeholder, let value, _):
            let binding = Binding<String>(
                get: { fieldValues[fieldID]?.stringValue ?? value },
                set: { fieldValues[fieldID] = .string($0) }
            )
            return AnyView(
                VStack(alignment: .leading, spacing: 3) {
                    if let label {
                        Text(resolveText(label))
                            .font(.system(size: 10))
                            .foregroundStyle(Color.white.opacity(0.62))
                    }
                    JadeTextField(
                        placeholder: resolveText(placeholder),
                        text: binding,
                        height: compact ? 24 : 28,
                        onSubmit: {
                            onAction(
                                JadeDeclarativeActionEvent(
                                    pluginID: pluginID,
                                    surfaceID: surfaceID,
                                    actionID: "submit:\(fieldID)",
                                    fieldValues: fieldValues
                                )
                            )
                        }
                    )
                }
                .frame(maxWidth: .infinity)
            )
        case .toggleInput(_, let fieldID, let title, let isOn):
            let current = fieldValues[fieldID]?.boolValue ?? isOn
            return AnyView(
                Button {
                    let next = !current
                    fieldValues[fieldID] = .bool(next)
                    onAction(
                        JadeDeclarativeActionEvent(
                            pluginID: pluginID,
                            surfaceID: surfaceID,
                            actionID: "toggle:\(fieldID)",
                            fieldValues: fieldValues
                        )
                    )
                } label: {
                    HStack(spacing: 6) {
                        if current {
                            JadeIcon(
                                name: .checkCircle,
                                size: 12,
                                style: .engraved,
                                monochromeColor: optics.crown
                            )
                        } else {
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.42), lineWidth: 1.0)
                                .frame(width: 11, height: 11)
                        }
                        Text(resolveText(title))
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(current ? 0.62 : 0.92))
                            .strikethrough(current)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            )
        case .divider:
            return AnyView(
                Rectangle()
                    .fill(Color.white.opacity(0.10))
                    .frame(height: 0.75)
            )
        case .emptyState(_, let iconName, let title, _):
            return AnyView(
                HStack(spacing: 6) {
                    JadeIcon(
                        name: JadeIconName.resolve(iconName ?? "plugins", fallback: .plugins),
                        size: 12,
                        style: .engraved,
                        monochromeColor: Color.white.opacity(0.48)
                    )
                    Text(resolveText(title))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.60))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 34)
            )
        }
    }
}

struct IslandCompactDropHint: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        HStack(spacing: 8) {
            JadeIcon(name: .saveToDesk, size: 13, style: .engraved, monochromeColor: optics.crown)
            Text(host.text("island.drop.prompt"))
                .font(WeaveTypography.compactLabel.font)
                .foregroundStyle(Color.white.opacity(0.66))
        }
        .frame(maxWidth: .infinity, minHeight: 46)
        .background {
            IslandObsidianSlotBackground(
                cornerRadius: 12,
                accentColor: optics.body,
                accentHighlight: optics.crown
            )
        }
    }
}

// MARK: - Compartment 2: Pure Weave Desk Shelf (Kind Filter Bar + Outbound Drag, ADR-025)

struct IslandShelfCompartmentView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics
    @Binding var copiedShelfItemID: String?
    let onCopyShelfItem: (IslandShelfItem) -> Void
    let contextMenuBuilder: (IslandShelfItem) -> [JadeMenuEntry]

    var body: some View {
        let filtered = host.filteredDeskShelfItems
        VStack(spacing: 8) {
            if !host.recentShelfItems.isEmpty {
                HStack(spacing: 5) {
                    ForEach(IslandShelfKindFilter.allCases) { filter in
                        let selected = host.shelfKindFilter == filter
                        Button {
                            host.setShelfKindFilter(filter)
                        } label: {
                            Text(host.text(filterTitleKey(for: filter)))
                                .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? optics.buttonForeground : Color.white.opacity(0.72))
                                .padding(.horizontal, 9)
                                .frame(height: 22)
                                .background(
                                    selected
                                        ? AnyShapeStyle(LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom))
                                        : AnyShapeStyle(Color.white.opacity(0.07)),
                                    in: Capsule(style: .continuous)
                                )
                        }
                        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.95))
                        .focusEffectDisabled()
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Spacer(minLength: 4)
                    Text("\(filtered.count)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.50))
                        .contentTransition(.numericText())
                }
                .padding(.horizontal, 14)
            }

            if host.recentShelfItems.isEmpty {
                IslandCompactDropHint(host: host, optics: optics)
                    .padding(.horizontal, 14)
            } else if filtered.isEmpty {
                HStack(spacing: 7) {
                    JadeIcon(name: .desk, size: 13, style: .engraved, monochromeColor: Color.white.opacity(0.52))
                    Text(host.text("island.shelf.filteredEmpty"))
                        .font(WeaveTypography.compactLabel.font)
                        .foregroundStyle(Color.white.opacity(0.62))
                }
                .frame(maxWidth: .infinity, minHeight: 58)
                .background {
                    IslandObsidianSlotBackground(
                        cornerRadius: 12,
                        accentColor: optics.body,
                        accentHighlight: optics.crown
                    )
                }
                .padding(.horizontal, 14)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 9) {
                        ForEach(filtered) { item in
                            shelfRichCard(item)
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .frame(height: 142)
            }
        }
    }

    private func filterTitleKey(for filter: IslandShelfKindFilter) -> String {
        switch filter {
        case .all: "island.shelf.filter.all"
        case .image: "island.shelf.filter.images"
        case .document: "island.shelf.filter.docs"
        case .link: "island.shelf.filter.links"
        }
    }

    private func shelfRichCard(_ item: IslandShelfItem) -> some View {
        let _ = host.shelfThumbnailRevision
        let isCopied = copiedShelfItemID == item.id
        let displayTitle = host.mistEnabled ? MistShieldMask.fixedPlaceholder : item.title
        let parsedHexColor = host.mistEnabled ? nil : IslandShelfVisualCoding.parseHexColor(item.previewText ?? item.title)
        let fileIcon = JadeIconName.forFileName(item.filePath ?? item.title)
        let isVideo = item.kind == .file && fileIcon == .video
        let isDocumentCrop = item.kind == .file && !isVideo && fileIcon != .image

        return VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                if let thumb = host.shelfThumbnails[item.id], !host.mistEnabled {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 112, height: 74, alignment: isDocumentCrop ? .top : .center)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay {
                            if isVideo {
                                JadeVideoPlayBadge(diameter: 24)
                            }
                        }
                } else if let hexColor = parsedHexColor {
                    // Mini Song Porcelain Pigment Dish (`丹青颜料碟`) cue for color values.
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(
                                RadialGradient(
                                    colors: [hexColor.opacity(0.32), Color.white.opacity(0.04)],
                                    center: .center,
                                    startRadius: 4,
                                    endRadius: 56
                                )
                            )
                        Circle()
                            .fill(hexColor)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.45), lineWidth: 1.0))
                            .shadow(color: hexColor.opacity(0.50), radius: 6, y: 2)
                    }
                    .frame(width: 112, height: 74)
                } else {
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.white.opacity(0.045))
                        if !host.mistEnabled, let snippet = item.previewText, !snippet.isEmpty, item.kind == .text || item.kind == .link {
                            let isCode = IslandShelfVisualCoding.looksLikeCode(snippet)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(snippet)
                                    .font(isCode ? .system(size: 9.5, weight: .regular, design: .monospaced) : .system(size: 10, weight: .regular))
                                    .foregroundStyle(isCode ? optics.crown.opacity(0.90) : Color.white.opacity(0.80))
                                    .lineLimit(4)
                                    .padding(7)
                            }
                        } else {
                            JadeIcon(
                                name: host.mistEnabled ? .mistVeil : IslandShelfVisualCoding.icon(for: item.kind),
                                size: 22,
                                style: .duoJade,
                                material: host.accentMaterial
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: 112, height: 74)
                }

                if isCopied {
                    JadeIcon(name: .checkCircle, size: 13, style: .engraved, monochromeColor: optics.crown)
                        .padding(4)
                        .background(Color.black.opacity(0.68), in: Circle())
                        .padding(4)
                } else if item.isPinned {
                    JadeIcon(name: .pinFilled, size: 10, style: .engraved, monochromeColor: JadeMaterial.amberHoney.spec.crown)
                        .padding(4)
                        .background(Color.black.opacity(0.58), in: Circle())
                        .padding(4)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.7)
            )

            Text(displayTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.94))
                .lineLimit(1)

            HStack(spacing: 4) {
                if !host.mistEnabled, let sourceIcon = host.shelfSourceIcons[item.id] {
                    Image(nsImage: sourceIcon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 11, height: 11)
                        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                }
                if !host.mistEnabled {
                    Text(item.subtitle)
                        .font(.system(size: 9.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(1)
                }
            }
        }
        .padding(7)
        .frame(width: 126, height: 136, alignment: .topLeading)
        .background {
            IslandObsidianSlotBackground(
                cornerRadius: 13,
                accentColor: optics.body,
                accentHighlight: optics.crown,
                isHighlighted: isCopied
            )
        }
        .overlay {
            IslandShelfDragOverlay(
                accessibilityTitle: displayTitle,
                makeDraggingItem: { view in host.makeDraggingItem(for: item, in: view) },
                onTap: { onCopyShelfItem(item) },
                onBeginDrag: { host.beginOutboundShelfDrag() },
                onEndDrag: { host.endOutboundShelfDrag() }
            )
        }
        .jadeTooltip(displayTitle, detail: host.mistEnabled ? nil : item.sourceAppName, icon: IslandShelfVisualCoding.icon(for: item.kind))
        .jadeContextMenu { contextMenuBuilder(item) }
    }
}

struct IslandShelfThumbnailGlyph: View {
    let item: IslandShelfItem
    let thumbnail: NSImage?
    let mistEnabled: Bool
    let optics: IslandAccentOptics
    let size: CGFloat
    let isCopied: Bool

    var body: some View {
        if isCopied {
            JadeIcon(name: .checkCircle, size: 13, style: .engraved, monochromeColor: optics.crown)
                .frame(width: size, height: size)
                .background(optics.body.opacity(0.24), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else if let thumb = thumbnail, !mistEnabled {
            Image(nsImage: thumb)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.15), lineWidth: 0.5)
                )
        } else if !mistEnabled, let hexColor = IslandShelfVisualCoding.parseHexColor(item.previewText ?? item.title) {
            Circle()
                .fill(hexColor)
                .frame(width: size - 4, height: size - 4)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.42), lineWidth: 0.8))
                .frame(width: size, height: size)
        } else {
            JadeIcon(
                name: mistEnabled ? .mistVeil : IslandShelfVisualCoding.icon(for: item.kind),
                size: 13,
                style: .engraved,
                monochromeColor: optics.crown
            )
            .frame(width: size, height: size)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}

// MARK: - Compartment 3: Activity (Paste Queue & Live Tasks)

struct IslandActivityCompartmentView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        VStack(spacing: 8) {
            pasteQueueControlCard

            if host.activeTaskModels.isEmpty {
                HStack(spacing: 8) {
                    JadeIcon(name: .checkCircle, size: 14, style: .engraved, monochromeColor: optics.crown.opacity(0.84))
                    Text(host.text("island.activity.idle"))
                        .font(WeaveTypography.compactLabel.font)
                        .foregroundStyle(Color.white.opacity(0.58))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    IslandObsidianSlotBackground(
                        cornerRadius: 11,
                        accentColor: optics.body,
                        accentHighlight: optics.crown
                    )
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(host.activeTaskModels) { task in
                            darkTaskProgressRow(task)
                        }
                    }
                }
                .frame(maxHeight: 96)
            }
        }
        .padding(.horizontal, 14)
    }

    private var pasteQueueControlCard: some View {
        let queueAccent = JadeMaterial.amberHoney.spec.crown
        return HStack(spacing: 8) {
            JadeIcon(
                name: .queue,
                size: 15,
                style: .engraved,
                monochromeColor: host.pasteQueueActive ? queueAccent : Color.white.opacity(0.64)
            )
            .frame(width: 26, height: 26)
            .background(
                host.pasteQueueActive ? queueAccent.opacity(0.20) : Color.white.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )

            HStack(spacing: 6) {
                Text(host.text("clipboard.queue.title"))
                    .font(WeaveTypography.compactLabel.font.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                Text("\(host.pasteQueueCount)")
                    .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(host.pasteQueueActive ? queueAccent : Color.white.opacity(0.58))
                    .contentTransition(.numericText())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }

            Spacer(minLength: 4)

            if host.pasteQueueActive && host.pasteQueueCount > 0 {
                Button {
                    host.popPasteQueueNext()
                } label: {
                    Text(host.text("clipboard.queue.popNext"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(optics.buttonForeground)
                        .padding(.horizontal, 9)
                        .frame(height: 23)
                        .background(
                            LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom),
                            in: Capsule()
                        )
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.95))
                .focusEffectDisabled()
            }

            Button {
                host.togglePasteQueue()
            } label: {
                JadeIcon(
                    name: host.pasteQueueActive ? .pause : .play,
                    size: 11,
                    style: .engraved,
                    monochromeColor: Color.white.opacity(0.88)
                )
                .frame(width: 23, height: 23)
                .background(Color.white.opacity(0.10), in: Circle())
            }
            .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
            .focusEffectDisabled()
            .jadeTooltip(host.text("clipboard.queue.toggle"), icon: host.pasteQueueActive ? .pause : .play)
            .accessibilityLabel(host.text("clipboard.queue.toggle"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            IslandObsidianSlotBackground(
                cornerRadius: 12,
                accentColor: host.pasteQueueActive ? queueAccent : optics.body,
                accentHighlight: host.pasteQueueActive ? queueAccent : optics.crown,
                isHighlighted: host.pasteQueueActive
            )
        }
    }

    private func darkTaskProgressRow(_ task: TaskProgressDisplayModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                JadeIcon(
                    name: task.state == .failed ? .errorCircle : .activityPulse,
                    size: 13,
                    style: .engraved,
                    monochromeColor: task.state == .failed ? JadeMaterial.cinnabarRed.spec.crown : optics.crown
                )
                Text(task.title)
                    .font(WeaveTypography.compactLabel.font.weight(.medium))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let pct = task.percentageText {
                    Text(pct)
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.64))
                        .contentTransition(.numericText())
                }

                if task.showsCancelButton {
                    Button {
                        host.cancelTask(id: task.id)
                    } label: {
                        JadeIcon(name: .stop, size: 10, style: .engraved, monochromeColor: Color.white.opacity(0.75))
                            .frame(width: 18, height: 18)
                            .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.92))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("island.task.cancel"), icon: .stop)
                    .accessibilityLabel(host.text("island.task.cancel"))
                }
            }

            if !task.state.isTerminal {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        if let progress = task.progress {
                            Capsule()
                                .fill(LinearGradient(colors: [optics.crown, optics.body], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(8, proxy.size.width * CGFloat(min(max(progress, 0), 1))))
                        } else {
                            Capsule()
                                .fill(LinearGradient(colors: [optics.crown.opacity(0.30), optics.crown, optics.body.opacity(0.30)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: proxy.size.width * 0.45)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                    }
                }
                .frame(height: 4)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background {
            IslandObsidianSlotBackground(
                cornerRadius: 11,
                accentColor: optics.body,
                accentHighlight: optics.crown
            )
        }
    }
}

// MARK: - Search Results List (SIG-03)

struct IslandSearchResultsView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        if host.searchHits.isEmpty {
            HStack(spacing: 7) {
                JadeIcon(name: .search, size: 13, style: .engraved, monochromeColor: Color.white.opacity(0.45))
                Text(host.text("island.search.noMatches"))
                    .font(WeaveTypography.caption.font)
                    .foregroundStyle(Color.white.opacity(0.62))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 8)
            .padding(.top, 6)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(host.searchHits.enumerated()), id: \.offset) { index, hit in
                            searchResultRow(hit, selected: index == host.searchSelection)
                        }
                    }
                }
                .onChange(of: host.searchSelection, initial: true) { _, index in
                    proxy.scrollTo(index)
                }
                .onChange(of: host.queryText) { _, _ in
                    proxy.scrollTo(host.searchSelection)
                }
            }
        }
    }

    private func searchResultRow(_ hit: IslandSearchHit, selected: Bool) -> some View {
        Button {
            host.executeSearchHit(hit)
        } label: {
            HStack(spacing: 8) {
                JadeIcon(
                    name: jadeIconForGroup(hit.group),
                    size: 13,
                    style: .engraved,
                    monochromeColor: selected ? optics.crown : Color.white.opacity(0.68)
                )
                Text(hit.isRedacted ? "\(hit.displayTitle) · \(MistShieldMask.fixedPlaceholder)" : hit.displayTitle)
                    .font(WeaveTypography.caption.font.weight(selected ? .medium : .regular))
                    .foregroundStyle(Color.white.opacity(0.95))
                    .lineLimit(1)
                Spacer()
                if !hit.detailLabel.isEmpty {
                    Text(hit.detailLabel)
                        .font(WeaveTypography.compactLabel.monospacedDigitFont)
                        .foregroundStyle(Color.white.opacity(0.54))
                        .lineLimit(1)
                }
                if selected {
                    WeaveKeycapBadge("⏎", tone: .onDark)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                IslandObsidianSlotBackground(
                    cornerRadius: 9,
                    accentColor: optics.body,
                    accentHighlight: optics.crown,
                    isHighlighted: selected
                )
            }
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.98))
        .focusEffectDisabled()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func jadeIconForGroup(_ group: IslandSearchGroup) -> JadeIconName {
        switch group {
        case .clipboard: .clipboard
        case .desk: .desk
        case .command: .command
        }
    }
}

// MARK: - Result Strip & Sneak Peek Tag + Error Body

struct IslandResultBodyView: View {
    @Bindable var host: IslandStageHost
    let layout: IslandLayout
    let optics: IslandAccentOptics
    @Binding var copiedResultFeedback: Bool

    var body: some View {
        if layout.mode == .notchFused && host.context.resultPresentation == .inlineWings {
            EmptyView()
        } else {
        let preview = host.latestResultPreview
        let isSlim = host.context.resultPresentation == .sneakPeekSlim || host.context.resultPresentation == .inlineWings
        let statusKey: String = {
            switch preview?.destination {
            case .weft: return "island.result.hungToWeft"
            case .flow: return "island.result.flowStarted"
            case .desk, .none: return "island.result.collected"
            }
        }()
        let status = host.text(statusKey)
        let summary = host.mistEnabled ? MistShieldMask.fixedPlaceholder : (host.context.resultSummary ?? status)
        let thumbSide: CGFloat = isSlim ? 22 : 28

        HStack(spacing: 8) {
            if let thumb = host.latestResultThumbnail, !host.mistEnabled {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: thumbSide, height: thumbSide)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(optics.crown.opacity(0.36), lineWidth: 0.65)
                    )
            } else {
                JadeIcon(
                    name: host.mistEnabled ? .mistVeil : IslandShelfVisualCoding.icon(for: preview?.kind ?? .file),
                    size: isSlim ? 12 : 14,
                    style: .engraved,
                    monochromeColor: optics.crown
                )
                .frame(width: thumbSide, height: thumbSide)
                .background(optics.body.opacity(0.20), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }

            Text(summary)
                .font(WeaveTypography.compactLabel.font.weight(.medium))
                .foregroundStyle(Color.white.opacity(0.94))
                .lineLimit(1)

            Spacer(minLength: 4)

            if isSlim {
                Text(status)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(optics.crown.opacity(0.92))
                    .lineLimit(1)
            } else {
                if preview?.assetUUID != nil {
                    Button {
                        host.copyLatestResult()
                        copiedResultFeedback = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(0.9))
                            copiedResultFeedback = false
                        }
                    } label: {
                        JadeIcon(
                            name: copiedResultFeedback ? .checkCircle : .copy,
                            size: 12,
                            style: .engraved,
                            monochromeColor: copiedResultFeedback ? optics.crown : Color.white.opacity(0.86)
                        )
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(host.text("capture.action.copy"), icon: .copy)
                    .accessibilityLabel(host.text("capture.action.copy"))

                    Button {
                        host.togglePinLatestResult()
                    } label: {
                        JadeIcon(
                            name: preview?.isPinned == true ? .pinFilled : .pin,
                            size: 12,
                            style: .engraved,
                            monochromeColor: preview?.isPinned == true ? JadeMaterial.amberHoney.spec.crown : Color.white.opacity(0.86)
                        )
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.10), in: Circle())
                    }
                    .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.94))
                    .focusEffectDisabled()
                    .jadeTooltip(
                        host.text(preview?.isPinned == true ? "island.shelf.unpin" : "island.shelf.pin"),
                        icon: preview?.isPinned == true ? .pinFilled : .pin
                    )
                    .accessibilityLabel(host.text(preview?.isPinned == true ? "island.shelf.unpin" : "island.shelf.pin"))
                }

                if layout.mode == .detachedCapsule {
                    IslandResultOpenButton(host: host, optics: optics)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, isSlim ? 4 : 6)
        .frame(maxHeight: .infinity)
        }
    }
}

struct IslandResultOpenButton: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        Button {
            host.openHubFromIsland()
        } label: {
            Text(host.text("island.result.open"))
                .font(WeaveTypography.compactLabel.font.weight(.semibold))
                .foregroundStyle(optics.buttonForeground)
                .padding(.horizontal, 11)
                .frame(height: 23)
                .background(
                    LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom),
                    in: Capsule()
                )
        }
        .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
        .focusEffectDisabled()
    }
}

struct IslandErrorBodyView: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(host.context.errorMessage ?? "")
                .font(WeaveTypography.caption.font)
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(2)

            HStack(spacing: 8) {
                Spacer()
                Button {
                    host.openSettingsFromIsland()
                } label: {
                    Text(host.text("component.permission.openSettings"))
                        .font(WeaveTypography.compactLabel.font.weight(.semibold))
                        .foregroundStyle(optics.buttonForeground)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(
                            LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom),
                            in: Capsule()
                        )
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
                .focusEffectDisabled()

                Button {
                    host.handleEscape()
                } label: {
                    Text(host.text("component.action.cancel"))
                        .font(WeaveTypography.compactLabel.font.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(Color.white.opacity(0.10), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                }
                .buttonStyle(WeavePressableButtonStyle(pressedScale: 0.96))
                .focusEffectDisabled()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }
}

// MARK: - Lightweight Visual Coding Helpers

enum IslandShelfVisualCoding {
    static func icon(for kind: AssetKind) -> JadeIconName {
        switch kind {
        case .text: .text
        case .image: .image
        case .file: .document
        case .link: .link
        }
    }

    static func looksLikeCode(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") || trimmed.hasPrefix("import ") || trimmed.hasPrefix("func ") || trimmed.hasPrefix("struct ") || trimmed.hasPrefix("const ") {
            return true
        }
        return trimmed.contains("() {") || trimmed.contains("=>") || trimmed.contains("->")
    }

    static func parseHexColor(_ raw: String) -> Color? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#"), trimmed.count == 7 || trimmed.count == 4 else { return nil }
        let hex = String(trimmed.dropFirst())
        guard hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        let normalized: String
        if hex.count == 3 {
            normalized = hex.map { "\($0)\($0)" }.joined()
        } else {
            normalized = hex
        }
        guard let value = UInt32(normalized, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}
