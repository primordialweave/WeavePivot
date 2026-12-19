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

    var body: some View {
        let inset: CGFloat = state == .dormant ? 6 : 14
        let width = state == .dormant
            ? max(0, layout.rightWingRect?.width ?? 0)
            : max(0, (layout.rightWingRect?.width ?? 0) - (inset - 10))
        let hasStatus = !IslandWingStatusView.indicators(for: host).isEmpty
        let trailingReserved = estimatedTrailingActionWidth(availableWidth: width, hasStatus: hasStatus)
        let statusAvailableWidth = max(0, width - trailingReserved)
        // Wukong is positioned by the unclipped collar overlay. Reserve the complete
        // leading wing and hardware camera gap even when plugin labels are very long.
        HStack(spacing: 4) {
            IslandWingStatusView(
                host: host,
                optics: optics,
                compact: state != .awake,
                availableWidth: statusAvailableWidth
            )
            trailingActions(availableWidth: width, hasStatus: hasStatus)
        }
        .frame(width: width, alignment: .trailing)
        .clipped()
        .padding(.trailing, inset)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .frame(height: max(32, layout.safeAreaTop))
    }

    private func estimatedTrailingActionWidth(availableWidth: CGFloat, hasStatus: Bool) -> CGFloat {
        switch state {
        case .dormant:
            return (!hasStatus && (host.isHoveringDormantIsland || host.isWeftVisible)) ? min(availableWidth, 38) : 0
        case .awake:
            if host.context.isDragMagnetActive {
                return 84
            }
            let showsPair = availableWidth >= (hasStatus ? 80 : 58)
            return showsPair ? 60 : 30
        case .compact:
            return 32
        case .expanded:
            let isHubActive = host.context.activePluginCompartmentID == nil && host.context.activeCompartment == .hub
            let utility = IslandTopCollarUtilityCluster.requiredWidth(isHubActive: isHubActive) + 4
            let statusReserved: CGFloat = hasStatus ? 34 : 0
            let plan = IslandCompartmentSwitcher.overflowPlan(
                builtInCount: host.availableCompartments.count,
                pluginCount: host.activePluginCompartmentDescriptors.count,
                availableWidth: max(0, availableWidth - utility - statusReserved)
            )
            return utility + plan.requiredWidth + 8
        case .result:
            return 64
        case .error:
            return 24
        }
    }

    private var expandGlyph: some View {
        JadeIcon(name: .expand, size: 18.5, style: .duoJade, material: .obsidianGold, active: host.context.pointerInside)
            .frame(width: 26, height: 26)
    }

    @ViewBuilder
    private func trailingActions(availableWidth: CGFloat, hasStatus: Bool) -> some View {
        switch state {
        case .dormant:
            if !hasStatus && (host.isHoveringDormantIsland || host.isWeftVisible) {
                let showsWeft = host.isWeftVisible || host.islandPreferences.hoverAction == .revealWeft
                let icon: JadeIconName = showsWeft ? .goldenWeft : .expand
                ZStack {
                    JadeIcon(
                        name: icon,
                        size: 18.5,
                        style: .duoJade,
                        material: .obsidianGold,
                        active: host.isWeftVisible || host.context.pointerInside
                    )
                }
                .frame(width: min(38, max(24, availableWidth)), height: 26)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(host.text(showsWeft ? "menu.island.openWeft" : "menu.island.expandIsland"))
                .accessibilityIdentifier("island.collar.weft")
            } else {
                EmptyView()
            }
        case .awake:
            if host.context.isDragMagnetActive {
                HStack(spacing: 6) {
                    Text(host.text("island.drop.weftZone"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(host.context.hoveredDropZone == .weft ? ObsidianGoldPalette.champagne : Color.white.opacity(0.68))
                        .lineLimit(1)
                    JadeIcon(name: .goldenWeft, size: 18.5, style: .duoJade, material: .obsidianGold, active: host.context.hoveredDropZone == .weft)
                }
            } else if availableWidth >= (hasStatus ? 80 : 58) {
                HStack(spacing: 4) {
                    JadeIcon(name: .search, size: 18.5, style: .duoJade, material: .obsidianGold)
                        .frame(width: 26, height: 26)
                    expandGlyph
                }
                .fixedSize()
            } else {
                expandGlyph
            }
        case .compact:
            IslandTopCollarUtilityCluster(host: host, state: state, optics: optics)
        case .expanded:
            let isHubActive = host.context.activePluginCompartmentID == nil && host.context.activeCompartment == .hub
            let utilityReservedWidth = IslandTopCollarUtilityCluster.requiredWidth(isHubActive: isHubActive) + 4
            let statusReservedWidth: CGFloat = IslandWingStatusView.indicators(for: host).isEmpty ? 0 : 34
            let switcherBudget = max(0, availableWidth - utilityReservedWidth - statusReservedWidth)
            HStack(spacing: 4) {
                IslandCompartmentSwitcher(
                    host: host,
                    optics: optics,
                    reduceMotion: reduceMotion,
                    availableWidth: switcherBudget
                )
                .fixedSize()
                IslandTopCollarUtilityCluster(host: host, state: state, optics: optics)
                    .fixedSize()
                    .layoutPriority(1)
            }
        case .result:
            resultReadout(availableWidth: availableWidth)
        case .error:
            JadeIcon(name: .errorCircle, size: 18, style: .duoJade, material: .cinnabarRed, active: true)
        }
    }

    @ViewBuilder
    private func resultReadout(availableWidth: CGFloat) -> some View {
        let destination: String = switch host.latestResultPreview?.destination {
        case .weft: host.text("island.result.hungToWeft")
        case .flow: host.text("island.result.flowStarted")
        case .desk, .none: host.text("island.result.collected")
        }
        if host.context.resultPresentation == .expandedActionStrip {
            if availableWidth >= 120 {
                HStack(spacing: 5) {
                    Text(destination)
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                    IslandResultOpenButton(host: host, optics: optics)
                }
                .fixedSize()
            } else {
                IslandResultOpenButton(host: host, optics: optics)
            }
        } else if host.context.resultPresentation == .inlineWings {
            Text(host.mistEnabled ? MistShieldMask.fixedPlaceholder : (host.context.resultSummary ?? destination))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(optics.crown)
                .lineLimit(1)
        } else {
            Circle().fill(optics.crown).frame(width: 6.5, height: 6.5)
        }
    }
}

// MARK: - Top Collar Uniform Fine-Engraved Jade Icon Button (`ADR-030` V4.3)

struct IslandBareJadeIconButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    let icon: JadeIconName
    let title: String
    var shortcut: String? = nil
    var iconSize: CGFloat = 17.5
    var hitSize: CGFloat = 28
    var material: JadeMaterial = .obsidianGold
    var isActive: Bool = false
    let action: @MainActor () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    private var activeAccent: Color {
        if material != .obsidianGold && material != .muttonFatWhite && material != .obsidianInk {
            return JadeObsidianPalette.accentColor(for: material)
        }
        return accentMaterial == .obsidianGold
            ? JadeObsidianPalette.champagne
            : JadeObsidianPalette.accentColor(for: accentMaterial)
    }

    var body: some View {
        let shape = Circle()
        let glyphColor: Color = if isActive {
            activeAccent
        } else if isHovered {
            JadeObsidianPalette.primaryInk
        } else {
            JadeObsidianPalette.secondaryInk.opacity(0.86)
        }

        Button(action: action) {
            ZStack {
                if isActive {
                    shape
                        .fill(activeAccent.opacity(0.15))
                        .overlay(shape.strokeBorder(activeAccent.opacity(0.28), lineWidth: 0.65))
                } else if isHovered {
                    shape.fill(JadeObsidianPalette.warmWash)
                }

                JadeIcon(
                    name: icon,
                    size: iconSize,
                    style: .engraved,
                    monochromeColor: glyphColor
                )
            }
            .frame(width: hitSize, height: hitSize)
            .contentShape(shape)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: shape, outset: 0)
        .environment(\.jadeIconHovered, isHovered)
        .environment(\.jadeIconSuppressLocalHover, true)
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .jadeTooltip(title, icon: icon, shortcut: shortcut)
        .accessibilityLabel(title)
    }
}

