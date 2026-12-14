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

// MARK: - Zero-Snapshot CoreAnimation GPU Theme Veil Assets

/// Static pre-baked GPU textures for Origin-Anchored Circular Reveal theme transitions.
/// Eliminates synchronous CPU `NSView.cacheDisplay` (1,800+ ms on macOS 26 Liquid Glass) and
/// 120 Hz main-thread SwiftUI `Animatable` ticks; every frame composes strictly in WindowServer.
@MainActor
private enum JadeThemeGPUAssets {
    /// Initial cutout hole radius fraction inside the 256×256 inverted alpha mask (`4 px / 128 px = 1/32`).
    static let maskHoleFraction: CGFloat = 1.0 / 32.0
    /// Feather annulus outer radius fraction (`~24%` soft celadon glass edge).
    static let maskFeatherOuterFraction: CGFloat = (1.0 / 32.0) * 1.24

    private static var cachedApertureMask: CGImage?
    private static var cachedRimImages: [JadeMaterial: CGImage] = [:]

    /// 256×256 8-bit alpha-only inverted radial aperture mask (`64 KB`, built once and cached).
    /// Inside `maskHoleFraction`: alpha = 0 (transparent reveal aperture).
    /// Outside `maskFeatherOuterFraction`: alpha = 255 (opaque old-theme veil).
    static func apertureMaskImage() -> CGImage? {
        if let cachedApertureMask { return cachedApertureMask }
        let size = 256
        let half = Float(size) * 0.5
        let r0 = Float(maskHoleFraction) * half
        let r1 = Float(maskFeatherOuterFraction) * half
        let invSpan = 1.0 / max(0.001, r1 - r0)

        var bytes = [UInt8](repeating: 255, count: size * size)
        for y in 0..<size {
            let dy = (Float(y) + 0.5) - half
            let dy2 = dy * dy
            let rowOffset = y * size
            for x in 0..<size {
                let dx = (Float(x) + 0.5) - half
                let dist = sqrt(dx * dx + dy2)
                if dist <= r0 {
                    bytes[rowOffset + x] = 0
                } else if dist < r1 {
                    let t = (dist - r0) * invSpan
                    let smooth = t * t * (3.0 - 2.0 * t)
                    bytes[rowOffset + x] = UInt8(min(255, max(0, Int((smooth * 255.0).rounded()))))
                }
            }
        }

        let provider = CGDataProvider(data: Data(bytes) as CFData)
        guard let provider else { return nil }
        let image = CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: size,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.alphaOnly.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
        cachedApertureMask = image
        return image
    }

    /// 256×256 RGBA luminous jade wavefront ring (`256 KB` per accent material, built once and cached).
    static func wavefrontRimImage(for material: JadeMaterial) -> CGImage? {
        if let cached = cachedRimImages[material] { return cached }
        let size = 256
        let half = Float(size) * 0.5
        let rgb = IslandAccentOptics.resolve(for: material).shaderRGB
        let rCol = min(1.0, rgb.x * 0.62 + 0.94 * 0.38)
        let gCol = min(1.0, rgb.y * 0.62 + 0.99 * 0.38)
        let bCol = min(1.0, rgb.z * 0.62 + 0.97 * 0.38)

        let ringCenter: Float = 0.84
        let ringHalfWidth: Float = 0.14
        var rgba = [UInt8](repeating: 0, count: size * size * 4)

        for y in 0..<size {
            let ny = ((Float(y) + 0.5) - half) / half
            let ny2 = ny * ny
            let row = y * size * 4
            for x in 0..<size {
                let nx = ((Float(x) + 0.5) - half) / half
                let r = sqrt(nx * nx + ny2)
                let delta = abs(r - ringCenter)
                if delta < ringHalfWidth {
                    let u = 1.0 - (delta / ringHalfWidth)
                    let alpha = u * u * (3.0 - 2.0 * u) * 0.72
                    let idx = row + x * 4
                    // Premultiplied RGBA
                    rgba[idx] = UInt8(min(255, max(0, Int((rCol * alpha * 255.0).rounded()))))
                    rgba[idx + 1] = UInt8(min(255, max(0, Int((gCol * alpha * 255.0).rounded()))))
                    rgba[idx + 2] = UInt8(min(255, max(0, Int((bCol * alpha * 255.0).rounded()))))
                    rgba[idx + 3] = UInt8(min(255, max(0, Int((alpha * 255.0).rounded()))))
                }
            }
        }

        let provider = CGDataProvider(data: Data(rgba) as CFData)
        guard let provider else { return nil }
        let image = CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
        if let image {
            cachedRimImages[material] = image
        }
        return image
    }

    static func atmosphericVeilColor(isDark: Bool) -> CGColor {
        if isDark {
            return NSColor(srgbRed: 0.055, green: 0.105, blue: 0.095, alpha: 1.0).cgColor
        } else {
            return NSColor(srgbRed: 0.925, green: 0.978, blue: 0.955, alpha: 1.0).cgColor
        }
    }
}

