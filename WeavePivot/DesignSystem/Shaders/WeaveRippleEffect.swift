import AppKit
import Foundation
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// SIG-04 Jade Ripple specification (ADR-018: 360 ms celadon ripple + collar protection).
public enum JadeRippleSpec {
    public static let duration: TimeInterval = 0.36
    public static let maxAllowedDuration: TimeInterval = 0.36

    public static func isEnabled(reduceMotion: Bool) -> Bool {
        !reduceMotion
    }

    public static func normalizedProgress(elapsed: TimeInterval, reduceMotion: Bool) -> CGFloat {
        guard isEnabled(reduceMotion: reduceMotion), duration > 0 else { return 1 }
        return CGFloat(min(max(elapsed / duration, 0), 1))
    }

    /// Ensures the shader never colors the `#000000` physical notch collar (`y < safeAreaTop`).
    public static func collarProtectedY(safeAreaTop: CGFloat) -> CGFloat {
        max(0, safeAreaTop)
    }
}

/// Resolved RGB accent colors for dark obsidian island optics across all 9 `JadeMaterial` varieties.
public struct IslandAccentOptics: Sendable, Equatable {
    public let crown: Color
    public let body: Color
    public let buttonForeground: Color
    public let shaderRGB: SIMD3<Float>

    public init(
        crown: Color,
        body: Color,
        buttonForeground: Color,
        shaderRGB: SIMD3<Float>
    ) {
        self.crown = crown
        self.body = body
        self.buttonForeground = buttonForeground
        self.shaderRGB = shaderRGB
    }

    /// V4.2 Obsidian & Burnished Champagne Gold Island optics (`ADR-030`).
    /// Decouples Weave Island, Golden Weft, and Nine-Toothed Rake flights from Desk Celadon Jade (`0%` green).
    public static let obsidianGold = IslandAccentOptics(
        crown: Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0),
        body: Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0),
        buttonForeground: Color(red: 9.0 / 255.0, green: 9.0 / 255.0, blue: 11.0 / 255.0),
        shaderRGB: SIMD3<Float>(0.92, 0.76, 0.45)
    )

    public static func resolve(for material: JadeMaterial) -> IslandAccentOptics {
        let spec = material.spec
        switch material {
        case .obsidianGold:
            return .obsidianGold
        case .obsidianInk:
            // On a dark obsidian island, lift Obsidian Ink jade to luminous moonlit celadon-silver for crisp legibility.
            let crown = spec.rimLight
            let body = spec.caustic
            return IslandAccentOptics(
                crown: crown,
                body: body,
                buttonForeground: Color(red: 0.04, green: 0.09, blue: 0.08),
                shaderRGB: rgbComponents(of: crown, fallback: SIMD3<Float>(0.72, 0.86, 0.82))
            )
        case .muttonFatWhite:
            let crown = spec.crown
            let body = Color(red: 0.88, green: 0.93, blue: 0.91)
            return IslandAccentOptics(
                crown: crown,
                body: body,
                buttonForeground: Color(red: 0.07, green: 0.13, blue: 0.11),
                shaderRGB: SIMD3<Float>(0.94, 0.98, 0.96)
            )
        case .celadonJade:
            return IslandAccentOptics(
                crown: spec.crown,
                body: spec.body,
                buttonForeground: Color(red: 0.05, green: 0.22, blue: 0.16),
                shaderRGB: rgbComponents(of: spec.body, fallback: SIMD3<Float>(0.55, 0.90, 0.78))
            )
        default:
            return IslandAccentOptics(
                crown: spec.crown,
                body: spec.body,
                buttonForeground: spec.isLight ? Color(red: 0.06, green: 0.15, blue: 0.12) : .white,
                shaderRGB: rgbComponents(of: spec.crown, fallback: SIMD3<Float>(0.404, 0.816, 0.694))
            )
        }
    }

    private static func rgbComponents(of color: Color, fallback: SIMD3<Float>) -> SIMD3<Float> {
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return fallback }
        return SIMD3<Float>(Float(ns.redComponent), Float(ns.greenComponent), Float(ns.blueComponent))
    }
}

private enum WeaveRippleMetalLibraryCache {
    static let hasDefaultMetalLibrary: Bool =
        Bundle.main.url(forResource: "default", withExtension: "metallib") != nil
}

