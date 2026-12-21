import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - 3D Machined Brass Mechanical Toggle Switch (`黄铜机械拨闸` — MIC / QUIET)

struct ZhiweiBrassToggleSwitch: View {
    let label: String?
    let isEngaged: Bool
    let engagedTone: ZhiweiJewelTone
    let style: ZhiweiInstrumentStyle
    let width: CGFloat
    let height: CGFloat
    var showsTopBottomJewels: Bool = false
    var showsMicSlashIcon: Bool = false
    let tooltip: String
    let reduceMotion: Bool
    let onToggle: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        let plateShape = RoundedRectangle(cornerRadius: max(5, width * 0.24), style: .continuous)
        let slotW = max(6.5, width * 0.34)
        let slotH = max(16, height * 0.46)

        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            onToggle()
        } label: {
            ZStack {
                // CNC-milled obsidian pocket recess border + beveled brushed-brass switch housing plate
                plateShape
                    .strokeBorder(Color.black.opacity(0.92), lineWidth: 2.2)
                    .padding(-1.2)

                plateShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: style.goldCream, location: 0.00),
                                .init(color: style.goldLight, location: 0.24),
                                .init(color: style.goldMid, location: 0.62),
                                .init(color: style.goldDeep, location: 0.92),
                                .init(color: style.goldLight.opacity(0.85), location: 1.00)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        plateShape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [style.goldCream.opacity(isHovered ? 0.95 : 0.78), style.goldBronzeShadow],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.90
                            )
                    )
                    .shadow(color: Color.black.opacity(0.86), radius: 3.8, x: 0, y: 2.4)

                // Recessed inner plate bevel
                RoundedRectangle(cornerRadius: max(3.5, width * 0.18), style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [style.goldMid.opacity(0.85), style.goldDeep.opacity(0.80)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .padding(2.2)

                VStack(spacing: 2.5) {
                    if let label, !label.isEmpty {
                        Text(label)
                            .font(.system(size: min(8.2, width * 0.29), weight: .semibold, design: .rounded))
                            .tracking(0.35)
                            .foregroundStyle(Color(red: 0.14, green: 0.10, blue: 0.04))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    } else if showsMicSlashIcon {
                        JadeIcon(
                            name: isEngaged ? .microphoneMuted : .microphone,
                            size: 9.5,
                            style: .engraved,
                            monochromeColor: isEngaged ? style.cinnabarDeep : Color(red: 0.16, green: 0.12, blue: 0.05)
                        )
                    }

                    // Milled dark vertical lever gate channel + sculpted 3D foreshortened brass bat-handle toggle
                    ZStack {
                        // Deep recessed gate slot with stepped top bevel shadow
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.018, green: 0.020, blue: 0.026), Color(red: 0.055, green: 0.058, blue: 0.068)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: slotW, height: slotH)
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.96), style.goldCream.opacity(0.28)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 0.9
                                    )
                            )

                        // Machined stepped hexagonal/circular brass pivot collar seated mid-channel
                        Circle()
                            .fill(
                                RadialGradient(
                                    stops: [
                                        .init(color: style.goldCream, location: 0.00),
                                        .init(color: style.goldLight, location: 0.45),
                                        .init(color: style.goldDeep, location: 0.85),
                                        .init(color: style.goldBronzeShadow, location: 1.00)
                                    ],
                                    center: UnitPoint(x: 0.32, y: 0.28),
                                    startRadius: 0.2,
                                    endRadius: slotW * 0.72
                                )
                            )
                            .frame(width: slotW + 2.8, height: slotW + 2.8)
                            .overlay(Circle().strokeBorder(style.goldBronzeShadow.opacity(0.85), lineWidth: 0.6))
                            .shadow(color: Color.black.opacity(0.75), radius: 1.6, x: 0, y: 1.0)

                        // Dark center socket bore inside pivot nut
                        Circle()
                            .fill(Color(red: 0.03, green: 0.03, blue: 0.04))
                            .frame(width: max(3.6, slotW * 0.46), height: max(3.6, slotW * 0.46))

                        // Sculpted 3D tapered conical brass bat-handle tilted sharply UP (engaged) or DOWN (released)
                        Canvas { ctx, sz in
                            let cx = sz.width * 0.5
                            let cy = sz.height * 0.5
                            let tipY = cy + (isEngaged ? -slotH * 0.36 : slotH * 0.36)
                            let tipR = max(3.6, slotW * 0.45)
                            let baseR = max(1.8, slotW * 0.22)

                            // Cast shadow falling down-right inside gate cavity
                            var sh = Path()
                            sh.move(to: CGPoint(x: cx - baseR + 1.4, y: cy + 1.8))
                            sh.addLine(to: CGPoint(x: cx - tipR * 0.82 + 1.8, y: tipY + 2.6))
                            sh.addLine(to: CGPoint(x: cx + tipR * 0.82 + 1.8, y: tipY + 2.6))
                            sh.addLine(to: CGPoint(x: cx + baseR + 1.4, y: cy + 1.8))
                            sh.closeSubpath()
                            ctx.fill(sh, with: .color(Color.black.opacity(0.68)))

                            // Tapered conical brass shaft rising from pivot bore toward tip
                            var shaft = Path()
                            shaft.move(to: CGPoint(x: cx - baseR, y: cy))
                            shaft.addLine(to: CGPoint(x: cx - tipR * 0.80, y: tipY))
                            shaft.addLine(to: CGPoint(x: cx + tipR * 0.80, y: tipY))
                            shaft.addLine(to: CGPoint(x: cx + baseR, y: cy))
                            shaft.closeSubpath()
                            ctx.fill(
                                shaft,
                                with: .linearGradient(
                                    Gradient(stops: [
                                        .init(color: style.goldDeep, location: 0.00),
                                        .init(color: style.goldCream, location: 0.28),
                                        .init(color: style.goldLight, location: 0.56),
                                        .init(color: style.goldBronzeShadow, location: 1.00)
                                    ]),
                                    startPoint: CGPoint(x: cx - tipR, y: cy),
                                    endPoint: CGPoint(x: cx + tipR, y: cy)
                                )
                            )
                            ctx.stroke(shaft, with: .color(style.goldBronzeShadow.opacity(0.65)), lineWidth: 0.5)

                            // Spherical turned brass finial dome at bat tip
                            let domeRect = CGRect(x: cx - tipR, y: tipY - tipR, width: tipR * 2, height: tipR * 2)
                            ctx.fill(
                                Path(ellipseIn: domeRect),
                                with: .radialGradient(
                                    Gradient(stops: [
                                        .init(color: Color.white.opacity(0.95), location: 0.00),
                                        .init(color: style.goldCream, location: 0.28),
                                        .init(color: style.goldMid, location: 0.70),
                                        .init(color: style.goldDeep, location: 1.00)
                                    ]),
                                    center: CGPoint(x: cx - tipR * 0.30, y: tipY - tipR * 0.32),
                                    startRadius: 0.2,
                                    endRadius: tipR * 1.15
                                )
                            )
                            ctx.stroke(Path(ellipseIn: domeRect), with: .color(style.goldBronzeShadow.opacity(0.55)), lineWidth: 0.5)
                        }
                        .frame(width: width - 4, height: slotH + 6)
                    }
                    .frame(height: slotH + 4)

                    if showsTopBottomJewels {
                        ZhiweiJewelBearing(
                            tone: isEngaged ? engagedTone : .dormant,
                            diameter: max(5.6, width * 0.23),
                            style: style,
                            lit: isEngaged,
                            colletRing: true
                        )
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(width: width, height: height)
            .scaleEffect(isPressed ? 0.97 : 1.0)
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isEngaged)
            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isPressed)
            .contentShape(Rectangle().inset(by: -3))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
    }
}

