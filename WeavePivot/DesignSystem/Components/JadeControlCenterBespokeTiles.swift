import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Bespoke Horological System Control Center Micro-Instruments (`迷雾盾` · `深浅` · `织岛` · `织纬` · `织台` · `工作场景`)

public enum JadeSystemMicroInstrumentKind: Equatable, Sendable {
    /// Mist Privacy Shield (`迷雾护盾`) — 6-blade mechanical porcelain-gold shutter seal locking closed when active.
    case mistShield
    /// Appearance Theme Toggle (`深浅外观`) — 18K brushed-gold Solar Disc (Light) ↔ Celestial Crescent Moon Vault (Dark).
    case themeToggle
    /// Weave Island (`织岛`) — 36-tick celadon horizon bezel framing a miniature obsidian notch pill & emerald 6 o'clock bearing.
    case island
    /// Golden Weft (`织纬`) — horizontal silk-gold weft warp threads inside a recessed celadon bowl with central shuttle seal.
    case weft
    /// Weave Desk (`织台`) — three fanned gold-edged miniature jade folio cards nestled inside a 36-tick bezel.
    case openDesk
    /// Workspace Profile (`工作场景`) — cardinal engraved celadon compass bezel with brushed-gold pointer & active profile crest.
    case workspaceProfile
}

