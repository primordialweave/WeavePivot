import AppKit
import Darwin
import QuickLookUI
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveArchiveConvertPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin

@MainActor
final class JadeDesignSystemAndIconsTests: XCTestCase {
    // MARK: - 1. Complete 247-Icon Geometry, Centering, Keyframes & Atlas Verification

    func testJadeIconSystemCoversAllCatalogIconsWithCenteredGeometryKeyframesAndAtlas() throws {
        XCTAssertEqual(JadeIconName.allCases.count, 247)
        XCTAssertEqual(Set(JadeIconName.allCases.map(\.rawValue)).count, 247)

        let realTimeKeyframes: [CGFloat] = [0.0, 0.10, 0.20, 0.35, 0.50, 0.70, 0.85, 1.0]
        let halfSpan: CGFloat = 14.5 // Matches JadeIconRenderer.logicalSpan / 2 (29.0 / 2)

        for icon in JadeIconName.allCases {
            XCTAssertFalse(icon.displayName.isEmpty, "Icon \(icon.rawValue) missing displayName")
            XCTAssertFalse(icon.artifactMotif.isEmpty, "Icon \(icon.rawValue) missing artifactMotif")

            for u in realTimeKeyframes {
                let progress = JadeIconGeo.rease(u)
                let scene = JadeIconScene.forIcon(icon, progress: progress)
                XCTAssertTrue(scene.hasGeometry, "Icon \(icon.rawValue) empty at u=\(u) (t=\(progress))")
                let frameBounds = scene.contentBounds
                XCTAssertFalse(frameBounds.isNull, "Icon \(icon.rawValue) has null bounds at u=\(u) (t=\(progress))")
                let margin: CGFloat = u == 0.0 ? 2.5 : 3.6
                XCTAssertGreaterThanOrEqual(
                    frameBounds.minX,
                    JadeIconGeo.center.x - halfSpan - margin,
                    "Icon \(icon.rawValue) clips left edge at u=\(u): minX=\(frameBounds.minX)"
                )
                XCTAssertLessThanOrEqual(
                    frameBounds.maxX,
                    JadeIconGeo.center.x + halfSpan + margin,
                    "Icon \(icon.rawValue) clips right edge at u=\(u): maxX=\(frameBounds.maxX)"
                )
                XCTAssertGreaterThanOrEqual(
                    frameBounds.minY,
                    JadeIconGeo.center.y - halfSpan - margin,
                    "Icon \(icon.rawValue) clips top edge at u=\(u): minY=\(frameBounds.minY)"
                )
                XCTAssertLessThanOrEqual(
                    frameBounds.maxY,
                    JadeIconGeo.center.y + halfSpan + margin,
                    "Icon \(icon.rawValue) clips bottom edge at u=\(u): maxY=\(frameBounds.maxY)"
                )
            }

            let restScene = JadeIconScene.forIcon(icon, progress: 0.0)
            let bounds = restScene.contentBounds
            XCTAssertFalse(bounds.isNull, "Icon \(icon.rawValue) has null rest bounds")
            XCTAssertEqual(
                bounds.midY,
                JadeIconGeo.center.y,
                accuracy: 1.05,
                "Icon \(icon.rawValue) vertically off-center: midY=\(bounds.midY) (expected ~\(JadeIconGeo.center.y), bounds=\(bounds))"
            )
            XCTAssertEqual(
                bounds.midX,
                JadeIconGeo.center.x,
                accuracy: 1.2,
                "Icon \(icon.rawValue) horizontally off-center: midX=\(bounds.midX) (expected ~\(JadeIconGeo.center.x), bounds=\(bounds))"
            )
        }

        let atlas = JadeIconAtlasShowcaseView()
        let atlasRenderer = ImageRenderer(content: atlas.frame(width: 1220, height: 1260).environment(\.colorScheme, .light))
        atlasRenderer.scale = 2
        let atlasImage = try XCTUnwrap(atlasRenderer.cgImage)
        XCTAssertEqual(atlasImage.width, 2440)
        XCTAssertEqual(atlasImage.height, 2520)

        let darkAtlasRenderer = ImageRenderer(content: atlas.frame(width: 1220, height: 1260).environment(\.colorScheme, .dark))
        darkAtlasRenderer.scale = 2
        let darkAtlasImage = try XCTUnwrap(darkAtlasRenderer.cgImage)
        XCTAssertEqual(darkAtlasImage.width, 2440)
        XCTAssertEqual(darkAtlasImage.height, 2520)

        let storyboard = JadeIconMotionStoryboardView()
        let storyRenderer = ImageRenderer(content: storyboard.frame(width: 1320, height: 780).environment(\.colorScheme, .light))
        storyRenderer.scale = 2
        let storyImage = try XCTUnwrap(storyRenderer.cgImage)
        XCTAssertEqual(storyImage.width, 2640)
        XCTAssertEqual(storyImage.height, 1560)

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try savePNG(atlasImage, to: dirURL.appendingPathComponent("prod-icon-system-atlas.png"))
            try savePNG(darkAtlasImage, to: dirURL.appendingPathComponent("prod-icon-system-atlas-dark.png"))
            try savePNG(storyImage, to: dirURL.appendingPathComponent("prod-icon-motion-frames.png"))
        }
    }

    func testJadeIconMotionMathRealTimeUneaseAndZeroTerminalSlope() {
        XCTAssertEqual(JadeIconGeo.unease(0), 0, accuracy: 1e-6)
        XCTAssertEqual(JadeIconGeo.unease(1), 1, accuracy: 1e-6)

        // Verify strict monotonicity & inverse fidelity against cubic-bezier(0.22, 1, 0.36, 1)
        var previous: CGFloat = -1
        for i in 0...100 {
            let y = CGFloat(i) / 100.0
            let u = JadeIconGeo.unease(y)
            XCTAssertGreaterThanOrEqual(u, previous, "unease must be non-decreasing at y=\(y)")
            XCTAssertGreaterThanOrEqual(u, 0)
            XCTAssertLessThanOrEqual(u, 1)
            previous = u
        }
        // At eased y = 0.80, cubic-bezier(0.22, 1, 0.36, 1) is still early in real time (~0.24..0.34)
        let uAt80 = JadeIconGeo.unease(0.80)
        XCTAssertGreaterThan(uAt80, 0.18)
        XCTAssertLessThan(uAt80, 0.38)

        // Verify dampedWave starts at 0, ends at 0, has near-zero terminal slope for every cycle count,
        // and delivers meaningful mid-flight oscillation energy across real time.
        for cycles in [CGFloat(1.0), 1.5, 2.0, 2.5] {
            XCTAssertEqual(JadeIconGeo.dampedWave(0.0, cycles: cycles), 0.0, accuracy: 1e-6)
            XCTAssertEqual(JadeIconGeo.dampedWave(1.0, cycles: cycles), 0.0, accuracy: 1e-6)
            XCTAssertEqual(JadeIconGeo.dampedWaveLinear(0.0, cycles: cycles), 0.0, accuracy: 1e-6)
            XCTAssertEqual(JadeIconGeo.dampedWaveLinear(1.0, cycles: cycles), 0.0, accuracy: 1e-6)

            let nearEnd = JadeIconGeo.dampedWaveLinear(0.99, cycles: cycles)
            let terminalSlope = abs((0.0 - nearEnd) / 0.01)
            XCTAssertLessThan(terminalSlope, 0.05, "dampedWaveLinear terminal slope snapped for cycles=\(cycles): \(terminalSlope)")

            var peak: CGFloat = 0
            for step in 1..<100 {
                let u = CGFloat(step) / 100.0
                peak = max(peak, abs(JadeIconGeo.dampedWaveLinear(u, cycles: cycles)))
            }
            XCTAssertGreaterThan(peak, 0.25, "dampedWaveLinear peak amplitude collapsed for cycles=\(cycles)")
        }

        // Verify bump, rattle, dampedCosine boundary invariants
        XCTAssertEqual(JadeIconGeo.bump(0), 0, accuracy: 1e-6)
        XCTAssertEqual(JadeIconGeo.bump(1), 0, accuracy: 1e-6)
        XCTAssertGreaterThan(JadeIconGeo.bump(0.85), 0.45)

        XCTAssertEqual(JadeIconGeo.rattle(0, amplitude: 10), 0, accuracy: 1e-6)
        XCTAssertEqual(JadeIconGeo.rattle(1, amplitude: 10), 0, accuracy: 1e-6)

        XCTAssertEqual(JadeIconGeo.dampedCosine(0), 1, accuracy: 1e-6)
        XCTAssertEqual(JadeIconGeo.dampedCosine(1), 0, accuracy: 1e-6)
    }

    func testJadeIconMotionGrammarAndHeadlessMotionMetricsAcrossAllIcons() throws {
        // 1. Verify rease <-> unease exact inverse fidelity across [0, 1]
        XCTAssertEqual(JadeIconGeo.rease(0), 0, accuracy: 1e-6)
        XCTAssertEqual(JadeIconGeo.rease(1), 1, accuracy: 1e-6)
        var prevEased: CGFloat = -1
        for i in 0...100 {
            let u = CGFloat(i) / 100.0
            let eased = JadeIconGeo.rease(u)
            XCTAssertGreaterThanOrEqual(eased, prevEased, "rease must be non-decreasing at u=\(u)")
            XCTAssertEqual(JadeIconGeo.unease(eased), u, accuracy: 2e-3, "unease(rease(u)) round-trip drift at u=\(u)")
            prevEased = eased
        }

        // 2. Verify springSettle tactile boundary and micro-overshoot invariants
        XCTAssertEqual(JadeIconGeo.springSettle(0), 0, accuracy: 1e-6)
        XCTAssertEqual(JadeIconGeo.springSettle(1), 1, accuracy: 1e-6)
        var peakSpring: CGFloat = 0
        for i in 1..<100 {
            let t = CGFloat(i) / 100.0
            peakSpring = max(peakSpring, JadeIconGeo.springSettle(t))
        }
        XCTAssertGreaterThan(peakSpring, 1.01, "springSettle should provide a subtle tactile overshoot > 1.0")
        XCTAssertLessThan(peakSpring, 1.15, "springSettle overshoot should stay restrained < 1.15")

        // 3. Verify logicalToCanvasTransform maps optical center (15.5, 12.5) dead-center for any Canvas size
        for canvasSide in [CGFloat(16), 24, 36, 52, 96] {
            let size = CGSize(width: canvasSide, height: canvasSide)
            let tf = JadeIconGeo.logicalToCanvasTransform(for: size)
            let mappedCenter = JadeIconGeo.center.applying(tf)
            XCTAssertEqual(mappedCenter.x, size.width / 2, accuracy: 1e-4)
            XCTAssertEqual(mappedCenter.y, size.height / 2, accuracy: 1e-4)
        }

        // 4. Verify 7-pattern motion grammar coverage & bilingual strings
        XCTAssertEqual(JadeIconMotionKind.allCases.count, 7)
        var countsByMotion: [JadeIconMotionKind: Int] = [:]
        for kind in JadeIconMotionKind.allCases {
            XCTAssertFalse(kind.zhTitle.isEmpty)
            XCTAssertFalse(kind.enTitle.isEmpty)
            countsByMotion[kind] = 0
        }

        // 5. Verify headless vector MotionMetrics across all 209 icons
        for icon in JadeIconName.allCases {
            countsByMotion[icon.motionKind, default: 0] += 1
            let metrics = JadeIconScene.motionMetrics(for: icon)
            XCTAssertGreaterThanOrEqual(metrics.flattenedLayerCount, 1, "Icon \(icon.rawValue) has zero drawable layers")
            XCTAssertFalse(metrics.restBounds.isNull || metrics.restBounds.isEmpty, "Icon \(icon.rawValue) has empty rest bounds")
            XCTAssertTrue(metrics.hasMeasurableMotion, "Icon \(icon.rawValue) (\(icon.motionKind.rawValue)) has dead/zero motion")

            if icon.motionKind.returnsToRestAtEnd {
                XCTAssertGreaterThan(
                    metrics.maxMidFlightTotalDelta,
                    0.25,
                    "Cyclic icon \(icon.rawValue) (\(icon.motionKind.rawValue)) lacks mid-flight motion: \(metrics.maxMidFlightTotalDelta)"
                )
                XCTAssertLessThan(
                    metrics.restToEndTotalDelta,
                    0.08,
                    "Cyclic icon \(icon.rawValue) (\(icon.motionKind.rawValue)) did not return cleanly to rest at t=1: \(metrics.restToEndTotalDelta)"
                )
            } else {
                XCTAssertGreaterThan(
                    metrics.restToEndTotalDelta,
                    0.20,
                    "Persistent icon \(icon.rawValue) (\(icon.motionKind.rawValue)) has weak rest->end delta: \(metrics.restToEndTotalDelta)"
                )
            }
        }

        for kind in JadeIconMotionKind.allCases {
            XCTAssertGreaterThan(countsByMotion[kind] ?? 0, 0, "Motion grammar kind .\(kind.rawValue) is unused")
        }

        // 6. Verify empty mid-flight sample list isolates maxMidFlightTotalDelta from rest->end delta
        let endpointOnly = JadeIconScene.motionMetrics(for: .clipboard, realTimeSamples: [])
        XCTAssertEqual(endpointOnly.maxMidFlightTotalDelta, 0, accuracy: 1e-6)
        XCTAssertGreaterThan(endpointOnly.restToEndTotalDelta, 0.20)

        // 7. Verify rigid-body compound tools stay within tight cohesion and `.trash` lid stays inside canvas headroom
        for rigidIcon in [JadeIconName.eyedropper, .broom, .music, .toolbox] {
            let rest = JadeIconScene.forIcon(rigidIcon, progress: 0).contentBounds
            for u in [CGFloat(0.20), 0.45, 0.70, 1.0] {
                let bounds = JadeIconScene.forIcon(rigidIcon, progress: JadeIconGeo.rease(u)).contentBounds
                XCTAssertLessThanOrEqual(
                    bounds.width,
                    rest.width + 5.0,
                    "Rigid icon \(rigidIcon.rawValue) sheared horizontally at u=\(u): \(bounds) vs rest \(rest)"
                )
                XCTAssertLessThanOrEqual(
                    bounds.height,
                    rest.height + 5.0,
                    "Rigid icon \(rigidIcon.rawValue) sheared vertically at u=\(u): \(bounds) vs rest \(rest)"
                )
            }
        }
        let trashHoverBounds = JadeIconScene.forIcon(.trash, progress: 1.0).contentBounds
        XCTAssertGreaterThanOrEqual(trashHoverBounds.minY, -2.0, "Trash lid clips top canvas edge at t=1: \(trashHoverBounds)")

        // 8. Verify unified smooth live curve prevents front-loaded 4.55x snapping on direct-progress icons
        XCTAssertEqual(JadeIconGeo.unifiedSmoothProgress(0), 0, accuracy: 1e-6)
        XCTAssertEqual(JadeIconGeo.unifiedSmoothProgress(1), 1, accuracy: 1e-6)
        var prevUnified: CGFloat = -1
        var maxUnifiedSlope: CGFloat = 0
        let sampleSteps = 50
        for step in 0...sampleSteps {
            let u = CGFloat(step) / CGFloat(sampleSteps)
            let y = JadeIconGeo.unifiedSmoothProgress(u)
            XCTAssertGreaterThanOrEqual(y, prevUnified, "unifiedSmoothProgress must be monotonic at u=\(u)")
            if step > 0 {
                maxUnifiedSlope = max(maxUnifiedSlope, (y - prevUnified) * CGFloat(sampleSteps))
            }
            prevUnified = y
        }
        XCTAssertLessThan(maxUnifiedSlope, 1.50, "unifiedSmoothProgress slope must stay calm (got \(maxUnifiedSlope))")
        XCTAssertEqual(JadeIcon.sceneProgress(for: .saveToDesk, linearTime: 0.25), JadeIconGeo.unifiedSmoothProgress(0.25), accuracy: 1e-6)
        XCTAssertEqual(JadeIcon.sceneProgress(for: .bell, linearTime: 0.25), JadeIconGeo.rease(0.25), accuracy: 1e-6)
        XCTAssertEqual(JadeIcon.sceneProgress(for: .flow, linearTime: 0.25), JadeIconGeo.rease(0.25), accuracy: 1e-6)
    }

    func testJadeIconInspectorFilterSnippetAndRenderingProofs() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let zhTable = try TestResourceCatalogLoader.loadLanguageTable("zh-Hans", repoRoot: repoRoot)
        XCTAssertFalse(zhTable.isEmpty, "Failed to load zh-Hans translations from String Catalogs")
        let catalogText: (String) -> String = { key in zhTable[key] ?? key }

        // 1. Multi-dimensional filter behavior (including effective active accent stone resolution)
        let defaultFilter = JadeIconFilter()
        XCTAssertFalse(defaultFilter.isActive)
        XCTAssertEqual(
            JadeIconName.allCases.filter { defaultFilter.matches($0, localizedTitle: catalogText("designSystem.icon.\($0.rawValue)")) }.count,
            JadeIconName.allCases.count
        )
        XCTAssertTrue(defaultFilter.matchesAuxiliary(key: "designSystem.brand.AppIcon", identifier: "AppIcon", localizedTitle: "应用图标"))

        var motionFilter = JadeIconFilter()
        motionFilter.motionKind = .oscillate
        XCTAssertTrue(motionFilter.isActive)
        XCTAssertTrue(motionFilter.hasStructuredFilter)
        let oscillating = JadeIconName.allCases.filter { motionFilter.matches($0, localizedTitle: catalogText("designSystem.icon.\($0.rawValue)")) }
        XCTAssertEqual(Set(oscillating), Set([.bell, .tag, .broom, .warning, .errorCircle, .locationPin, .github, .headphones]))
        XCTAssertFalse(motionFilter.matchesAuxiliary(key: "designSystem.brand.AppIcon", identifier: "AppIcon", localizedTitle: "应用图标"))

        let populatedEmerald = JadeIconFilter.populatedStones(accentMaterial: .imperialEmerald)
        XCTAssertTrue(populatedEmerald.contains(.imperialEmerald))
        for stone in populatedEmerald {
            var stoneFilter = JadeIconFilter()
            stoneFilter.material = stone
            let matched = JadeIconName.allCases.filter {
                stoneFilter.matches(
                    $0,
                    localizedTitle: catalogText("designSystem.icon.\($0.rawValue)"),
                    accentMaterial: .imperialEmerald
                )
            }
            XCTAssertFalse(matched.isEmpty, "Populated stone \(stone.rawValue) matched zero icons")
            XCTAssertTrue(matched.allSatisfy { ($0.semanticMaterial ?? .imperialEmerald) == stone })
        }
        let defaultJadeCount = JadeIconName.allCases.filter { $0.semanticMaterial == nil }.count
        var activeAccentFilter = JadeIconFilter()
        activeAccentFilter.material = .imperialEmerald
        let emeraldMatched = JadeIconName.allCases.filter {
            activeAccentFilter.matches(
                $0,
                localizedTitle: catalogText("designSystem.icon.\($0.rawValue)"),
                accentMaterial: .imperialEmerald
            )
        }
        XCTAssertGreaterThanOrEqual(emeraldMatched.count, defaultJadeCount)

        var searchFilter = JadeIconFilter()
        searchFilter.query = "oscillate"
        let matchedByMotion = JadeIconName.allCases.filter { searchFilter.matches($0, localizedTitle: catalogText("designSystem.icon.\($0.rawValue)")) }
        XCTAssertTrue(matchedByMotion.contains(.bell))

        var zhSearch = JadeIconFilter()
        zhSearch.query = try XCTUnwrap(zhTable["designSystem.icon.clipboard"])
        let matchedByZh = JadeIconName.allCases.filter { zhSearch.matches($0, localizedTitle: catalogText("designSystem.icon.\($0.rawValue)")) }
        XCTAssertTrue(matchedByZh.contains(.clipboard))

        // 2. Ready-to-paste Swift snippet formatting
        XCTAssertEqual(
            JadeIconCodeSnippet.swiftCode(for: .clipboard, style: .relief, size: 52, materialOverride: nil),
            "JadeGlyph(.clipboard, size: 52)"
        )
        XCTAssertEqual(
            JadeIconCodeSnippet.swiftCode(for: .clipboard, style: .relief, size: 36, materialOverride: .lavenderViolet),
            "JadeGlyph(.clipboard, size: 36, material: .lavenderViolet)"
        )
        XCTAssertEqual(
            JadeIconCodeSnippet.swiftCode(for: .eyedropper, style: .duoJade, size: 24, materialOverride: nil),
            "JadeIcon(name: .eyedropper, size: 24, style: .duoJade, useSemanticMaterial: true)"
        )
        XCTAssertEqual(
            JadeIconCodeSnippet.swiftCode(for: .eyedropper, style: .duoJade, size: 24, materialOverride: .blueWater),
            "JadeIcon(name: .eyedropper, size: 24, style: .duoJade, material: .blueWater)"
        )
        XCTAssertEqual(
            JadeIconCodeSnippet.swiftCode(for: .copy, style: .engraved, size: 16, materialOverride: .cinnabarRed),
            "JadeIcon(name: .copy, size: 16, style: .engraved)"
        )

        // 3. Interactive Copy-Code action via injected callback (zero NSPasteboard.general touch) + Light/Dark/Compact proofs
        var capturedSnippets: [String] = []
        let lightCard = JadeIconInspectorCard(
            icon: .eyedropper,
            style: .duoJade,
            text: catalogText,
            onCopySnippet: { capturedSnippets.append($0) }
        )
        let hostWindow = makeHostWindow(content: lightCard.padding(12), size: NSSize(width: 760, height: 340))
        defer { hostWindow.orderOut(nil) }
        let copyButton = try XCTUnwrap(
            elements(in: try XCTUnwrap(hostWindow.contentView)).first {
                $0.accessibilityIdentifier?() == "designSystem.inspector.copyCode"
            }
        )
        XCTAssertEqual(copyButton.accessibilityPerformPress?(), true)
        XCTAssertEqual(
            capturedSnippets,
            [JadeIconCodeSnippet.swiftCode(for: .eyedropper, style: .duoJade, size: 52, materialOverride: nil)]
        )

        let lightImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                lightCard.padding(14).environment(\.colorScheme, .light),
                size: CGSize(width: 760, height: 320),
                scale: 2
            )
        )
        XCTAssertEqual(lightImage.width, 1520)

        let darkImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                lightCard.padding(14).environment(\.colorScheme, .dark),
                size: CGSize(width: 760, height: 320),
                scale: 2
            )
        )
        XCTAssertEqual(darkImage.width, 1520)

        let compactImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                lightCard.padding(12).environment(\.colorScheme, .light),
                size: CGSize(width: 420, height: 520),
                scale: 2
            )
        )
        XCTAssertEqual(compactImage.width, 840)

        let proofView = JadeIconInspectorProofShowcaseView(text: catalogText)
        let proofImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                proofView.environment(\.colorScheme, .light),
                size: CGSize(width: 1180, height: 820),
                scale: 2
            )
        )
        XCTAssertEqual(proofImage.width, 2360)
        XCTAssertEqual(proofImage.height, 1640)

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try savePNG(proofImage, to: dirURL.appendingPathComponent("prod-icon-inspector-proof.png"))
        }
    }

    func testJadeIconCyclicWrapPulseAndActiveSubsurfaceLuminance() throws {
        // 1. Cyclic progress wraps monotonically into [0, 1) with zero snap at integer boundaries.
        XCTAssertEqual(JadeIcon.wrappedCyclicProgress(0.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(JadeIcon.wrappedCyclicProgress(1.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(JadeIcon.wrappedCyclicProgress(2.0), 0.0, accuracy: 1e-6)
        XCTAssertEqual(JadeIcon.wrappedCyclicProgress(0.35), 0.35, accuracy: 1e-6)
        XCTAssertEqual(JadeIcon.wrappedCyclicProgress(1.35), 0.35, accuracy: 1e-6)
        XCTAssertEqual(JadeIcon.wrappedCyclicProgress(2.75), 0.75, accuracy: 1e-6)
        XCTAssertEqual(JadeIcon.wrappedCyclicProgress(.nan), 0.0, accuracy: 1e-6)

        // 2. Tactile pulse metrics return exact rest identity on integers and smooth mid-flight compression + caustic boost.
        let restPulse = JadeIcon.pulseMetrics(for: 0.0)
        XCTAssertEqual(restPulse.scale, 1.0, accuracy: 1e-6)
        XCTAssertEqual(restPulse.glowBoost, 0.0, accuracy: 1e-6)
        let settledPulse = JadeIcon.pulseMetrics(for: 3.0)
        XCTAssertEqual(settledPulse.scale, 1.0, accuracy: 1e-6)
        XCTAssertEqual(settledPulse.glowBoost, 0.0, accuracy: 1e-6)

        let compressPulse = JadeIcon.pulseMetrics(for: 0.25)
        XCTAssertLessThan(compressPulse.scale, 1.0)
        XCTAssertGreaterThan(compressPulse.scale, 0.90)
        XCTAssertGreaterThan(compressPulse.glowBoost, 0.20)

        let reboundPulse = JadeIcon.pulseMetrics(for: 0.75)
        XCTAssertGreaterThan(reboundPulse.scale, 1.0)
        XCTAssertGreaterThan(reboundPulse.glowBoost, 0.20)

        // 3. Active luminescence visibly brightens subsurface jade rendering in both Light and Dark modes.
        func meanLuminance(active: Bool, pulse: Int, scheme: ColorScheme) throws -> Double {
            let renderer = ImageRenderer(
                content: JadeIcon(name: .desk, size: 48, style: .duoJade, active: active, pulse: pulse)
                    .environment(\.jadeIconPreviewProgress, 0.0)
                    .environment(\.jadeIconPreviewAnimated, false)
                    .environment(\.jadeAccentMaterial, .imperialEmerald)
                    .environment(\.colorScheme, scheme)
            )
            renderer.scale = 2
            let cg = try XCTUnwrap(renderer.cgImage)
            let w = cg.width, h = cg.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(
                CGContext(
                    data: &bytes,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w * 4,
                    space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            )
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            var count = 0
            var lum = 0.0
            for i in stride(from: 0, to: bytes.count, by: 4) {
                let a = Double(bytes[i + 3]) / 255.0
                if a > 0.25 {
                    let r = min(1.0, Double(bytes[i]) / 255.0 / a)
                    let g = min(1.0, Double(bytes[i + 1]) / 255.0 / a)
                    let b = min(1.0, Double(bytes[i + 2]) / 255.0 / a)
                    lum += 0.2126 * r + 0.7152 * g + 0.0722 * b
                    count += 1
                }
            }
            XCTAssertGreaterThan(count, 200)
            return lum / Double(count)
        }

        for scheme in [ColorScheme.light, .dark] {
            let idleLum = try meanLuminance(active: false, pulse: 0, scheme: scheme)
            let activeLum = try meanLuminance(active: true, pulse: 1, scheme: scheme)
            XCTAssertGreaterThan(
                activeLum,
                idleLum + 0.005,
                "Active subsurface caustic luminescence must brighten icon in \(scheme) mode (idle=\(idleLum), active=\(activeLum))"
            )
        }

        // 4. Code snippet generator includes active: true only when active is enabled.
        let activeSnippet = JadeIconCodeSnippet.swiftCode(for: .bell, style: .duoJade, size: 24, materialOverride: nil, active: true)
        XCTAssertTrue(activeSnippet.contains("active: true"), "Expected active: true in snippet: \(activeSnippet)")
        let idleSnippet = JadeIconCodeSnippet.swiftCode(for: .bell, style: .duoJade, size: 24, materialOverride: nil, active: false)
        XCTAssertFalse(idleSnippet.contains("active:"), "Did not expect active: in default snippet: \(idleSnippet)")
    }

    @MainActor
    func testJadeIconKnockoutLayerCombinatorsAndGeometryHelpers() throws {
        // 1. New geometry primitives: arrow, arrowHead(corner:), gear, scaleAt
        let (shaft, head) = JadeIconGeo.arrow(from: (6, 12.5), to: (25, 12.5), headLength: 3.6, headHalfWidth: 2.5)
        XCTAssertFalse(shaft.isEmpty)
        XCTAssertFalse(head.isEmpty)
        XCTAssertLessThan(shaft.boundingRect.maxX, 25.0, "Shaft must stop inside arrowhead base")
        XCTAssertEqual(head.boundingRect.maxX, 25.0, accuracy: 0.6)

        let zeroArrow = JadeIconGeo.arrow(from: (15, 12), to: (15, 12))
        XCTAssertTrue(zeroArrow.shaft.isEmpty)
        XCTAssertTrue(zeroArrow.head.isEmpty)

        let gearPath = JadeIconGeo.gear(cx: 15.5, cy: 12.5, teeth: 8, rOut: 11.0, rIn: 8.2, holeRadius: 3.4)
        XCTAssertEqual(gearPath.boundingRect.midX, 15.5, accuracy: 0.25)
        XCTAssertEqual(gearPath.boundingRect.midY, 12.5, accuracy: 0.25)
        XCTAssertGreaterThan(gearPath.boundingRect.width, 19.0)

        let box = JadeIconGeo.rect(10.5, 7.5, 10, 10, r: 2.0)
        let scaled = JadeIconGeo.scaleAt(box, 1.5, pivot: CGPoint(x: 15.5, y: 12.5))
        XCTAssertEqual(scaled.boundingRect.midX, 15.5, accuracy: 0.05)
        XCTAssertEqual(scaled.boundingRect.midY, 12.5, accuracy: 0.05)
        XCTAssertEqual(scaled.boundingRect.width, 15.0, accuracy: 0.1)

        // 2. Knockout layer & combinators (withCornerSeal / withSlash) preserve base contentBounds
        //    and render clean isolated .destinationOut cutouts without erasing outer canvas backdrop.
        let baseDisc = JadeIconScene(layers: [.backJade(JadeIconGeo.circle(15.5, 12.5, 10.5))])
        let sealed = baseDisc.withCornerSeal(at: .bottomRight, radius: 4.5, gap: 1.4)
        XCTAssertEqual(sealed.layerBreakdown.knockoutGroups, 1)
        XCTAssertGreaterThan(sealed.layerBreakdown.fill, 0)

        let slashedHalf = baseDisc.withSlash(trimTo: 0.5)
        let slashedFull = baseDisc.withSlash(trimTo: 1.0)
        XCTAssertEqual(slashedHalf.layerBreakdown.knockoutGroups, 1)
        XCTAssertEqual(slashedFull.layerBreakdown.knockoutGroups, 1)
        XCTAssertEqual(baseDisc.withSlash(trimTo: 0.0).layerBreakdown.knockoutGroups, 0)
        // Degenerate geometry guards must skip knockout cleanly
        XCTAssertEqual(baseDisc.withCornerSeal(radius: 0.0).layerBreakdown.knockoutGroups, 0)
        XCTAssertEqual(baseDisc.withCornerSeal(radius: -2.0).layerBreakdown.knockoutGroups, 0)
        XCTAssertEqual(baseDisc.withSlash(from: (10, 10), to: (10, 10)).layerBreakdown.knockoutGroups, 0)
        XCTAssertEqual(baseDisc.withSlash(width: 0.0).layerBreakdown.knockoutGroups, 0)

        // Render a pure knockout scene over transparent background: center should be punched to alpha == 0
        // while the ring around it stays opaque.
        let punchedScene = JadeIconScene(layers: [
            .knockout(
                mask: JadeIconGeo.circle(15.5, 12.5, 4.5),
                children: [.backJade(JadeIconGeo.circle(15.5, 12.5, 10.5))]
            )
        ])
        XCTAssertEqual(punchedScene.contentBounds.midX, 15.5, accuracy: 0.2)
        let knockoutView = Canvas { ctx, size in
            var mutableCtx = ctx
            JadeIconRenderer.render(
                scene: punchedScene,
                in: &mutableCtx,
                size: size,
                style: .duoJade,
                material: .imperialEmerald,
                monochromeColor: nil,
                flat: false,
                strokeScale: 1.0,
                colorScheme: .light,
                activeIntensity: 0.0
            )
        }
        .frame(width: 64, height: 64)
        let renderer = ImageRenderer(content: knockoutView)
        renderer.scale = 1
        let cg: CGImage = try XCTUnwrap(renderer.cgImage)
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: 64,
                height: 64,
                bitsPerComponent: 8,
                bytesPerRow: 64 * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        let rawBytes = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        let stride = ctx.bytesPerRow
        withExtendedLifetime(ctx) {
            // Center pixel (32, 32) falls inside radius-4.5 knockout hole -> alpha must be near 0.
            let centerAlpha = rawBytes[32 * stride + 32 * 4 + 3]
            XCTAssertLessThan(centerAlpha, 10, "Knockout center pixel should be transparently punched out, got alpha=\(centerAlpha)")
            // Ring pixel (32 + 16, 32) at r ≈ 7.25 logical units -> must remain opaque jade.
            let ringAlpha = rawBytes[32 * stride + 48 * 4 + 3]
            XCTAssertGreaterThan(ringAlpha, 200, "Jade ring outside knockout mask must stay opaque, got alpha=\(ringAlpha)")
        }

        // Verify partial knockout opacity blends cleanly rather than popping 100% transparent at low alpha.
        let halfPunchScene = JadeIconScene(layers: [
            .knockout(
                mask: JadeIconGeo.circle(15.5, 12.5, 4.5),
                opacity: 0.5,
                children: [.backJade(JadeIconGeo.circle(15.5, 12.5, 10.5))]
            )
        ])
        let halfView = Canvas { ctx, size in
            var mutableCtx = ctx
            JadeIconRenderer.render(
                scene: halfPunchScene,
                in: &mutableCtx,
                size: size,
                style: .duoJade,
                material: .imperialEmerald,
                monochromeColor: nil,
                flat: false,
                strokeScale: 1.0,
                colorScheme: .light,
                activeIntensity: 0.0
            )
        }
        .frame(width: 64, height: 64)
        let halfRenderer = ImageRenderer(content: halfView)
        halfRenderer.scale = 1
        let halfCG: CGImage = try XCTUnwrap(halfRenderer.cgImage)
        ctx.clear(CGRect(x: 0, y: 0, width: 64, height: 64))
        ctx.draw(halfCG, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        withExtendedLifetime(ctx) {
            let halfCenterAlpha = rawBytes[32 * stride + 32 * 4 + 3]
            XCTAssertGreaterThan(halfCenterAlpha, 80, "Half-opacity knockout must not punch a 100% hole, got alpha=\(halfCenterAlpha)")
            XCTAssertLessThan(halfCenterAlpha, 180, "Half-opacity knockout should attenuate center alpha, got alpha=\(halfCenterAlpha)")
        }
    }

    @MainActor
    func testJadeIconCatalogPixelOpticalAndStructuralAudit() throws {
        // Auto-pruning waiver table: every entry MUST justify a genuine asymmetric silhouette metric;
        // if an icon is later improved and passes within default bounds, this test fails so stale waivers are removed.
        let auditWaivers: [JadeIconName: Set<String>] = [
            .sortFilter: ["opticalOffsetY"]       // inverted funnel (wide mouth top, narrow stem bottom)
        ]

        // 1. Recursive structural audit: stroke width in [1.4, 2.8], non-nil bandHeight >= 8.0.
        func auditLayers(_ layers: [JadeIconLayer], icon: JadeIconName, failures: inout [String]) {
            for layer in layers {
                switch layer {
                case let .stroke(_, width, _, _, _):
                    if width < 1.39 || width > 2.81 {
                        failures.append("\(icon.rawValue): stroke width \(String(format: "%.2f", width)) outside [1.4, 2.8]")
                    }
                case let .backJade(_, bandHeight, _, _, _),
                     let .frontGlass(_, bandHeight, _, _, _):
                    if let bandHeight, bandHeight < 7.99 {
                        failures.append("\(icon.rawValue): bandHeight \(String(format: "%.2f", bandHeight)) < 8.0")
                    }
                case let .clipped(_, children),
                     let .group(_, children),
                     let .knockout(_, _, children):
                    auditLayers(children, icon: icon, failures: &failures)
                case .ivory, .fill:
                    break
                }
            }
        }

        // 2. Native CGContext pixel optical audit across all 209 icons at 32×32 @2x (64×64 px)
        //    reusing a single CoreGraphics-owned 64×64 sRGB RGBA8 buffer for memory safety & fast execution.
        let dim = 64
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: dim,
                height: dim,
                bitsPerComponent: 8,
                bytesPerRow: dim * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        let rawBytes = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        let stride = ctx.bytesPerRow
        let drawRect = CGRect(x: 0, y: 0, width: dim, height: dim)
        let logicalPerPixel = 29.0 / Double(dim)
        let perimeterTotal = Double(dim * 4 - 4)

        var structuralFailures: [String] = []
        var pixelFailures: [String] = []
        var staleWaivers: [String] = []

        for icon in JadeIconName.allCases {
            let restScene = JadeIconScene.forIcon(icon, progress: 0.0)
            auditLayers(restScene.layers, icon: icon, failures: &structuralFailures)

            let view = JadeIcon(name: icon, size: 32, style: .duoJade, useSemanticMaterial: true)
                .environment(\.jadeIconPreviewProgress, 0.0)
                .environment(\.jadeIconPreviewAnimated, false)
                .environment(\.jadeAccentMaterial, .imperialEmerald)
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let cg = try XCTUnwrap(renderer.cgImage, "Failed to render \(icon.rawValue) for optical audit")

            ctx.clear(drawRect)
            ctx.draw(cg, in: drawRect)

            var inkPixels = 0
            var alphaSum = 0.0
            var sumX = 0.0
            var sumY = 0.0
            var edgeInkPixels = 0

            withExtendedLifetime(ctx) {
                for y in 0..<dim {
                    let isEdgeY = (y == 0 || y == dim - 1)
                    let rowBase = y * stride
                    for x in 0..<dim {
                        let a = Double(rawBytes[rowBase + x * 4 + 3]) / 255.0
                        if a > 0.10 {
                            inkPixels += 1
                            alphaSum += a
                            sumX += (Double(x) + 0.5) * a
                            sumY += (Double(y) + 0.5) * a
                            if isEdgeY || x == 0 || x == dim - 1 {
                                edgeInkPixels += 1
                            }
                        }
                    }
                }
            }

            let inkCoverage = Double(inkPixels) / Double(dim * dim)
            let edgeBleed = Double(edgeInkPixels) / perimeterTotal
            let centroidX = alphaSum > 0 ? sumX / alphaSum : Double(dim) / 2.0
            let centroidY = alphaSum > 0 ? sumY / alphaSum : Double(dim) / 2.0
            let offsetX = (centroidX - Double(dim) / 2.0) * logicalPerPixel
            let offsetY = (centroidY - Double(dim) / 2.0) * logicalPerPixel

            var triggered = Set<String>()
            if inkCoverage < 0.05 || inkCoverage > 0.78 {
                triggered.insert("inkCoverage")
            }
            if abs(offsetX) > 1.80 {
                triggered.insert("opticalOffsetX")
            }
            if abs(offsetY) > 1.80 {
                triggered.insert("opticalOffsetY")
            }
            if edgeBleed > 0.18 {
                triggered.insert("borderEdgeBleed")
            }

            let waived = auditWaivers[icon] ?? []
            for metric in triggered where !waived.contains(metric) {
                pixelFailures.append(
                    String(
                        format: "%@ [%@]: coverage=%.3f offset=(%.2f, %.2f) edgeBleed=%.3f",
                        icon.rawValue, metric, inkCoverage, offsetX, offsetY, edgeBleed
                    )
                )
            }
            for metric in waived where !triggered.contains(metric) {
                staleWaivers.append("\(icon.rawValue) [\(metric)]")
            }
        }

        XCTAssertTrue(
            structuralFailures.isEmpty,
            "Structural audit violations (\(structuralFailures.count)):\n" + structuralFailures.joined(separator: "\n")
        )
        XCTAssertTrue(
            pixelFailures.isEmpty,
            "Pixel optical audit violations (\(pixelFailures.count)):\n" + pixelFailures.joined(separator: "\n")
        )
        XCTAssertTrue(
            staleWaivers.isEmpty,
            "Stale auditWaivers must be pruned:\n" + staleWaivers.joined(separator: "\n")
        )
    }

    func testJadeIconTargetedReviewBoard() throws {
        let envRaw = ProcessInfo.processInfo.environment["JADE_TARGETED_ICONS"] ?? ""
        let requestedNames = envRaw
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let icons: [JadeIconName]
        if requestedNames.isEmpty {
            icons = [.bell, .desk, .eyedropper, .clipboard]
        } else {
            var resolved: [JadeIconName] = []
            for raw in requestedNames {
                let icon = try XCTUnwrap(
                    JadeIconName(rawValue: raw),
                    "Unknown JadeIconName in JADE_TARGETED_ICONS: '\(raw)'"
                )
                resolved.append(icon)
            }
            icons = resolved
        }

        let maxIconsPerPage = 36
        let pages: [[JadeIconName]] = stride(from: 0, to: icons.count, by: maxIconsPerPage).map { start in
            Array(icons[start..<min(start + maxIconsPerPage, icons.count)])
        }
        XCTAssertFalse(pages.isEmpty)

        let outputDirURL: URL?
        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty,
           !requestedNames.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            outputDirURL = dirURL
        } else {
            outputDirURL = nil
        }

        let rowHeight: CGFloat = 112
        for (pageOffset, pageIcons) in pages.enumerated() {
            let pageNumber = pageOffset + 1
            let boardHeight = max(240, 88 + CGFloat(pageIcons.count) * rowHeight)
            let board = JadeIconTargetedReviewBoardView(
                icons: pageIcons,
                pageIndex: pageNumber,
                pageCount: pages.count,
                totalIconCount: icons.count
            )
            .frame(width: 1180, height: boardHeight)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.colorScheme, .light)

            let renderer = ImageRenderer(content: board)
            renderer.scale = 2
            let cg = try XCTUnwrap(
                renderer.cgImage,
                "Failed to render targeted icon review board page \(pageNumber)/\(pages.count)"
            )
            XCTAssertEqual(cg.width, 2360)
            XCTAssertGreaterThanOrEqual(cg.height, 480)
            XCTAssertLessThanOrEqual(
                cg.height,
                8_300,
                "Targeted review board page \(pageNumber)/\(pages.count) exceeded 8,300 px @2x ceiling (Apple Silicon 16,384 px Metal 2D texture guardrail)"
            )

            if let dirURL = outputDirURL {
                let filename = pages.count == 1
                    ? "prod-icon-targeted-review.png"
                    : "prod-icon-targeted-review-p\(pageNumber).png"
                try savePNG(cg, to: dirURL.appendingPathComponent(filename))
            }
        }
    }

    func testJadeIconDarkModeAndFlatContrastAcrossAllMaterials() throws {
        func relativeLuminance(_ color: Color) -> Double {
            let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
            func linearize(_ channel: CGFloat) -> Double {
                let v = Double(min(1, max(0, channel)))
                return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linearize(nsColor.redComponent)
                + 0.7152 * linearize(nsColor.greenComponent)
                + 0.0722 * linearize(nsColor.blueComponent)
        }
        func contrastRatio(_ a: Color, _ b: Color) -> Double {
            let l1 = relativeLuminance(a)
            let l2 = relativeLuminance(b)
            return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
        }
        func meanOpaqueLuminance(_ cgImage: CGImage) -> (opaquePixels: Int, meanLuminance: Double) {
            let width = cgImage.width
            let height = cgImage.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let cs = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: &bytes,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return (0, 0)
            }
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            var count = 0
            var lumSum = 0.0
            for i in stride(from: 0, to: bytes.count, by: 4) {
                let a = Double(bytes[i + 3]) / 255.0
                if a > 0.25 {
                    let r = min(1.0, Double(bytes[i]) / 255.0 / a)
                    let g = min(1.0, Double(bytes[i + 1]) / 255.0 / a)
                    let b = min(1.0, Double(bytes[i + 2]) / 255.0 / a)
                    lumSum += 0.2126 * r + 0.7152 * g + 0.0722 * b
                    count += 1
                }
            }
            return (count, count > 0 ? lumSum / Double(count) : 0)
        }

        let darkIvory = Color(red: 0.90, green: 0.94, blue: 0.925)
        for material in JadeMaterial.allCases {
            // 1. iconGlassSpec.foreground (.deepMark) MUST maintain >= 4.5:1 WCAG contrast on both glass crown and dark ivory
            let glass = material.iconGlassSpec
            let onGlassCrown = contrastRatio(glass.foreground, glass.crown)
            let onDarkIvory = contrastRatio(glass.foreground, darkIvory)
            XCTAssertGreaterThanOrEqual(
                onGlassCrown,
                4.5,
                "Material \(material.rawValue) deepMark contrast on frontGlass crown too low: \(onGlassCrown)"
            )
            XCTAssertGreaterThanOrEqual(
                onDarkIvory,
                4.5,
                "Material \(material.rawValue) deepMark contrast on Dark ivory too low: \(onDarkIvory)"
            )

            // 2. Render Light, Dark, and Dark+flat icons and assert non-empty rasterization
            for (scheme, flatFlag) in [(ColorScheme.light, false), (ColorScheme.dark, false), (ColorScheme.dark, true)] {
                let view = JadeIcon(name: .clipboard, size: 32, style: .relief, material: material)
                    .environment(\.colorScheme, scheme)
                    .environment(\.jadeForceOpaqueFallback, flatFlag)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                let img = try XCTUnwrap(renderer.cgImage)
                let stats = meanOpaqueLuminance(img)
                XCTAssertGreaterThan(
                    stats.opaquePixels,
                    500,
                    "Material \(material.rawValue) rendered sparse/empty in \(scheme) flat=\(flatFlag)"
                )
            }
        }

        // 3. Engraved monochrome mode must flip ink from dark (Light) to bright (Dark)
        let lightEngravedRenderer = ImageRenderer(
            content: JadeIcon(name: .settings, size: 32, style: .engraved, material: .celadonJade)
                .environment(\.colorScheme, .light)
        )
        lightEngravedRenderer.scale = 2
        let lightEngraved = meanOpaqueLuminance(try XCTUnwrap(lightEngravedRenderer.cgImage))

        let darkEngravedRenderer = ImageRenderer(
            content: JadeIcon(name: .settings, size: 32, style: .engraved, material: .celadonJade)
                .environment(\.colorScheme, .dark)
        )
        darkEngravedRenderer.scale = 2
        let darkEngraved = meanOpaqueLuminance(try XCTUnwrap(darkEngravedRenderer.cgImage))

        XCTAssertGreaterThan(lightEngraved.opaquePixels, 400)
        XCTAssertGreaterThan(darkEngraved.opaquePixels, 400)
        XCTAssertLessThan(lightEngraved.meanLuminance, 0.35, "Light engraved icon should use dark ink")
        XCTAssertGreaterThan(darkEngraved.meanLuminance, 0.65, "Dark engraved icon should use bright ink")
    }

    func testJadeIconLocalizationAndPluginDescriptorsHaveZeroSilentFallbacks() throws {
        // 1. Every WeaveSystemIcon preferredSymbolName must resolve explicitly (no nil fallback)
        for sysIcon in WeaveSystemIcon.allCases {
            XCTAssertNotNil(
                JadeIconName.fromLegacySymbolOptional(sysIcon.preferredSymbolName),
                "WeaveSystemIcon.\(sysIcon.rawValue) (\(sysIcon.preferredSymbolName)) silently fell back in fromLegacySymbolOptional"
            )
        }

        // 2. JadeIconName.resolve handles canonical rawValue, legacy SF Symbol, and explicit fallback
        for icon in JadeIconName.allCases {
            XCTAssertEqual(JadeIconName.resolve(icon.rawValue, fallback: .warning), icon)
        }
        XCTAssertEqual(JadeIconName.resolve("clock.arrow.circlepath", fallback: .warning), .clipboard)
        XCTAssertEqual(JadeIconName.resolve("arrow.triangle.branch", fallback: .warning), .flow)
        XCTAssertEqual(JadeIconName.resolve("nonexistent.symbol.xyz", fallback: .warning), .warning)

        // 3. All 5 built-in plugins must declare canonical JadeIconName raw values (zero silent .plugins fallbacks)
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let engine = TaskEngine()
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.jadeicons.\(UUID().uuidString)"))
        let clipboardStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        let deskStore = DeskStore(repository: repo, taskEngine: engine)
        let captureCoordinator = CaptureCoordinator(
            repository: repo,
            taskEngine: engine,
            pasteboardWriter: { _, _ in },
            textPasteboardWriter: { _ in },
            presentsOverlays: false
        )
        let flowRunner = FlowPresetRunner(repository: repo, taskEngine: engine)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: engine
        )
        let archiveStore = ArchiveConvertStore(repository: repo, taskEngine: engine)

        let deskPlugin = DeskPlugin(store: deskStore)
        let clipboardPlugin = ClipboardPlugin(store: clipboardStore, liveMonitoring: false)
        let capturePlugin = CapturePlugin(coordinator: captureCoordinator)
        let flowPlugin = FlowPlugin(runner: flowRunner, orchestrator: orchestrator)
        let archivePlugin = ArchiveConvertPlugin(store: archiveStore)

        let plugins: [any WeavePlugin] = [deskPlugin, clipboardPlugin, capturePlugin, flowPlugin, archivePlugin]
        for plugin in plugins {
            let manifestIcon = try XCTUnwrap(
                plugin.manifest.iconName,
                "Plugin \(plugin.manifest.id) missing manifest.iconName"
            )
            XCTAssertNotNil(
                JadeIconName(rawValue: manifestIcon),
                "Plugin \(plugin.manifest.id) manifest.iconName '\(manifestIcon)' is not a canonical JadeIconName"
            )
            if let sidebarContributor = plugin as? any HubSidebarContributing {
                XCTAssertNotNil(
                    JadeIconName(rawValue: sidebarContributor.sidebarItem.iconName),
                    "Plugin \(plugin.manifest.id) sidebarItem.iconName '\(sidebarContributor.sidebarItem.iconName)' is not a canonical JadeIconName"
                )
            }
            if let commandContributor = plugin as? any QuickCommandContributing {
                for cmd in commandContributor.quickCommands {
                    XCTAssertNotNil(
                        JadeIconName(rawValue: cmd.iconSystemName),
                        "Plugin \(plugin.manifest.id) quickCommand '\(cmd.id)' iconSystemName '\(cmd.iconSystemName)' is not a canonical JadeIconName"
                    )
                }
            }
            if let flowContributor = plugin as? any FlowStepContributing {
                for step in flowContributor.flowSteps {
                    XCTAssertNotNil(
                        JadeIconName(rawValue: step.iconName),
                        "Plugin \(plugin.manifest.id) flowStep '\(step.id)' iconName '\(step.iconName)' is not a canonical JadeIconName"
                    )
                }
            }
            if let contextContributor = plugin as? any DeskContextContributing {
                for action in contextContributor.deskContextActions {
                    XCTAssertNotNil(
                        JadeIconName(rawValue: action.iconSystemName),
                        "Plugin \(plugin.manifest.id) deskContextAction '\(action.id)' iconSystemName '\(action.iconSystemName)' is not a canonical JadeIconName"
                    )
                }
            }
            if let settingsContributor = plugin as? any SettingsContributing {
                XCTAssertNotNil(
                    JadeIconName(rawValue: settingsContributor.settingsDescriptor.iconName),
                    "Plugin \(plugin.manifest.id) settingsDescriptor.iconName '\(settingsContributor.settingsDescriptor.iconName)' is not a canonical JadeIconName"
                )
            }
        }
    }

    func testLegacySystemAndFeatureIconsBridgeCleanlyToJadeIcons() {
        XCTAssertEqual(WeaveSystemIcon.allCases.count, 30)
        for icon in WeaveSystemIcon.allCases {
            let mapped = icon.jadeIcon
            XCTAssertTrue(JadeIconScene.forIcon(mapped, progress: 0.0).hasGeometry, "System icon \(icon) rest empty")
            XCTAssertTrue(JadeIconScene.forIcon(mapped, progress: 1.0).hasGeometry, "System icon \(icon) hover empty")
        }

        XCTAssertEqual(WeaveSystemIcon.flowFailure.jadeIcon, .errorCircle)

        XCTAssertEqual(JadeIconName.fromLegacySymbol("infinity"), .brand)
        XCTAssertEqual(JadeIconName.fromLegacySymbol("square.3.layers.3d"), .desk)
        XCTAssertEqual(JadeIconName.fromLegacySymbol("viewfinder"), .capture)
        XCTAssertEqual(JadeIconName.fromLegacySymbol("doc.zipper"), .archive)
    }

    func testFileExtensionJadeIconResolutionCoversCommonFormats() {
        XCTAssertEqual(JadeIconName.forFileExtension("pdf"), .filePDF)
        XCTAssertEqual(JadeIconName.forFileExtension(".MD"), .fileMarkdown)
        XCTAssertEqual(JadeIconName.forFileExtension("docx"), .fileWord)
        XCTAssertEqual(JadeIconName.forFileExtension("xlsx"), .fileSpreadsheet)
        XCTAssertEqual(JadeIconName.forFileExtension("pptx"), .filePresentation)
        XCTAssertEqual(JadeIconName.forFileExtension("json"), .fileJSON)
        XCTAssertEqual(JadeIconName.forFileExtension("yaml"), .fileJSON)
        XCTAssertEqual(JadeIconName.forFileExtension("html"), .fileHTML)
        XCTAssertEqual(JadeIconName.forFileExtension("swift"), .fileCode)
        XCTAssertEqual(JadeIconName.forFileExtension("py"), .fileCode)
        XCTAssertEqual(JadeIconName.forFileExtension("png"), .fileImage)
        XCTAssertEqual(JadeIconName.forFileExtension("mp3"), .fileAudio)
        XCTAssertEqual(JadeIconName.forFileExtension("mp4"), .fileVideo)
        XCTAssertEqual(JadeIconName.forFileExtension("zip"), .fileArchive)
        XCTAssertEqual(JadeIconName.forFileExtension("dmg"), .fileArchive)
        XCTAssertEqual(JadeIconName.forFileExtension("otf"), .fileFont)
        XCTAssertEqual(JadeIconName.forFileExtension("sqlite"), .fileDatabase)
        XCTAssertEqual(JadeIconName.forFileExtension("unknownext"), .document)

        let pdfAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/design-spec.pdf"),
            contentFingerprint: "fp-file-pdf"
        )
        XCTAssertEqual(JadeIconName.forAsset(pdfAsset), .filePDF)

        let swiftAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/ShellViews.swift"),
            contentFingerprint: "fp-file-swift"
        )
        XCTAssertEqual(JadeIconName.forAsset(swiftAsset), .fileCode)
    }

    // MARK: - 2. Jade Materials, Layout Contract, Motion & Settings Persistence

    func testJadeMaterialSpectrumAndAccentPersistenceRoundTrip() throws {
        XCTAssertEqual(JadeMaterial.allCases.count, 10)
        XCTAssertEqual(
            JadeMaterial.accentChoices,
            [
                .imperialEmerald,
                .celadonJade,
                .blueWater,
                .amberHoney,
                .roseHibiscus,
                .lavenderViolet,
                .cinnabarRed,
                .muttonFatWhite,
                .obsidianInk,
                .obsidianGold
            ]
        )
        XCTAssertEqual(Set(JadeMaterial.accentChoices), Set(JadeMaterial.allCases))

        for material in JadeMaterial.allCases {
            XCTAssertFalse(material.displayName.isEmpty)
            XCTAssertGreaterThan(material.spec.luster, 0.3)
            XCTAssertTrue(material.softSelectionSpec.isLight)
        }

        // Verify 10th stone variety (`鎏金墨玉 / Obsidian Gold Jade`) renders dark cabochon stone in Light
        // and luminous champagne-gold `.duoJade` back-jade jewel in Dark mode (`ADR-030` V4.5).
        XCTAssertEqual(JadeMaterial.obsidianGold.displayName, "鎏金墨玉")
        XCTAssertFalse(JadeMaterial.obsidianGold.spec.isLight)
        let darkBackJade = JadeMaterial.obsidianGold.resolvedIconBackSpec(for: .dark)
        XCTAssertTrue(darkBackJade.isLight)
        XCTAssertEqual(JadeSurfacePalette.obsidianGold.rawValue, "obsidianGold")

        let store = SettingsStore(mode: .ephemeral)
        let updated = try store.update { prefs in
            prefs.accentMaterialRawValue = JadeMaterial.blueWater.rawValue
        }
        XCTAssertEqual(updated.accentMaterialRawValue, "blueWater")
        XCTAssertEqual(JadeMaterial(rawValue: updated.accentMaterialRawValue), .blueWater)

        // Verify backward compatibility with legacy settings JSON lacking `accentMaterialRawValue`
        let legacyJSON = Data("{\"language\":\"zhHans\",\"settings\":{}}".utf8)
        let decodedLegacy = try JSONDecoder().decode(PersistedPreferences.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.accentMaterialRawValue, "imperialEmerald")
    }

    func testJadeLayoutMatchesUnifiedFilesColumnContract() {
        XCTAssertEqual(JadeLayout.windowDefaultWidth, 1380)
        XCTAssertEqual(JadeLayout.windowDefaultHeight, 840)
        XCTAssertEqual(JadeLayout.windowMinWidth, 1020)
        XCTAssertEqual(JadeLayout.windowMinHeight, 620)
        XCTAssertEqual(JadeLayout.sidebarWidth, 158)
        XCTAssertEqual(JadeLayout.leadingColumnRatio, 0.156, accuracy: 0.0001)
        XCTAssertEqual(JadeLayout.trailingColumnRatio, 0.264, accuracy: 0.0001)
        XCTAssertEqual(JadeLayout.columnSpacing, 10)
    }

    func testJadeMotionCollapsesWhenReduceMotionEnabled() {
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: false))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.selection, reduceMotion: false))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.hover, reduceMotion: false))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.page, reduceMotion: false))
        XCTAssertNotNil(JadeMotion.resolve(JadeMotion.enter, reduceMotion: false))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.selection, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.hover, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.page, reduceMotion: true))
        XCTAssertNil(JadeMotion.resolve(JadeMotion.enter, reduceMotion: true))
    }

    // MARK: - 3. Live Jade Custom Controls & Accessibility Verification

    func testJadeCustomControlsUpdateStateAndExposeLiveAccessibility() throws {
        var selection = 0
        let segWindow = makeHostWindow(
            content: JadeSegmentedControl(
                titles: ["我的流程", "预设中心"],
                selection: Binding(get: { selection }, set: { selection = $0 }),
                style: .gem
            ).padding(16),
            size: NSSize(width: 280, height: 80)
        )
        defer { segWindow.orderOut(nil) }
        let segButtons = elements(in: try XCTUnwrap(segWindow.contentView)).filter { $0.accessibilityRole?() == .button }
        XCTAssertEqual(segButtons.count, 2)
        XCTAssertEqual(segButtons[0].isAccessibilitySelected?(), true)
        XCTAssertEqual(segButtons[1].accessibilityPerformPress?(), true)
        XCTAssertEqual(selection, 1)

        var switchOn = false
        var checkboxOn = true
        let toggleWindow = makeHostWindow(
            content: VStack(spacing: 12) {
                Toggle("迷雾隐匿", isOn: Binding(get: { switchOn }, set: { switchOn = $0 }))
                    .toggleStyle(.jadeSwitch)
                Toggle("移除元数据", isOn: Binding(get: { checkboxOn }, set: { checkboxOn = $0 }))
                    .toggleStyle(.jadeCheckbox)
            }.padding(16),
            size: NSSize(width: 280, height: 120)
        )
        defer { toggleWindow.orderOut(nil) }
        let toggleItems = elements(in: try XCTUnwrap(toggleWindow.contentView)).filter {
            let role = $0.accessibilityRole?()
            return role == .button || role == .checkBox
        }
        XCTAssertEqual(toggleItems.count, 2)
        XCTAssertEqual(toggleItems[0].accessibilityPerformPress?(), true)
        XCTAssertTrue(switchOn)
        XCTAssertEqual(toggleItems[1].accessibilityPerformPress?(), true)
        XCTAssertFalse(checkboxOn)

        var sliderVal = 70.0
        let sliderWindow = makeHostWindow(
            content: JadeSlider(
                label: "压缩质量",
                value: Binding(get: { sliderVal }, set: { sliderVal = $0 }),
                range: 20...100,
                step: 5,
                display: "\(Int(sliderVal))%"
            ).padding(16),
            size: NSSize(width: 280, height: 60)
        )
        defer { sliderWindow.orderOut(nil) }
        let sliderTarget = try XCTUnwrap(
            elements(in: try XCTUnwrap(sliderWindow.contentView)).first { ($0.accessibilityLabel?() ?? "") == "压缩质量" }
        )
        XCTAssertEqual(sliderTarget.accessibilityPerformIncrement?(), true)
        XCTAssertEqual(sliderVal, 75.0)
        XCTAssertEqual(sliderTarget.accessibilityPerformDecrement?(), true)
        XCTAssertEqual(sliderVal, 70.0)

        var dropdownVal = "简体中文"
        let ddWindow = makeHostWindow(
            content: JadeDropdown(
                label: "界面语言",
                value: Binding(get: { dropdownVal }, set: { dropdownVal = $0 }),
                options: ["简体中文", "English"]
            ).padding(16),
            size: NSSize(width: 240, height: 60)
        )
        defer { ddWindow.orderOut(nil) }
        let ddTarget = try XCTUnwrap(
            elements(in: try XCTUnwrap(ddWindow.contentView)).first { ($0.accessibilityLabel?() ?? "") == "界面语言" }
        )
        let axVal = (ddTarget as? NSObject)?
            .perform(#selector(NSAccessibilityProtocol.accessibilityValue))?
            .takeUnretainedValue() as? String
        XCTAssertEqual(axVal, "简体中文")

        var captionTapped = false
        let captionWindow = makeHostWindow(
            content: JadeCaptionAction(icon: .copy, title: "复制", height: 52, selected: true) {
                captionTapped = true
            }.padding(12),
            size: NSSize(width: 120, height: 80)
        )
        defer { captionWindow.orderOut(nil) }
        let captionBtn = try XCTUnwrap(
            elements(in: try XCTUnwrap(captionWindow.contentView)).first { $0.accessibilityRole?() == .button }
        )
        XCTAssertEqual(captionBtn.isAccessibilitySelected?(), true)
        XCTAssertEqual(captionBtn.accessibilityPerformPress?(), true)
        XCTAssertTrue(captionTapped)

        var circularTapped = false
        let dockWindow = makeHostWindow(
            content: JadeInspectorActionDock {
                JadeCaptionAction(
                    icon: .pinFilled,
                    title: "固定",
                    height: 36,
                    selected: true,
                    showsTitle: false,
                    circular: true
                ) {
                    circularTapped = true
                }
            }.padding(12),
            size: NSSize(width: 240, height: 80)
        )
        defer { dockWindow.orderOut(nil) }
        let circularBtn = try XCTUnwrap(
            elements(in: try XCTUnwrap(dockWindow.contentView)).first { $0.accessibilityRole?() == .button }
        )
        XCTAssertEqual(circularBtn.isAccessibilitySelected?(), true)
        XCTAssertEqual(circularBtn.accessibilityPerformPress?(), true)
        XCTAssertTrue(circularTapped)
    }

    func testJadeFileDialogTriggeredFromSwiftUIButtonStaysClickableAndCleansUp() async throws {
        func pumpMainRunLoop(seconds: TimeInterval) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }

        func clickCenter(of element: AnyObject, in window: NSWindow) throws {
            let screenFrame = try XCTUnwrap(element.accessibilityFrame?())
            XCTAssertGreaterThan(screenFrame.width, 1)
            XCTAssertGreaterThan(screenFrame.height, 1)
            let screenCenter = NSPoint(x: screenFrame.midX, y: screenFrame.midY)
            let windowPoint = window.convertPoint(fromScreen: screenCenter)
            let now = ProcessInfo.processInfo.systemUptime
            let down = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: .leftMouseDown,
                    location: windowPoint,
                    modifierFlags: [],
                    timestamp: now,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 1,
                    clickCount: 1,
                    pressure: 1
                )
            )
            let up = try XCTUnwrap(
                NSEvent.mouseEvent(
                    with: .leftMouseUp,
                    location: windowPoint,
                    modifierFlags: [],
                    timestamp: now + 0.01,
                    windowNumber: window.windowNumber,
                    context: nil,
                    eventNumber: 2,
                    clickCount: 1,
                    pressure: 0
                )
            )
            window.sendEvent(down)
            window.sendEvent(up)
        }

        // 1. Triggering JadeFileDialog synchronously from a real SwiftUI Button mouseUp must NOT freeze
        //    AppKit event processing or starve @MainActor tasks, and must present a native NSOpenPanel.
        @MainActor
        final class DialogTestState {
            weak var hostWindow: NSWindow?
            var activeDialog: JadeFileDialog?
            var syncCompletionURLs: [URL]?
        }
        let state = DialogTestState()
        let triggerHost = makeHostWindow(
            content: JadeButton("选择插件包", variant: .primary) {
                state.activeDialog = JadeFileDialog.beginOpen(
                    selection: .folders,
                    treatsPackagesAsFolders: true,
                    prompt: "选择",
                    message: "请选择插件目录",
                    relativeTo: state.hostWindow
                ) { urls in
                    state.syncCompletionURLs = urls
                }
            }
            .accessibilityIdentifier("test.openDialog.trigger")
            .padding(24),
            size: NSSize(width: 420, height: 180)
        )
        state.hostWindow = triggerHost
        defer {
            state.activeDialog?.cancel()
            triggerHost.orderOut(nil)
            pumpMainRunLoop(seconds: 0.05)
        }
        triggerHost.makeKeyAndOrderFront(nil)
        pumpMainRunLoop(seconds: 0.05)

        let triggerButton = try XCTUnwrap(
            elements(in: try XCTUnwrap(triggerHost.contentView)).first {
                $0.accessibilityIdentifier?() == "test.openDialog.trigger"
            }
        )
        try clickCenter(of: triggerButton, in: triggerHost)
        pumpMainRunLoop(seconds: 0.12)

        let presented = try XCTUnwrap(state.activeDialog, "Clicking SwiftUI button should present JadeFileDialog")
        XCTAssertTrue(presented.isPresentedAsSheet, "Visible normal host window should host native NSOpenPanel as a sheet")
        let openPanel = try XCTUnwrap(presented.testingPanel as? NSOpenPanel)
        XCTAssertTrue(openPanel.canChooseDirectories)
        XCTAssertFalse(openPanel.canChooseFiles)
        XCTAssertTrue(openPanel.treatsFilePackagesAsDirectories)
        XCTAssertEqual(openPanel.prompt, "选择")
        XCTAssertEqual(openPanel.message, "请选择插件目录")
        XCTAssertEqual(JadeFileDialog.testingActiveDialogCount, 1)

        // Verify MainActor async work is NOT starved while the native panel sheet is active.
        var asyncTickedWhileOpen = false
        let tickTask = Task { @MainActor in
            asyncTickedWhileOpen = true
        }
        await tickTask.value
        XCTAssertTrue(asyncTickedWhileOpen)

        presented.cancel()
        pumpMainRunLoop(seconds: 0.05)
        XCTAssertEqual(state.syncCompletionURLs, [], "Cancelling native JadeFileDialog must deliver [] and clean up")
        XCTAssertEqual(JadeFileDialog.testingActiveDialogCount, 0)
        state.activeDialog = nil

        // 2. Verify native NSSavePanel factory configuration.
        let savePanel = JadeFileDialog.makeNativePanel(
            for: .save(suggestedName: "Export.png", types: [.png])
        )
        XCTAssertFalse(savePanel is NSOpenPanel)
        XCTAssertEqual(savePanel.nameFieldStringValue, "Export.png")
        XCTAssertEqual(savePanel.allowedContentTypes, [.png])
        XCTAssertTrue(savePanel.canCreateDirectories)

        // 3. Cancelling the awaiting Task dismisses the native panel and cleans up activeDialogs cleanly.
        let cancelableTask = Task { @MainActor in
            await JadeFileDialog.open(
                selection: .folders,
                treatsPackagesAsFolders: true,
                relativeTo: triggerHost
            )
        }
        defer { cancelableTask.cancel() }
        for _ in 0..<80 where JadeFileDialog.testingActiveDialogCount == 0 {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(JadeFileDialog.testingActiveDialogCount, 1)
        cancelableTask.cancel()
        let cancelledURLs = await cancelableTask.value
        pumpMainRunLoop(seconds: 0.05)
        XCTAssertEqual(cancelledURLs, [])
        XCTAssertEqual(JadeFileDialog.testingActiveDialogCount, 0)
    }

    @MainActor
    func testJadeTextInputFocusCoordinatorOutsideClickDecisionAndButtonEmphases() throws {
        // 1. Outside-click resignation rules for text inputs
        let inputRect = CGRect(x: 40, y: 120, width: 220, height: 34)
        XCTAssertFalse(
            JadeTextInputFocusCoordinator.shouldResignFirstResponder(
                eventLocationInWindow: CGPoint(x: 100, y: 135),
                activeContainerRect: inputRect,
                hitViewIsTextInput: false
            ),
            "Clicking inside the active input container (including padding/clear button) must not resign focus"
        )
        XCTAssertTrue(
            JadeTextInputFocusCoordinator.shouldResignFirstResponder(
                eventLocationInWindow: CGPoint(x: 320, y: 135),
                activeContainerRect: inputRect,
                hitViewIsTextInput: false
            ),
            "Clicking outside onto a non-input view must resign focus"
        )
        XCTAssertFalse(
            JadeTextInputFocusCoordinator.shouldResignFirstResponder(
                eventLocationInWindow: CGPoint(x: 320, y: 135),
                activeContainerRect: inputRect,
                hitViewIsTextInput: true
            ),
            "Clicking directly onto another editable text input lets AppKit transfer focus without double-resign"
        )
        XCTAssertTrue(
            JadeTextInputFocusCoordinator.shouldResignFirstResponder(
                eventLocationInWindow: CGPoint(x: 10, y: 10),
                activeContainerRect: .zero,
                hitViewIsTextInput: false
            ),
            "Empty fallback rect must still resign when clicking non-input area"
        )

        // 2. Five-tier JadePill.Emphasis (prominent / regular / soft / destructiveSoft / destructive) renders cleanly
        let emphases: [JadePill.Emphasis] = [.prominent, .regular, .soft, .destructiveSoft, .destructive]
        for emphasis in emphases {
            for (scheme, palette) in [
                (ColorScheme.light, JadeSurfacePalette.celadon),
                (ColorScheme.dark, JadeSurfacePalette.celadon),
                (ColorScheme.dark, JadeSurfacePalette.obsidianGold)
            ] {
                let pill = JadePill("Action", icon: .trash, emphasis: emphasis) {}
                    .environment(\.colorScheme, scheme)
                    .environment(\.jadeSurfacePalette, palette)
                    .padding(6)
                let renderer = ImageRenderer(content: pill)
                renderer.scale = 1
                let cg = try XCTUnwrap(renderer.cgImage, "Failed to render JadePill emphasis=\(emphasis)")
                XCTAssertGreaterThan(cg.width, 20)
                XCTAssertGreaterThan(cg.height, 20)
            }
        }

        // 3. Settings icon renders consistently across relief/duoJade and hover progress without structural identity swap
        for style in [JadeIconStyle.duoJade, .relief] {
            for progress in [0.0, 0.5, 1.0] {
                let icon = JadeIcon(name: .settings, size: 22, style: style)
                    .environment(\.jadeIconHovered, progress > 0)
                    .environment(\.jadeIconSuppressLocalHover, true)
                    .environment(\.jadeIconPreviewProgress, progress)
                let renderer = ImageRenderer(content: icon)
                renderer.scale = 2
                let cg = try XCTUnwrap(renderer.cgImage, "Failed to render .settings style=\(style) p=\(progress)")
                XCTAssertGreaterThan(cg.width, 30)
                XCTAssertGreaterThan(cg.height, 30)
            }
        }
    }

    func testTranslationEngineIDIconsResolveToUniqueDedicatedJadeIcons() {
        var resolved: Set<JadeIconName> = []
        for engine in TranslationEngineID.allCases {
            let icon = JadeIconName(rawValue: engine.iconName)
            XCTAssertNotNil(
                icon,
                "TranslationEngineID.\(engine.rawValue) iconName '\(engine.iconName)' must match a canonical JadeIconName (JUI-15)"
            )
            if let icon {
                XCTAssertTrue(
                    resolved.insert(icon).inserted,
                    "TranslationEngineID.\(engine.rawValue) reuses duplicate icon .\(icon.rawValue) (JUI-15)"
                )
                let scene = JadeIconScene.forIcon(icon, progress: 0.0)
                XCTAssertFalse(scene.layers.isEmpty, "Dedicated engine icon .\(icon.rawValue) must draw layers")
            }
        }
        XCTAssertEqual(resolved.count, TranslationEngineID.allCases.count)
    }
}