// MARK: - Compartment State 02 Guarded Aviation Approval Toggle Gate (`灵枢保护盖大号审批拨闸` · DENY / ALLOW)

struct ZhiweiGuardedApprovalGate: View {
    let label: String
    let tone: ZhiweiJewelTone
    let style: ZhiweiInstrumentStyle
    let reduceMotion: Bool
    let isInteractive: Bool
    let onTrigger: () -> Void

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        let (hi, mid, deep): (Color, Color, Color) = switch tone {
        case .cinnabar: (style.cinnabarHighlight, style.cinnabarMid, style.cinnabarDeep)
        default: (style.emeraldHighlight, style.emeraldMid, style.emeraldDeep)
        }
        let guardShape = RoundedRectangle(cornerRadius: 7, style: .continuous)

        VStack(spacing: 4.5) {
            Button {
                guard isInteractive else { return }
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                onTrigger()
            } label: {
                ZStack {
                    // 1. Machined recessed anodized mounting bezel base + 4 corner brass mounting bolts
                    guardShape
                        .fill(Color(red: 0.045, green: 0.048, blue: 0.056))
                        .overlay(
                            guardShape
                                .strokeBorder(
                                    LinearGradient(
                                        stops: [
                                            .init(color: style.goldCream.opacity(isHovered ? 0.96 : 0.82), location: 0.00),
                                            .init(color: style.goldMid.opacity(0.85), location: 0.45),
                                            .init(color: style.goldBronzeShadow, location: 1.00)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 2.2
                                )
                        )
                        .shadow(color: Color.black.opacity(0.90), radius: 5.5, x: 0, y: 3.2)

                    // 2. Sculpted 3D machined brass side protective safety walls (left & right CNC aviation cage flanks)
                    HStack(spacing: 0) {
                        RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [style.goldCream, style.goldLight, style.goldMid, style.goldDeep],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 6.2)
                            .overlay(
                                RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                                    .strokeBorder(style.goldBronzeShadow.opacity(0.65), lineWidth: 0.55)
                            )
                            .shadow(color: Color.black.opacity(0.82), radius: 2.0, x: 1.5, y: 1.0)

                        Spacer(minLength: 0)

                        RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [style.goldCream, style.goldLight, style.goldMid, style.goldDeep],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 6.2)
                            .overlay(
                                RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                                    .strokeBorder(style.goldBronzeShadow.opacity(0.65), lineWidth: 0.55)
                            )
                            .shadow(color: Color.black.opacity(0.82), radius: 2.0, x: -1.5, y: 1.0)
                    }
                    .padding(.vertical, 3.0)
                    .padding(.horizontal, 1.5)

                    // 3. Top machined safety-hood hinge pin assembly + bottom retaining crossbar
                    VStack(spacing: 0) {
                        HStack(spacing: 2.5) {
                            RoundedRectangle(cornerRadius: 1.2)
                                .fill(LinearGradient(colors: [style.goldCream, style.goldDeep], startPoint: .top, endPoint: .bottom))
                                .frame(width: 9, height: 4.5)
                            RoundedRectangle(cornerRadius: 1.4)
                                .fill(LinearGradient(colors: [style.goldCream, style.goldLight, style.goldMid], startPoint: .top, endPoint: .bottom))
                                .frame(width: 17, height: 5.2)
                                .overlay(RoundedRectangle(cornerRadius: 1.4).strokeBorder(style.goldBronzeShadow.opacity(0.55), lineWidth: 0.5))
                            RoundedRectangle(cornerRadius: 1.2)
                                .fill(LinearGradient(colors: [style.goldCream, style.goldDeep], startPoint: .top, endPoint: .bottom))
                                .frame(width: 9, height: 4.5)
                        }
                        .padding(.top, 1.8)
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 1.2)
                            .fill(LinearGradient(colors: [style.goldMid, style.goldDeep], startPoint: .top, endPoint: .bottom))
                            .frame(height: 3.2)
                            .padding(.horizontal, 6.5)
                            .padding(.bottom, 2.0)
                    }

                    // 4. Deep sunken obsidian switch cavity + subtle backlit gemstone glow
                    RoundedRectangle(cornerRadius: 4.0, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [mid.opacity(isHovered ? 0.36 : 0.22), Color(red: 0.022, green: 0.024, blue: 0.030)],
                                center: .center,
                                startRadius: 2,
                                endRadius: 22
                            )
                        )
                        .padding(.horizontal, 8.2)
                        .padding(.vertical, 7.2)

                    // 5. Sculpted 3D translucent gemstone-lacquer curved rocker lever (Cinnabar DENY / Emerald ALLOW)
                    ZStack {
                        // Deep cast drop shadow behind the raised rocker lever
                        RoundedRectangle(cornerRadius: 3.8, style: .continuous)
                            .fill(Color.black.opacity(0.86))
                            .frame(width: 24, height: 35)
                            .offset(x: 0.8, y: 2.8)
                            .blur(radius: 1.0)

                        // Brushed-gold metallic collar framing the curved gemstone paddle
                        RoundedRectangle(cornerRadius: 4.0, style: .continuous)
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: style.goldCream, location: 0.00),
                                        .init(color: style.goldLight, location: 0.28),
                                        .init(color: style.goldMid, location: 0.65),
                                        .init(color: style.goldBronzeShadow, location: 1.00)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 24, height: 35)
                            .overlay {
                                // Dual-facet 3D curved translucent Cinnabar / Emerald enamel rocker face
                                VStack(spacing: 0) {
                                    // Upper angled illuminated facet
                                    UnevenRoundedRectangle(
                                        topLeadingRadius: 3.0,
                                        bottomLeadingRadius: 0.5,
                                        bottomTrailingRadius: 0.5,
                                        topTrailingRadius: 3.0,
                                        style: .continuous
                                    )
                                    .fill(
                                        LinearGradient(
                                            stops: [
                                                .init(color: hi.opacity(0.98), location: 0.00),
                                                .init(color: mid, location: 0.72),
                                                .init(color: deep.opacity(0.95), location: 1.00)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    // Milled bright metallic ridge crest across rocker waist
                                    Rectangle()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.white.opacity(0.82), hi.opacity(0.92), Color.white.opacity(0.65)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(height: 1.6)
                                    // Lower shaded concave return facet
                                    UnevenRoundedRectangle(
                                        topLeadingRadius: 0.5,
                                        bottomLeadingRadius: 3.0,
                                        bottomTrailingRadius: 3.0,
                                        topTrailingRadius: 0.5,
                                        style: .continuous
                                    )
                                    .fill(
                                        LinearGradient(
                                            stops: [
                                                .init(color: deep, location: 0.00),
                                                .init(color: mid.opacity(0.92), location: 0.55),
                                                .init(color: hi.opacity(0.65), location: 1.00)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                }
                                .padding(2.1)
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 4.0, style: .continuous)
                                    .strokeBorder(style.goldBronzeShadow.opacity(0.75), lineWidth: 0.55)
                            )
                    }
                    .offset(y: isPressed ? 2.2 : 0.4)

                    // 6. Side brass pivot axle pins linking rocker to CNC guard flanks + 4 bolted corner flanges
                    HStack {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(LinearGradient(colors: [style.goldCream, style.goldDeep], startPoint: .top, endPoint: .bottom))
                            .frame(width: 4.5, height: 4.2)
                        Spacer(minLength: 0)
                        RoundedRectangle(cornerRadius: 1)
                            .fill(LinearGradient(colors: [style.goldCream, style.goldDeep], startPoint: .top, endPoint: .bottom))
                            .frame(width: 4.5, height: 4.2)
                    }
                    .padding(.horizontal, 5.8)

                    VStack {
                        HStack {
                            ZhiweiCornerScrew(style: style, diameter: 3.2, slotAngle: -30)
                            Spacer(minLength: 0)
                            ZhiweiCornerScrew(style: style, diameter: 3.2, slotAngle: 35)
                        }
                        Spacer(minLength: 0)
                        HStack {
                            ZhiweiCornerScrew(style: style, diameter: 3.2, slotAngle: 25)
                            Spacer(minLength: 0)
                            ZhiweiCornerScrew(style: style, diameter: 3.2, slotAngle: -40)
                        }
                    }
                    .padding(.horizontal, 2.4)
                    .padding(.vertical, 3.8)
                }
                .frame(width: 49, height: 53)
                .scaleEffect(isPressed ? 0.96 : 1.0)
                .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isPressed)
            }
            .buttonStyle(.plain)
            .jadeCursor(.pointer)
            .jadeTooltip(label)
            .accessibilityLabel(label)
            .onHover { hovering in
                JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in isPressed = true }
                    .onEnded { _ in isPressed = false }
            )

