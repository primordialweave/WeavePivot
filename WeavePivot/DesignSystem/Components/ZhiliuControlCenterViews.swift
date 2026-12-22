import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - 1. Bespoke Song Celadon Control Center Micro-Instrument (`flowQuickRun` · `1×1` 纯圆无字 & `2×1` 胶囊)

/// Bespoke Song Celadon Liquid Glass horological Control Center tile for **织流 (`ControlCenterBuiltInID.flowQuickRun`)**.
///
/// - `1×1` (`ControlCenterTileSize.small1x1`): Strictly `64 × 64 pt` pure `Circle()` thick-rimmed Song Celadon shell
///   with **ZERO text labels** (`HOROLOGY_INSTRUMENT_STANDARD §2.1`), housing a sculpted celadon-and-gold Loom Escapement
///   Wheel + 3D angled brushed-brass shuttle + 6 o'clock glowing emerald bearing when a workflow is actively running.
/// - `2×1` (`ControlCenterTileSize.pill2x1`): `Capsule(style: .circular)` thick-rimmed Song Celadon shell with left mini
///   celadon loom wheel, title + workflow count subtitle, and trailing brushed-brass shuttle latch + drill-down chevron.
public struct ZhiliuControlCenterTile: View {
    public let title: String
    public let subtitle: String?
    public let size: ControlCenterTileSize
    public let isActive: Bool
    public let isEnabled: Bool
    public let isMistRedacted: Bool
    public let action: @MainActor () -> Void
    public let onDrillDown: (@MainActor () -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    public init(
        title: String,
        subtitle: String? = nil,
        size: ControlCenterTileSize,
        isActive: Bool,
        isEnabled: Bool = true,
        isMistRedacted: Bool = false,
        action: @escaping @MainActor () -> Void,
        onDrillDown: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.size = size
        self.isActive = isActive
        self.isEnabled = isEnabled
        self.isMistRedacted = isMistRedacted
        self.action = action
        self.onDrillDown = onDrillDown
    }

    private var palette: JadeInstrumentPalette {
        .celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
    }

    public var body: some View {
        let tooltipText: String = {
            if let subtitle, !subtitle.isEmpty { return "\(title) · \(subtitle)" }
            return title
        }()

        Group {
            switch size {
            case .small1x1:
                circularOrb1x1
            default:
                capsulePill2x1
            }
        }
        .opacity(isEnabled ? 1.0 : 0.56)
        .onHover { isHovered = $0 }
        .jadeTooltip(tooltipText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle ?? "")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - 1×1 Pure Circular Zero-Text Loom Orb (`64 × 64 pt`)

    private var circularOrb1x1: some View {
        let p = palette
        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            if let onDrillDown {
                onDrillDown()
            } else {
                action()
            }
        } label: {
            ZStack {
                JadeInstrumentCeladonShell(
                    shape: Circle(),
                    palette: p,
                    isHighlighted: isActive || isHovered,
                    brushedGoldOutline: isActive,
                    rimThickness: 4.0
                )

                ZhiliuLoomEscapementWheel(
                    diameter: 46,
                    palette: p,
                    tickCount: 36,
                    isRunning: isActive && !isMistRedacted,
                    stepTotal: 0,
                    centerIcon: isMistRedacted ? .mistVeil : nil,
                    showOuterCoronaSpace: false
                )

                if isActive && !isMistRedacted {
                    VStack {
                        Spacer(minLength: 0)
                        JadeInstrumentJewel(
                            tone: .emerald,
                            palette: p,
                            diameter: 5.5,
                            lit: true,
                            colletRing: true
                        )
                        .padding(.bottom, 3.5)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .jadeCursor(isEnabled ? .pointer : .automatic)
        .focusEffectDisabled()
        .disabled(!isEnabled)
    }

    // MARK: - 2×1 Song Celadon Loom Capsule (`158 × 64 pt`)

    private var capsulePill2x1: some View {
        let p = palette
        let shape = Capsule(style: .circular)

        return HStack(spacing: 8) {
            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                if let onDrillDown {
                    onDrillDown()
                } else {
                    action()
                }
            } label: {
                HStack(spacing: 8) {
                    ZhiliuLoomEscapementWheel(
                        diameter: 36,
                        palette: p,
                        tickCount: 36,
                        isRunning: isActive && !isMistRedacted,
                        stepTotal: 0,
                        centerIcon: isMistRedacted ? .mistVeil : nil
                    )

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(title)
                            .font(.system(size: 11.4, weight: .semibold, design: .rounded))
                            .foregroundStyle(p.primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 9.6, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isActive ? p.warmGoldInk : p.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ZhiliuBrassShuttleTrigger(
                        palette: p,
                        isHovered: isHovered,
                        isRunning: isActive && !isMistRedacted,
                        width: 18,
                        height: 9.5,
                        reduceMotion: reduceMotion
                    )

                    if onDrillDown != nil {
                        JadeIcon(
                            name: .chevronRight,
                            size: 9,
                            style: .engraved,
                            monochromeColor: p.secondaryInk.opacity(0.85)
                        )
                    }
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(shape)
            }
            .buttonStyle(JadePressableStyle(scale: 0.985))
            .jadeCursor(isEnabled ? .pointer : .automatic)
            .focusEffectDisabled()
            .disabled(!isEnabled)
        }
        .background {
            JadeInstrumentCeladonShell(
                shape: shape,
                palette: p,
                isHighlighted: isActive || isHovered,
                brushedGoldOutline: isActive,
                rimThickness: 4.2
            )
        }
    }
}

// MARK: - 2. Song Celadon Control Center Loom Deck (`flowCard` · `2×2` & `4×2` 宋瓷青玉提花台)

struct ZhiliuControlCenterDeckView: View {
    let model: JadeFlowDeckModel
    let palette: JadeInstrumentPalette
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onEmit: (String) -> Void

    @State private var hoveredID: String?

    private var isWide4x2: Bool {
        if let explicit = model.controlCenterTileSize {
            return explicit == .wide4x2
        }
        return model.layout == .wide2x1 || model.layout == .canvas2x2
    }

    private var isRunning: Bool {
        model.runningWorkflowName != nil
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        ZStack {
            JadeInstrumentCeladonShell(
                shape: shape,
                palette: palette,
                isHighlighted: isRunning,
                brushedGoldOutline: isRunning,
                rimThickness: 4.6
            )

            if model.status == .empty || model.items.isEmpty {
                emptyCeladonLoom
            } else if isWide4x2 {
                wideCeladon4x2Layout
            } else {
                compactCeladon2x2Layout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(shape)
    }

    // MARK: - 2×2 Song Celadon Loom Card (`158 × 140 pt`)

    private var compactCeladon2x2Layout: some View {
        let visible = Array(model.items.prefix(2))

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    onEmit(model.openStudioActionID)
                } label: {
                    ZhiliuLoomEscapementWheel(
                        diameter: 30,
                        palette: palette,
                        tickCount: 36,
                        isRunning: isRunning,
                        centerReadout: isRunning
                            ? "\((model.activeStepIndex ?? 0) + 1)/\(max(1, model.activeStepTotal ?? 1))"
                            : "\(model.totalCount)"
                    )
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .jadeTooltip(resolveText("plugin.flow.cmd.openStudio"))

                VStack(alignment: .leading, spacing: 1) {
                    Text(resolveText(model.title))
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                    if let lastRun = model.lastRunSummary {
                        Text(lastRun.durationLabel ?? resolveText(lastRun.workflowName))
                            .font(.system(size: 8.6, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 2)

                JadeInstrumentKnurledWheel(
                    width: 11,
                    height: 22,
                    pattern: .verticalDiamond,
                    palette: palette,
                    tooltip: resolveText("plugin.flow.cmd.openStudio")
                ) {
                    onEmit(model.openStudioActionID)
                }
            }

            Rectangle()
                .fill(palette.silkRule)
                .frame(height: 0.7)

            VStack(spacing: 5.5) {
                ForEach(visible) { item in
                    ZhiliuWeftTrackChannel(
                        item: item,
                        palette: palette,
                        isHovered: hoveredID == item.id,
                        showStepIcons: false,
                        maxStepIcons: 2,
                        showDuration: false,
                        compact: true,
                        reduceMotion: reduceMotion,
                        resolveText: resolveText
                    ) {
                        onEmit(item.actionID)
                    }
                    .frame(maxHeight: 33)
                    .onHover { hoveredID = $0 ? item.id : (hoveredID == item.id ? nil : hoveredID) }
                }
                if visible.count < 2 {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
    }

    // MARK: - 4×2 Wide Song Celadon Jacquard Bar (`328 × 140 pt`)

    private var wideCeladon4x2Layout: some View {
        let visible = Array(model.items.prefix(3))

        return HStack(spacing: 11) {
            // Left: Prominent Song Celadon Loom Escapement Wheel (tap opens Flow Studio)
            VStack(spacing: 5) {
                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    onEmit(model.openStudioActionID)
                } label: {
                    ZhiliuLoomEscapementWheel(
                        diameter: 74,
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

                Text(resolveText(model.title))
                    .font(.system(size: 8.8, weight: .bold, design: .rounded))
                    .tracking(0.5)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
            }
            .frame(width: 82)

            // Delicate Song Celadon vertical silk hairline
            Rectangle()
                .fill(palette.silkRule)
                .frame(width: 0.8)
                .padding(.vertical, 6)

            // Right: 3 Full-Width Song Celadon Recessed Weft-Track Channels
            VStack(spacing: 5.5) {
                ForEach(visible) { item in
                    ZhiliuWeftTrackChannel(
                        item: item,
                        palette: palette,
                        isHovered: hoveredID == item.id,
                        showStepIcons: true,
                        maxStepIcons: 3,
                        showDuration: false,
                        compact: true,
                        reduceMotion: reduceMotion,
                        resolveText: resolveText
                    ) {
                        onEmit(item.actionID)
                    }
                    .frame(maxHeight: 33)
                    .onHover { hoveredID = $0 ? item.id : (hoveredID == item.id ? nil : hoveredID) }
                }
                if visible.count < 3 {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var emptyCeladonLoom: some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            onEmit(model.openStudioActionID)
        } label: {
            VStack(spacing: 6) {
                ZhiliuLoomEscapementWheel(
                    diameter: 46,
                    palette: palette,
                    tickCount: 36,
                    centerIcon: .flow
                )
                Text(resolveText("island.widget.flowQuickRuns.empty"))
                    .font(.system(size: 10.2, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .focusEffectDisabled()
    }
}
