import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Island 4-Size Obsidian Black-Gold Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2`)

extension JadeObsidianNoteDeckView {
    // MARK: - 1×1 Folded Monolith Slip (`折角玄石单笺`)

    var bentoFoldedMonolith1x1: some View {
        let style = instrumentStyle
        let items = prioritizedItems
        let activeIdx = resolvedCurrentIndex
        let focusItem = items.isEmpty ? nil : items[activeIdx]

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(64, proxy.size.width)
                    let h = max(64, proxy.size.height)
                    let side = min(w, h)
                    let cornerFold = max(22, min(32, side * 0.245))
                    let slipInset: CGFloat = max(9, side * 0.088)

                    ZStack {
                        YujianObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                        VStack(spacing: 5) {
                            // Stacked monolith dark slips with physical brass stud, top-right gold curl & subtle bottom-right page lift
                            ZStack(alignment: .topTrailing) {
                                // Underneath stacked slip 2 (deep recessed stack depth)
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(Color(red: 0.068, green: 0.072, blue: 0.082))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.65)
                                    )
                                    .shadow(color: Color.black.opacity(0.75), radius: 3, x: 0, y: 2)
                                    .offset(x: 3.5, y: 4.5)

                                // Underneath stacked slip 1 (slightly rotated lower-left stack silhouette)
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(Color(red: 0.095, green: 0.100, blue: 0.112))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.65)
                                    )
                                    .shadow(color: Color.black.opacity(0.72), radius: 2.5, x: 0, y: 2)
                                    .offset(x: -1.8, y: 2.8)

                                // Foreground matte slate-obsidian monolith slip with subtle lower-right lift highlight
                                ZStack(alignment: .topLeading) {
                                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                stops: [
                                                    .init(color: Color(red: 0.175, green: 0.184, blue: 0.200), location: 0.00),
                                                    .init(color: Color(red: 0.128, green: 0.135, blue: 0.149), location: 0.62),
                                                    .init(color: Color(red: 0.188, green: 0.198, blue: 0.214), location: 0.84),
                                                    .init(color: Color(red: 0.088, green: 0.094, blue: 0.106), location: 1.00)
                                                ],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .overlay(alignment: .bottomTrailing) {
                                            // Subtle curved lift shadow under lower-right corner (exact Prototype Image 3 paper curl depth)
                                            RadialGradient(
                                                colors: [Color.black.opacity(0.62), Color.black.opacity(0.0)],
                                                center: .bottomTrailing,
                                                startRadius: 2,
                                                endRadius: 26
                                            )
                                            .frame(width: 28, height: 24)
                                            .allowsHitTesting(false)
                                        }
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                .strokeBorder(
                                                    LinearGradient(
                                                        colors: [Color.white.opacity(0.16), style.goldDeep.opacity(0.28), Color.black.opacity(0.65)],
                                                        startPoint: .topLeading,
                                                        endPoint: .bottomTrailing
                                                    ),
                                                    lineWidth: 0.75
                                                )
                                        )
                                        .shadow(color: Color.black.opacity(0.78), radius: 4, x: 0, y: 3)

                                    VStack(alignment: .leading, spacing: 4) {
                                        // Top physical radial-brushed brass stud (pins/unpins focus slip)
                                        HStack {
                                            Spacer(minLength: 0)
                                            Button {
                                                if let focusItem { emitPin(focusItem) }
                                            } label: {
                                                YujianBrassStudPin(
                                                    style: style,
                                                    diameter: max(7.2, side * 0.068),
                                                    isActive: focusItem?.isPinned ?? true
                                                )
                                                .padding(2)
                                                .contentShape(Circle().inset(by: -4))
                                            }
                                            .buttonStyle(.plain)
                                            .jadeCursor(.pointer)
                                            .jadeTooltip(resolveText((focusItem?.isPinned ?? false) ? "quicknote.action.unpin" : "quicknote.action.pin"))
                                            .offset(x: -4)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.top, 2)

                                        Spacer(minLength: 0)

                                        if let focusItem {
                                            Button {
                                                emitToggle(focusItem)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    // Warm champagne parchment gold note title matching Prototype Image 3
                                                    YujianGoldStrikethroughText(
                                                        text: focusItem.text,
                                                        isDone: focusItem.isDone,
                                                        font: .system(size: max(10.6, side * 0.092), weight: .regular),
                                                        style: style,
                                                        lineLimit: 2,
                                                        customInk: style.warmGoldInk
                                                    )
                                                    .frame(maxWidth: .infinity, alignment: .leading)

                                                    if let rel = focusItem.relativeTime {
                                                        Text(resolveText(rel))
                                                            .font(.system(size: max(7.8, side * 0.060), weight: .regular, design: .monospaced))
                                                            .foregroundStyle(style.warmGoldInk.opacity(0.68))
                                                            .lineLimit(1)
                                                    }
                                                }
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            .jadeCursor(.pointer)
                                        } else {
                                            Text(Self.emptyStateText(for: model, resolveText: resolveText))
                                                .font(.system(size: 10, weight: .regular))
                                                .foregroundStyle(style.tertiaryInk)
                                                .lineLimit(2)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.leading, 8.5)
                                    .padding(.trailing, max(10, cornerFold * 0.44))
                                    .padding(.vertical, 5)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))

                                // Signature rolled brushed-gold top-right corner (`折起金角` — tap cycles slip)
                                Button {
                                    stepAperture(by: 1)
                                } label: {
                                    YujianFoldedGoldCorner(
                                        style: style,
                                        corner: .topRight,
                                        foldSize: cornerFold,
                                        isHovered: isApertureHovered
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                .accessibilityLabel(resolveText("quicknote.widget.title"))
                            }
                            .padding(.trailing, 3)
                            .padding(.bottom, 2)

                            // Bottom etched brass vernier caliper ruler + diamond-knurled brass thimble (`游标刻度尺`)
                            YujianVernierRuler(
                                progress: completionFraction,
                                style: style,
                                reduceMotion: reduceMotion
                            )
                            .frame(height: 13)
                        }
                        .padding(.horizontal, slipInset)
                        .padding(.top, slipInset)
                        .padding(.bottom, max(7, slipInset * 0.68))
                    }
                    .frame(width: w, height: h)
                }
            }
            .onHover { hovering in
                isApertureHovered = hovering
                wheelController.onStep = { step in stepAperture(by: step) }
                wheelController.setActive(hovering && items.count > 1 && !model.isPreviewMode)
            }
    }

    // MARK: - 2×1 Vernier Aperture & Dual Slips (`游标金眼 + 乌丝双简`)

    var bentoVernierDualSlips2x1: some View {
        let style = instrumentStyle
        let items = Array(prioritizedItems.prefix(2))

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(140, proxy.size.width)
                    let h = max(72, proxy.size.height)
                    let padX = max(11, w * 0.046)
                    let padY = max(10, h * 0.088)
                    let dialSize = min(h - padY * 1.85, w * 0.355)

                    ZStack {
                        YujianObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                        HStack(spacing: max(10, w * 0.040)) {
                            // Left S-curved bridge skeletonized horological watch-dial (`3/5` — click opens inline composer)
                            Button {
                                if isComposerOpen { closeComposer() } else { openComposer() }
                            } label: {
                                YujianSkeletonWatchDial(
                                    activeCount: model.activeCount,
                                    totalCount: model.totalCount,
                                    completionFraction: completionFraction,
                                    style: style,
                                    reduceMotion: reduceMotion
                                )
                                .frame(width: dialSize, height: dialSize)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .jadeCursor(.pointer)
                            .jadeTooltip(resolveText("quicknote.action.add"))
                            .accessibilityLabel(resolveText("quicknote.action.add"))

                            // Right deeply milled obsidian chamber hosting dual chamfered slate slips or engraving slot
                            ZStack {
                                YujianRecessedWell(style: style, cornerRadius: 11)

                                if isComposerOpen {
                                    VStack(spacing: 6) {
                                        YujianEngravingSlotComposer(
                                            text: $draftText,
                                            placeholder: resolveText(model.placeholder),
                                            fontSize: 11.2,
                                            style: style,
                                            capsuleStyle: true,
                                            onSubmit: submitDraft,
                                            onCancel: closeComposer
                                        )
                                        if let first = items.first {
                                            bentoSlipTile(first, style: style, compact: true)
                                                .opacity(0.68)
                                        }
                                    }
                                    .padding(6)
                                } else if items.isEmpty {
                                    Button(action: openComposer) {
                                        Text(Self.emptyStateText(for: model, resolveText: resolveText))
                                            .font(.system(size: 10.5, weight: .regular))
                                            .foregroundStyle(style.tertiaryInk)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.center)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .padding(8)
                                    }
                                    .buttonStyle(.plain)
                                    .jadeCursor(.pointer)
                                } else {
                                    VStack(spacing: 5.5) {
                                        ForEach(items) { item in
                                            bentoSlipTile(item, style: style, compact: false)
                                                .frame(maxHeight: .infinity)
                                        }
                                        if items.count == 1 {
                                            Button(action: openComposer) {
                                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                    .strokeBorder(style.goldMid.opacity(0.20), style: StrokeStyle(lineWidth: 0.7, dash: [3, 3]))
                                                    .overlay {
                                                        Text(resolveText("quicknote.input.placeholder"))
                                                            .font(.system(size: 9.8, weight: .regular))
                                                            .foregroundStyle(style.tertiaryInk.opacity(0.75))
                                                            .lineLimit(1)
                                                            .padding(.horizontal, 8)
                                                    }
                                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            }
                                            .buttonStyle(.plain)
                                            .jadeCursor(.pointer)
                                        }
                                    }
                                    .padding(6)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(.horizontal, padX)
                        .padding(.vertical, padY)
                    }
                    .frame(width: w, height: h)
                }
            }
    }

    // MARK: - 1×2 Vertical Bamboo-Slip Stack (`竖排活字竹简叠匣`)

    var bentoBambooSlipStack1x2: some View {
        let style = instrumentStyle
        let items = Array(prioritizedItems.prefix(4))

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(78, proxy.size.width)
                    let h = max(148, proxy.size.height)
                    let padX = max(11, w * 0.092)
                    let padY = max(10, h * 0.044)

                    ZStack {
                        YujianObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                        VStack(spacing: 9) {
                            // Top milled trough cradling miniature diamond-knurled brass stylus with elevated pocket clip
                            if isComposerOpen {
                                YujianEngravingSlotComposer(
                                    text: $draftText,
                                    placeholder: resolveText(model.placeholder),
                                    fontSize: 10.5,
                                    style: style,
                                    capsuleStyle: true,
                                    onSubmit: submitDraft,
                                    onCancel: closeComposer
                                )
                                .frame(height: 25)
                            } else {
                                Button(action: openComposer) {
                                    ZStack {
                                        YujianRecessedWell(style: style, cornerRadius: 11)
                                        YujianGoldStylusPen(style: style, knurledGrip: true, showsTopClip: true)
                                            .padding(.horizontal, 8.5)
                                            .padding(.vertical, 5)
                                    }
                                    .frame(height: 24)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                .jadeTooltip(resolveText("quicknote.action.add"))
                                .accessibilityLabel(resolveText("quicknote.action.add"))
                            }

                            // Vertical recessed ledger bay holding 4 elevated chamfered obsidian bamboo slips (`01 /` .. `04 /`)
                            ZStack {
                                YujianRecessedWell(style: style, cornerRadius: 10)

                                if items.isEmpty {
                                    Button(action: openComposer) {
                                        Text(Self.emptyStateText(for: model, resolveText: resolveText))
                                            .font(.system(size: 10, weight: .regular))
                                            .foregroundStyle(style.tertiaryInk)
                                            .multilineTextAlignment(.center)
                                            .padding(8)
                                    }
                                    .buttonStyle(.plain)
                                    .jadeCursor(.pointer)
                                } else {
                                    VStack(spacing: 5.5) {
                                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                            bambooSlipCard(item, ordinal: index + 1, style: style)
                                                .frame(maxHeight: .infinity)
                                        }
                                        if items.count < 4 {
                                            Spacer(minLength: 0)
                                        }
                                    }
                                    .padding(5.5)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(.horizontal, padX)
                        .padding(.vertical, padY)

                        // 4 pairs of substantial 3D brass clamp brackets mounted right onto the outer left & right chassis rails
                        VStack {
                            Spacer(minLength: 44)
                            ForEach(0..<4, id: \.self) { claspIdx in
                                HStack {
                                    YujianBrassSideClasp(style: style)
                                    Spacer(minLength: 0)
                                    YujianBrassSideClasp(style: style)
                                }
                                if claspIdx < 3 {
                                    Spacer(minLength: 0)
                                }
                            }
                            Spacer(minLength: 16)
                        }
                        .padding(.horizontal, 1.4)
                        .allowsHitTesting(false)
                    }
                    .frame(width: w, height: h)
                }
            }
    }

    // MARK: - 2×2 Silk-Ruled Engraving Plate (`乌丝排字玉笺台`)

    var bentoSilkRuledPlate2x2: some View {
        let style = instrumentStyle
        let items = Array(prioritizedItems.prefix(isComposerOpen ? 3 : 4))

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(160, proxy.size.width)
                    let h = max(160, proxy.size.height)
                    let pad = max(12, w * 0.050)

                    ZStack {
                        YujianObsidianChassis(style: style, cornerRadius: 20, showsCornerScrews: true)

                        VStack(spacing: 11) {
                            // Top substantial CNC brushed-gold paperweight slider plate + 48-tooth fluted `3/4` bezel
                            YujianPaperweightSliderBar(
                                activeCount: model.activeCount,
                                totalCount: model.totalCount,
                                showCompleted: model.showCompleted,
                                isComposerOpen: isComposerOpen,
                                style: style,
                                reduceMotion: reduceMotion,
                                tooltipCompose: resolveText("quicknote.action.add"),
                                tooltipFilter: resolveText("quicknote.settings.showCompleted"),
                                onToggleCompose: {
                                    if isComposerOpen { closeComposer() } else { openComposer() }
                                },
                                onSetShowCompleted: { next in
                                    emitToggleShowCompleted(next)
                                }
                            )
                            .frame(height: max(36, min(44, h * 0.155)))

                            // Recessed obsidian lacquer plate with 4 silk-ruled rows & gleaming inlaid double-bevel gold rails
                            ZStack(alignment: .bottomTrailing) {
                                YujianRecessedWell(style: style, cornerRadius: 11)

                                VStack(spacing: 0) {
                                    // Top inlaid gold border rail framing the engraving table (exact Prototype Image 3)
                                    YujianInlaidGoldSilkRule(style: style, horizontalInset: 1, prominent: true)

                                    if isComposerOpen {
                                        YujianEngravingSlotComposer(
                                            text: $draftText,
                                            placeholder: resolveText(model.placeholder),
                                            fontSize: 11.4,
                                            style: style,
                                            capsuleStyle: true,
                                            onSubmit: submitDraft,
                                            onCancel: closeComposer
                                        )
                                        .padding(.horizontal, 8)
                                        .padding(.top, 7)
                                        .padding(.bottom, 5)
                                    }

                                    if items.isEmpty && !isComposerOpen {
                                        Spacer(minLength: 0)
                                        Button(action: openComposer) {
                                            Text(Self.emptyStateText(for: model, resolveText: resolveText))
                                                .font(.system(size: 11, weight: .regular))
                                                .foregroundStyle(style.tertiaryInk)
                                                .multilineTextAlignment(.center)
                                                .padding(.horizontal, 12)
                                        }
                                        .buttonStyle(.plain)
                                        .jadeCursor(.pointer)
                                        Spacer(minLength: 0)
                                    } else {
                                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                            YujianSilkEngravingRow(
                                                item: item,
                                                showSilkDivider: idx < items.count - 1,
                                                style: style,
                                                reduceMotion: reduceMotion,
                                                resolveText: resolveText,
                                                onToggle: { emitToggle(item) },
                                                onPin: { emitPin(item) },
                                                onDelete: { emitDelete(item) }
                                            )
                                            .frame(maxHeight: .infinity)
                                        }
                                        if items.count < 4 && !isComposerOpen {
                                            Spacer(minLength: 0)
                                        }
                                    }

                                    // Bottom inlaid gold border rail completing the ruled engraving plate
                                    YujianInlaidGoldSilkRule(style: style, horizontalInset: 1, prominent: true)
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 10.5, style: .continuous))
                                .padding(1.5)

                                // Hover-only whisper micro-triggers (100% hidden at rest)
                                if isDeckHovered && !model.isPreviewMode && !model.items.isEmpty && !isComposerOpen {
                                    HStack(spacing: 2) {
                                        if model.doneCount > 0 {
                                            YujianWhisperIconButton(
                                                icon: .broom,
                                                tooltip: resolveText("quicknote.action.clearDone"),
                                                tint: style.secondaryInk,
                                                hoverTint: style.goldLight
                                            ) { emitSimpleAction(model.clearDoneActionID) }
                                        }
                                        YujianWhisperIconButton(
                                            icon: .copy,
                                            tooltip: resolveText("quicknote.action.copy"),
                                            tint: style.secondaryInk,
                                            hoverTint: style.goldLight
                                        ) { emitSimpleAction(model.copyActionID) }
                                        YujianWhisperIconButton(
                                            icon: .desk,
                                            tooltip: resolveText("quicknote.action.saveToDesk"),
                                            tint: style.secondaryInk,
                                            hoverTint: style.goldLight
                                        ) { emitSimpleAction(model.saveToDeskActionID) }
                                    }
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(Color(red: 0.05, green: 0.055, blue: 0.068).opacity(0.94))
                                            .overlay(
                                                Capsule(style: .continuous)
                                                    .strokeBorder(style.goldMid.opacity(0.38), lineWidth: 0.7)
                                            )
                                    )
                                    .padding(6)
                                    .transition(.opacity)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(pad)
                    }
                    .frame(width: w, height: h)
                }
            }
    }

    // MARK: - Sub-Elements for Bento Cards

    private func bentoSlipTile(_ item: JadeNoteDeckItem, style: YujianInstrumentStyle, compact: Bool) -> some View {
        YujianBeveledSlipRow(
            item: item,
            compact: compact,
            style: style,
            reduceMotion: reduceMotion,
            resolveText: resolveText,
            onToggle: { emitToggle(item) },
            onPin: { emitPin(item) },
            onDelete: { emitDelete(item) }
        )
    }

    private func bambooSlipCard(_ item: JadeNoteDeckItem, ordinal: Int, style: YujianInstrumentStyle) -> some View {
        YujianBambooSlipTile(
            item: item,
            ordinal: ordinal,
            style: style,
            reduceMotion: reduceMotion,
            resolveText: resolveText,
            onToggle: { emitToggle(item) },
            onPin: { emitPin(item) },
            onDelete: { emitDelete(item) }
        )
    }
}

// MARK: - 1×2 Outer-Rail Sculpted Brass Clamp Bracket (`黄铜金扣` — Single Countersunk Screw)

private struct YujianBrassSideClasp: View {
    let style: YujianInstrumentStyle

    var body: some View {
        ZStack {
            // Heavy chamfered brass clamp plate wrapping onto the outer chassis rail
            RoundedRectangle(cornerRadius: 2.6, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldLight, location: 0.24),
                            .init(color: style.goldMid, location: 0.62),
                            .init(color: style.goldDeep, location: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 8.2, height: 22)
                .overlay(
                    RoundedRectangle(cornerRadius: 2.6, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [style.goldCream.opacity(0.65), style.goldBronzeShadow.opacity(0.85)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.65
                        )
                )
                .shadow(color: Color.black.opacity(0.82), radius: 2.2, x: 0, y: 1.5)

            // Single centered countersunk flathead brass screw matching Prototype Image 3
            YujianCornerScrew(style: style, diameter: 4.4, slotAngle: 20)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 2×1 Beveled Matte-Slate Obsidian Slip Tile

private struct YujianBeveledSlipRow: View {
    let item: JadeNoteDeckItem
    let compact: Bool
    let style: YujianInstrumentStyle
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onToggle: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        HStack(spacing: 8) {
            YujianJadeCompletionControl(
                isDone: item.isDone,
                diameter: compact ? 12.0 : 14.5,
                style: style,
                reduceMotion: reduceMotion,
                action: onToggle
            )

            Button(action: onToggle) {
                YujianGoldStrikethroughText(
                    text: item.text,
                    isDone: item.isDone,
                    font: .system(size: compact ? 10.2 : 10.9, weight: .regular),
                    style: style,
                    lineLimit: compact ? 1 : 2
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)

            if isHovered {
                HStack(spacing: 1) {
                    if !item.isDone {
                        YujianWhisperIconButton(
                            icon: item.isPinned ? .pinFilled : .pin,
                            tooltip: resolveText(item.isPinned ? "quicknote.action.unpin" : "quicknote.action.pin"),
                            tint: item.isPinned ? style.goldLight : style.secondaryInk,
                            hoverTint: style.goldLight,
                            size: 8.5,
                            hitSize: 16,
                            action: onPin
                        )
                    }
                    YujianWhisperIconButton(
                        icon: .trash,
                        tooltip: resolveText("quicknote.action.delete"),
                        tint: style.secondaryInk,
                        hoverTint: JadeObsidianPalette.cinnabar,
                        size: 8.5,
                        hitSize: 16,
                        action: onDelete
                    )
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, compact ? 4 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            shape
                .fill(
                    LinearGradient(
                        colors: item.isDone
                            ? [Color(red: 0.115, green: 0.122, blue: 0.136), Color(red: 0.082, green: 0.088, blue: 0.100)]
                            : [style.slipTop, style.slipBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? 0.22 : 0.14),
                                Color.black.opacity(0.45)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.8
                    )
                )
                .shadow(color: Color.black.opacity(0.68), radius: 2.6, x: 0, y: 1.8)
        }
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}

// MARK: - 1×2 Bamboo Slip Plate (`01 / ...`)

private struct YujianBambooSlipTile: View {
    let item: JadeNoteDeckItem
    let ordinal: Int
    let style: YujianInstrumentStyle
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onToggle: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6.5, style: .continuous)
        let prefix = ordinal < 10 ? "0\(ordinal) /" : "\(ordinal) /"

        Button(action: onToggle) {
            HStack(alignment: .top, spacing: 3.5) {
                Text(prefix)
                    .font(.system(size: 8.8, weight: .regular, design: .monospaced))
                    .foregroundStyle(item.isDone ? style.jadePearlMid : style.warmGoldInk.opacity(0.84))
                    .fixedSize()

                YujianGoldStrikethroughText(
                    text: item.text,
                    isDone: item.isDone,
                    font: .system(size: 9.5, weight: .regular),
                    style: style,
                    lineLimit: 2
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                if isHovered {
                    YujianWhisperIconButton(
                        icon: .trash,
                        tooltip: resolveText("quicknote.action.delete"),
                        tint: style.secondaryInk,
                        hoverTint: JadeObsidianPalette.cinnabar,
                        size: 8,
                        hitSize: 14,
                        action: onDelete
                    )
                } else if item.isDone {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [style.jadePearlHighlight, style.jadePearlMid, style.jadePearlDeep],
                                center: UnitPoint(x: 0.35, y: 0.3),
                                startRadius: 0.2,
                                endRadius: 4.5
                            )
                        )
                        .frame(width: 7.5, height: 7.5)
                        .overlay(Circle().strokeBorder(style.goldMid.opacity(0.85), lineWidth: 0.6))
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 6.0)
            .padding(.vertical, 4.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                shape
                    .fill(
                        LinearGradient(
                            colors: item.isDone
                                ? [Color(red: 0.112, green: 0.118, blue: 0.132), Color(red: 0.080, green: 0.086, blue: 0.098)]
                                : [style.slipTop, style.slipBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(isHovered ? 0.22 : 0.14), Color.black.opacity(0.45)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                    )
                    .shadow(color: Color.black.opacity(0.68), radius: 2.5, x: 0, y: 1.8)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}

// MARK: - 2×2 Chunky CNC Mechanical Paperweight Slider Plate + 48-Tooth Fluted Counter Bezel (`机械镇纸滑尺 + 圆形计数眼`)

private struct YujianPaperweightSliderBar: View {
    let activeCount: Int
    let totalCount: Int
    let showCompleted: Bool
    let isComposerOpen: Bool
    let style: YujianInstrumentStyle
    let reduceMotion: Bool
    let tooltipCompose: String
    let tooltipFilter: String
    let onToggleCompose: () -> Void
    let onSetShowCompleted: (Bool) -> Void

    @State private var dragNorm: Double?
    @State private var isBarHovered = false

    private var sliderFraction: Double {
        if let dragNorm { return max(0, min(1, dragNorm)) }
        return showCompleted ? 0.56 : 0.18
    }

    var body: some View {
        GeometryReader { proxy in
            let w = max(120, proxy.size.width)
            let h = max(34, proxy.size.height)
            let dialSize = min(h * 1.04, 42)
            let railH: CGFloat = 19.5
            let trackStart: CGFloat = 18
            let trackEnd = max(trackStart + 36, w - dialSize - 22)
            let trackSpan = max(24, trackEnd - trackStart)
            let collarX = trackStart + trackSpan * CGFloat(sliderFraction)

            ZStack(alignment: .leading) {
                // 1. Substantial CNC machined brushed-brass horizontal paperweight plate bolted at both ends
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: style.goldCream, location: 0.00),
                                .init(color: style.goldLight, location: 0.20),
                                .init(color: style.goldMid, location: 0.55),
                                .init(color: style.goldDeep, location: 0.88),
                                .init(color: style.goldMid.opacity(0.92), location: 1.00)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: w, height: railH)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [style.goldCream.opacity(isBarHovered ? 0.85 : 0.65), style.goldBronzeShadow.opacity(0.9)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.85
                            )
                    )
                    .shadow(color: Color.black.opacity(0.82), radius: 3.5, x: 0, y: 2.2)

                // 2. Deeply milled obsidian horizontal travel slot inside the brass plate
                Capsule(style: .continuous)
                    .fill(Color(red: 0.028, green: 0.031, blue: 0.038))
                    .frame(width: trackSpan + 10, height: 6.2)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.92), style.goldCream.opacity(0.45)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.85
                            )
                    )
                    .offset(x: trackStart - 5)

                // 3. Large countersunk flathead mounting screws at left & right ends
                YujianCornerScrew(style: style, diameter: 6.2, slotAngle: -16)
                    .offset(x: 6.0)
                YujianCornerScrew(style: style, diameter: 6.2, slotAngle: 22)
                    .offset(x: w - 12.2)

                // 4. Sculpted 3D sliding brass bridge collar + round boss knob + diamond-knurled rotating barrel
                HStack(spacing: -1.5) {
                    ZStack {
                        // Tall vertical stepped brass slide collar
                        RoundedRectangle(cornerRadius: 2.8, style: .continuous)
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: style.goldCream, location: 0.00),
                                        .init(color: style.goldLight, location: 0.25),
                                        .init(color: style.goldMid, location: 0.60),
                                        .init(color: style.goldDeep, location: 1.00)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 7.5, height: railH + 8.5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 2.8, style: .continuous)
                                    .strokeBorder(style.goldBronzeShadow.opacity(0.65), lineWidth: 0.55)
                            )

                        // Sculpted circular radial-brushed thumb boss sitting proud on the collar
                        YujianBrassStudPin(style: style, diameter: 14.5, isActive: true)
                    }

                    // Diamond-knurled cylindrical brass barrel immediately right of the collar (exact Prototype Image 3)
                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [style.goldCream, style.goldMid, style.goldBronzeShadow],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 17.5, height: 12.5)
                        .overlay {
                            Canvas { ctx, sz in
                                var hatch = Path()
                                var x: CGFloat = -sz.height
                                while x < sz.width + sz.height {
                                    hatch.move(to: CGPoint(x: x, y: 0))
                                    hatch.addLine(to: CGPoint(x: x + sz.height, y: sz.height))
                                    hatch.move(to: CGPoint(x: x + sz.height, y: 0))
                                    hatch.addLine(to: CGPoint(x: x, y: sz.height))
                                    x += 2.6
                                }
                                ctx.stroke(hatch, with: .color(style.goldBronzeShadow.opacity(0.58)), lineWidth: 0.55)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 2.2, style: .continuous))
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                .strokeBorder(style.goldCream.opacity(0.45), lineWidth: 0.5)
                        )
                }
                .shadow(color: Color.black.opacity(0.76), radius: 2.8, x: 0, y: 2.0)
                .offset(x: collarX - 10)
                .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: sliderFraction)
                .jadeTooltip(tooltipFilter)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let raw = Double((value.location.x - trackStart) / trackSpan)
                            dragNorm = max(0.08, min(0.84, raw))
                        }
                        .onEnded { value in
                            let moved = abs(value.translation.width)
                            defer { dragNorm = nil }
                            if moved < 6 {
                                onToggleCompose()
                            } else {
                                let finalFraction = (value.location.x - trackStart) / trackSpan
                                onSetShowCompleted(finalFraction >= 0.38)
                            }
                        }
                )

                // 5. Large 48-tooth coin-fluted horological counter bezel (`3/4`) with inner 48-tick watch chapter ring
                Button(action: onToggleCompose) {
                    ZStack {
                        Canvas { context, size in
                            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                            let r = min(size.width, size.height) * 0.49
                            let innerR = r - 4.2

                            // Outer fluted gold coin bezel
                            let bezelRect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                            context.fill(
                                Path(ellipseIn: bezelRect),
                                with: .linearGradient(
                                    Gradient(stops: [
                                        .init(color: style.goldCream, location: 0.00),
                                        .init(color: style.goldLight, location: 0.30),
                                        .init(color: style.goldMid, location: 0.65),
                                        .init(color: style.goldDeep, location: 1.00)
                                    ]),
                                    startPoint: CGPoint(x: c.x - r, y: c.y - r),
                                    endPoint: CGPoint(x: c.x + r, y: c.y + r)
                                )
                            )
                            for idx in 0..<48 {
                                let a = (Double(idx) / 48.0) * .pi * 2.0
                                var tooth = Path()
                                tooth.move(to: CGPoint(x: c.x + cos(a) * (r - 2.8), y: c.y + sin(a) * (r - 2.8)))
                                tooth.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
                                context.stroke(tooth, with: .color(style.goldBronzeShadow.opacity(0.45)), lineWidth: 0.65)
                            }

                            // Deep matte obsidian dial cavity
                            let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
                            context.fill(
                                Path(ellipseIn: innerRect),
                                with: .radialGradient(
                                    Gradient(colors: [
                                        Color(red: 0.145, green: 0.153, blue: 0.168),
                                        Color(red: 0.068, green: 0.072, blue: 0.084),
                                        Color(red: 0.032, green: 0.035, blue: 0.042)
                                    ]),
                                    center: CGPoint(x: c.x - innerR * 0.15, y: c.y - innerR * 0.15),
                                    startRadius: 1,
                                    endRadius: innerR
                                )
                            )

                            // Fine inner 48-tick horological chapter scale framing `3/4` (exact Prototype Image 3!)
                            for idx in 0..<48 {
                                let a = (Double(idx) / 48.0) * .pi * 2.0 - .pi / 2.0
                                let isQtr = idx % 12 == 0
                                let len: CGFloat = isQtr ? 3.2 : 1.7
                                var tick = Path()
                                tick.move(to: CGPoint(x: c.x + cos(a) * (innerR - 0.8 - len), y: c.y + sin(a) * (innerR - 0.8 - len)))
                                tick.addLine(to: CGPoint(x: c.x + cos(a) * (innerR - 0.8), y: c.y + sin(a) * (innerR - 0.8)))
                                context.stroke(
                                    tick,
                                    with: .color(isQtr ? style.goldLight.opacity(0.85) : style.goldMid.opacity(0.42)),
                                    lineWidth: isQtr ? 0.85 : 0.45
                                )
                            }

                            context.stroke(
                                Path(ellipseIn: innerRect),
                                with: .color(isComposerOpen ? style.goldAmberGlow : style.goldCream.opacity(0.55)),
                                lineWidth: isComposerOpen ? 1.15 : 0.7
                            )
                        }
                        .frame(width: dialSize, height: dialSize)
                        .shadow(color: Color.black.opacity(0.82), radius: 3.5, x: 0, y: 2.4)

                        Text("\(activeCount)/\(totalCount)")
                            .font(.system(size: max(9.5, dialSize * 0.275), weight: .regular, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(isComposerOpen ? style.goldCream : style.primaryInk)
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .jadeTooltip(tooltipCompose)
                .accessibilityLabel(tooltipCompose)
                .offset(x: w - dialSize - 14)
            }
            .frame(width: w, height: h, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { onToggleCompose() }
            .onHover { hovering in
                JadeScrollActivity.shared.applyHover(hovering, to: &isBarHovered)
            }
        }
    }
}

// MARK: - 2×2 Full-Width Silk-Ruled Engraving Row (`错金乌丝排字行`)

private struct YujianSilkEngravingRow: View {
    let item: JadeNoteDeckItem
    let showSilkDivider: Bool
    let style: YujianInstrumentStyle
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onToggle: () -> Void
    let onPin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                YujianJadeCompletionControl(
                    isDone: item.isDone,
                    diameter: 15.2,
                    style: style,
                    reduceMotion: reduceMotion,
                    action: onToggle
                )

                Button(action: onToggle) {
                    YujianGoldStrikethroughText(
                        text: item.text,
                        isDone: item.isDone,
                        font: .system(size: 11.4, weight: .regular),
                        style: style,
                        lineLimit: 1
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)

                if isHovered {
                    HStack(spacing: 2) {
                        if !item.isDone {
                            YujianWhisperIconButton(
                                icon: item.isPinned ? .pinFilled : .pin,
                                tooltip: resolveText(item.isPinned ? "quicknote.action.unpin" : "quicknote.action.pin"),
                                tint: item.isPinned ? style.goldLight : style.secondaryInk,
                                hoverTint: style.goldLight,
                                size: 9,
                                hitSize: 17,
                                action: onPin
                            )
                        }
                        YujianWhisperIconButton(
                            icon: .trash,
                            tooltip: resolveText("quicknote.action.delete"),
                            tint: style.secondaryInk,
                            hoverTint: JadeObsidianPalette.cinnabar,
                            size: 9,
                            hitSize: 17,
                            action: onDelete
                        )
                    }
                } else if item.isPinned && !item.isDone {
                    YujianBrassStudPin(style: style, diameter: 5.5)
                }
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if item.isDone {
                    LinearGradient(
                        colors: [Color(red: 0.068, green: 0.072, blue: 0.084), Color(red: 0.052, green: 0.056, blue: 0.066)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                } else if isHovered {
                    Color.white.opacity(0.055)
                } else {
                    LinearGradient(
                        colors: [Color(red: 0.132, green: 0.139, blue: 0.152), Color(red: 0.106, green: 0.112, blue: 0.125)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }

            if showSilkDivider {
                YujianInlaidGoldSilkRule(style: style, horizontalInset: 1, prominent: true)
            }
        }
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}