            Text(label)
                .font(.system(size: 8.6, weight: .semibold, design: .rounded))
                .tracking(0.65)
                .foregroundStyle(tone == .cinnabar ? style.cinnabarHighlight.opacity(0.92) : style.emeraldHighlight.opacity(0.92))
                .lineLimit(1)
        }
    }
}

// MARK: - Machined Diamond-Knurled Brass Counterweight Slider (`滚花配重滑槽` — Obsidian & Song Celadon)

enum ZhiweiSliderKnobStyle: Equatable, Sendable {
    case knurledBlock
    case turnedDisc
}

struct ZhiweiKnurledCounterweightSlider: View {
    let value: Double
    let isEnabled: Bool
    let style: ZhiweiInstrumentStyle
    var knobStyle: ZhiweiSliderKnobStyle = .knurledBlock
    var showsTopScale: Bool = false
    var showsBottomScale: Bool = true
    var showsNumericEndpoints: Bool = false
    var trackHeight: CGFloat = 10
    var knobWidth: CGFloat = 24
    var knobHeight: CGFloat = 15
    let accessibilityLabel: String
    let onCommit: (Double) -> Void

    @State private var dragValue: Double?

    private var effectiveValue: Double {
        min(1.0, max(0.0, dragValue ?? value))
    }

