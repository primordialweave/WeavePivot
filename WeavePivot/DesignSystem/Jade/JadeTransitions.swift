import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Direction-Aware Y-Axis Shared-Axis + Fade-Through Spec

/// Pure geometry and timing constants for direction-aware Y-Axis Shared-Axis + Fade-Through
/// page transitions (`ShellHubView` & `SettingsShellView`).
/// Strictly compositor-only properties (`transform`, `opacity`) to preserve 120 Hz ProMotion budgets.
public enum JadeSharedAxisSpec {
    /// Incoming vertical travel (`pt`), aligned with sidebar navigation direction (`10–14 pt` spec).
    public static let incomingOffset: CGFloat = 13
    /// Outgoing vertical travel (`pt`), slightly shorter for crisp asymmetric exit.
    public static let outgoingOffset: CGFloat = 10
    /// Subtle incoming scale recess (`0.985 -> 1.0`) for spatial depth without layout shift.
    public static let incomingScale: CGFloat = 0.985
    /// Brief Fade-Through stagger (`30 ms`) so the outgoing pane drops past half-opacity before
    /// the incoming pane rises, avoiding muddy double-exposure ghosting on dense workspaces.
    public static let enterDelay: TimeInterval = 0.030

    /// Returns `+1` when navigating downward (`newIndex >= oldIndex`) and `-1` when navigating upward.
    public static func direction(from oldIndex: Int?, to newIndex: Int?) -> Int {
        guard let oldIndex, let newIndex else { return 1 }
        return newIndex >= oldIndex ? 1 : -1
    }
}

/// WWDC24 `Transition` implementing asymmetric direction-aware Y-Axis Shared-Axis + Fade-Through.
/// Animates strictly on compositor-only properties (`opacity`, `scaleEffect`, `offset`).
public struct JadeSharedAxisPageTransition: Transition {
    public enum Role: Sendable {
        case symmetric
        case insertion
        case removal
    }

    public let direction: Int
    public let role: Role
    public let incomingOffset: CGFloat
    public let outgoingOffset: CGFloat
    public let incomingScale: CGFloat

    public init(
        direction: Int,
        role: Role = .symmetric,
        incomingOffset: CGFloat = JadeSharedAxisSpec.incomingOffset,
        outgoingOffset: CGFloat = JadeSharedAxisSpec.outgoingOffset,
        incomingScale: CGFloat = JadeSharedAxisSpec.incomingScale
    ) {
        self.direction = direction >= 0 ? 1 : -1
        self.role = role
        self.incomingOffset = incomingOffset
        self.outgoingOffset = outgoingOffset
        self.incomingScale = incomingScale
    }

    public func body(content: Content, phase: TransitionPhase) -> some View {
        let dir = CGFloat(direction)
        let yOffset: CGFloat
        let scale: CGFloat
        switch (role, phase) {
        case (_, .identity):
            yOffset = 0
            scale = 1.0
        case (.removal, _), (.symmetric, .didDisappear):
            yOffset = -dir * outgoingOffset
            scale = 1.0
        case (.insertion, _), (.symmetric, .willAppear):
            yOffset = dir * incomingOffset
            scale = incomingScale
        }
        return content
            .opacity(phase.isIdentity ? 1.0 : 0.0)
            .scaleEffect(scale, anchor: .center)
            .offset(y: yOffset)
    }
}

public extension AnyTransition {
    /// Asymmetric direction-aware Y-Axis Shared-Axis + Fade-Through transition.
    /// Collapses cleanly to `.identity` when `reduceMotion` is active or rhythm is `.reduced`.
    @MainActor
    static func jadeSharedAxis(
        direction: Int,
        rhythm: MotionRhythm? = nil,
        reduceMotion: Bool
    ) -> AnyTransition {
        let enterBase = JadeMotion.resolve(
            JadeMotion.pageEnter,
            reduceMotion: reduceMotion,
            rhythm: rhythm
        )
        let exitAnim = JadeMotion.resolve(
            JadeMotion.pageExit,
            reduceMotion: reduceMotion,
            rhythm: rhythm
        )
        guard let enterBase, let exitAnim else {
            return .identity
        }
        let activeRhythm = rhythm ?? JadeMotion.currentRhythm
        let scaledDelay = JadeSharedAxisSpec.enterDelay * activeRhythm.durationScale
        let insertion = AnyTransition(
            JadeSharedAxisPageTransition(direction: direction, role: .insertion)
        ).animation(enterBase.delay(scaledDelay))
        let removal = AnyTransition(
            JadeSharedAxisPageTransition(direction: direction, role: .removal)
        ).animation(exitAnim)
        return .asymmetric(insertion: insertion, removal: removal)
    }
}

// MARK: - Origin-Anchored Snapshot Theme Transition Geometry

/// Pure coordinate and radius math for Origin-Anchored Circular Reveal theme transitions.
public enum JadeThemeTransitionGeometry {
    /// Default radial feather width (`pt`) along the circular wavefront so the transition edge
    /// reads as soft celadon glass rather than a hard aliased cut.
    public static let defaultFeatherWidth: CGFloat = 68

    /// Maximum screen distance outside a window frame still considered anchored to that window
    /// (e.g., clicking a row inside a popover extending slightly past the window edge).
    public static let maxAnchoredMargin: CGFloat = 140

