import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Independent Yishu Compartment (`独立译枢舱` · State 01 静译待命态 ↔ State 02 双语成译展卷态)

/// Notch-fused Obsidian Gold independent compartment for **译枢 (Yishu / WeaveTranslatePlugin)**.
///
/// Architectural Contract (`HOROLOGY_INSTRUMENT_STANDARD` + `HANDOFF.MD`):
/// - `JadeInstrumentObsidianShell` is strictly mounted inside `.background { ... }` so dynamic-height
///   measurement (`NSHostingController.sizeThatFits`) fits content tightly without greedy stretching.
/// - **State 01 · Quiet Rosetta Deck**: Left 60-tick Twin-Hemisphere Rosetta Dial + bottom knurled brass
///   Clipboard Translate trigger; Right 5-engine CNC selector turret + `译文 / 双语` vernier + warm-gold
///   engraved inline text input slot + calm drag-to-translate footer.
/// - **State 02 · Engraved Bilingual Folio / Missing Pack Alert (Deformation is State)**:
///   When a translation is ready (`status == .translated`), the left Rosetta dial ignites a circular 4-layer
///   static emerald corona (`0%` CPU) displaying the active pair (`EN ⇄ 简中`), while the right lower chamber
///   unfolds a silk-ruled engraved bilingual folio with brushed-brass Copy / Save to Desk / Pin / Clear studs.
///   When an offline pack is missing, the dial shifts to warm amber and deploys the Language Settings latch.
struct YishuCompartmentDeckView: View {
    let model: JadeTranslateDeckModel
    @Binding var draftText: String
    let palette: JadeInstrumentPalette
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onEmit: (String) -> Void
    let onSubmitDraft: () -> Void

    private var isTranslated: Bool {
        model.status == .translated && !model.translatedText.isEmpty
    }

    private var isMissingPack: Bool {
        model.status == .missingLanguagePack
    }

    private var coronaTone: JadeInstrumentJewelTone? {
        if isTranslated { return .emerald }
        if isMissingPack || model.status == .error { return .amber }
        return nil
    }

