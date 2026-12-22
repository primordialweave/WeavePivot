import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Independent Zhiliu Compartment (`独立织流舱` · State 01 静织列阵态 ↔ State 02 行梭织造态)

/// Notch-fused Obsidian Gold independent compartment for **织流 (Zhiliu / FlowPlugin)**.
///
/// Architectural Contract (`HOROLOGY_INSTRUMENT_STANDARD` + `HANDOFF.MD`):
/// - `JadeInstrumentObsidianShell` is strictly mounted inside `.background { ... }` so dynamic-height
///   measurement (`NSHostingController.sizeThatFits`) fits the content's exact intrinsic height cleanly.
/// - **State 01 · Quiet Loom Rack**: Left 60-tick Loom Escapement Wheel + bottom knurled brass Studio roller;
///   Right `ALL · PINNED` mechanical vernier + machined recessed horizontal weft-track rack.
/// - **State 02 · Active Shuttle Transit (Deformation is State)**: When `model.runningWorkflowName != nil`,
///   the left wheel ignites a circular 4-layer static warm-amber corona (`0%` CPU) showing live step cadence (`2/3`),
///   while the top of the right stage mechanically deploys the **Live Shuttle Transit Track** (completed emerald
///   beads → active 3D brushed-gold Brass Shuttle → pending hollow brass rings) flanked by a Cinnabar-inset
///   CNC **`STOP` Brass Latch** wired directly to `cancelRunActionID`, as inactive tracks recede into depth below.
struct ZhiliuCompartmentDeckView: View {
    let model: JadeFlowDeckModel
    let palette: JadeInstrumentPalette
    @Binding var filterMode: ZhiliuDeckFilterMode
    @Binding var hoveredItemID: String?
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onEmit: (String) -> Void

    private var isLiveTransit: Bool {
        model.runningWorkflowName != nil
    }

    private var activeStepTotal: Int {
        if let total = model.activeStepTotal, total > 0 { return total }
        if let activeID = model.activeWorkflowID,
           let matched = model.items.first(where: { $0.id == activeID }),
           matched.stepCount > 0 {
            return matched.stepCount
        }
        return max(1, model.items.first?.stepCount ?? 3)
    }

    private var activeStepIndex: Int {
        min(max(0, model.activeStepIndex ?? 0), activeStepTotal - 1)
    }

    private var activeStepIcons: [String] {
        if let icons = model.activeStepIcons, !icons.isEmpty { return icons }
        if let activeID = model.activeWorkflowID,
           let matched = model.items.first(where: { $0.id == activeID }),
           !matched.stepIconNames.isEmpty {
            return matched.stepIconNames
        }
        return model.items.first?.stepIconNames ?? []
    }

