import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Public Control: JadeEclipseThemeToggle

/// Signature Circular Celadon-Jade Solar Eclipse Light ↔ Dark theme switch.
///
/// Clicking toggles immediately between Celadon Light and Obsidian Dark, passing the exact
/// screen-space click origin so `JadeWindowThemeTransitionCoordinator` launches its synchronized
/// golden-celadon corona wavefront reveal right from the orb.
///
/// Supports:
/// - True 120 Hz per-frame SwiftUI interpolation via nonisolated `JadeEclipseAnimatableScalar` bridges
///   (immune to Swift 6.2 SE-0470 `@MainActor Animatable` conformance rejection).
/// - Independent spring channels for `progress` (780 ms eclipse sweep), `hover` (110 ms), and `press` (150 ms).
/// - Interruptible rapid clicking with velocity-preserving mid-flight retargeting.
/// - Full system adaptation across `jadeSurfacePalette` (`.celadon` & `.obsidianGold`), all 10 `JadeMaterial`
///   accents, keyboard focus ring (`.jadeFocusRing`), `accessibilityReduceMotion`, `MotionRhythm.reduced`,
///   `accessibilityReduceTransparency`, `jadeForceOpaqueFallback`, and `colorSchemeContrast == .increased`.
public struct JadeEclipseThemeToggle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette

    /// Resolved dark state (`false = Celadon Light`, `true = Obsidian Dark`).
    public let isDark: Bool
    /// Visual sizing preset (`.compact` = `70 × 37 pt` matching `JadeIconGroup`, `.regular`, `.hero`).
    public let size: JadeEclipseToggleSize
    /// Localized accessibility label and tooltip title.
    public let title: String
    /// Localized accessibility value describing the active theme state.
    public let stateValue: String
    /// Tooltip placement edge (`nil` disables tooltip).
    public let tooltipPlacement: JadeTooltipPlacement?
    /// Invoked on activation with the new target `isDark` boolean and exact screen-space origin (if available).
    public let onToggle: (Bool, CGPoint?) -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @FocusState private var isFocused: Bool

    public init(
        isDark: Bool,
        size: JadeEclipseToggleSize = .compact,
        title: String,
        stateValue: String = "",
        tooltipPlacement: JadeTooltipPlacement? = .bottom,
        onToggle: @escaping (Bool, CGPoint?) -> Void
    ) {
        self.isDark = isDark
        self.size = size
        self.title = title
        self.stateValue = stateValue
        self.tooltipPlacement = tooltipPlacement
        self.onToggle = onToggle
    }

    public var body: some View {
        let dims = size.dimensions
        let flat = reduceTransparency || forceOpaqueFallback || colorSchemeContrast == .increased
        let targetProgress: CGFloat = isDark ? 1.0 : 0.0
        let targetHover: CGFloat = isHovered ? 1.0 : 0.0
        let targetPress: CGFloat = isPressed ? 1.0 : 0.0

        let progressAnimation = JadeMotion.resolveSpring(
            JadeMotion.Hero.eclipseToggleSpring,
            reduceMotion: reduceMotion
        )
        let hoverAnimation = JadeMotion.resolve(
            JadeMotion.Preset.hover.animation,
            reduceMotion: reduceMotion
        )
        let pressAnimation = JadeMotion.resolve(
            JadeMotion.Preset.interactive.animation,
            reduceMotion: reduceMotion
        )

        let button = Button {
            onToggle(!isDark, currentClickOriginInScreen())
        } label: {
            JadeEclipseAnimatableScalar(value: targetHover) { interpolatedHover in
                JadeEclipseAnimatableScalar(value: targetPress) { interpolatedPress in
                    JadeEclipseAnimatableScalar(value: targetProgress) { interpolatedProgress in
                        JadeEclipseToggleCanvas(
                            progress: interpolatedProgress,
                            hoverAmount: interpolatedHover,
                            pressAmount: interpolatedPress,
                            accent: accentMaterial,
                            surfacePalette: surfacePalette,
                            flat: flat,
                            size: dims
                        )
                    }
                    .animation(progressAnimation, value: targetProgress)
                }
                .animation(pressAnimation, value: targetPress)
            }
            .animation(hoverAnimation, value: targetHover)
            .contentShape(Capsule())
        }
        .buttonStyle(EclipsePressTrackingButtonStyle(isPressed: $isPressed))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 2)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
        .accessibilityLabel(title)
        .accessibilityValue(stateValue)
        .accessibilityAddTraits(.isButton)

        if let tooltipPlacement {
            button.jadeTooltip(title, placement: tooltipPlacement)
        } else {
            button
        }
    }

    private func currentClickOriginInScreen() -> CGPoint? {
        if let event = NSApp?.currentEvent,
           event.type == .leftMouseUp || event.type == .leftMouseDown {
            return NSEvent.mouseLocation
        }
        return nil
    }
}