    /// Distance from `origin` to the farthest corner of `size` (`hypot`).
    public static func maxCornerRadius(from origin: CGPoint, in size: CGSize) -> CGFloat {
        let width = max(0, size.width)
        let height = max(0, size.height)
        let dx = max(origin.x, width - origin.x)
        let dy = max(origin.y, height - origin.y)
        return hypot(dx, dy)
    }

    /// Maps an optional AppKit screen coordinate (bottom-left origin) into local SwiftUI top-left
    /// coordinates inside `contentBounds`. Falls back to upper-center when triggered non-spatially
    /// (keyboard shortcut, System Dark Mode change, or click far outside the window).
    public static func resolveLocalOrigin(
        screenOrigin: CGPoint?,
        windowFrame: CGRect,
        contentBounds: CGRect,
        isFlipped: Bool
    ) -> CGPoint {
        let width = max(1, contentBounds.width)
        let height = max(1, contentBounds.height)
        let fallback = CGPoint(x: width * 0.5, y: min(44, height * 0.18))

        guard let screenOrigin, windowFrame.width > 0, windowFrame.height > 0 else {
            return fallback
        }

        let expanded = windowFrame.insetBy(dx: -maxAnchoredMargin, dy: -maxAnchoredMargin)
        guard expanded.contains(screenOrigin) else {
            return fallback
        }

        let localX = screenOrigin.x - windowFrame.minX
        let localAppKitY = screenOrigin.y - windowFrame.minY
        let swiftUIY = isFlipped ? localAppKitY : (height - localAppKitY)

        return CGPoint(
            x: min(max(localX, 0), width),
            y: min(max(swiftUIY, 0), height)
        )
    }
}

// MARK: - Zero-Snapshot CoreAnimation GPU Eclipse Wavefront Palette & Paths

/// Pure GPU vector geometry and direction-aware Solar Eclipse palette for Origin-Anchored
/// Circular Reveal theme transitions.
/// Eliminates synchronous CPU `NSView.cacheDisplay` (1,800+ ms on macOS 26 Liquid Glass),
/// eliminates upscaled bitmap pixelation, and runs 100% on WindowServer GPU at 120 Hz.
@MainActor
private enum JadeThemeEclipseWavefront {
    /// Starting aperture radius (`18 pt`, `36 pt` diameter) matching `JadeEclipseThemeToggle`'s
    /// circular orb so the wavefront visibly blooms directly out of the switch while leaving the
    /// morphing Sun/Moon orb uncovered from Frame 0.
    static let initialApertureRadius: CGFloat = 18

    /// Constant optical stroke widths (`pt`) for the three concentric GPU vector corona layers
    /// (zero offscreen Gaussian shadow blur; crisp at every radius on Retina 2×/3×).
    static let outerHaloWidth: CGFloat = 34
    static let midGlowWidth: CGFloat = 11
    static let coreFilamentStartWidth: CGFloat = 3.0
    static let coreFilamentEndWidth: CGFloat = 1.8

    struct CoronaPalette {
        let outerHalo: CGColor
        let midGlow: CGColor
        let coreFilament: CGColor
    }

    static func atmosphericVeilColor(isDark: Bool) -> CGColor {
        if isDark {
            return NSColor(srgbRed: 0.042, green: 0.082, blue: 0.074, alpha: 1.0).cgColor
        } else {
            return NSColor(srgbRed: 0.928, green: 0.978, blue: 0.958, alpha: 1.0).cgColor
        }
    }

    /// Atmospheric gradient stops for the retreating previous-theme veil.
    /// - When a pre-decoded `prevBackdropCGImage` is present, applies a subtle translucent
    ///   celadon/obsidian glaze so the retreating mood stays unmistakable without obscuring texture.
    /// - When no backdrop image is present (`.pureGradient`), supplies a rich full-opacity gradient
    ///   matching `JadeWallpaper`'s pure celadon/obsidian canvas.
    static func atmosphericVeilGradientColors(
        previousIsDark: Bool,
        hasBackdropImage: Bool
    ) -> [CGColor] {
        let alpha: CGFloat = hasBackdropImage ? 0.30 : 1.0
        if previousIsDark {
            return [
                NSColor(srgbRed: 0.032, green: 0.068, blue: 0.062, alpha: alpha).cgColor,
                NSColor(srgbRed: 0.048, green: 0.098, blue: 0.088, alpha: alpha).cgColor,
                NSColor(srgbRed: 0.022, green: 0.046, blue: 0.042, alpha: alpha).cgColor,
            ]
        } else {
            return [
                NSColor(srgbRed: 0.956, green: 0.992, blue: 0.978, alpha: alpha).cgColor,
                NSColor(srgbRed: 0.896, green: 0.964, blue: 0.936, alpha: alpha).cgColor,
                NSColor(srgbRed: 0.842, green: 0.942, blue: 0.902, alpha: alpha).cgColor,
            ]
        }
    }

