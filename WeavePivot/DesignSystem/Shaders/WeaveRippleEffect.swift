import Foundation
import SwiftUI

/// SIG-04 Jade Ripple view modifier (ADR-018).
/// Uses `ShaderLibrary.weaveJadeRipple` whenever `default.metallib` is bundled, and falls back to
/// a GPU-composited SwiftUI radial celadon ring when Xcode's optional MetalToolchain is absent.
/// Both paths strictly protect `y < safeTop` (`#000000` hardware collar) and disable under Reduce Motion.
public struct WeaveJadeRippleModifier<ClipShape: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    private let clipShape: ClipShape
    private let origin: CGPoint
    private let progress: Double
    private let safeTop: CGFloat
    private let maxRadius: CGFloat
    private let reduceMotionOverride: Bool?

    public init(
        in clipShape: ClipShape,
        origin: CGPoint,
        progress: Double,
        safeTop: CGFloat,
        maxRadius: CGFloat,
        reduceMotion: Bool? = nil
    ) {
        self.clipShape = clipShape
        self.origin = origin
        self.progress = progress
        self.safeTop = JadeRippleSpec.collarProtectedY(safeAreaTop: safeTop)
        self.maxRadius = maxRadius
        self.reduceMotionOverride = reduceMotion
    }

    private static var hasDefaultMetalLibrary: Bool {
        Bundle.main.url(forResource: "default", withExtension: "metallib") != nil
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        let reduced = reduceMotionOverride ?? envReduceMotion
        if JadeRippleSpec.isEnabled(reduceMotion: reduced),
           progress > 0,
           progress < 1 {
            if Self.hasDefaultMetalLibrary {
                let shader = ShaderLibrary.weaveJadeRipple(
                    .float2(origin),
                    .float(progress),
                    .float(safeTop),
                    .float(maxRadius)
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

                                let radius = CGFloat(progress) * max(maxRadius, 1)
                                let ringDiameter = radius * 2
                                let ringRect = CGRect(
                                    x: origin.x - radius,
                                    y: origin.y - radius,
                                    width: ringDiameter,
                                    height: ringDiameter
                                )
                                let alpha = (1.0 - progress) * 0.55
                                context.stroke(
                                    Path(ellipseIn: ringRect),
                                    with: .color(WeaveColorToken.jadePrimary.color.opacity(alpha)),
                                    style: StrokeStyle(lineWidth: 22)
                                )
                                context.stroke(
                                    Path(ellipseIn: ringRect),
                                    with: .color(WeaveColorToken.jadeHover.color.opacity(alpha * 0.7)),
                                    style: StrokeStyle(lineWidth: 6)
                                )
                            }
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .blur(radius: 6)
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

extension View {
    public func weaveJadeRipple<ClipShape: Shape>(
        in clipShape: ClipShape,
        origin: CGPoint,
        progress: Double,
        safeTop: CGFloat,
        maxRadius: CGFloat,
        reduceMotion: Bool? = nil
    ) -> some View {
        modifier(
            WeaveJadeRippleModifier(
                in: clipShape,
                origin: origin,
                progress: progress,
                safeTop: safeTop,
                maxRadius: maxRadius,
                reduceMotion: reduceMotion
            )
        )
    }
}

/// SIG-07 Subtle celadon edge progress glow indicating orthogonal running background tasks.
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
            let accent = accentMaterial.spec.crown
            Capsule(style: .continuous)
                .fill(accent.opacity(reduced ? 0.85 : 0.82))
                .frame(height: 2)
                .shadow(
                    color: reduced ? .clear : accent.opacity(0.65),
                    radius: reduced ? 0 : 4,
                    y: 0
                )
                .accessibilityHidden(true)
        }
    }
}
