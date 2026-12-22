import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Yishu (译枢) Horological Rosetta Seal & Transcriber Parts (`Horology/` SSOT)

// MARK: - 1. Twin-Hemisphere Horological Rosetta Language Dial (`双半球错金通译盘`)

/// CNC 48/60-tick dual-stepped brass watch bezel housing a twin-hemisphere bilingual Rosetta face:
/// - Upper hemisphere: active translation engine Jade icon medallion (`engineAppleLocal`..`engineCustomHTTP`)
/// - Equatorial brushed-gold meridian bar + twin curved directional transfer arcs
/// - Lower/central hemisphere: crisp horological target/pair code (`简中` / `EN` / `EN ⇄ 简中`)
/// - Optional 4-layer static circular emerald/amber corona strictly bounded inside `0.496 * side` (`0%` CPU, zero `.clear`).
struct YishuRosettaDial: View {
    let diameter: CGFloat
    let palette: JadeInstrumentPalette
    let targetCode: String
    var sourceCode: String? = nil
    var engineIconName: String = "engineAppleLocal"
    var tickCount: Int = 48
    var coronaTone: JadeInstrumentJewelTone? = nil
    var showOuterCoronaSpace: Bool = false
    var showCenterText: Bool = true

    var body: some View {
        ZStack {
            Canvas { ctx, sz in
                let side = min(sz.width, sz.height)
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let outerR = side * (showOuterCoronaSpace ? 0.436 : 0.484)
                let bezelW = max(2.6, outerR * 0.185)
                let innerR = outerR - bezelW

                // 1. Optional 4-layer static circular corona (emerald = translated ready, amber = missing pack)
                if let tone = coronaTone, showOuterCoronaSpace {
                    let jewel = palette.jewelColors(for: tone)
                    let bloomR = side * 0.496
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: c.x - bloomR, y: c.y - bloomR, width: bloomR * 2, height: bloomR * 2)),
                        with: .radialGradient(
                            Gradient(stops: [
                                .init(color: jewel.mid.opacity(0.0), location: 0.70),
                                .init(color: jewel.highlight.opacity(0.72), location: 0.85),
                                .init(color: jewel.mid.opacity(0.40), location: 0.92),
                                .init(color: jewel.mid.opacity(0.0), location: 1.00)
                            ]),
                            center: c,
                            startRadius: 0,
                            endRadius: bloomR
                        )
                    )
                }