// MARK: - Top Collar Backgroundless Utility Cluster

struct IslandTopCollarUtilityCluster: View {
    @Bindable var host: IslandStageHost
    let state: IslandDisplayState
    let optics: IslandAccentOptics

    private static let expandedButtonSize: CGFloat = 26
    private static let expandedSpacing: CGFloat = 3

    static func requiredWidth(isHubActive: Bool) -> CGFloat {
        let count: CGFloat = isHubActive ? 2 : 1
        return count * expandedButtonSize + max(0, count - 1) * expandedSpacing
    }

    var body: some View {
        HStack(spacing: state == .expanded ? Self.expandedSpacing : 4) {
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
                if host.context.activePluginCompartmentID == nil && host.context.activeCompartment == .hub {
                    IslandBareJadeIconButton(
                        icon: .componentBlock,
                        title: host.text("island.v4.drawer.title"),
                        iconSize: 18,
                        hitSize: Self.expandedButtonSize,
                        isActive: host.isBentoEditing
                    ) {
                        host.toggleBentoEditing()
                    }
                }

                IslandBareJadeIconButton(
                    icon: .settings,
                    title: host.text("settings.title"),
                    shortcut: "⌘,",
                    iconSize: 18,
                    hitSize: Self.expandedButtonSize,
                    isActive: false
                ) {
                    host.openSettingsFromIsland()
                }
            }
        }
    }
}