/// Bespoke Song Celadon horological system tiles matching the unified `HOROLOGY_INSTRUMENT_STANDARD`:
/// - **`.small1x1` (`64 × 64 pt`)**: Pure circular Song Celadon orb with **ZERO text labels** (full name & status live
///   in `.jadeTooltip` and VoiceOver `.accessibilityLabel` / `.accessibilityValue`).
/// - **`.pill2x1` (`158 × 64 pt`)**: Thick-rimmed Song Celadon capsule pairing the circular micro-instrument dial on the left,
///   crisp title/subtitle in the middle, and a physical brass toggle latch (for toggles) or brass action coin / chevron on the right.
public struct JadeSystemControlInstrumentTile: View {
    public let kind: JadeSystemMicroInstrumentKind
    public let title: String
    public let subtitle: String?
    public let iconOverride: String?
    public let size: ControlCenterTileSize
    public let isActive: Bool
    public let isEnabled: Bool
    public let action: @MainActor () -> Void
    public let onDrillDown: (@MainActor () -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false
    @State private var isPressed = false

    public init(
        kind: JadeSystemMicroInstrumentKind,
        title: String,
        subtitle: String? = nil,
        iconOverride: String? = nil,
        size: ControlCenterTileSize,
        isActive: Bool,
        isEnabled: Bool = true,
        action: @escaping @MainActor () -> Void,
        onDrillDown: (@MainActor () -> Void)? = nil
    ) {
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.iconOverride = iconOverride
        self.size = size
        self.isActive = isActive
        self.isEnabled = isEnabled
        self.action = action
        self.onDrillDown = onDrillDown
    }

    private var isToggleLatchKind: Bool {
        kind == .mistShield || kind == .themeToggle
    }

    public var body: some View {
        let palette = JadeInstrumentPalette.celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        let tooltipText = (subtitle?.isEmpty == false) ? "\(title) · \(subtitle!)" : title

        Button {
            guard isEnabled else { return }
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            if let onDrillDown {
                onDrillDown()
            } else {
                action()
            }
        } label: {
            Group {
                if size == .small1x1 {
                    compact1x1Orb(palette: palette)
                } else {
                    pill2x1Instrument(palette: palette)
                }
            }
            .scaleEffect(isPressed ? 0.96 : 1.0)
            .animation(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion), value: isPressed)
            .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isActive)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1.0 : 0.54)
        .jadeCursor(.pointer)
        .onHover { isHovered = $0 }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .jadeTooltip(tooltipText)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle ?? "")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - 1×1 Pure Circular Instrument Orb (ZERO Text)

    private func compact1x1Orb(palette: JadeInstrumentPalette) -> some View {
        ZStack {
            JadeInstrumentCeladonShell(
                shape: Circle(),
                palette: palette,
                isHighlighted: isHovered || isActive,
                brushedGoldOutline: isActive || isHovered,
                rimThickness: 3.8
            )

            dialCore(palette: palette, diameter: 48)
        }
        .frame(width: 64, height: 64)
        .contentShape(Circle())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 2×1 Song Celadon Capsule Instrument

    private func pill2x1Instrument(palette: JadeInstrumentPalette) -> some View {
        HStack(spacing: 6.5) {
            dialCore(palette: palette, diameter: 34)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(title)
                    .font(.system(size: 11.2, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 9.4, weight: .medium, design: .rounded))
                        .foregroundStyle(isActive ? palette.warmGoldInk : palette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isToggleLatchKind {
                JadeInstrumentBrassLatch(
                    isOn: isActive,
                    palette: palette,
                    width: 24,
                    height: 13.5,
                    reduceMotion: reduceMotion
                )
            } else {
                HStack(spacing: 4) {
                    ZStack {
                        Circle()
                            .fill(palette.brushedGoldVertical)
                            .frame(width: 17, height: 17)
                            .overlay(Circle().strokeBorder(palette.goldCream.opacity(0.84), lineWidth: 0.58))
                            .shadow(color: palette.dropShadow.opacity(0.42), radius: 1.4, y: 0.7)
                        JadeIcon(
                            name: trailingCoinIcon,
                            size: 8.8,
                            style: .engraved,
                            monochromeColor: palette.goldBronzeShadow
                        )
                    }
                    if onDrillDown != nil {
                        JadeIcon(
                            name: .chevronRight,
                            size: 8.5,
                            style: .engraved,
                            monochromeColor: palette.secondaryInk.opacity(0.85)
                        )
                    }
                }
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            JadeInstrumentCeladonShell(
                shape: Capsule(style: .continuous),
                palette: palette,
                isHighlighted: isHovered || isActive,
                brushedGoldOutline: isActive || isHovered,
                rimThickness: 4.0
            )
        }
        .contentShape(Capsule(style: .continuous))
    }

    private var trailingCoinIcon: JadeIconName {
        switch kind {
        case .island: .weaveIsland
        case .weft: .goldenWeft
        case .openDesk: .desk
        case .workspaceProfile:
            JadeIconName.resolve(iconOverride ?? "workspaceProfiles", fallback: .workspaceProfiles)
        case .mistShield: .mistVeil
        case .themeToggle: .sunHorizon
        }
    }

    // MARK: - Instrument Dials (`Mist` · `Sun-Moon` · `Island` · `Weft` · `Desk` · `Profile`)

    @ViewBuilder
    private func dialCore(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        switch kind {
        case .mistShield:
            mistShutterSealDial(palette: palette, diameter: diameter)
        case .themeToggle:
            sunMoonAstrolabeDial(palette: palette, diameter: diameter)
        case .island:
            islandNotchHorizonDial(palette: palette, diameter: diameter)
        case .weft:
            goldenWeftShuttleDial(palette: palette, diameter: diameter)
        case .openDesk:
            fannedDeskFolioDial(palette: palette, diameter: diameter)
        case .workspaceProfile:
            profileCompassCrownDial(palette: palette, diameter: diameter)
        }
    }

    /// 6-blade mechanical privacy iris seal: open jade aperture when idle ↔ locked overlapping gold-celadon shutter + imperial amber stud when shielded.
    private func mistShutterSealDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let outerR = min(sz.width, sz.height) * 0.48
                let innerR = outerR - max(2.6, outerR * 0.14)
                let outerRect = CGRect(x: c.x - outerR, y: c.y - outerR, width: outerR * 2, height: outerR * 2)
                let innerRect = CGRect(x: c.x - innerR, y: c.y - innerR, width: innerR * 2, height: innerR * 2)

                // Stepped brushed champagne-gold bezel collar
                ctx.fill(
                    Path(ellipseIn: outerRect),
                    with: .conicGradient(
                        Gradient(colors: isActive
                            ? [palette.goldCream, palette.amberMid, palette.goldDeep, palette.goldCream, palette.goldMid, palette.goldCream]
                            : [palette.goldCream, palette.goldDeep, palette.goldLight, palette.goldBronzeShadow, palette.goldCream]),
                        center: c,
                        angle: .degrees(-40)
                    )
                )

                ctx.drawLayer { layer in
                    layer.clip(to: Path(ellipseIn: innerRect))

                    // Recessed chamber backdrop
                    layer.fill(
                        Path(ellipseIn: innerRect),
                        with: .radialGradient(
                            Gradient(colors: isActive
                                ? [palette.amberDeep.opacity(0.65), palette.wellTop]
                                : (palette.isDark
                                    ? [Color(red: 0.14, green: 0.27, blue: 0.24), Color(red: 0.05, green: 0.11, blue: 0.10)]
                                    : [Color(red: 0.94, green: 0.985, blue: 0.975), Color(red: 0.68, green: 0.84, blue: 0.79)])),
                            center: c,
                            startRadius: 1,
                            endRadius: innerR
                        )
                    )

                    // 6 mathematically cyclic overlapping privacy shutter blades
                    let bladeCount = 6
                    let step = (.pi * 2.0) / Double(bladeCount)
                    let outerBladeR = innerR * 1.06
                    let apertureR = isActive ? innerR * 0.34 : innerR * 0.72
                    let twist: Double = isActive ? 0.96 : 0.34

                    func ctrlPt(for a: Double) -> CGPoint {
                        let ta = a + twist
                        let midR = apertureR + (outerBladeR - apertureR) * 0.36
                        let ca = a + twist * 0.48
                        return CGPoint(
                            x: c.x + cos(ca) * midR * 0.64 + cos(ta - .pi * 0.12) * apertureR * 0.38,
                            y: c.y + sin(ca) * midR * 0.64 + sin(ta - .pi * 0.12) * apertureR * 0.38
                        )
                    }

                    for i in 0..<bladeCount {
                        let a0 = Double(i) * step - .pi / 2.0
                        let a1 = a0 + step
                        let t0 = a0 + twist
                        let t1 = a1 + twist
                        let out0 = CGPoint(x: c.x + cos(a0) * outerBladeR, y: c.y + sin(a0) * outerBladeR)
                        let out1 = CGPoint(x: c.x + cos(a1) * outerBladeR, y: c.y + sin(a1) * outerBladeR)
                        let in0 = CGPoint(x: c.x + cos(t0) * apertureR, y: c.y + sin(t0) * apertureR)
                        let in1 = CGPoint(x: c.x + cos(t1) * apertureR, y: c.y + sin(t1) * apertureR)
                        let c0 = ctrlPt(for: a0)
                        let c1 = ctrlPt(for: a1)

                        var tile = Path()
                        tile.move(to: in0)
                        tile.addQuadCurve(to: out0, control: c0)
                        tile.addArc(center: c, radius: outerBladeR, startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                        tile.addQuadCurve(to: in1, control: c1)
                        tile.addArc(center: c, radius: apertureR, startAngle: .radians(t1), endAngle: .radians(t0), clockwise: true)
                        tile.closeSubpath()

                        let colors: [Color] = if isActive {
                            palette.isDark
                                ? [Color(red: 0.24, green: 0.36, blue: 0.33), Color(red: 0.09, green: 0.16, blue: 0.15)]
                                : [Color(red: 0.94, green: 0.97, blue: 0.94), Color(red: 0.56, green: 0.72, blue: 0.66)]
                        } else {
                            palette.isDark
                                ? [Color(red: 0.22, green: 0.38, blue: 0.34), Color(red: 0.08, green: 0.17, blue: 0.16)]
                                : [Color(red: 0.92, green: 0.98, blue: 0.96), Color(red: 0.58, green: 0.76, blue: 0.71)]
                        }
                        layer.fill(tile, with: .linearGradient(Gradient(colors: colors), startPoint: c0, endPoint: out1))

                        var lip = Path()
                        lip.move(to: in0)
                        lip.addQuadCurve(to: out0, control: c0)
                        layer.stroke(
                            lip,
                            with: .color(isActive ? palette.goldCream.opacity(0.86) : Color.white.opacity(palette.isDark ? 0.36 : 0.92)),
                            lineWidth: isActive ? 0.92 : 0.78
                        )
                    }

                    // Recessed perimeter AO ring
                    layer.stroke(
                        Path(ellipseIn: innerRect.insetBy(dx: 0.4, dy: 0.4)),
                        with: .color(Color.black.opacity(palette.isDark ? 0.55 : 0.24)),
                        lineWidth: 2.0
                    )
                }

                // Center locking seal ring when shielded
                if isActive {
                    let sealR = innerR * 0.38
                    let sealRect = CGRect(x: c.x - sealR, y: c.y - sealR, width: sealR * 2, height: sealR * 2)
                    ctx.fill(
                        Path(ellipseIn: sealRect),
                        with: .radialGradient(
                            Gradient(colors: [palette.goldCream, palette.goldLight, palette.goldDeep]),
                            center: CGPoint(x: c.x - 1.5, y: c.y - 1.5),
                            startRadius: 0.5,
                            endRadius: sealR * 1.15
                        )
                    )
                    ctx.stroke(Path(ellipseIn: sealRect), with: .color(palette.goldBronzeShadow.opacity(0.85)), lineWidth: 0.85)
                }
            }

            if isActive {
                JadeInstrumentJewel(tone: .amber, palette: palette, diameter: max(5.5, diameter * 0.14), lit: true, colletRing: false)
            } else {
                JadeIcon(
                    name: .mistVeil,
                    size: max(13, diameter * 0.36),
                    style: .engraved,
                    monochromeColor: palette.isDark ? palette.goldCream.opacity(0.88) : palette.primaryInk.opacity(0.76)
                )
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// Celestial Day/Night flip-seal: sculpted 18K brushed-gold Solar Disc (Light) ↔ Obsidian Lunar Crescent Vault with micro-stars (Dark).
    private func sunMoonAstrolabeDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        let isNightMode = isActive || colorScheme == .dark
        return Canvas { ctx, sz in
            let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
            let outerR = min(sz.width, sz.height) * 0.48
            let dialR = outerR * 0.80

            // 24 precision astronomical perimeter ticks
            for i in 0..<24 {
                let a = (Double(i) / 24.0) * .pi * 2.0 - .pi / 2.0
                let isCardinal = i % 6 == 0
                let r0 = dialR + 1.0
                let r1 = r0 + (isCardinal ? 3.8 : 2.1)
                var tk = Path()
                tk.move(to: CGPoint(x: c.x + cos(a) * r0, y: c.y + sin(a) * r0))
                tk.addLine(to: CGPoint(x: c.x + cos(a) * r1, y: c.y + sin(a) * r1))
                ctx.stroke(
                    tk,
                    with: .color(isCardinal ? palette.goldMid.opacity(0.92) : palette.goldMid.opacity(0.45)),
                    lineWidth: isCardinal ? 0.95 : 0.55
                )
            }

            let dialRect = CGRect(x: c.x - dialR, y: c.y - dialR, width: dialR * 2, height: dialR * 2)

            if isNightMode {
                // Velvet obsidian celestial night vault framed by brushed champagne-gold ring
                ctx.fill(
                    Path(ellipseIn: dialRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(red: 0.125, green: 0.140, blue: 0.175),
                            Color(red: 0.048, green: 0.056, blue: 0.078),
                            Color(red: 0.022, green: 0.026, blue: 0.036)
                        ]),
                        center: CGPoint(x: c.x - dialR * 0.2, y: c.y - dialR * 0.2),
                        startRadius: 1,
                        endRadius: dialR * 1.08
                    )
                )
                ctx.stroke(
                    Path(ellipseIn: dialRect),
                    with: .conicGradient(
                        Gradient(colors: [palette.goldCream, palette.goldDeep, palette.goldLight, palette.goldBronzeShadow, palette.goldCream]),
                        center: c,
                        angle: .degrees(-42)
                    ),
                    lineWidth: 1.55
                )

                // Embossed brushed champagne-gold crescent moon carved seamlessly over the radial night vault
                ctx.drawLayer { layer in
                    layer.clip(to: Path(ellipseIn: dialRect.insetBy(dx: 1.4, dy: 1.4)))
                    let moonR = dialR * 0.54
                    let moonCenter = CGPoint(x: c.x - dialR * 0.04, y: c.y + dialR * 0.02)
                    layer.drawLayer { moonLayer in
                        var crescent = Path()
                        crescent.addEllipse(in: CGRect(x: moonCenter.x - moonR, y: moonCenter.y - moonR, width: moonR * 2, height: moonR * 2))
                        moonLayer.fill(
                            crescent,
                            with: .linearGradient(
                                Gradient(colors: [palette.goldCream, palette.goldLight, palette.goldMid]),
                                startPoint: CGPoint(x: moonCenter.x - moonR, y: moonCenter.y - moonR),
                                endPoint: CGPoint(x: moonCenter.x + moonR, y: moonCenter.y + moonR)
                            )
                        )
                        // Punch out shadow disc cleanly via `.destinationOut` so the velvet cosmic gradient shows through seamlessly!
                        moonLayer.blendMode = .destinationOut
                        let cutR = moonR * 0.86
                        let cutCenter = CGPoint(x: moonCenter.x + moonR * 0.44, y: moonCenter.y - moonR * 0.24)
                        moonLayer.fill(
                            Path(ellipseIn: CGRect(x: cutCenter.x - cutR, y: cutCenter.y - cutR, width: cutR * 2, height: cutR * 2)),
                            with: .color(.black)
                        )
                    }
                    // Gleaming golden star nodes inside the lunar dark crescent
                    let stars: [(CGFloat, CGFloat, CGFloat)] = [
                        (0.32, -0.26, 1.35), (0.46, 0.04, 1.05), (0.18, -0.44, 0.95)
                    ]
                    for (sx, sy, sr) in stars {
                        let p = CGPoint(x: c.x + dialR * sx, y: c.y + dialR * sy)
                        layer.fill(Path(ellipseIn: CGRect(x: p.x - sr, y: p.y - sr, width: sr * 2, height: sr * 2)), with: .color(palette.goldCream))
                    }
                }
            } else {
                // Radiant 18K brushed champagne-gold Solar Disc with 12 micro-carved radial sun rays (Light Mode)
                ctx.fill(
                    Path(ellipseIn: dialRect),
                    with: .radialGradient(
                        Gradient(colors: [Color(red: 0.985, green: 0.992, blue: 0.988), palette.wellBottom]),
                        center: c,
                        startRadius: 1,
                        endRadius: dialR
                    )
                )
                ctx.stroke(Path(ellipseIn: dialRect), with: .color(palette.goldMid.opacity(0.65)), lineWidth: 1.0)

                // 12 sculpted golden sun rays radiating cleanly around the solar orb
                let sunR = dialR * 0.44
                for i in 0..<12 {
                    let a = (Double(i) / 12.0) * .pi * 2.0
                    let isMaj = i % 2 == 0
                    var ray = Path()
                    ray.move(to: CGPoint(x: c.x + cos(a) * (sunR + 1.8), y: c.y + sin(a) * (sunR + 1.8)))
                    ray.addLine(to: CGPoint(x: c.x + cos(a) * (sunR + (isMaj ? 5.2 : 3.4)), y: c.y + sin(a) * (sunR + (isMaj ? 5.2 : 3.4))))
                    ctx.stroke(
                        ray,
                        with: .color(isMaj ? palette.goldDeep.opacity(0.90) : palette.goldMid.opacity(0.68)),
                        style: StrokeStyle(lineWidth: isMaj ? 1.25 : 0.85, lineCap: .round)
                    )
                }

                // Domed brushed-gold central solar medallion
                let sunRect = CGRect(x: c.x - sunR, y: c.y - sunR, width: sunR * 2, height: sunR * 2)
                ctx.fill(
                    Path(ellipseIn: sunRect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color.white.opacity(0.95), location: 0.00),
                            .init(color: palette.goldCream, location: 0.30),
                            .init(color: palette.goldLight, location: 0.62),
                            .init(color: palette.goldMid, location: 1.00)
                        ]),
                        center: CGPoint(x: c.x - sunR * 0.25, y: c.y - sunR * 0.25),
                        startRadius: 0.4,
                        endRadius: sunR * 1.15
                    )
                )
                ctx.stroke(Path(ellipseIn: sunRect), with: .color(palette.goldDeep.opacity(0.75)), lineWidth: 0.85)
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// Weave Island Horizon Dial: 36-tick CNC celadon watch bezel framing a floating obsidian notch capsule + 6 o'clock emerald jewel.
    private func islandNotchHorizonDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(
                palette: palette,
                diameter: diameter,
                tickCount: 36,
                coronaTone: isActive ? .emerald : nil,
                showOuterCoronaSpace: false
            )

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let innerR = min(sz.width, sz.height) * 0.37
                // Subtle horizon hairline
                var eq = Path()
                eq.move(to: CGPoint(x: c.x - innerR * 0.72, y: c.y))
                eq.addLine(to: CGPoint(x: c.x + innerR * 0.72, y: c.y))
                ctx.stroke(eq, with: .color(palette.goldMid.opacity(0.45)), lineWidth: 0.65)

                // Floating obsidian Dynamic Island notch capsule with gold specular rim
                let pillW = innerR * 1.18
                let pillH = max(7.2, innerR * 0.44)
                let pillRect = CGRect(x: c.x - pillW * 0.5, y: c.y - pillH * 0.5 - 0.5, width: pillW, height: pillH)
                let pillPath = Path(roundedRect: pillRect, cornerRadius: pillH * 0.5)
                ctx.fill(
                    pillPath,
                    with: .linearGradient(
                        Gradient(colors: [Color(red: 0.09, green: 0.10, blue: 0.115), Color(red: 0.02, green: 0.024, blue: 0.030)]),
                        startPoint: CGPoint(x: pillRect.midX, y: pillRect.minY),
                        endPoint: CGPoint(x: pillRect.midX, y: pillRect.maxY)
                    )
                )
                ctx.stroke(
                    pillPath,
                    with: .color(isActive ? palette.goldCream.opacity(0.92) : palette.goldLight.opacity(0.75)),
                    lineWidth: 0.9
                )

                // Tiny camera lens + active jade whisper dot inside the notch capsule
                let lensR = max(1.3, pillH * 0.19)
                let lensC = CGPoint(x: pillRect.maxX - pillH * 0.52, y: pillRect.midY)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: lensC.x - lensR, y: lensC.y - lensR, width: lensR * 2, height: lensR * 2)),
                    with: .color(isActive ? palette.emeraldHighlight : palette.goldMid.opacity(0.75))
                )
            }

            if isActive {
                JadeInstrumentJewel(tone: .emerald, palette: palette, diameter: max(4.4, diameter * 0.12), lit: true, colletRing: true)
                    .offset(y: diameter * 0.27)
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// Golden Weft Loom Dial: 36-tick celadon bezel crossed by shimmering silk-gold warp threads & central shuttle seal.
    private func goldenWeftShuttleDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(
                palette: palette,
                diameter: diameter,
                tickCount: 36,
                coronaTone: isActive ? .emerald : nil,
                showOuterCoronaSpace: false
            )

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let innerR = min(sz.width, sz.height) * 0.35
                // 3 curved horizontal silk-gold weft threads
                for offset in [-0.38, 0.0, 0.38] {
                    let y = c.y + innerR * offset
                    let halfW = sqrt(max(4, innerR * innerR - (innerR * offset) * (innerR * offset))) * 0.86
                    var thread = Path()
                    thread.move(to: CGPoint(x: c.x - halfW, y: y))
                    thread.addQuadCurve(
                        to: CGPoint(x: c.x + halfW, y: y),
                        control: CGPoint(x: c.x, y: y + (offset == 0 ? -2.2 : 1.4))
                    )
                    ctx.stroke(
                        thread,
                        with: .linearGradient(
                            Gradient(colors: [palette.goldMid.opacity(0.15), palette.goldCream.opacity(0.88), palette.goldMid.opacity(0.15)]),
                            startPoint: CGPoint(x: c.x - halfW, y: y),
                            endPoint: CGPoint(x: c.x + halfW, y: y)
                        ),
                        lineWidth: offset == 0 ? 1.1 : 0.72
                    )
                }
            }

            JadeIcon(
                name: .goldenWeft,
                size: max(12.5, diameter * 0.34),
                style: .engraved,
                monochromeColor: palette.isDark ? palette.goldCream : palette.warmGoldInk
            )
        }
        .frame(width: diameter, height: diameter)
    }

    /// Weave Desk Folio Dial: three sculpted fanned gold-rimmed jade cards nested inside a 36-tick celadon bezel.
    private func fannedDeskFolioDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        ZStack {
            JadeInstrumentBezelRing(
                palette: palette,
                diameter: diameter,
                tickCount: 36,
                coronaTone: isActive ? .emerald : nil,
                showOuterCoronaSpace: false
            )

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let cardW = min(sz.width, sz.height) * 0.33
                let cardH = cardW * 0.76
                let specs: [(Double, CGFloat, CGFloat, Bool)] = [
                    (-14, -3.2, -1.0, false),
                    (12, 3.2, -0.5, false),
                    (0, 0, 1.5, true)
                ]
                for (deg, dx, dy, isFront) in specs {
                    ctx.drawLayer { layer in
                        layer.translateBy(x: c.x + dx, y: c.y + dy)
                        layer.rotate(by: .degrees(deg))
                        let rect = CGRect(x: -cardW * 0.5, y: -cardH * 0.5, width: cardW, height: cardH)
                        let path = Path(roundedRect: rect, cornerRadius: max(2.2, cardH * 0.22))
                        layer.fill(
                            path,
                            with: .linearGradient(
                                Gradient(colors: isFront
                                    ? [palette.goldCream, palette.goldLight, palette.goldMid]
                                    : (palette.isDark
                                        ? [Color(red: 0.20, green: 0.32, blue: 0.29), Color(red: 0.11, green: 0.19, blue: 0.18)]
                                        : [Color(red: 0.90, green: 0.96, blue: 0.94), Color(red: 0.70, green: 0.83, blue: 0.79)])),
                                startPoint: CGPoint(x: rect.minX, y: rect.minY),
                                endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                            )
                        )
                        layer.stroke(
                            path,
                            with: .color(isFront ? palette.goldBronzeShadow.opacity(0.85) : palette.goldMid.opacity(0.70)),
                            lineWidth: isFront ? 0.85 : 0.65
                        )
                    }
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }

    /// Workspace Profile Compass Dial: 36-tick cardinal compass bezel with brushed-gold north needle & active profile emblem.
    private func profileCompassCrownDial(palette: JadeInstrumentPalette, diameter: CGFloat) -> some View {
        let profileIcon = JadeIconName.resolve(iconOverride ?? "workspaceProfiles", fallback: .workspaceProfiles)
        return ZStack {
            JadeInstrumentBezelRing(
                palette: palette,
                diameter: diameter,
                tickCount: 36,
                coronaTone: isActive ? .emerald : nil,
                showOuterCoronaSpace: false
            )

            Canvas { ctx, sz in
                let c = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let innerR = min(sz.width, sz.height) * 0.36
                // 4 engraved cardinal compass diamonds
                for idx in 0..<4 {
                    let a = Double(idx) * .pi * 0.5 - .pi * 0.5
                    let tip = CGPoint(x: c.x + cos(a) * (innerR * 0.96), y: c.y + sin(a) * (innerR * 0.96))
                    let base = CGPoint(x: c.x + cos(a) * (innerR * 0.68), y: c.y + sin(a) * (innerR * 0.68))
                    var needle = Path()
                    needle.move(to: base)
                    needle.addLine(to: tip)
                    ctx.stroke(
                        needle,
                        with: .color(idx == 0 ? palette.goldCream : palette.goldMid.opacity(0.75)),
                        style: StrokeStyle(lineWidth: idx == 0 ? 1.5 : 0.95, lineCap: .round)
                    )
                }
            }

            JadeIcon(
                name: profileIcon,
                size: max(12.5, diameter * 0.34),
                style: .engraved,
                monochromeColor: palette.isDark ? palette.goldCream : palette.warmGoldInk
            )
        }
        .frame(width: diameter, height: diameter)
    }
}
