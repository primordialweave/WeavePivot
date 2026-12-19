import AppKit
import os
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

    func testJadeWarmTabDeckParksRestingHiddenAndPrewarmedSlotsOffWindow() async {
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

        // Rapid C -> A -> B switch with motion enabled must demote C to zPosition = 0 and accelerate
        // its exit fade instead of hard-cutting, then cleanly park C off-window once the short fade settles.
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
        XCTAssertEqual(deck.slotLayerZPosition(for: "C") ?? -1, 0.0, accuracy: 0.001, "Rapid C -> A -> B demotes C behind A/B")
        XCTAssertTrue(deck.slotHasActiveOpacityAnimation(for: "C"))
        XCTAssertEqual(deck.isSlotHidden(for: "B"), false)
        XCTAssertEqual(deck.slotStageFrame(for: "B")?.origin, .zero)
        try? await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(deck.isSlotHidden(for: "C"), true, "Accelerated C exit must park off-window after settle")
        XCTAssertGreaterThanOrEqual(deck.slotStageFrame(for: "C")?.origin.x ?? 0, 100_000)
    }

    func testJadeWarmTabDeckLayeredDepthDissolveHasZeroPageTranslation() {
        let deckBounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        let deck = JadeWarmTabDeckView<String, Int, Text>(frame: deckBounds)
        var buildCounts: [String: Int] = [:]
        let builder: @MainActor (String) -> Text = { key in
            buildCounts[key, default: 0] += 1
            return Text(key)
        }

        let style: JadeWarmTabTransitionStyle = .layeredDepthDissolve(
            incomingScale: 0.992,
            outgoingScale: 0.992
        )

        deck.apply(
            activeKey: "desk",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )
        XCTAssertEqual(buildCounts["desk"], 1)

        // Switch to "clipboard" using layered depth dissolve: both slots animate on GPU
        // with pure center-anchored scale and exact zero horizontal/vertical page translation.
        deck.apply(
            activeKey: "clipboard",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )
        XCTAssertTrue(deck.slotHasActiveTransformAnimation(for: "desk"))
        XCTAssertTrue(deck.slotHasActiveTransformAnimation(for: "clipboard"))

        let exitTransform = deck.slotLayerTransform(for: "desk")
        XCTAssertNotNil(exitTransform)
        if let t = exitTransform {
            let expectedScale: CGFloat = 0.992
            let expectedPivotTx = deckBounds.width * 0.5 * (1.0 - expectedScale)
            let expectedPivotTy = deckBounds.height * 0.5 * (1.0 - expectedScale)
            XCTAssertEqual(t.m11, expectedScale, accuracy: 0.0005)
            XCTAssertEqual(t.m22, expectedScale, accuracy: 0.0005)
            XCTAssertEqual(t.m41, expectedPivotTx, accuracy: 0.01, "Layered depth dissolve must not translate horizontally")
            XCTAssertEqual(t.m42, expectedPivotTy, accuracy: 0.01, "Layered depth dissolve must not translate vertically")
        }

        // Mid-flight switch back to "desk" reuses the warm slot without rebuilding SwiftUI content.
        deck.apply(
            activeKey: "desk",
            direction: -1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )
        XCTAssertEqual(buildCounts["desk"], 1)
        XCTAssertEqual(deck.isSlotActive(for: "desk"), true)
        XCTAssertTrue(deck.slotHasActiveTransformAnimation(for: "desk"))
    }

    func testJadeStageChoreographyThreeTierOrderingAndReduceMotion() {
        XCTAssertEqual(JadeStageLayer.chrome.delay, 0.0)
        XCTAssertLessThan(JadeStageLayer.chrome.delay, JadeStageLayer.primary.delay)
        XCTAssertLessThan(JadeStageLayer.primary.delay, JadeStageLayer.inspector.delay)
        XCTAssertGreaterThan(JadeStageLayer.chrome.initialScale, JadeStageLayer.primary.initialScale)
        XCTAssertGreaterThan(JadeStageLayer.primary.initialScale, JadeStageLayer.inspector.initialScale)
        XCTAssertEqual(JadeStageChoreography.scaledDelay(for: .inspector, rhythm: .reduced), 0.0)
        XCTAssertGreaterThan(JadeStageChoreography.scaledDelay(for: .inspector, rhythm: .spring), 0.0)

        let wave = JadeSimpleCascadeWave()
        wave.allowsHeadlessExecution = true
        wave.trigger(isTabEntry: true, reduceMotion: false, rhythm: .spring, now: 10.0)
        XCTAssertTrue(wave.isSettled)
        XCTAssertEqual(wave.startOpacity, 0.08, accuracy: 0.001)

        // Reduced motion never transitions `isSettled` to false.
        let reducedWave = JadeSimpleCascadeWave()
        reducedWave.allowsHeadlessExecution = true
        reducedWave.trigger(isTabEntry: true, reduceMotion: true, rhythm: .spring, now: 20.0)
        XCTAssertTrue(reducedWave.isSettled)
        XCTAssertEqual(reducedWave.startOpacity, 1.0, accuracy: 0.001)
    }

    func testJadeGlidingSelectionGeometryResolvesFiltersAndGuardsGlide() {
        let frames: [String: CGRect] = [
            "desk": CGRect(x: 8, y: 120, width: 180, height: 47),
            "clipboard": CGRect(x: 8, y: 173, width: 180, height: 47),
            "collapsed": CGRect(x: 0, y: 0, width: 0, height: 47)
        ]

        XCTAssertEqual(
            JadeGlidingSelectionGeometry.resolvedFrame(for: "desk", in: frames),
            CGRect(x: 8, y: 120, width: 180, height: 47)
        )
        XCTAssertNil(JadeGlidingSelectionGeometry.resolvedFrame(for: "collapsed", in: frames))
        XCTAssertNil(JadeGlidingSelectionGeometry.resolvedFrame(for: "missing", in: frames))
        XCTAssertNil(JadeGlidingSelectionGeometry.resolvedFrame(for: nil, in: frames))

        // Sub-pixel jitter within tolerance does not trigger redundant relayout animations.
        let base = CGRect(x: 8, y: 120, width: 180, height: 47)
        let jittered = CGRect(x: 8.1, y: 120.2, width: 180.0, height: 47.0)
        let moved = CGRect(x: 8, y: 173, width: 180, height: 47)
        XCTAssertFalse(JadeGlidingSelectionGeometry.isSignificantlyDifferent(base, jittered))
        XCTAssertTrue(JadeGlidingSelectionGeometry.isSignificantlyDifferent(base, moved))
        XCTAssertFalse(JadeGlidingSelectionGeometry.isSignificantlyDifferent(nil, nil))
        XCTAssertTrue(JadeGlidingSelectionGeometry.isSignificantlyDifferent(nil, base))

        // Initial mount or re-entry from hidden never flies from stale coordinates; Reduce Motion snaps.
        XCTAssertFalse(JadeGlidingSelectionGeometry.shouldAnimateGlide(wasVisible: false, hasTarget: true, reduceMotion: false))
        XCTAssertFalse(JadeGlidingSelectionGeometry.shouldAnimateGlide(wasVisible: true, hasTarget: false, reduceMotion: false))
        XCTAssertFalse(JadeGlidingSelectionGeometry.shouldAnimateGlide(wasVisible: true, hasTarget: true, reduceMotion: true))
        XCTAssertTrue(JadeGlidingSelectionGeometry.shouldAnimateGlide(wasVisible: true, hasTarget: true, reduceMotion: false))
    }

    func testJadeStageChoreographyPhase3TransitionFactoriesSmoke() {
        // Verify every Phase 3 transition factory constructs cleanly under both full motion and Reduce Motion.
        for reduceMotion in [false, true] {
            _ = JadeStageChoreography.inspectorSwapTransition(reduceMotion: reduceMotion)
            _ = JadeStageChoreography.floatingDockTransition(reduceMotion: reduceMotion)
            _ = JadeStageChoreography.workbenchDrillTransition(reduceMotion: reduceMotion)
            _ = JadeStageChoreography.overviewZoomTransition(reduceMotion: reduceMotion)
            _ = JadeStageChoreography.stepCardTransition(reduceMotion: reduceMotion)
        }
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

    func testWindowPortalParkedCloseLandingAvoidsOpaquePingPongAndPrewarmedSettingsDoesNotStealAnyTarget() async {
        // Hidden prewarmed standalone Settings window (`standaloneVisible == false`) must NEVER steal `.any`
        // requests meant for Hub's `.settings` tab, while still consuming explicit `.standalone` requests.
        XCTAssertFalse(
            SettingsDestinationTarget.any.shouldConsume(
                standaloneWindow: true,
                standaloneVisible: false,
                hubSelectedTab: .settings
            )
        )
        XCTAssertTrue(
            SettingsDestinationTarget.any.shouldConsume(
                standaloneWindow: false,
                standaloneVisible: false,
                hubSelectedTab: .settings
            )
        )
        XCTAssertTrue(
            SettingsDestinationTarget.any.shouldConsume(
                standaloneWindow: true,
                standaloneVisible: true,
                hubSelectedTab: .desk
            )
        )
        XCTAssertTrue(
            SettingsDestinationTarget.standalone.shouldConsume(
                standaloneWindow: true,
                standaloneVisible: false,
                hubSelectedTab: .desk
            )
        )

        guard !NSScreen.screens.isEmpty else { return }
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let shellWindow = ShellWindow(
            kind: .settings,
            frame: CGRect(x: screenFrame.midX - 240, y: screenFrame.midY - 160, width: 480, height: 320)
        )
        let stageController = JadePortalHostingContainerController(rootView: Text("ParkedClose"))
        shellWindow.contentViewController = stageController
        let coordinator = JadeWindowPortalCoordinator()
        defer {
            coordinator.cancelAllImmediately()
            shellWindow.orderOut(nil)
            shellWindow.contentViewController = nil
        }

        let source = WindowLaunchSource(id: "test.parked.close", cornerRadius: 16) {
            CGRect(x: screenFrame.midX - 60, y: screenFrame.maxY - 90, width: 120, height: 40)
        }
        coordinator.preparkHiddenWindow(shellWindow)
        XCTAssertFalse(shellWindow.isOpaque)

        coordinator.present(
            window: shellWindow,
            source: source,
            activate: false,
            rhythm: .snappy,
            reduceMotion: false
        )
        XCTAssertEqual(coordinator.flightDirection(for: shellWindow), .opening)

        var didCloseLand = false
        let allowImmediate = coordinator.interceptClose(
            window: shellWindow,
            rhythm: .snappy,
            reduceMotion: false
        ) { [weak shellWindow, weak coordinator] in
            didCloseLand = true
            if let shellWindow {
                // Simulates `ShellWindowController.windowWillClose` calling `cancelImmediate(for:)`
                // during `approvedFinalCloseWindowIDs` landing.
                coordinator?.cancelImmediate(for: shellWindow)
                shellWindow.orderOut(nil)
            }
        }
        XCTAssertFalse(allowImmediate)

        let deadline = Date().addingTimeInterval(1.5)
        while !didCloseLand && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(didCloseLand, "Animated portal close must complete within settling window")
        XCTAssertFalse(shellWindow.isVisible)
        XCTAssertFalse(
            shellWindow.isOpaque,
            "Closed reusable ShellWindow stays parked in non-opaque flight state to avoid BGRX/BGRA BackingStore thrash"
        )

        // Subsequent teardown or synchronous Reduce-Motion open restores the original `isOpaque == true` style.
        coordinator.cancelAllImmediately()
        XCTAssertTrue(shellWindow.isOpaque)
        XCTAssertTrue(shellWindow.hasShadow)
        XCTAssertEqual(stageController.portalAnimStageView.layer?.opacity ?? 0, 1.0, accuracy: 0.001)
    }

    func testWarmTabDeckAlternateThemeTwinSwapAndShellWindowVisibilityFreeze() async {
        let shellWindow = ShellWindow(kind: .settings, frame: CGRect(x: 100, y: 100, width: 640, height: 420))
        defer { shellWindow.orderOut(nil) }
        XCTAssertFalse(shellWindow.visibilityState.isVisible)

        let deck = JadeWarmTabDeckView<String, Int, Text>(
            frame: CGRect(x: 0, y: 0, width: 640, height: 420)
        )
        shellWindow.contentView = deck
        shellWindow.orderFrontRegardless()
        XCTAssertTrue(shellWindow.visibilityState.isVisible)

        var lightBuilds = 0
        var darkBuilds = 0
        let lightBuilder: @MainActor (String) -> Text = { key in
            lightBuilds += 1
            return Text("\(key)-light")
        }
        let darkBuilder: @MainActor (String) -> Text = { key in
            darkBuilds += 1
            return Text("\(key)-dark")
        }

        // Initial Light mount on visible window builds Light slot once.
        deck.apply(
            activeKey: "clipboard",
            direction: 0,
            evictionSignature: "l|landscape|zh-Hans",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            pageBuilder: lightBuilder
        )
        XCTAssertEqual(lightBuilds, 1)
        XCTAssertEqual(darkBuilds, 0)

        // First animated flip to Dark defers building Dark slot off Frame 0 onto next runloop turn.
        deck.apply(
            activeKey: "clipboard",
            direction: 0,
            evictionSignature: "d|landscape|zh-Hans",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: false,
            pageBuilder: darkBuilder
        )
        XCTAssertEqual(darkBuilds, 0, "Frame 0 must commit the GPU corona wavefront before building the opposite-theme slot")
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(darkBuilds, 1, "Turn 1 builds the Dark slot while parking the Light twin")

        // Flipping back to Light swaps the parked Light twin in O(1) with ZERO SwiftUI rebuild!
        deck.apply(
            activeKey: "clipboard",
            direction: 0,
            evictionSignature: "l|landscape|zh-Hans",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            pageBuilder: lightBuilder
        )
        XCTAssertEqual(lightBuilds, 1, "Warm alternate-theme twin swap must not rebuild Light slot")

        // Flipping to Dark again swaps the parked Dark twin in O(1) with ZERO SwiftUI rebuild!
        deck.apply(
            activeKey: "clipboard",
            direction: 0,
            evictionSignature: "d|landscape|zh-Hans",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: false,
            pageBuilder: darkBuilder
        )
        XCTAssertEqual(darkBuilds, 1, "Warm alternate-theme twin swap must not rebuild Dark slot")

        shellWindow.orderOut(nil)
        XCTAssertFalse(shellWindow.visibilityState.isVisible)
        deck.tearDownAllSlots()
    }

    func testWindowPortalAnchorRegistryResolvesVisibleSlotWhenHiddenTwinSharesID() throws {
        guard !NSScreen.screens.isEmpty else { return }
        let registry = JadeWindowPortalAnchorRegistry()
        let anchorID = "desk.inspector.\(UUID().uuidString)"

        let window = NSWindow(
            contentRect: CGRect(x: 160, y: 160, width: 640, height: 420),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let root = NSView(frame: CGRect(x: 0, y: 0, width: 640, height: 420))
        window.contentView = root
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }

        // 1. Active visible Desk/Clipboard inspector preview view registers `anchorID`.
        let visibleInspector = NSView(frame: CGRect(x: 380, y: 180, width: 220, height: 160))
        root.addSubview(visibleInspector)
        registry.register(id: anchorID, view: visibleInspector, cornerRadius: 14)
        let beforeTwin = try XCTUnwrap(registry.resolveAnchor(id: anchorID))
        XCTAssertEqual(beforeTwin.cornerRadius, 14, accuracy: 0.01)

        // 2. Hidden opposite-theme `JadeWarmTabDeck` twin mounts at `x = -20_000` and registers the SAME `anchorID`:
        //    must NEVER clobber the active visible inspector view!
        let hiddenTwinContainer = NSView(frame: CGRect(x: -20_000, y: -20_000, width: 640, height: 420))
        hiddenTwinContainer.isHidden = true
        let hiddenTwinInspector = NSView(frame: CGRect(x: 380, y: 180, width: 220, height: 160))
        hiddenTwinContainer.addSubview(hiddenTwinInspector)
        root.addSubview(hiddenTwinContainer)
        registry.register(id: anchorID, view: hiddenTwinInspector, cornerRadius: 14)

        let withHiddenTwin = try XCTUnwrap(
            registry.resolveAnchor(id: anchorID),
            "Hidden alternate-theme twin sharing anchorID must never clobber the visible slot anchor"
        )
        XCTAssertEqual(withHiddenTwin.rect.origin.x, beforeTwin.rect.origin.x, accuracy: 0.5)
        XCTAssertEqual(withHiddenTwin.rect.origin.y, beforeTwin.rect.origin.y, accuracy: 0.5)

        // 3. Unregistering the hidden twin preserves the visible anchor; unregistering the visible view clears cleanly.
        registry.unregister(id: anchorID, view: hiddenTwinInspector)
        XCTAssertNotNil(registry.resolveAnchor(id: anchorID))
        registry.unregister(id: anchorID, view: visibleInspector)
        XCTAssertNil(registry.resolveAnchor(id: anchorID))
    }

    func testIslandPortalAnchorUsesCapsuleSilhouetteAndReturnCallbacksFireOnCloseLanding() async throws {
        guard !NSScreen.screens.isEmpty else { return }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        let anchorRect = try XCTUnwrap(host.portalAnchorScreenRect)
        XCTAssertEqual(anchorRect.origin.x, host.layout.islandScreenRect.origin.x, accuracy: 0.5)
        XCTAssertEqual(anchorRect.origin.y, host.layout.islandScreenRect.origin.y, accuracy: 0.5)
        XCTAssertEqual(anchorRect.width, host.layout.islandScreenRect.width, accuracy: 0.5)
        XCTAssertEqual(anchorRect.height, host.layout.islandScreenRect.height, accuracy: 0.5)
        XCTAssertLessThan(
            anchorRect.height,
            host.panelFrame.height * 0.5,
            "Island portal anchor must use the compact visible Island silhouette rather than the full-stage panel canvas"
        )

        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let shellWindow = ShellWindow(
            kind: .hub,
            frame: CGRect(x: screenFrame.midX - 240, y: screenFrame.midY - 160, width: 480, height: 320)
        )
        shellWindow.contentViewController = JadePortalHostingContainerController(rootView: Text("IslandReturn"))
        let coordinator = JadeWindowPortalCoordinator()
        defer {
            coordinator.cancelAllImmediately()
            shellWindow.orderOut(nil)
            shellWindow.contentViewController = nil
        }

        var willReturnCount = 0
        var didReturnCount = 0
        let islandSource = WindowLaunchSource(
            id: "island",
            cornerRadius: 16,
            thumbnail: nil,
            prefersObsidianCapsule: true,
            onWillReturn: { willReturnCount += 1 },
            onDidReturn: { didReturnCount += 1 }
        ) {
            anchorRect
        }

        coordinator.present(
            window: shellWindow,
            source: islandSource,
            activate: false,
            rhythm: .snappy,
            reduceMotion: false
        )
        XCTAssertEqual(didReturnCount, 1, "Launch out of Island fires dock bloom once")

        var landed = false
        let immediate = coordinator.interceptClose(
            window: shellWindow,
            rhythm: .snappy,
            reduceMotion: false
        ) { [weak shellWindow] in
            shellWindow?.orderOut(nil)
            landed = true
        }
        XCTAssertFalse(immediate)
        XCTAssertEqual(willReturnCount, 1, "Close toward Island fires receptive dip immediately")

        let deadline = Date().addingTimeInterval(1.5)
        while !landed && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(landed)
        XCTAssertEqual(didReturnCount, 2, "Close landing into Island fires settle impulse")
    }

    func testQuickLookControllerProvidesSourceFrameAndTransitionImageAndRedactsUnderMist() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-ql-zoom-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("preview.txt")
        try Data("hello portal".utf8).write(to: fileURL)

        let ql = ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("stage"))
        defer { ql.cleanUpStagedFiles() }

        let expectedRect = CGRect(x: 420, y: 360, width: 220, height: 156)
        let thumb = NSImage(size: NSSize(width: 80, height: 60), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        ql.sourceAnchorProvider = { _, _ in
            .init(screenRect: expectedRect, transitionImage: thumb)
        }

        let assetID = UUID()
        _ = ql.present(filePaths: [fileURL.path], initialIndex: 0, assetID: assetID)
        if let item = ql.previewPanel(nil, previewItemAt: 0) {
            let resolvedRect = ql.previewPanel(nil, sourceFrameOnScreenFor: item)
            XCTAssertEqual(resolvedRect.origin.x, expectedRect.origin.x, accuracy: 0.5)
            XCTAssertEqual(resolvedRect.width, expectedRect.width, accuracy: 0.5)

            var contentRect = NSRect.zero
            let transitionObj = ql.previewPanel(nil, transitionImageFor: item, contentRect: &contentRect) as? NSImage
            XCTAssertNotNil(transitionObj)
            XCTAssertEqual(contentRect.size.width, 80, accuracy: 0.5)

            // Enabling Mist Shield immediately suppresses both source frame and transition image.
            ql.setMistEnabled(true)
            XCTAssertEqual(ql.previewPanel(nil, sourceFrameOnScreenFor: item), .zero)
            XCTAssertNil(ql.previewPanel(nil, transitionImageFor: item, contentRect: &contentRect))
        }
    }

    func testShellWindowThemeLatchAvoidsUnchangedInvalidationAndTransitionWaitSettles() async {
        let latch = ShellWindowThemeLatch()
        let lightSnapshot = ShellWindowThemeSnapshot(
            accent: .imperialEmerald,
            appearance: .defaults,
            resolvedScheme: .light,
            language: .system
        )
        latch.syncIfChanged(lightSnapshot)
        XCTAssertEqual(latch.snapshot, lightSnapshot)

        // Syncing an identical snapshot must NOT trigger `@Observable` invalidation on Frame 0.
        let invalidatedOnUnchanged = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = latch.snapshot
        } onChange: {
            invalidatedOnUnchanged.withLock { $0 = true }
        }
        latch.syncIfChanged(lightSnapshot)
        XCTAssertFalse(
            invalidatedOnUnchanged.withLock { $0 },
            "Identical theme latch sync must not invalidate SwiftUI root body"
        )

        // Syncing a changed theme snapshot MUST trigger invalidation once.
        let invalidatedOnChange = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = latch.snapshot
        } onChange: {
            invalidatedOnChange.withLock { $0 = true }
        }
        let darkSnapshot = ShellWindowThemeSnapshot(
            accent: .imperialEmerald,
            appearance: .defaults,
            resolvedScheme: .dark,
            language: .system
        )
        latch.syncIfChanged(darkSnapshot)
        XCTAssertTrue(invalidatedOnChange.withLock { $0 })
        XCTAssertEqual(latch.snapshot, darkSnapshot)

        // `JadeTransitionActivity.waitUntilTransitionsSettle` returns immediately when idle
        // and yields until an active portal transition window completes.
        JadeTransitionActivity.shared.clear()
        let idleStart = CFAbsoluteTimeGetCurrent()
        await JadeTransitionActivity.shared.waitUntilTransitionsSettle(pollIntervalMs: 20, maxWaitMs: 300)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - idleStart, 0.05)

        JadeTransitionActivity.shared.markTransition(duration: 0.08)
        let activeStart = CFAbsoluteTimeGetCurrent()
        await JadeTransitionActivity.shared.waitUntilTransitionsSettle(pollIntervalMs: 20, maxWaitMs: 400)
        XCTAssertGreaterThanOrEqual(CFAbsoluteTimeGetCurrent() - activeStart, 0.06)
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
    }

    func testFloatingSurfaceMotionMarksTransitionActivityOnPresentAndDismiss() {
        let panel = NSPanel(
            contentRect: NSRect(x: 120, y: 120, width: 200, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let contentView = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))
        contentView.wantsLayer = true
        panel.contentView = contentView
        let motion = JadeFloatingSurfaceMotion()
        defer {
            motion.snapHidden(panel: panel)
            panel.orderOut(nil)
            panel.contentView = nil
            JadeTransitionActivity.shared.clear()
        }

        // Tier-0 instant present (context menu) must still mark transition activity so background
        // JadeWarmTabDeck prewarmers defer until floating interaction settles.
        JadeTransitionActivity.shared.clear()
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
        motion.present(
            on: panel,
            anchor: .topLeading,
            hiddenOffset: CGSize(width: 0, height: -4),
            animatedEntry: false,
            reduceMotion: true
        )
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)

        // Animated present also marks transition activity.
        JadeTransitionActivity.shared.clear()
        motion.present(
            on: panel,
            anchor: .top,
            hiddenOffset: CGSize(width: 0, height: -6),
            animatedEntry: true,
            reduceMotion: false
        )
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)

        // Dismiss marks transition activity as well.
        JadeTransitionActivity.shared.clear()
        motion.dismiss(panel: panel, reduceMotion: true)
        XCTAssertTrue(JadeTransitionActivity.shared.isTransitioning)
    }

    func testEmbeddedShellSettingsViewFixedThemeAndMistMarksTransitionActivity() {
        let controller = ApplicationController(automated: true)
        defer {
            controller.cleanUp()
            JadeTransitionActivity.shared.clear()
        }

        let lightTheme = ShellWindowThemeSnapshot(
            accent: .imperialEmerald,
            appearance: .defaults,
            resolvedScheme: .light,
            language: .system
        )
        let embedded = ShellSettingsView(
            controller: controller,
            standaloneWindow: false,
            fixedTheme: lightTheme
        )
        XCTAssertEqual(embedded.fixedTheme, lightTheme)
        XCTAssertFalse(embedded.standaloneWindow)

        JadeTransitionActivity.shared.clear()
        XCTAssertFalse(JadeTransitionActivity.shared.isTransitioning)
        controller.setMistEnabled(true)
        XCTAssertTrue(
            JadeTransitionActivity.shared.isTransitioning,
            "Mist Veil toggle must mark JadeTransitionActivity so idle warm-tab prewarmers yield"
        )
        controller.setMistEnabled(false)
    }

    func testIslandStageHostPrewarmLayoutAndSuppressesMotionDefaults() {
        guard !NSScreen.screens.isEmpty else { return }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let host = IslandStageHost(
            haptics: IslandStageTests.SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: board
        )
        XCTAssertFalse(host.suppressesMotion)
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        // Prewarming expanded & awake geometry while dormant resolves valid frames without mutating live stage state.
        XCTAssertEqual(host.context.state, .dormant)
        let expandedPreview = host.prewarmLayout(for: .expanded)
        let awakePreview = host.prewarmLayout(for: .awake)
        XCTAssertGreaterThan(expandedPreview.islandRect.width, host.layout.islandRect.width)
        XCTAssertGreaterThan(expandedPreview.islandRect.height, host.layout.islandRect.height)
        XCTAssertGreaterThanOrEqual(awakePreview.islandRect.width, host.layout.islandRect.width)
        XCTAssertEqual(host.context.state, .dormant)

        // Enabling `suppressesMotion` keeps releaseKeyboard on the synchronous automated path.
        host.suppressesMotion = true
        XCTAssertTrue(host.suppressesMotion)
        host.panel?.releaseKeyboard(immediate: true)
    }

    func testV32ThumbnailRevealOverlayRailAndDirectionalPageTransitionsHostCleanly() {
        let testImage = NSImage(size: NSSize(width: 24, height: 24))
        testImage.lockFocus()
        NSColor.systemTeal.setFill()
        NSRect(x: 0, y: 0, width: 24, height: 24).fill()
        testImage.unlockFocus()

        let items = ["a", "b", "c"]
        let view = VStack(spacing: 8) {
            JadeThumbnailImageView(image: testImage, cornerRadius: 10) {
                Color.clear
            }
            .frame(width: 64, height: 48)

            JadeThumbnailImageView(image: nil, cornerRadius: 10) {
                JadeIcon(name: .image, size: 18, style: .duoJade)
            }
            .frame(width: 64, height: 48)

            ScrollView {
                VStack(spacing: 4) {
                    ForEach(items, id: \.self) { item in
                        Text(item)
                            .frame(width: 120, height: 28)
                            .jadeGlidingSelectionItem(item, in: "v32-test-overlay-rail")
                    }
                }
                .jadeGlidingSelectionRail(
                    selection: "b",
                    in: "v32-test-overlay-rail",
                    animatesChange: false,
                    placement: .overlay
                ) { _ in
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(JadePalette.selectionStroke, lineWidth: 1.5)
                }
            }
            .jadeSoftScrollEdge(.top)
            .frame(width: 140, height: 100)
        }
        .transition(JadeStageChoreography.directionalPageTransition(direction: 1, distance: 24, animatesScale: false, reduceMotion: false))

        let hostView = NSHostingView(rootView: view)
        hostView.frame = NSRect(x: 0, y: 0, width: 200, height: 240)
        hostView.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(hostView.fittingSize.width, 0)
        XCTAssertGreaterThan(hostView.fittingSize.height, 0)

        // Reduced-motion directional transition falls back cleanly without throw/crash.
        let reducedView = Text("Page 2")
            .transition(JadeStageChoreography.directionalPageTransition(direction: -1, animatesScale: false, reduceMotion: true))
        let reducedHost = NSHostingView(rootView: reducedView)
        reducedHost.frame = NSRect(x: 0, y: 0, width: 120, height: 40)
        reducedHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(reducedHost.fittingSize.width, 0)
    }

    func testGridListMorphSlotPreservesLayoutValuesOutsideEquatableLeaf() async throws {
        // Regression test: SwiftUI's `EquatableView` (`.equatable()`) swallows `LayoutValueKey`,
        // which previously caused `JadeGridListMorphLayout` to miss `JadeMorphItemIsListKey` and
        // `JadeMorphItemOffsetPlacedKey` (producing 2x X/Y gaps & Frame-0 simultaneous jumps).
        // Verify that a thin non-equatable slot wrapper around an `.equatable()` card leaf
        // preserves exact 3-column Grid frames, List frames, and per-card staggered `isList` keys.
        @MainActor
        final class FrameRecorder {
            var rects: [UUID: CGRect] = [:]
        }

        struct EquatableCardLeaf: View, Equatable {
            let id: UUID
            let itemIsList: Bool
            let recorder: FrameRecorder

            nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.id == rhs.id && lhs.itemIsList == rhs.itemIsList
            }

            var body: some View {
                Color.clear
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named("morphRegressionSpace"))
                    } action: { rect in
                        recorder.rects[id] = rect
                    }
            }
        }

        struct MorphSlotWrapper: View {
            let id: UUID
            let slot: JadeGridListMorphCoordinator.ItemState
            let rectPair: JadeGridListMorphRectPair
            let recorder: FrameRecorder

            var body: some View {
                let itemIsList = slot.isList
                let targetRect = itemIsList ? rectPair.listRect : rectPair.gridRect
                EquatableCardLeaf(id: id, itemIsList: itemIsList, recorder: recorder)
                    .equatable()
                    .offset(x: targetRect.minX, y: targetRect.minY)
                    .layoutValue(key: JadeMorphItemRoleKey.self, value: .item)
                    .layoutValue(key: JadeMorphItemIsListKey.self, value: itemIsList)
                    .layoutValue(key: JadeMorphItemOffsetPlacedKey.self, value: true)
            }
        }

        struct MorphStageHostView: View {
            let coordinator: JadeGridListMorphCoordinator
            let ids: [UUID]
            let recorder: FrameRecorder

            var body: some View {
                let rectPairs = JadeGridListMorphLayout.computeItemRectPairs(
                    availableWidth: 680,
                    sectionItemCounts: [ids.count],
                    firstSectionHeaderHeight: 0,
                    subsequentSectionHeaderHeight: 0,
                    columns: .fixed(3),
                    gridColumnSpacing: 10,
                    gridRowSpacing: 10,
                    listRowSpacing: 6,
                    gridItemHeight: 186,
                    listItemHeight: 76
                )
                JadeGridListMorphLayout(
                    isList: coordinator.targetIsList,
                    gridColumns: .fixed(3),
                    gridColumnSpacing: 10,
                    gridRowSpacing: 10,
                    listRowSpacing: 6,
                    gridItemHeight: 186,
                    listItemHeight: 76
                ) {
                    ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                        MorphSlotWrapper(
                            id: id,
                            slot: coordinator.itemState(for: id),
                            rectPair: rectPairs[index],
                            recorder: recorder
                        )
                    }
                }
                .coordinateSpace(name: "morphRegressionSpace")
                .frame(width: 680, alignment: .topLeading)
            }
        }

        let ids = (0..<6).map { _ in UUID() }
        let coordinator = JadeGridListMorphCoordinator(initialIsList: false)
        let recorder = FrameRecorder()

        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 680, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let hostView = NSHostingView(
            rootView: MorphStageHostView(coordinator: coordinator, ids: ids, recorder: recorder)
                .frame(width: 680, height: 600, alignment: .topLeading)
        )
        hostView.frame = NSRect(x: 0, y: 0, width: 680, height: 600)
        window.contentView = hostView
        window.orderBack(nil)
        defer { window.orderOut(nil) }

        func pumpLayout(until condition: () -> Bool) async {
            let deadline = Date().addingTimeInterval(1.0)
            while !condition() && Date() < deadline {
                hostView.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(16))
            }
            hostView.layoutSubtreeIfNeeded()
        }

        // 1. Settled 3-column Grid mode: exact column widths, zero right-edge overflow, exact 196 pt Row 1 Y.
        await pumpLayout { recorder.rects.count == 6 }
        let expectedColW: CGFloat = (680.0 - 20.0) / 3.0
        for index in 0..<6 {
            let rect = try XCTUnwrap(recorder.rects[ids[index]], "Missing Grid rect for card \(index)")
            let col = index % 3
            let row = index / 3
            let expectedX = CGFloat(col) * (expectedColW + 10.0)
            let expectedY = CGFloat(row) * (186.0 + 10.0)
            XCTAssertEqual(rect.minX, expectedX, accuracy: 1.0, "Card \(index) Grid minX must not double")
            XCTAssertEqual(rect.minY, expectedY, accuracy: 1.0, "Card \(index) Grid minY must not double")
            XCTAssertEqual(rect.width, expectedColW, accuracy: 1.0)
            XCTAssertEqual(rect.height, 186.0, accuracy: 1.0)
            XCTAssertLessThanOrEqual(rect.maxX, 680.5, "Card \(index) must not clip past container width")
        }

        // 2. Per-card stagger isolation: flipping ONLY card 0's `slot.isList = true` moves card 0
        //    to List geometry while card 1 stays at Grid geometry (proving `JadeMorphItemIsListKey`
        //    reaches `JadeGridListMorphLayout` past `.equatable()`).
        coordinator.itemState(for: ids[0]).isList = true
        await pumpLayout { (recorder.rects[ids[0]]?.width ?? 0) > 600 }
        let card0Stagger = try XCTUnwrap(recorder.rects[ids[0]])
        let card1Stagger = try XCTUnwrap(recorder.rects[ids[1]])
        XCTAssertEqual(card0Stagger.width, 680.0, accuracy: 1.0)
        XCTAssertEqual(card0Stagger.height, 76.0, accuracy: 1.0)
        XCTAssertEqual(card1Stagger.minX, expectedColW + 10.0, accuracy: 1.0)
        XCTAssertEqual(card1Stagger.width, expectedColW, accuracy: 1.0)
        XCTAssertEqual(card1Stagger.height, 186.0, accuracy: 1.0)

        // 3. Settled List mode: exact 76 pt height + 6 pt spacing (zero 2x vertical doubling).
        coordinator.snap(to: true)
        await pumpLayout { abs((recorder.rects[ids[2]]?.minY ?? -1) - 164.0) < 1.5 }
        for index in 0..<6 {
            let rect = try XCTUnwrap(recorder.rects[ids[index]], "Missing List rect for card \(index)")
            let expectedY = CGFloat(index) * (76.0 + 6.0)
            XCTAssertEqual(rect.minX, 0.0, accuracy: 1.0)
            XCTAssertEqual(rect.minY, expectedY, accuracy: 1.0, "Card \(index) List minY must not double")
            XCTAssertEqual(rect.width, 680.0, accuracy: 1.0)
            XCTAssertEqual(rect.height, 76.0, accuracy: 1.0)
        }
    }

    @MainActor
    @Observable
    fileprivate final class FilterFlipTestModel {
        var ids: [UUID]
        init(ids: [UUID]) { self.ids = ids }
    }

    func testGridListMorphLayoutFilterReorganizationPlacesSurvivingCardsWithoutStall() async throws {
        @MainActor
        final class FilterRecorder {
            var rects: [UUID: CGRect] = [:]
        }

        struct FilterCardSlot: View {
            let id: UUID
            let slot: JadeGridListMorphCoordinator.ItemState
            let choreoSlot: JadeCardChoreographyCoordinator<UUID>.ItemSlot
            let recorder: FilterRecorder

            var body: some View {
                Color.clear
                    .jadeCardChoreography(slot: choreoSlot)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named("filterFlipSpace"))
                    } action: { rect in
                        recorder.rects[id] = rect
                    }
                    .transition(JadeCardChoreography.filterTransition(reduceMotion: false))
                    .layoutValue(key: JadeMorphItemRoleKey.self, value: .item)
                    .layoutValue(key: JadeMorphItemIsListKey.self, value: slot.isList)
            }
        }

        struct FilterStageView: View {
            let model: FilterFlipTestModel
            let coordinator: JadeGridListMorphCoordinator
            let choreography: JadeCardChoreographyCoordinator<UUID>
            let recorder: FilterRecorder

            var body: some View {
                JadeGridListMorphLayout(
                    isList: coordinator.targetIsList,
                    gridColumns: .fixed(3),
                    gridColumnSpacing: 10,
                    gridRowSpacing: 10,
                    listRowSpacing: 6,
                    gridItemHeight: 186,
                    listItemHeight: 76
                ) {
                    ForEach(model.ids, id: \.self) { id in
                        FilterCardSlot(
                            id: id,
                            slot: coordinator.itemState(for: id),
                            choreoSlot: choreography.slot(for: id),
                            recorder: recorder
                        )
                    }
                }
                .animation(JadeCardChoreography.filterFlightAnimation, value: model.ids)
                .frame(width: 680, height: 600, alignment: .topLeading)
                .coordinateSpace(name: "filterFlipSpace")
            }
        }

        let ids = (0..<6).map { _ in UUID() }
        let model = FilterFlipTestModel(ids: ids)
        let coordinator = JadeGridListMorphCoordinator(initialIsList: false)
        let choreography = JadeCardChoreographyCoordinator<UUID>()
        choreography.allowsHeadlessExecution = true
        let recorder = FilterRecorder()

        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 680, height: 600),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        let hostView = NSHostingView(
            rootView: FilterStageView(
                model: model,
                coordinator: coordinator,
                choreography: choreography,
                recorder: recorder
            )
        )
        hostView.frame = NSRect(x: 0, y: 0, width: 680, height: 600)
        window.contentView = hostView
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }

        func pumpLayout(until condition: () -> Bool) async {
            let deadline = Date().addingTimeInterval(1.2)
            while !condition() && Date() < deadline {
                hostView.layoutSubtreeIfNeeded()
                try? await Task.sleep(for: .milliseconds(16))
            }
            hostView.layoutSubtreeIfNeeded()
        }

        await pumpLayout { recorder.rects.count == 6 }
        XCTAssertEqual(recorder.rects[ids[1]]?.minX ?? -1, 230, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[3]]?.minY ?? -1, 196, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.minX ?? -1, 460, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.minY ?? -1, 196, accuracy: 1.0)

        // Filter to surviving cards [1, 3, 5]: surviving cards must re-home to row-0 slots (0, 230, 460), y = 0.
        model.ids = [ids[1], ids[3], ids[5]]
        await pumpLayout {
            abs((recorder.rects[ids[1]]?.minX ?? -1) - 0) < 1.5
                && abs((recorder.rects[ids[3]]?.minX ?? -1) - 230) < 1.5
                && abs((recorder.rects[ids[5]]?.minY ?? -1) - 0) < 1.5
        }
        XCTAssertEqual(recorder.rects[ids[1]]?.minX ?? -1, 0, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[1]]?.minY ?? -1, 0, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[3]]?.minX ?? -1, 230, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[3]]?.minY ?? -1, 0, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.minX ?? -1, 460, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.minY ?? -1, 0, accuracy: 1.0)
        XCTAssertEqual(recorder.rects[ids[5]]?.width ?? -1, 220, accuracy: 1.0)
    }

    func testJadeWarmTabDeckRapidABCAcceleratesExitingSlotWithoutHardCut() async {
        let deckBounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        let deck = JadeWarmTabDeckView<String, Int, Text>(frame: deckBounds)
        let builder: @MainActor (String) -> Text = { Text($0) }
        let style: JadeWarmTabTransitionStyle = .layeredDepthDissolve()

        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )

        // A -> B starts exit on A.
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.isSlotHidden(for: "A"), false)

        // Immediate B -> C while A is still mid-exit: A must NOT hard-cut synchronously;
        // instead it drops to zPosition = 0.0 and runs a short accelerated opacity fade.
        try? await Task.sleep(for: .milliseconds(25))
        deck.apply(
            activeKey: "C",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.isSlotHidden(for: "A"), false, "Rapid A->B->C must accelerate exiting slot A instead of hard-cutting")
        XCTAssertEqual(deck.slotLayerZPosition(for: "A") ?? -1, 0.0, accuracy: 0.001)
        XCTAssertTrue(deck.slotHasActiveOpacityAnimation(for: "A"))
        XCTAssertEqual(deck.isSlotActive(for: "C"), true)

        // After the accelerated exit completes (45–65 ms), A is cleanly parked off-window.
        try? await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(deck.isSlotHidden(for: "A"), true)
        XCTAssertGreaterThanOrEqual(deck.slotStageFrame(for: "A")?.origin.x ?? 0, 100_000)
        XCTAssertEqual(deck.isSlotHidden(for: "C"), false)
        XCTAssertEqual(deck.slotStageFrame(for: "C")?.origin, .zero)
    }

    func testJadeWarmTabDeckMidFlightABAReversalInjectsNegativeC1Velocity() async {
        let deckBounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        let deck = JadeWarmTabDeckView<String, Int, Text>(frame: deckBounds)
        let window = NSWindow(
            contentRect: deckBounds,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = deck
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        let builder: @MainActor (String) -> Text = { Text($0) }
        let style: JadeWarmTabTransitionStyle = .layeredDepthDissolve()

        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )

        // Start A -> B exit (A scales from 1.0 toward 0.992, negative velocity).
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )

        // Reverse B -> A mid-flight (~45 ms into exit).
        try? await Task.sleep(for: .milliseconds(45))
        deck.apply(
            activeKey: "A",
            direction: -1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            pageBuilder: builder
        )

        let injectedVelocity = deck.lastAppliedEnterInitialVelocity(for: "A")
        XCTAssertNotNil(injectedVelocity)
        if let injectedVelocity {
            XCTAssertLessThan(
                injectedVelocity,
                0.0,
                "Mid-flight A->B->A reversal must preserve opposing C1 velocity instead of resetting to 0"
            )
            XCTAssertGreaterThanOrEqual(injectedVelocity, -12.0)
        }
        XCTAssertEqual(deck.isSlotActive(for: "A"), true)
        XCTAssertTrue(deck.slotHasActiveTransformAnimation(for: "A"))
    }

    func testJadeWarmTabDeckActivationKindsAndSearchKeyboardInstantSwitch() {
        let deckBounds = NSRect(x: 0, y: 0, width: 800, height: 600)
        let deck = JadeWarmTabDeckView<String, Int, Text>(frame: deckBounds)
        let builder: @MainActor (String) -> Text = { Text($0) }
        let style: JadeWarmTabTransitionStyle = .layeredDepthDissolve()

        // 1. Initial mount records `.initialMount`.
        deck.apply(
            activeKey: "A",
            direction: 0,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotLastActivationKind(for: "A"), .initialMount)

        // 2. First visit to B records `.coldSwitch`.
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotLastActivationKind(for: "B"), .coldSwitch)

        // 3. Return to cached A records `.warmReturn`.
        deck.apply(
            activeKey: "A",
            direction: -1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotLastActivationKind(for: "A"), .warmReturn)

        // 4. Search navigation uses Tier 0 instant cut (no transform/opacity animation, outgoing parked immediately).
        deck.apply(
            activeKey: "B",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .search,
            pageBuilder: builder
        )
        XCTAssertFalse(deck.slotHasActiveTransformAnimation(for: "B"))
        XCTAssertFalse(deck.slotHasActiveOpacityAnimation(for: "B"))
        XCTAssertEqual(deck.isSlotHidden(for: "A"), true)

        // 5. Keyboard traversal also uses Tier 0 instant cut.
        deck.apply(
            activeKey: "C",
            direction: 1,
            evictionSignature: "v1",
            invalidationToken: 1,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .keyboard,
            pageBuilder: builder
        )
        XCTAssertFalse(deck.slotHasActiveTransformAnimation(for: "C"))
        XCTAssertEqual(deck.slotLastActivationKind(for: "C"), .coldSwitch)
        XCTAssertEqual(deck.isSlotHidden(for: "B"), true)

        // 6. Eviction signature change on active C drops inactive B so next visit to B is `.coldSwitch`.
        deck.apply(
            activeKey: "C",
            direction: 0,
            evictionSignature: "v2",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertFalse(deck.isSlotCached(for: "B"))
        deck.apply(
            activeKey: "B",
            direction: -1,
            evictionSignature: "v2",
            invalidationToken: 2,
            rhythm: .spring,
            disableMotion: false,
            transitionStyle: style,
            navigationCause: .pointerClick,
            pageBuilder: builder
        )
        XCTAssertEqual(deck.slotLastActivationKind(for: "B"), .coldSwitch)
    }

    func testJadeActiveCursorCoordinatorFastPathSkipsUntrackedWindowAndEmptyEligibleSet() {
        let coordinator = JadeActiveCursorCoordinator.shared
        coordinator.resetForTesting()
        defer { coordinator.resetForTesting() }

        let regularWindow = NSWindow(
            contentRect: NSRect(x: 160, y: 160, width: 420, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        regularWindow.isReleasedWhenClosed = false
        defer { regularWindow.orderOut(nil) }

        // Untracked regular key window (e.g. Hub / Settings) must short-circuit without taking cursor ownership.
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 0)
        XCTAssertEqual(coordinator.registeredRegionCount, 0)
        coordinator.refreshForCurrentPointerIfTracking(window: regularWindow)
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 0)
        XCTAssertNil(
            coordinator.resolveStyle(
                atScreenPoint: NSPoint(x: 240, y: 240),
                respectWindowServerTopmost: true
            )
        )

        // When a tracked nonactivating panel has a registered region, points outside all tracked panels
        // still short-circuit to nil without claiming cursor ownership.
        let panel = NSPanel(
            contentRect: NSRect(x: 600, y: 200, width: 240, height: 180),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 180))
        let regionView = NSView(frame: NSRect(x: 20, y: 20, width: 120, height: 80))
        root.addSubview(regionView)
        panel.contentView = root
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }

        coordinator.registerRegion(token: UUID(), view: regionView, style: .resizeHorizontal)
        XCTAssertEqual(coordinator.activeMonitoredWindowCount, 1)
        XCTAssertNil(
            coordinator.resolveStyle(
                atScreenPoint: NSPoint(x: 20, y: 20),
                respectWindowServerTopmost: true
            )
        )
        let insidePoint = panel.convertPoint(toScreen: NSPoint(x: 60, y: 60))
        XCTAssertEqual(
            coordinator.resolveStyle(
                atScreenPoint: insidePoint,
                respectWindowServerTopmost: false
            ),
            .resizeHorizontal
        )
    }
}