/// SIG-04 Jade Ripple view modifier (`ADR-018`, `ADR-024`).
/// Uses `ShaderLibrary.weaveJadeRipple` whenever `default.metallib` is bundled, and falls back to
/// a GPU-composited SwiftUI radial multi-jade ring when Xcode's optional MetalToolchain is absent.
/// Conforms to `Animatable` (`nonisolated animatableData`) for native 120 Hz ProMotion interpolation
/// without any polling `Timer`.
public struct WeaveJadeRippleModifier<ClipShape: Shape>: ViewModifier, Animatable {
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    private let clipShape: ClipShape
    private let origin: CGPoint
    public var progress: Double
    private let safeTop: CGFloat
    private let maxRadius: CGFloat
    private let accentColor: Color
    private let accentHighlight: Color
    private let accentRGB: SIMD3<Float>
    private let reduceMotionOverride: Bool?

    public nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    public init(
        in clipShape: ClipShape,
        origin: CGPoint,
        progress: Double,
        safeTop: CGFloat,
        maxRadius: CGFloat,
        accentColor: Color = JadePalette.jade,
        accentHighlight: Color = JadePalette.highlight,
        accentRGB: SIMD3<Float> = SIMD3<Float>(0.404, 0.816, 0.694),
        reduceMotion: Bool? = nil
    ) {
        self.clipShape = clipShape
        self.origin = origin
        self.progress = progress
        self.safeTop = JadeRippleSpec.collarProtectedY(safeAreaTop: safeTop)
        self.maxRadius = maxRadius
        self.accentColor = accentColor
        self.accentHighlight = accentHighlight
        self.accentRGB = accentRGB
        self.reduceMotionOverride = reduceMotion
    }

    private static var hasDefaultMetalLibrary: Bool {
        WeaveRippleMetalLibraryCache.hasDefaultMetalLibrary
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        let reduced = reduceMotionOverride ?? envReduceMotion
        if JadeRippleSpec.isEnabled(reduceMotion: reduced),
           progress > 0.001,
           progress < 0.999 {
            if Self.hasDefaultMetalLibrary {
                let shader = ShaderLibrary.weaveJadeRipple(
                    .float2(origin),
                    .float(progress),
                    .float(safeTop),
                    .float(maxRadius),
                    .float3(accentRGB.x, accentRGB.y, accentRGB.z)
                )
                content.colorEffect(shader, isEnabled: true)
            } else {
                content
                    .overlay {
                        GeometryReader { proxy in
                            Canvas(rendersAsynchronously: false) { context, size in
                                let clipRect = CGRect(
                                    x: 0,
                                    y: safeTop,
                                    width: size.width,
                                    height: max(0, size.height - safeTop)
                                )
                                guard clipRect.height > 0 else { return }
                                context.clip(to: Path(clipRect))

                                let eased = 1.0 - pow(1.0 - min(max(progress, 0), 1), 2.4)
                                let radius = CGFloat(eased) * max(maxRadius, 1)
                                let ringDiameter = radius * 2
                                let ringRect = CGRect(
                                    x: origin.x - radius,
                                    y: origin.y - radius,
                                    width: ringDiameter,
                                    height: ringDiameter
                                )
                                let alpha = pow(1.0 - progress, 1.35) * 0.52
                                context.stroke(
                                    Path(ellipseIn: ringRect),
                                    with: .color(accentColor.opacity(alpha)),
                                    style: StrokeStyle(lineWidth: 20)
                                )
                                context.stroke(
                                    Path(ellipseIn: ringRect),
                                    with: .color(accentHighlight.opacity(alpha * 0.85)),
                                    style: StrokeStyle(lineWidth: 4)
                                )
                            }
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .blur(radius: 5)
                            .mask(alignment: .top) {
                                Rectangle().padding(.top, safeTop)
                            }
                        }
                        .clipShape(clipShape)
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
            }
        } else {
            content
        }
    }
}

/// Token-driven 120 Hz SwiftUI-animated wrapper around `WeaveJadeRippleModifier`.
/// Incrementing `token` launches a single native `withAnimation` sweep from `0.001 -> 1.0` with zero timers.
private struct WeaveTokenJadeRippleModifier<ClipShape: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    let clipShape: ClipShape
    let origin: CGPoint
    let token: UInt64
    let safeTop: CGFloat
    let maxRadius: CGFloat
    let accentColor: Color
    let accentHighlight: Color
    let accentRGB: SIMD3<Float>
    let reduceMotionOverride: Bool?

