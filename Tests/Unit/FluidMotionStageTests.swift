import AppKit
import QuartzCore
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem

@MainActor
final class FluidMotionStageTests: XCTestCase {

    func testVerticalPullRecognizerProjectsFastShortDownwardFlickIntoCompact() {
        var recognizer = IslandVerticalPullRecognizer()
        var t: TimeInterval = 10.0
        let dt: TimeInterval = 1.0 / 120.0

        // Begin downward gesture (total 22 pt < 34 pt raw threshold, but ~660 pt/s velocity).
        // With `isDirectionInverted: true`, natural trackpad downward pull has `deltaY > 0`.
        _ = recognizer.process(.init(
            isBeganOrMayBegin: true,
            isEndedOrCancelled: false,
            deltaX: 0,
            deltaY: 5.5,
            isDirectionInverted: true,
            timestamp: t
        ), isCollapsed: true)
        for _ in 0..<3 {
            t += dt
            _ = recognizer.process(.init(
                isBeganOrMayBegin: false,
                isEndedOrCancelled: false,
                deltaX: 0,
                deltaY: 5.5,
                isDirectionInverted: true,
                timestamp: t
            ), isCollapsed: true)
        }
        t += dt
        let action = recognizer.process(.init(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: true,
            deltaX: 0,
            deltaY: 0,
            isDirectionInverted: true,
            timestamp: t
        ), isCollapsed: true)
        XCTAssertEqual(action, .commitOpen(expanded: false))
        XCTAssertGreaterThan(recognizer.lastReleaseVelocity, 350.0)
    }

    func testVerticalPullRecognizerCancelsSlowShortPullWithoutOpening() {
        var recognizer = IslandVerticalPullRecognizer()
        let t: TimeInterval = 20.0
        _ = recognizer.process(.init(
            isBeganOrMayBegin: true,
            isEndedOrCancelled: false,
            deltaX: 0,
            deltaY: 16.0,
            isDirectionInverted: true,
            timestamp: t
        ), isCollapsed: true)
        // Hesitate 70 ms before releasing -> velocity decays to 0 -> projected distance = 16 pt (< 56 pt).
        let action = recognizer.process(.init(
            isBeganOrMayBegin: false,
            isEndedOrCancelled: true,
            deltaX: 0,
            deltaY: 0,
            isDirectionInverted: true,
            timestamp: t + 0.070
        ), isCollapsed: true)
        XCTAssertEqual(action, .cancel)
        XCTAssertEqual(recognizer.lastReleaseVelocity, 0.0, accuracy: 0.001)
    }

    func testWeftPendulumPhysicsAutoSleepsAndHonorsReduceMotion() {
        let physics = WeftPendulumPhysics()
        let id = UUID()
        let channel = physics.channel(for: id)

        // Impulse wakes physics & displaces channel when stepped.
        physics.nudge(
            cardID: id,
            angularVelocityDelta: 80.0,
            verticalVelocityDelta: 15.0,
            reduceMotion: false,
            window: nil
        )
        physics.step(dt: 1.0 / 120.0)
        XCTAssertNotEqual(channel.angleDegrees, 0.0)

        // Step for 2.5 s at 120 Hz -> must converge to exact zero and auto-sleep.
        for _ in 0..<300 {
            physics.step(dt: 1.0 / 120.0)
        }
        XCTAssertEqual(channel.angleDegrees, 0.0, accuracy: 0.0001)
        XCTAssertEqual(channel.offsetY, 0.0, accuracy: 0.0001)
        XCTAssertFalse(physics.isAwake)

        // Reduce Motion completely bypasses impulses and resets immediately.
        physics.nudge(
            cardID: id,
            angularVelocityDelta: 120.0,
            reduceMotion: true,
            window: nil
        )
        XCTAssertEqual(channel.angleDegrees, 0.0, accuracy: 0.0001)
        XCTAssertFalse(physics.isAwake)
    }

    func testSharedAxisSpecDirectionAndCompositorBounds() {
        XCTAssertEqual(JadeSharedAxisSpec.direction(from: 0, to: 3), 1)
        XCTAssertEqual(JadeSharedAxisSpec.direction(from: 4, to: 1), -1)
        XCTAssertEqual(JadeSharedAxisSpec.direction(from: 2, to: 2), 1)
        XCTAssertEqual(JadeSharedAxisSpec.direction(from: nil, to: 2), 1)
        XCTAssertGreaterThanOrEqual(JadeSharedAxisSpec.incomingOffset, 10)
        XCTAssertLessThanOrEqual(JadeSharedAxisSpec.incomingOffset, 14)
        XCTAssertEqual(JadeSharedAxisSpec.incomingScale, 0.985, accuracy: 0.0001)
    }

    func testThemeTransitionGeometryOriginAndMaxCornerRadius() {
        let size = CGSize(width: 1200, height: 800)
        let topLeftRadius = JadeThemeTransitionGeometry.maxCornerRadius(from: .zero, in: size)
        XCTAssertEqual(topLeftRadius, hypot(1200, 800), accuracy: 0.01)

        let centerRadius = JadeThemeTransitionGeometry.maxCornerRadius(from: CGPoint(x: 600, y: 400), in: size)
        XCTAssertEqual(centerRadius, hypot(600, 400), accuracy: 0.01)

        // Non-flipped AppKit contentView: screen y near window top maps to small SwiftUI y near 0.
        let windowFrame = CGRect(x: 100, y: 200, width: 1200, height: 800)
        let contentBounds = CGRect(origin: .zero, size: size)
        let clickNearTopRight = CGPoint(x: 1250, y: 970)
        let local = JadeThemeTransitionGeometry.resolveLocalOrigin(
            screenOrigin: clickNearTopRight,
            windowFrame: windowFrame,
            contentBounds: contentBounds,
            isFlipped: false
        )
        XCTAssertEqual(local.x, 1150, accuracy: 0.01)
        XCTAssertEqual(local.y, 30, accuracy: 0.01)

        // Click far outside window falls back gracefully to upper-center.
        let farAway = JadeThemeTransitionGeometry.resolveLocalOrigin(
            screenOrigin: CGPoint(x: 3500, y: 2000),
            windowFrame: windowFrame,
            contentBounds: contentBounds,
            isFlipped: false
        )
        XCTAssertEqual(farAway.x, 600, accuracy: 0.01)
        XCTAssertLessThanOrEqual(farAway.y, 50)
    }

    func testThemeTransitionCoordinatorInterruptionReduceMotionAndMistCancel() throws {
        let coordinator = JadeWindowThemeTransitionCoordinator()
        let primaryWindow = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 480, height: 320),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        primaryWindow.isReleasedWhenClosed = false
        let secondaryWindow = NSWindow(
            contentRect: CGRect(x: 520, y: 0, width: 360, height: 240),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        secondaryWindow.isReleasedWhenClosed = false
        defer {
            coordinator.cancelAllImmediately()
            primaryWindow.orderOut(nil)
            secondaryWindow.orderOut(nil)
        }

        // Reduce Motion and .reduced rhythm bypass snapshot creation entirely.
        XCTAssertNil(
            coordinator.prepareTransition(
                windows: [primaryWindow, secondaryWindow],
                primaryWindow: primaryWindow,
                screenOrigin: CGPoint(x: 120, y: 260),
                accentMaterial: .imperialEmerald,
                rhythm: .spring,
                reduceMotion: true
            )
        )
        XCTAssertNil(
            coordinator.prepareTransition(
                windows: [primaryWindow],
                primaryWindow: primaryWindow,
                screenOrigin: nil,
                accentMaterial: .imperialEmerald,
                rhythm: .reduced,
                reduceMotion: false
            )
        )
        XCTAssertEqual(coordinator.activeTransitionCount, 0)

        // First transition mounts exactly 1 click-through overlay per window, anchored to top-right
        // in canonical top-left coordinates (regression guard against inverted-Y `isFlipped: true` bug).
        let topRightClick = CGPoint(
            x: primaryWindow.frame.maxX - 36,
            y: primaryWindow.frame.maxY - 36
        )
        let token1 = coordinator.prepareTransition(
            windows: [primaryWindow, secondaryWindow],
            primaryWindow: primaryWindow,
            screenOrigin: topRightClick,
            accentMaterial: .imperialEmerald,
            rhythm: .spring,
            reduceMotion: false,
            previousIsDark: false
        )
        XCTAssertNotNil(token1)
        XCTAssertEqual(coordinator.activeTransitionCount, 2)
        let gen1 = coordinator.activeGeneration(for: primaryWindow)
        XCTAssertNotNil(gen1)
        let resolvedOrigin = try XCTUnwrap(coordinator.activeOrigin(for: primaryWindow))
        XCTAssertGreaterThan(resolvedOrigin.x, 400, "Top-right toggle click must anchor near the right edge")
        XCTAssertLessThan(resolvedOrigin.y, 80, "Top-right toggle click must anchor near top (y near 0), never inverted to bottom")
        XCTAssertNil(coordinator.activeOrigin(for: secondaryWindow), "Secondary window uses crossfade without circular origin")
        XCTAssertEqual(primaryWindow.contentView?.subviews.count, 0)
        XCTAssertEqual(primaryWindow.contentView?.layer?.sublayers?.count, 1)

        // Verify vector CAShapeLayer even-odd mask + 3 concentric corona rings compose cleanly on commit.
        coordinator.commitTransition(token1)
        let containerLayer = try XCTUnwrap(primaryWindow.contentView?.layer?.sublayers?.first)
        XCTAssertFalse(containerLayer.isGeometryFlipped, "Native non-flipped layer space keeps CGImage backdrops upright and mask/corona sub-pixel locked")
        XCTAssertEqual(containerLayer.sublayers?.count, 4, "Expected veilLayer + 3 concentric vector corona ring layers")
        XCTAssertTrue(containerLayer.sublayers?.first?.mask is CAShapeLayer)
        XCTAssertNotNil(containerLayer.sublayers?.first?.mask?.animation(forKey: "weave.theme.maskPath"))

        // Redirectable Interruption: rapid second trigger bumps generation without stacking veil layers.
        let token2 = coordinator.prepareTransition(
            windows: [primaryWindow],
            primaryWindow: primaryWindow,
            screenOrigin: CGPoint(x: 300, y: 120),
            accentMaterial: .celadonJade,
            rhythm: .snappy,
            reduceMotion: false,
            previousIsDark: true
        )
        XCTAssertNotNil(token2)
        let gen2 = coordinator.activeGeneration(for: primaryWindow)
        XCTAssertGreaterThan(gen2 ?? 0, gen1 ?? 0)
        XCTAssertEqual(primaryWindow.contentView?.subviews.count, 0)
        XCTAssertEqual(primaryWindow.contentView?.layer?.sublayers?.count, 1)

        // Mist / immediate teardown removes every GPU veil layer synchronously.
        coordinator.cancelAllImmediately()
        XCTAssertEqual(coordinator.activeTransitionCount, 0)
        XCTAssertEqual(primaryWindow.contentView?.layer?.sublayers?.count ?? 0, 0)
        XCTAssertEqual(secondaryWindow.contentView?.layer?.sublayers?.count ?? 0, 0)
    }