    var body: some View {
        VStack(spacing: 2.5) {
            if showsNumericEndpoints {
                HStack {
                    Text("0")
                    Spacer()
                    Text("50")
                    Spacer()
                    Text("100")
                }
                .font(.system(size: 7.4, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(style.warmGoldInk.opacity(0.82))
            }

            if showsTopScale {
                graduatedScaleRow(majorUp: false)
                    .frame(height: 5.5)
            }

            GeometryReader { proxy in
                let w = max(44, proxy.size.width)
                let kw = knobStyle == .turnedDisc ? knobHeight : knobWidth
                let usable = max(1, w - kw)
                let thumbCenterX = kw * 0.5 + usable * CGFloat(effectiveValue)
                let midY = proxy.size.height * 0.5

                ZStack(alignment: .leading) {
                    // 1. Milled recessed slider track channel (obsidian cavity OR carved celadon glass trough!)
                    let isHeroObsidianTrack = !style.isCeladon && showsNumericEndpoints
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: style.isCeladon
                                    ? [style.wellTop, style.wellBottom]
                                    : [Color(red: 0.018, green: 0.020, blue: 0.028), Color(red: 0.062, green: 0.066, blue: 0.078)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: w, height: trackHeight)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    isHeroObsidianTrack
                                        ? AnyShapeStyle(
                                            LinearGradient(
                                                colors: [style.goldCream, style.goldMid, style.goldDeep, style.goldLight],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        : AnyShapeStyle(
                                            LinearGradient(
                                                colors: style.isCeladon
                                                    ? [style.wellTop.opacity(0.95), Color.white.opacity(style.isDark ? 0.18 : 0.92)]
                                                    : [Color.black.opacity(0.94), style.goldLight.opacity(isEnabled ? 0.50 : 0.20)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        ),
                                    lineWidth: isHeroObsidianTrack ? 1.55 : (style.isCeladon ? 0.95 : 1.0)
                                )
                        )

                    // 2. Unfilled recessed guide groove (on celadon) + active brushed-gold metallic rod running up to the counterweight!
                    if style.isCeladon {
                        Capsule(style: .continuous)
                            .fill(style.isDark ? Color.black.opacity(0.50) : Color(red: 0.56, green: 0.68, blue: 0.64).opacity(0.55))
                            .frame(width: max(8, w - 10), height: 2.2)
                            .padding(.leading, 5)
                    }
                    let activeRailW = isEnabled ? max(6, thumbCenterX - (style.isCeladon ? 4 : 2)) : w * 0.14
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [style.goldDeep, style.goldCream, style.goldLight, style.goldDeep],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: activeRailW, height: style.isCeladon ? 3.0 : 2.5)
                        .padding(.leading, style.isCeladon ? 4.5 : 3)
                        .shadow(color: style.isCeladon ? style.dropShadow.opacity(0.28) : Color.black.opacity(0.65), radius: 1.0, y: 0.7)
                        .opacity(isEnabled ? 0.98 : 0.30)

                    // 3. Tactile machined counterweight thumb (diamond-knurled block OR turned brass disc)
                    Group {
                        if knobStyle == .turnedDisc {
                            turnedDiscKnob(diameter: knobHeight)
                        } else {
                            knurledBlockKnob(width: knobWidth, height: knobHeight)
                        }
                    }
                    .opacity(isEnabled ? 1.0 : 0.48)
                    .position(x: thumbCenterX, y: midY)
                }
                .contentShape(Rectangle().inset(by: -5))
                .jadeCursor(isEnabled ? .grab : .automatic)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard isEnabled else { return }
                            let fraction = min(1.0, max(0.0, Double((gesture.location.x - kw * 0.5) / usable)))
                            dragValue = fraction
                            onCommit(fraction)
                        }
                        .onEnded { gesture in
                            guard isEnabled else { return }
                            let fraction = min(1.0, max(0.0, Double((gesture.location.x - kw * 0.5) / usable)))
                            dragValue = nil
                            onCommit(fraction)
                        }
                )
            }
            .frame(height: max(trackHeight, knobHeight) + 2)

            if showsBottomScale {
                graduatedScaleRow(majorUp: true)
                    .frame(height: 5.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isEnabled ? "\(Int((effectiveValue * 100).rounded()))%" : "—")
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            let delta: Double = direction == .increment ? 0.05 : -0.05
            onCommit(min(1.0, max(0.0, effectiveValue + delta)))
        }
    }

    private func graduatedScaleRow(majorUp: Bool) -> some View {
        Canvas { ctx, sz in
            let ticks = 30
            for i in 0...ticks {
                let x = 4 + (CGFloat(i) / CGFloat(ticks)) * max(1, sz.width - 8)
                let isMajor = i % 5 == 0
                let len: CGFloat = isMajor ? sz.height : sz.height * 0.52
                let y0: CGFloat = majorUp ? 0 : (sz.height - len)
                var p = Path()
                p.move(to: CGPoint(x: x, y: y0))
                p.addLine(to: CGPoint(x: x, y: y0 + len))
                ctx.stroke(
                    p,
                    with: .color(
                        style.isCeladon
                            ? style.secondaryInk.opacity(isMajor ? 0.45 : 0.24)
                            : style.goldMid.opacity(isMajor ? 0.65 : 0.30)
                    ),
                    lineWidth: isMajor ? 0.8 : 0.5
                )
            }
        }
        .allowsHitTesting(false)
    }

    private func knurledBlockKnob(width: CGFloat, height: CGFloat) -> some View {
        let radius = style.isCeladon ? min(6.5, height * 0.40) : min(4.2, height * 0.28)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let endCapW: CGFloat = style.isCeladon ? 3.0 : 0.0
        return ZStack {
            shape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.goldMid, location: 0.00),
                            .init(color: style.goldCream, location: 0.22),
                            .init(color: style.goldLight, location: 0.45),
                            .init(color: style.goldMid, location: 0.72),
                            .init(color: style.goldDeep, location: 0.94),
                            .init(color: style.goldBronzeShadow, location: 1.00)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: width, height: height)
                .overlay {
                    // Machined diamond pyramid cross-hatch knurling inset between smooth turned brass end-caps
                    Canvas { ctx, sz in
                        let innerRect = CGRect(x: endCapW, y: 0.8, width: max(4, sz.width - endCapW * 2), height: max(2, sz.height - 1.6))
                        ctx.clip(to: Path(innerRect))
                        var dark = Path()
                        var light = Path()
                        var x: CGFloat = -sz.height
                        while x < sz.width + sz.height {
                            dark.move(to: CGPoint(x: x, y: 0))
                            dark.addLine(to: CGPoint(x: x + sz.height, y: sz.height))
                            dark.move(to: CGPoint(x: x + sz.height, y: 0))
                            dark.addLine(to: CGPoint(x: x, y: sz.height))

                            light.move(to: CGPoint(x: x + 0.85, y: 0))
                            light.addLine(to: CGPoint(x: x + sz.height + 0.85, y: sz.height))
                            x += 2.4
                        }
                        ctx.stroke(dark, with: .color(style.goldBronzeShadow.opacity(0.72)), lineWidth: 0.68)
                        ctx.stroke(light, with: .color(style.goldCream.opacity(0.46)), lineWidth: 0.46)
                    }
                    .clipShape(shape)
                }
                .overlay {
                    // Cylindrical overhead cream-gold specular curve along upper third
                    shape
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(0.0), location: 0.00),
                                    .init(color: Color.white.opacity(0.32), location: 0.22),
                                    .init(color: Color.white.opacity(0.0), location: 0.48),
                                    .init(color: Color.black.opacity(0.24), location: 1.00)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                .overlay {
                    // Machined split center datum collar on Obsidian counters (`2×1` & `2×2` Prototype Image 3)
                    if !style.isCeladon {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [style.goldBronzeShadow, style.goldCream, style.goldLight, style.goldBronzeShadow],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 3.4, height: height - 1.0)
                    }
                }
                .overlay(
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [style.goldCream.opacity(0.92), style.goldBronzeShadow.opacity(0.88)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.80
                        )
                )
        }
        .shadow(color: style.dropShadow.opacity(style.isCeladon ? 0.58 : 0.88), radius: 3.0, x: 0, y: 2.0)
    }

    private func turnedDiscKnob(diameter: CGFloat) -> some View {
        ZStack {
            // Lathe-turned 8-sector conic brushed champagne-gold disc with micro-grooves
            Circle()
                .fill(
                    AngularGradient(
                        stops: [
                            .init(color: style.goldCream, location: 0.00),
                            .init(color: style.goldDeep, location: 0.14),
                            .init(color: style.goldCream, location: 0.28),
                            .init(color: style.goldBronzeShadow, location: 0.46),
                            .init(color: style.goldCream, location: 0.64),
                            .init(color: style.goldDeep, location: 0.80),
                            .init(color: style.goldCream, location: 1.00)
                        ],
                        center: .center,
                        angle: .degrees(-35)
                    )
                )
                .frame(width: diameter, height: diameter)
            Circle()
                .strokeBorder(style.goldCream.opacity(0.88), lineWidth: 0.85)
                .frame(width: diameter, height: diameter)
            Circle()
                .strokeBorder(style.goldBronzeShadow.opacity(0.45), lineWidth: 0.55)
                .frame(width: diameter * 0.72, height: diameter * 0.72)
            Circle()
                .strokeBorder(style.goldCream.opacity(0.42), lineWidth: 0.45)
                .frame(width: diameter * 0.44, height: diameter * 0.44)
        }
        .shadow(color: Color.black.opacity(0.88), radius: 3.2, x: 0, y: 2.0)
    }
}