    private var primaryLanguageActionID: String {
        isTranslated ? model.swapLanguagesActionID : model.cycleTargetActionID
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            // LEFT CHAMBER: 60-Tick Twin-Hemisphere Rosetta Dial + Clipboard Quick-Translate Stud
            leftRosettaChamber

            // TWIN-RIVET VERTICAL BRASS DIVIDER
            verticalRivetedDivider

            // RIGHT CHAMBER: 5-Engine Turret + Engraving Input + State 01/02 Bilingual Folio
            rightTranscriberConsole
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
                grainSeed: 0x7969_7368_C001
            )
        }
        .animation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion), value: model.status)
    }

    // MARK: - Left Chamber (`双半球通译盘`)

    private var leftRosettaChamber: some View {
        VStack(spacing: 8) {
            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onEmit(primaryLanguageActionID)
            } label: {
                YishuRosettaDial(
                    diameter: 108,
                    palette: palette,
                    targetCode: model.targetShortCode,
                    sourceCode: model.sourceShortCode,
                    engineIconName: model.activeEngineIconName,
                    tickCount: 60,
                    coronaTone: coronaTone,
                    showOuterCoronaSpace: true
                )
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .focusEffectDisabled()
            .jadeTooltip(model.pairDisplayLabel ?? resolveText("plugin.translate.cmd.cycleTarget"))
            .accessibilityLabel(model.pairDisplayLabel ?? resolveText("plugin.translate.cmd.cycleTarget"))

            // Bottom tactile Clipboard Translate capsule with recessed knurl bar
            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onEmit(model.translateClipboardActionID)
            } label: {
                HStack(spacing: 5.5) {
                    JadeIcon(name: .clipboard, size: 10, style: .engraved, monochromeColor: palette.goldLight)
                    Text(resolveText("plugin.translate.action.clipboardShort"))
                        .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                        .tracking(0.3)
                        .foregroundStyle(palette.goldCream)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background {
                    JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: palette, overhangHeight: 3.5)
                }
                .overlay(Capsule(style: .continuous).strokeBorder(palette.goldMid.opacity(0.42), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .focusEffectDisabled()
            .jadeTooltip(resolveText("plugin.translate.cmd.clipboard"))
            .accessibilityLabel(resolveText("plugin.translate.cmd.clipboard"))
        }
        .frame(width: 116)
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
                .frame(minHeight: 84)
            JadeInstrumentScrew(palette: palette, diameter: 4.4, slotAngle: 36)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Right Chamber (`五枢引擎 + 刻字槽 + 双语展卷`)

    private var rightTranscriberConsole: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Top Instrument Rail: 5-Engine CNC Selector Turret + Bilingual Vernier Switch
            HStack(alignment: .center, spacing: 8) {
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

                Spacer(minLength: 4)

                JadeInstrumentVernierSwitch(
                    labels: [
                        resolveText("plugin.translate.output.translatedOnly"),
                        resolveText("plugin.translate.output.bilingual")
                    ],
                    selectedIndex: model.isBilingual ? 1 : 0,
                    palette: palette,
                    showsGraduationScale: false,
                    reduceMotion: reduceMotion
                ) { idx in
                    let wantsBilingual = idx == 1
                    if wantsBilingual != model.isBilingual {
                        onEmit(model.toggleBilingualActionID)
                    }
                }
                .frame(width: 96)

                YishuLanguageFlipBridge(
                    sourceLabel: model.sourceShortCode ?? "Auto",
                    targetLabel: model.targetShortCode,
                    palette: palette,
                    tooltip: resolveText(isTranslated ? "plugin.translate.action.swap" : "plugin.translate.cmd.cycleTarget")
                ) {
                    onEmit(primaryLanguageActionID)
                }
            }

            // Middle: Warm-Gold Engraved Inline Input Slot
            YishuEngravingInputSlot(
                text: $draftText,
                placeholder: resolveText("plugin.translate.input.placeholder"),
                palette: palette,
                fontSize: 11.2,
                compact: false,
                isPreviewMode: model.isPreviewMode,
                submitTooltip: resolveText("plugin.translate.action.translate"),
                onSubmit: onSubmitDraft
            )

            // Lower Chamber: State 01 Calm Ready Bar <-> State 02 Engraved Bilingual Folio / Missing Pack
            if isMissingPack {
                missingPackChamber
            } else if isTranslated {
                translatedFolioChamber
            } else {
                quietReadyChamber
            }
        }
    }

    private var quietReadyChamber: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return HStack(spacing: 8) {
            JadeInstrumentJewel(
                tone: model.status == .error ? .amber : .emerald,
                palette: palette,
                diameter: 5.8,
                lit: true,
                colletRing: false
            )
            Text(resolveText(model.statusMessageKey ?? "plugin.translate.empty"))
                .font(.system(size: 10.2, weight: .medium))
                .foregroundStyle(model.status == .error ? palette.amberHighlight : palette.secondaryInk)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(resolveText(model.activeEngineTitleKey))
                .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.warmGoldInk)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(palette.goldMid.opacity(0.14), in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).strokeBorder(palette.goldMid.opacity(0.32), lineWidth: 0.6))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background {
            JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 4.0)
        }
    }

    private var translatedFolioChamber: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 7) {
            // Folio Header: Pair badge + Active Engine badge
            HStack(spacing: 6) {
                JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: 5.8, lit: true, colletRing: true)
                Text(model.pairDisplayLabel ?? "\(model.sourceShortCode ?? "Auto") → \(model.targetShortCode)")
                    .font(.system(size: 9.2, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.warmGoldInk)
                    .lineLimit(1)
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    JadeIcon(
                        name: JadeIconName.resolve(model.activeEngineIconName, fallback: .engineAppleLocal),
                        size: 9.5,
                        style: .engraved,
                        monochromeColor: palette.goldLight
                    )
                    Text(resolveText(model.activeEngineTitleKey))
                        .font(.system(size: 8.6, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                }
            }

            if model.isBilingual && !model.sourceText.isEmpty {
                Text(model.sourceText)
                    .font(.system(size: 10.2, weight: .regular))
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(palette.silkRule)
                    .frame(height: 0.7)
            }

            Text(model.translatedText)
                .font(.system(size: 12.0, weight: .semibold))
                .foregroundStyle(palette.goldCream)
                .lineLimit(model.isBilingual ? 3 : 4)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Bottom Tactile Action Studs: Copy · Save to Desk · Pin to Screen · Clear
            HStack(spacing: 6) {
                YishuMicroActionStud(
                    icon: .copy,
                    title: resolveText("plugin.translate.action.copy"),
                    tooltip: resolveText("plugin.translate.action.copy"),
                    palette: palette,
                    prominent: true
                ) {
                    onEmit(model.copyResultActionID)
                }

                YishuMicroActionStud(
                    icon: .saveToDesk,
                    title: resolveText("plugin.translate.action.saveToDesk"),
                    tooltip: resolveText("plugin.translate.action.saveToDesk"),
                    palette: palette
                ) {
                    onEmit(model.saveToDeskActionID)
                }

                YishuMicroActionStud(
                    icon: .pinOnScreen,
                    title: resolveText("plugin.translate.action.pin"),
                    tooltip: resolveText("plugin.translate.action.pin"),
                    palette: palette
                ) {
                    onEmit(model.pinToScreenActionID)
                }

                Spacer(minLength: 4)

                YishuMicroActionStud(
                    icon: .clearRecent,
                    tooltip: resolveText("plugin.translate.action.clear"),
                    palette: palette
                ) {
                    onEmit(model.clearActionID)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background {
            ZStack {
                JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 5.5)
                shape
                    .fill(
                        RadialGradient(
                            colors: [palette.emeraldMid.opacity(0.11), palette.emeraldMid.opacity(0.0)],
                            center: UnitPoint(x: 0.22, y: 0.25),
                            startRadius: 4,
                            endRadius: 170
                        )
                    )
                shape.strokeBorder(palette.emeraldMid.opacity(0.55), lineWidth: 0.95)
            }
        }
    }

    private var missingPackChamber: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return HStack(spacing: 10) {
            JadeInstrumentJewel(tone: .amber, palette: palette, diameter: 7.5, lit: true, colletRing: true)
            VStack(alignment: .leading, spacing: 2.5) {
                Text(resolveText(model.statusMessageKey ?? "capture.vision.translation.packMissing"))
                    .font(.system(size: 10.6, weight: .bold))
                    .foregroundStyle(palette.amberHighlight)
                    .lineLimit(1)
                if let pair = model.pairDisplayLabel {
                    Text(pair)
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            YishuMicroActionStud(
                icon: .settings,
                title: resolveText("plugin.translate.action.languageSettings"),
                tooltip: resolveText("plugin.translate.action.languageSettings"),
                palette: palette,
                prominent: true,
                amberTone: true
            ) {
                onEmit(model.openLanguageSettingsActionID)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background {
            ZStack {
                JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 5.0)
                shape
                    .fill(
                        RadialGradient(
                            colors: [palette.amberMid.opacity(0.14), palette.amberMid.opacity(0.0)],
                            center: UnitPoint(x: 0.20, y: 0.50),
                            startRadius: 4,
                            endRadius: 150
                        )
                    )
                shape.strokeBorder(palette.amberHighlight.opacity(0.75), lineWidth: 1.05)
            }
        }
    }
}