private struct EclipsePressTrackingButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                isPressed = pressed
            }
    }
}

/// Plain-`CALayer` (`CALayer.contents`) live host for `JadeEclipseThemeToggle` that bypasses macOS 26
/// SwiftUI `Canvas` `RBLayer` triple-buffer VSync stalls (`RB::SharedSurfaceGroup::wait_for_allocations` ->
/// `-[CAContext waitForCommitId:timeout:]`, which otherwise blocks the main thread for 10–14 ms/frame
/// across the 1,030 ms `eclipseToggleSpring`) while keeping 100% pixel parity with `JadeEclipseToggleCanvas`.
public struct JadeIsolatedEclipseThemeToggle: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.jadeForceOpaqueFallback) private var forceOpaqueFallback
    @Environment(\.jadeAccentMaterial) private var accentMaterial
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.displayScale) private var displayScale

    public let isDark: Bool
    public let size: JadeEclipseToggleSize
    public let title: String
    public let stateValue: String
    public let tooltipPlacement: JadeTooltipPlacement?
    public let onToggle: (Bool, CGPoint?) -> Void

    @State private var isHovered = false
    @State private var isPressed = false
    @FocusState private var isFocused: Bool

    public init(
        isDark: Bool,
        size: JadeEclipseToggleSize = .compact,
        title: String,
        stateValue: String = "",
        tooltipPlacement: JadeTooltipPlacement? = .bottom,
        onToggle: @escaping (Bool, CGPoint?) -> Void
    ) {
        self.isDark = isDark
        self.size = size
        self.title = title
        self.stateValue = stateValue
        self.tooltipPlacement = tooltipPlacement
        self.onToggle = onToggle
    }

    public var body: some View {
        let dims = size.dimensions
        let flat = reduceTransparency || forceOpaqueFallback || colorSchemeContrast == .increased
        let targetProgress: CGFloat = isDark ? 1.0 : 0.0
        let targetHover: CGFloat = isHovered ? 1.0 : 0.0
        let targetPress: CGFloat = isPressed ? 1.0 : 0.0

        let progressAnimation = JadeMotion.resolveSpring(
            JadeMotion.Hero.eclipseToggleSpring,
            reduceMotion: reduceMotion
        )
        let hoverAnimation = JadeMotion.resolve(
            JadeMotion.Preset.hover.animation,
            reduceMotion: reduceMotion
        )
        let pressAnimation = JadeMotion.resolve(
            JadeMotion.Preset.interactive.animation,
            reduceMotion: reduceMotion
        )

        let button = Button {
            onToggle(!isDark, currentClickOriginInScreen())
        } label: {
            JadeEclipseAnimatableScalar(value: targetHover) { interpolatedHover in
                JadeEclipseAnimatableScalar(value: targetPress) { interpolatedPress in
                    JadeEclipseAnimatableScalar(value: targetProgress) { interpolatedProgress in
                        JadeEclipseCALayerCanvasRepresentable(
                            progress: interpolatedProgress,
                            hoverAmount: interpolatedHover,
                            pressAmount: interpolatedPress,
                            accent: accentMaterial,
                            surfacePalette: surfacePalette,
                            flat: flat,
                            size: dims,
                            displayScale: max(1.0, min(3.0, displayScale))
                        )
                        .frame(width: dims.width, height: dims.height)
                    }
                    .animation(progressAnimation, value: targetProgress)
                }
                .animation(pressAnimation, value: targetPress)
            }
            .animation(hoverAnimation, value: targetHover)
            .contentShape(Capsule())
        }
        .buttonStyle(EclipsePressTrackingButtonStyle(isPressed: $isPressed))
        .focused($isFocused)
        .jadeFocusRing(isFocused, in: Capsule(), outset: 2)
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isHovered)
        }
        .accessibilityLabel(title)
        .accessibilityValue(stateValue)
        .accessibilityAddTraits(.isButton)

        if let tooltipPlacement {
            button.jadeTooltip(title, placement: tooltipPlacement)
        } else {
            button
        }
    }

    private func currentClickOriginInScreen() -> CGPoint? {
        if let event = NSApp?.currentEvent,
           event.type == .leftMouseUp || event.type == .leftMouseDown {
            return NSEvent.mouseLocation
        }
        return nil
    }
}

