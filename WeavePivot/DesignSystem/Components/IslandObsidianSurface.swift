import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Deterministic optical melt parameters for the three Weave Island base personas (`obsidianGlass` /
/// `pureObsidian` / `celadonLustre`) across `SurfaceTranslucencyLevel` and accessibility fallbacks (`ADR-015`, `ADR-024`).
///
/// Design physics ("Optical Gravity Drip from the Notch"):
/// - `0...safeAreaTop` remains pure `#000000` (`collarAlpha = 1.0` when notch-fused) so the MacBook hardware
///   bezel fuses seamlessly with zero seam.
/// - Below the collar, `obsidianGlass` melts nonlinearly down to crystal-translucent macOS 26 Liquid Glass,
///   `celadonLustre` melts into a translucent subsurface jade glaze with bottom caustic uplight, and
///   `pureObsidian` stays an opaque matte zero-glass darkroom monolith for maximum visual contrast between personas.
public struct IslandSurfaceOpticalProfile: Sendable, Equatable {
    public let glassOpacity: Double
    public let upperMeltAlpha: Double
    public let midAlpha: Double
    public let bottomAlpha: Double
    public let sheenStrength: Double
    public let sheenHeightFraction: CGFloat
    public let minimumBlackHoldFraction: CGFloat
    public let filigreeOpacityScale: Double
    public let perimeterRimOpacity: Double
    public let perimeterRimWidth: CGFloat

    public static func resolve(
        surfaceStyle: IslandSurfaceStyle,
        translucency: SurfaceTranslucencyLevel,
        flat: Bool
    ) -> IslandSurfaceOpticalProfile {
        if flat {
            let rimWidth: CGFloat = switch surfaceStyle {
            case .obsidianGlass: 1.0
            case .pureObsidian: 0.95
            case .celadonLustre: 1.15
            }
            return IslandSurfaceOpticalProfile(
                glassOpacity: 0.0,
                upperMeltAlpha: 1.0,
                midAlpha: 1.0,
                bottomAlpha: 1.0,
                sheenStrength: 0.0,
                sheenHeightFraction: 0.50,
                minimumBlackHoldFraction: surfaceStyle == .pureObsidian ? 0.46 : 0.0,
                filigreeOpacityScale: 0.0,
                perimeterRimOpacity: surfaceStyle == .celadonLustre ? 0.56 : 0.85,
                perimeterRimWidth: rimWidth
            )
        }

        switch surfaceStyle {
        case .obsidianGlass:
            let (upper, mid, bottom): (Double, Double, Double) = switch translucency {
            case .airy: (0.68, 0.36, 0.14)
            case .warm: (0.78, 0.50, 0.24)
            case .solid: (0.88, 0.68, 0.46)
            }
            return IslandSurfaceOpticalProfile(
                glassOpacity: 1.0,
                upperMeltAlpha: upper,
                midAlpha: mid,
                bottomAlpha: bottom,
                sheenStrength: 0.13,
                sheenHeightFraction: 0.46,
                minimumBlackHoldFraction: 0.0,
                filigreeOpacityScale: 1.0,
                perimeterRimOpacity: 0.24,
                perimeterRimWidth: 0.90
            )

        case .pureObsidian:
            return IslandSurfaceOpticalProfile(
                glassOpacity: 0.0,
                upperMeltAlpha: 0.99,
                midAlpha: 0.99,
                bottomAlpha: 0.99,
                sheenStrength: 0.0,
                sheenHeightFraction: 0.45,
                minimumBlackHoldFraction: 0.46,
                filigreeOpacityScale: 0.65,
                perimeterRimOpacity: 0.085,
                perimeterRimWidth: 0.65
            )

        case .celadonLustre:
            let (upper, mid, bottom): (Double, Double, Double) = switch translucency {
            case .airy: (0.74, 0.50, 0.28)
            case .warm: (0.84, 0.64, 0.40)
            case .solid: (0.92, 0.78, 0.58)
            }
            return IslandSurfaceOpticalProfile(
                glassOpacity: 0.94,
                upperMeltAlpha: upper,
                midAlpha: mid,
                bottomAlpha: bottom,
                sheenStrength: 0.34,
                sheenHeightFraction: 0.58,
                minimumBlackHoldFraction: 0.0,
                filigreeOpacityScale: 1.35,
                perimeterRimOpacity: 0.42,
                perimeterRimWidth: 1.0
            )
        }
    }
}

/// Obsidian-celadon Weave Island 2.0 surface (`ADR-015`, `ADR-024`):
/// - Strictly preserves `#000000` solid collar across `0...safeAreaTop` on notched displays with a smooth
///   feathered collar transition into the body below.
/// - Supports three one-click personas (`obsidianGlass` / `pureObsidian` / `celadonLustre`) linked to
///   `SurfaceTranslucencyLevel`, `showsFiligree`, and all 9 `JadeMaterial` varieties.
/// - Mounts untinted macOS 26 `.glassEffect(.regular)` continuously while expanded (zero 120 ms glass pop-in,
///   never calls `Glass.regular.tint(...)` so `NSView.cacheDisplay` stays safe).
/// - Renders soft downward ambient elevation shadow + interactive `cursorSpecularX` jade rim tracking.
/// - Intentionally does NOT conform to `Animatable` so SwiftUI delegates `.frame`, `.offset`,
///   `RoundedRectangle`, `GlassEffectContainer`, and `NotchIslandShape` collar morphing directly to
///   CoreAnimation / WindowServer GPU instead of re-evaluating `body` 35× on CPU at 120 Hz.
public struct IslandObsidianSurface: View {
    public var shape: NotchIslandShape
    public var bloomAmount: CGFloat
    public let safeAreaTop: CGFloat
    public let canvasHeight: CGFloat
    public let showSheen: Bool
    public let surfaceStyle: IslandSurfaceStyle
    public let translucency: SurfaceTranslucencyLevel
    public let showsFiligree: Bool
    /// Normalized cursor horizontal position `0...1` along the island width when hovered & open (`nil` when idle).
    public let cursorSpecularX: CGFloat?
    public let showDormantGoldRim: Bool
    public let rimPalette: IslandRimPaletteMode
    public let goldShimmerPhase: Double
    public let goldShimmerIntensity: Double
    public let useGPUAmbientGoldRim: Bool
    public let goldRimAmbientActive: Bool
    public let goldRimAmbientCycleDuration: CFTimeInterval
    public let goldRimPulseToken: UInt64
    public let reduceMotion: Bool
    public let reduceTransparency: Bool
    public let accentColor: Color
    public let accentHighlightColor: Color

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Namespace private var glassMorphNamespace

    public init(
        shape: NotchIslandShape,
        bloomAmount: CGFloat = 0,
        safeAreaTop: CGFloat,
        canvasHeight: CGFloat,
        showSheen: Bool,
        surfaceStyle: IslandSurfaceStyle = .obsidianGlass,
        translucency: SurfaceTranslucencyLevel = .warm,
        showsFiligree: Bool = true,
        cursorSpecularX: CGFloat? = nil,
        showDormantGoldRim: Bool = false,
        rimPalette: IslandRimPaletteMode = .goldenWeft,
        goldShimmerPhase: Double = 0,
        goldShimmerIntensity: Double = 0,
        useGPUAmbientGoldRim: Bool = false,
        goldRimAmbientActive: Bool = false,
        goldRimAmbientCycleDuration: CFTimeInterval = DormantGoldRimPalette.ambientDefaultDuration,
        goldRimPulseToken: UInt64 = 0,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        accentColor: Color = JadePalette.jade,
        accentHighlightColor: Color = JadePalette.highlight
    ) {
        self.shape = shape
        self.bloomAmount = bloomAmount
        self.safeAreaTop = safeAreaTop
        self.canvasHeight = canvasHeight
        self.showSheen = showSheen
        self.surfaceStyle = surfaceStyle
        self.translucency = translucency
        self.showsFiligree = showsFiligree
        self.cursorSpecularX = cursorSpecularX
        self.showDormantGoldRim = showDormantGoldRim
        self.rimPalette = rimPalette
        self.goldShimmerPhase = goldShimmerPhase
        self.goldShimmerIntensity = goldShimmerIntensity
        self.useGPUAmbientGoldRim = useGPUAmbientGoldRim
        self.goldRimAmbientActive = goldRimAmbientActive
        self.goldRimAmbientCycleDuration = goldRimAmbientCycleDuration
        self.goldRimPulseToken = goldRimPulseToken
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.accentColor = accentColor
        self.accentHighlightColor = accentHighlightColor
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        let optical = IslandSurfaceOpticalProfile.resolve(
            surfaceStyle: surfaceStyle,
            translucency: translucency,
            flat: flat
        )
        // ADR-015 + MOTION_STANDARD V2.0: Notch-docked dormant remains #000000 pure optical black;
        // notchless floating capsules and expanded below-collar island surfaces morph via Liquid Glass.
        let enableNativeGlass = (showSheen || !shape.isNotchFused) && optical.glassOpacity > 0.001
        let bodyBox = shape.bodyRect
        let glassCorner = shape.isNotchFused ? shape.bottomRadius : min(shape.bottomRadius, min(bodyBox.width, bodyBox.height) / 2)

        let upperMeltAlpha = optical.upperMeltAlpha
        let midAlpha = optical.midAlpha
        let bottomAlpha = optical.bottomAlpha

        // Deep Song-dynasty celadon kiln glaze base used by `celadonLustre` so it always reads unmistakably
        // like translucent jade stone even under default `.goldenWeft` rim palette, while dynamically inheriting
        // the user's selected `JadeMaterial` hue when `rimPalette == .followAccent`.
        let celadonKilnCore = Color(red: 12.0 / 255.0, green: 36.0 / 255.0, blue: 30.0 / 255.0)
        let celadonKilnHighlight = Color(red: 108.0 / 255.0, green: 214.0 / 255.0, blue: 178.0 / 255.0)
        let lustreTintColor: Color = rimPalette == .followAccent
            ? accentColor
            : celadonKilnCore.mix(with: accentColor, by: 0.28, in: .perceptual)
        let lustreSheenColor: Color = rimPalette == .followAccent
            ? accentColor
            : celadonKilnHighlight.mix(with: accentColor, by: 0.22, in: .perceptual)
        let lustreSheenMidColor: Color = rimPalette == .followAccent
            ? accentHighlightColor
            : celadonKilnHighlight.mix(with: JadeObsidianPalette.champagneBright, by: 0.30, in: .perceptual)

        // Seamless vertical optical melt ("Optical Gravity Drip"):
        // physical notch collar (`0...safeAreaTop`) stays 100% pure `#000000` (`ADR-015`) and melts nonlinearly
        // downward into each persona's distinct optical archetype with zero hard cut line.
        let bodyTopColor: Color = {
            if shape.isNotchFused {
                return .black
            }
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 8.0 / 255.0, green: 11.0 / 255.0, blue: 18.0 / 255.0, opacity: upperMeltAlpha)
            case .pureObsidian:
                return Color(red: 2.0 / 255.0, green: 2.0 / 255.0, blue: 3.0 / 255.0, opacity: 0.99)
            case .celadonLustre:
                return Color(red: 8.0 / 255.0, green: 18.0 / 255.0, blue: 15.0 / 255.0)
                    .mix(with: lustreTintColor, by: 0.14, in: .perceptual)
                    .opacity(upperMeltAlpha)
            }
        }()
        let bodyUpperMeltColor: Color = {
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 7.0 / 255.0, green: 10.0 / 255.0, blue: 17.0 / 255.0, opacity: upperMeltAlpha)
            case .pureObsidian:
                return Color(red: 2.0 / 255.0, green: 2.0 / 255.0, blue: 3.0 / 255.0, opacity: 0.99)
            case .celadonLustre:
                return Color(red: 9.0 / 255.0, green: 20.0 / 255.0, blue: 17.0 / 255.0)
                    .mix(with: lustreTintColor, by: 0.16, in: .perceptual)
                    .opacity(upperMeltAlpha)
            }
        }()
        let bodyMidColor: Color = {
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 14.0 / 255.0, green: 21.0 / 255.0, blue: 34.0 / 255.0, opacity: midAlpha)
            case .pureObsidian:
                return Color(red: 4.0 / 255.0, green: 4.0 / 255.0, blue: 5.0 / 255.0, opacity: 0.99)
            case .celadonLustre:
                return Color(red: 13.0 / 255.0, green: 30.0 / 255.0, blue: 25.0 / 255.0)
                    .mix(with: lustreTintColor, by: 0.26, in: .perceptual)
                    .opacity(midAlpha)
            }
        }()
        let bodyBottomColor: Color = {
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 24.0 / 255.0, green: 38.0 / 255.0, blue: 58.0 / 255.0, opacity: bottomAlpha)
            case .pureObsidian:
                return Color(red: 10.0 / 255.0, green: 10.0 / 255.0, blue: 13.0 / 255.0, opacity: 0.99)
            case .celadonLustre:
                return Color(red: 18.0 / 255.0, green: 48.0 / 255.0, blue: 39.0 / 255.0)
                    .mix(with: lustreTintColor, by: 0.42, in: .perceptual)
                    .opacity(bottomAlpha)
            }
        }()

        let bodyStartY = bodyBox.minY
        let bodyHeight = max(0, bodyBox.height)
        let effectiveCorner = min(glassCorner, min(bodyBox.width, bodyHeight) / 2)
        let bodyRoundedRect = RoundedRectangle(cornerRadius: effectiveCorner, style: .continuous)
        let belowCollarHeight = max(0, bodyBox.maxY - (shape.isNotchFused ? safeAreaTop : bodyBox.minY))
        let isPureDormantNotch = !showSheen && shape.isNotchFused
        let showGlassBody = enableNativeGlass && bodyBox.width > 0 && belowCollarHeight > 0 && bodyHeight > 0
        let showElevationShadow = showSheen && !flat && bodyBox.width > 0 && bodyBox.height > safeAreaTop + 8
        let glazeTopColor: Color = isPureDormantNotch ? .black : bodyTopColor
        let glazeUpperMeltColor: Color = isPureDormantNotch ? .black : bodyUpperMeltColor
        let glazeMidColor: Color = isPureDormantNotch ? .black : bodyMidColor
        let glazeBottomColor: Color = isPureDormantNotch ? .black : bodyBottomColor
        let stealthMidHold: CGFloat = optical.minimumBlackHoldFraction

        ZStack(alignment: .topLeading) {
            // Keep elevation shadow, native Liquid Glass, obsidian glaze, and notch collar continuously mounted
            // across `dormant ↔ compact ↔ expanded` with `IslandMidXPinEffect(midX: shape.midX)` so opening and
            // closing morph every layer in 120 Hz pixel lockstep with `DormantGoldRimAnimatableView` instead of
            // inserting/removing full-size body rectangles via opacity fade.
            if !flat {
                if useGPUAmbientGoldRim {
                    IslandGPUElevationShadowAnimatableView(
                        midX: shape.midX,
                        minY: bodyStartY,
                        width: bodyBox.width,
                        height: bodyHeight,
                        cornerRadius: effectiveCorner,
                        isVisible: showElevationShadow
                    )
                } else {
                    bodyRoundedRect
                        .fill(Color.black.opacity(0.28))
                        .frame(width: bodyBox.width, height: bodyHeight)
                        .shadow(color: Color.black.opacity(0.34), radius: 13, x: 0, y: 7)
                        .offset(y: bodyStartY)
                        .modifier(IslandMidXPinEffect(midX: shape.midX))
                        .opacity(showElevationShadow ? 1 : 0)
                }
            }

            // Native macOS 26 untinted Liquid Glass inside a `GlassEffectContainer` for topological morphing.
            // On the live GPU path (`useGPUAmbientGoldRim`), keep `GlassEffectContainer` at a constant full-canvas
            // frame and clip it via `IslandAnimatedRoundedClipShape` so 120 Hz open/collapse morphs incur zero
            // `NSWindow._layoutViewTree` reflows and stay in strict phase lockstep with glaze/rim/Wukong (`MOT-09`).
            if !flat && surfaceStyle != .pureObsidian {
                if useGPUAmbientGoldRim {
                    GlassEffectContainer(spacing: 12) {
                        Color.clear
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .glassEffect(.regular, in: Rectangle())
                            .glassEffectID("weave.island.glassBody", in: glassMorphNamespace)
                    }
                    .clipShape(
                        IslandAnimatedRoundedClipShape(
                            midX: shape.midX,
                            minY: bodyStartY,
                            width: bodyBox.width,
                            height: bodyHeight,
                            cornerRadius: effectiveCorner,
                            topExtend: 0
                        )
                    )
                    .opacity(showGlassBody ? optical.glassOpacity : 0)
                } else {
                    GlassEffectContainer(spacing: 12) {
                        Color.clear
                            .frame(width: bodyBox.width, height: bodyHeight)
                            .glassEffect(.regular, in: bodyRoundedRect)
                            .glassEffectID("weave.island.glassBody", in: glassMorphNamespace)
                    }
                    .opacity(showGlassBody ? optical.glassOpacity : 0)
                    .offset(y: bodyStartY)
                    .modifier(IslandMidXPinEffect(midX: shape.midX))
                }
            }

            // Seamless top-black vertical optical body glaze (pure `#000000` in dormant notch-fused state,
            // smoothly melting from `#000000` across `0...safeAreaTop` down into each persona's lower glass hue).
            // When `useGPUAmbientGoldRim` is active, a fixed-frame `Animatable` `CAGradientLayer` host updates
            // geometry directly on the GPU without animating SwiftUI `.frame()` at 120 Hz.
        let sheenStrength = optical.sheenStrength
        let sheenBottomColor: Color = {
            guard !flat && sheenStrength > 0.001 else { return .clear }
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 0.72, green: 0.86, blue: 1.0).opacity(sheenStrength)
            case .pureObsidian:
                return .clear
            case .celadonLustre:
                return lustreSheenColor.opacity(sheenStrength)
            }
        }()
        let sheenMidColor: Color = {
            guard !flat && sheenStrength > 0.001 else { return .clear }
            switch surfaceStyle {
            case .obsidianGlass:
                return Color(red: 0.78, green: 0.90, blue: 1.0).opacity(sheenStrength * 0.34)
            case .pureObsidian:
                return .clear
            case .celadonLustre:
                return lustreSheenMidColor.opacity(sheenStrength * 0.44)
            }
        }()
        let perimeterRimColor: Color = switch surfaceStyle {
        case .obsidianGlass:
            flat ? JadeObsidianPalette.flatOpaqueBorder : Color(red: 0.82, green: 0.90, blue: 1.0).opacity(optical.perimeterRimOpacity)
        case .pureObsidian:
            flat ? JadeObsidianPalette.flatOpaqueBorder : Color.white.opacity(optical.perimeterRimOpacity)
        case .celadonLustre:
            lustreSheenMidColor.opacity(optical.perimeterRimOpacity)
        }
        let perimeterRimWidth: CGFloat = optical.perimeterRimWidth
        if useGPUAmbientGoldRim {
            IslandGPUBodyGlazeAnimatableView(
                midX: shape.midX,
                minY: bodyStartY,
                width: bodyBox.width,
                height: bodyHeight,
                cornerRadius: effectiveCorner,
                sheenOpacity: showSheen ? 1 : 0,
                collarHoldHeight: shape.isNotchFused ? max(0, safeAreaTop + 1.5) : 0,
                minimumBlackHoldFraction: stealthMidHold,
                glazeTopColor: glazeTopColor,
                glazeUpperMeltColor: glazeUpperMeltColor,
                glazeMidColor: glazeMidColor,
                glazeBottomColor: glazeBottomColor,
                sheenBottomColor: sheenBottomColor,
                sheenMidColor: sheenMidColor,
                sheenHeightFraction: optical.sheenHeightFraction,
                celadonBorderColor: nil,
                fallbackRimColor: perimeterRimColor,
                fallbackRimWidth: perimeterRimWidth
            )
        } else {
            let collarFraction = bodyHeight > 1
                ? min(0.46, max(stealthMidHold, shape.isNotchFused ? (safeAreaTop + 1.5) / bodyHeight : 0.0))
                : 0.0
            let upperMeltFraction = min(0.62, max(collarFraction + 0.14, 0.28))
            let midFraction = min(0.84, max(upperMeltFraction + 0.18, 0.58))
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: glazeTopColor, location: 0.0),
                        .init(color: glazeTopColor, location: Double(collarFraction)),
                        .init(color: glazeUpperMeltColor, location: Double(upperMeltFraction)),
                        .init(color: glazeMidColor, location: Double(midFraction)),
                        .init(color: glazeBottomColor, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                if !flat && sheenStrength > 0.001 {
                    LinearGradient(
                        colors: [
                            sheenBottomColor,
                            sheenMidColor,
                            Color.clear
                        ],
                        startPoint: .bottom,
                        endPoint: UnitPoint(x: 0.5, y: 1.0 - optical.sheenHeightFraction)
                    )
                    .opacity(showSheen ? 1 : 0)
                }
            }
            .frame(width: bodyBox.width, height: bodyHeight)
            .clipShape(bodyRoundedRect)
            .overlay {
                expandedJadeRimOverlay(
                    rimColor: perimeterRimColor,
                    lineWidth: perimeterRimWidth,
                    bodyRoundedRect: bodyRoundedRect
                )
                .opacity(showSheen ? 1 : 0)
            }
            .offset(y: bodyStartY)
            .modifier(IslandMidXPinEffect(midX: shape.midX))
        }

            // Pure `#000000` notch collar drawn ON TOP across all states (including dormant) so the concave
            // top-shoulder ears and `0...safeAreaTop` hardware bezel seam vanish into `#000000` with zero
            // branch swaps or `.mask` offscreen passes.
            if shape.isNotchFused && safeAreaTop > 0 {
                let collarHeight = min(shape.height, safeAreaTop + 1)
                let collarBottomRadius: CGFloat = (shape.height <= safeAreaTop + 2) ? shape.bottomRadius : 0
                let collarShape = NotchIslandShape(
                    midX: shape.midX,
                    width: shape.width,
                    height: collarHeight,
                    earRadius: shape.earRadius,
                    bottomRadius: collarBottomRadius,
                    isNotchFused: true
                )
                if useGPUAmbientGoldRim {
                    IslandNotchCollarAnimatableView(shape: collarShape)
                } else {
                    collarShape.fill(Color.black)
                }
            }

            // Song-dynasty etched filigree inside expanded Island shell (bottom corners + side weave nodes;
            // fades cleanly below the `#000000` notch collar and leaves bottom-center open for the Ruyi staff).
            // Uses hardware `RoundedRectangle` clip (no custom `Shape` `RBLayer` mask allocation at 120 Hz).
            if !flat && showsFiligree && showSheen && bodyBox.height > safeAreaTop + 56 {
                IslandShellFiligreeOverlay(
                    width: bodyBox.width,
                    height: bodyHeight,
                    cornerRadius: effectiveCorner,
                    collarTop: shape.isNotchFused ? safeAreaTop : 0,
                    deepColor: surfaceStyle == .celadonLustre
                        ? lustreSheenColor
                        : (rimPalette == .followAccent ? accentColor : JadeObsidianPalette.burnishedGold),
                    midColor: surfaceStyle == .celadonLustre
                        ? lustreSheenMidColor
                        : (rimPalette == .followAccent ? accentHighlightColor : JadeObsidianPalette.champagne),
                    crownColor: surfaceStyle == .celadonLustre
                        ? lustreSheenMidColor
                        : (rimPalette == .followAccent ? accentHighlightColor : JadeObsidianPalette.champagneBright),
                    opacityScale: optical.filigreeOpacityScale
                )
                .frame(width: bodyBox.width, height: bodyHeight)
                .transaction { $0.animation = nil }
                .clipShape(bodyRoundedRect)
                .offset(y: bodyStartY)
                .modifier(IslandMidXPinEffect(midX: shape.midX))
            }

            if useGPUAmbientGoldRim {
                // Keep `DormantGoldRimAnimatableView` continuously mounted on the live GPU path so
                // toggling `showMediaGoldBeam` / `showJadeBeam` on Frame 0 of collapse never cold-mounts
                // the gold rim directly at the final dormant size without spring interpolation.
                dormantGoldRimOverlay(flat: flat)
            } else if showDormantGoldRim {
                dormantGoldRimOverlay(flat: flat)
            }
        }
        .accessibilityHidden(true)
    }

    /// Pure-GPU solid `CALayer` fallback border rim when the unified gold rim is hidden
    /// (`strokeBorder(Color)` compiles directly to `CALayer.borderColor` with zero CPU
    /// `PaintShapeLayer` backing-store synchronization during 120 Hz spring morphs).
    @ViewBuilder
    private func expandedJadeRimOverlay(
        rimColor: Color,
        lineWidth: CGFloat,
        bodyRoundedRect: RoundedRectangle
    ) -> some View {
        bodyRoundedRect
            .strokeBorder(rimColor, lineWidth: lineWidth)
    }

    @ViewBuilder
    private func dormantGoldRimOverlay(flat: Bool) -> some View {
        let isBottomLipOnly = showSheen
        let effectiveRimVisible = showDormantGoldRim && !(isBottomLipOnly && surfaceStyle == .pureObsidian)
        let burnishedGold = rimPalette == .followAccent
            ? accentColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.burnishedGoldRGB)
        let richWarmGold = rimPalette == .followAccent
            ? accentHighlightColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.richWarmGoldRGB)
        let fineGold = rimPalette == .followAccent
            ? accentColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.fineGoldRGB)
        let fineGoldCrown = rimPalette == .followAccent
            ? accentHighlightColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.fineGoldCrownRGB)
        let bronzeUnderCasing = rimPalette == .followAccent
            ? accentColor.opacity(DormantGoldRimPalette.underCasingAlpha)
            : DormantGoldRimPalette.swiftUIColor(
                DormantGoldRimPalette.bronzeUnderCasingRGB,
                opacity: DormantGoldRimPalette.underCasingAlpha
            )
        let deepGoldTrail = rimPalette == .followAccent
            ? accentColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.deepGoldTrailRGB)
        let luminousGold = rimPalette == .followAccent
            ? accentHighlightColor
            : DormantGoldRimPalette.swiftUIColor(DormantGoldRimPalette.luminousGoldRGB)

        let outset: CGFloat = (shape.isNotchFused && !isBottomLipOnly) ? 1.5 : 0
        let rimShape = NotchIslandShape(
            midX: shape.midX,
            width: shape.width + outset * 2,
            height: shape.height + outset,
            earRadius: shape.earRadius,
            bottomRadius: shape.bottomRadius + outset,
            isNotchFused: shape.isNotchFused
        )
        let rimBody = rimShape.bodyRect
        let rimExpandX = rimShape.isNotchFused ? rimShape.earRadius : 0
        let rimFrameWidth = max(1, rimBody.width + rimExpandX * 2)
        let rimFrameHeight = max(1, rimBody.height)
        let rimOffsetX = rimBody.minX - rimExpandX
        let rimOffsetY = rimBody.minY

        if useGPUAmbientGoldRim {
            DormantGoldRimAnimatableView(
                shape: shape,
                ambientActive: effectiveRimVisible && goldRimAmbientActive,
                ambientCycleDuration: goldRimAmbientCycleDuration,
                pulseToken: goldRimPulseToken,
                reduceMotion: reduceMotion,
                flat: flat,
                increasedContrast: contrast == .increased,
                rimPalette: rimPalette,
                accentColor: accentColor,
                accentHighlightColor: accentHighlightColor,
                isVisible: effectiveRimVisible,
                isBottomLipOnly: isBottomLipOnly
            )
        } else if effectiveRimVisible {
            let glowBleed = DormantGoldRimPalette.glowBleed
            let localShape = NotchIslandShape(
                midX: glowBleed + rimFrameWidth / 2,
                width: rimShape.width,
                height: rimShape.height,
                earRadius: rimShape.earRadius,
                bottomRadius: rimShape.bottomRadius,
                isNotchFused: rimShape.isNotchFused
            )
            let targetPath = isBottomLipOnly
                ? localShape.bottomLipPath()
                : localShape.openRimPath(topClipY: 1.5)

            let baseStroke = isBottomLipOnly
                ? LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: burnishedGold.opacity(0.42), location: 0.06),
                        .init(color: fineGold.opacity(0.88), location: 0.22),
                        .init(color: fineGoldCrown.opacity(0.98), location: 0.50),
                        .init(color: fineGold.opacity(0.88), location: 0.78),
                        .init(color: burnishedGold.opacity(0.42), location: 0.94),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                : LinearGradient(
                    stops: [
                        .init(color: burnishedGold.opacity(DormantGoldRimPalette.sideAlpha), location: 0.0),
                        .init(color: richWarmGold.opacity(DormantGoldRimPalette.centerAlpha), location: 0.5),
                        .init(color: burnishedGold.opacity(DormantGoldRimPalette.sideAlpha), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            let shimmerPos = min(1.0, max(0.0, goldShimmerPhase))
            let glintIntensity = reduceMotion ? 0.0 : min(1.0, max(0.0, goldShimmerIntensity))
            let startLoc = max(0.0, shimmerPos - 0.28)
            let leadLoc = max(startLoc, shimmerPos - 0.10)
            let trailLoc = min(1.0, shimmerPos + 0.10)
            let endLoc = min(1.0, max(trailLoc, shimmerPos + 0.28))
            let shimmerGlowGrad = LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: startLoc),
                    .init(color: deepGoldTrail.opacity(0.36), location: leadLoc),
                    .init(color: luminousGold.opacity(0.52), location: shimmerPos),
                    .init(color: deepGoldTrail.opacity(0.34), location: trailLoc),
                    .init(color: .clear, location: endLoc),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            let shimmerCoreGrad = LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: startLoc),
                    .init(color: deepGoldTrail.opacity(0.88), location: leadLoc),
                    .init(color: luminousGold.opacity(1.0), location: shimmerPos),
                    .init(color: deepGoldTrail.opacity(0.85), location: trailLoc),
                    .init(color: .clear, location: endLoc),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            ZStack(alignment: .topLeading) {
                if isBottomLipOnly {
                    targetPath
                        .stroke(
                            baseStroke,
                            style: StrokeStyle(
                                lineWidth: (flat && contrast == .increased)
                                    ? DormantGoldRimPalette.bottomLipHighContrastLineWidth
                                    : DormantGoldRimPalette.bottomLipLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                } else if flat {
                    targetPath
                        .stroke(
                            contrast == .increased ? burnishedGold : richWarmGold,
                            style: StrokeStyle(
                                lineWidth: contrast == .increased
                                    ? DormantGoldRimPalette.highContrastFlatLineWidth
                                    : DormantGoldRimPalette.baseLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                } else {
                    targetPath
                        .stroke(
                            richWarmGold.opacity(DormantGoldRimPalette.baseHaloStrokeAlpha),
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.baseHaloLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .shadow(
                            color: richWarmGold.opacity(Double(DormantGoldRimPalette.baseHaloShadowOpacity)),
                            radius: DormantGoldRimPalette.baseHaloShadowRadius,
                            x: 0,
                            y: 0
                        )
                    targetPath
                        .stroke(
                            bronzeUnderCasing,
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.underCasingLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                    targetPath
                        .stroke(
                            baseStroke,
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.baseLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                }

                if glintIntensity > 0.001 {
                    if !flat && !isBottomLipOnly {
                        targetPath
                            .stroke(
                                shimmerGlowGrad,
                                style: StrokeStyle(
                                    lineWidth: DormantGoldRimPalette.shimmerGlowLineWidth,
                                    lineCap: .butt,
                                    lineJoin: .round
                                )
                            )
                            .shadow(
                                color: luminousGold.opacity(Double(DormantGoldRimPalette.shimmerHaloShadowOpacity)),
                                radius: DormantGoldRimPalette.shimmerHaloShadowRadius,
                                x: 0,
                                y: 0
                            )
                            .opacity(glintIntensity)
                    }
                    targetPath
                        .stroke(
                            shimmerCoreGrad,
                            style: StrokeStyle(
                                lineWidth: DormantGoldRimPalette.shimmerCoreLineWidth,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                        .opacity(glintIntensity)
                }
            }
            .frame(width: rimFrameWidth + glowBleed * 2, height: rimFrameHeight + glowBleed, alignment: .topLeading)
            .offset(x: rimOffsetX - glowBleed, y: rimOffsetY)
        }
    }
}

/// Recessed obsidian-jade surface slot used inside Weave Island 2.0 (`ADR-024`).
/// Replaces flat `Color.white.opacity(0.06)` boxes with layered obsidian depth, subtle top specular lip,
/// bottom jade under-glow, and explicit `if flat` high-contrast / Reduce Transparency protection.
public struct IslandObsidianSlotBackground: View {
    public let cornerRadius: CGFloat
    public let accentColor: Color
    public let accentHighlight: Color
    public let isHighlighted: Bool
    public let isCapsule: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public init(
        cornerRadius: CGFloat = 12,
        accentColor: Color = JadePalette.jade,
        accentHighlight: Color = JadePalette.highlight,
        isHighlighted: Bool = false,
        isCapsule: Bool = false
    ) {
        self.cornerRadius = cornerRadius
        self.accentColor = accentColor
        self.accentHighlight = accentHighlight
        self.isHighlighted = isHighlighted
        self.isCapsule = isCapsule
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        if isCapsule {
            slotView(shape: Capsule(style: .continuous), flat: flat)
        } else {
            slotView(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), flat: flat)
        }
    }

    @ViewBuilder
    private func slotView<S: InsettableShape>(shape: S, flat: Bool) -> some View {
        if flat {
            shape
                .fill(
                    isHighlighted
                        ? Color(red: 44.0 / 255.0, green: 36.0 / 255.0, blue: 22.0 / 255.0)
                        : Color(red: 22.0 / 255.0, green: 21.0 / 255.0, blue: 20.0 / 255.0)
                )
                .overlay(
                    shape.strokeBorder(
                        isHighlighted ? accentHighlight.opacity(0.85) : Color(red: 0.92, green: 0.76, blue: 0.44).opacity(0.26),
                        lineWidth: isHighlighted ? 1.1 : 0.8
                    )
                )
        } else if isHighlighted {
            JadeSelectionLozenge(
                radius: isCapsule ? 100 : cornerRadius,
                material: .obsidianGold
            )
        } else {
            // Pure-GPU solid obsidian fill + crisp champagne rim stroke (zero CPU `ripc_DrawShading` or `.shadow(.inner)`).
            shape
                .fill(Color(red: 0.108, green: 0.102, blue: 0.095))
                .overlay(
                    shape.strokeBorder(
                        Color(red: 0.93, green: 0.81, blue: 0.56).opacity(0.20),
                        lineWidth: 0.85
                    )
                )
        }
    }
}

/// Three-persona translucent Liquid Glass backing for floating Island companion drawers (e.g. below-Island widget gallery).
/// Centralizes untinted `GlassEffectContainer` + `.glassEffect(.regular)` inside DesignSystem (`ADR-015` / `JUI-13`)
/// while matching the active `IslandSurfaceStyle` (`obsidianGlass`, `pureObsidian`, `celadonLustre`) and opaque fallbacks.
public struct IslandObsidianFloatingDrawerSurface: View {
    public let cornerRadius: CGFloat
    public let surfaceStyle: IslandSurfaceStyle
    public let translucency: SurfaceTranslucencyLevel
    public let accentColor: Color

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback

    public init(
        cornerRadius: CGFloat = 26,
        surfaceStyle: IslandSurfaceStyle,
        translucency: SurfaceTranslucencyLevel,
        accentColor: Color = JadeObsidianPalette.champagne
    ) {
        self.cornerRadius = cornerRadius
        self.surfaceStyle = surfaceStyle
        self.translucency = translucency
        self.accentColor = accentColor
    }

    public var body: some View {
        let flat = forceOpaqueFallback || reduceTransparency || contrast == .increased
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let profile = IslandSurfaceOpticalProfile.resolve(
            surfaceStyle: surfaceStyle,
            translucency: translucency,
            flat: flat
        )
        ZStack {
            if !flat && profile.glassOpacity > 0 {
                GlassEffectContainer(spacing: 12) {
                    Color.clear
                        .glassEffect(.regular, in: shape)
                }
                .opacity(profile.glassOpacity)
            }

            if flat || surfaceStyle == .pureObsidian {
                shape.fill(
                    surfaceStyle == .celadonLustre
                        ? Color(red: 0.045, green: 0.115, blue: 0.105)
                        : JadeObsidianPalette.shell
                )
            } else {
                switch surfaceStyle {
                case .obsidianGlass:
                    let topAlpha = min(0.74, max(0.36, profile.midAlpha * 0.96))
                    let bottomAlpha = min(0.56, max(0.24, profile.bottomAlpha * 1.12))
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.028, green: 0.032, blue: 0.038).opacity(topAlpha),
                                Color(red: 0.045, green: 0.054, blue: 0.064).opacity(bottomAlpha)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                case .celadonLustre:
                    let topAlpha = min(0.80, max(0.42, profile.midAlpha * 0.96))
                    let bottomAlpha = min(0.62, max(0.30, profile.bottomAlpha * 1.15))
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.035, green: 0.105, blue: 0.095).opacity(topAlpha),
                                Color(red: 0.055, green: 0.155, blue: 0.138).opacity(bottomAlpha)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                case .pureObsidian:
                    shape.fill(JadeObsidianPalette.shell)
                }
            }
        }
        .overlay {
            let topRim: Color = if flat {
                JadeObsidianPalette.flatOpaqueBorder.opacity(0.75)
            } else {
                switch surfaceStyle {
                case .obsidianGlass: Color.white.opacity(0.22)
                case .pureObsidian: Color.white.opacity(0.095)
                case .celadonLustre: accentColor.opacity(0.34)
                }
            }
            let bottomRim: Color = if flat {
                JadeObsidianPalette.flatOpaqueBorder.opacity(0.55)
            } else {
                switch surfaceStyle {
                case .obsidianGlass: accentColor.opacity(0.14)
                case .pureObsidian: Color.white.opacity(0.045)
                case .celadonLustre: Color.white.opacity(0.12)
                }
            }
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [topRim, Color.white.opacity(0.06), bottomRim],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
        }
        .allowsHitTesting(false)
    }
}

/// Non-animating canvas box (`EmptyAnimatableData` `Layout`) that places its child at exact
/// `(midX - contentWidth / 2, minY)` with size `(contentWidth, contentHeight)` inside the constant
/// `panelFrame`. Both position and size snap atomically on frame 0 with ZERO 120 Hz layout invalidation
/// while `IslandAnimatedRoundedClipShape` clips smoothly on the GPU.
public struct IslandNonAnimatingCanvasBox: Layout {
    public let canvasWidth: CGFloat
    public let canvasHeight: CGFloat
    public let midX: CGFloat
    public let minY: CGFloat
    public let contentWidth: CGFloat
    public let contentHeight: CGFloat

    public init(
        canvasWidth: CGFloat,
        canvasHeight: CGFloat,
        midX: CGFloat,
        minY: CGFloat,
        contentWidth: CGFloat,
        contentHeight: CGFloat
    ) {
        self.canvasWidth = canvasWidth
        self.canvasHeight = canvasHeight
        self.midX = midX
        self.minY = minY
        self.contentWidth = contentWidth
        self.contentHeight = contentHeight
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let resolvedWidth = max(0, contentWidth)
        let resolvedHeight = max(0, contentHeight)
        if resolvedWidth > 0, resolvedHeight > 0 {
            let childProposal = ProposedViewSize(width: resolvedWidth, height: resolvedHeight)
            for subview in subviews {
                _ = subview.sizeThatFits(childProposal)
            }
        }
        return CGSize(width: max(0, canvasWidth), height: max(0, canvasHeight))
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let resolvedWidth = max(0, contentWidth)
        let resolvedHeight = max(0, contentHeight)
        let origin = CGPoint(
            x: bounds.minX + midX - resolvedWidth * 0.5,
            y: bounds.minY + minY
        )
        let childProposal = ProposedViewSize(width: resolvedWidth, height: resolvedHeight)
        for subview in subviews {
            subview.place(at: origin, anchor: .topLeading, proposal: childProposal)
        }
    }

    public func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }

    public func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        nil
    }
}

/// Pure render-phase animatable clip silhouette in canvas coordinates (`nonisolated` for Swift 6.2 `SE-0470`).
/// Keeps `midX` non-animating (pinned to the physical hardware notch center in lockstep with `NotchIslandShape`,
/// `DormantGoldRimAnimatableView`, `IslandGPUBodyGlazeAnimatableView`, and `IslandNonAnimatingCanvasBox`) while animating
/// `minY`, `width`, `height`, `cornerRadius`, and `topExtend` at 120 Hz without changing the `ProposedViewSize` of the clipped subtree.
public struct IslandAnimatedRoundedClipShape: Shape {
    public let midX: CGFloat
    public var minY: CGFloat
    public var width: CGFloat
    public var height: CGFloat
    public var cornerRadius: CGFloat
    public var topExtend: CGFloat

    public init(
        midX: CGFloat,
        minY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        topExtend: CGFloat
    ) {
        self.midX = midX
        self.minY = minY
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
        self.topExtend = topExtend
    }

    public var animatableData: AnimatablePair<
        CGFloat,
        AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>
    > {
        get {
            AnimatablePair(
                minY,
                AnimatablePair(AnimatablePair(width, height), AnimatablePair(cornerRadius, topExtend))
            )
        }
        set {
            minY = newValue.first
            width = newValue.second.first.first
            height = newValue.second.first.second
            cornerRadius = newValue.second.second.first
            topExtend = newValue.second.second.second
        }
    }

    public func path(in rect: CGRect) -> Path {
        let resolvedWidth = max(0, width)
        let resolvedHeight = max(0, height + topExtend)
        let clipRect = CGRect(
            x: midX - resolvedWidth * 0.5,
            y: minY - topExtend,
            width: resolvedWidth,
            height: resolvedHeight
        )
        let clampedRadius = min(max(0, cornerRadius), min(clipRect.width, clipRect.height) * 0.5)
        return Path(roundedRect: clipRect, cornerRadius: clampedRadius, style: .continuous)
    }
}