    nonisolated private static func isNonisolatedAnimatable(_ value: Any) -> Bool {
        value is any Animatable
    }

    func testEclipseThemeTogglePhaseChoreographyAndSnapshotRendering() {
        // Nonisolated `Animatable` conformance regression guard (Swift 6.2 SE-0470):
        // `@MainActor Animatable` isolated conformances fail nonisolated dynamic casts inside SwiftUI's AttributeGraph
        // and silently suppress all per-frame interpolation. Verify `JadeEclipseAnimatableScalar` passes nonisolated cast.
        var scalar = JadeEclipseAnimatableScalar(value: 0.25) { _ in EmptyView() }
        XCTAssertTrue(Self.isNonisolatedAnimatable(scalar))
        scalar.animatableData = 0.65
        XCTAssertEqual(scalar.value, 0.65, accuracy: 0.0001)

        // Exact top-bar height parity with JadeIconGroup (32 pt JadeIconButton + 2.5 pt * 2 inset padding = 37 pt).
        XCTAssertEqual(JadeEclipseToggleSize.compact.dimensions.height, 37, accuracy: 0.01)

        // Endpoint 0.0: settled Celadon Light (left circular jade orb, Sun active, right ghost Moon visible).
        let light = JadeEclipseTogglePhaseState.evaluate(progress: 0.0)
        XCTAssertEqual(light.thumbPosition, 0.0, accuracy: 0.0001)
        XCTAssertEqual(light.thumbStretchX, 1.0, accuracy: 0.0001)
        XCTAssertEqual(light.thumbSquashY, 1.0, accuracy: 0.0001)
        XCTAssertEqual(light.sunStrength, 1.0, accuracy: 0.0001)
        XCTAssertEqual(light.sunRayExtension, 1.0, accuracy: 0.0001)
        XCTAssertEqual(light.moonStrength, 0.0, accuracy: 0.0001)
        XCTAssertEqual(light.moonStarStrength, 0.0, accuracy: 0.0001)
        XCTAssertEqual(light.eclipseIntensity, 0.0, accuracy: 0.0001)
        XCTAssertEqual(light.ghostMoonOpacity, 1.0, accuracy: 0.0001)
        XCTAssertEqual(light.ghostSunOpacity, 0.0, accuracy: 0.0001)

        // Peak transit (0.25 & 0.75): subtle volume-conserving liquid-jade stretch while gliding.
        let transitOut = JadeEclipseTogglePhaseState.evaluate(progress: 0.25)
        XCTAssertGreaterThan(transitOut.thumbStretchX, 1.03)
        XCTAssertLessThan(transitOut.thumbSquashY, 0.99)
        XCTAssertGreaterThan(transitOut.sunRayTwist, 0.0)

        // Midpoint 0.5: centered total solar eclipse (exact circle breathing at center, peak corona + diamond flare).
        let totality = JadeEclipseTogglePhaseState.evaluate(progress: 0.5)
        XCTAssertEqual(totality.thumbPosition, 0.5, accuracy: 0.0001)
        XCTAssertEqual(totality.thumbStretchX, 1.0, accuracy: 0.0001)
        XCTAssertEqual(totality.thumbSquashY, 1.0, accuracy: 0.0001)
        XCTAssertGreaterThan(totality.thumbScale, 1.03)
        XCTAssertGreaterThan(totality.eclipseIntensity, 0.95)
        XCTAssertGreaterThan(totality.diamondFlareIntensity, 0.95)
        XCTAssertEqual(totality.moonStarStrength, 0.0, accuracy: 0.0001)
        XCTAssertEqual(totality.ghostSunOpacity, 0.0, accuracy: 0.0001)
        XCTAssertEqual(totality.ghostMoonOpacity, 0.0, accuracy: 0.0001)

        // Endpoint 1.0: settled Obsidian Dark (right circular dark-jade orb, Moon + star active, left ghost Sun visible).
        let dark = JadeEclipseTogglePhaseState.evaluate(progress: 1.0)
        XCTAssertEqual(dark.thumbPosition, 1.0, accuracy: 0.0001)
        XCTAssertEqual(dark.thumbStretchX, 1.0, accuracy: 0.0001)
        XCTAssertEqual(dark.thumbSquashY, 1.0, accuracy: 0.0001)
        XCTAssertEqual(dark.moonStrength, 1.0, accuracy: 0.0001)
        XCTAssertEqual(dark.moonCrescentCarve, 1.0, accuracy: 0.0001)
        XCTAssertEqual(dark.moonStarStrength, 1.0, accuracy: 0.0001)
        XCTAssertEqual(dark.sunStrength, 0.0, accuracy: 0.0001)
        XCTAssertEqual(dark.eclipseIntensity, 0.0, accuracy: 0.0001)
        XCTAssertEqual(dark.ghostSunOpacity, 1.0, accuracy: 0.0001)
        XCTAssertEqual(dark.ghostMoonOpacity, 0.0, accuracy: 0.0001)

        // Strict monotonic thumb travel across [0, 1], bounded spring magnetic cushion, and extreme clamping.
        var previousThumb: CGFloat = -1
        for step in 0...40 {
            let p = CGFloat(step) / 40.0
            let sample = JadeEclipseTogglePhaseState.evaluate(progress: p)
            XCTAssertGreaterThanOrEqual(sample.thumbPosition, previousThumb)
            previousThumb = sample.thumbPosition
        }
        let gentleOvershoot = JadeEclipseTogglePhaseState.evaluate(progress: 1.04)
        XCTAssertGreaterThan(gentleOvershoot.thumbPosition, 1.0)
        XCTAssertLessThanOrEqual(gentleOvershoot.thumbPosition, 1.016)
        XCTAssertEqual(JadeEclipseTogglePhaseState.evaluate(progress: -0.4), light)
        XCTAssertEqual(JadeEclipseTogglePhaseState.evaluate(progress: 1.6), dark)

        // Offscreen snapshot render verification across Light, Transit, Totality, and Dark keyframes,
        // covering Celadon, Obsidian Gold, multi-accent stones, and flat (Reduce Transparency / Increase Contrast).
        for progress: CGFloat in [0.0, 0.25, 0.5, 0.75, 1.0] {
            let snapshotView = JadeEclipseToggleSnapshotView(progress: progress, size: .hero)
                .padding(8)
            let renderer = ImageRenderer(content: snapshotView)
            renderer.scale = 2.0
            let cgImage = renderer.cgImage
            XCTAssertNotNil(cgImage, "Expected non-nil snapshot for progress \(progress)")
            XCTAssertGreaterThan(cgImage?.width ?? 0, 0)
            XCTAssertGreaterThan(cgImage?.height ?? 0, 0)
        }

        let systemVariants: [(CGFloat, JadeMaterial, JadeSurfacePalette, Bool, Bool)] = [
            (0.0, .celadonJade, .celadon, false, false),
            (0.0, .blueWater, .celadon, false, false),
            (0.0, .amberHoney, .celadon, true, false),
            (0.5, .obsidianGold, .obsidianGold, false, false),
            (1.0, .obsidianGold, .obsidianGold, false, false),
            (1.0, .roseHibiscus, .celadon, false, true),
            (1.0, .obsidianGold, .obsidianGold, true, true),
        ]
        for (progress, accent, palette, reduceTransparency, increasedContrast) in systemVariants {
            let snapshotView = JadeEclipseToggleSnapshotView(
                progress: progress,
                size: .compact,
                accent: accent,
                surfacePalette: palette,
                reduceTransparency: reduceTransparency,
                increasedContrast: increasedContrast
            )
            let renderer = ImageRenderer(content: snapshotView)
            renderer.scale = 2.0
            let cgImage = renderer.cgImage
            XCTAssertNotNil(cgImage, "Expected non-nil snapshot for variant (\(progress), \(accent), \(palette))")
            XCTAssertGreaterThan(cgImage?.width ?? 0, 0)
            XCTAssertGreaterThan(cgImage?.height ?? 0, 0)
        }

        for (isDark, preset) in [(false, JadeEclipseToggleSize.compact), (true, .compact), (false, .regular), (true, .hero)] {
            let view = JadeEclipseThemeToggle(
                isDark: isDark,
                size: preset,
                title: "Theme",
                stateValue: isDark ? "Dark" : "Light",
                tooltipPlacement: nil
            ) { _, _ in }
                .padding(4)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2.0
            let cgImage = renderer.cgImage
            XCTAssertNotNil(cgImage, "Expected non-nil ImageRenderer output for JadeEclipseThemeToggle(\(isDark), \(preset))")
            XCTAssertGreaterThan(cgImage?.width ?? 0, 0)
            XCTAssertGreaterThan(cgImage?.height ?? 0, 0)
        }
    }

