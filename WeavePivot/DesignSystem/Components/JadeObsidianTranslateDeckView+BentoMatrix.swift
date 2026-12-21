import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Island 4-Size Horological Rosetta Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2` · `玄曜黑金`)

extension JadeObsidianTranslateDeckView {

    // MARK: - 1×1 Pocket Rosetta Seal (`掌中通译印`)

    var pocketRosetta1x1View: some View {
        let palette = obsidianPalette

        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let wheelD = max(44, min(w - 30, h - 34))

            ZStack {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x7969_7368_1101
                )

                VStack(spacing: max(3, min(6, h * 0.045))) {
                    // Main Rosetta Dial: tap swaps / cycles target language
                    Button {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        emit(primaryLanguageActionID)
                    } label: {
                        YishuRosettaDial(
                            diameter: wheelD,
                            palette: palette,
                            targetCode: model.targetShortCode,
                            sourceCode: model.sourceShortCode,
                            engineIconName: model.activeEngineIconName,
                            tickCount: 48,
                            coronaTone: dialCoronaTone,
                            showOuterCoronaSpace: dialCoronaTone != nil
                        )
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .focusEffectDisabled()
                    .jadeTooltip(model.pairDisplayLabel ?? resolveText(model.title))

                    // Bottom brushed-brass one-tap Clipboard Translate bar
                    YishuMicroActionStud(
                        icon: .clipboard,
                        title: resolveText("plugin.translate.action.clipboardShort"),
                        tooltip: resolveText("plugin.translate.cmd.clipboard"),
                        palette: palette,
                        prominent: true
                    ) {
                        emit(model.translateClipboardActionID)
                    }
                }
                .frame(width: w, height: h)

                // Top-right status jewel bearing
                if let tone = dialCoronaTone {
                    VStack {
                        HStack {
                            Spacer(minLength: 0)
                            JadeInstrumentJewel(tone: tone, palette: palette, diameter: 6.4, lit: true, colletRing: true)
                                .padding(.top, 11)
                                .padding(.trailing, 11)
                        }
                        Spacer(minLength: 0)
                    }
                    .allowsHitTesting(false)
                }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    // MARK: - 2×1 Quick Transcriber Bar (`横式速译槽`)

    var quickTranscriber2x1View: some View {
        let palette = obsidianPalette

        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let compactH = h < 92
            let wheelD = max(46, min(68, h - (compactH ? 14 : 20)))

            ZStack {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x7969_7368_2101
                )

                HStack(spacing: 10) {
                    // Left: Rosetta Language Dial (tap cycles target or swaps)
                    Button {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        emit(primaryLanguageActionID)
                    } label: {
                        YishuRosettaDial(
                            diameter: wheelD,
                            palette: palette,
                            targetCode: model.targetShortCode,
                            sourceCode: model.sourceShortCode,
                            engineIconName: model.activeEngineIconName,
                            tickCount: 48,
                            coronaTone: dialCoronaTone,
                            showOuterCoronaSpace: dialCoronaTone != nil
                        )
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .focusEffectDisabled()
                    .jadeTooltip(model.pairDisplayLabel ?? resolveText("plugin.translate.cmd.cycleTarget"))

                    // Vertical brushed-gold meridian bridge
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [palette.goldDeep.opacity(0.35), palette.goldLight.opacity(0.85), palette.goldDeep.opacity(0.35)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 1.3, height: max(30, h - 22))

                    // Right: Engraved inline input slot + live output / quick engine controls
                    VStack(alignment: .leading, spacing: compactH ? 4.5 : 6) {
                        HStack(spacing: 5) {
                            YishuEngravingInputSlot(
                                text: $draftText,
                                placeholder: resolveText("plugin.translate.input.placeholder"),
                                palette: palette,
                                fontSize: compactH ? 10.0 : 10.6,
                                compact: true,
                                isPreviewMode: model.isPreviewMode,
                                submitTooltip: resolveText("plugin.translate.action.translate"),
                                onSubmit: submitDraft
                            )

                            YishuMicroActionStud(
                                icon: .clipboard,
                                tooltip: resolveText("plugin.translate.cmd.clipboard"),
                                palette: palette
                            ) {
                                emit(model.translateClipboardActionID)
                            }
                        }

                        // Lower telemetry / translated strip
                        if model.status == .missingLanguagePack {
                            HStack(spacing: 6) {
                                JadeInstrumentJewel(tone: .amber, palette: palette, diameter: 5.8, lit: true, colletRing: false)
                                Text(resolveText("capture.vision.translation.packMissing"))
                                    .font(.system(size: 9.2, weight: .semibold))
                                    .foregroundStyle(palette.amberHighlight)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                YishuMicroActionStud(
                                    icon: .settings,
                                    title: resolveText("plugin.translate.action.languageSettings"),
                                    tooltip: resolveText("plugin.translate.action.languageSettings"),
                                    palette: palette,
                                    prominent: true,
                                    amberTone: true
                                ) {
                                    emit(model.openLanguageSettingsActionID)
                                }
                            }
                        } else if model.status == .translated, !model.translatedText.isEmpty {
                            HStack(spacing: 6) {
                                Text(model.translatedText.replacingOccurrences(of: "\n", with: " "))
                                    .font(.system(size: 10.4, weight: .semibold))
                                    .foregroundStyle(palette.goldCream)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                YishuMicroActionStud(
                                    icon: .copy,
                                    tooltip: resolveText("plugin.translate.action.copy"),
                                    palette: palette
                                ) {
                                    emit(model.copyResultActionID)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background {
                                JadeInstrumentRecessedWell(
                                    shape: RoundedRectangle(cornerRadius: 8, style: .continuous),
                                    palette: palette,
                                    overhangHeight: 3.0
                                )
                            }
                        } else {
                            HStack(spacing: 6) {
                                Button {
                                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                                    emit(model.cycleEngineActionID)
                                } label: {
                                    HStack(spacing: 4) {
                                        JadeIcon(
                                            name: JadeIconName.resolve(model.activeEngineIconName, fallback: .engineAppleLocal),
                                            size: 10.5,
                                            style: .duoJade,
                                            material: .obsidianGold
                                        )
                                        Text(resolveText(model.activeEngineTitleKey))
                                            .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                                            .foregroundStyle(palette.secondaryInk)
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3.5)
                                    .background {
                                        JadeInstrumentRecessedWell(shape: Capsule(style: .continuous), palette: palette, overhangHeight: 2.5)
                                    }
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                .focusEffectDisabled()

                                Spacer(minLength: 2)

                                YishuLanguageFlipBridge(
                                    sourceLabel: model.sourceShortCode ?? "Auto",
                                    targetLabel: model.targetShortCode,
                                    palette: palette,
                                    tooltip: resolveText("plugin.translate.cmd.cycleTarget")
                                ) {
                                    emit(primaryLanguageActionID)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, compactH ? 7 : 10)
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    // MARK: - 1×2 Vertical Rosetta Slip (`竖式双语玉简` — Newly Opened!)

    var verticalRosettaSlip1x2View: some View {
        let palette = obsidianPalette

        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let wheelD = max(42, min(58, w * 0.42, h * 0.27))

            ZStack(alignment: .topTrailing) {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    chamferTopRight: 18,
                    showsCornerScrews: true,
                    grainSeed: 0x7969_7368_1201
                )

                // Flush-seated 45° CNC chamfered knurled brass "Cycle Engine" crown
                JadeInstrumentKnurledWheel(
                    width: 15,
                    height: 6.5,
                    pattern: .verticalRibs,
                    showsStemCollar: true,
                    palette: palette,
                    tooltip: resolveText("settings.translate.cmd.cycleEngine")
                ) {
                    emit(model.cycleEngineActionID)
                }
                .rotationEffect(.degrees(45))
                .offset(x: -1.8, y: 2.8)
                .zIndex(3)

                VStack(spacing: 6) {
                    // Top Rosetta Dial (tap cycles target / swaps)
                    Button {
                        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        emit(primaryLanguageActionID)
                    } label: {
                        YishuRosettaDial(
                            diameter: wheelD,
                            palette: palette,
                            targetCode: model.targetShortCode,
                            sourceCode: model.sourceShortCode,
                            engineIconName: model.activeEngineIconName,
                            tickCount: 48,
                            coronaTone: dialCoronaTone,
                            showOuterCoronaSpace: dialCoronaTone != nil
                        )
                    }
                    .buttonStyle(.plain)
                    .jadeCursor(.pointer)
                    .focusEffectDisabled()

                    // Upper Source Slip
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(model.sourceShortCode ?? "SRC")
                                .font(.system(size: 7.6, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundStyle(palette.tertiaryInk)
                            Spacer(minLength: 2)
                            Button {
                                emit(model.translateClipboardActionID)
                            } label: {
                                JadeIcon(name: .clipboard, size: 9.5, style: .engraved, monochromeColor: palette.goldLight)
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                            .jadeTooltip(resolveText("plugin.translate.cmd.clipboard"))
                        }

                        Text(model.sourceText.isEmpty ? resolveText("plugin.translate.empty") : model.sourceText)
                            .font(.system(size: 9.4, weight: .medium))
                            .foregroundStyle(model.sourceText.isEmpty ? palette.tertiaryInk : palette.secondaryInk)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background {
                        JadeInstrumentRecessedWell(shape: RoundedRectangle(cornerRadius: 9, style: .continuous), palette: palette, overhangHeight: 3.5)
                    }

                    // Lower Translation Slip
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(model.targetShortCode)
                                .font(.system(size: 7.8, weight: .bold, design: .rounded))
                                .tracking(0.5)
                                .foregroundStyle(palette.warmGoldInk)
                            Spacer(minLength: 2)
                            if model.status == .translated {
                                Button {
                                    emit(model.copyResultActionID)
                                } label: {
                                    JadeIcon(name: .copy, size: 9.5, style: .engraved, monochromeColor: palette.goldCream)
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                .jadeTooltip(resolveText("plugin.translate.action.copy"))
                            }
                        }

                        Text(
                            model.status == .translated
                                ? model.translatedText
                                : (model.status == .missingLanguagePack ? resolveText("capture.vision.translation.packMissing") : "—")
                        )
                        .font(.system(size: 10.0, weight: .semibold))
                        .foregroundStyle(model.status == .missingLanguagePack ? palette.amberHighlight : palette.goldCream)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background {
                        ZStack {
                            JadeInstrumentRecessedWell(shape: RoundedRectangle(cornerRadius: 9, style: .continuous), palette: palette, overhangHeight: 3.5)
                            if model.status == .translated {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(palette.emeraldMid.opacity(0.45), lineWidth: 0.75)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 9)
                .padding(.bottom, 10)
            }
            .frame(width: w, height: h)
        }
    }

    // MARK: - 2×2 Master Rosetta Console (`译枢总仪台`)

    var masterRosettaConsole2x2View: some View {
        let palette = obsidianPalette

        return GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let compactH = h < 200

            ZStack(alignment: .topTrailing) {
                JadeInstrumentObsidianShell(
                    palette: palette,
                    cornerRadius: 20,
                    chamferTopRight: 20,
                    showsCornerScrews: true,
                    grainSeed: 0x7969_7368_2202
                )

                // Flush-seated 45° CNC chamfered knurled brass "Clipboard Quick-Translate" crown
                JadeInstrumentKnurledWheel(
                    width: 17,
                    height: 7.2,
                    pattern: .verticalRibs,
                    showsStemCollar: true,
                    palette: palette,
                    tooltip: resolveText("plugin.translate.cmd.clipboard")
                ) {
                    emit(model.translateClipboardActionID)
                }
                .rotationEffect(.degrees(45))
                .offset(x: -1.5, y: 2.8)
                .zIndex(3)

                VStack(spacing: compactH ? 5.5 : 7) {
                    // Header Rail: Language Flip Bridge + Compact 5-Engine Turret
                    HStack(spacing: 6) {
                        YishuLanguageFlipBridge(
                            sourceLabel: model.sourceShortCode ?? "Auto",
                            targetLabel: model.targetShortCode,
                            palette: palette,
                            tooltip: resolveText("plugin.translate.cmd.cycleTarget")
                        ) {
                            emit(primaryLanguageActionID)
                        }

                        if !model.engineOptions.isEmpty {
                            YishuEngineTurretBar(
                                options: model.engineOptions,
                                palette: palette,
                                compact: true,
                                resolveText: resolveText
                            ) { actionID in
                                emit(actionID)
                            }
                        }

                        Spacer(minLength: 10)
                    }
                    .padding(.trailing, 14)

                    // Inline Engraving Composer
                    YishuEngravingInputSlot(
                        text: $draftText,
                        placeholder: resolveText("plugin.translate.input.placeholder"),
                        palette: palette,
                        fontSize: 10.6,
                        compact: true,
                        isPreviewMode: model.isPreviewMode,
                        submitTooltip: resolveText("plugin.translate.action.translate"),
                        onSubmit: submitDraft
                    )

                    // Engraved Bilingual Result Folio / Missing Pack / Idle Prompt
                    bento2x2ResultFolio(palette: palette)
                }
                .padding(.horizontal, 12)
                .padding(.top, compactH ? 8 : 10)
                .padding(.bottom, compactH ? 8 : 10)
            }
            .frame(width: w, height: h)
        }
    }

    @ViewBuilder
    private func bento2x2ResultFolio(palette: JadeInstrumentPalette) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        VStack(alignment: .leading, spacing: 6) {
            if model.status == .missingLanguagePack {
                HStack(spacing: 6) {
                    JadeInstrumentJewel(tone: .amber, palette: palette, diameter: 6.5, lit: true, colletRing: true)
                    Text(resolveText("capture.vision.translation.packMissing"))
                        .font(.system(size: 10.2, weight: .semibold))
                        .foregroundStyle(palette.amberHighlight)
                        .lineLimit(2)
                }
                Spacer(minLength: 2)
                YishuMicroActionStud(
                    icon: .settings,
                    title: resolveText("plugin.translate.action.languageSettings"),
                    tooltip: resolveText("plugin.translate.action.languageSettings"),
                    palette: palette,
                    prominent: true,
                    amberTone: true
                ) {
                    emit(model.openLanguageSettingsActionID)
                }
            } else if model.status == .translated, !model.translatedText.isEmpty {
                // Engraved telemetry seal header (pair + active engine)
                HStack(spacing: 5) {
                    JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: 5.5, lit: true, colletRing: true)
                    if let pair = model.pairDisplayLabel, !pair.isEmpty {
                        Text(pair)
                            .font(.system(size: 8.6, weight: .bold, design: .rounded))
                            .foregroundStyle(palette.warmGoldInk)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 3) {
                        JadeIcon(
                            name: JadeIconName.resolve(model.activeEngineIconName, fallback: .engineAppleLocal),
                            size: 8.8,
                            style: .engraved,
                            monochromeColor: palette.goldLight
                        )
                        Text(resolveText(model.activeEngineTitleKey))
                            .font(.system(size: 8.4, weight: .medium, design: .rounded))
                            .foregroundStyle(palette.tertiaryInk)
                            .lineLimit(1)
                    }
                }

                if model.isBilingual && !model.sourceText.isEmpty {
                    Text(model.sourceText)
                        .font(.system(size: 9.8, weight: .regular))
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Rectangle().fill(palette.silkRule).frame(height: 0.65)
                }
                Text(model.translatedText)
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(palette.goldCream)
                    .lineLimit(model.isBilingual ? 3 : 4)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 2)

                HStack(spacing: 5) {
                    YishuMicroActionStud(
                        icon: .copy,
                        title: resolveText("plugin.translate.action.copy"),
                        tooltip: resolveText("plugin.translate.action.copy"),
                        palette: palette,
                        prominent: true
                    ) {
                        emit(model.copyResultActionID)
                    }
                    YishuMicroActionStud(
                        icon: .saveToDesk,
                        tooltip: resolveText("plugin.translate.action.saveToDesk"),
                        palette: palette
                    ) {
                        emit(model.saveToDeskActionID)
                    }
                    YishuMicroActionStud(
                        icon: .pinOnScreen,
                        tooltip: resolveText("plugin.translate.action.pin"),
                        palette: palette
                    ) {
                        emit(model.pinToScreenActionID)
                    }
                    Spacer(minLength: 2)
                    YishuMicroActionStud(
                        icon: .layoutSplit,
                        tooltip: resolveText(model.isBilingual ? "plugin.translate.output.bilingual" : "plugin.translate.output.translatedOnly"),
                        palette: palette
                    ) {
                        emit(model.toggleBilingualActionID)
                    }
                    YishuMicroActionStud(
                        icon: .clearRecent,
                        tooltip: resolveText("plugin.translate.action.clear"),
                        palette: palette
                    ) {
                        emit(model.clearActionID)
                    }
                }
            } else {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    YishuRosettaDial(
                        diameter: 34,
                        palette: palette,
                        targetCode: model.targetShortCode,
                        engineIconName: model.activeEngineIconName,
                        tickCount: 36
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(resolveText(model.statusMessageKey ?? "plugin.translate.empty"))
                            .font(.system(size: 10.0, weight: .medium))
                            .foregroundStyle(model.status == .error ? palette.amberHighlight : palette.secondaryInk)
                            .lineLimit(2)
                        Text(resolveText(model.activeEngineTitleKey))
                            .font(.system(size: 8.6, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.warmGoldInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 5.0)
                if model.status == .translated {
                    shape.strokeBorder(palette.emeraldMid.opacity(0.45), lineWidth: 0.85)
                } else if model.status == .missingLanguagePack {
                    shape.strokeBorder(palette.amberMid.opacity(0.65), lineWidth: 0.95)
                }
            }
        }
    }
}