    private var visibleWorkflows: [JadeFlowDeckItem] {
        let base: [JadeFlowDeckItem] = switch filterMode {
        case .all:
            model.items
        case .pinned:
            model.items.filter { $0.isPinned || $0.isPinnedToIslandDrop }
        }
        return Array(base.prefix(isLiveTransit ? 3 : 4))
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            // LEFT CHAMBER: 60-Tick Jacquard Loom Escapement Wheel + Knurled Studio Roller
            leftWheelChamber

            // TWIN-RIVET VERTICAL BRASS DIVIDER
            verticalRivetedDivider

            // RIGHT CHAMBER: State 01 Quiet Loom Rack <-> State 02 Live Shuttle Transit Deck
            rightLoomConsole
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            JadeInstrumentObsidianShell(
                palette: palette,
                cornerRadius: 24,
                showsCornerScrews: true,
                doubleGoldRim: true,
                grainSeed: 0x7A68_696C_C001
            )
        }
        .animation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion), value: isLiveTransit)
    }

    // MARK: - Left Chamber (`步进织轮仪`)

    private var leftWheelChamber: some View {
        VStack(spacing: 8) {
            ZhiliuLoomEscapementWheel(
                diameter: 108,
                palette: palette,
                tickCount: 60,
                isRunning: isLiveTransit,
                stepTotal: isLiveTransit ? activeStepTotal : min(5, model.totalCount),
                activeStepIndex: isLiveTransit ? activeStepIndex : nil,
                centerReadout: isLiveTransit ? "\(activeStepIndex + 1)/\(activeStepTotal)" : "\(model.totalCount)",
                showOuterCoronaSpace: true
            )

            // Recessed tactile Studio trigger bar (replaces flat generic Open Studio button)
            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onEmit(model.openStudioActionID)
            } label: {
                HStack(spacing: 6) {
                    JadeInstrumentKnurledWheel(
                        width: 14,
                        height: 8,
                        pattern: .verticalRibs,
                        showsStemCollar: false,
                        palette: palette,
                        tooltip: resolveText("plugin.flow.cmd.openStudio")
                    ) {
                        onEmit(model.openStudioActionID)
                    }
                    .allowsHitTesting(false)

                    Text(resolveText("island.widget.flowQuickRuns.studioShort"))
                        .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                        .tracking(0.35)
                        .foregroundStyle(palette.goldCream)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    JadeInstrumentRecessedWell(
                        shape: Capsule(style: .continuous),
                        palette: palette,
                        overhangHeight: 3.5
                    )
                }
                .overlay(Capsule(style: .continuous).strokeBorder(palette.goldMid.opacity(0.42), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .focusEffectDisabled()
            .jadeTooltip(resolveText("plugin.flow.cmd.openStudio"))
            .accessibilityLabel(resolveText("plugin.flow.cmd.openStudio"))
        }
        .frame(width: 118)
    }

    private var verticalRivetedDivider: some View {
        VStack(spacing: 5) {
            JadeInstrumentScrew(palette: palette, diameter: 4.4, slotAngle: -28)
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [palette.goldDeep.opacity(0.20), palette.goldMid.opacity(0.65), palette.goldDeep.opacity(0.20)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 1.0)
                .frame(minHeight: 82)
            JadeInstrumentScrew(palette: palette, diameter: 4.4, slotAngle: 36)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Right Chamber (`静织列阵 ↔ 行梭织造形变`)

    private var rightLoomConsole: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isLiveTransit {
                // STATE 02 · DEPLOYED LIVE SHUTTLE TRANSIT DECK + CINNABAR STOP LATCH
                liveShuttleTransitDeck
            } else {
                // STATE 01 · HEADER VERNIER & TELEMETRY RAIL
                state01HeaderRail
            }

            if model.status == .empty || model.items.isEmpty {
                compartmentEmptyRack
            } else if visibleWorkflows.isEmpty {
                HStack(spacing: 8) {
                    Text(resolveText("island.widget.flowQuickRuns.filter.emptyPinned"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.secondaryInk)
                    Button {
                        filterMode = .all
                    } label: {
                        Text(resolveText("island.widget.flowQuickRuns.filter.all"))
                            .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.goldCream)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(palette.goldMid.opacity(0.20), in: Capsule(style: .continuous))
                            .overlay(Capsule(style: .continuous).strokeBorder(palette.goldLight.opacity(0.48), lineWidth: 0.65))
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
            } else {
                VStack(spacing: isLiveTransit ? 4.5 : 5.5) {
                    ForEach(visibleWorkflows) { item in
                        ZhiliuWeftTrackChannel(
                            item: item,
                            palette: palette,
                            isHovered: hoveredItemID == item.id,
                            showStepIcons: !isLiveTransit,
                            maxStepIcons: 4,
                            showDuration: !isLiveTransit,
                            compact: isLiveTransit,
                            reduceMotion: reduceMotion,
                            resolveText: resolveText
                        ) {
                            onEmit(item.actionID)
                        }
                        .frame(height: isLiveTransit ? 25 : 31)
                        .onHover { hovering in
                            let next = hovering ? item.id : (hoveredItemID == item.id ? nil : hoveredItemID)
                            hoveredItemID = next
                        }
                    }
                }
                .opacity(isLiveTransit ? 0.56 : 1.0)
            }
        }
    }

    private var state01HeaderRail: some View {
        HStack(alignment: .center, spacing: 10) {
            JadeInstrumentVernierSwitch(
                labels: [
                    resolveText("island.widget.flowQuickRuns.filter.all"),
                    resolveText("island.widget.flowQuickRuns.filter.pinned")
                ],
                selectedIndex: filterMode.rawValue,
                palette: palette,
                showsGraduationScale: true,
                reduceMotion: reduceMotion
            ) { idx in
                filterMode = ZhiliuDeckFilterMode(rawValue: idx) ?? .all
            }
            .frame(width: 118)

            Spacer(minLength: 4)

            if let lastRun = model.lastRunSummary {
                HStack(spacing: 5) {
                    JadeInstrumentJewel(
                        tone: lastRun.state == .failed ? .cinnabar : (lastRun.state == .cancelled ? .amber : .emerald),
                        palette: palette,
                        diameter: 5.5,
                        lit: true,
                        colletRing: false
                    )
                    Text(resolveText(lastRun.workflowName))
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let duration = lastRun.durationLabel, !duration.isEmpty {
                        Text(duration)
                            .font(.system(size: 9.0, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.warmGoldInk)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background {
                    JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: palette, overhangHeight: 2.5)
                }
            }
        }
    }

    /// State 02 deployed horological shuttle-transit strip with live step beads + Cinnabar STOP brass latch.
    private var liveShuttleTransitDeck: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let runningName = model.runningWorkflowName ?? resolveText("island.widget.flowQuickRuns.running")

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    JadeInstrumentJewel(tone: .amber, palette: palette, diameter: 6.5, lit: true, colletRing: true)
                    Text(resolveText(runningName))
                        .font(.system(size: 11.2, weight: .bold))
                        .foregroundStyle(palette.goldCream)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 4)
                    Text("\(activeStepIndex + 1) / \(activeStepTotal)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.amberHighlight)
                }

                ZhiliuSerialWeftChain(
                    stepIcons: activeStepIcons,
                    totalSteps: activeStepTotal,
                    maxVisible: 5,
                    density: .liveTransit(activeIndex: activeStepIndex, totalSteps: activeStepTotal),
                    palette: palette
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Deployed Cinnabar-inset CNC STOP Brass Latch (`止梭`)
            ZhiliuStopShuttleLatch(
                label: resolveText("island.widget.flowQuickRuns.stop"),
                palette: palette
            ) {
                onEmit(model.cancelRunActionID ?? "cancelRun")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background {
            ZStack {
                JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 6.5)
                // Subtle warm amber internal chamber catchlight (strictly same-hue 0.0 terminal, zero .clear)
                shape
                    .fill(
                        RadialGradient(
                            colors: [palette.amberMid.opacity(0.14), palette.amberMid.opacity(0.0)],
                            center: UnitPoint(x: 0.35, y: 0.5),
                            startRadius: 4,
                            endRadius: 150
                        )
                    )
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [palette.amberHighlight.opacity(0.82), palette.goldMid.opacity(0.55), palette.goldDeep.opacity(0.50)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.15
                    )
            }
        }
    }

    private var compartmentEmptyRack: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(resolveText("island.widget.flowQuickRuns.empty"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(2)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
