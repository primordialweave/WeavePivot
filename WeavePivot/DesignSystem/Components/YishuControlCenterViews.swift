import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - 1. Bespoke Song Celadon Control Center Micro-Instrument (`translateQuick` · `1×1` 纯圆无字 & `2×1` 胶囊)

/// Bespoke Song Celadon Liquid Glass horological Control Center tile for **译枢 (`ControlCenterBuiltInID.translateQuick`)**.
///
/// - `1×1` (`ControlCenterTileSize.small1x1`): Strictly `64 × 64 pt` pure `Circle()` thick-rimmed Song Celadon shell
///   with **ZERO text labels** (`HOROLOGY_INSTRUMENT_STANDARD §2.1`), housing a sculpted celadon-and-gold Rosetta Dial
///   with twin bidirectional transfer arcs, central active engine crest, and 6 o'clock glowing emerald bearing when active.
/// - `2×1` (`ControlCenterTileSize.pill2x1`): `Capsule(style: .circular)` thick-rimmed Song Celadon shell with left mini
///   celadon Rosetta Dial, title + target language subtitle, and trailing brushed-brass flip coin + drill-down chevron.
public struct YishuControlCenterTile: View {
    public let title: String
    public let subtitle: String?
    public let engineIconName: String
    public let size: ControlCenterTileSize
    public let isActive: Bool
    public let isEnabled: Bool
    public let isMistRedacted: Bool
    public let action: @MainActor () -> Void
    public let onDrillDown: (@MainActor () -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    public init(
        title: String,
        subtitle: String? = nil,
        engineIconName: String = "engineAppleLocal",
        size: ControlCenterTileSize,
        isActive: Bool,
        isEnabled: Bool = true,
        isMistRedacted: Bool = false,
        action: @escaping @MainActor () -> Void,
        onDrillDown: (@MainActor () -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.engineIconName = engineIconName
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

    // MARK: - 1×1 Pure Circular Zero-Text Rosetta Orb (`64 × 64 pt`)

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

                YishuRosettaDial(
                    diameter: 46,
                    palette: p,
                    targetCode: "",
                    engineIconName: isMistRedacted ? "mistVeil" : engineIconName,
                    tickCount: 36,
                    coronaTone: isActive && !isMistRedacted ? .emerald : nil,
                    showOuterCoronaSpace: false,
                    showCenterText: false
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

    // MARK: - 2×1 Song Celadon Rosetta Capsule (`158 × 64 pt`)

    private var capsulePill2x1: some View {
        let p = palette
        let shape = Capsule(style: .circular)

        return Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            if let onDrillDown {
                onDrillDown()
            } else {
                action()
            }
        } label: {
            HStack(spacing: 6.5) {
                YishuRosettaDial(
                    diameter: 36,
                    palette: p,
                    targetCode: "",
                    engineIconName: isMistRedacted ? "mistVeil" : engineIconName,
                    tickCount: 36,
                    showCenterText: false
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
                            .foregroundStyle(isActive ? p.warmGoldInk : p.secondaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Sculpted brushed-gold swap pivot coin
                ZStack {
                    Circle()
                        .fill(p.brushedGoldVertical)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(p.goldCream.opacity(0.85), lineWidth: 0.6))
                        .shadow(color: p.dropShadow.opacity(0.45), radius: 1.5, y: 0.8)
                    JadeIcon(
                        name: .swapHorizontal,
                        size: 9.5,
                        style: .engraved,
                        monochromeColor: p.goldBronzeShadow
                    )
                }

                if onDrillDown != nil {
                    JadeIcon(
                        name: .chevronRight,
                        size: 9,
                        style: .engraved,
                        monochromeColor: p.secondaryInk.opacity(0.85)
                    )
                }
            }
            .padding(.horizontal, 8.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(shape)
        }
        .buttonStyle(JadePressableStyle(scale: 0.985))
        .jadeCursor(isEnabled ? .pointer : .automatic)
        .focusEffectDisabled()
        .disabled(!isEnabled)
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

// MARK: - 2. Song Celadon Control Center Rosetta Deck (`translateCard` · `2×2` & `4×2` 宋瓷青玉译台)

struct YishuControlCenterDeckView: View {
    let model: JadeTranslateDeckModel
    @Binding var draftText: String
    let palette: JadeInstrumentPalette
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onEmit: (String) -> Void
    let onSubmitDraft: () -> Void

    private var isWide4x2: Bool {
        if let explicit = model.controlCenterTileSize {
            return explicit == .wide4x2
        }
        return model.layout == .wide2x1 || model.layout == .canvas2x2
    }

    private var isTranslated: Bool {
        model.status == .translated && !model.translatedText.isEmpty
    }

    private var primaryLanguageActionID: String {
        isTranslated ? model.swapLanguagesActionID : model.cycleTargetActionID
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        ZStack {
            JadeInstrumentCeladonShell(
                shape: shape,
                palette: palette,
                isHighlighted: isTranslated,
                brushedGoldOutline: isTranslated,
                rimThickness: 4.6
            )

            if isWide4x2 {
                wideCeladon4x2Layout
            } else {
                compactCeladon2x2Layout
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(shape)
    }

    // MARK: - 2×2 Song Celadon Rosetta Card (`158 × 140 pt`)

    private var compactCeladon2x2Layout: some View {
        VStack(alignment: .leading, spacing: 6.5) {
            HStack(spacing: 6) {
                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    onEmit(primaryLanguageActionID)
                } label: {
                    YishuRosettaDial(
                        diameter: 30,
                        palette: palette,
                        targetCode: model.targetShortCode,
                        engineIconName: model.activeEngineIconName,
                        tickCount: 36
                    )
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .jadeTooltip(model.pairDisplayLabel ?? resolveText("plugin.translate.cmd.cycleTarget"))

                VStack(alignment: .leading, spacing: 1) {
                    Text(resolveText(model.title))
                        .font(.system(size: 10.4, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(1)
                    Text(resolveText(model.activeEngineTitleKey))
                        .font(.system(size: 8.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                JadeInstrumentKnurledWheel(
                    width: 11,
                    height: 22,
                    pattern: .verticalDiamond,
                    palette: palette,
                    tooltip: resolveText("plugin.translate.cmd.clipboard")
                ) {
                    onEmit(model.translateClipboardActionID)
                }
            }

            Rectangle()
                .fill(palette.silkRule)
                .frame(height: 0.7)

            // Recessed Song Celadon Translation Well
            VStack(alignment: .leading, spacing: 4) {
                if isTranslated {
                    Text(model.translatedText)
                        .font(.system(size: 10.6, weight: .semibold))
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        YishuMicroActionStud(
                            icon: .copy,
                            title: resolveText("plugin.translate.action.copy"),
                            tooltip: resolveText("plugin.translate.action.copy"),
                            palette: palette,
                            prominent: true
                        ) {
                            onEmit(model.copyResultActionID)
                        }
                        Spacer(minLength: 0)
                        YishuMicroActionStud(
                            icon: .clipboard,
                            tooltip: resolveText("plugin.translate.cmd.clipboard"),
                            palette: palette
                        ) {
                            onEmit(model.translateClipboardActionID)
                        }
                    }
                } else {
                    Text(resolveText(model.statusMessageKey ?? "plugin.translate.empty"))
                        .font(.system(size: 9.6, weight: .medium))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 0)
                    YishuMicroActionStud(
                        icon: .clipboard,
                        title: resolveText("plugin.translate.action.clipboardShort"),
                        tooltip: resolveText("plugin.translate.cmd.clipboard"),
                        palette: palette,
                        prominent: true
                    ) {
                        onEmit(model.translateClipboardActionID)
                    }
                }
            }
            .padding(7.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                JadeInstrumentRecessedWell(
                    shape: RoundedRectangle(cornerRadius: 11, style: .continuous),
                    palette: palette,
                    overhangHeight: 4.0
                )
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
    }

    // MARK: - 4×2 Wide Song Celadon Bilingual Console (`328 × 140 pt`)

    private var wideCeladon4x2Layout: some View {
        HStack(spacing: 11) {
            // Left: Prominent Song Celadon 48-Tick Rosetta Dial
            VStack(spacing: 5) {
                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    onEmit(primaryLanguageActionID)
                } label: {
                    YishuRosettaDial(
                        diameter: 74,
                        palette: palette,
                        targetCode: model.targetShortCode,
                        sourceCode: model.sourceShortCode,
                        engineIconName: model.activeEngineIconName,
                        tickCount: 48,
                        coronaTone: isTranslated ? .emerald : nil,
                        showOuterCoronaSpace: isTranslated
                    )
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .jadeTooltip(model.pairDisplayLabel ?? resolveText("plugin.translate.cmd.cycleTarget"))

                Text(model.pairDisplayLabel ?? model.targetShortCode)
                    .font(.system(size: 8.6, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
            }
            .frame(width: 82)

            Rectangle()
                .fill(palette.silkRule)
                .frame(width: 0.8)
                .padding(.vertical, 6)

            // Right: 5-Engine Turret + Inline Input + Song Celadon Result Strip
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if !model.engineOptions.isEmpty {
                        YishuEngineTurretBar(
                            options: model.engineOptions,
                            palette: palette,
                            compact: true,
                            resolveText: resolveText
                        ) { actionID in
                            onEmit(actionID)
                        }
                    }
                    Spacer(minLength: 2)
                    YishuMicroActionStud(
                        icon: .clipboard,
                        tooltip: resolveText("plugin.translate.cmd.clipboard"),
                        palette: palette
                    ) {
                        onEmit(model.translateClipboardActionID)
                    }
                }

                YishuEngravingInputSlot(
                    text: $draftText,
                    placeholder: resolveText("plugin.translate.input.placeholder"),
                    palette: palette,
                    fontSize: 10.2,
                    compact: true,
                    isPreviewMode: model.isPreviewMode,
                    submitTooltip: resolveText("plugin.translate.action.translate"),
                    onSubmit: onSubmitDraft
                )

                // Recessed translation output strip
                HStack(spacing: 6) {
                    Text(
                        isTranslated
                            ? model.translatedText.replacingOccurrences(of: "\n", with: " ")
                            : resolveText(model.statusMessageKey ?? "plugin.translate.empty")
                    )
                    .font(.system(size: 10.4, weight: isTranslated ? .semibold : .medium))
                    .foregroundStyle(isTranslated ? palette.primaryInk : palette.secondaryInk)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if isTranslated {
                        YishuMicroActionStud(
                            icon: .copy,
                            tooltip: resolveText("plugin.translate.action.copy"),
                            palette: palette,
                            prominent: true
                        ) {
                            onEmit(model.copyResultActionID)
                        }
                        YishuMicroActionStud(
                            icon: .pinOnScreen,
                            tooltip: resolveText("plugin.translate.action.pin"),
                            palette: palette
                        ) {
                            onEmit(model.pinToScreenActionID)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background {
                    JadeInstrumentRecessedWell(
                        shape: RoundedRectangle(cornerRadius: 10, style: .continuous),
                        palette: palette,
                        overhangHeight: 3.5
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
