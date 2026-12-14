import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Obsidian Gold (`鎏金墨玉`) × Liquid Celadon Jade workflow deck for **织流** (`FlowPlugin`).
/// Renders five purpose-built footprints (`1×1`, `2×1`, `1×2`, `2×2`, and `compartment`) directly inside
/// the host `.jadeSurface(.inset)` surface with zero double-framing and zero left accent bars (`JUI-01..15`, `MOT-01..12`).
public struct JadeObsidianFlowDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeFlowDeckModel
    public let crownColor: Color
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var hoveredItemID: String?
    @State private var isStudioHovered = false

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeFlowDeckModel,
        crownColor: Color = Color(red: 0.902, green: 0.812, blue: 0.627),
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.resolveText = resolveText
        self.onAction = onAction
    }

    // MARK: - Obsidian Gold Palette

    private var champagne: Color { Color(red: 0.902, green: 0.812, blue: 0.627) }
    private var champagneBright: Color { Color(red: 0.965, green: 0.902, blue: 0.761) }
    private var celadonGlow: Color { Color(red: 0.388, green: 0.761, blue: 0.659) }
    private var amberGlow: Color { Color(red: 0.929, green: 0.725, blue: 0.369) }
    private var cinnabarSoft: Color { Color(red: 0.867, green: 0.486, blue: 0.439) }
    private var primaryInk: Color { Color(red: 0.968, green: 0.953, blue: 0.918) }
    private var secondaryInk: Color { Color(red: 0.720, green: 0.694, blue: 0.646) }
    private var tertiaryInk: Color { Color(red: 0.545, green: 0.518, blue: 0.470) }
    private var hairline: Color { champagne.opacity(0.14) }
    private var subtleCellFill: Color { Color.white.opacity(0.034) }
    private var subtleCellStroke: Color { champagne.opacity(0.09) }
    private var hoverCellFill: Color { champagne.opacity(0.095) }
    private var hoverCellStroke: Color { champagne.opacity(0.28) }

    public var body: some View {
        deckContent
            .frame(
                maxWidth: .infinity,
                maxHeight: model.layout == .compartment ? nil : .infinity,
                alignment: .topLeading
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel(resolveText(model.title))
    }

    @ViewBuilder
    private var deckContent: some View {
        switch model.status {
        case .mistRedacted:
            mistRedactedView
        case .empty:
            emptyStateView
        case .active:
            if model.items.isEmpty {
                emptyStateView
            } else {
                switch model.layout {
                case .compact1x1:
                    compact1x1View
                case .wide2x1:
                    wide2x1View
                case .tall1x2:
                    tall1x2View
                case .canvas2x2:
                    canvas2x2View
                case .compartment:
                    compartmentView
                }
            }
        }
    }

    // MARK: - 1×1 Compact Hero Launcher (`124 × 80 pt`)

    private var compact1x1View: some View {
        let primary = model.items[0]
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                JadeIcon(name: .flow, size: 12, style: .duoJade, material: .obsidianGold)
                Text(resolveText(model.title))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(primaryInk.opacity(0.92))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if model.runningWorkflowName != nil {
                    Circle()
                        .fill(celadonGlow)
                        .frame(width: 5, height: 5)
                } else {
                    countBadge(model.totalCount, compact: true)
                }
            }
            .frame(height: 15)

            heroLauncherTile(primary, maxPipelineIcons: 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 2×1 Dual Quick-Launch Deck (`282 × 80 pt`)

    private var wide2x1View: some View {
        let visible = Array(model.items.prefix(2))
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                JadeIcon(name: .flow, size: 12, style: .duoJade, material: .obsidianGold)
                Text(resolveText(model.title))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(primaryInk.opacity(0.92))
                    .lineLimit(1)
                countBadge(model.totalCount, compact: true)
                Spacer(minLength: 4)
                if model.runningWorkflowName != nil {
                    runningDotPill
                }
                studioIconButton(size: 17)
            }
            .frame(height: 15)

            HStack(spacing: 7) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                    wideWorkflowCard(
                        item,
                        isPrimary: index == 0,
                        maxPipelineIcons: visible.count == 1 ? 4 : 3
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 1×2 Vertical Pipeline Rail (`124 × 190 pt`)

    private var tall1x2View: some View {
        let visible = Array(model.items.prefix(4))
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                JadeIcon(name: .flow, size: 12, style: .duoJade, material: .obsidianGold)
                Text(resolveText(model.title))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(primaryInk.opacity(0.92))
                    .lineLimit(1)
                Spacer(minLength: 2)
                countBadge(model.totalCount, compact: true)
            }
            .frame(height: 15)

            Rectangle()
                .fill(hairline)
                .frame(height: 0.6)
                .padding(.vertical, 4)

            VStack(spacing: 4) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                    tallWorkflowRow(item, isPrimary: index == 0)
                }
            }

            Spacer(minLength: 2)

            studioFooterButton(
                title: resolveText("island.widget.flowQuickRuns.studioShort"),
                compact: true
            )
        }
    }

    // MARK: - 2×2 Atelier Bento Grid (`282 × 190 pt`)

    private var canvas2x2View: some View {
        let visible = Array(model.items.prefix(4))
        let topRow = Array(visible.prefix(2))
        let bottomRow = visible.count > 2 ? Array(visible.dropFirst(2).prefix(2)) : []

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                JadeIcon(name: .flow, size: 13, style: .duoJade, material: .obsidianGold)
                Text(resolveText(model.title))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(primaryInk.opacity(0.95))
                    .lineLimit(1)
                countBadge(model.totalCount, compact: false)
                Spacer(minLength: 4)
                if model.runningWorkflowName != nil {
                    runningDotPill
                } else if let lastRun = model.lastRunSummary {
                    lastRunCompactChip(lastRun)
                }
            }
            .frame(height: 17)

            Rectangle()
                .fill(hairline)
                .frame(height: 0.6)
                .padding(.vertical, 5)

            VStack(spacing: 6) {
                HStack(spacing: 7) {
                    ForEach(Array(topRow.enumerated()), id: \.element.id) { index, item in
                        gridWorkflowCard(
                            item,
                            isPrimary: index == 0,
                            cardHeight: 57,
                            maxPipelineIcons: topRow.count == 1 ? 4 : 3,
                            showStepCountLabel: false
                        )
                    }
                }
                if !bottomRow.isEmpty {
                    HStack(spacing: 7) {
                        ForEach(bottomRow) { item in
                            gridWorkflowCard(
                                item,
                                isPrimary: false,
                                cardHeight: 57,
                                maxPipelineIcons: bottomRow.count == 1 ? 4 : 3,
                                showStepCountLabel: false
                            )
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            studioFooterButton(
                title: resolveText("plugin.flow.cmd.openStudio"),
                compact: false
            )
        }
    }

    // MARK: - Dedicated Compartment View (Hosted inside `.jadeSurface(.inset)`)

    private var compartmentView: some View {
        let visible = Array(model.items.prefix(6))
        let rows: [[JadeFlowDeckItem]] = stride(from: 0, to: visible.count, by: 2).map { start in
            Array(visible[start..<min(start + 2, visible.count)])
        }

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                JadeIcon(name: .flow, size: 15, style: .duoJade, material: .obsidianGold)
                Text(resolveText(model.title))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                countBadge(model.totalCount, compact: false)
                if let lastRun = model.lastRunSummary, model.runningWorkflowName == nil {
                    lastRunCompactChip(lastRun)
                } else if model.runningWorkflowName != nil {
                    runningDotPill
                }
                Spacer(minLength: 6)
                studioHeaderPillButton
            }

            Rectangle()
                .fill(hairline)
                .frame(height: 0.6)

            VStack(spacing: 7) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    HStack(spacing: 8) {
                        ForEach(Array(row.enumerated()), id: \.element.id) { colIdx, item in
                            gridWorkflowCard(
                                item,
                                isPrimary: rowIdx == 0 && colIdx == 0,
                                cardHeight: 58,
                                maxPipelineIcons: 4,
                                showStepCountLabel: true
                            )
                        }
                        if row.count == 1 && rows.count > 1 {
                            Color.clear
                                .frame(maxWidth: .infinity, minHeight: 58, maxHeight: 58)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Workflow Card Primitives (Zero Left Accent Bar)

    private func heroLauncherTile(_ item: JadeFlowDeckItem, maxPipelineIcons: Int) -> some View {
        let isHovered = hoveredItemID == item.id
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        return Button {
            emit(item.actionID)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    workflowMedallion(item, boxSize: 21, iconSize: 11.5, cornerRadius: 6.5, isPrimary: true, isHovered: isHovered)
                    Text(resolveText(item.name))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }

                HStack(spacing: 4) {
                    pipelineStrip(item.stepIconNames, totalSteps: item.stepCount, maxVisible: maxPipelineIcons, wellSize: 14, iconSize: 8.5)
                    Spacer(minLength: 2)
                    playIndicator(item: item, isHovered: isHovered, size: 15)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(tileBackground(isPrimary: true, isHovered: isHovered, shape: shape))
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
        .onHover { hovering in
            updateHover(item.id, hovering: hovering)
        }
        .accessibilityLabel(resolveText(item.name))
    }

    private func wideWorkflowCard(_ item: JadeFlowDeckItem, isPrimary: Bool, maxPipelineIcons: Int) -> some View {
        let isHovered = hoveredItemID == item.id
        let shape = RoundedRectangle(cornerRadius: 10.5, style: .continuous)

        return Button {
            emit(item.actionID)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    workflowMedallion(item, boxSize: 20, iconSize: 11, cornerRadius: 6, isPrimary: isPrimary, isHovered: isHovered)
                    Text(resolveText(item.name))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    itemMetaMarker(item)
                }

                HStack(spacing: 4) {
                    pipelineStrip(item.stepIconNames, totalSteps: item.stepCount, maxVisible: maxPipelineIcons, wellSize: 14, iconSize: 8.5)
                    Spacer(minLength: 2)
                    playIndicator(item: item, isHovered: isHovered, size: 16)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(tileBackground(isPrimary: isPrimary, isHovered: isHovered, shape: shape))
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
        .onHover { hovering in
            updateHover(item.id, hovering: hovering)
        }
        .accessibilityLabel(resolveText(item.name))
    }

    private func tallWorkflowRow(_ item: JadeFlowDeckItem, isPrimary: Bool) -> some View {
        let isHovered = hoveredItemID == item.id
        let shape = RoundedRectangle(cornerRadius: 8.5, style: .continuous)

        return Button {
            emit(item.actionID)
        } label: {
            HStack(spacing: 6) {
                workflowMedallion(item, boxSize: 19, iconSize: 10.5, cornerRadius: 5.5, isPrimary: isPrimary, isHovered: isHovered)
                Text(resolveText(item.name))
                    .font(.system(size: 10.5, weight: isPrimary ? .semibold : .medium))
                    .foregroundStyle(primaryInk.opacity(isPrimary ? 0.96 : 0.88))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if isHovered {
                    JadeIcon(name: .play, size: 8.5, style: .engraved, monochromeColor: champagneBright)
                } else if let state = item.lastRunState {
                    statusDot(for: state, size: 5)
                } else if item.stepCount > 0 {
                    Text("\(item.stepCount)")
                        .font(.system(size: 9, weight: .medium).monospacedDigit())
                        .foregroundStyle(tertiaryInk)
                }
            }
            .padding(.horizontal, 6.5)
            .frame(maxWidth: .infinity, minHeight: 31, maxHeight: 31, alignment: .leading)
            .background(tileBackground(isPrimary: isPrimary, isHovered: isHovered, shape: shape))
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
        .onHover { hovering in
            updateHover(item.id, hovering: hovering)
        }
        .accessibilityLabel(resolveText(item.name))
    }

    private func gridWorkflowCard(
        _ item: JadeFlowDeckItem,
        isPrimary: Bool,
        cardHeight: CGFloat,
        maxPipelineIcons: Int,
        showStepCountLabel: Bool
    ) -> some View {
        let isHovered = hoveredItemID == item.id
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        return Button {
            emit(item.actionID)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    workflowMedallion(item, boxSize: 22, iconSize: 12, cornerRadius: 6.5, isPrimary: isPrimary, isHovered: isHovered)
                    Text(resolveText(item.name))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    itemMetaMarker(item)
                }

                HStack(spacing: 4) {
                    pipelineStrip(item.stepIconNames, totalSteps: item.stepCount, maxVisible: maxPipelineIcons, wellSize: 15, iconSize: 9)
                    if showStepCountLabel, item.stepCount > 0 {
                        Text(stepsLabel(item.stepCount))
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .foregroundStyle(tertiaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if showStepCountLabel, let duration = item.lastRunDurationLabel, !isHovered {
                        Text(duration)
                            .font(.system(size: 9, weight: .medium).monospacedDigit())
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                    playIndicator(item: item, isHovered: isHovered, size: 17)
                }
            }
            .padding(.horizontal, 8.5)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: cardHeight, maxHeight: cardHeight, alignment: .leading)
            .background(tileBackground(isPrimary: isPrimary, isHovered: isHovered, shape: shape))
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
        .onHover { hovering in
            updateHover(item.id, hovering: hovering)
        }
        .accessibilityLabel(resolveText(item.name))
    }

    // MARK: - Sculpted Sub-Components

    private func workflowMedallion(
        _ item: JadeFlowDeckItem,
        boxSize: CGFloat,
        iconSize: CGFloat,
        cornerRadius: CGFloat,
        isPrimary: Bool,
        isHovered: Bool
    ) -> some View {
        let accent = medallionAccent(for: item, isPrimary: isPrimary)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let icon = JadeIconName.resolve(item.iconName, fallback: .flow)

        return JadeIcon(
            name: icon,
            size: iconSize,
            style: .duoJade,
            material: .obsidianGold,
            active: isPrimary || isHovered || item.lastRunState == .running
        )
        .frame(width: boxSize, height: boxSize)
        .background(
            LinearGradient(
                colors: [
                    accent.opacity(isHovered ? 0.24 : (isPrimary ? 0.18 : 0.13)),
                    accent.opacity(isHovered ? 0.10 : (isPrimary ? 0.07 : 0.04))
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: shape
        )
        .overlay(
            shape.strokeBorder(
                accent.opacity(isHovered ? 0.42 : (isPrimary ? 0.28 : 0.18)),
                lineWidth: 0.6
            )
        )
    }

    @ViewBuilder
    private func tileBackground(isPrimary: Bool, isHovered: Bool, shape: RoundedRectangle) -> some View {
        if isHovered {
            shape
                .fill(hoverCellFill)
                .overlay(shape.strokeBorder(hoverCellStroke, lineWidth: 0.7))
        } else if isPrimary {
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            champagne.opacity(0.085),
                            Color.white.opacity(0.028)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(shape.strokeBorder(champagne.opacity(0.18), lineWidth: 0.65))
        } else {
            shape
                .fill(subtleCellFill)
                .overlay(shape.strokeBorder(subtleCellStroke, lineWidth: 0.6))
        }
    }

    @ViewBuilder
    private func pipelineStrip(
        _ stepIcons: [String],
        totalSteps: Int,
        maxVisible: Int,
        wellSize: CGFloat,
        iconSize: CGFloat
    ) -> some View {
        let displayed = Array(stepIcons.prefix(maxVisible))
        if displayed.isEmpty {
            if totalSteps > 0 {
                Text(stepsLabel(totalSteps))
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(tertiaryInk)
                    .lineLimit(1)
            }
        } else {
            HStack(spacing: 2.5) {
                ForEach(Array(displayed.enumerated()), id: \.offset) { idx, rawIcon in
                    if idx > 0 {
                        JadeIcon(
                            name: .chevronRight,
                            size: 6,
                            style: .engraved,
                            monochromeColor: champagne.opacity(0.34)
                        )
                    }
                    let icon = JadeIconName.resolve(rawIcon, fallback: .flow)
                    JadeIcon(
                        name: icon,
                        size: iconSize,
                        style: .engraved,
                        monochromeColor: secondaryInk.opacity(0.92)
                    )
                    .frame(width: wellSize, height: wellSize)
                    .background(
                        Color.white.opacity(0.045),
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(champagne.opacity(0.10), lineWidth: 0.5)
                    )
                }
                if totalSteps > displayed.count {
                    Text("+\(totalSteps - displayed.count)")
                        .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(tertiaryInk)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private func itemMetaMarker(_ item: JadeFlowDeckItem) -> some View {
        if let state = item.lastRunState {
            statusDot(for: state, size: 5)
        } else if item.isPinned {
            JadeIcon(
                name: .pinFilled,
                size: 8.5,
                style: .engraved,
                monochromeColor: champagne.opacity(0.75)
            )
        }
    }

    private func playIndicator(item: JadeFlowDeckItem, isHovered: Bool, size: CGFloat) -> some View {
        let isRunning = item.lastRunState == .running
        return JadeIcon(
            name: isRunning ? .hourglass : .play,
            size: size * 0.52,
            style: .engraved,
            monochromeColor: isRunning
                ? celadonGlow
                : (isHovered ? champagneBright : champagne.opacity(0.55))
        )
        .frame(width: size, height: size)
        .background(
            (isRunning ? celadonGlow : champagne).opacity(isHovered ? 0.18 : 0.08),
            in: Circle()
        )
        .overlay(
            Circle().strokeBorder(
                (isRunning ? celadonGlow : champagne).opacity(isHovered ? 0.42 : 0.16),
                lineWidth: 0.55
            )
        )
    }

    private func countBadge(_ count: Int, compact: Bool) -> some View {
        Text("\(count)")
            .font(.system(size: compact ? 9 : 9.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(champagne.opacity(0.92))
            .padding(.horizontal, compact ? 4.5 : 5.5)
            .frame(height: compact ? 14 : 15)
            .background(champagne.opacity(0.12), in: Capsule(style: .circular))
            .overlay(
                Capsule(style: .circular)
                    .strokeBorder(champagne.opacity(0.24), lineWidth: 0.5)
            )
    }

    private var runningDotPill: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(celadonGlow)
                .frame(width: 5, height: 5)
            Text(resolveText("island.widget.flowQuickRuns.running"))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(celadonGlow)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(height: 15)
        .background(celadonGlow.opacity(0.12), in: Capsule(style: .circular))
        .overlay(
            Capsule(style: .circular)
                .strokeBorder(celadonGlow.opacity(0.28), lineWidth: 0.55)
        )
    }

    private func lastRunCompactChip(_ lastRun: JadeFlowDeckLastRun) -> some View {
        let dotColor = statusColor(for: lastRun.state)
        return HStack(spacing: 4) {
            Circle()
                .fill(dotColor)
                .frame(width: 4.5, height: 4.5)
            if let duration = lastRun.durationLabel, !duration.isEmpty {
                Text(duration)
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 5.5)
        .frame(height: 15)
        .background(Color.white.opacity(0.04), in: Capsule(style: .circular))
        .overlay(
            Capsule(style: .circular)
                .strokeBorder(dotColor.opacity(0.24), lineWidth: 0.5)
        )
    }

    private func studioIconButton(size: CGFloat) -> some View {
        Button {
            emit(model.openStudioActionID)
        } label: {
            JadeIcon(
                name: .openExternal,
                size: 9.5,
                style: .engraved,
                monochromeColor: isStudioHovered ? champagneBright : champagne.opacity(0.80)
            )
            .frame(width: size, height: size)
            .background(
                champagne.opacity(isStudioHovered ? 0.16 : 0.08),
                in: Circle()
            )
            .overlay(
                Circle().strokeBorder(
                    champagne.opacity(isStudioHovered ? 0.36 : 0.18),
                    lineWidth: 0.55
                )
            )
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .onHover { hovering in
            updateStudioHover(hovering)
        }
        .accessibilityLabel(resolveText("plugin.flow.cmd.openStudio"))
    }

    private var studioHeaderPillButton: some View {
        Button {
            emit(model.openStudioActionID)
        } label: {
            HStack(spacing: 4) {
                Text(resolveText("island.widget.flowQuickRuns.studioShort"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isStudioHovered ? champagneBright : champagne)
                    .lineLimit(1)
                JadeIcon(
                    name: .openExternal,
                    size: 9.5,
                    style: .engraved,
                    monochromeColor: isStudioHovered ? champagneBright : champagne
                )
            }
            .padding(.horizontal, 8)
            .frame(height: 21)
            .background(
                champagne.opacity(isStudioHovered ? 0.18 : 0.10),
                in: Capsule(style: .circular)
            )
            .overlay(
                Capsule(style: .circular)
                    .strokeBorder(champagne.opacity(isStudioHovered ? 0.40 : 0.24), lineWidth: 0.6)
            )
        }
        .buttonStyle(JadePressableStyle(scale: 0.95))
        .focusEffectDisabled()
        .onHover { hovering in
            updateStudioHover(hovering)
        }
        .accessibilityLabel(resolveText("plugin.flow.cmd.openStudio"))
    }

    private func studioFooterButton(title: String, compact: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 7.5 : 8.5, style: .continuous)
        return Button {
            emit(model.openStudioActionID)
        } label: {
            HStack(spacing: 5) {
                JadeIcon(
                    name: .flow,
                    size: compact ? 9.5 : 10.5,
                    style: .engraved,
                    monochromeColor: isStudioHovered ? champagneBright : champagne
                )
                Text(title)
                    .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                    .foregroundStyle(isStudioHovered ? champagneBright : champagne.opacity(0.92))
                    .lineLimit(1)
                if !compact {
                    Spacer(minLength: 4)
                    JadeIcon(
                        name: .openExternal,
                        size: 9.5,
                        style: .engraved,
                        monochromeColor: champagne.opacity(isStudioHovered ? 0.92 : 0.65)
                    )
                }
            }
            .padding(.horizontal, compact ? 7 : 9)
            .frame(maxWidth: .infinity, minHeight: compact ? 20 : 23, maxHeight: compact ? 20 : 23)
            .background(
                champagne.opacity(isStudioHovered ? 0.15 : 0.08),
                in: shape
            )
            .overlay(
                shape.strokeBorder(
                    champagne.opacity(isStudioHovered ? 0.36 : 0.18),
                    lineWidth: 0.6
                )
            )
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .focusEffectDisabled()
        .onHover { hovering in
            updateStudioHover(hovering)
        }
        .accessibilityLabel(resolveText("plugin.flow.cmd.openStudio"))
    }

    // MARK: - Empty & Mist Redacted States

    private var emptyStateView: some View {
        let isTiny = model.layout == .compact1x1
        return VStack(spacing: isTiny ? 5 : 7) {
            JadeIcon(
                name: .flow,
                size: isTiny ? 16 : 20,
                style: .duoJade,
                material: .obsidianGold
            )
            if !isTiny {
                Text(resolveText("island.widget.flowQuickRuns.empty"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }
            Button {
                emit(model.openStudioActionID)
            } label: {
                HStack(spacing: 4) {
                    JadeIcon(name: .plus, size: 9, style: .engraved, monochromeColor: champagneBright)
                    Text(resolveText(isTiny ? "island.widget.flowQuickRuns.studioShort" : "plugin.flow.cmd.openStudio"))
                        .font(.system(size: isTiny ? 9.5 : 10.5, weight: .semibold))
                        .foregroundStyle(champagneBright)
                        .lineLimit(1)
                }
                .padding(.horizontal, isTiny ? 8 : 10)
                .frame(height: isTiny ? 20 : 23)
                .background(champagne.opacity(0.12), in: Capsule(style: .circular))
                .overlay(
                    Capsule(style: .circular)
                        .strokeBorder(champagne.opacity(0.28), lineWidth: 0.6)
                )
            }
            .buttonStyle(JadePressableStyle(scale: 0.95))
            .focusEffectDisabled()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, model.layout == .compartment ? 24 : 2)
    }

    private var mistRedactedView: some View {
        VStack(spacing: 6) {
            JadeIcon(name: .mistVeil, size: 18, style: .duoJade, material: .obsidianGold)
            Text(resolveText("island.action.mist"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(secondaryInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, model.layout == .compartment ? 24 : 4)
    }

    // MARK: - Helpers

    private func medallionAccent(for item: JadeFlowDeckItem, isPrimary: Bool) -> Color {
        if let state = item.lastRunState {
            switch state {
            case .running, .succeeded:
                return celadonGlow
            case .failed:
                return cinnabarSoft
            case .cancelled:
                return amberGlow
            }
        }
        return (isPrimary || item.isPinned) ? champagne : celadonGlow
    }

    private func statusColor(for state: JadeFlowRunState) -> Color {
        switch state {
        case .running, .succeeded: celadonGlow
        case .failed: cinnabarSoft
        case .cancelled: amberGlow
        }
    }

    private func statusDot(for state: JadeFlowRunState, size: CGFloat) -> some View {
        Circle()
            .fill(statusColor(for: state))
            .frame(width: size, height: size)
    }

    private func stepsLabel(_ count: Int) -> String {
        String(format: resolveText("island.widget.flowQuickRuns.stepsFormat"), count)
    }

    private func updateHover(_ id: String, hovering: Bool) {
        let next = hovering ? id : (hoveredItemID == id ? nil : hoveredItemID)
        if reduceMotion {
            hoveredItemID = next
        } else {
            withAnimation(.spring(duration: 0.20, bounce: 0.0)) {
                hoveredItemID = next
            }
        }
    }

    private func updateStudioHover(_ hovering: Bool) {
        if reduceMotion {
            isStudioHovered = hovering
        } else {
            withAnimation(.spring(duration: 0.20, bounce: 0.0)) {
                isStudioHovered = hovering
            }
        }
    }

    private func emit(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }
}