    /// Direction-aware Solar Eclipse corona colors harmonized with the active `JadeMaterial`:
    /// - `goingDark == true` (Light -> Dark, 日食降临): warm solar-amber & ivory-gold eclipse corona
    ///   rimmed by accent-tinted celadon penumbra.
    /// - `goingDark == false` (Dark -> Light, 晨曦复圆): luminous imperial-jade & pearl-ivory dawn ring.
    static func coronaPalette(for material: JadeMaterial, goingDark: Bool) -> CoronaPalette {
        let accentRGB = IslandAccentOptics.resolve(for: material).shaderRGB
        let ar = CGFloat(accentRGB.x)
        let ag = CGFloat(accentRGB.y)
        let ab = CGFloat(accentRGB.z)

        if goingDark {
            let isGold = (material == .obsidianGold)
            let outer = NSColor(
                srgbRed: isGold ? 0.922 : min(1.0, ar * 0.45 + 0.55 * 0.88),
                green: isGold ? 0.784 : min(1.0, ag * 0.48 + 0.52 * 0.78),
                blue: isGold ? 0.494 : min(1.0, ab * 0.48 + 0.52 * 0.56),
                alpha: 1.0
            ).cgColor
            let mid = NSColor(
                srgbRed: isGold ? 0.985 : 1.000,
                green: isGold ? 0.855 : 0.835,
                blue: isGold ? 0.565 : 0.465,
                alpha: 1.0
            ).cgColor
            let core = NSColor(
                srgbRed: 1.000,
                green: 0.968,
                blue: 0.855,
                alpha: 1.0
            ).cgColor
            return CoronaPalette(outerHalo: outer, midGlow: mid, coreFilament: core)
        } else {
            let outer = NSColor(
                srgbRed: min(1.0, ar * 0.58 + 0.42 * 0.62),
                green: min(1.0, ag * 0.58 + 0.42 * 0.94),
                blue: min(1.0, ab * 0.58 + 0.42 * 0.84),
                alpha: 1.0
            ).cgColor
            let mid = NSColor(
                srgbRed: min(1.0, ar * 0.35 + 0.65 * 0.72),
                green: min(1.0, ag * 0.35 + 0.65 * 0.98),
                blue: min(1.0, ab * 0.35 + 0.65 * 0.90),
                alpha: 1.0
            ).cgColor
            let core = NSColor(
                srgbRed: 0.975,
                green: 1.000,
                blue: 0.988,
                alpha: 1.0
            ).cgColor
            return CoronaPalette(outerHalo: outer, midGlow: mid, coreFilament: core)
        }
    }

    /// Exact vector circle path in non-flipped CoreAnimation coordinates (`y = 0` at bottom).
    static func circlePath(center: CGPoint, radius: CGFloat) -> CGPath {
        let r = max(0.5, radius)
        return CGPath(
            ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2),
            transform: nil
        )
    }

    /// Even-odd vector cutout path (outer bounds rect + inner circular reveal hole).
    /// Because every invocation emits the exact same subpath & control-point topology, CoreAnimation
    /// interpolates between `startRadius` and `endRadius` as a mathematically exact circle at 120 Hz.
    static func evenOddMaskPath(bounds: CGRect, center: CGPoint, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        // Oversize outer rect by 2 pt so Retina edge anti-aliasing never leaks a 1 px hairline.
        path.addRect(bounds.insetBy(dx: -2, dy: -2))
        let r = max(0.5, radius)
        path.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
        return path
    }
}

/// Zero-overhead pure `CALayer` veil mounted directly on a window's `contentView.layer`.
/// Uses native non-flipped macOS CoreAnimation coordinates across every sublayer (`veilLayer`,
/// `maskLayer`, and concentric vector corona `CAShapeLayer`s) so `CGImage` backdrops remain
/// right-side-up and the circular reveal cutout + luminous corona rings stay sub-pixel locked.
/// Bypasses AppKit `NSHostingView.addSubview`/`removeFromSuperview` completely so theme toggles
/// never trigger synchronous AppKit view-hierarchy invalidation or hit-test interference.
private final class ThemeVeilLayerBundle {
    let containerLayer = CALayer()
    let veilLayer = CALayer()
    let veilGradientLayer = CAGradientLayer()
    var maskLayer: CAShapeLayer?
    var outerHaloLayer: CAShapeLayer?
    var midGlowLayer: CAShapeLayer?
    var coreFilamentLayer: CAShapeLayer?

    init(bounds: CGRect, backingScale: CGFloat) {
        let scale = max(1.0, backingScale)
        containerLayer.frame = bounds
        containerLayer.backgroundColor = NSColor.clear.cgColor
        containerLayer.masksToBounds = true
        containerLayer.zPosition = 10_000
        containerLayer.contentsScale = scale
        containerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

        veilLayer.frame = CGRect(origin: .zero, size: bounds.size)
        veilLayer.contentsGravity = .resizeAspectFill
        veilLayer.masksToBounds = true
        veilLayer.contentsScale = scale
        veilLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

        // Native non-flipped CoreAnimation gradient: top (y = 1) -> bottom (y = 0).
        veilGradientLayer.frame = CGRect(origin: .zero, size: bounds.size)
        veilGradientLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        veilGradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        veilGradientLayer.locations = [0.0, 0.48, 1.0]
        veilGradientLayer.contentsScale = scale
        veilGradientLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        veilLayer.addSublayer(veilGradientLayer)

        containerLayer.addSublayer(veilLayer)
    }