/// Zero-overhead pure `CALayer` veil mounted directly on a window's `contentView.layer`.
/// Bypasses AppKit `NSHostingView.addSubview`/`removeFromSuperview` completely so theme toggles
/// never trigger synchronous AppKit view-hierarchy invalidation or hit-test interference.
private final class ThemeVeilLayerBundle {
    let containerLayer = CALayer()
    let veilLayer = CALayer()
    var maskLayer: CALayer?
    var rimLayer: CALayer?

    init(bounds: CGRect) {
        containerLayer.frame = bounds
        containerLayer.backgroundColor = NSColor.clear.cgColor
        containerLayer.masksToBounds = true
        containerLayer.isGeometryFlipped = true
        containerLayer.zPosition = 10_000
        containerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]

        veilLayer.frame = CGRect(origin: .zero, size: bounds.size)
        veilLayer.contentsGravity = .resizeAspectFill
        veilLayer.masksToBounds = true
        veilLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        containerLayer.addSublayer(veilLayer)
    }

    func tearDown() {
        maskLayer?.removeAllAnimations()
        rimLayer?.removeAllAnimations()
        veilLayer.removeAllAnimations()
        containerLayer.removeAllAnimations()
        containerLayer.removeFromSuperlayer()
    }
}

// MARK: - Window Theme Transition Coordinator

/// Coordinates Zero-Snapshot GPU-only Origin-Anchored Theme Transitions (`Circular Reveal` with
/// luminous celadon wavefront on the active window, lightweight `Crossfade` on secondary windows).
/// Runs 100% on CoreAnimation's Render Server (`CASpringAnimation`) with 0.0 ms main-thread per-frame
/// cost, monotonic `generation` tokens for redirectable interruption, and immediate Mist / `Reduce Motion` teardown.
@MainActor
public final class JadeWindowThemeTransitionCoordinator {
    public struct TransitionToken {
        fileprivate let entries: [PreparedEntry]
    }