// MARK: - Molten Champagne-Gold Capillary Battery Tube (`1×2 竖向金液电量微管` & `独立舱底缘金线电量槽`)

struct ZhiweiMoltenGoldBatteryTube: View {
    let percentage: Int?
    let isCharging: Bool
    let isLowBattery: Bool
    let isVertical: Bool
    let style: ZhiweiInstrumentStyle

    var body: some View {
        let fraction = max(0.08, min(1.0, Double(percentage ?? 84) / 100.0))
        let fillColors: [Color] = if isLowBattery {
            [style.cinnabarHighlight, style.cinnabarMid, style.cinnabarDeep]
        } else if isCharging {
            [style.goldCream, style.emeraldHighlight, style.goldMid]
        } else {
            [style.goldCream, style.goldLight, style.goldMid, style.goldDeep]
        }

        if isVertical {
            HStack(spacing: 3.5) {
                GeometryReader { proxy in
                    let w = proxy.size.width
                    let h = proxy.size.height
                    let innerH = max(8, h - 6)
                    let liquidH = max(6, innerH * CGFloat(fraction))

                    ZStack(alignment: .bottom) {
                        Capsule(style: .continuous)
                            .fill(Color(red: 0.028, green: 0.030, blue: 0.038))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [style.goldCream, style.goldMid, style.goldDeep],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.25
                                    )
                            )

                        // Warm internal amber glow radiating upward onto empty capillary wall above liquid meniscus
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [style.amberMid.opacity(0.0), style.amberMid.opacity(0.18), style.amberMid.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: max(4, w - 5), height: min(innerH, liquidH + 16))
                            .padding(.bottom, 2.5)

                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: fillColors,
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: max(4, w - 5), height: liquidH)
                            .overlay(alignment: .top) {
                                // Luminous convex molten-gold liquid meniscus dome catchlight
                                Capsule(style: .continuous)
                                    .fill(Color.white.opacity(0.76))
                                    .frame(width: max(3, w - 7.5), height: 2.2)
                                    .padding(.top, 1.0)
                            }
                            .padding(.bottom, 2.5)
                            .shadow(color: style.amberMid.opacity(0.50), radius: 3.5, x: 0, y: 0)

                        // Vertical wet glass specular reflection along left capillary edge
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.42), Color.white.opacity(0.08), Color.white.opacity(0.0)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(2, w * 0.28), height: max(8, h - 8))
                            .offset(x: -w * 0.22)
                            .padding(.bottom, 4)
                    }
                }

                // Right-side etched micro gauge graduations (exact `1×2` Prototype Image 3 detail!)
                Canvas { ctx, sz in
                    let count = 12
                    for i in 0...count {
                        let y = 3 + (CGFloat(i) / CGFloat(count)) * max(1, sz.height - 6)
                        let isMajor = i % 3 == 0
                        var p = Path()
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: isMajor ? sz.width : sz.width * 0.58, y: y))
                        ctx.stroke(p, with: .color(style.goldMid.opacity(isMajor ? 0.65 : 0.34)), lineWidth: 0.65)
                    }
                }
                .frame(width: 6)
            }
        } else {
            // Horizontal compartment gold-line battery trough (`State 01` bottom right)
            GeometryReader { proxy in
                let w = proxy.size.width
                let h = proxy.size.height
                let liquidW = max(8, (w - 4) * CGFloat(fraction))
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color(red: 0.026, green: 0.028, blue: 0.036))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(style.goldMid.opacity(0.65), lineWidth: 0.85)
                        )
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: fillColors,
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: liquidW, height: max(2.5, h - 3.2))
                        .padding(.leading, 1.8)
                }
            }
        }
    }
}