private struct JadeEclipseCALayerCanvasRepresentable: NSViewRepresentable {
    let progress: CGFloat
    let hoverAmount: CGFloat
    let pressAmount: CGFloat
    let accent: JadeMaterial
    let surfacePalette: JadeSurfacePalette
    let flat: Bool
    let size: CGSize
    let displayScale: CGFloat

    @MainActor
    final class LayerCanvasView: NSView {
        private var renderer: ImageRenderer<JadeEclipseToggleCanvas>?
        private var lastKey: RenderKey?
        private var restingLightImage: (key: StyleKey, image: CGImage)?
        private var restingDarkImage: (key: StyleKey, image: CGImage)?

        struct StyleKey: Equatable {
            let accent: JadeMaterial
            let surfacePalette: JadeSurfacePalette
            let flat: Bool
            let widthTenths: Int
            let heightTenths: Int
            let scaleTenths: Int
        }

        struct RenderKey: Equatable {
            let progressMilli: Int
            let hoverMilli: Int
            let pressMilli: Int
            let style: StyleKey
        }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.contentsGravity = .resize
            layer?.masksToBounds = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func update(
            progress: CGFloat,
            hoverAmount: CGFloat,
            pressAmount: CGFloat,
            accent: JadeMaterial,
            surfacePalette: JadeSurfacePalette,
            flat: Bool,
            size: CGSize,
            displayScale: CGFloat
        ) {
            let resolvedScale = window?.backingScaleFactor ?? displayScale
            let styleKey = StyleKey(
                accent: accent,
                surfacePalette: surfacePalette,
                flat: flat,
                widthTenths: Int((size.width * 10).rounded()),
                heightTenths: Int((size.height * 10).rounded()),
                scaleTenths: Int((resolvedScale * 10).rounded())
            )
            let renderKey = RenderKey(
                progressMilli: Int((progress * 1000).rounded()),
                hoverMilli: Int((hoverAmount * 500).rounded()),
                pressMilli: Int((pressAmount * 500).rounded()),
                style: styleKey
            )
            guard renderKey != lastKey else { return }
            lastKey = renderKey

            if renderKey.hoverMilli == 0 && renderKey.pressMilli == 0 {
                if renderKey.progressMilli == 0,
                   let cached = restingLightImage, cached.key == styleKey {
                    applyContents(cached.image, scale: resolvedScale)
                    return
                }
                if renderKey.progressMilli == 1000,
                   let cached = restingDarkImage, cached.key == styleKey {
                    applyContents(cached.image, scale: resolvedScale)
                    return
                }
            }

            let canvas = JadeEclipseToggleCanvas(
                progress: progress,
                hoverAmount: hoverAmount,
                pressAmount: pressAmount,
                accent: accent,
                surfacePalette: surfacePalette,
                flat: flat,
                size: size
            )
            let activeRenderer: ImageRenderer<JadeEclipseToggleCanvas>
            if let existing = renderer {
                existing.content = canvas
                activeRenderer = existing
            } else {
                let created = ImageRenderer(content: canvas)
                renderer = created
                activeRenderer = created
            }
            if abs(activeRenderer.scale - resolvedScale) > 0.01 {
                activeRenderer.scale = resolvedScale
            }
            guard let cgImage = activeRenderer.cgImage else { return }
            if renderKey.hoverMilli == 0 && renderKey.pressMilli == 0 {
                if renderKey.progressMilli == 0 {
                    restingLightImage = (styleKey, cgImage)
                } else if renderKey.progressMilli == 1000 {
                    restingDarkImage = (styleKey, cgImage)
                }
            }
            applyContents(cgImage, scale: resolvedScale)
        }

        private func applyContents(_ image: CGImage, scale: CGFloat) {
            guard let layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if abs(layer.contentsScale - scale) > 0.01 {
                layer.contentsScale = scale
            }
            layer.contents = image
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> LayerCanvasView {
        let view = LayerCanvasView(frame: CGRect(origin: .zero, size: size))
        view.update(
            progress: progress,
            hoverAmount: hoverAmount,
            pressAmount: pressAmount,
            accent: accent,
            surfacePalette: surfacePalette,
            flat: flat,
            size: size,
            displayScale: displayScale
        )
        return view
    }

    func updateNSView(_ nsView: LayerCanvasView, context: Context) {
        nsView.update(
            progress: progress,
            hoverAmount: hoverAmount,
            pressAmount: pressAmount,
            accent: accent,
            surfacePalette: surfacePalette,
            flat: flat,
            size: size,
            displayScale: displayScale
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LayerCanvasView, context: Context) -> CGSize? {
        size
    }
}