    func tearDown() {
        maskLayer?.removeAllAnimations()
        outerHaloLayer?.removeAllAnimations()
        midGlowLayer?.removeAllAnimations()
        coreFilamentLayer?.removeAllAnimations()
        veilGradientLayer.removeAllAnimations()
        veilLayer.removeAllAnimations()
        containerLayer.removeAllAnimations()
        containerLayer.removeFromSuperlayer()
    }
}

// MARK: - Window Theme Transition Coordinator

/// Coordinates Zero-Snapshot GPU-only Origin-Anchored Theme Transitions (vector Solar Eclipse
/// `Circular Reveal` with concentric luminous celadon-gold wavefront rings on the active window,
/// lightweight atmospheric `Crossfade` on secondary windows).
/// Runs 100% on CoreAnimation's Render Server (`CABasicAnimation` / `CAKeyframeAnimation`) with
/// 0.0 ms main-thread per-frame cost, monotonic `generation` tokens for redirectable interruption,
/// and immediate Mist / `Reduce Motion` teardown.
@MainActor
public final class JadeWindowThemeTransitionCoordinator {
    public struct TransitionToken {
        fileprivate let entries: [PreparedEntry]
    }

    fileprivate enum Mode {
        case circularReveal(
            bounds: CGRect,
            topLeftOrigin: CGPoint,
            layerOrigin: CGPoint,
            initialRadius: CGFloat,
            endRadius: CGFloat
        )
        case crossfade
    }

    fileprivate struct PreparedEntry {
        let windowID: ObjectIdentifier
        let generation: UInt64
        let mode: Mode
        let rhythm: MotionRhythm
    }

    private struct ActiveWindowTransition {
        let generation: UInt64
        let topLeftOrigin: CGPoint?
        let layers: ThemeVeilLayerBundle
        var cleanupTask: Task<Void, Never>?
    }

    private var activeTransitions: [ObjectIdentifier: ActiveWindowTransition] = [:]
    private var nextGeneration: UInt64 = 0

    public init() {}

    isolated deinit {
        cancelAllImmediately()
    }

    /// Number of windows currently hosting an active theme veil overlay (used by unit tests).
    public var activeTransitionCount: Int {
        activeTransitions.count
    }

    /// Latest monotonic generation issued for `window`, if a transition is currently active.
    public func activeGeneration(for window: NSWindow) -> UInt64? {
        activeTransitions[ObjectIdentifier(window)]?.generation
    }

    /// Resolved top-left (`y = 0` at window top) reveal origin for `window`, if an origin-anchored
    /// circular reveal is active (used by unit tests to verify coordinate-space parity).
    public func activeOrigin(for window: NSWindow) -> CGPoint? {
        activeTransitions[ObjectIdentifier(window)]?.topLeftOrigin
    }