// MARK: - Pure-GPU Black-Gold Jade Compartment Switcher (Fixed-Width Icons + Sliding Lozenge + Overflow Popover)

struct IslandCompartmentOverflowPlan: Equatable, Sendable {
    let compact: Bool
    let visibleBuiltInCount: Int
    let visiblePluginCount: Int
    let showsOverflowButton: Bool
    let requiredWidth: CGFloat
}

struct IslandCompartmentSwitcher: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    var availableWidth: CGFloat? = nil
    var compact = false

    @State private var isOverflowPresented = false

    private static let standardItemWidth: CGFloat = 34
    private static let standardItemSpacing: CGFloat = 3
    private static let standardSeparatorWidth: CGFloat = 5
    private static let compactItemWidth: CGFloat = 26
    private static let compactItemSpacing: CGFloat = 1
    private static let compactSeparatorWidth: CGFloat = 4

    static func requiredWidth(
        builtInCount: Int,
        pluginCount: Int,
        compact: Bool,
        showsOverflowButton: Bool = false
    ) -> CGFloat {
        let totalItems = builtInCount + pluginCount
        let totalSlots = totalItems + (showsOverflowButton ? 1 : 0)
        guard totalSlots > 0 else { return 0 }
        if !showsOverflowButton && totalItems <= 1 { return 0 }
        let width: CGFloat = compact ? compactItemWidth : standardItemWidth
        let spacing: CGFloat = compact ? compactItemSpacing : standardItemSpacing
        let sepWidth: CGFloat = compact ? compactSeparatorWidth : standardSeparatorWidth
        let separatorSpan: CGFloat = (builtInCount > 0 && pluginCount > 0) ? (sepWidth + spacing) : 0
        return CGFloat(totalSlots) * width + CGFloat(max(0, totalSlots - 1)) * spacing + separatorSpan
    }

    /// Computes exact non-clipping partition of built-in + plugin compartments for the right top collar.
    /// Fits standard → compact → compact + trailing `…` overflow dropdown with zero hidden horizontal scroll.
    static func overflowPlan(
        builtInCount: Int,
        pluginCount: Int,
        availableWidth: CGFloat
    ) -> IslandCompartmentOverflowPlan {
        let total = builtInCount + pluginCount
        guard total > 1 else {
            return IslandCompartmentOverflowPlan(
                compact: false,
                visibleBuiltInCount: builtInCount,
                visiblePluginCount: pluginCount,
                showsOverflowButton: false,
                requiredWidth: 0
            )
        }

        let standardWidth = requiredWidth(builtInCount: builtInCount, pluginCount: pluginCount, compact: false)
        if standardWidth <= availableWidth {
            return IslandCompartmentOverflowPlan(
                compact: false,
                visibleBuiltInCount: builtInCount,
                visiblePluginCount: pluginCount,
                showsOverflowButton: false,
                requiredWidth: standardWidth
            )
        }

        let compactWidth = requiredWidth(builtInCount: builtInCount, pluginCount: pluginCount, compact: true)
        if compactWidth <= availableWidth {
            return IslandCompartmentOverflowPlan(
                compact: true,
                visibleBuiltInCount: builtInCount,
                visiblePluginCount: pluginCount,
                showsOverflowButton: false,
                requiredWidth: compactWidth
            )
        }

        // Overflow mode: keep as many built-in compartments as fit first, then leading plugin compartments,
        // reserving one compact trailing slot for the `…` dropdown button.
        var bestBuiltIn = 0
        var bestPlugin = 0
        var bestWidth = compactItemWidth

        for vBuiltIn in stride(from: builtInCount, through: 0, by: -1) {
            let maxPlugin = (vBuiltIn == builtInCount) ? max(0, pluginCount - 1) : 0
            for vPlugin in stride(from: maxPlugin, through: 0, by: -1) {
                guard vBuiltIn + vPlugin < total else { continue }
                let width = requiredWidth(
                    builtInCount: vBuiltIn,
                    pluginCount: vPlugin,
                    compact: true,
                    showsOverflowButton: true
                )
                if width <= availableWidth {
                    bestBuiltIn = vBuiltIn
                    bestPlugin = vPlugin
                    bestWidth = width
                    return IslandCompartmentOverflowPlan(
                        compact: true,
                        visibleBuiltInCount: bestBuiltIn,
                        visiblePluginCount: bestPlugin,
                        showsOverflowButton: true,
                        requiredWidth: bestWidth
                    )
                }
            }
        }

        return IslandCompartmentOverflowPlan(
            compact: true,
            visibleBuiltInCount: bestBuiltIn,
            visiblePluginCount: bestPlugin,
            showsOverflowButton: true,
            requiredWidth: bestWidth
        )
    }

    var body: some View {
        let compartments = host.availableCompartments
        let pluginCompartments = host.activePluginCompartmentDescriptors
        let totalTabs = compartments.count + pluginCompartments.count
        let plan: IslandCompartmentOverflowPlan = {
            if let availableWidth {
                return Self.overflowPlan(
                    builtInCount: compartments.count,
                    pluginCount: pluginCompartments.count,
                    availableWidth: availableWidth
                )
            }
            return IslandCompartmentOverflowPlan(
                compact: compact,
                visibleBuiltInCount: compartments.count,
                visiblePluginCount: pluginCompartments.count,
                showsOverflowButton: false,
                requiredWidth: Self.requiredWidth(
                    builtInCount: compartments.count,
                    pluginCount: pluginCompartments.count,
                    compact: compact
                )
            )
        }()

        let effectiveCompact = plan.compact
        let itemWidth: CGFloat = effectiveCompact ? Self.compactItemWidth : Self.standardItemWidth
        let itemSpacing: CGFloat = effectiveCompact ? Self.compactItemSpacing : Self.standardItemSpacing
        let separatorWidth: CGFloat = effectiveCompact ? Self.compactSeparatorWidth : Self.standardSeparatorWidth

        let visibleBuiltIns = Array(compartments.prefix(plan.visibleBuiltInCount))
        let overflowBuiltIns = Array(compartments.dropFirst(plan.visibleBuiltInCount))
        let visiblePlugins = Array(pluginCompartments.prefix(plan.visiblePluginCount))
        let overflowPlugins = Array(pluginCompartments.dropFirst(plan.visiblePluginCount))

        let hasActiveOverflow: Bool = {
            if let activePluginID = host.context.activePluginCompartmentID {
                return overflowPlugins.contains(where: { $0.id == activePluginID })
            }
            return overflowBuiltIns.contains(host.context.activeCompartment)
        }()

        let activeOverflowTitle: String? = {
            if let activePluginID = host.context.activePluginCompartmentID,
               let desc = overflowPlugins.first(where: { $0.id == activePluginID }) {
                return host.text(desc.displayNameKey, pluginID: desc.pluginID)
            }
            if let builtIn = overflowBuiltIns.first(where: { $0 == host.context.activeCompartment }) {
                return host.text(builtIn.menuTitleKey)
            }
            return nil
        }()

        let overflowShowsActivityDot = overflowBuiltIns.contains(.activity)
            && host.shouldShowActivityBadge
            && !hasActiveOverflow

        let activeOffsetX = resolvedIndicatorOffsetX(
            visibleBuiltIns: visibleBuiltIns,
            visiblePlugins: visiblePlugins,
            showsOverflowButton: plan.showsOverflowButton,
            hasActiveOverflow: hasActiveOverflow,
            itemWidth: itemWidth,
            itemSpacing: itemSpacing,
            separatorWidth: separatorWidth
        )

        if totalTabs > 1 {
            HStack(spacing: itemSpacing) {
                ForEach(visibleBuiltIns) { compartment in
                    let active = host.context.activePluginCompartmentID == nil
                        && host.context.activeCompartment == compartment
                    compartmentBeadButton(
                        title: host.text(compartment.menuTitleKey),
                        icon: compartment.menuIcon,
                        active: active,
                        showsDot: compartment == .activity && host.shouldShowActivityBadge && !active,
                        compact: effectiveCompact,
                        itemWidth: itemWidth
                    ) {
                        isOverflowPresented = false
                        host.selectCompartment(compartment)
                    }
                }

                if !visibleBuiltIns.isEmpty && !visiblePlugins.isEmpty {
                    Circle()
                        .fill(JadeObsidianPalette.tertiaryInk.opacity(0.55))
                        .frame(width: 2.5, height: 2.5)
                        .frame(width: separatorWidth, height: 26)
                }

                ForEach(visiblePlugins) { desc in
                    let active = host.context.activePluginCompartmentID == desc.id
                    let resolvedIcon = JadeIconName.resolve(desc.iconName, fallback: .plugins)
                    compartmentBeadButton(
                        title: host.text(desc.displayNameKey, pluginID: desc.pluginID),
                        icon: resolvedIcon,
                        active: active,
                        showsDot: false,
                        compact: effectiveCompact,
                        itemWidth: itemWidth
                    ) {
                        isOverflowPresented = false
                        host.selectPluginCompartment(desc.id)
                    }
                }

                if plan.showsOverflowButton {
                    overflowMenuButton(
                        overflowBuiltIns: overflowBuiltIns,
                        overflowPlugins: overflowPlugins,
                        hasActiveOverflow: hasActiveOverflow,
                        activeOverflowTitle: activeOverflowTitle,
                        showsActivityDot: overflowShowsActivityDot,
                        itemWidth: itemWidth
                    )
                }
            }
            .background(alignment: .leading) {
                // Single constant-size low-saturation selection backing translated purely on GPU transform
                // (zero matchedGeometryEffect layout thrashing and zero PaintShapeLayer redraws).
                if let activeOffsetX {
                    let activeTint = host.islandPreferences.rimPalette == .goldenWeft
                        ? JadeObsidianPalette.champagne
                        : optics.crown
                    let ringShape = Circle()
                    ringShape
                        .fill(activeTint.opacity(0.15))
                        .overlay(
                            ringShape.strokeBorder(activeTint.opacity(0.28), lineWidth: 0.65)
                        )
                        .frame(width: 26, height: 26)
                        .frame(width: itemWidth, height: 26)
                        .offset(x: activeOffsetX)
                        .animation(
                            IslandMotion.compartmentSwitch(
                                reduceMotion: reduceMotion,
                                style: host.islandPreferences.motionStyle
                            ),
                            value: activeOffsetX
                        )
                }
            }
            .onChange(of: host.context.state) { _, newState in
                if newState != .expanded && isOverflowPresented {
                    isOverflowPresented = false
                }
            }
            .onChange(of: plan.showsOverflowButton) { _, shows in
                if !shows && isOverflowPresented {
                    isOverflowPresented = false
                }
            }
        }
    }

    private func resolvedIndicatorOffsetX(
        visibleBuiltIns: [IslandCompartment],
        visiblePlugins: [IslandWidgetDescriptor],
        showsOverflowButton: Bool,
        hasActiveOverflow: Bool,
        itemWidth: CGFloat,
        itemSpacing: CGFloat,
        separatorWidth: CGFloat
    ) -> CGFloat? {
        let stride = itemWidth + itemSpacing
        let separatorSpan: CGFloat = (!visibleBuiltIns.isEmpty && !visiblePlugins.isEmpty) ? (separatorWidth + itemSpacing) : 0

        if let activePluginID = host.context.activePluginCompartmentID {
            if let pluginIdx = visiblePlugins.firstIndex(where: { $0.id == activePluginID }) {
                return CGFloat(visibleBuiltIns.count + pluginIdx) * stride + separatorSpan
            }
            if showsOverflowButton && hasActiveOverflow {
                return CGFloat(visibleBuiltIns.count + visiblePlugins.count) * stride + separatorSpan
            }
            return nil
        }

        if let builtInIdx = visibleBuiltIns.firstIndex(of: host.context.activeCompartment) {
            return CGFloat(builtInIdx) * stride
        }
        if showsOverflowButton && hasActiveOverflow {
            return CGFloat(visibleBuiltIns.count + visiblePlugins.count) * stride + separatorSpan
        }
        return nil
    }

    private func overflowMenuButton(
        overflowBuiltIns: [IslandCompartment],
        overflowPlugins: [IslandWidgetDescriptor],
        hasActiveOverflow: Bool,
        activeOverflowTitle: String?,
        showsActivityDot: Bool,
        itemWidth: CGFloat
    ) -> some View {
        let baseTitle = host.text("island.compartment.more")
        let tooltipTitle = activeOverflowTitle.map { "\(baseTitle) · \($0)" } ?? baseTitle
        let isHighlighted = hasActiveOverflow || isOverflowPresented
        let activeTint = host.islandPreferences.rimPalette == .goldenWeft
            ? JadeObsidianPalette.champagne
            : optics.crown

        return IslandCompartmentOverflowTriggerButton(
            tooltipTitle: tooltipTitle,
            isHighlighted: isHighlighted,
            hasActiveOverflow: hasActiveOverflow,
            showsActivityDot: showsActivityDot,
            activeTint: activeTint,
            dotColor: optics.crown,
            itemWidth: itemWidth,
            action: { isOverflowPresented.toggle() }
        )
        .jadePopover(isPresented: $isOverflowPresented, edge: .bottom, colorScheme: .dark) {
            IslandCompartmentOverflowMenuList(
                host: host,
                optics: optics,
                overflowBuiltIns: overflowBuiltIns,
                overflowPlugins: overflowPlugins,
                onDismiss: { isOverflowPresented = false }
            )
        }
    }

    private func compartmentBeadButton(
        title: String,
        icon: JadeIconName,
        active: Bool,
        showsDot: Bool,
        compact: Bool,
        itemWidth: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        let activeTint = host.islandPreferences.rimPalette == .goldenWeft
            ? JadeObsidianPalette.champagne
            : optics.crown
        return IslandCompartmentBeadButton(
            title: title,
            icon: icon,
            active: active,
            showsDot: showsDot,
            compact: compact,
            itemWidth: itemWidth,
            activeTint: activeTint,
            dotColor: optics.crown,
            action: action
        )
    }

}