                // 2. Grounded contact shadow halo
                let shadowR = outerR + 1.4
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - shadowR, y: c.y - shadowR + 1.2, width: shadowR * 2, height: shadowR * 2)),
                    with: .color(palette.dropShadow.opacity(palette.isCeladon ? 0.34 : 0.72))
                )

                // 3. Outer CNC conic brushed 18K champagne-gold bezel
                let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
                ctx.fill(
                    Path(ellipseIn: outerRect),
                    with: .conicGradient(
                        Gradient(stops: [
                            .init(color: palette.goldCream, location: 0.00),
                            .init(color: palette.goldDeep, location: 0.18),
                            .init(color: palette.goldLight, location: 0.36),
                            .init(color: palette.goldBronzeShadow, location: 0.56),
                            .init(color: palette.goldCream, location: 0.76),
                            .init(color: palette.goldMid, location: 0.90),
                            .init(color: palette.goldCream, location: 1.00)
                        ]),
                        center: c,
                        angle: .degrees(-42)
                    )
                )

                // Recessed graduation track & inner gold collar
                let trackOuterR = outerR - max(1.4, outerR * 0.048)
                let collarOuterR = innerR + max(2.1, outerR * 0.070)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: c.x - trackOuterR, y: c.y - trackOuterR, width: trackOuterR * 2, height: trackOuterR * 2)),
                    with: .color(palette.isCeladon ? (palette.isDark ? Color(red: 0.055, green: 0.105, blue: 0.098) : palette.wellTop) : Color(red: 0.026, green: 0.029, blue: 0.038))
                )

                let ticks = max(24, tickCount)
                let majorStride = max(1, ticks / 12)
                for i in 0..<ticks {
                    let a = (Double(i) / Double(ticks)) * .pi * 2.0 - .pi / 2.0
                    let isMaj = i % majorStride == 0
                    let r0 = collarOuterR + 0.5
                    let r1 = r0 + max(1.1, trackOuterR - collarOuterR - 1.0) * (isMaj ? 0.84 : 0.45)
                    var tk = Path()
                    tk.move(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
                    tk.addLine(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                    ctx.stroke(
                        tk,
                        with: .color(isMaj ? palette.goldCream.opacity(0.90) : palette.goldMid.opacity(0.42)),
                        lineWidth: isMaj ? 0.78 : 0.40
                    )
                }

                let collarRect = CGRect(x: c.x - collarOuterR, y: c.y - collarOuterR, width: collarOuterR * 2, height: collarOuterR * 2)
                ctx.fill(
                    Path(ellipseIn: collarRect),
                    with: .conicGradient(
                        Gradient(colors: [palette.goldCream, palette.goldMid, palette.goldDeep, palette.goldLight, palette.goldCream]),
                        center: c,
                        angle: .degrees(-32)
                    )
                )

                // 4. Recessed Rosetta Chamber Face
                let wellRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)
                ctx.fill(
                    Path(ellipseIn: wellRect),
                    with: .radialGradient(
                        Gradient(stops: palette.isCeladon
                            ? (palette.isDark
                                ? [
                                    .init(color: Color(red: 0.145, green: 0.228, blue: 0.214), location: 0.00),
                                    .init(color: Color(red: 0.088, green: 0.148, blue: 0.140), location: 0.62),
                                    .init(color: Color(red: 0.052, green: 0.095, blue: 0.088), location: 1.00)
                                ]
                                : [
                                    .init(color: Color(red: 0.970, green: 0.992, blue: 0.985), location: 0.00),
                                    .init(color: Color(red: 0.865, green: 0.930, blue: 0.910), location: 0.64),
                                    .init(color: Color(red: 0.755, green: 0.855, blue: 0.824), location: 1.00)
                                ])
                            : [
                                .init(color: Color(red: 0.095, green: 0.102, blue: 0.116), location: 0.00),
                                .init(color: Color(red: 0.044, green: 0.048, blue: 0.058), location: 0.66),
                                .init(color: Color(red: 0.018, green: 0.020, blue: 0.026), location: 1.00)
                            ]),
                        center: CGPoint(x: c.x - innerR * 0.18, y: c.y - innerR * 0.20),
                        startRadius: 1,
                        endRadius: innerR * 1.15
                    )
                )

                // 5. Twin Curved Bidirectional Translation Transfer Arcs (`双向转译金弧`)
                // Strictly bounded above and below the horizontal centerline (`-136°...-44°` & `44°...136°`)
                // so arrowheads frame the upper crest and lower `EN ⇄ ZH` readout with zero overlap.
                let arcR = innerR * 0.85
                var topArc = Path()
                topArc.addArc(center: c, radius: arcR, startAngle: .degrees(-136), endAngle: .degrees(-44), clockwise: false)
                var botArc = Path()
                botArc.addArc(center: c, radius: arcR, startAngle: .degrees(44), endAngle: .degrees(136), clockwise: false)

                let arcColor: Color = if let tone = coronaTone {
                    palette.jewelColors(for: tone).mid.opacity(0.86)
                } else {
                    palette.goldMid.opacity(palette.isCeladon && !palette.isDark ? 0.68 : 0.58)
                }
                ctx.stroke(topArc, with: .color(arcColor), lineWidth: max(0.85, innerR * 0.036))
                ctx.stroke(botArc, with: .color(arcColor), lineWidth: max(0.85, innerR * 0.036))

                // Tiny crisp arrowheads at the right tip of topArc (-44°) & left tip of botArc (136°)
                let arrowLen = max(2.2, innerR * 0.105)
                for (endDeg, dir): (Double, Double) in [(-44.0, 1.0), (136.0, 1.0)] {
                    let rad = endDeg * .pi / 180.0
                    let tip = CGPoint(x: c.x + cos(rad) * arcR, y: c.y + sin(rad) * arcR)
                    let tanAngle = rad + .pi * 0.5 * dir
                    var arrow = Path()
                    let p1 = CGPoint(
                        x: tip.x - cos(tanAngle - 0.52) * arrowLen,
                        y: tip.y - sin(tanAngle - 0.52) * arrowLen
                    )
                    let p2 = CGPoint(
                        x: tip.x - cos(tanAngle + 0.52) * arrowLen,
                        y: tip.y - sin(tanAngle + 0.52) * arrowLen
                    )
                    arrow.move(to: p1)
                    arrow.addLine(to: tip)
                    arrow.addLine(to: p2)
                    ctx.stroke(arrow, with: .color(palette.goldCream.opacity(0.92)), lineWidth: max(0.75, innerR * 0.03))
                }

                // Equatorial Rosetta hairline separating engine crest from language seal (when text shown)
                if showCenterText && innerR >= 16 {
                    var eq = Path()
                    eq.move(to: CGPoint(x: c.x - innerR * 0.64, y: c.y))
                    eq.addLine(to: CGPoint(x: c.x + innerR * 0.64, y: c.y))
                    ctx.stroke(
                        eq,
                        with: .linearGradient(
                            Gradient(colors: [palette.goldMid.opacity(0.0), palette.goldLight.opacity(0.65), palette.goldMid.opacity(0.0)]),
                            startPoint: CGPoint(x: c.x - innerR * 0.64, y: c.y),
                            endPoint: CGPoint(x: c.x + innerR * 0.64, y: c.y)
                        ),
                        lineWidth: 0.72
                    )
                }

                // Crisp outer specular rim & inner shadow lip
                ctx.stroke(Path(ellipseIn: outerRect), with: .color(palette.goldCream.opacity(0.74)), lineWidth: 0.68)
                ctx.stroke(Path(ellipseIn: wellRect), with: .color(Color.black.opacity(palette.isCeladon ? 0.22 : 0.84)), lineWidth: 0.9)
            }

            // Center / Hemisphere Embossment
            if !showCenterText {
                // Pure zero-text emblem mode (`1×1` Control Center Song Celadon Orb — HOROLOGY_INSTRUMENT_STANDARD §2.1!)
                let iconName = JadeIconName.resolve(engineIconName, fallback: .translateText)
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: palette.isCeladon && !palette.isDark
                                    ? [palette.raisedCardTop, palette.shellMid]
                                    : [palette.shellTop, palette.wellTop],
                                center: UnitPoint(x: 0.34, y: 0.28),
                                startRadius: 1,
                                endRadius: diameter * 0.24
                            )
                        )
                        .frame(width: diameter * 0.44, height: diameter * 0.44)
                        .overlay(Circle().strokeBorder(palette.conicGoldGradient, lineWidth: 0.9))

                    JadeIcon(
                        name: iconName,
                        size: max(12, diameter * 0.24),
                        style: .engraved,
                        monochromeColor: palette.isCeladon && !palette.isDark ? palette.warmGoldInk : palette.goldCream
                    )
                }
            } else if diameter < 42 {
                // Compact dial: crisp target code centered
                Text(targetCode)
                    .font(.system(size: max(8.5, diameter * 0.28), weight: .bold, design: .rounded))
                    .foregroundStyle(palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                    .padding(.horizontal, 4)
            } else {
                // Full Twin-Hemisphere Rosetta Readout: Upper Engine Crest / Lower Target or Pair Seal
                VStack(spacing: max(3.5, diameter * 0.072)) {
                    JadeIcon(
                        name: JadeIconName.resolve(engineIconName, fallback: .engineAppleLocal),
                        size: max(11, diameter * 0.17),
                        style: .engraved,
                        monochromeColor: palette.isCeladon && !palette.isDark ? palette.warmGoldInk : palette.goldLight
                    )
                    .padding(.top, diameter * 0.01)

                    if let src = sourceCode, !src.isEmpty, diameter >= 78 {
                        HStack(spacing: 2.5) {
                            Text(src)
                                .font(.system(size: max(8.2, diameter * 0.105), weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.secondaryInk)
                            JadeIcon(
                                name: .swapHorizontal,
                                size: max(7, diameter * 0.085),
                                style: .engraved,
                                monochromeColor: palette.goldLight
                            )
                            Text(targetCode)
                                .font(.system(size: max(8.6, diameter * 0.115), weight: .bold, design: .rounded))
                                .foregroundStyle(palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                        .padding(.horizontal, 8)
                    } else {
                        Text(targetCode)
                            .font(.system(size: max(9.5, diameter * 0.175), weight: .bold, design: .rounded))
                            .foregroundStyle(palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                            .padding(.horizontal, 8)
                    }
                }
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
    }
}

// MARK: - 2. Bidirectional Brass Language Flip-Bridge (`鎏金双向互译枢轴`)

struct YishuLanguageFlipBridge: View {
    let sourceLabel: String
    let targetLabel: String
    let palette: JadeInstrumentPalette
    let tooltip: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = Capsule(style: .continuous)
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            HStack(spacing: 5) {
                Text(sourceLabel)
                    .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .fixedSize()

                // Raised circular brushed-brass pivot coin
                ZStack {
                    Circle()
                        .fill(palette.brushedGoldVertical)
                        .frame(width: 15, height: 15)
                        .overlay(Circle().strokeBorder(palette.goldCream.opacity(0.85), lineWidth: 0.55))
                        .shadow(color: palette.dropShadow.opacity(0.55), radius: 1.5, y: 0.8)
                    JadeIcon(
                        name: .swapHorizontal,
                        size: 8.5,
                        style: .engraved,
                        monochromeColor: palette.goldBronzeShadow
                    )
                }

                Text(targetLabel)
                    .font(.system(size: 9.4, weight: .bold, design: .rounded))
                    .foregroundStyle(palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background {
                JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 3.0)
            }
            .overlay(
                shape.strokeBorder(
                    isHovered ? palette.goldCream.opacity(0.78) : palette.goldMid.opacity(0.38),
                    lineWidth: 0.78
                )
            )
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
    }
}

// MARK: - 3. Five-Engine CNC Selector Turret (`五枢引擎直切机械槽`)

/// Machined recessed bar housing all 5 dedicated `JUI-15` Liquid-Glass Jade engine icons
/// (`engineAppleLocal`, `engineGoogle`, `engineMicrosoft`, `engineOpenAI`, `engineCustomHTTP`).
struct YishuEngineTurretBar: View {
    let options: [JadeTranslateDeckEngineOption]
    let palette: JadeInstrumentPalette
    var compact: Bool = false
    let resolveText: (String) -> String
    let onSelect: (String) -> Void

    @State private var hoveredID: String?

    var body: some View {
        let wellShape = RoundedRectangle(cornerRadius: compact ? 8.5 : 10, style: .continuous)
        HStack(spacing: compact ? 2.5 : 4) {
            ForEach(options) { option in
                let isHovered = hoveredID == option.id
                let itemShape = RoundedRectangle(cornerRadius: compact ? 6.5 : 7.5, style: .continuous)
                let label = resolveText(option.titleKey)

                Button {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                    onSelect(option.actionID)
                } label: {
                    ZStack(alignment: .topTrailing) {
                        HStack(spacing: 4) {
                            JadeIcon(
                                name: JadeIconName.resolve(option.iconName, fallback: .engineAppleLocal),
                                size: compact ? 11.5 : 12.5,
                                style: .engraved,
                                monochromeColor: option.isSelected
                                    ? (palette.isCeladon && !palette.isDark ? palette.warmGoldInk : palette.goldCream)
                                    : (palette.isCeladon && !palette.isDark ? palette.secondaryInk.opacity(0.85) : palette.secondaryInk.opacity(0.88))
                            )
                            if !compact {
                                Text(label)
                                    .font(.system(size: 8.8, weight: option.isSelected ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(
                                        option.isSelected
                                            ? (palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream)
                                            : palette.secondaryInk
                                    )
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }
                        .padding(.horizontal, compact ? 5.5 : 6.5)
                        .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? 21 : 24, maxHeight: compact ? 21 : 24)
                        .background {
                            if option.isSelected {
                                itemShape
                                    .fill(
                                        LinearGradient(
                                            colors: palette.isCeladon
                                                ? [palette.raisedCardTop, palette.shellMid]
                                                : [palette.raisedCardTop, palette.shellBottom],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .overlay(itemShape.strokeBorder(palette.conicGoldGradient, lineWidth: 1.0))
                                    .shadow(color: palette.dropShadow.opacity(0.42), radius: 1.8, y: 0.9)
                            } else if isHovered {
                                itemShape
                                    .fill(palette.goldMid.opacity(palette.isCeladon ? 0.14 : 0.12))
                                    .overlay(itemShape.strokeBorder(palette.goldMid.opacity(0.35), lineWidth: 0.6))
                            }
                        }

                        if option.isSelected {
                            JadeInstrumentJewel(
                                tone: .emerald,
                                palette: palette,
                                diameter: 3.8,
                                lit: true,
                                colletRing: false
                            )
                            .padding(.top, 2)
                            .padding(.trailing, 2)
                        }
                    }
                }
                .buttonStyle(.plain)
                .jadeCursor(.pointer)
                .focusEffectDisabled()
                .onHover { hoveredID = $0 ? option.id : (hoveredID == option.id ? nil : hoveredID) }
                .jadeTooltip(label)
                .accessibilityLabel(label)
            }
        }
        .padding(2.5)
        .background {
            JadeInstrumentRecessedWell(shape: wellShape, palette: palette, overhangHeight: 3.5)
        }
    }
}

// MARK: - 4. Warm-Gold Engraved Input Slot (`暖金内壁微光刻字译槽`)

struct YishuEngravingInputSlot: View {
    @Binding var text: String
    let placeholder: String
    let palette: JadeInstrumentPalette
    var fontSize: CGFloat = 11.0
    var compact: Bool = false
    var isPreviewMode: Bool = false
    var submitTooltip: String
    let onSubmit: () -> Void

    @State private var isSubmitHovered = false

    var body: some View {
        let radius: CGFloat = compact ? 9 : 11
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let textNSColor: NSColor = palette.isCeladon && !palette.isDark
            ? NSColor(palette.primaryInk)
            : NSColor(palette.goldCream)
        let placeholderNSColor: NSColor = palette.isCeladon && !palette.isDark
            ? NSColor(palette.tertiaryInk)
            : NSColor(palette.goldMid.opacity(0.58))
        let insertionNSColor = NSColor(palette.amberHighlight)

        HStack(spacing: 6) {
            if isPreviewMode {
                Text(text.isEmpty ? placeholder : text)
                    .font(.system(size: fontSize, weight: .regular))
                    .foregroundStyle(
                        text.isEmpty
                            ? (palette.isCeladon && !palette.isDark ? palette.tertiaryInk : palette.goldMid.opacity(0.62))
                            : (palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream)
                    )
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .frame(height: fontSize + 7)
            } else {
                YishuInlineInputField(
                    text: $text,
                    placeholder: placeholder,
                    fontSize: fontSize,
                    textColor: textNSColor,
                    placeholderColor: placeholderNSColor,
                    insertionColor: insertionNSColor,
                    onSubmit: onSubmit
                )
                .frame(minWidth: 0, maxWidth: .infinity)
                .frame(height: fontSize + 7)
                .jadeCursor(.text)
            }

            // Trailing machined brushed-brass "Translate" stud
            Button {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                onSubmit()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: compact ? 5.5 : 6.5, style: .continuous)
                        .fill(palette.brushedGoldVertical)
                        .overlay(
                            RoundedRectangle(cornerRadius: compact ? 5.5 : 6.5, style: .continuous)
                                .strokeBorder(isSubmitHovered ? palette.goldCream : palette.goldLight.opacity(0.75), lineWidth: 0.7)
                        )
                        .shadow(color: palette.dropShadow.opacity(0.55), radius: 1.8, y: 0.9)

                    JadeIcon(
                        name: .translateText,
                        size: compact ? 10 : 11,
                        style: .engraved,
                        monochromeColor: palette.goldBronzeShadow
                    )
                }
                .frame(width: compact ? 22 : 25, height: compact ? 20 : 22)
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .focusEffectDisabled()
            .onHover { isSubmitHovered = $0 }
            .jadeTooltip(submitTooltip)
            .accessibilityLabel(submitTooltip)
        }
        .padding(.leading, compact ? 8 : 10)
        .padding(.trailing, compact ? 3.5 : 4.5)
        .padding(.vertical, compact ? 3 : 4)
        .background {
            ZStack {
                JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: compact ? 4.5 : 6.0)
                if !text.isEmpty {
                    shape.strokeBorder(palette.amberHighlight.opacity(0.42), lineWidth: 0.85)
                }
            }
        }
    }
}

/// Click-to-focus inline `NSTextField` safely acquiring `JadeKeyAcquiringPanel` inside `IslandPanel` / Control Center
/// without stealing focus on appear (`BKD-09` compliant: zero `@FocusState` outside View).
struct YishuInlineInputField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let fontSize: CGFloat
    let textColor: NSColor
    let placeholderColor: NSColor
    let insertionColor: NSColor
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> YishuInlineKeyTextField {
        let field = YishuInlineKeyTextField()
        field.delegate = context.coordinator
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingHead
        field.cell?.isScrollable = true
        field.font = .systemFont(ofSize: fontSize, weight: .regular)
        field.textColor = textColor
        field.insertionColor = insertionColor
        field.stringValue = text
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: placeholderColor,
                .font: NSFont.systemFont(ofSize: fontSize, weight: .regular)
            ]
        )
        return field
    }

    func updateNSView(_ nsView: YishuInlineKeyTextField, context: Context) {
        context.coordinator.parent = self
        nsView.textColor = textColor
        nsView.insertionColor = insertionColor
        if nsView.stringValue != text, nsView.currentEditor() == nil {
            nsView.stringValue = text
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: YishuInlineInputField

        init(_ parent: YishuInlineInputField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            if let field = obj.object as? YishuInlineKeyTextField {
                field.releaseAcquiredPanelKeyIfNeeded()
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onSubmit()
                return true
            }
            return false
        }
    }
}

final class YishuInlineKeyTextField: NSTextField {
    var insertionColor: NSColor = JadeObsidianPalette.champagneBrightSRGB.nsColor
    private var didAcquirePanelKey = false
    private weak var acquiredPanel: (any JadeKeyAcquiringPanel)?

    override func mouseDown(with event: NSEvent) {
        if let window {
            if let acquiring = window as? any JadeKeyAcquiringPanel, !window.isKeyWindow {
                acquiring.acquireKeyForInlineInput()
                didAcquirePanelKey = true
                acquiredPanel = acquiring
            } else if let panel = window as? NSPanel, panel.canBecomeKey, !panel.isKeyWindow {
                panel.makeKey()
            }
        }
        super.mouseDown(with: event)
        if let editor = currentEditor() as? NSTextView {
            editor.insertionPointColor = insertionColor
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            releaseAcquiredPanelKeyIfNeeded()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    func releaseAcquiredPanelKeyIfNeeded() {
        guard didAcquirePanelKey else { return }
        didAcquirePanelKey = false
        let panel = acquiredPanel
        acquiredPanel = nil
        panel?.releaseKeyForInlineInput()
    }
}

// MARK: - 5. Machined Horological Action Medallion (`微刻器物动作扣`)

struct YishuMicroActionStud: View {
    let icon: JadeIconName
    var title: String? = nil
    let tooltip: String
    let palette: JadeInstrumentPalette
    var prominent: Bool = false
    var amberTone: Bool = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        let shape = Capsule(style: .continuous)
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            HStack(spacing: 4) {
                JadeIcon(
                    name: icon,
                    size: title == nil ? 10.5 : 9.8,
                    style: .engraved,
                    monochromeColor: foregroundColor
                )
                if let title, !title.isEmpty {
                    Text(title)
                        .font(.system(size: 9.2, weight: .semibold, design: .rounded))
                        .foregroundStyle(foregroundColor)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .padding(.horizontal, title == nil ? 6 : 8.5)
            .frame(minHeight: 22, maxHeight: 22)
            .background {
                if prominent {
                    shape
                        .fill(
                            amberTone
                                ? LinearGradient(colors: [palette.amberHighlight, palette.amberMid, palette.amberDeep], startPoint: .top, endPoint: .bottom)
                                : palette.brushedGoldVertical
                        )
                        .overlay(shape.strokeBorder(palette.goldCream.opacity(0.85), lineWidth: 0.7))
                        .shadow(color: palette.dropShadow.opacity(0.55), radius: 1.8, y: 0.9)
                } else {
                    ZStack {
                        JadeInstrumentRecessedWell(shape: shape, palette: palette, overhangHeight: 2.8)
                        if isHovered {
                            shape.strokeBorder(palette.goldLight.opacity(0.75), lineWidth: 0.8)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .focusEffectDisabled()
        .onHover { isHovered = $0 }
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
    }

    private var foregroundColor: Color {
        if prominent {
            return palette.goldBronzeShadow
        }
        return isHovered
            ? (palette.isCeladon && !palette.isDark ? palette.primaryInk : palette.goldCream)
            : (palette.isCeladon && !palette.isDark ? palette.primaryInk.opacity(0.86) : palette.primaryInk.opacity(0.90))
    }
}

// MARK: - 6. Bespoke Bilingual Stele Mist Shutter (`双语碑匣对开迷雾闭闸`)

/// Mechanical privacy deformation for Yishu ("Deformation is State"): dual opposing bilingual stele plates
/// etched with fine parallel inscription lines close across a central champagne-gold meridian bar, locked by a
/// clean double-bezel Rosetta mist seal (`0%` idle CPU, zero source/translated text leakage).
struct YishuMistShutterView: View {
    let palette: JadeInstrumentPalette
    let cornerRadius: CGFloat
    let caption: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { proxy in
            let w = max(56, proxy.size.width)
            let h = max(56, proxy.size.height)
            let showCaption = h >= 104 && w >= 120
            let sealD = max(34, min(60, min(w, h) * 0.44))

            ZStack {
                if palette.isCeladon {
                    JadeInstrumentCeladonShell(shape: shape, palette: palette, brushedGoldOutline: true)
                } else {
                    JadeInstrumentObsidianShell(palette: palette, cornerRadius: cornerRadius, showsCornerScrews: true)
                }

                // Twin opposing carved bilingual stele leaves meeting horizontally along gold meridian seam
                VStack(spacing: 2.5) {
                    bilingualSteleLeaf(isUpper: true)
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [palette.goldDeep, palette.goldCream, palette.goldMid, palette.goldDeep],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 1.6)
                    bilingualSteleLeaf(isUpper: false)
                }
                .padding(palette.isCeladon ? 10 : 12)
                .allowsHitTesting(false)

                VStack(spacing: showCaption ? 5 : 0) {
                    ZStack {
                        Circle()
                            .fill(palette.conicGoldGradient)
                            .frame(width: sealD, height: sealD)
                            .shadow(color: palette.dropShadow.opacity(0.66), radius: 3.2, y: 1.8)

                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: palette.isCeladon
                                        ? [palette.raisedCardTop, palette.wellTop]
                                        : [palette.shellTop, palette.wellTop],
                                    center: UnitPoint(x: 0.32, y: 0.28),
                                    startRadius: 1,
                                    endRadius: sealD * 0.54
                                )
                            )
                            .frame(width: sealD - 5.2, height: sealD - 5.2)
                            .overlay(Circle().strokeBorder(palette.goldBronzeShadow.opacity(0.60), lineWidth: 0.7))

                        JadeIcon(
                            name: .mistVeil,
                            size: max(13, sealD * 0.36),
                            style: .engraved,
                            monochromeColor: palette.isCeladon && !palette.isDark ? palette.warmGoldInk : palette.goldCream
                        )
                    }

                    if showCaption {
                        Text(caption)
                            .font(.system(size: 8.8, weight: .semibold, design: .rounded))
                            .tracking(0.55)
                            .foregroundStyle(palette.isCeladon ? palette.secondaryInk : palette.warmGoldInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                    }
                }
            }
            .frame(width: w, height: h)
            .clipShape(shape)
        }
        .accessibilityLabel(caption)
    }

    private func bilingualSteleLeaf(isUpper: Bool) -> some View {
        let leafShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return leafShape
            .fill(
                LinearGradient(
                    colors: isUpper
                        ? [palette.raisedCardTop, palette.shellMid]
                        : [palette.shellTop, palette.shellBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                // Fine carved horizontal bilingual inscription grooves
                Canvas { ctx, sz in
                    var lines = Path()
                    var y: CGFloat = 7
                    while y < sz.height - 5 {
                        let inset: CGFloat = (Int(y) % 2 == 0) ? 10 : 18
                        lines.move(to: CGPoint(x: inset, y: y))
                        lines.addLine(to: CGPoint(x: max(inset + 6, sz.width - inset), y: y))
                        y += 7.5
                    }
                    ctx.stroke(lines, with: .color(palette.silkRule.opacity(0.88)), lineWidth: 0.65)
                }
                .clipShape(leafShape)
            }
            .overlay(leafShape.strokeBorder(palette.silkRule, lineWidth: 0.72))
    }
}