    func testWindowPortalGeometryValidationFallbackAndDistortionCorrection() {
        let primaryScreen = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let externalScreen = CGRect(x: 1728, y: 0, width: 2560, height: 1440)
        let targetFrame = CGRect(x: 264, y: 158, width: 1200, height: 800)

        let resolved = JadeWindowPortalGeometry.resolveDisplayFrame(
            targetFrame: targetFrame,
            screens: [primaryScreen, externalScreen]
        )
        XCTAssertEqual(resolved, primaryScreen)

        // Same-display valid card source passes validation.
        let cardRect = CGRect(x: 420, y: 520, width: 240, height: 140)
        let valid = JadeWindowPortalGeometry.validateSourceRect(
            cardRect,
            targetFrame: targetFrame,
            screenFrame: primaryScreen
        )
        XCTAssertEqual(valid, cardRect)

        // Cross-display, degenerate, and nil sources all trigger Zero-Rect Fallback (`nil`).
        let remoteCard = CGRect(x: 2200, y: 500, width: 200, height: 120)
        XCTAssertNil(
            JadeWindowPortalGeometry.validateSourceRect(
                remoteCard,
                targetFrame: targetFrame,
                screenFrame: primaryScreen
            )
        )
        XCTAssertNil(
            JadeWindowPortalGeometry.validateSourceRect(
                CGRect(x: 100, y: 100, width: 2, height: 2),
                targetFrame: targetFrame,
                screenFrame: primaryScreen
            )
        )
        XCTAssertNil(
            JadeWindowPortalGeometry.validateSourceRect(
                nil,
                targetFrame: targetFrame,
                screenFrame: primaryScreen
            )
        )

        // AppKit bottom-left -> SwiftUI top-left conversion.
        let sourceLocal = JadeWindowPortalGeometry.localRect(forScreenRect: cardRect, inScreenFrame: primaryScreen)
        let targetLocal = JadeWindowPortalGeometry.localRect(forScreenRect: targetFrame, inScreenFrame: primaryScreen)
        XCTAssertEqual(sourceLocal.minX, 420, accuracy: 0.01)
        XCTAssertEqual(sourceLocal.minY, 1117 - 660, accuracy: 0.01)

        // Pose at t = 0: matches source rect & corner radius with aspect-fill uniform FLIP scale (no X/Y stretch).
        let startPose = JadeWindowPortalGeometry.pose(
            progress: 0,
            sourceLocal: sourceLocal,
            targetLocal: targetLocal,
            sourceCornerRadius: 16,
            targetCornerRadius: 21,
            hasSourceThumbnail: true,
            isFallback: false,
            isClosing: false
        )
        XCTAssertEqual(startPose.containerRect.width, sourceLocal.width, accuracy: 0.01)
        XCTAssertEqual(startPose.containerRect.height, sourceLocal.height, accuracy: 0.01)
        XCTAssertEqual(startPose.cornerRadius, 16, accuracy: 0.01)
        XCTAssertEqual(startPose.targetUniformScale, max(240.0 / 1200.0, 140.0 / 800.0), accuracy: 0.0001)
        XCTAssertEqual(startPose.sourceOpacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(startPose.targetOpacity, 0.0, accuracy: 0.001)

        // Pose at t = 1: pixel-exact 1:1 target match with 1.0 uniform scale and completed content swap.
        let endPose = JadeWindowPortalGeometry.pose(
            progress: 1,
            sourceLocal: sourceLocal,
            targetLocal: targetLocal,
            sourceCornerRadius: 16,
            targetCornerRadius: 21,
            hasSourceThumbnail: true,
            isFallback: false,
            isClosing: false
        )
        XCTAssertEqual(endPose.containerRect.width, targetLocal.width, accuracy: 0.01)
        XCTAssertEqual(endPose.containerRect.height, targetLocal.height, accuracy: 0.01)
        XCTAssertEqual(endPose.cornerRadius, 21, accuracy: 0.01)
        XCTAssertEqual(endPose.targetUniformScale, 1.0, accuracy: 0.0001)
        XCTAssertEqual(endPose.targetOpacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(endPose.sourceOpacity, 0.0, accuracy: 0.001)

        // Fallback pose uses pure fade with zero source layer.
        let fallbackRect = JadeWindowPortalGeometry.fallbackRect(for: targetFrame)
        XCTAssertLessThan(fallbackRect.width, targetFrame.width)
        let fallbackMid = JadeWindowPortalGeometry.pose(
            progress: 0.5,
            sourceLocal: JadeWindowPortalGeometry.localRect(forScreenRect: fallbackRect, inScreenFrame: primaryScreen),
            targetLocal: targetLocal,
            sourceCornerRadius: 21,
            targetCornerRadius: 21,
            hasSourceThumbnail: false,
            isFallback: true,
            isClosing: true
        )
        XCTAssertEqual(fallbackMid.containerOpacity, 0.5, accuracy: 0.001)
        XCTAssertEqual(fallbackMid.targetOpacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(fallbackMid.sourceOpacity, 0.0, accuracy: 0.001)
    }

    func testWindowPortalCoordinatorOpenInterceptCloseRetargetAndImmediateTeardown() {
        let coordinator = JadeWindowPortalCoordinator()
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let targetRect = CGRect(
            x: screenFrame.midX - 240,
            y: screenFrame.midY - 160,
            width: 480,
            height: 320
        )
        let window = NSWindow(
            contentRect: targetRect,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer {
            coordinator.cancelAllImmediately()
            window.orderOut(nil)
        }

        @MainActor
        final class AnchorProbeState {
            var queryCount = 0
            var anchorVisible = true
        }
        let probe = AnchorProbeState()
        let sourceRect = CGRect(
            x: screenFrame.midX - 60,
            y: screenFrame.maxY - 90,
            width: 120,
            height: 44
        )
        let source = WindowLaunchSource(id: "test.island", cornerRadius: 18) {
            probe.queryCount += 1
            return probe.anchorVisible ? sourceRect : nil
        }

        // Reduce Motion and .reduced bypass portal completely and suppress AppKit's default window animation.
        @MainActor
        final class CompletionState {
            var completed = false
        }
        let completionState = CompletionState()
        coordinator.present(
            window: window,
            source: source,
            activate: false,
            rhythm: .spring,
            reduceMotion: true
        ) {
            completionState.completed = true
        }
        XCTAssertTrue(completionState.completed)
        XCTAssertEqual(coordinator.activeFlightCount, 0)
        XCTAssertEqual(window.animationBehavior, .none)
        XCTAssertEqual(coordinator.boundSourceID(for: window), "test.island")

        coordinator.present(
            window: window,
            source: source,
            activate: false,
            rhythm: .reduced,
            reduceMotion: false
        )
        XCTAssertEqual(coordinator.activeFlightCount, 0)

        // Normal spring open launches a Screen-Space Portal flight.
        guard !NSScreen.screens.isEmpty else { return }
        coordinator.present(
            window: window,
            source: source,
            activate: false,
            rhythm: .spring,
            reduceMotion: false
        )
        XCTAssertEqual(coordinator.activeFlightCount, 1)
        XCTAssertEqual(coordinator.flightDirection(for: window), .opening)
        let openGen = coordinator.flightGeneration(for: window)
        XCTAssertNotNil(openGen)
        XCTAssertEqual(probe.queryCount, 1)

        // Mid-open Close Interception (`Esc` / `⌘W`): returns `false`, re-queries anchor, bumps generation,
        // and retargets the SAME flight to `.closing` with Zero-Rect Fallback when anchor vanished.
        probe.anchorVisible = false
        let allowImmediateClose = coordinator.interceptClose(
            window: window,
            rhythm: .spring,
            reduceMotion: false
        ) {}
        XCTAssertFalse(allowImmediateClose)
        XCTAssertEqual(coordinator.activeFlightCount, 1)
        XCTAssertEqual(coordinator.flightDirection(for: window), .closing)
        let closeGen = coordinator.flightGeneration(for: window)
        XCTAssertGreaterThan(closeGen ?? 0, openGen ?? 0)
        XCTAssertEqual(probe.queryCount, 2)

        // Mid-close Re-Open Retargeting: bumps generation and reverses back to `.opening` on the same panel.
        coordinator.present(
            window: window,
            source: source,
            activate: false,
            rhythm: .snappy,
            reduceMotion: false
        )
        XCTAssertEqual(coordinator.activeFlightCount, 1)
        XCTAssertEqual(coordinator.flightDirection(for: window), .opening)
        let reopenGen = coordinator.flightGeneration(for: window)
        XCTAssertGreaterThan(reopenGen ?? 0, closeGen ?? 0)

        // Mist / Quit immediate teardown clears everything synchronously and restores alphaValue = 1.
        coordinator.cancelAllImmediately()
        XCTAssertEqual(coordinator.activeFlightCount, 0)
        XCTAssertEqual(window.alphaValue, 1.0, accuracy: 0.001)

        // Reduce Motion close interception allows immediate AppKit close (`true`).
        XCTAssertTrue(
            coordinator.interceptClose(
                window: window,
                rhythm: .spring,
                reduceMotion: true
            ) {}
        )
    }

    func testMakeCASpringAnimationMatchesClosedFormWWDC23Physics() {
        let spec = Spring(duration: 0.40, bounce: 0.08)
        let anim = JadeMotion.makeCASpringAnimation(
            keyPath: "transform",
            spring: spec,
            reduceMotion: false,
            rhythm: .spring
        )
        XCTAssertNotNil(anim)
        if let anim {
            let twoPi = 2.0 * Double.pi
            let expectedStiffness = pow(twoPi / 0.40, 2.0)
            let expectedDamping = (4.0 * Double.pi * (1.0 - 0.08)) / 0.40
            XCTAssertEqual(anim.mass, 1.0, accuracy: 0.0001)
            XCTAssertEqual(anim.stiffness, expectedStiffness, accuracy: 0.05)
            XCTAssertEqual(anim.damping, expectedDamping, accuracy: 0.05)
            XCTAssertGreaterThan(anim.duration, 0.35)
        }

        // Snappy rhythm compresses duration (raises stiffness).
        let snappy = JadeMotion.makeCASpringAnimation(
            keyPath: "transform",
            spring: spec,
            reduceMotion: false,
            rhythm: .snappy
        )
        XCTAssertNotNil(snappy)
        if let anim, let snappy {
            XCTAssertGreaterThan(snappy.stiffness, anim.stiffness)
        }

        // Reduce Motion and .reduced disable spring animation cleanly.
        XCTAssertNil(
            JadeMotion.makeCASpringAnimation(
                keyPath: "transform",
                spring: spec,
                reduceMotion: true,
                rhythm: .spring
            )
        )
        XCTAssertNil(
            JadeMotion.makeCASpringAnimation(
                keyPath: "transform",
                spring: spec,
                reduceMotion: false,
                rhythm: .reduced
            )
        )
    }

    func testDirectPortalGeometryProducesBoundedAnchoredTransforms() {
        let targetFrame = CGRect(x: 200, y: 120, width: 1200, height: 800)
        let contentBounds = CGRect(origin: .zero, size: targetFrame.size)

        // Zero-Rect Fallback (nil source): centered anchor, gentle vertical lift, 0.92 scale.
        let fallback = JadeWindowPortalGeometry.directPortalSpec(
            sourceRect: nil,
            targetFrame: targetFrame,
            contentBounds: contentBounds,
            isFlipped: false,
            sourceCornerRadius: 16
        )
        XCTAssertTrue(fallback.isFallback)
        XCTAssertEqual(fallback.localAnchor.x, 600, accuracy: 0.001)
        XCTAssertEqual(fallback.localAnchor.y, 400, accuracy: 0.001)
        XCTAssertEqual(fallback.translation.width, 0, accuracy: 0.001)
        XCTAssertEqual(fallback.translation.height, -12, accuracy: 0.001)
        XCTAssertEqual(fallback.scale, 0.92, accuracy: 0.001)

        // Far off-window top-center Island notch source: anchor clamps inside [4%, 96%] and iPhone-like zoom travel is bounded.
        let farSource = CGRect(x: 750, y: 1350, width: 140, height: 38)
        let anchored = JadeWindowPortalGeometry.directPortalSpec(
            sourceRect: farSource,
            targetFrame: targetFrame,
            contentBounds: contentBounds,
            isFlipped: false,
            sourceCornerRadius: 20
        )
        XCTAssertFalse(anchored.isFallback)
        XCTAssertGreaterThanOrEqual(anchored.localAnchor.x, contentBounds.width * 0.04)
        XCTAssertLessThanOrEqual(anchored.localAnchor.x, contentBounds.width * 0.96)
        XCTAssertGreaterThanOrEqual(anchored.localAnchor.y, contentBounds.height * 0.04)
        XCTAssertLessThanOrEqual(anchored.localAnchor.y, contentBounds.height * 0.96)
        XCTAssertLessThanOrEqual(abs(anchored.translation.width), 280.0)
        XCTAssertLessThanOrEqual(abs(anchored.translation.height), 240.0)
        XCTAssertGreaterThanOrEqual(anchored.scale, 0.24)
        XCTAssertLessThanOrEqual(anchored.scale, 0.68)

        // Identity transform at scale = 1, translation = .zero regardless of anchor point.
        let identitySpec = JadeWindowPortalGeometry.DirectPortalSpec(
            localAnchor: CGPoint(x: 300, y: 600),
            translation: .zero,
            scale: 1.0,
            cornerRadius: 20,
            isFallback: false
        )
        let identity = JadeWindowPortalGeometry.anchoredTransform(
            spec: identitySpec,
            layerBounds: contentBounds,
            layerAnchorPoint: CGPoint(x: 0, y: 0)
        )
        XCTAssertTrue(CATransform3DIsIdentity(identity))
    }

    func testSettingsStoreUpdateAsyncPersistAndFlushDurability() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WeavePivot-AsyncPersistTest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("settings.json")
        let store = SettingsStore(mode: .persistent(fileURL: fileURL), legacyDefaults: nil)

        // Rapid bursts of async-persist mutations update in-memory state immediately without blocking.
        for i in 0..<8 {
            let dark = (i % 2 == 1)
            let updated = store.updateAsyncPersist { prefs in
                prefs.userSettings.appearance.themeMode = dark ? .obsidianDark : .celadonLight
                prefs.userSettings.appearance.backdropStyle = dark ? .silkVeil : .landscape
            }
            XCTAssertEqual(updated.userSettings.appearance.themeMode, dark ? .obsidianDark : .celadonLight)
        }
        XCTAssertEqual(store.current.userSettings.appearance.themeMode, .obsidianDark)
        XCTAssertEqual(store.current.userSettings.appearance.backdropStyle, .silkVeil)

        // Flushing drains all queued coalesced writes durably to disk.
        store.flushPendingPersistence()
        let reloaded = SettingsStore(mode: .persistent(fileURL: fileURL), legacyDefaults: nil)
        XCTAssertEqual(reloaded.current.userSettings.appearance.themeMode, .obsidianDark)
        XCTAssertEqual(reloaded.current.userSettings.appearance.backdropStyle, .silkVeil)
    }

    func testCalloutShadowPaddingZeroOverlapForAllArrowEdges() {
        let tipGap: CGFloat = 2.5
        let anchorRect = CGRect(x: 800, y: 600, width: 32, height: 32)
        let calloutSize = CGSize(width: 200, height: 140)

        // Bottom-attached popover has arrow on `.top`: beak-side padding must stay strictly below `tipGap`
        // so the transparent panel shadow margin never overlaps adjacent toolbar buttons.
        let topPad = JadeCalloutShadowPadding.forElevation(.popover, arrowEdge: .top)
        XCTAssertLessThan(topPad.top, tipGap)
        let calloutOriginBelow = CGPoint(x: anchorRect.midX - calloutSize.width * 0.5, y: anchorRect.minY - tipGap - calloutSize.height)
        let panelBelow = topPad.panelFrame(forCalloutOrigin: calloutOriginBelow, totalSize: calloutSize)
        XCTAssertLessThanOrEqual(panelBelow.maxY, anchorRect.minY)

        // Top-attached popover has arrow on `.bottom`.
        let bottomPad = JadeCalloutShadowPadding.forElevation(.popover, arrowEdge: .bottom)
        XCTAssertLessThan(bottomPad.bottom, tipGap)
        let calloutOriginAbove = CGPoint(x: anchorRect.midX - calloutSize.width * 0.5, y: anchorRect.maxY + tipGap)
        let panelAbove = bottomPad.panelFrame(forCalloutOrigin: calloutOriginAbove, totalSize: calloutSize)
        XCTAssertGreaterThanOrEqual(panelAbove.minY, anchorRect.maxY)

        // Trailing-attached popover has arrow on `.leading`, and leading-attached has arrow on `.trailing`.
        let leadingPad = JadeCalloutShadowPadding.forElevation(.popover, arrowEdge: .leading)
        XCTAssertLessThan(leadingPad.leading, tipGap)
        let trailingPad = JadeCalloutShadowPadding.forElevation(.popover, arrowEdge: .trailing)
        XCTAssertLessThan(trailingPad.trailing, tipGap)

        // Local & screen rect round-trip accuracy.
        let localRect = topPad.calloutLocalRect(forPanelSize: panelBelow.size)
        XCTAssertEqual(localRect.size.width, calloutSize.width, accuracy: 0.001)
        XCTAssertEqual(localRect.size.height, calloutSize.height, accuracy: 0.001)
        let screenRect = topPad.calloutScreenRect(fromPanelFrame: panelBelow)
        XCTAssertEqual(screenRect.origin.x, calloutOriginBelow.x, accuracy: 0.001)
        XCTAssertEqual(screenRect.origin.y, calloutOriginBelow.y, accuracy: 0.001)
    }

    func testCalloutArrowVisualEquivalence() {
        let centeredImplicit = JadeCalloutArrow(edge: .top, offset: nil)
        let centeredExplicit = JadeCalloutArrow(edge: .top, offset: 100.0)
        let slightlyShifted = JadeCalloutArrow(edge: .top, offset: 100.2)
        let noticeablyShifted = JadeCalloutArrow(edge: .top, offset: 112.0)
        let differentEdge = JadeCalloutArrow(edge: .bottom, offset: 100.0)

        XCTAssertTrue(centeredImplicit.isVisuallyEquivalent(to: centeredExplicit, alongSpan: 200.0))
        XCTAssertTrue(centeredImplicit.isVisuallyEquivalent(to: slightlyShifted, alongSpan: 200.0))
        XCTAssertFalse(centeredImplicit.isVisuallyEquivalent(to: noticeablyShifted, alongSpan: 200.0))
        XCTAssertFalse(centeredImplicit.isVisuallyEquivalent(to: differentEdge, alongSpan: 200.0))
    }

    func testFloatingStageAndCalloutHostingViewHitTestPassesThroughShadowMargin() {
        let hostWindow = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 240, height: 180),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        defer { hostWindow.orderOut(nil) }

        let stage = JadeFloatingStageView(frame: NSRect(x: 0, y: 0, width: 240, height: 180))
        let hosted = JadeCalloutHostingView(
            rootView: Rectangle()
                .fill(Color.white)
                .frame(width: 240, height: 180)
        )
        let interactive = NSRect(x: 20, y: 24, width: 200, height: 154)
        hosted.interactiveRect = interactive
        stage.interactiveRect = interactive
        hostWindow.contentView = stage
        stage.mountHostedView(hosted, size: stage.bounds.size)
        stage.layoutSubtreeIfNeeded()

        // Points in the translucent drop-shadow margin return `nil` so clicks fall through cleanly.
        XCTAssertNil(stage.hitTest(NSPoint(x: 5, y: 10)))
        XCTAssertNil(stage.hitTest(NSPoint(x: 120, y: 179)))
        XCTAssertNil(hosted.hitTest(NSPoint(x: 5, y: 10)))

        // Points inside the visible callout body hit the hosted view.
        XCTAssertNotNil(stage.hitTest(NSPoint(x: 120, y: 90)))
        XCTAssertNotNil(hosted.hitTest(NSPoint(x: 120, y: 90)))
        XCTAssertTrue(hosted.acceptsFirstMouse(for: nil))
    }

    func testPopoverPresenterZeroRectGuardAndDirectCrossButtonSwitching() throws {
        let presenter = JadePopoverPresenter.shared
        presenter.dismiss(animated: false)

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let hostWindow = NSWindow(
            contentRect: NSRect(x: screenFrame.midX - 300, y: screenFrame.midY - 200, width: 600, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        hostWindow.contentView = contentView

        let zeroAnchor = NSView(frame: .zero)
        let anchorA = NSView(frame: NSRect(x: 420, y: 340, width: 32, height: 32))
        let anchorB = NSView(frame: NSRect(x: 454, y: 340, width: 32, height: 32))
        contentView.addSubview(zeroAnchor)
        contentView.addSubview(anchorA)
        contentView.addSubview(anchorB)
        hostWindow.orderBack(nil)

        let tokenZero = UUID()
        let tokenA = UUID()
        let tokenB = UUID()
        defer {
            presenter.dismiss(animated: false)
            presenter.releaseCache(token: tokenZero)
            presenter.releaseCache(token: tokenA)
            presenter.releaseCache(token: tokenB)
            hostWindow.orderOut(nil)
        }

        // 1. A 0x0 anchor must NEVER wedge `isVisible = true` into an invisible stuck state.
        presenter.presentOrUpdate(
            token: tokenZero,
            from: zeroAnchor,
            preferredEdge: .bottom,
            accentMaterial: .imperialEmerald,
            content: Text("Zero").frame(width: 140, height: 60)
        ) {}
        XCTAssertFalse(presenter.isVisible)
        XCTAssertFalse(presenter.isShowing(token: tokenZero))

        // 2. Present popover A from button A.
        var dismissedACount = 0
        presenter.presentOrUpdate(
            token: tokenA,
            from: anchorA,
            preferredEdge: .bottom,
            accentMaterial: .imperialEmerald,
            content: Text("Popover A").padding(12).frame(width: 180, height: 90)
        ) {
            dismissedACount += 1
        }
        XCTAssertTrue(presenter.isVisible)
        XCTAssertTrue(presenter.isShowing(token: tokenA))
        let anchorAScreen = hostWindow.convertToScreen(anchorA.convert(anchorA.bounds, to: nil))
        let panelFrameA = try XCTUnwrap(presenter.currentPanelFrame)
        XCTAssertLessThanOrEqual(panelFrameA.maxY, anchorAScreen.minY + 0.01)

        // 3. Switch directly to adjacent button B without intermediate dismiss: A's onDismiss fires once,
        // B becomes active immediately, and the panel never overlaps button B.
        var dismissedBCount = 0
        presenter.presentOrUpdate(
            token: tokenB,
            from: anchorB,
            preferredEdge: .bottom,
            accentMaterial: .imperialEmerald,
            content: Text("Popover B").padding(12).frame(width: 190, height: 100)
        ) {
            dismissedBCount += 1
        }
        XCTAssertEqual(dismissedACount, 1)
        XCTAssertEqual(dismissedBCount, 0)
        XCTAssertTrue(presenter.isVisible)
        XCTAssertFalse(presenter.isShowing(token: tokenA))
        XCTAssertTrue(presenter.isShowing(token: tokenB))
        let anchorBScreen = hostWindow.convertToScreen(anchorB.convert(anchorB.bounds, to: nil))
        let panelFrameB = try XCTUnwrap(presenter.currentPanelFrame)
        XCTAssertLessThanOrEqual(panelFrameB.maxY, anchorBScreen.minY + 0.01)

        // 4. Dismiss clears active state cleanly and invokes B's onDismiss once.
        presenter.dismiss(animated: false)
        XCTAssertEqual(dismissedBCount, 1)
        XCTAssertFalse(presenter.isVisible)
    }

    func testJadeWarmTabDeckCachingEvictionAndHiddenSlots() {
        let deck = JadeWarmTabDeckView<String, Int, Text>(
            frame: NSRect(x: 0, y: 0, width: 640, height: 420)
        )
        var buildCounts: [String: Int] = [:]
        let builder: @MainActor (String) -> Text = { key in
            buildCounts[key, default: 0] += 1
            return Text(key)
        }

        // Initial cold mount builds only tab A; no other slots exist.
        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "theme-light",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.cachedSlotCount, 1)
        XCTAssertEqual(deck.visibleSlotCount, 1)
        XCTAssertEqual(deck.isSlotHidden(for: "A"), false)
        XCTAssertEqual(buildCounts["A"], 1)

        // Switching to B mounts B and hides A (zero SwiftUI rebuild on A).
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "theme-light",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.cachedSlotCount, 2)
        XCTAssertEqual(deck.visibleSlotCount, 1)
        XCTAssertEqual(deck.isSlotHidden(for: "A"), true)
        XCTAssertEqual(deck.isSlotHidden(for: "B"), false)
        XCTAssertEqual(buildCounts["B"], 1)

        // Warm switch back to A with identical invalidationToken must NOT rebuild A's SwiftUI tree.
        deck.apply(
            activeKey: "A",
            direction: -1,
            evictionSignature: "theme-light",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.cachedSlotCount, 2)
        XCTAssertEqual(deck.visibleSlotCount, 1)
        XCTAssertEqual(deck.isSlotHidden(for: "A"), false)
        XCTAssertEqual(deck.isSlotHidden(for: "B"), true)
        XCTAssertEqual(buildCounts["A"], 1, "Warm tab switch with unchanged invalidation token must skip rootView rebuild")

        // Changing invalidationToken rebuilds only the currently visible tab (A), not hidden tab B.
        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "theme-light",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: true,
            pageBuilder: builder
        )
        XCTAssertEqual(buildCounts["A"], 2)
        XCTAssertEqual(buildCounts["B"], 1)

        // Changing evictionSignature (e.g., theme/backdrop change) evicts hidden slots immediately.
        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "theme-dark",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: true,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.cachedSlotCount, 1)
        XCTAssertTrue(deck.isSlotCached(for: "A"))
        XCTAssertFalse(deck.isSlotCached(for: "B"))
    }