    @State private var animatedProgress: Double = 0

    func body(content: Content) -> some View {
        let reduced = reduceMotionOverride ?? envReduceMotion
        content
            .modifier(
                WeaveJadeRippleModifier(
                    in: clipShape,
                    origin: origin,
                    progress: animatedProgress,
                    safeTop: safeTop,
                    maxRadius: maxRadius,
                    accentColor: accentColor,
                    accentHighlight: accentHighlight,
                    accentRGB: accentRGB,
                    reduceMotion: reduced
                )
            )
            .onChange(of: token) { _, newToken in
                guard newToken > 0, JadeRippleSpec.isEnabled(reduceMotion: reduced) else {
                    animatedProgress = 0
                    return
                }
                animatedProgress = 0.002
                withAnimation(.linear(duration: JadeRippleSpec.duration)) {
                    animatedProgress = 1.0
                }
            }
            .onChange(of: reduced) { _, isReduced in
                if isReduced {
                    animatedProgress = 0
                }
            }
    }
}

extension View {
    public func weaveJadeRipple<ClipShape: Shape>(
        in clipShape: ClipShape,
        origin: CGPoint,
        progress: Double,
        safeTop: CGFloat,
        maxRadius: CGFloat,
        accentColor: Color = JadePalette.jade,
        accentHighlight: Color = JadePalette.highlight,
        accentRGB: SIMD3<Float> = SIMD3<Float>(0.404, 0.816, 0.694),
        reduceMotion: Bool? = nil
    ) -> some View {
        modifier(
            WeaveJadeRippleModifier(
                in: clipShape,
                origin: origin,
                progress: progress,
                safeTop: safeTop,
                maxRadius: maxRadius,
                accentColor: accentColor,
                accentHighlight: accentHighlight,
                accentRGB: accentRGB,
                reduceMotion: reduceMotion
            )
        )
    }

    /// Native 120 Hz token-driven Jade Ripple (zero polling timer, supports all 9 `JadeMaterial` tints).
    public func weaveAnimatedJadeRipple<ClipShape: Shape>(
        in clipShape: ClipShape,
        origin: CGPoint,
        token: UInt64,
        safeTop: CGFloat,
        maxRadius: CGFloat,
        accentColor: Color = JadePalette.jade,
        accentHighlight: Color = JadePalette.highlight,
        accentRGB: SIMD3<Float> = SIMD3<Float>(0.404, 0.816, 0.694),
        reduceMotion: Bool? = nil
    ) -> some View {
        modifier(
            WeaveTokenJadeRippleModifier(
                clipShape: clipShape,
                origin: origin,
                token: token,
                safeTop: safeTop,
                maxRadius: maxRadius,
                accentColor: accentColor,
                accentHighlight: accentHighlight,
                accentRGB: accentRGB,
                reduceMotionOverride: reduceMotion
            )
        )
    }
}

/// SIG-07 Subtle multi-jade edge progress glow indicating orthogonal running background tasks.
public struct WeaveProgressGlowView: View {
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    private let activeTasks: Int
    private let reduceMotionOverride: Bool?

    public init(activeTasks: Int, reduceMotion: Bool? = nil) {
        self.activeTasks = max(0, activeTasks)
        self.reduceMotionOverride = reduceMotion
    }

    public var body: some View {
        if activeTasks > 0 {
            let reduced = reduceMotionOverride ?? envReduceMotion
            let optics = IslandAccentOptics.resolve(for: accentMaterial)
            Capsule(style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            optics.body.opacity(0.08),
                            optics.crown.opacity(reduced ? 0.90 : 0.94),
                            optics.body.opacity(0.08)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 2)
                .shadow(
                    color: reduced ? .clear : optics.crown.opacity(0.65),
                    radius: reduced ? 0 : 4,
                    y: 0
                )
                .accessibilityHidden(true)
        }
    }
}