    fileprivate enum Mode {
        case circularReveal(
            origin: CGPoint,
            maxRadius: CGFloat,
            targetMaskScale: CGFloat,
            targetRimScale: CGFloat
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
        let prevBackdrop = previousBackdrop ?? JadeAppearanceRuntime.shared.preferences.backdropStyle
        let prevBackdropCGImage: CGImage? = prevBackdrop.assetName(isDark: prevDark).flatMap {
            JadeWallpaper.cachedBackdropCGImage(named: $0)
        }
        let veilBaseColor = JadeThemeGPUAssets.atmosphericVeilColor(isDark: prevDark)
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

            let layers = ThemeVeilLayerBundle(bounds: hostLayer.bounds)
            layers.veilLayer.backgroundColor = veilBaseColor
            if let prevBackdropCGImage {
                layers.veilLayer.contents = prevBackdropCGImage
            }

            let mode: Mode
            if isPrimary, let maskImage = JadeThemeGPUAssets.apertureMaskImage() {
                let origin = JadeThemeTransitionGeometry.resolveLocalOrigin(
                    screenOrigin: screenOrigin,
                    windowFrame: window.frame,
                    contentBounds: contentView.bounds,
                    isFlipped: true
                )
                let maxRadius = max(
                    32,
                    JadeThemeTransitionGeometry.maxCornerRadius(from: origin, in: contentView.bounds.size)
                )
                // Mask covers 100% of the window at scale = 1.0 (half-width = maxRadius * 1.12).
                let maskSpan = maxRadius * 2.24
                let initialHoleRadius = max(1, (maskSpan * 0.5) * JadeThemeGPUAssets.maskHoleFraction)
                let targetMaskScale = max(2.0, (maxRadius * 1.18) / initialHoleRadius)

                let maskLayer = CALayer()
                maskLayer.contents = maskImage
                maskLayer.bounds = CGRect(x: 0, y: 0, width: maskSpan, height: maskSpan)
                maskLayer.position = origin
                maskLayer.transform = CATransform3DIdentity
                layers.veilLayer.opacity = 0.88
                layers.veilLayer.mask = maskLayer
                layers.maskLayer = maskLayer

                let rimBaseDiameter: CGFloat = 44
                let targetRimScale = max(2.0, (maxRadius * 2.28) / (rimBaseDiameter * 0.84))
                if let rimImage = JadeThemeGPUAssets.wavefrontRimImage(for: accentMaterial) {
                    let rimLayer = CALayer()
                    rimLayer.contents = rimImage
                    rimLayer.bounds = CGRect(x: 0, y: 0, width: rimBaseDiameter, height: rimBaseDiameter)
                    rimLayer.position = origin
                    rimLayer.opacity = 0.0
                    rimLayer.transform = CATransform3DIdentity
                    layers.containerLayer.addSublayer(rimLayer)
                    layers.rimLayer = rimLayer
                }

                mode = .circularReveal(
                    origin: origin,
                    maxRadius: maxRadius,
                    targetMaskScale: targetMaskScale,
                    targetRimScale: targetRimScale
                )
            } else {
                layers.veilLayer.opacity = 0.72
                mode = .crossfade
            }

            hostLayer.addSublayer(layers.containerLayer)

            activeTransitions[windowID] = ActiveWindowTransition(
                generation: generation,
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

        return prepared.isEmpty ? nil : TransitionToken(entries: prepared)
    }

    /// Launches the pure WindowServer GPU `CASpringAnimation` sweep in the exact same frame as the
    /// committed appearance flip (0.0 ms per-frame CPU overhead).
    public func commitTransition(_ token: TransitionToken?) {
        guard let token else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for entry in token.entries {
            guard var active = activeTransitions[entry.windowID],
                  active.generation == entry.generation else {
                continue
            }
            let layers = active.layers

            let cleanupDelayMs: Int
            switch entry.mode {
            case .circularReveal(_, _, let targetMaskScale, let targetRimScale):
                guard let maskAnim = JadeMotion.makeCASpringAnimation(
                    keyPath: "transform.scale",
                    spring: JadeMotion.themeRevealSpring,
                    reduceMotion: false,
                    rhythm: entry.rhythm
                ) else {
                    cancelTransition(for: entry.windowID)
                    continue
                }
                let logicalDuration = JadeMotion.themeRevealSpring.duration * entry.rhythm.durationScale
                let animDuration = min(maskAnim.settlingDuration, logicalDuration * 1.45)

                if let maskLayer = layers.maskLayer {
                    maskAnim.fromValue = 1.0
                    maskAnim.toValue = targetMaskScale
                    maskAnim.fillMode = .forwards
                    maskAnim.isRemovedOnCompletion = false
                    maskLayer.transform = CATransform3DMakeScale(targetMaskScale, targetMaskScale, 1.0)
                    maskLayer.add(maskAnim, forKey: "weave.theme.maskScale")
                }

                // Gentle opacity dissolve near the end of the sweep guarantees clean handoff even on ultra-wide displays.
                let veilFade = CABasicAnimation(keyPath: "opacity")
                veilFade.fromValue = layers.veilLayer.opacity
                veilFade.toValue = 0.0
                veilFade.duration = max(0.16, logicalDuration * 0.92)
                veilFade.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.05, 0.35, 1.0)
                veilFade.fillMode = .forwards
                veilFade.isRemovedOnCompletion = false
                layers.veilLayer.opacity = 0.0
                layers.veilLayer.add(veilFade, forKey: "weave.theme.veilOpacity")

                if let rimLayer = layers.rimLayer,
                   let rimScale = JadeMotion.makeCASpringAnimation(
                       keyPath: "transform.scale",
                       spring: JadeMotion.themeRevealSpring,
                       reduceMotion: false,
                       rhythm: entry.rhythm
                   ) {
                    rimScale.fromValue = 1.0
                    rimScale.toValue = targetRimScale
                    rimScale.fillMode = .forwards
                    rimScale.isRemovedOnCompletion = false
                    rimLayer.transform = CATransform3DMakeScale(targetRimScale, targetRimScale, 1.0)
                    rimLayer.add(rimScale, forKey: "weave.theme.rimScale")

                    let rimOpacity = CAKeyframeAnimation(keyPath: "opacity")
                    rimOpacity.values = [0.0, 0.58, 0.32, 0.0]
                    rimOpacity.keyTimes = [0.0, 0.16, 0.58, 1.0]
                    rimOpacity.duration = max(0.18, logicalDuration * 0.95)
                    rimOpacity.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    rimOpacity.fillMode = .forwards
                    rimOpacity.isRemovedOnCompletion = false
                    rimLayer.opacity = 0.0
                    rimLayer.add(rimOpacity, forKey: "weave.theme.rimOpacity")
                }

                cleanupDelayMs = Int((animDuration * 1000.0).rounded()) + 30

            case .crossfade:
                guard let fadeAnim = JadeMotion.makeCASpringAnimation(
                    keyPath: "opacity",
                    spring: JadeMotion.themeCrossfadeSpring,
                    reduceMotion: false,
                    rhythm: entry.rhythm
                ) else {
                    cancelTransition(for: entry.windowID)
                    continue
                }
                let logicalDuration = JadeMotion.themeCrossfadeSpring.duration * entry.rhythm.durationScale
                fadeAnim.fromValue = layers.veilLayer.opacity
                fadeAnim.toValue = 0.0
                fadeAnim.fillMode = .forwards
                fadeAnim.isRemovedOnCompletion = false
                layers.veilLayer.opacity = 0.0
                layers.veilLayer.add(fadeAnim, forKey: "weave.theme.crossfade")
                cleanupDelayMs = Int((min(fadeAnim.settlingDuration, logicalDuration * 1.4) * 1000.0).rounded()) + 30
            }

            active.cleanupTask?.cancel()
            active.cleanupTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(max(80, cleanupDelayMs)), tolerance: .milliseconds(8))
                guard !Task.isCancelled else { return }
                self?.finishTransition(windowID: entry.windowID, generation: entry.generation)
            }
            activeTransitions[entry.windowID] = active
        }

        CATransaction.commit()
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
}