    func testPortalHostingContainerControllerIsolatesStageLayer() {
        let controller = JadePortalHostingContainerController(
            rootView: Text("Portal Stage").frame(width: 300, height: 200)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 400, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = controller
        defer { window.orderOut(nil) }

        XCTAssertNotNil(window.contentViewController as? JadePortalStageProviding)
        let stage = controller.portalAnimStageView
        XCTAssertTrue(stage.wantsLayer)
        XCTAssertNotNil(stage.layer)
        // Stage must be a plain NSView wrapping the hosted SwiftUI view, not the NSHostingView itself.
        XCTAssertTrue(type(of: stage) == NSView.self)
        XCTAssertEqual(stage.subviews.count, 1)
        XCTAssertTrue(stage.superview === window.contentView)
    }

    func testJadeWarmTabDeckVisibilityIsolationAndEvictInactiveSlots() {
        let deck = JadeWarmTabDeckView<String, Int, Text>(
            frame: NSRect(x: 0, y: 0, width: 640, height: 420)
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = deck
        defer { window.orderOut(nil) }

        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true
        ) { Text($0) }

        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true
        ) { Text($0) }

        XCTAssertEqual(deck.cachedSlotCount, 2)
        XCTAssertEqual(deck.isSlotHidden(for: "A"), true)
        XCTAssertEqual(deck.isSlotHidden(for: "B"), false)

        // Resting-hidden slot stage reports effectively invisible via shared hierarchy helper.
        let hiddenStages = deck.subviews.compactMap { $0 as? JadeWarmTabSlotStageView }.filter(\.isRestingHidden)
        let activeStages = deck.subviews.compactMap { $0 as? JadeWarmTabSlotStageView }.filter { !$0.isRestingHidden }
        XCTAssertEqual(hiddenStages.count, 1)
        XCTAssertEqual(activeStages.count, 1)
        XCTAssertFalse(hiddenStages[0].jadeIsEffectivelyVisibleInHierarchy)
        XCTAssertTrue(activeStages[0].jadeIsEffectivelyVisibleInHierarchy)
        XCTAssertNil(hiddenStages[0].hitTest(NSPoint(x: 20, y: 20)))

        // `evictInactiveSlots()` reclaims resting hidden tabs while keeping the active tab mounted.
        deck.evictInactiveSlots()
        XCTAssertEqual(deck.cachedSlotCount, 1)
        XCTAssertFalse(deck.isSlotCached(for: "A"))
        XCTAssertTrue(deck.isSlotCached(for: "B"))
    }

