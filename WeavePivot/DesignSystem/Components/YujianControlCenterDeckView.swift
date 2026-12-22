import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Song Celadon Liquid Glass Control Center Deck (`2×2` · `4×2` · `迷雾机械百叶窗`, ADR-039)

/// Translates Yujian (`玉笺`) into thick-rimmed Song Dynasty Celadon Liquid Glass for the Menu Bar Control Center
/// with authentic Light (`宋瓷青玉`) and Dark (`玄墨青玉`) adaptation (`Image 1`).
struct YujianControlCenterDeckView: View {
    let model: JadeNoteDeckModel
    let tileSize: ControlCenterTileSize
    let style: YujianInstrumentStyle
    let items: [JadeNoteDeckItem]
    let completionFraction: Double
    @Binding var isComposerOpen: Bool
    @Binding var draftText: String
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let onSubmitDraft: () -> Void
    let onToggleItem: (JadeNoteDeckItem) -> Void
    let onPinItem: (JadeNoteDeckItem) -> Void
    let onToggleShowCompleted: (Bool?) -> Void

    @State private var isFoldHovered = false
    @State private var isPenHovered = false

    var body: some View {
        ZStack {
            if model.status == .mistRedacted {
                YujianMistLouverShutter(
                    style: style,
                    cornerRadius: 20,
                    slatCount: tileSize == .card2x2 ? 6 : 5,
                    showsCornerScrews: false
                )
                .transition(.opacity)
            } else {
                switch tileSize {
                case .wide4x2:
                    celadonEngravingBar4x2
                default:
                    celadonFoldedCard2x2
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: model.status)
    }

    // MARK: - 2×2 Song Celadon Folded-Corner Main Card (`青玉折笺主卡`)

    private var celadonFoldedCard2x2: some View {
        let visibleItems = Array(items.prefix(isComposerOpen ? 2 : 3))

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(96, proxy.size.width)
                    let h = max(96, proxy.size.height)
                    let foldSize = max(28, min(36, min(w, h) * 0.235))

                    ZStack(alignment: .bottomTrailing) {
                        YujianCeladonGlassSurface(style: style, cornerRadius: 20)

                        VStack(alignment: .leading, spacing: 0) {
                            // Top-left physical radial-brushed champagne-gold thumbtack pin (`拉丝香槟金止动销`)
                            HStack {
                                Button {
                                    if let first = items.first { onPinItem(first) }
                                } label: {
                                    YujianBrassStudPin(
                                        style: style,
                                        diameter: 12.5,
                                        isActive: items.first?.isPinned ?? true
                                    )
                                    .contentShape(Circle().inset(by: -5))
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                .jadeTooltip(resolveText((items.first?.isPinned ?? false) ? "quicknote.action.unpin" : "quicknote.action.pin"))

                                Spacer(minLength: 0)
                            }
                            .padding(.top, 10)
                            .padding(.horizontal, 11)
                            .padding(.bottom, 4)

                            if isComposerOpen {
                                YujianEngravingSlotComposer(
                                    text: $draftText,
                                    placeholder: resolveText(model.placeholder),
                                    fontSize: 11.0,
                                    style: style,
                                    capsuleStyle: true,
                                    onSubmit: onSubmitDraft,
                                    onCancel: {
                                        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                            isComposerOpen = false
                                        }
                                    }
                                )
                                .padding(.horizontal, 10)
                                .padding(.bottom, 5)
                            }

                            if visibleItems.isEmpty && !isComposerOpen {
                                Spacer(minLength: 0)
                                Button {
                                    withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                        isComposerOpen = true
                                    }
                                } label: {
                                    Text(JadeObsidianNoteDeckView.emptyStateText(for: model, resolveText: resolveText))
                                        .font(.system(size: 11, weight: .regular))
                                        .foregroundStyle(style.secondaryInk)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 12)
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                Spacer(minLength: 0)
                            } else {
                                VStack(spacing: 0) {
                                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { idx, item in
                                        celadonSilkRow(
                                            item: item,
                                            fontSize: 11.1,
                                            pearlSize: 11.2,
                                            leadingIndent: 10,
                                            trailingIndent: 10,
                                            showRule: idx < visibleItems.count - 1
                                        )
                                        .frame(maxHeight: .infinity)
                                    }
                                }
                                .padding(.bottom, foldSize * 0.62)
                            }
                        }

                        // Signature bottom-right organic rolled brushed-gold corner (`折起金角` — tap opens inline quick compose)
                        Button {
                            guard !model.isPreviewMode else { return }
                            withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                isComposerOpen.toggle()
                            }
                        } label: {
                            YujianFoldedGoldCorner(
                                style: style,
                                corner: .bottomRight,
                                foldSize: foldSize,
                                isHovered: isFoldHovered
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .jadeCursor(.pointer)
                        .jadeTooltip(resolveText(isComposerOpen ? "component.action.cancel" : "quicknote.action.add"))
                        .accessibilityLabel(resolveText("quicknote.action.add"))
                        .onHover { hovering in
                            JadeScrollActivity.shared.applyHover(hovering, to: &isFoldHovered)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .frame(width: w, height: h)
                }
            }
    }

    // MARK: - 4×2 Horizontal Celadon Engraving Bar (`宽幅青玉镇纸简台`)

    private var celadonEngravingBar4x2: some View {
        let visibleItems = Array(items.prefix(3))

        return Color.clear
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .overlay {
                GeometryReader { proxy in
                    let w = max(180, proxy.size.width)
                    let h = max(96, proxy.size.height)
                    let dialDiameter = max(46, min(58, h * 0.38))

                    ZStack {
                        YujianCeladonGlassSurface(style: style, cornerRadius: 20)

                        HStack(alignment: .top, spacing: 12) {
                            // Left glossy translucent Song celadon concentric jade torus dial (`半透明青玉同心计数眼`)
                            VStack {
                                Button {
                                    onToggleShowCompleted(nil)
                                } label: {
                                    YujianCeladonConcentricDial(
                                        completionFraction: completionFraction,
                                        activeCount: model.activeCount,
                                        diameter: dialDiameter,
                                        style: style,
                                        reduceMotion: reduceMotion
                                    )
                                    .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .jadeCursor(.pointer)
                                .jadeTooltip(resolveText("quicknote.settings.showCompleted"))
                                Spacer(minLength: 0)
                            }
                            .padding(.top, 2)

                            // Right engraving deck: deeply carved frosted celadon stylus channel + 3 silk-ruled ink rows
                            VStack(alignment: .leading, spacing: 6) {
                                if isComposerOpen {
                                    YujianEngravingSlotComposer(
                                        text: $draftText,
                                        placeholder: resolveText(model.placeholder),
                                        fontSize: 11.5,
                                        style: style,
                                        capsuleStyle: true,
                                        onSubmit: onSubmitDraft,
                                        onCancel: {
                                            withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                                isComposerOpen = false
                                            }
                                        }
                                    )
                                    .frame(height: 26)
                                } else {
                                    Button {
                                        guard !model.isPreviewMode else { return }
                                        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                                            isComposerOpen = true
                                        }
                                    } label: {
                                        ZStack {
                                            YujianRecessedWell(style: style, cornerRadius: 12.5)
                                            YujianGoldStylusPen(style: style, knurledGrip: false, highlighted: isPenHovered)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 5)
                                        }
                                        .frame(height: 26)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .jadeCursor(.pointer)
                                    .jadeTooltip(resolveText("quicknote.action.add"))
                                    .accessibilityLabel(resolveText("quicknote.action.add"))
                                    .onHover { hovering in
                                        JadeScrollActivity.shared.applyHover(hovering, to: &isPenHovered)
                                    }
                                }

                                if visibleItems.isEmpty {
                                    Spacer(minLength: 0)
                                    Text(JadeObsidianNoteDeckView.emptyStateText(for: model, resolveText: resolveText))
                                        .font(.system(size: 11.2, weight: .regular))
                                        .foregroundStyle(style.secondaryInk)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Spacer(minLength: 0)
                                } else {
                                    VStack(spacing: 0) {
                                        ForEach(Array(visibleItems.enumerated()), id: \.element.id) { idx, item in
                                            celadonSilkRow(
                                                item: item,
                                                fontSize: 11.8,
                                                pearlSize: 11.8,
                                                leadingIndent: 4,
                                                trailingIndent: 8,
                                                showRule: idx < visibleItems.count - 1
                                            )
                                            .frame(maxHeight: .infinity)
                                        }
                                    }
                                    .frame(maxHeight: .infinity)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .frame(width: w, height: h)
                }
            }
    }

    // MARK: - Silk-Ruled Song Celadon Row (`青玉乌丝行`)

    private func celadonSilkRow(
        item: JadeNoteDeckItem,
        fontSize: CGFloat,
        pearlSize: CGFloat,
        leadingIndent: CGFloat,
        trailingIndent: CGFloat,
        showRule: Bool
    ) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if item.isDone {
                    YujianJadeCompletionControl(
                        isDone: true,
                        diameter: pearlSize,
                        style: style,
                        reduceMotion: reduceMotion,
                        action: { onToggleItem(item) }
                    )
                } else {
                    Color.clear
                        .frame(width: pearlSize + 3, height: 1)
                }

                Button {
                    onToggleItem(item)
                } label: {
                    YujianGoldStrikethroughText(
                        text: item.text,
                        isDone: item.isDone,
                        font: .system(size: fontSize, weight: .regular),
                        style: style,
                        lineLimit: 1
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
            }
            .padding(.leading, leadingIndent)
            .padding(.trailing, trailingIndent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showRule {
                Canvas { context, size in
                    let y = size.height * 0.5
                    var rule = Path()
                    rule.move(to: CGPoint(x: leadingIndent, y: y))
                    rule.addLine(to: CGPoint(x: size.width - trailingIndent, y: y))
                    context.stroke(rule, with: .color(style.silkRule), lineWidth: 0.78)
                }
                .frame(height: 2)
                .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Thick-Rimmed Refractive Song Celadon Liquid Glass Tile Surface (`宋瓷青玉液态玻璃`)

private struct YujianCeladonGlassSurface: View {
    let style: YujianInstrumentStyle
    let cornerRadius: CGFloat

    var body: some View {
        JadeInstrumentCeladonShell(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            palette: style.palette
        )
    }
}

// MARK: - Glossy Carved Translucent Celadon Jade Torus Dial (`4×2 半透明青玉同心计数眼`)

private struct YujianCeladonConcentricDial: View {
    let completionFraction: Double
    let activeCount: Int
    let diameter: CGFloat
    let style: YujianInstrumentStyle
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            Canvas { context, size in
                let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let outerR = min(size.width, size.height) * 0.48

                // 1. Soft celadon-tinted ambient cast shadow beneath the carved jade jewel
                context.fill(
                    Path(ellipseIn: CGRect(x: c.x - outerR + 0.6, y: c.y - outerR + 2.4, width: outerR * 2, height: outerR * 2)),
                    with: .color(style.dropShadow.opacity(style.isDark ? 0.62 : 0.48))
                )

                // 2. Sculpted outer translucent celadon jade torus ring with wet refractive depth
                let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
                context.fill(
                    Path(ellipseIn: outerRect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: style.isDark ? Color(red: 0.29, green: 0.46, blue: 0.41) : Color(red: 0.88, green: 0.95, blue: 0.92), location: 0.00),
                            .init(color: style.isDark ? Color(red: 0.18, green: 0.34, blue: 0.30) : Color(red: 0.64, green: 0.80, blue: 0.75), location: 0.66),
                            .init(color: style.isDark ? Color(red: 0.12, green: 0.24, blue: 0.21) : Color(red: 0.49, green: 0.70, blue: 0.64), location: 0.90),
                            .init(color: style.isDark ? Color(red: 0.24, green: 0.42, blue: 0.37) : Color(red: 0.74, green: 0.89, blue: 0.84), location: 1.00)
                        ]),
                        center: CGPoint(x: c.x - outerR * 0.18, y: c.y - outerR * 0.22),
                        startRadius: 2,
                        endRadius: outerR
                    )
                )

                // Lower-right internal jade transmitted caustic bloom (key optical cue of real carved glass/jade)
                context.drawLayer { layer in
                    layer.clip(to: Path(ellipseIn: outerRect))
                    let glowRect = CGRect(x: c.x - outerR * 0.1, y: c.y - outerR * 0.1, width: outerR * 1.25, height: outerR * 1.25)
                    layer.fill(
                        Path(ellipseIn: glowRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                style.jadePearlCaustic.opacity(style.isDark ? 0.34 : 0.68),
                                .clear
                            ]),
                            center: CGPoint(x: c.x + outerR * 0.46, y: c.y + outerR * 0.48),
                            startRadius: 1,
                            endRadius: outerR * 0.68
                        )
                    )
                }

                context.stroke(
                    Path(ellipseIn: outerRect),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(style.isDark ? 0.32 : 0.92),
                            style.isDark ? Color.black.opacity(0.35) : Color(red: 0.38, green: 0.58, blue: 0.52).opacity(0.45)
                        ]),
                        startPoint: CGPoint(x: c.x - outerR, y: c.y - outerR),
                        endPoint: CGPoint(x: c.x + outerR, y: c.y + outerR)
                    ),
                    lineWidth: 1.15
                )

                // 3. Recessed concentric groove + subtle champagne-gold completion arc
                let midR = outerR * 0.73
                let midRect = CGRect(x: c.x - midR, y: c.y - midR, width: midR * 2, height: midR * 2)
                context.stroke(
                    Path(ellipseIn: midRect),
                    with: .color(style.isDark ? Color.black.opacity(0.38) : Color(red: 0.36, green: 0.56, blue: 0.50).opacity(0.34)),
                    lineWidth: 1.2
                )

                if completionFraction > 0 {
                    var prog = Path()
                    prog.addArc(
                        center: c,
                        radius: midR,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(-90 + 360 * max(0, min(1, completionFraction))),
                        clockwise: false
                    )
                    context.stroke(
                        prog,
                        with: .linearGradient(
                            Gradient(colors: [style.goldCream, style.goldMid]),
                            startPoint: CGPoint(x: c.x, y: c.y - midR),
                            endPoint: CGPoint(x: c.x + midR, y: c.y + midR)
                        ),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                    )
                }

                // 4. Inner luminous frosted dome well (exact glassy central lens of Image 1)
                let innerR = outerR * 0.58
                let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
                context.fill(
                    Path(ellipseIn: innerRect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: style.isDark ? Color(red: 0.34, green: 0.54, blue: 0.48) : Color(red: 0.93, green: 0.98, blue: 0.96), location: 0.00),
                            .init(color: style.isDark ? Color(red: 0.22, green: 0.38, blue: 0.34) : Color(red: 0.78, green: 0.89, blue: 0.86), location: 0.65),
                            .init(color: style.isDark ? Color(red: 0.14, green: 0.26, blue: 0.23) : Color(red: 0.62, green: 0.78, blue: 0.73), location: 1.00)
                        ]),
                        center: CGPoint(x: c.x + innerR * 0.22, y: c.y + innerR * 0.24),
                        startRadius: 1,
                        endRadius: innerR
                    )
                )
                context.stroke(
                    Path(ellipseIn: innerRect),
                    with: .color(Color.white.opacity(style.isDark ? 0.24 : 0.88)),
                    lineWidth: 0.9
                )

                // 5. Crisp wet celadon glaze highlight crescent along upper-left bevel
                var crescent = Path()
                crescent.addArc(
                    center: c,
                    radius: outerR * 0.86,
                    startAngle: .degrees(196),
                    endAngle: .degrees(262),
                    clockwise: false
                )
                context.stroke(
                    crescent,
                    with: .color(Color.white.opacity(style.isDark ? 0.34 : 0.86)),
                    style: StrokeStyle(lineWidth: 1.65, lineCap: .round)
                )
            }

            if activeCount > 0 {
                Text("\(activeCount)")
                    .font(.system(size: max(10.0, diameter * 0.22), weight: .light, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(style.primaryInk.opacity(0.62))
            }
        }
        .frame(width: diameter, height: diameter)
        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: completionFraction)
    }
}