// MARK: - 2×2 Bottom AI Agent Pulse Trough + Micro Confirmation Lever + Static Gold Heartbeat Waveform

struct ZhiweiAgentPulseWaveform: View {
    let isAlert: Bool
    let style: ZhiweiInstrumentStyle

    var body: some View {
        Canvas { ctx, sz in
            let midY = sz.height * 0.5
            // Fine subtle grid baseline
            var base = Path()
            base.move(to: CGPoint(x: 0, y: midY))
            base.addLine(to: CGPoint(x: sz.width, y: midY))
            ctx.stroke(base, with: .color(style.goldMid.opacity(0.22)), lineWidth: 0.5)

            // Precision silky 84-sample multi-harmonic damped oscilloscope gold filament (`0 fps` idle!)
            let amp: CGFloat = isAlert ? sz.height * 0.45 : sz.height * 0.24
            let steps = 84
            var primary = Path()
            var harmonic = Path()
            for i in 0...steps {
                let u = Double(i) / Double(steps) // 0...1
                let centered = (u - 0.5) * 2.0     // -1...1
                let envelope = exp(-centered * centered * 7.2)
                let carrier = sin(centered * .pi * 9.5) * 0.72 + sin(centered * .pi * 17.0 + 0.6) * 0.28
                let echo = sin(centered * .pi * 6.5 - 0.9) * exp(-centered * centered * 4.6) * 0.45
                let x = CGFloat(u) * sz.width
                let y1 = midY - CGFloat(envelope * carrier) * amp
                let y2 = midY - CGFloat(echo) * amp
                if i == 0 {
                    primary.move(to: CGPoint(x: x, y: y1))
                    harmonic.move(to: CGPoint(x: x, y: y2))
                } else {
                    primary.addLine(to: CGPoint(x: x, y: y1))
                    harmonic.addLine(to: CGPoint(x: x, y: y2))
                }
            }
            ctx.stroke(
                harmonic,
                with: .linearGradient(
                    Gradient(colors: [
                        style.goldMid.opacity(0.05),
                        style.goldMid.opacity(0.32),
                        style.goldMid.opacity(0.05)
                    ]),
                    startPoint: CGPoint(x: 0, y: midY),
                    endPoint: CGPoint(x: sz.width, y: midY)
                ),
                style: StrokeStyle(lineWidth: 0.55, lineCap: .round, lineJoin: .round)
            )
            // Subtle warm amber phosphor glow underlay beneath the razor-sharp gold oscilloscope filament
            ctx.stroke(
                primary,
                with: .linearGradient(
                    Gradient(colors: [
                        style.amberMid.opacity(0.0),
                        (isAlert ? style.amberMid : style.goldMid).opacity(0.28),
                        style.amberMid.opacity(0.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: midY),
                    endPoint: CGPoint(x: sz.width, y: midY)
                ),
                style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
            )
            ctx.stroke(
                primary,
                with: .linearGradient(
                    Gradient(colors: [
                        style.goldMid.opacity(0.18),
                        isAlert ? style.amberHighlight : style.goldCream,
                        style.goldMid.opacity(0.18)
                    ]),
                    startPoint: CGPoint(x: 0, y: midY),
                    endPoint: CGPoint(x: sz.width, y: midY)
                ),
                style: StrokeStyle(lineWidth: 0.85, lineCap: .round, lineJoin: .round)
            )
        }
        .allowsHitTesting(false)
    }
}

struct ZhiweiMiniConfirmPaddle: View {
    let isAlert: Bool
    let style: ZhiweiInstrumentStyle
    let tooltip: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            action()
        } label: {
            ZStack {
                // Machined brass swivel turret ring
                Circle()
                    .fill(style.conicGoldGradient)
                    .frame(width: 15, height: 15)
                    .overlay(Circle().strokeBorder(style.goldBronzeShadow, lineWidth: 0.7))
                    .shadow(color: Color.black.opacity(0.84), radius: 2, x: 0, y: 1.5)

                Circle()
                    .fill(Color(red: 0.04, green: 0.04, blue: 0.05))
                    .frame(width: 7.5, height: 7.5)

                // Sculpted angled brushed-brass mini flip toggle lever
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [style.goldCream, style.goldLight, style.goldDeep],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 4.5, height: 15.5)
                    .overlay(Capsule().strokeBorder(style.goldBronzeShadow.opacity(0.75), lineWidth: 0.5))
                    .rotationEffect(.degrees(isAlert ? 36 : -28))
                    .offset(x: isAlert ? 3.5 : -2.5, y: -3.5)
                    .shadow(color: Color.black.opacity(0.75), radius: 1.5, x: 0, y: 1.2)
            }
            .frame(width: 22, height: 22)
            .scaleEffect(isHovered ? 1.06 : 1.0)
            .contentShape(Rectangle().inset(by: -4))
        }
        .buttonStyle(.plain)
        .jadeCursor(.pointer)
        .jadeTooltip(tooltip)
        .accessibilityLabel(tooltip)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
    }
}