    /// Mounts a zero-snapshot GPU atmospheric veil carrying the **previous** theme's backdrop/palette
    /// immediately before `NSApp?.appearance` flips (sub-millisecond cost; zero `cacheDisplay`).
    public func prepareTransition(
        windows: [NSWindow],
        primaryWindow: NSWindow?,
        screenOrigin: CGPoint?,
        accentMaterial: JadeMaterial,
        rhythm: MotionRhythm,
        reduceMotion: Bool,
        previousIsDark: Bool? = nil,
        previousBackdrop: WindowBackdropStyle? = nil
    ) -> TransitionToken? {
        guard !reduceMotion, rhythm != .reduced else {
            cancelAllImmediately()
            return nil
        }

        let uniqueWindows = deduplicatedWindows(windows)
        guard !uniqueWindows.isEmpty else { return nil }

        let prevDark = previousIsDark ?? (JadeAppearanceRuntime.shared.resolvedColorScheme == .dark)
        let goingDark = !prevDark
        let prevBackdrop = previousBackdrop ?? JadeAppearanceRuntime.shared.preferences.backdropStyle
        let prevBackdropCGImage: CGImage? = prevBackdrop.assetName(isDark: prevDark).flatMap {
            JadeWallpaper.cachedBackdropCGImage(named: $0)
        }
        let veilBaseColor = JadeThemeEclipseWavefront.atmosphericVeilColor(isDark: prevDark)
        let veilGradientColors = JadeThemeEclipseWavefront.atmosphericVeilGradientColors(
            previousIsDark: prevDark,
            hasBackdropImage: prevBackdropCGImage != nil
        )
        let coronaPalette = JadeThemeEclipseWavefront.coronaPalette(
            for: accentMaterial,
            goingDark: goingDark
        )
        let primaryID = primaryWindow.map(ObjectIdentifier.init)
        var prepared: [PreparedEntry] = []

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        for window in uniqueWindows {
            let windowID = ObjectIdentifier(window)
            // Redirectable Interruption: synchronously clear any prior in-flight veil on this window
            // so rapid Light <-> Dark clicks never stack layers.
            cancelTransition(for: windowID)

            guard let contentView = window.contentView,
                  contentView.bounds.width >= 1,
                  contentView.bounds.height >= 1 else {
                continue
            }
            contentView.wantsLayer = true
            guard let hostLayer = contentView.layer else {
                continue
            }

            nextGeneration &+= 1
            let generation = nextGeneration

            let isPrimary = (primaryID != nil && windowID == primaryID)
                || (primaryID == nil && window === uniqueWindows.first)

            let backingScale = window.backingScaleFactor > 0
                ? window.backingScaleFactor
                : (NSScreen.main?.backingScaleFactor ?? 2.0)
            let layerBounds = CGRect(origin: .zero, size: hostLayer.bounds.size)
            let layers = ThemeVeilLayerBundle(bounds: hostLayer.bounds, backingScale: backingScale)
            layers.veilLayer.backgroundColor = veilBaseColor
            layers.veilGradientLayer.colors = veilGradientColors
            if let prevBackdropCGImage {
                layers.veilLayer.contents = prevBackdropCGImage
            }

            let mode: Mode
            let recordedTopLeftOrigin: CGPoint?
            if isPrimary {
                // AppKit `screenOrigin` & `window.frame` are bottom-left; pass `isFlipped: false`
                // to obtain canonical top-left coordinates (`y = 0` at top), then convert explicitly
                // into CoreAnimation's native non-flipped layer space (`y = height - topLeftY`).
                let topLeftOrigin = JadeThemeTransitionGeometry.resolveLocalOrigin(
                    screenOrigin: screenOrigin,
                    windowFrame: window.frame,
                    contentBounds: contentView.bounds,
                    isFlipped: false
                )
                let layerOrigin = CGPoint(
                    x: topLeftOrigin.x,
                    y: max(0, min(layerBounds.height, layerBounds.height - topLeftOrigin.y))
                )
                let maxRadius = max(
                    32,
                    JadeThemeTransitionGeometry.maxCornerRadius(from: topLeftOrigin, in: layerBounds.size)
                )
                let initialRadius = min(
                    JadeThemeEclipseWavefront.initialApertureRadius,
                    maxRadius * 0.25
                )
                let endRadius = maxRadius * 1.12

                let maskLayer = CAShapeLayer()
                maskLayer.frame = layerBounds
                maskLayer.contentsScale = backingScale
                maskLayer.fillRule = .evenOdd
                maskLayer.fillColor = NSColor.black.cgColor
                maskLayer.path = JadeThemeEclipseWavefront.evenOddMaskPath(
                    bounds: layerBounds,
                    center: layerOrigin,
                    radius: initialRadius
                )
                layers.veilLayer.opacity = 0.92
                layers.veilLayer.mask = maskLayer
                layers.maskLayer = maskLayer

                let startCircle = JadeThemeEclipseWavefront.circlePath(
                    center: layerOrigin,
                    radius: initialRadius
                )
                let outerHalo = makeCoronaRingLayer(
                    frame: layerBounds,
                    backingScale: backingScale,
                    path: startCircle,
                    strokeColor: coronaPalette.outerHalo,
                    lineWidth: JadeThemeEclipseWavefront.outerHaloWidth
                )
                let midGlow = makeCoronaRingLayer(
                    frame: layerBounds,
                    backingScale: backingScale,
                    path: startCircle,
                    strokeColor: coronaPalette.midGlow,
                    lineWidth: JadeThemeEclipseWavefront.midGlowWidth
                )
                let coreFilament = makeCoronaRingLayer(
                    frame: layerBounds,
                    backingScale: backingScale,
                    path: startCircle,
                    strokeColor: coronaPalette.coreFilament,
                    lineWidth: JadeThemeEclipseWavefront.coreFilamentStartWidth
                )
                layers.containerLayer.addSublayer(outerHalo)
                layers.containerLayer.addSublayer(midGlow)
                layers.containerLayer.addSublayer(coreFilament)
                layers.outerHaloLayer = outerHalo
                layers.midGlowLayer = midGlow
                layers.coreFilamentLayer = coreFilament

                recordedTopLeftOrigin = topLeftOrigin
                mode = .circularReveal(
                    bounds: layerBounds,
                    topLeftOrigin: topLeftOrigin,
                    layerOrigin: layerOrigin,
                    initialRadius: initialRadius,
                    endRadius: endRadius
                )
            } else {
                layers.veilLayer.opacity = 0.78
                recordedTopLeftOrigin = nil
                mode = .crossfade
            }

            hostLayer.addSublayer(layers.containerLayer)

            activeTransitions[windowID] = ActiveWindowTransition(
                generation: generation,
                topLeftOrigin: recordedTopLeftOrigin,
                layers: layers,
                cleanupTask: nil
            )
            prepared.append(
                PreparedEntry(
                    windowID: windowID,
                    generation: generation,
                    mode: mode,
                    rhythm: rhythm
                )
            )
        }

        if !prepared.isEmpty {
            let maxPrepareDuration = prepared.reduce(0.24) { acc, entry in
                let base: Double = switch entry.mode {
                case .circularReveal:
                    max(0.24, JadeMotion.Hero.themeRevealSpring.duration * entry.rhythm.durationScale)
                case .crossfade:
                    max(0.18, JadeMotion.Hero.themeCrossfadeSpring.duration * entry.rhythm.durationScale)
                }
                return max(acc, base)
            }
            JadeTransitionActivity.shared.markTransition(duration: maxPrepareDuration + 0.06)
        }
        return prepared.isEmpty ? nil : TransitionToken(entries: prepared)
    }