    func testJadeWarmTabDeckHorizontalDepthParallaxScrubAndActiveOnlyResize() {
        let deck = JadeWarmTabDeckView<String, Int, Text>(
            frame: NSRect(x: 0, y: 0, width: 420, height: 260)
        )
        var buildCounts: [String: Int] = [:]
        let builder: @MainActor (String) -> Text = { key in
            buildCounts[key, default: 0] += 1
            return Text(key)
        }

        // Initial cold mount at 260 pt height.
        deck.apply(
            activeKey: "activity",
            direction: 1,
            evictionSignature: "island-v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: .horizontalDepthParallax(),
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotStageFrame(for: "activity")?.height, 260)
        XCTAssertEqual(buildCounts["activity"], 1)

        // 1. Live horizontal two-finger scrub translates active CALayer directly with subtle depth scale.
        deck.apply(
            activeKey: "activity",
            direction: 1,
            evictionSignature: "island-v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: .horizontalDepthParallax(),
            interactiveScrubOffsetX: -20,
            pageBuilder: builder
        )
        let scrubTransform = deck.slotLayerTransform(for: "activity")
        XCTAssertNotNil(scrubTransform)
        XCTAssertLessThan(scrubTransform?.m41 ?? 0, -15)
        XCTAssertLessThan(scrubTransform?.m11 ?? 1, 1.0)
        XCTAssertEqual(buildCounts["activity"], 1, "Live horizontal scrub must not rebuild SwiftUI slot")

        // 2. Cancelling scrub back to 0 attaches GPU CASpringAnimation snap-back to identity.
        deck.apply(
            activeKey: "activity",
            direction: 1,
            evictionSignature: "island-v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: .horizontalDepthParallax(),
            interactiveScrubOffsetX: 0,
            pageBuilder: builder
        )
        XCTAssertTrue(deck.slotHasActiveTransformAnimation(for: "activity"))
        XCTAssertTrue(CATransform3DEqualToTransform(deck.slotLayerTransform(for: "activity") ?? CATransform3DMakeScale(0, 0, 0), CATransform3DIdentity))

        // 3. Switch to shorter compartment (178 pt) with flick velocity: both slots animate on GPU
        //    and resizing the deck must only resize the active slot, never squashing the exiting slot.
        deck.frame = NSRect(x: 0, y: 0, width: 420, height: 178)
        deck.apply(
            activeKey: "shelf",
            direction: 1,
            evictionSignature: "island-v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: .horizontalDepthParallax(),
            interactiveScrubOffsetX: 0,
            releaseVelocityPtPerSec: 360,
            pageBuilder: builder
        )
        deck.layout()

        XCTAssertEqual(deck.isSlotActive(for: "activity"), false)
        XCTAssertEqual(deck.isSlotActive(for: "shelf"), true)
        XCTAssertTrue(deck.slotHasActiveTransformAnimation(for: "activity"))
        XCTAssertTrue(deck.slotHasActiveTransformAnimation(for: "shelf"))
        XCTAssertEqual(deck.slotStageFrame(for: "shelf")?.height, 178)
        XCTAssertEqual(deck.slotStageFrame(for: "activity")?.height, 260, "Exiting slot frame must stay frozen during Island height breathing")

        // 4. Mid-flight C¹ switch back to "activity" must reuse warm slot without SwiftUI rebuild.
        deck.frame = NSRect(x: 0, y: 0, width: 420, height: 260)
        deck.apply(
            activeKey: "activity",
            direction: -1,
            evictionSignature: "island-v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: .horizontalDepthParallax(),
            pageBuilder: builder
        )
        deck.layout()

        XCTAssertEqual(buildCounts["activity"], 1, "Mid-flight warm retargeting must not rebuild cached compartment")
        XCTAssertEqual(deck.isSlotActive(for: "activity"), true)
        XCTAssertEqual(deck.slotStageFrame(for: "activity")?.height, 260)
    }

