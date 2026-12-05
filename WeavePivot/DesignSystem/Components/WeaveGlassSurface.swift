#if DEBUG || WEAVE_DEV_UI
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Layer 1 Liquid Glass surface modifier enforcing ADR-015 & DESIGN_SYSTEM.md section 3:
/// - Standard mode: native macOS 26 `.glassEffect(_:in:)` with subtle Celadon tint (`color.jade.glassTint`).
/// - Reduce Transparency / Increase Contrast: degrades cleanly to solid `color.surface.panelSubtle` + 1pt `color.border.soft`
///   without forcing high-contrast text/surface values when only Reduce Transparency is enabled.
public struct WeaveGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    private let shape: S
    private let tinted: Bool
    private let interactive: Bool

    public init(shape: S, tinted: Bool = true, interactive: Bool = false) {
        self.shape = shape
        self.tinted = tinted
        self.interactive = interactive
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        let shouldDegrade = reduceTransparency || colorSchemeContrast == .increased
        if shouldDegrade {
            content
                .background(WeaveColorToken.surfacePanelSubtle.color, in: shape)
                .overlay {
                    shape.strokeBorder(WeaveColorToken.borderSoft.color, lineWidth: 1)
                }
        } else {
            let base = Glass.regular
            let tintedGlass = tinted ? base.tint(WeaveColorToken.jadeGlassTint.color) : base
            let finalGlass = interactive ? tintedGlass.interactive() : tintedGlass
            content.glassEffect(finalGlass, in: shape)
        }
    }
}

extension View {
    public func weaveGlassSurface<S: InsettableShape>(
        in shape: S,
        tinted: Bool = true,
        interactive: Bool = false
    ) -> some View {
        modifier(WeaveGlassSurfaceModifier(shape: shape, tinted: tinted, interactive: interactive))
    }
}

/// Layer 1 shared optical pass container (`GlassEffectContainer`, DESIGN_SYSTEM.md section 3.2).
public struct WeaveGlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    public init(
        spacing: CGFloat = CGFloat(WeaveSpacing.sm.rawValue),
        @ViewBuilder content: () -> Content
    ) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        GlassEffectContainer(spacing: spacing) {
            content
        }
    }
}

/// Layer 2 high-density content surface modifier (never glass-on-glass, ADR-015)
/// with subtle layered elevation shadows in Light mode and top specular hairline in Dark mode.
public struct WeaveSolidCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let cornerRadius: CGFloat
    private let selected: Bool
    private let isHovered: Bool
    private let surface: WeaveColorToken

    public init(
        cornerRadius: CGFloat = CGFloat(WeaveRadius.md.value),
        selected: Bool = false,
        isHovered: Bool = false,
        surface: WeaveColorToken = .surfaceCard
    ) {
        self.cornerRadius = cornerRadius
        self.selected = selected
        self.isHovered = isHovered
        self.surface = surface
    }

    public func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let borderColor: Color = if selected {
            WeaveColorToken.borderJadeFocus.color
        } else if isHovered {
            WeaveColorToken.jadePrimary.color.opacity(0.45)
        } else {
            WeaveColorToken.borderSoft.color
        }
        let shadowAlpha: Double = if colorScheme == .dark {
            isHovered ? 0.24 : 0.14
        } else {
            isHovered ? 0.08 : 0.035
        }
        content
            .background(surface.color, in: shape)
            .overlay {
                if colorScheme == .dark {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isHovered ? 0.12 : 0.06),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                }
            }
            .overlay(
                shape.strokeBorder(borderColor, lineWidth: selected ? 2 : 1)
            )
            .shadow(
                color: Color.black.opacity(shadowAlpha),
                radius: isHovered ? 12 : 5,
                x: 0,
                y: isHovered ? 4 : 1.5
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: selected)
    }
}

extension View {
    public func weaveSolidCard(
        radius: WeaveRadius = .md,
        selected: Bool = false,
        isHovered: Bool = false,
        surface: WeaveColorToken = .surfaceCard
    ) -> some View {
        modifier(
            WeaveSolidCardModifier(
                cornerRadius: CGFloat(radius.value),
                selected: selected,
                isHovered: isHovered,
                surface: surface
            )
        )
    }
}
#endif
