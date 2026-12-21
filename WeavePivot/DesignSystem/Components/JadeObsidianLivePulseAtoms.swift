import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Unified Zhiwei Horological Optical System (`司辰黑金精工 × 宋瓷青玉液态玻璃` · SSOT Adapter)

/// Horological CNC obsidian & Song Celadon Liquid Glass facade for **知微 (Zhiwei / LivePulse)**,
/// backed directly by `JadeInstrumentPalette` (`HOROLOGY_INSTRUMENT_STANDARD` SSOT).
struct ZhiweiInstrumentStyle: Equatable, Sendable {
    typealias SurfaceMode = JadeInstrumentSurfaceMode

    let palette: JadeInstrumentPalette

    var mode: SurfaceMode { palette.mode }
    var shellTop: Color { palette.shellTop }
    var shellMid: Color { palette.shellMid }
    var shellBottom: Color { palette.shellBottom }
    var wellTop: Color { palette.wellTop }
    var wellBottom: Color { palette.wellBottom }
    var bezelOuter: Color { palette.bezelOuter }
    var bezelInner: Color { palette.bezelInner }
    var goldCream: Color { palette.goldCream }
    var goldLight: Color { palette.goldLight }
    var goldMid: Color { palette.goldMid }
    var goldDeep: Color { palette.goldDeep }
    var goldBronzeShadow: Color { palette.goldBronzeShadow }
    var emeraldHighlight: Color { palette.emeraldHighlight }
    var emeraldMid: Color { palette.emeraldMid }
    var emeraldDeep: Color { palette.emeraldDeep }
    var amberHighlight: Color { palette.amberHighlight }
    var amberMid: Color { palette.amberMid }
    var amberDeep: Color { palette.amberDeep }
    var cinnabarHighlight: Color { palette.cinnabarHighlight }
    var cinnabarMid: Color { palette.cinnabarMid }
    var cinnabarDeep: Color { palette.cinnabarDeep }
    var primaryInk: Color { palette.primaryInk }
    var warmGoldInk: Color { palette.warmGoldInk }
    var secondaryInk: Color { palette.secondaryInk }
    var tertiaryInk: Color { palette.tertiaryInk }
    var silkRule: Color { palette.silkRule }
    var dropShadow: Color { palette.dropShadow }
    var reduceTransparency: Bool { palette.reduceTransparency }

    var isCeladon: Bool { palette.isCeladon }
    var isDark: Bool { palette.isDark }
    var conicGoldGradient: AngularGradient { palette.conicGoldGradient }

    static func resolve(
        deckPalette: JadeDeckPalette,
        islandSurfaceStyle: IslandSurfaceStyle,
        forceCeladon: Bool,
        reduceTransparency: Bool
    ) -> ZhiweiInstrumentStyle {
        if !forceCeladon && deckPalette.isObsidianGold {
            return ZhiweiInstrumentStyle(
                palette: .obsidianGold(
                    islandSurfaceStyle: islandSurfaceStyle,
                    reduceTransparency: reduceTransparency
                )
            )
        }
        return ZhiweiInstrumentStyle(
            palette: .celadon(
                colorScheme: deckPalette.isDark ? .dark : .light,
                reduceTransparency: reduceTransparency
            )
        )
    }

    static func celadon(colorScheme: ColorScheme, reduceTransparency: Bool) -> ZhiweiInstrumentStyle {
        ZhiweiInstrumentStyle(
            palette: .celadon(colorScheme: colorScheme, reduceTransparency: reduceTransparency)
        )
    }
}

// MARK: - Machined Bead-Blasted CNC Satin Obsidian Chassis (`司辰玄曜黑金仪盘底壳`)

struct ZhiweiObsidianChassis: View {
    let style: ZhiweiInstrumentStyle
    let cornerRadius: CGFloat
    var showsCornerScrews: Bool = true
    var doubleGoldRim: Bool = false

    var body: some View {
        JadeInstrumentObsidianShell(
            palette: style.palette,
            cornerRadius: cornerRadius,
            showsCornerScrews: showsCornerScrews,
            doubleGoldRim: doubleGoldRim,
            grainSeed: 0x7A68_6977_6569
        )
    }
}

struct ZhiweiCornerScrew: View {
    let style: ZhiweiInstrumentStyle
    let diameter: CGFloat
    let slotAngle: Double

    var body: some View {
        JadeInstrumentScrew(
            palette: style.palette,
            diameter: diameter,
            slotAngle: slotAngle
        )
    }
}

// MARK: - Thick-Rimmed Refractive Song Celadon Liquid Glass Surface (`宋瓷青玉控制中心基底`)

struct ZhiweiCeladonGlassSurface: View {
    let style: ZhiweiInstrumentStyle
    let cornerRadius: CGFloat
    var brushedGoldOutline: Bool = false

