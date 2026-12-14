import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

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
        let snapshot = host.widgetSnapshot(widgetID: placement.widgetID, size: placement.size, mode: .live, isCompartment: false)
        let innerPad: CGFloat = rowSpan == 1 ? 8 : 9

        VStack(alignment: .leading, spacing: rowSpan == 1 ? 4 : 6) {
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
        .jadeSurface(.inset, radius: 15, allowsCompactFiligree: true)
        .accessibilityLabel(host.text(titleKey, pluginID: placement.pluginID))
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
        let isSelfFramedDeck: Bool = {
            guard let snapshot, snapshot.nodes.count == 1 else { return false }
            switch snapshot.nodes[0] {
            case .menuBarDeck:
                return true
            case .weatherDeck(_, let model):
                return model.layout == .compartment || model.showsCardFrame
            default:
                return false
            }
        }()

        let isDynamicHeightSelfFramedDeck: Bool = {
            guard let snapshot, snapshot.nodes.count == 1 else { return false }
            switch snapshot.nodes[0] {
            case .weatherDeck, .menuBarDeck:
                return true
            default:
                return false
            }
        }()

        let isInsetHeaderlessDeck: Bool = {
            guard let snapshot, snapshot.nodes.count == 1 else { return false }
            switch snapshot.nodes[0] {
            case .noteDeck, .mediaDeck, .livePulseDeck, .flowDeck:
                return true
            case .calendarDeck(_, let model):
                return model.layout == .compartment
            default:
                return false
            }
        }()

        Group {
            if isSelfFramedDeck, let snapshot, let desc {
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
                .padding(.horizontal, 14)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                    guard isDynamicHeightSelfFramedDeck else { return }
                    host.updatePluginCompartmentHeight(height, widgetID: widgetID)
                }
            } else if isInsetHeaderlessDeck, let snapshot, let desc {
                JadeScrollViewport {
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
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .jadeSurface(.inset, radius: 15, allowsCompactFiligree: true)
                    .padding(.horizontal, 14)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                        host.updatePluginCompartmentHeight(height, widgetID: widgetID)
                    }
                }
            } else {
                JadeScrollViewport {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 7) {
                            JadeIcon(name: icon, size: 17, style: .duoJade, material: .obsidianGold)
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
                                .font(JadeTypography.islandCompact)
                                .foregroundStyle(Color.white.opacity(0.56))
                                .frame(maxWidth: .infinity, minHeight: 72)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .jadeSurface(.card, radius: 16)
                    .padding(.horizontal, 14)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                        guard snapshot != nil else { return }
                        host.updatePluginCompartmentHeight(height, widgetID: widgetID)
                    }
                }
            }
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
        Group {
            if snapshot.nodes.count == 1, case .mediaDeck(_, let model) = snapshot.nodes[0] {
                JadeObsidianMediaDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if snapshot.nodes.count == 1, case .noteDeck(_, let model) = snapshot.nodes[0] {
                JadeObsidianNoteDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if snapshot.nodes.count == 1, case .menuBarDeck(_, let model) = snapshot.nodes[0] {
                JadeObsidianMenuBarDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)
            } else if snapshot.nodes.count == 1, case .calendarDeck(_, let model) = snapshot.nodes[0] {
                JadeObsidianCalendarDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity, maxHeight: model.layout == .compartment ? nil : .infinity)
            } else if snapshot.nodes.count == 1, case .weatherDeck(_, let model) = snapshot.nodes[0] {
                JadeObsidianWeatherDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity, maxHeight: (model.layout == .compartment || model.showsCardFrame) ? nil : .infinity)
            } else if snapshot.nodes.count == 1, case .livePulseDeck(_, let model) = snapshot.nodes[0] {
                JadeObsidianLivePulseDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity, maxHeight: model.layout == .compartment ? nil : .infinity)
            } else if snapshot.nodes.count == 1, case .flowDeck(_, let model) = snapshot.nodes[0] {
                JadeObsidianFlowDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
                .frame(maxWidth: .infinity, maxHeight: model.layout == .compartment ? nil : .infinity)
            } else {
                VStack(alignment: .leading, spacing: compact ? 4 : 7) {
                    ForEach(snapshot.nodes) { node in
                        renderNode(node, compactButtonWidth: false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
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
            let isBareIconButton = resolvedTitle.isEmpty && !isPrimary && resolvedIcon != nil
            let accessibilityLabel: String = {
                if !resolvedTitle.isEmpty { return resolvedTitle }
                if let resolvedIcon {
                    return resolveText("designSystem.icon.\(resolvedIcon.rawValue)")
                }
                return actionID
            }()
            if isBareIconButton, let resolvedIcon {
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
                        JadeIcon(
                            name: resolvedIcon,
                            size: compact ? 18 : 20,
                            style: .duoJade,
                            material: .obsidianGold
                        )
                        .frame(maxWidth: compactButtonWidth ? nil : .infinity, minHeight: compact ? 24 : 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(JadePressableStyle(scale: 0.92))
                    .focusEffectDisabled()
                    .accessibilityLabel(accessibilityLabel)
                    .fixedSize(horizontal: compactButtonWidth, vertical: false)
                )
            }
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
                    HStack(spacing: resolvedTitle.isEmpty ? 0 : (compact ? 4 : 5)) {
                        if let resolvedIcon {
                            JadeIcon(
                                name: resolvedIcon,
                                size: resolvedTitle.isEmpty ? (compact ? 16 : 18) : (compact ? 12.5 : 13.5),
                                style: isPrimary ? .engraved : .duoJade,
                                material: .obsidianGold,
                                monochromeColor: isPrimary ? optics.buttonForeground : nil
                            )
                        }
                        if !resolvedTitle.isEmpty {
                            Text(resolvedTitle)
                                .font(.system(size: compact ? 10.5 : 11, weight: .semibold))
                                .foregroundStyle(isPrimary ? optics.buttonForeground : Color.white.opacity(0.92))
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, compact ? 7 : 10)
                    .frame(maxWidth: compactButtonWidth ? nil : .infinity, minHeight: compact ? 23 : 28)
                    .background(
                        isPrimary
                            ? AnyShapeStyle(LinearGradient(colors: [optics.crown, optics.body], startPoint: .top, endPoint: .bottom))
                            : AnyShapeStyle(ObsidianGoldPalette.warmWash),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                }
                .buttonStyle(JadePressableStyle(scale: 0.96))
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
            let toggleBinding = Binding<Bool>(
                get: { current },
                set: { next in
                    fieldValues[fieldID] = .bool(next)
                    onAction(
                        JadeDeclarativeActionEvent(
                            pluginID: pluginID,
                            surfaceID: surfaceID,
                            actionID: "toggle:\(fieldID)",
                            fieldValues: fieldValues
                        )
                    )
                }
            )
            return AnyView(
                Toggle(isOn: toggleBinding) {
                    Text(resolveText(title))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(current ? 0.62 : 0.92))
                        .strikethrough(current)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.jadeCheckbox)
                .controlSize(.mini)
                .focusEffectDisabled()
            )
        case .divider:
            return AnyView(
                JadeDivider()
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
        case .metric(_, let value, let label, let detail, let iconName, let tone):
            let toneColor: Color = switch tone {
            case .amber: JadeMaterial.amberHoney.spec.crown
            case .blue: JadeMaterial.blueWater.spec.crown
            case .destructive: JadeMaterial.cinnabarRed.spec.crown
            case .muted: Color.white.opacity(0.66)
            case .jade, .emerald: optics.crown
            }
            return AnyView(
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if let iconName, !iconName.isEmpty {
                            JadeIcon(
                                name: JadeIconName.resolve(iconName, fallback: .plugins),
                                size: compact ? 13 : 16,
                                style: .duoJade,
                                material: .obsidianGold
                            )
                        }
                        Text(resolveText(value))
                            .font(.system(size: compact ? 20 : 24, weight: .bold).monospacedDigit())
                            .foregroundStyle(toneColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    if let label, !label.isEmpty {
                        Text(resolveText(label))
                            .font(.system(size: compact ? 10.5 : 12, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.90))
                            .lineLimit(1)
                    }
                    if let detail, !detail.isEmpty {
                        Text(resolveText(detail))
                            .font(.system(size: compact ? 9.5 : 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.58))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            )
        case .grid(_, let columns, let spacing, let children):
            let count = min(4, max(1, columns))
            let gridColumns = Array(repeating: GridItem(.flexible(), spacing: CGFloat(spacing)), count: count)
            return AnyView(
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: CGFloat(spacing)) {
                    ForEach(children) { child in
                        renderNode(child, compactButtonWidth: compactButtonWidth)
                    }
                }
            )
        case .spacer:
            return AnyView(Spacer(minLength: 0))
        case .mediaDeck(_, let model):
            return AnyView(
                JadeObsidianMediaDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
            )
        case .noteDeck(_, let model):
            return AnyView(
                JadeObsidianNoteDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
            )
        case .menuBarDeck(_, let model):
            return AnyView(
                JadeObsidianMenuBarDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
            )
        case .calendarDeck(_, let model):
            return AnyView(
                JadeObsidianCalendarDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
            )
        case .weatherDeck(_, let model):
            return AnyView(
                JadeObsidianWeatherDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
            )
        case .livePulseDeck(_, let model):
            return AnyView(
                JadeObsidianLivePulseDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
            )
        case .flowDeck(_, let model):
            return AnyView(
                JadeObsidianFlowDeckView(
                    pluginID: pluginID,
                    surfaceID: surfaceID,
                    model: model,
                    crownColor: optics.crown,
                    resolveText: resolveText,
                    onAction: onAction
                )
            )
        }
    }
}
