import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Island 4-Size Horological Jacquard Loom Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2` · `玄曜黑金`)

extension JadeObsidianFlowDeckView {

    // MARK: - 1×1 Pocket Loom Shuttle (`掌中织梭`)

    var pocketLoom1x1View: some View {
        let palette = obsidianPalette
        let primary = model.items[0]
        let isRunning = primary.lastRunState == .running || model.runningWorkflowName != nil
        let isHovered = hoveredItemID == primary.id

        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let wheelDiameter = max(44, min(w - 26, h - 28))

            ZStack {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x7A68_696C_6975
                )

                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    emit(primary.actionID)
                } label: {
                    VStack(spacing: max(2, min(5, h * 0.04))) {
                        ZhiliuLoomEscapementWheel(
                            diameter: wheelDiameter,
                            palette: palette,
                            tickCount: 48,
                            isRunning: isRunning,
                            stepTotal: primary.stepCount,
                            activeStepIndex: isRunning ? (model.activeStepIndex ?? 0) : nil,
                            centerIcon: JadeIconName.resolve(primary.iconName, fallback: .flow),
                            showOuterCoronaSpace: isRunning
                        )
                        .scaleEffect(isHovered ? 1.035 : 1.0)
                        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)

                        Text(resolveText(primary.name))
                            .font(.system(size: h < 90 ? 9.0 : 9.8, weight: .semibold))
                            .foregroundStyle(isHovered ? palette.goldCream : palette.primaryInk.opacity(0.92))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.horizontal, 12)
                    }
                    .frame(width: w, height: h)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .onHover { updateHover(primary.id, hovering: $0) }
                .jadeTooltip(resolveText(primary.name))
                .accessibilityLabel(resolveText(primary.name))

                // Top-right gemstone status bearing on bezel shoulder (or Studio trigger on hover)
                VStack {
                    HStack {
                        Spacer(minLength: 0)
                        if let tone = jewelTone(for: isRunning ? .running : primary.lastRunState) {
                            JadeInstrumentJewel(
                                tone: tone,
                                palette: palette,
                                diameter: 6.8,
                                lit: true,
                                colletRing: true
                            )
                            .padding(.top, 11)
                            .padding(.trailing, 11)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .allowsHitTesting(false)
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    // MARK: - 2×1 Dual Weft-Track Console (`双轨经纬梭槽`)

    var dualWeftTrack2x1View: some View {
        let palette = obsidianPalette
        let visible = Array(model.items.prefix(2))
        let isRunning = model.runningWorkflowName != nil

        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let compactHeight = h < 92
            let wheelD = max(46, min(68, h - (compactHeight ? 14 : 20)))

            ZStack {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x7A68_696C_2101
                )

                HStack(spacing: 10) {
                    // Left: Loom Escapement Wheel (tap opens Flow Studio)
                    Button {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        emit(model.openStudioActionID)
                    } label: {
                        ZhiliuLoomEscapementWheel(
                            diameter: wheelD,
                            palette: palette,
                            tickCount: 48,
                            isRunning: isRunning,
                            stepTotal: isRunning ? (model.activeStepTotal ?? 3) : min(4, model.totalCount),
                            activeStepIndex: isRunning ? (model.activeStepIndex ?? 0) : nil,
                            centerReadout: isRunning
                                ? "\((model.activeStepIndex ?? 0) + 1)/\(max(1, model.activeStepTotal ?? 1))"
                                : nil,
                            showOuterCoronaSpace: isRunning
                        )
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .focusEffectDisabled()
                    .jadeTooltip(resolveText("plugin.flow.cmd.openStudio"))
                    .accessibilityLabel(resolveText("plugin.flow.cmd.openStudio"))

                    // Flush brushed-gold vertical meridian bridge separating wheel from tracks
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [palette.goldDeep.opacity(0.35), palette.goldLight.opacity(0.85), palette.goldDeep.opacity(0.35)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 1.4, height: max(30, h - 22))

                    // Right: Two recessed horizontal weft-track channels (micro brass bead chain preserves full workflow titles)
                    VStack(spacing: compactHeight ? 4.5 : 6) {
                        ForEach(visible) { item in
                            ZhiliuWeftTrackChannel(
                                item: item,
                                palette: palette,
                                isHovered: hoveredItemID == item.id,
                                showStepIcons: w >= 240,
                                maxStepIcons: 3,
                                showDuration: false,
                                compact: true,
                                reduceMotion: reduceMotion,
                                resolveText: resolveText
                            ) {
                                emit(item.actionID)
                            }
                            .onHover { updateHover(item.id, hovering: $0) }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, compactHeight ? 7 : 10)
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    // MARK: - 1×2 Vertical Jacquard Rack (`竖式提花纹板` — Newly Opened!)

    var verticalJacquardRack1x2View: some View {
        let palette = obsidianPalette
        let visible = Array(model.items.prefix(4))
        let isRunning = model.runningWorkflowName != nil

        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let wheelD = max(38, min(52, w * 0.36, h * 0.24))

            ZStack(alignment: .topTrailing) {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    chamferTopRight: 18,
                    showsCornerScrews: true,
                    grainSeed: 0x7A68_696C_1201
                )

                // Top-right 45° CNC chamfered knurled brass "Open Flow Studio" crown seated flush on bevel
                JadeInstrumentKnurledWheel(
                    width: 15,
                    height: 6.5,
                    pattern: .verticalRibs,
                    showsStemCollar: true,
                    palette: palette,
                    tooltip: resolveText("plugin.flow.cmd.openStudio")
                ) {
                    emit(model.openStudioActionID)
                }
                .rotationEffect(.degrees(45))
                .offset(x: 0.8, y: 1.5)
                .zIndex(3)

                VStack(spacing: h < 196 ? 4.5 : 6) {
                    // Top miniature Loom Escapement Wheel
                    ZhiliuLoomEscapementWheel(
                        diameter: wheelD,
                        palette: palette,
                        tickCount: 48,
                        isRunning: isRunning,
                        stepTotal: isRunning ? (model.activeStepTotal ?? 3) : 0,
                        activeStepIndex: isRunning ? (model.activeStepIndex ?? 0) : nil,
                        centerReadout: isRunning
                            ? "\((model.activeStepIndex ?? 0) + 1)/\(max(1, model.activeStepTotal ?? 1))"
                            : "\(model.totalCount)",
                        showOuterCoronaSpace: isRunning
                    )

                    // Vertical stack of 4 recessed Jacquard punch-plate strips
                    VStack(spacing: h < 196 ? 3.5 : 4.5) {
                        ForEach(visible) { item in
                            verticalPunchPlateRow(item: item, palette: palette)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Bottom micro-etched weaver's gauge hairline
                    Canvas { ctx, sz in
                        let span = max(8, sz.width - 6)
                        var base = Path()
                        base.move(to: CGPoint(x: 3, y: sz.height - 1))
                        base.addLine(to: CGPoint(x: 3 + span, y: sz.height - 1))
                        ctx.stroke(base, with: .color(palette.goldMid.opacity(0.45)), lineWidth: 0.6)
                        for i in 0...12 {
                            let x = 3 + (CGFloat(i) / 12.0) * span
                            let isMaj = i % 3 == 0
                            var tk = Path()
                            tk.move(to: CGPoint(x: x, y: sz.height - 1))
                            tk.addLine(to: CGPoint(x: x, y: sz.height - (isMaj ? 5.0 : 2.6)))
                            ctx.stroke(tk, with: .color(palette.goldMid.opacity(isMaj ? 0.72 : 0.35)), lineWidth: isMaj ? 0.7 : 0.45)
                        }
                    }
                    .frame(height: 6)
                    .allowsHitTesting(false)
                }
                .padding(.horizontal, 10)
                .padding(.top, 9)
                .padding(.bottom, 8)
            }
            .frame(width: w, height: h)
        }
    }

    private func verticalPunchPlateRow(item: JadeFlowDeckItem, palette: JadeInstrumentPalette) -> some View {
        let isHovered = hoveredItemID == item.id
        let isRunning = item.lastRunState == .running
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)

        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            emit(item.actionID)
        } label: {
            HStack(spacing: 5) {
                if let tone = jewelTone(for: item.lastRunState) {
                    JadeInstrumentJewel(tone: tone, palette: palette, diameter: 5.5, lit: true, colletRing: false)
                } else {
                    Circle()
                        .fill(item.isPinned ? palette.goldLight : palette.goldMid.opacity(0.55))
                        .frame(width: 4.5, height: 4.5)
                }

                Text(resolveText(item.name))
                    .font(.system(size: 9.4, weight: .semibold))
                    .foregroundStyle(isHovered || isRunning ? palette.goldCream : palette.primaryInk.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if item.stepCount > 0 {
                    Text("\(item.stepCount)")
                        .font(.system(size: 8.2, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isHovered ? palette.goldLight : palette.tertiaryInk)
                }
            }
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                ZStack {
                    JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 3.5)
                    if isHovered || isRunning {
                        shape.strokeBorder((isRunning ? palette.emeraldMid : palette.goldLight).opacity(0.75), lineWidth: 0.85)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { updateHover(item.id, hovering: $0) }
        .accessibilityLabel(resolveText(item.name))
    }

    // MARK: - 2×2 Master Jacquard Loom Console (`织枢提花总台` — 4 Full-Width Horizontal Weft Tracks)

    var masterJacquardConsole2x2View: some View {
        let palette = obsidianPalette
        let list = filteredItems
        let visible = Array(list.prefix(4))
        let isRunning = model.runningWorkflowName != nil

        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let compactHeight = h < 200

            ZStack(alignment: .topTrailing) {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    chamferTopRight: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x7A68_696C_2202
                )

                // Top-right 45° CNC chamfered knurled brass "Open Flow Studio" crown seated flush on bevel
                JadeInstrumentKnurledWheel(
                    width: 17,
                    height: 7.2,
                    pattern: .verticalRibs,
                    showsStemCollar: true,
                    palette: palette,
                    tooltip: resolveText("plugin.flow.cmd.openStudio")
                ) {
                    emit(model.openStudioActionID)
                }
                .rotationEffect(.degrees(45))
                .offset(x: 1.0, y: 1.2)
                .zIndex(3)

                VStack(spacing: compactHeight ? 5 : 6.5) {
                    // Top Instrument Header: Mini Loom Wheel + Brass Linkage + ALL / PINNED Vernier Switch
                    HStack(spacing: 8) {
                        Button {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            emit(model.openStudioActionID)
                        } label: {
                            ZhiliuLoomEscapementWheel(
                                diameter: compactHeight ? 28 : 32,
                                palette: palette,
                                tickCount: 36,
                                isRunning: isRunning,
                                stepTotal: 0,
                                centerReadout: isRunning
                                    ? "\((model.activeStepIndex ?? 0) + 1)/\(max(1, model.activeStepTotal ?? 1))"
                                    : "\(model.totalCount)",
                                showOuterCoronaSpace: false
                            )
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                        .focusEffectDisabled()
                        .jadeTooltip(resolveText("plugin.flow.cmd.openStudio"))

                        // Machined dogbone brass linkage arm
                        Rectangle()
                            .fill(palette.brushedGoldVertical)
                            .frame(width: 12, height: 2.2)
                            .clipShape(Capsule(style: .continuous))

                        JadeInstrumentVernierSwitch(
                            labels: [
                                resolveText("island.widget.flowQuickRuns.filter.all"),
                                resolveText("island.widget.flowQuickRuns.filter.pinned")
                            ],
                            selectedIndex: filterMode.rawValue,
                            palette: palette,
                            showsGraduationScale: !compactHeight,
                            reduceMotion: reduceMotion
                        ) { idx in
                            filterMode = ZhiliuDeckFilterMode(rawValue: idx) ?? .all
                        }
                        .frame(maxWidth: 112)

                        Spacer(minLength: 14)
                    }
                    .padding(.trailing, 14)

                    // Silk rule separating upper dial console from the 4 horizontal weft tracks
                    Rectangle()
                        .fill(palette.silkRule)
                        .frame(height: 0.7)

                    // 4 Full-Width Horizontal Weft-Track Channels (Decision A1)
                    if visible.isEmpty {
                        VStack(spacing: 4) {
                            Spacer(minLength: 0)
                            Text(resolveText("island.widget.flowQuickRuns.filter.emptyPinned"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                            Button {
                                filterMode = .all
                            } label: {
                                Text(resolveText("island.widget.flowQuickRuns.filter.all"))
                                    .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                                    .foregroundStyle(palette.goldCream)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 3)
                                    .background(palette.goldMid.opacity(0.20), in: Capsule(style: .continuous))
                                    .overlay(Capsule(style: .continuous).strokeBorder(palette.goldLight.opacity(0.45), lineWidth: 0.6))
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        VStack(spacing: compactHeight ? 4.5 : 5.5) {
                            ForEach(visible) { item in
                                ZhiliuWeftTrackChannel(
                                    item: item,
                                    palette: palette,
                                    isHovered: hoveredItemID == item.id,
                                    showStepIcons: true,
                                    maxStepIcons: w >= 280 ? 3 : 2,
                                    showDuration: w >= 286,
                                    compact: compactHeight,
                                    reduceMotion: reduceMotion,
                                    resolveText: resolveText
                                ) {
                                    emit(item.actionID)
                                }
                                .frame(maxHeight: 33)
                                .onHover { updateHover(item.id, hovering: $0) }
                            }
                            if visible.count < 4 {
                                Spacer(minLength: 0)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    // Bottom delicate telemetry silk-rule footer
                    if !compactHeight, let lastRun = model.lastRunSummary ?? (isRunning ? JadeFlowDeckLastRun(workflowName: model.runningWorkflowName ?? "", state: .running) : nil) {
                        HStack(spacing: 5) {
                            if let tone = jewelTone(for: lastRun.state) {
                                JadeInstrumentJewel(tone: tone, palette: palette, diameter: 5.0, lit: true, colletRing: false)
                            }
                            Text(resolveText(lastRun.workflowName))
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundStyle(palette.tertiaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 4)
                            if let dur = lastRun.durationLabel, !dur.isEmpty {
                                Text(dur)
                                    .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.warmGoldInk)
                            } else if lastRun.state == .running {
                                Text(resolveText("island.widget.flowQuickRuns.running"))
                                    .font(.system(size: 8.2, weight: .bold, design: .rounded))
                                    .foregroundStyle(palette.emeraldHighlight)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, compactHeight ? 8 : 10)
                .padding(.bottom, compactHeight ? 7 : 9)
            }
            .frame(width: w, height: h)
        }
    }

    // MARK: - Empty Bento State (`空织台`)

    var bentoEmptyStateView: some View {
        let palette = obsidianPalette
        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let tiny = min(w, h) < 105
            let wheelD = max(32, min(52, min(w, h) * 0.42))

            ZStack {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x7A68_696C_0000
                )

                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    emit(model.openStudioActionID)
                } label: {
                    VStack(spacing: tiny ? 3 : 6) {
                        ZhiliuLoomEscapementWheel(
                            diameter: wheelD,
                            palette: palette,
                            tickCount: 36,
                            isRunning: false,
                            centerIcon: .flow
                        )

                        if !tiny {
                            Text(resolveText("island.widget.flowQuickRuns.empty"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                        }

                        Text(resolveText(tiny ? "island.widget.flowQuickRuns.studioShort" : "plugin.flow.cmd.openStudio"))
                            .font(.system(size: tiny ? 8.8 : 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.goldCream)
                            .lineLimit(1)
                            .padding(.horizontal, tiny ? 8 : 11)
                            .padding(.vertical, tiny ? 2.5 : 3.5)
                            .background(palette.goldMid.opacity(0.18), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).strokeBorder(palette.goldLight.opacity(0.45), lineWidth: 0.65))
                    }
                    .frame(width: w, height: h)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .accessibilityLabel(resolveText("plugin.flow.cmd.openStudio"))
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}