    func testSettingsStoreAsyncPersistNeverOverwritesNewerMutation() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-settings-race-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("settings.json")
        let store = SettingsStore(mode: .persistent(fileURL: fileURL))
        defer { store.flushPendingPersistence() }

        // Fire rapid async persist updates interleaved with a final authoritative update.
        for i in 1...12 {
            store.updateAsyncPersist { $0.disabledPluginIDs = ["probe.async.\(i)"] }
        }
        let expected: Set<String> = ["probe.final.777"]
        try store.update { $0.disabledPluginIDs = expected }
        store.flushPendingPersistence()

        // Reload from disk: must see the newest value, never a stale earlier async snapshot.
        let reloaded = SettingsStore(mode: .persistent(fileURL: fileURL))
        XCTAssertEqual(reloaded.current.disabledPluginIDs, expected)
    }

    func testWindowPortalForgetCancelsActiveFlightImmediately() {
        guard !NSScreen.screens.isEmpty else { return }
        let coordinator = JadeWindowPortalCoordinator()
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let window = NSWindow(
            contentRect: CGRect(x: screenFrame.midX - 200, y: screenFrame.midY - 140, width: 400, height: 280),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer {
            coordinator.cancelAllImmediately()
            window.orderOut(nil)
        }

        let source = WindowLaunchSource(id: "test.forget", cornerRadius: 16) {
            CGRect(x: screenFrame.midX - 60, y: screenFrame.maxY - 90, width: 120, height: 44)
        }
        coordinator.present(window: window, source: source, activate: false, rhythm: .spring, reduceMotion: false)
        XCTAssertEqual(coordinator.activeFlightCount, 1)

        // Calling `forget(window:)` mid-flight must tear down the active flight and bridge panel immediately.
        coordinator.forget(window: window)
        XCTAssertEqual(coordinator.activeFlightCount, 0)
        XCTAssertNil(coordinator.boundSourceID(for: window))
    }

    func testJadeFileIconCacheCachesRepeatedFileAndUTTypeLookups() {
        let cache = JadeFileIconCache()
        _ = cache.icon(for: .plainText)
        let missesAfterFirst = cache.missCount
        _ = cache.icon(for: .plainText)
        XCTAssertEqual(cache.missCount, missesAfterFirst)
        XCTAssertGreaterThanOrEqual(cache.hitCount, 1)

        _ = cache.icon(forFilePath: "/tmp/nonexistent-weavepivot-cache-probe.swift")
        let missesAfterPath = cache.missCount
        _ = cache.icon(forFilePath: "/tmp/nonexistent-weavepivot-cache-probe.swift")
        XCTAssertEqual(cache.missCount, missesAfterPath)
        XCTAssertGreaterThanOrEqual(cache.hitCount, 2)
    }

    func testJadeWarmTabDeckLRUEvictionCapsRestingSlots() {
        let deck = JadeWarmTabDeckView<String, Int, Text>(
            frame: NSRect(x: 0, y: 0, width: 640, height: 420)
        )
        let builder: @MainActor (String) -> Text = { Text($0) }

        for (index, key) in ["A", "B", "C", "D"].enumerated() {
            deck.apply(
                activeKey: key,
                direction: index == 0 ? 0 : 1,
                evictionSignature: "v1",
                invalidationToken: 1,
                rhythm: .spring,
                disableMotion: true,
                maxCachedSlots: 2,
                pageBuilder: builder
            )
        }

        // Only the 2 most recently accessed tabs ("C" and "D") remain cached.
        XCTAssertEqual(deck.cachedSlotCount, 2)
        XCTAssertFalse(deck.isSlotCached(for: "A"))
        XCTAssertFalse(deck.isSlotCached(for: "B"))
        XCTAssertTrue(deck.isSlotCached(for: "C"))
        XCTAssertTrue(deck.isSlotCached(for: "D"))
    }

    func testJadeScrollActivitySuppressesHoverEnterDuringLiveScroll() {
        let activity = JadeScrollActivity.shared
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        var hovered = false

        // At rest: hover-enter and hover-exit behave normally.
        XCTAssertFalse(activity.isScrolling)
        activity.applyHover(true, to: &hovered)
        XCTAssertTrue(hovered)

        // Start live scroll: hover-exit clears immediately, hover-enter is suppressed.
        NotificationCenter.default.post(
            name: NSScrollView.willStartLiveScrollNotification,
            object: scrollView
        )
        XCTAssertTrue(activity.isScrolling)
        activity.applyHover(false, to: &hovered)
        XCTAssertFalse(hovered)
        activity.applyHover(true, to: &hovered)
        XCTAssertFalse(hovered, "Hover-enter must be suppressed while scrolling")

        // End live scroll: hover-enter works again immediately.
        NotificationCenter.default.post(
            name: NSScrollView.didEndLiveScrollNotification,
            object: scrollView
        )
        XCTAssertFalse(activity.isScrolling)
        activity.applyHover(true, to: &hovered)
        XCTAssertTrue(hovered)
    }

    func testJadeWarmTabDeckPrewarmRebuildsOnceWhenFirstShownThenStaysWarm() {
        let deck = JadeWarmTabDeckView<String, Int, Text>(
            frame: NSRect(x: 0, y: 0, width: 420, height: 240)
        )
        var buildCounts: [String: Int] = [:]
        let builder: @MainActor (String) -> Text = { key in
            buildCounts[key, default: 0] += 1
            return Text(key)
        }

        // Mount initial active compartment ("activity") with maxCachedSlots = 4.
        deck.apply(
            activeKey: "activity",
            direction: 0,
            evictionSignature: "island-v2",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true,
            transitionStyle: .horizontalDepthParallax(),
            maxCachedSlots: 4,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.cachedSlotCount, 1)
        XCTAssertEqual(deck.visibleSlotCount, 1)
        XCTAssertEqual(buildCounts["activity"], 1)

        // Prewarm sibling compartments ("shelf", "clipboard") offscreen while "activity" stays active.
        deck.prewarmSlotIfNeeded(key: "shelf", invalidationToken: 1, pageBuilder: builder)
        deck.prewarmSlotIfNeeded(key: "clipboard", invalidationToken: 1, pageBuilder: builder)
        XCTAssertEqual(deck.cachedSlotCount, 3)
        XCTAssertEqual(deck.visibleSlotCount, 1)
        XCTAssertEqual(deck.isSlotHidden(for: "activity"), false)
        XCTAssertEqual(deck.isSlotHidden(for: "shelf"), true)
        XCTAssertEqual(deck.isSlotHidden(for: "clipboard"), true)
        XCTAssertEqual(buildCounts["shelf"], 1)
        XCTAssertEqual(buildCounts["clipboard"], 1)

        // Repeated prewarm on an already cached slot is a zero-cost no-op.
        deck.prewarmSlotIfNeeded(key: "shelf", invalidationToken: 1, pageBuilder: builder)
        XCTAssertEqual(buildCounts["shelf"], 1)

        // The off-window prewarm may not evaluate lazy SwiftUI body closures. Rebuild once
        // after the slot becomes visible so its content can instantiate.
        deck.apply(
            activeKey: "shelf",
            direction: 1,
            evictionSignature: "island-v2",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true,
            transitionStyle: .horizontalDepthParallax(),
            maxCachedSlots: 4,
            pageBuilder: builder
        )
        XCTAssertEqual(buildCounts["shelf"], 2, "First visible switch must evaluate a prewarmed slot once more")
        XCTAssertEqual(deck.isSlotActive(for: "shelf"), true)
        XCTAssertEqual(deck.isSlotHidden(for: "activity"), true)

        deck.apply(
            activeKey: "activity",
            direction: -1,
            evictionSignature: "island-v2",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true,
            transitionStyle: .horizontalDepthParallax(),
            maxCachedSlots: 4,
            pageBuilder: builder
        )
        XCTAssertEqual(buildCounts["shelf"], 2, "Returning to a warmed page must keep the cached hierarchy")
    }

    func testJadeWarmTabDeckParksRestingHiddenAndPrewarmedSlotsOffWindow() {
        let deckFrame = NSRect(x: 0, y: 0, width: 640, height: 420)
        let deck = JadeWarmTabDeckView<String, Int, Text>(frame: deckFrame)
        let window = NSWindow(
            contentRect: deckFrame,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = deck
        defer { window.orderOut(nil) }

        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true
        ) { Text($0) }

        // Prewarmed off-screen tab stays `isHidden == false` with full size (preserving CABackingStore)
        // while parked off-window with zero opacity so its AppKit cursor rects / `.pointerStyle` never bleed onto tab A.
        deck.prewarmSlotIfNeeded(key: "C", invalidationToken: 1) { Text($0) }
        let prewarmedFrame = deck.slotStageFrame(for: "C")
        XCTAssertNotNil(prewarmedFrame)
        XCTAssertGreaterThanOrEqual(prewarmedFrame?.origin.x ?? 0, 100_000)
        XCTAssertEqual(prewarmedFrame?.size, deckFrame.size)
        XCTAssertEqual(deck.isSlotHidden(for: "C"), true)

        // Switching to B with reduced motion settles A immediately and parks A off-window while B sits at (0, 0).
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true
        ) { Text($0) }

        let hiddenAFrame = deck.slotStageFrame(for: "A")
        let activeBFrame = deck.slotStageFrame(for: "B")
        XCTAssertGreaterThanOrEqual(hiddenAFrame?.origin.x ?? 0, 100_000)
        XCTAssertEqual(hiddenAFrame?.size, deckFrame.size)
        XCTAssertEqual(activeBFrame, deckFrame)

        // Switching back to prewarmed C restores its frame origin to (0, 0) immediately.
        deck.apply(
            activeKey: "C",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: true
        ) { Text($0) }
        XCTAssertEqual(deck.slotStageFrame(for: "C"), deckFrame)
        XCTAssertGreaterThanOrEqual(deck.slotStageFrame(for: "B")?.origin.x ?? 0, 100_000)

        // Rapid C -> A -> B switch with motion enabled must immediately park C so only B (and exiting A) remain unparked.
        deck.apply(
            activeKey: "A",
            direction: -1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: .horizontalDepthParallax()
        ) { Text($0) }
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: .horizontalDepthParallax()
        ) { Text($0) }
        XCTAssertEqual(deck.isSlotHidden(for: "C"), true, "Rapid C -> A -> B switch must immediately park C")
        XCTAssertGreaterThanOrEqual(deck.slotStageFrame(for: "C")?.origin.x ?? 0, 100_000)
        XCTAssertEqual(deck.isSlotHidden(for: "B"), false)
        XCTAssertEqual(deck.slotStageFrame(for: "B")?.origin, .zero)
    }

    func testJadeActiveCursorCoordinatorGeometryResolutionAndIsolation() {
        let coordinator = JadeActiveCursorCoordinator.shared
        coordinator.resetForTesting()
        defer { coordinator.resetForTesting() }

        let islandPanel = NSPanel(
            contentRect: NSRect(x: 200, y: 200, width: 320, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        islandPanel.isReleasedWhenClosed = false
        islandPanel.level = .statusBar
        let islandRoot = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 220))
        islandRoot.wantsLayer = true
        islandPanel.contentView = islandRoot

        let searchWell = NSView(frame: NSRect(x: 20, y: 20, width: 160, height: 120))
        let resizeHandle = NSView(frame: NSRect(x: 110, y: 10, width: 36, height: 28))
        searchWell.addSubview(resizeHandle)
        islandRoot.addSubview(searchWell)

        let inactiveTabRegion = NSView(frame: NSRect(x: 20, y: 20, width: 160, height: 120))
        islandRoot.addSubview(inactiveTabRegion)
        let inactiveActivity = JadeWarmTabSlotActivity(isActive: false)

        let textView = NSTextView(frame: NSRect(x: 200, y: 20, width: 100, height: 80))
        textView.isEditable = true
        islandRoot.addSubview(textView)

        let legacyButtonView = NSView(frame: NSRect(x: 200, y: 130, width: 80, height: 32))
        islandRoot.addSubview(legacyButtonView)

        let searchToken = UUID()
        let resizeToken = UUID()
        let inactiveToken = UUID()
        let legacyPointerToken = UUID()
        let legacyGrabToken = UUID()

        islandPanel.orderFrontRegardless()
        defer { islandPanel.orderOut(nil) }

        // Plan A (macOS HIG KISS): `.pointer` and idle `.grab` normalize to `.automatic`
        // and never register regions or attach window monitors.
        coordinator.registerRegion(token: legacyPointerToken, view: legacyButtonView, style: .pointer)
        coordinator.registerRegion(token: legacyGrabToken, view: legacyButtonView, style: .grab)
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 0)
        XCTAssertEqual(coordinator.registeredRegionCount, 0)

        coordinator.registerRegion(token: searchToken, view: searchWell, style: .text)
        coordinator.registerRegion(token: resizeToken, view: resizeHandle, style: .resizeHorizontal)
        coordinator.registerRegion(
            token: inactiveToken,
            view: inactiveTabRegion,
            style: .resizeVertical,
            warmTabActivity: inactiveActivity
        )

        // Single shared monitor per panel regardless of how many semantic cursor regions are mounted.
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 1)
        XCTAssertEqual(coordinator.registeredRegionCount, 3)

        // 1. Search well -> .text (inactive warm-tab .resizeVertical region is ignored).
        let searchPoint = islandPanel.convertPoint(toScreen: NSPoint(x: 50, y: 80))
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: searchPoint, respectWindowServerTopmost: false),
            .text
        )

        // 2. Inner resize handle nested inside search well -> .resizeHorizontal outranks .text.
        let handlePoint = islandPanel.convertPoint(toScreen: NSPoint(x: 145, y: 40))
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: handlePoint, respectWindowServerTopmost: false),
            .resizeHorizontal
        )

        // 3. Bare editable NSTextView -> .text preserved automatically.
        let textPoint = islandPanel.convertPoint(toScreen: NSPoint(x: 240, y: 60))
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: textPoint, respectWindowServerTopmost: false),
            .text
        )

        // 4. Empty interactive panel background -> nil (releases panel cursor ownership so AppKit /
        //    VisionKit / native controls keep full control without fighting `NSCursor.arrow.set()`).
        let emptyPoint = islandPanel.convertPoint(toScreen: NSPoint(x: 280, y: 180))
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: emptyPoint, respectWindowServerTopmost: false)
        )

        // 5. Outside panel bounds -> nil (never hijacks external app cursor).
        let outsidePoint = NSPoint(x: 20, y: 20)
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: outsidePoint, respectWindowServerTopmost: false)
        )

        // 6. Flipping `ignoresMouseEvents = true` or `alphaValue = 0` immediately drops cursor ownership.
        islandPanel.ignoresMouseEvents = true
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: handlePoint, respectWindowServerTopmost: false)
        )
        islandPanel.ignoresMouseEvents = false
        islandPanel.alphaValue = 0
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: handlePoint, respectWindowServerTopmost: false)
        )
        islandPanel.alphaValue = 1

        // 7. Higher-level overlapping panel (e.g. Popover with text input above Island) wins at overlap coordinates.
        let overlayPanel = NSPanel(
            contentRect: NSRect(x: 210, y: 210, width: 140, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        overlayPanel.isReleasedWhenClosed = false
        overlayPanel.level = NSWindow.Level(rawValue: islandPanel.level.rawValue + 2)
        let overlayRoot = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 140))
        let overlayResize = NSView(frame: NSRect(x: 10, y: 10, width: 120, height: 120))
        overlayRoot.addSubview(overlayResize)
        overlayPanel.contentView = overlayRoot
        overlayPanel.orderFrontRegardless()
        defer { overlayPanel.orderOut(nil) }

        let overlayToken = UUID()
        coordinator.registerRegion(token: overlayToken, view: overlayResize, style: .resizeVertical)
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 2)
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: searchPoint, respectWindowServerTopmost: false),
            .resizeVertical
        )

        // 8. Active drag override (.grabbing) persists even outside panels and releases cleanly.
        let dragToken = UUID()
        coordinator.setDragOverride(token: dragToken, style: .grabbing)
        XCTAssertEqual(
            coordinator.resolveStyle(atScreenPoint: outsidePoint, respectWindowServerTopmost: false),
            .grabbing
        )
        coordinator.clearDragOverride(token: dragToken)
        XCTAssertNil(
            coordinator.resolveStyle(atScreenPoint: outsidePoint, respectWindowServerTopmost: false)
        )
    }

    func testIslandCompartmentDeckTokenAndSwitcherWidthMetricsStayStable() {
        let appearance = AppearancePreferences()
        let tokenA = IslandCompartmentDeckToken(
            appearance: appearance,
            surfaceStyle: .obsidianGlass,
            rimPalette: .goldenWeft,
            accentMaterial: .imperialEmerald,
            language: .zhHans,
            localizationGeneration: 1,
            reduceMotion: false
        )
        let tokenB = IslandCompartmentDeckToken(
            appearance: appearance,
            surfaceStyle: .obsidianGlass,
            rimPalette: .goldenWeft,
            accentMaterial: .imperialEmerald,
            language: .zhHans,
            localizationGeneration: 1,
            reduceMotion: false
        )
        let tokenDifferentSurface = IslandCompartmentDeckToken(
            appearance: appearance,
            surfaceStyle: .pureObsidian,
            rimPalette: .goldenWeft,
            accentMaterial: .imperialEmerald,
            language: .zhHans,
            localizationGeneration: 1,
            reduceMotion: false
        )
        XCTAssertEqual(tokenA, tokenB)
        XCTAssertNotEqual(tokenA, tokenDifferentSurface)

        // Direct width calculation replaces ViewThatFits double-instantiation and scales monotonically.
        let fullWidth = IslandCompartmentSwitcher.requiredWidth(builtInCount: 4, pluginCount: 0, compact: false)
        let compactWidth = IslandCompartmentSwitcher.requiredWidth(builtInCount: 4, pluginCount: 0, compact: true)
        let withPluginWidth = IslandCompartmentSwitcher.requiredWidth(builtInCount: 4, pluginCount: 1, compact: false)
        XCTAssertGreaterThan(fullWidth, compactWidth)
        XCTAssertGreaterThan(withPluginWidth, fullWidth)
    }

    func testJadeRestingIconCacheCachesRestingActiveEndpointsSeparately() {
        let cache = JadeRestingIconCache.shared
        cache.clear()

        let idleKey = JadeRestingIconCache.cacheKey(
            name: .desk,
            size: 16,
            displayScale: 2.0,
            style: .duoJade,
            material: .imperialEmerald,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .dark,
            progress: 0,
            activeIntensity: 0
        )
        let activeKey = JadeRestingIconCache.cacheKey(
            name: .desk,
            size: 16,
            displayScale: 2.0,
            style: .duoJade,
            material: .imperialEmerald,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .dark,
            progress: 1,
            activeIntensity: 1
        )
        XCTAssertNotEqual(idleKey, activeKey)

        let activeImage1 = cache.restingImage(
            name: .desk,
            size: 16,
            displayScale: 2.0,
            style: .duoJade,
            material: .imperialEmerald,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .dark,
            progress: 1,
            activeIntensity: 1
        )
        XCTAssertNotNil(activeImage1)
        let missesAfterFirst = cache.missCount

        let activeImage2 = cache.restingImage(
            name: .desk,
            size: 16,
            displayScale: 2.0,
            style: .duoJade,
            material: .imperialEmerald,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .dark,
            progress: 1,
            activeIntensity: 1
        )
        XCTAssertNotNil(activeImage2)
        XCTAssertEqual(cache.missCount, missesAfterFirst, "Repeated resting-active icon lookup must hit CGImage cache")
        XCTAssertGreaterThanOrEqual(cache.hitCount, 1)
    }

    func testJadeIconPrewarmerPopulatesRestingIconCacheAndEagerThumbnailDecodeWorks() async throws {
        let cache = JadeRestingIconCache.shared
        cache.clear()

        JadeIconPrewarmer.prewarm(
            icons: [.desk, .clipboard, .capture],
            size: 22,
            displayScale: 2.0,
            style: .duoJade,
            accentMaterial: .celadonJade,
            useSemanticMaterial: false,
            colorScheme: .light,
            budgetMilliseconds: 20,
            pauseMilliseconds: 0
        )

        // Allow the MainActor prewarm task to finish its 3-icon batch.
        try await Task.sleep(for: .milliseconds(80))
        for icon in [JadeIconName.desk, .clipboard, .capture] {
            XCTAssertTrue(
                cache.contains(
                    name: icon,
                    size: 22,
                    displayScale: 2.0,
                    style: .duoJade,
                    material: .celadonJade,
                    colorScheme: .light
                ),
                "Expected \(icon.rawValue) to be prewarmed in JadeRestingIconCache"
            )
        }

        // Verify ThumbnailService eager off-main-thread CGImage decoder.
        XCTAssertNil(ThumbnailService.decodeEagerCGImage(from: Data()))
        XCTAssertNil(ThumbnailService.decodeEagerCGImage(from: Data("not-an-image".utf8)))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil,
            width: 8,
            height: 8,
            bitsPerComponent: 8,
            bytesPerRow: 32,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let cgImage = try XCTUnwrap(ctx.makeImage())
        let pngData = try XCTUnwrap(ThumbnailService.encodePNG(from: cgImage))
        let decoded = try XCTUnwrap(ThumbnailService.decodeEagerCGImage(from: pngData))
        XCTAssertEqual(decoded.width, 8)
        XCTAssertEqual(decoded.height, 8)
    }

    func testJadeTransitionActivityMarksAndClearsTransitionWindow() {
        let activity = JadeTransitionActivity.shared
        activity.clear()
        XCTAssertFalse(activity.isTransitioning)

        activity.markTransition(duration: 0.28)
        XCTAssertTrue(activity.isTransitioning)

        activity.clear()
        XCTAssertFalse(activity.isTransitioning)
    }

    func testJadeRestingIconCacheNonBlockingMissEnqueuesAndDrainsCooperatively() async throws {
        let cache = JadeRestingIconCache.shared
        cache.clear()
        JadeTransitionActivity.shared.clear()

        // Cold lookup must return nil immediately (zero synchronous ImageRenderer stall)
        // and enqueue a single deduplicated background rasterization descriptor.
        let miss1 = cache.cachedOrEnqueueRestingImage(
            name: .sketchGem,
            size: 40,
            displayScale: 2.0,
            style: .relief,
            material: .celadonJade,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .light
        )
        XCTAssertNil(miss1)
        XCTAssertEqual(cache.pendingRasterizationCount, 1)

        // Duplicate cold lookup for the same descriptor must deduplicate cleanly.
        let miss2 = cache.cachedOrEnqueueRestingImage(
            name: .sketchGem,
            size: 40,
            displayScale: 2.0,
            style: .relief,
            material: .celadonJade,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .light
        )
        XCTAssertNil(miss2)
        XCTAssertEqual(cache.pendingRasterizationCount, 1)

        // Wait for the cooperative idle queue drain (320 ms initial delay + single icon render).
        try await Task.sleep(for: .milliseconds(460))
        let hit = cache.cachedOrEnqueueRestingImage(
            name: .sketchGem,
            size: 40,
            displayScale: 2.0,
            style: .relief,
            material: .celadonJade,
            flat: false,
            strokeScale: 1.0,
            colorScheme: .light
        )
        XCTAssertNotNil(hit, "Cooperative idle queue should rasterize enqueued resting icon off the critical render frame")
        XCTAssertEqual(cache.pendingRasterizationCount, 0)
    }

    func testJadeProgressiveHydrationPlanDefaultsClearTransitionWindow() {
        let plan = JadeProgressiveHydrationPlan(initialCount: 18, batchSize: 18)
        XCTAssertGreaterThanOrEqual(
            plan.initialDelayNanoseconds,
            240_000_000,
            "Hydration must wait until JadeWarmTabDeck's ~220ms GPU spring settles"
        )
        XCTAssertGreaterThanOrEqual(plan.batchIntervalNanoseconds, 16_000_000)
    }

    func testWindowPortalFlightSurfaceFrameBoundsCorridorAndPortalMarksTransitionActivity() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let islandSource = CGRect(x: 1140, y: 1396, width: 280, height: 36)
        let hubTarget = CGRect(x: 680, y: 340, width: 1200, height: 760)
        let corridor = JadeWindowPortalGeometry.flightSurfaceFrame(
            sourceRect: islandSource,
            targetFrame: hubTarget,
            screenFrame: screen,
            padding: 44
        )
        XCTAssertTrue(corridor.contains(islandSource))
        XCTAssertTrue(corridor.contains(hubTarget))
        XCTAssertTrue(screen.contains(corridor))
        XCTAssertLessThan(
            corridor.width * corridor.height,
            screen.width * screen.height * 0.65,
            "Flight bridge surface must stay tightly bounded to the flight corridor rather than allocating full-display IOSurface"
        )

        // ShellWindow stays opaque at rest (preserving WindowServer's 120 Hz opaque scroll fast-path);
        // JadeWindowPortalCoordinator temporarily switches it non-opaque during flight and restores on landing.
        let shellWindow = ShellWindow(kind: .hub, frame: CGRect(x: 120, y: 120, width: 800, height: 560))
        defer { shellWindow.orderOut(nil) }
        XCTAssertTrue(shellWindow.isOpaque)

        guard !NSScreen.screens.isEmpty else { return }
        let coordinator = JadeWindowPortalCoordinator()
        let stageController = JadePortalHostingContainerController(rootView: Text("Portal"))
        shellWindow.contentViewController = stageController
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        shellWindow.setFrame(
            CGRect(x: screenFrame.midX - 240, y: screenFrame.midY - 160, width: 480, height: 320),
            display: false
        )
        defer {
            coordinator.cancelAllImmediately()
            shellWindow.orderOut(nil)
            shellWindow.contentViewController = nil
        }

        let source = WindowLaunchSource(id: "test.portal.activity", cornerRadius: 18) {
            CGRect(x: screenFrame.midX - 60, y: screenFrame.maxY - 90, width: 120, height: 44)
        }
        JadeTransitionActivity.shared.clear()
        coordinator.present(
            window: shellWindow,
            source: source,
            activate: false,
            rhythm: .spring,
            reduceMotion: false
        )
        XCTAssertTrue(
            JadeTransitionActivity.shared.isTransitioning,
            "Portal open flight must mark JadeTransitionActivity so idle hydration/rasterizers yield"
        )
        XCTAssertFalse(shellWindow.isOpaque)
        XCTAssertEqual(
            stageController.portalAnimStageView.layer?.allowsGroupOpacity,
            false,
            "Portal open flight must disable offscreen group-opacity FBO on portalAnimStageView"
        )

        coordinator.cancelAllImmediately()
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
        XCTAssertTrue(shellWindow.isOpaque)
    }
}