// MARK: - Mist Privacy Instrument Shutter (`知微迷雾闭闸`)

struct ZhiweiMistShutterView: View {
    let style: ZhiweiInstrumentStyle
    let cornerRadius: CGFloat
    let mistLabel: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if style.isCeladon {
                ZhiweiCeladonGlassSurface(style: style, cornerRadius: cornerRadius, brushedGoldOutline: true)
            } else {
                ZhiweiObsidianChassis(style: style, cornerRadius: cornerRadius, showsCornerScrews: true)
            }

            // Physical Deformation: Dual Interlocking CNC Armored Blast-Shutters + Vernier Gold Seam
            Canvas { ctx, sz in
                let midY = sz.height * 0.5
                let inset: CGFloat = 10
                let slatW = max(16, sz.width - inset * 2)
                let slatCount = 3
                let halfH = max(14, (sz.height - inset * 2 - 6) * 0.5)
                let slatH = (halfH - CGFloat(slatCount - 1) * 3.0) / CGFloat(slatCount)

                // Upper & lower armored blast-door slats converging to the center lock seam
                let topRects = (0..<slatCount).map { i in
                    CGRect(x: inset, y: inset + CGFloat(i) * (slatH + 3.0), width: slatW, height: slatH)
                }
                let botRects = (0..<slatCount).map { i in
                    CGRect(x: inset, y: midY + 3.0 + CGFloat(i) * (slatH + 3.0), width: slatW, height: slatH)
                }
                for rect in topRects + botRects {
                    let p = Path(roundedRect: rect, cornerRadius: 3.5)
                    ctx.fill(
                        p,
                        with: .linearGradient(
                            Gradient(colors: style.isCeladon
                                ? (style.isDark
                                    ? [Color(red: 0.20, green: 0.30, blue: 0.28), Color(red: 0.13, green: 0.21, blue: 0.20)]
                                    : [Color(red: 0.94, green: 0.975, blue: 0.965), Color(red: 0.80, green: 0.895, blue: 0.865)])
                                : [Color(red: 0.13, green: 0.14, blue: 0.155), Color(red: 0.065, green: 0.070, blue: 0.080)]),
                            startPoint: CGPoint(x: rect.minX, y: rect.minY),
                            endPoint: CGPoint(x: rect.minX, y: rect.maxY)
                        )
                    )
                    ctx.stroke(
                        p,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color.white.opacity(style.isCeladon ? (style.isDark ? 0.16 : 0.85) : 0.14),
                                style.isCeladon ? style.wellTop.opacity(0.65) : Color.black.opacity(0.88)
                            ]),
                            startPoint: CGPoint(x: rect.minX, y: rect.minY),
                            endPoint: CGPoint(x: rect.minX, y: rect.maxY)
                        ),
                        lineWidth: 0.85
                    )
                }

                // Horizontal gold vernier interlock seam line + alignment micro-ticks
                var seam = Path()
                seam.move(to: CGPoint(x: inset + 4, y: midY))
                seam.addLine(to: CGPoint(x: sz.width - inset - 4, y: midY))
                ctx.stroke(seam, with: .color(style.goldMid.opacity(0.65)), lineWidth: 1.0)

                let ticks = 18
                for t in 0...ticks {
                    let x = inset + 8 + (CGFloat(t) / CGFloat(ticks)) * max(1, slatW - 16)
                    let isMaj = t % 3 == 0
                    var tk = Path()
                    tk.move(to: CGPoint(x: x, y: midY - (isMaj ? 3.5 : 2.0)))
                    tk.addLine(to: CGPoint(x: x, y: midY + (isMaj ? 3.5 : 2.0)))
                    ctx.stroke(tk, with: .color(style.goldMid.opacity(isMaj ? 0.72 : 0.35)), lineWidth: 0.6)
                }
            }
            .allowsHitTesting(false)

            // Central Brushed Champagne-Gold Vault Lock Medallion sealing the blast doors
            ZStack {
                Circle()
                    .fill(style.dropShadow.opacity(0.55))
                    .frame(width: 48, height: 48)
                    .offset(y: 2.0)
                    .blur(radius: 2.5)

                Circle()
                    .fill(style.conicGoldGradient)
                    .frame(width: 44, height: 44)
                    .overlay(Circle().strokeBorder(style.goldCream.opacity(0.88), lineWidth: 0.95))
                    .overlay(Circle().strokeBorder(style.goldBronzeShadow.opacity(0.40), lineWidth: 0.55).padding(2.4))

                Circle()
                    .fill(
                        RadialGradient(
                            colors: style.isCeladon
                                ? (style.isDark
                                    ? [Color(red: 0.16, green: 0.26, blue: 0.24), Color(red: 0.09, green: 0.15, blue: 0.14)]
                                    : [Color(red: 0.95, green: 0.985, blue: 0.975), Color(red: 0.78, green: 0.89, blue: 0.85)])
                                : [Color(red: 0.14, green: 0.15, blue: 0.17), Color(red: 0.05, green: 0.055, blue: 0.065)],
                            center: UnitPoint(x: 0.35, y: 0.30),
                            startRadius: 1,
                            endRadius: 20
                        )
                    )
                    .frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(style.goldBronzeShadow.opacity(0.55), lineWidth: 0.75))

                JadeIcon(
                    name: .mistVeil,
                    size: 16,
                    style: .engraved,
                    monochromeColor: style.isCeladon ? (style.isDark ? style.goldCream : style.primaryInk) : style.goldCream
                )
            }
            .jadeTooltip(mistLabel)
            .accessibilityLabel(mistLabel)
        }
        .clipShape(shape)
    }
}