private struct IslandCompartmentBeadButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let icon: JadeIconName
    let active: Bool
    let showsDot: Bool
    let compact: Bool
    let itemWidth: CGFloat
    let activeTint: Color
    let dotColor: Color
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = Circle()
        let glyphColor: Color = if active {
            activeTint
        } else if isHovered {
            JadeObsidianPalette.primaryInk
        } else {
            JadeObsidianPalette.secondaryInk.opacity(0.84)
        }

        Button(action: action) {
            JadeIcon(
                name: icon,
                size: compact ? 15.5 : 16.5,
                style: .engraved,
                monochromeColor: glyphColor
            )
            .overlay(alignment: .topTrailing) {
                if showsDot {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 4.5, height: 4.5)
                        .offset(x: 4, y: -2)
                }
            }
            .frame(width: 26, height: 26)
            .background {
                if isHovered && !active {
                    shape.fill(JadeObsidianPalette.warmWash)
                }
            }
            .frame(width: itemWidth, height: 26)
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Circle(), outset: 0)
        .environment(\.jadeIconHovered, isHovered)
        .environment(\.jadeIconSuppressLocalHover, true)
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .jadeTooltip(title, icon: icon)
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct IslandCompartmentOverflowTriggerButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tooltipTitle: String
    let isHighlighted: Bool
    let hasActiveOverflow: Bool
    let showsActivityDot: Bool
    let activeTint: Color
    let dotColor: Color
    let itemWidth: CGFloat
    let action: () -> Void

    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = Circle()
        let glyphColor: Color = if isHighlighted {
            activeTint
        } else if isHovered {
            JadeObsidianPalette.primaryInk
        } else {
            JadeObsidianPalette.secondaryInk.opacity(0.82)
        }

        Button(action: action) {
            JadeIcon(
                name: .more,
                size: 16,
                style: .engraved,
                monochromeColor: glyphColor
            )
            .overlay(alignment: .topTrailing) {
                if showsActivityDot {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 4.5, height: 4.5)
                        .offset(x: 4, y: -2)
                }
            }
            .frame(width: 26, height: 26)
            .background {
                if isHovered && !hasActiveOverflow {
                    shape.fill(JadeObsidianPalette.warmWash)
                }
            }
            .frame(width: itemWidth, height: 26)
            .contentShape(Circle())
        }
        // MOTION_STANDARD V3.0: Popover anchor triggers use scale 1.0 so the anchored callout never jumps.
        .buttonStyle(JadePressableStyle(scale: 1.0))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Circle(), outset: 0)
        .environment(\.jadeIconHovered, isHovered)
        .environment(\.jadeIconSuppressLocalHover, true)
        .onHover { hovering in
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        .jadeTooltip(tooltipTitle, icon: .more)
        .accessibilityLabel(tooltipTitle)
        .accessibilityIdentifier("island.compartment.more")
        .accessibilityAddTraits(hasActiveOverflow ? .isSelected : [])
    }
}