    /// Launches the pure WindowServer GPU Solar Eclipse sweep in the exact same frame as the
    /// committed appearance flip (0.0 ms per-frame CPU overhead).
    public func commitTransition(_ token: TransitionToken?) {
        guard let token else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var maxCommittedDurationSeconds: TimeInterval = 0

        for entry in token.entries {
            guard var active = activeTransitions[entry.windowID],
                  active.generation == entry.generation else {
                continue
            }
            let layers = active.layers

            let cleanupDelayMs: Int
            switch entry.mode {
            case .circularReveal(let bounds, _, let layerOrigin, let initialRadius, let endRadius):
                let revealDuration = max(
                    0.24,
                    JadeMotion.Hero.themeRevealSpring.duration * entry.rhythm.durationScale
                )
                // Smooth S-curve synced with `eclipseToggleSpring`: nucleates clearly around the
                // toggle orb (0–120 ms), sweeps silkily through center totality (120–480 ms),
                // then glides effortlessly past the far corner as the orb docks (480–680 ms).
                let sweepTiming = CAMediaTimingFunction(controlPoints: 0.36, 0.02, 0.16, 1.0)

                if let maskLayer = layers.maskLayer {
                    let startMaskPath = JadeThemeEclipseWavefront.evenOddMaskPath(
                        bounds: bounds,
                        center: layerOrigin,
                        radius: initialRadius
                    )
                    let endMaskPath = JadeThemeEclipseWavefront.evenOddMaskPath(
                        bounds: bounds,
                        center: layerOrigin,
                        radius: endRadius
                    )
                    let maskPathAnim = CABasicAnimation(keyPath: "path")
                    maskPathAnim.fromValue = startMaskPath
                    maskPathAnim.toValue = endMaskPath
                    maskPathAnim.duration = revealDuration
                    maskPathAnim.timingFunction = sweepTiming
                    maskPathAnim.fillMode = .forwards
                    maskPathAnim.isRemovedOnCompletion = false
                    maskLayer.path = endMaskPath
                    maskLayer.add(maskPathAnim, forKey: "weave.theme.maskPath")
                }

                // Keep the retreating previous-theme veil crisp through the sweep (0% -> 76%),
                // then feather smoothly to 0 as the wavefront clears the farthest corner.
                let veilOpacity = CAKeyframeAnimation(keyPath: "opacity")
                let startOpacity = layers.veilLayer.opacity
                veilOpacity.values = [startOpacity, startOpacity, startOpacity * 0.92, 0.0]
                veilOpacity.keyTimes = [0.0, 0.56, 0.78, 1.0]
                veilOpacity.duration = revealDuration
                veilOpacity.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                veilOpacity.fillMode = .forwards
                veilOpacity.isRemovedOnCompletion = false
                layers.veilLayer.opacity = 0.0
                layers.veilLayer.add(veilOpacity, forKey: "weave.theme.veilOpacity")

                let startCircle = JadeThemeEclipseWavefront.circlePath(
                    center: layerOrigin,
                    radius: initialRadius
                )
                let endCircle = JadeThemeEclipseWavefront.circlePath(
                    center: layerOrigin,
                    radius: endRadius
                )

                if let outerHalo = layers.outerHaloLayer {
                    animateCoronaRing(
                        layer: outerHalo,
                        fromPath: startCircle,
                        toPath: endCircle,
                        duration: revealDuration,
                        timingFunction: sweepTiming,
                        opacityValues: [0.0, 0.36, 0.28, 0.0],
                        opacityKeyTimes: [0.0, 0.10, 0.74, 1.0],
                        keyPrefix: "weave.theme.outerHalo"
                    )
                }

                if let midGlow = layers.midGlowLayer {
                    animateCoronaRing(
                        layer: midGlow,
                        fromPath: startCircle,
                        toPath: endCircle,
                        duration: revealDuration,
                        timingFunction: sweepTiming,
                        opacityValues: [0.0, 0.68, 0.50, 0.0],
                        opacityKeyTimes: [0.0, 0.08, 0.76, 1.0],
                        keyPrefix: "weave.theme.midGlow"
                    )
                }

                if let coreFilament = layers.coreFilamentLayer {
                    animateCoronaRing(
                        layer: coreFilament,
                        fromPath: startCircle,
                        toPath: endCircle,
                        duration: revealDuration,
                        timingFunction: sweepTiming,
                        opacityValues: [0.0, 0.98, 0.76, 0.0],
                        opacityKeyTimes: [0.0, 0.06, 0.78, 1.0],
                        keyPrefix: "weave.theme.coreFilament"
                    )
                    let widthAnim = CABasicAnimation(keyPath: "lineWidth")
                    widthAnim.fromValue = JadeThemeEclipseWavefront.coreFilamentStartWidth
                    widthAnim.toValue = JadeThemeEclipseWavefront.coreFilamentEndWidth
                    widthAnim.duration = revealDuration
                    widthAnim.timingFunction = sweepTiming
                    widthAnim.fillMode = .forwards
                    widthAnim.isRemovedOnCompletion = false
                    coreFilament.lineWidth = JadeThemeEclipseWavefront.coreFilamentEndWidth
                    coreFilament.add(widthAnim, forKey: "weave.theme.coreFilament.width")
                }

                cleanupDelayMs = Int((revealDuration * 1000.0).rounded()) + 40

            case .crossfade:
                let fadeDuration = max(
                    0.18,
                    JadeMotion.Hero.themeCrossfadeSpring.duration * entry.rhythm.durationScale
                )
                let fadeAnim = CABasicAnimation(keyPath: "opacity")
                fadeAnim.fromValue = layers.veilLayer.opacity
                fadeAnim.toValue = 0.0
                fadeAnim.duration = fadeDuration
                fadeAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                fadeAnim.fillMode = .forwards
                fadeAnim.isRemovedOnCompletion = false
                layers.veilLayer.opacity = 0.0
                layers.veilLayer.add(fadeAnim, forKey: "weave.theme.crossfade")
                cleanupDelayMs = Int((fadeDuration * 1000.0).rounded()) + 30
            }

            maxCommittedDurationSeconds = max(
                maxCommittedDurationSeconds,
                TimeInterval(cleanupDelayMs) / 1000.0
            )
            active.cleanupTask?.cancel()
            active.cleanupTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(max(80, cleanupDelayMs)), tolerance: .milliseconds(8))
                guard !Task.isCancelled else { return }
                self?.finishTransition(windowID: entry.windowID, generation: entry.generation)
            }
            activeTransitions[entry.windowID] = active
        }

        CATransaction.commit()
        if maxCommittedDurationSeconds > 0 {
            JadeTransitionActivity.shared.markTransition(duration: maxCommittedDurationSeconds)
        }
    }

    private func makeCoronaRingLayer(
        frame: CGRect,
        backingScale: CGFloat,
        path: CGPath,
        strokeColor: CGColor,
        lineWidth: CGFloat
    ) -> CAShapeLayer {
        let ring = CAShapeLayer()
        ring.frame = frame
        ring.contentsScale = backingScale
        ring.fillColor = nil
        ring.strokeColor = strokeColor
        ring.lineWidth = lineWidth
        ring.lineCap = .round
        ring.opacity = 0.0
        ring.path = path
        return ring
    }

    private func animateCoronaRing(
        layer: CAShapeLayer,
        fromPath: CGPath,
        toPath: CGPath,
        duration: CFTimeInterval,
        timingFunction: CAMediaTimingFunction,
        opacityValues: [Float],
        opacityKeyTimes: [NSNumber],
        keyPrefix: String
    ) {
        let pathAnim = CABasicAnimation(keyPath: "path")
        pathAnim.fromValue = fromPath
        pathAnim.toValue = toPath
        pathAnim.duration = duration
        pathAnim.timingFunction = timingFunction
        pathAnim.fillMode = .forwards
        pathAnim.isRemovedOnCompletion = false
        layer.path = toPath
        layer.add(pathAnim, forKey: "\(keyPrefix).path")

        let opacityAnim = CAKeyframeAnimation(keyPath: "opacity")
        opacityAnim.values = opacityValues
        opacityAnim.keyTimes = opacityKeyTimes
        opacityAnim.duration = duration
        opacityAnim.timingFunction = CAMediaTimingFunction(name: .easeOut)
        opacityAnim.fillMode = .forwards
        opacityAnim.isRemovedOnCompletion = false
        layer.opacity = 0.0
        layer.add(opacityAnim, forKey: "\(keyPrefix).opacity")
    }

    /// Immediately cancels every in-flight transition and tears down all veil overlays.
    /// Invoked unconditionally when Privacy Mist activates or the application tears down.
    public func cancelAllImmediately() {
        let entries = Array(activeTransitions.values)
        activeTransitions.removeAll()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for entry in entries {
            entry.cleanupTask?.cancel()
            entry.layers.tearDown()
        }
        CATransaction.commit()
    }

    private func cancelTransition(for windowID: ObjectIdentifier) {
        guard let existing = activeTransitions.removeValue(forKey: windowID) else { return }
        existing.cleanupTask?.cancel()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        existing.layers.tearDown()
        CATransaction.commit()
    }

    private func finishTransition(windowID: ObjectIdentifier, generation: UInt64) {
        guard let current = activeTransitions[windowID],
              current.generation == generation else {
            return
        }
        activeTransitions.removeValue(forKey: windowID)
        current.cleanupTask?.cancel()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        current.layers.tearDown()
        CATransaction.commit()
    }

    private func deduplicatedWindows(_ windows: [NSWindow]) -> [NSWindow] {
        var seen: Set<ObjectIdentifier> = []
        var result: [NSWindow] = []
        for window in windows {
            let id = ObjectIdentifier(window)
            if seen.insert(id).inserted {
                result.append(window)
            }
        }
        return result
    }
}