    var body: some View {
        JadeInstrumentCeladonShell(
            shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            palette: style.palette,
            brushedGoldOutline: brushedGoldOutline
        )
    }
}

// MARK: - Sculpted Silk-Ruled Hairline (`错金乌丝分隔线`)

struct ZhiweiSilkRule: View {
    let style: ZhiweiInstrumentStyle
    var horizontalInset: CGFloat = 0

    var body: some View {
        Canvas { context, size in
            let y = size.height * 0.5
            var rule = Path()
            rule.move(to: CGPoint(x: horizontalInset, y: y))
            rule.addLine(to: CGPoint(x: max(horizontalInset, size.width - horizontalInset), y: y))
            context.stroke(rule, with: .color(style.silkRule), lineWidth: 0.78)
        }
        .frame(height: 2)
        .allowsHitTesting(false)
    }
}

// MARK: - Translucent Jewel Status Bearing (`翡翠 · 琥珀 · 朱砂 宝石轴承`)

enum ZhiweiJewelTone: Equatable, Sendable {
    case emerald
    case amber
    case cinnabar
    case dormant
}

struct ZhiweiJewelBearing: View {
    let tone: ZhiweiJewelTone
    let diameter: CGFloat
    let style: ZhiweiInstrumentStyle
    var lit: Bool = true
    var colletRing: Bool = true

    var body: some View {
        let (hi, mid, deep): (Color, Color, Color) = switch tone {
        case .emerald: (style.emeraldHighlight, style.emeraldMid, style.emeraldDeep)
        case .amber: (style.amberHighlight, style.amberMid, style.amberDeep)
        case .cinnabar: (style.cinnabarHighlight, style.cinnabarMid, style.cinnabarDeep)
        case .dormant: (style.secondaryInk.opacity(0.55), style.tertiaryInk.opacity(0.55), Color(red: 0.12, green: 0.13, blue: 0.15))
        }

        ZStack {
            // Luminous optical halo bloom (fades to mid.opacity(0.0), ZERO premultiplied .clear grey band!)
            if lit && tone != .dormant {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [mid.opacity(style.isCeladon ? 0.42 : 0.62), mid.opacity(0.0)],
                            center: .center,
                            startRadius: 0.4,
                            endRadius: diameter * 1.40
                        )
                    )
                    .frame(width: diameter * 2.6, height: diameter * 2.6)
            }

            // Machined brass bezel collet socket (on obsidian) or carved concave porcelain dish cup (on celadon)
            if colletRing {
                if style.isCeladon {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [style.wellTop.opacity(0.95), Color.white.opacity(style.isDark ? 0.16 : 0.92)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: diameter + 4.4, height: diameter + 4.4)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [style.wellTop, Color.white.opacity(style.isDark ? 0.20 : 0.88)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 0.75
                                )
                        )

                    Circle()
                        .strokeBorder(style.conicGoldGradient, lineWidth: 0.85)
                        .frame(width: diameter + 1.6, height: diameter + 1.6)
                        .opacity(0.75)
                } else {
                    Circle()
                        .fill(
                            LinearGradient(colors: [style.goldBronzeShadow, style.goldLight, style.goldDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .frame(width: diameter + 2.8, height: diameter + 2.8)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.82), lineWidth: 0.5))
                }
            }

            // Grounded shadow + lower-right subsurface caustic bounce
            Circle()
                .fill(style.dropShadow.opacity(style.isCeladon ? 0.42 : 0.85))
                .frame(width: diameter + 0.8, height: diameter + 0.8)
                .offset(x: 0.4, y: 1.0)
                .blur(radius: 0.8)

            // Cabochon gemstone sphere
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: lit ? hi : mid.opacity(0.55), location: 0.00),
                            .init(color: lit ? mid : deep.opacity(0.75), location: 0.52),
                            .init(color: deep, location: 0.92),
                            .init(color: Color.black.opacity(0.65), location: 1.00)
                        ],
                        center: UnitPoint(x: 0.34, y: 0.28),
                        startRadius: 0.2,
                        endRadius: diameter * 0.65
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay {
                    if lit {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [hi.opacity(0.72), hi.opacity(0.0)],
                                    center: UnitPoint(x: 0.72, y: 0.74),
                                    startRadius: 0.2,
                                    endRadius: diameter * 0.44
                                )
                            )
                    }
                }
                .overlay {
                    Ellipse()
                        .fill(Color.white.opacity(lit ? 0.82 : 0.35))
                        .frame(width: diameter * 0.34, height: diameter * 0.17)
                        .rotationEffect(.degrees(-32))
                        .offset(x: -diameter * 0.16, y: -diameter * 0.20)
                }
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(lit ? 0.35 : 0.12), lineWidth: 0.45)
                )
        }
        .frame(width: diameter + (colletRing ? 3 : 1), height: diameter + (colletRing ? 3 : 1))
        .accessibilityHidden(true)
    }
}