/// Hosted Obsidian Gold dropdown menu inside the Island compartment overflow popover.
private struct IslandCompartmentOverflowMenuList: View {
    @Bindable var host: IslandStageHost
    let optics: IslandAccentOptics
    let overflowBuiltIns: [IslandCompartment]
    let overflowPlugins: [IslandWidgetDescriptor]
    let onDismiss: @MainActor () -> Void

    @State private var hoveredID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(overflowBuiltIns) { compartment in
                let isActive = host.context.activePluginCompartmentID == nil
                    && host.context.activeCompartment == compartment
                let showsDot = compartment == .activity && host.shouldShowActivityBadge && !isActive
                menuRow(
                    id: "builtin.\(compartment.rawValue)",
                    title: host.text(compartment.menuTitleKey),
                    icon: compartment.menuIcon,
                    isActive: isActive,
                    showsDot: showsDot
                ) {
                    onDismiss()
                    host.selectCompartment(compartment)
                }
            }

            if !overflowBuiltIns.isEmpty && !overflowPlugins.isEmpty {
                JadeDivider()
                    .padding(.vertical, 2)
            }

            ForEach(overflowPlugins) { desc in
                let isActive = host.context.activePluginCompartmentID == desc.id
                let icon = JadeIconName.resolve(desc.iconName, fallback: .plugins)
                menuRow(
                    id: "plugin.\(desc.id)",
                    title: host.text(desc.displayNameKey, pluginID: desc.pluginID),
                    icon: icon,
                    isActive: isActive,
                    showsDot: false
                ) {
                    onDismiss()
                    host.selectPluginCompartment(desc.id)
                }
            }
        }
        .padding(6)
        .frame(minWidth: 168)
    }

    private func menuRow(
        id: String,
        title: String,
        icon: JadeIconName,
        isActive: Bool,
        showsDot: Bool,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        let isHovered = hoveredID == id
        let rowShape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)

        return Button(action: action) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: icon,
                    size: 16,
                    style: .duoJade,
                    material: .obsidianGold,
                    active: isActive || isHovered
                )
                .frame(width: 20, height: 20)

                Text(title)
                    .font(.system(size: 12.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? ObsidianGoldPalette.champagne : ObsidianGoldPalette.primaryText.opacity(0.90))
                    .lineLimit(1)

                Spacer(minLength: 10)

                if showsDot {
                    Circle()
                        .fill(optics.crown)
                        .frame(width: 5.5, height: 5.5)
                } else if isActive {
                    JadeIcon(
                        name: .check,
                        size: 12,
                        style: .engraved,
                        monochromeColor: ObsidianGoldPalette.champagne
                    )
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background {
                if isActive {
                    JadeSelectionLozenge(radius: 8.5, material: .obsidianGold, hovered: isHovered)
                } else if isHovered {
                    rowShape.fill(ObsidianGoldPalette.warmWashHover)
                }
            }
            .contentShape(rowShape)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovering in
            if hovering {
                guard !JadeScrollActivity.shared.isScrolling else { return }
                hoveredID = id
            } else if hoveredID == id {
                hoveredID = nil
            }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

extension IslandCompartment {
    var menuIcon: JadeIconName {
        switch self {
        case .hub: .grid
        case .shelf: .islandShelf
        case .activity: .activityPulse
        }
    }

    var menuTitleKey: String {
        switch self {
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
            JadeSearchCapsule(
                hasQuery: !host.queryText.isEmpty,
                focused: false,
                clearLabel: host.text("component.search.clear"),
                shortcut: "⌘F",
                clear: { host.queryText = "" }
            ) {
                JadeResponderSearchField(
                    placeholder: host.text("island.search.placeholder"),
                    text: $host.queryText,
                    focusToken: host.focusToken,
                    resetToken: host.searchResetToken,
                    shouldHoldFocus: host.context.holdsKey && host.showsSearchField,
                    isInteractive: host.showsSearchField && (state == .compact || state == .expanded),
                    accentColor: accentNSColor,
                    accessibilityID: "island-search-field",
                    onRequestFocus: { host.focusSearch() },
                    onMoveSelection: { delta in host.moveSearchSelection(delta: delta) },
                    onSubmit: { host.submitCurrentSearchSelection() },
                    onEscape: { _ = host.handleEscape() }
                )
                .frame(height: 20)
            }

            if state == .compact {
                Capsule(style: .continuous)
                    .fill(JadeObsidianPalette.specularRimHover)
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 1)

                HStack(spacing: 5) {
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
                        hitSize: 30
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
        let goldAccent = JadeObsidianPalette.champagne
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
                        bodyTint: JadeObsidianPalette.burnishedGold,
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
                isActive ? accent.opacity(0.82) : Color.white.opacity(0.14),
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