// MARK: - Global Scroll-Quiet Activity Monitor

/// Tracks active AppKit live-scroll sessions globally with zero SwiftUI `@Observable`
/// redraw overhead and zero per-frame callbacks. Hover-reactive controls, tooltips,
/// and tiles consult `isScrolling` inside `.onHover` so fast scrolling never triggers
/// hover animations, `NSViewRepresentable` mount churn, or offscreen re-rasterization.
@MainActor
public final class JadeScrollActivity {
    public static let shared = JadeScrollActivity()

    private static let anonymousScrollID = ObjectIdentifier(JadeScrollActivity.self)

    private var activeScrollViewIDs: Set<ObjectIdentifier> = []
    private var observers: [NSObjectProtocol] = []
    private var failsafeTask: Task<Void, Never>?

    /// `true` while any `NSScrollView` in the application is performing a live scroll
    /// (including trackpad momentum deceleration).
    public var isScrolling: Bool { !activeScrollViewIDs.isEmpty }

    private init() {
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: NSScrollView.willStartLiveScrollNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let id = (notification.object as? AnyObject).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    self?.handleScrollStart(id: id)
                }
            }
        )
        observers.append(
            center.addObserver(
                forName: NSScrollView.didEndLiveScrollNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let id = (notification.object as? AnyObject).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    self?.handleScrollEnd(id: id)
                }
            }
        )
    }

    isolated deinit {
        failsafeTask?.cancel()
        let center = NotificationCenter.default
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
    }

    /// Applies a SwiftUI `.onHover` edge to a boolean state while suppressing hover-enter
    /// churn during active scrolling. Hover-exit clears immediately (without animation
    /// while scrolling) so cards and buttons never stay stuck in a hovered state.
    public func applyHover(_ hovering: Bool, to state: inout Bool) {
        if hovering {
            guard !isScrolling else { return }
            if !state { state = true }
        } else if state {
            if isScrolling {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    state = false
                }
            } else {
                state = false
            }
        }
    }

    /// Applies a SwiftUI `.onHover` edge with an optional animation when at rest,
    /// suppressing hover-enter while scrolling and clearing hover-exit without animation.
    public func applyHover(_ hovering: Bool, animation: Animation?, to state: inout Bool) {
        if hovering {
            guard !isScrolling else { return }
            guard !state else { return }
            if let animation {
                withAnimation(animation) { state = true }
            } else {
                state = true
            }
        } else if state {
            if isScrolling || animation == nil {
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    state = false
                }
            } else if let animation {
                withAnimation(animation) { state = false }
            }
        }
    }

    private func handleScrollStart(id: ObjectIdentifier?) {
        let wasScrolling = !activeScrollViewIDs.isEmpty
        activeScrollViewIDs.insert(id ?? Self.anonymousScrollID)
        if !wasScrolling {
            JadeTooltipPresenter.shared.hideImmediate()
        }
        armFailsafe()
    }

    private func handleScrollEnd(id: ObjectIdentifier?) {
        if let id {
            activeScrollViewIDs.remove(id)
        } else {
            activeScrollViewIDs.removeAll()
        }
        if activeScrollViewIDs.isEmpty {
            failsafeTask?.cancel()
            failsafeTask = nil
        }
    }

    /// Guards against a scroll view being dismantled mid-fling without posting
    /// `didEndLiveScrollNotification`. Never runs while idle.
    private func armFailsafe() {
        failsafeTask?.cancel()
        failsafeTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(5), tolerance: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.activeScrollViewIDs.removeAll()
            self.failsafeTask = nil
        }
    }
}

/// Tracks active page/tab entrance transitions globally with zero SwiftUI `@Observable`
/// redraw overhead. Background idle work (off-screen tab prewarming, progressive hydration,
/// resting icon rasterization) consults `isTransitioning` so main-thread work never collides
/// with 120 Hz GPU springs.
@MainActor
public final class JadeTransitionActivity {
    public static let shared = JadeTransitionActivity()

    private var transitionDeadline: CFAbsoluteTime = 0

    private init() {}

    /// `true` while a `JadeWarmTabDeck` or page entrance spring is actively animating.
    public var isTransitioning: Bool {
        CFAbsoluteTimeGetCurrent() < transitionDeadline
    }

    /// `true` only after all transitions have settled for at least `cooldown` seconds of continuous quiet,
    /// preventing heavy off-screen sibling tab prewarmers from firing in the 30–100 ms gap between
    /// consecutive open/close or tab-switch gestures.
    public func hasBeenQuiet(for cooldown: TimeInterval) -> Bool {
        guard transitionDeadline > 0 else { return true }
        return CFAbsoluteTimeGetCurrent() >= transitionDeadline + max(0, cooldown)
    }

    /// Extends the active transition window by `duration` seconds (capped at 1.0 s).
    public func markTransition(duration: TimeInterval) {
        guard duration > 0, duration.isFinite else { return }
        let candidate = CFAbsoluteTimeGetCurrent() + min(duration, 1.0)
        if candidate > transitionDeadline {
            transitionDeadline = candidate
        }
    }

    /// Immediately clears any active transition window (used in deterministic tests).
    public func clear() {
        transitionDeadline = 0
    }

    /// Suspends until any active transition window has elapsed so activation-triggered scans,
    /// permission probes, and background thumbnail decoding never contend with Frame 0 of an
    /// opening Window Portal spring or tab transition. Returns immediately when idle.
    public func waitUntilTransitionsSettle(pollIntervalMs: Int = 60, maxWaitMs: Int = 1_200) async {
        guard isTransitioning else { return }
        let deadline = CFAbsoluteTimeGetCurrent() + Double(max(0, maxWaitMs)) / 1000.0
        while !Task.isCancelled && isTransitioning && CFAbsoluteTimeGetCurrent() < deadline {
            try? await Task.sleep(for: .milliseconds(max(16, pollIntervalMs)), tolerance: .milliseconds(16))
        }
    }
}
