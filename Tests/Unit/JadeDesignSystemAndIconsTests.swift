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
    // MARK: - 1. Complete 213-Icon Geometry, Centering, Keyframes & Atlas Verification

    func testJadeIconSystemCoversAllCatalogIconsWithCenteredGeometryKeyframesAndAtlas() throws {
        XCTAssertEqual(JadeIconName.allCases.count, 213)
        XCTAssertEqual(Set(JadeIconName.allCases.map(\.rawValue)).count, 213)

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
    }

    func testJadeIconInspectorFilterSnippetAndRenderingProofs() throws {
        let stringsURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("WeavePivot/Resources/Localizable.xcstrings")
        let data = try Data(contentsOf: stringsURL)
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try XCTUnwrap(root["strings"] as? [String: [String: Any]])
        var zhTable: [String: String] = [:]
        for (key, entry) in entries {
            if let locs = entry["localizations"] as? [String: Any],
               let zh = locs["zh-Hans"] as? [String: Any],
               let unit = zh["stringUnit"] as? [String: Any],
               let value = unit["value"] as? String {
                zhTable[key] = value
            }
        }
        XCTAssertFalse(zhTable.isEmpty, "Failed to load zh-Hans translations from Localizable.xcstrings")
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
        XCTAssertEqual(Set(oscillating), Set([.bell, .tag, .broom, .warning, .errorCircle, .locationPin, .github]))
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
        XCTAssertEqual(JadeMaterial.allCases.count, 9)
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
                .obsidianInk
            ]
        )
        XCTAssertEqual(Set(JadeMaterial.accentChoices), Set(JadeMaterial.allCases))

        for material in JadeMaterial.allCases {
            XCTAssertFalse(material.displayName.isEmpty)
            XCTAssertGreaterThan(material.spec.luster, 0.3)
            XCTAssertTrue(material.softSelectionSpec.isLight)
        }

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
    }

    func testJadeBadgeAndTagPillFormattingAndAccessibility() throws {
        XCTAssertEqual(JadeBadge.formatted(0), "0")
        XCTAssertEqual(JadeBadge.formatted(-5), "0")
        XCTAssertEqual(JadeBadge.formatted(42), "42")
        XCTAssertEqual(JadeBadge.formatted(120, maxCount: 99), "99+")
        XCTAssertEqual(JadeBadge.formatted(1200, maxCount: 999), "999+")
        XCTAssertEqual(JadeBadge.formatted(1200, maxCount: nil), "1200")

        var removed = false
        let view = HStack(spacing: 8) {
            JadeBadge(count: 18, style: .subtle)
            JadeBadge(count: 128, style: .selected, maxCount: 99)
            JadeBadge(count: 3, style: .accent, material: .cinnabarRed)
            JadeTagPill(title: "设计素材", icon: .tag, emphasis: .soft) {
                removed = true
            }
        }
        .padding(14)

        let window = makeHostWindow(content: view, size: NSSize(width: 340, height: 64))
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)
        let all = elements(in: host)

        XCTAssertNotNil(all.first { $0.accessibilityLabel?() == "18" })
        XCTAssertNotNil(all.first { $0.accessibilityLabel?() == "99+" })

        let removeButton = try XCTUnwrap(all.first { $0.accessibilityRole?() == .button && ($0.accessibilityLabel?() ?? "") == "设计素材" })
        XCTAssertEqual(removeButton.accessibilityPerformPress?(), true)
        XCTAssertTrue(removed)
    }

    func testFullHeightSidebarRailWrapsTrafficLightsAtMinAndDefaultSizes() throws {
        let content = ZStack(alignment: .leading) {
            JadeWallpaper().ignoresSafeArea()
            ZStack(alignment: .leading) {
                Color.clear
                    .jadeSurface(.floatingGlass, radius: 23)
                    .frame(width: JadeLayout.sidebarWidth)
                    .padding([.leading, .vertical], JadeLayout.windowInset)
                    .accessibilityElement()
                    .accessibilityIdentifier("sidebar-glass-rail")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .ignoresSafeArea()

            HStack(spacing: 11) {
                Color.clear.frame(width: JadeLayout.sidebarWidth)
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(JadeLayout.windowInset)
            .ignoresSafeArea(.container, edges: .top)
        }

        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: JadeLayout.windowDefaultWidth, height: JadeLayout.windowDefaultHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.toolbar = NSToolbar(identifier: "WeavePivotTestSidebarTitlebar")
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        let hosting = NSHostingController(rootView: content.environment(\.accessibilityEnabled, true))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        defer { window.orderOut(nil) }

        for size in [
            NSSize(width: JadeLayout.windowMinWidth, height: JadeLayout.windowMinHeight),
            NSSize(width: JadeLayout.windowDefaultWidth, height: JadeLayout.windowDefaultHeight)
        ] {
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: false)
            window.orderBack(nil)
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()

            let host = try XCTUnwrap(window.contentView)
            let railElement = try XCTUnwrap(
                elements(in: host).first { $0.accessibilityIdentifier?() == "sidebar-glass-rail" }
            )
            let railScreen = try XCTUnwrap(railElement.accessibilityFrame?())
            let railInWindow = CGRect(
                x: railScreen.minX - window.frame.minX,
                y: railScreen.minY - window.frame.minY,
                width: railScreen.width,
                height: railScreen.height
            )
            XCTAssertEqual(railInWindow.minX, JadeLayout.windowInset, accuracy: 1.5)
            XCTAssertEqual(railInWindow.minY, JadeLayout.windowInset, accuracy: 1.5)
            XCTAssertEqual(railInWindow.width, JadeLayout.sidebarWidth, accuracy: 1.5)
            XCTAssertEqual(railInWindow.height, size.height - 2 * JadeLayout.windowInset, accuracy: 1.5)

            let filigreeInsetRect = railInWindow.insetBy(dx: 4.5, dy: 4.5)
            let innerCornerRadius: CGFloat = 18.5
            let topLeftCenter = CGPoint(
                x: filigreeInsetRect.minX + innerCornerRadius,
                y: filigreeInsetRect.maxY - innerCornerRadius
            )
            for kind: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                let button = try XCTUnwrap(window.standardWindowButton(kind))
                let frame = button.convert(button.bounds, to: nil)
                XCTAssertFalse(frame.isEmpty)
                XCTAssertTrue(railInWindow.contains(frame), "\(kind) \(frame) outside sidebar rail \(railInWindow)")
                XCTAssertTrue(filigreeInsetRect.contains(frame), "\(kind) \(frame) outside filigree inset border \(filigreeInsetRect)")
                if kind == .closeButton {
                    let buttonCenter = CGPoint(x: frame.midX, y: frame.midY)
                    let dx = max(0, topLeftCenter.x - buttonCenter.x)
                    let dy = max(0, buttonCenter.y - topLeftCenter.y)
                    let radialEdge = hypot(dx, dy) + frame.width / 2
                    XCTAssertLessThan(
                        radialEdge,
                        innerCornerRadius,
                        "close button \(frame) clipped by filigree corner radius \(innerCornerRadius)"
                    )
                }
            }

            if size.width == JadeLayout.windowDefaultWidth,
               let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty,
               let themeFrame = window.contentView?.superview {
                let cropRect = NSRect(x: 0, y: themeFrame.bounds.height - 260, width: 320, height: 260)
                if let rep = themeFrame.bitmapImageRepForCachingDisplay(in: cropRect) {
                    themeFrame.cacheDisplay(in: cropRect, to: rep)
                    if let cgImage = rep.cgImage {
                        let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                        try savePNG(cgImage, to: dirURL.appendingPathComponent("live-sidebar-rail.png"))
                    }
                }
            }
        }

        // Verify live custom Jade top bar + NSTextField search capsule render cleanly (no double magnifying glass).
        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let barView = ZStack {
                JadeWallpaper()
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    JadeIconGroup {
                        JadeIconButton(icon: .mistVeil, title: "雾隐遮罩", size: 32, standAlone: false) {}
                        JadeIconButton(icon: .workspaceProfiles, title: "工作区场景", size: 32, standAlone: false) {}
                        JadeIconButton(icon: .profile, title: "关于", size: 32, standAlone: false) {}
                    }
                    ShellWorkspaceSearchField(
                        prompt: "搜索剪贴板历史...",
                        clearLabel: "清除",
                        text: .constant(""),
                        focusRequest: 0
                    )
                    .frame(width: 268, height: 36)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .frame(width: 520, height: 64)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.colorScheme, .light)

            let barWindow = makeHostWindow(content: barView, size: NSSize(width: 520, height: 64))
            defer { barWindow.orderOut(nil) }
            barWindow.contentView?.layoutSubtreeIfNeeded()
            barWindow.displayIfNeeded()
            if let contentView = barWindow.contentView,
               let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) {
                contentView.cacheDisplay(in: contentView.bounds, to: rep)
                if let cgImage = rep.cgImage {
                    let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                    try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                    try savePNG(cgImage, to: dirURL.appendingPathComponent("live-custom-topbar.png"))
                }
            }
        }
    }

    func testJadeSurfaceTiersRenderInStandardAndOpaqueFallbackModes() throws {
        let showcase = JadeComponentShowcaseView()
        let normalImage = try XCTUnwrap(
            renderInteractiveViewCGImage(showcase, size: CGSize(width: 960, height: 560), scale: 2)
        )
        XCTAssertEqual(normalImage.width, 1920)
        XCTAssertEqual(normalImage.height, 1120)

        let fallbackImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                showcase.environment(\.jadeForceOpaqueFallback, true),
                size: CGSize(width: 960, height: 560),
                scale: 2
            )
        )
        XCTAssertEqual(fallbackImage.width, 1920)
        XCTAssertEqual(fallbackImage.height, 1120)

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try savePNG(normalImage, to: dirURL.appendingPathComponent("prod-component-showcase.png"))
            try savePNG(fallbackImage, to: dirURL.appendingPathComponent("prod-component-showcase-fallback.png"))
        }
    }

    /// Regression for `F-01` (`CMT-22`): Dark Mode + Reduce Transparency must never white-out Jade surfaces or OFF switches
    /// via zero-opacity `.shadow(.inner(...))` fills on macOS 27 SwiftUI.
    func testDarkReduceTransparencyNeverRendersPureWhiteSurfaces() throws {
        func centerLuminance<V: View>(of view: V, size: CGSize = CGSize(width: 120, height: 60)) throws -> (r: UInt8, g: UInt8, b: UInt8) {
            let renderer = ImageRenderer(
                content: view
                    .frame(width: size.width, height: size.height)
                    .environment(\.colorScheme, .dark)
                    .environment(\.jadeForceOpaqueFallback, true)
            )
            renderer.scale = 1
            let cg = try XCTUnwrap(renderer.cgImage)
            let rgba = try XCTUnwrap(
                CapturePrecisionInstrumentEngine.sampleRGBA(in: cg, normalizedPoint: CGPoint(x: 0.5, y: 0.5))
            )
            return (rgba.red, rgba.green, rgba.blue)
        }

        for tier in [JadeSurfaceTier.shell, .card, .inset] {
            let px = try centerLuminance(of: Color.clear.jadeSurface(tier, radius: 16))
            XCTAssertLessThan(
                max(px.r, px.g, px.b), 95,
                "Dark + Reduce Transparency \(tier) surface must remain dark obsidian, got RGB(\(px.r),\(px.g),\(px.b))"
            )
        }

        let offSwitch = Toggle("", isOn: .constant(false))
            .toggleStyle(.jadeSwitch)
            .labelsHidden()
        let switchCG = try XCTUnwrap(
            renderInteractiveViewCGImage(
                offSwitch
                    .padding(8)
                    .frame(width: 62, height: 42)
                    .background(Color.black)
                    .environment(\.colorScheme, .dark)
                    .environment(\.jadeForceOpaqueFallback, true),
                size: CGSize(width: 62, height: 42),
                scale: 1
            )
        )
        // Sample the right half of the OFF switch track (away from the left-side thumb)
        let trackPx = try XCTUnwrap(
            CapturePrecisionInstrumentEngine.sampleRGBA(in: switchCG, normalizedPoint: CGPoint(x: 0.68, y: 0.5))
        )
        XCTAssertLessThan(
            max(trackPx.red, trackPx.green, trackPx.blue), 110,
            "Dark + Reduce Transparency OFF JadeSwitch track must not blow out to white, got RGB(\(trackPx.red),\(trackPx.green),\(trackPx.blue))"
        )
    }

    // MARK: - 4. Production Hub Views Live Mounting & Render Proof Verification

    func testDeskQuickPreviewButtonOpensSystemQuickLookAndHonorsMist() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-desk-quicklook-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("library.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs")))
        )
        let preview = ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("previews"))
        defer { preview.cleanUpStagedFiles() }
        let store = DeskStore(repository: repository, taskEngine: TaskEngine(), quickLookController: preview)
        let contents = Data("Desk Quick Look regression fixture".utf8)
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "txt"),
            contentFingerprint: "desk-quicklook-fixture",
            byteCount: Int64(contents.count)
        )

        do {
            _ = try await repository.publishManagedAssets([
                .init(asset: asset, title: "Desk Preview", searchText: "Desk Preview", blobData: contents)
            ])
            await store.reload()
            store.selection.selectSingle(asset.id)
            let window = makeHostWindow(
                content: DeskHubView(store: store, localize: { $0 }),
                size: NSSize(width: 1220, height: 820)
            )
            defer { window.orderOut(nil) }
            let host = try XCTUnwrap(window.contentView)
            let button = try XCTUnwrap(elements(in: host).first {
                ($0.accessibilityLabel?() ?? $0.accessibilityTitle?()) == "desk.action.preview"
            })

            let panel = try XCTUnwrap(QLPreviewPanel.shared())
            panel.orderOut(nil)
            _ = button.accessibilityPerformPress?()
            for _ in 0..<100 {
                if panel.isVisible { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertTrue(panel.isVisible, "The Desk footer action must open the system Quick Look panel")
            XCTAssertNil(window.attachedSheet, "A successful Quick Look preview must not present a custom sheet")
            XCTAssertTrue(panel.dataSource === preview)
            let item = try XCTUnwrap(preview.previewPanel(panel, previewItemAt: 0))
            let url = try XCTUnwrap(item.previewItemURL)
            XCTAssertEqual(try Data(contentsOf: url), contents, "Preview must read from the Desk repository")

            _ = button.accessibilityPerformPress?()
            for _ in 0..<100 {
                if !panel.isVisible { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertFalse(panel.isVisible, "Repeating the preview action must close the same item")

            let reopened = await store.previewWithQuickLook(asset)
            XCTAssertTrue(reopened)
            XCTAssertTrue(panel.isVisible)
            store.setMistEnabled(true)
            for _ in 0..<100 {
                if !panel.isVisible { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertFalse(panel.isVisible)
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
            let openedWhileMasked = await store.previewWithQuickLook(asset)
            XCTAssertFalse(openedWhileMasked)
            XCTAssertNil(window.attachedSheet)
            preview.cleanUpStagedFiles()
            await repository.close()
        } catch {
            preview.cleanUpStagedFiles()
            await repository.close()
            throw error
        }
    }

    func testDeskAndClipboardOpenWindowActionsRouteTheSelectedAsset() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .inlineText("Independent asset window fixture"),
            contentFingerprint: "asset-window-route-fixture"
        )
        try await repository.upsert(asset)

        let desk = DeskStore(repository: repository, taskEngine: TaskEngine())
        let clipboard = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board))
        await desk.reload()
        await clipboard.reload()
        desk.selection.selectSingle(asset.id)
        QLPreviewPanel.shared()?.orderOut(nil)

        var openedDeskID: UUID?
        var openedClipboardID: UUID?
        let deskWindow = makeHostWindow(
            content: DeskHubView(store: desk, localize: { $0 }, onOpenAssetWindow: { openedDeskID = $0.id }),
            size: NSSize(width: 1220, height: 820)
        )
        defer { deskWindow.orderOut(nil) }
        let clipboardWindow = makeHostWindow(
            content: ClipboardHubView(store: clipboard, onOpenAssetWindow: { openedClipboardID = $0.id }, localize: { $0 }),
            size: NSSize(width: 1220, height: 820)
        )
        defer { clipboardWindow.orderOut(nil) }

        for window in [deskWindow, clipboardWindow] {
            let host = try XCTUnwrap(window.contentView)
            let button = try XCTUnwrap(elements(in: host).first {
                ($0.accessibilityLabel?() ?? $0.accessibilityTitle?()) == "detail.action.openWindow"
            })
            _ = button.accessibilityPerformPress?()
            XCTAssertNil(window.attachedSheet)
        }
        XCTAssertEqual(openedDeskID, asset.id)
        XCTAssertEqual(openedClipboardID, asset.id)
        XCTAssertFalse(QLPreviewPanel.shared()?.isVisible == true)
    }

    func testClipboardListAndGridLoadSourceFileThumbnails() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let files = [
            (name: "sync.ts", source: """
            export const ready = true;
            export async function sync() {
                return "TypeScript fixture";
            }
            """),
            (name: "bootstrap.go", source: """
            package main

            import "fmt"
            func main() {
                fmt.Println("Go fixture")
            }
            """)
        ]
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let assets = try files.map { fixture in
            let url = directory.appendingPathComponent(fixture.name)
            try fixture.source.write(to: url, atomically: true, encoding: .utf8)
            return WeaveAsset(
                kind: .file,
                scopes: [.clipboardHistory],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: url.path),
                contentFingerprint: fixture.name,
                byteCount: Int64(fixture.source.utf8.count)
            )
        }
        for asset in assets {
            _ = try await repository.upsert(asset)
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let localize: @MainActor @Sendable (String) -> String = { ShellL10n.text($0, language: .zhHans) }
        for mode in [CollectionViewMode.list, .grid] {
            // Each presentation must request both rows from an empty thumbnail cache.
            let store = ClipboardStore(
                repository: repository,
                broker: PasteboardBroker(board: board),
                thumbnailService: ThumbnailService(mode: .memoryOnly),
                localize: localize
            )
            store.viewMode = mode
            await store.reload()
            XCTAssertEqual(Set(store.items.map(\.id)), Set(assets.map(\.id)))
            XCTAssertTrue(store.thumbnails.isEmpty)

            let window = makeHostWindow(
                content: ZStack {
                    JadeWallpaper()
                    ClipboardHubView(store: store, localize: localize).padding(12)
                }
                .environment(\.colorScheme, .light)
                .transaction { $0.disablesAnimations = true },
                size: NSSize(width: 1240, height: 690)
            )
            defer { window.orderOut(nil) }
            let host = try XCTUnwrap(window.contentView)
            for _ in 0..<120 {
                if assets.allSatisfy({ store.thumbnails[$0.id] != nil }) { break }
                try await Task.sleep(for: .milliseconds(20))
            }

            let renderedThumbnails = try assets.map { asset in
                let thumbnail = try XCTUnwrap(
                    store.thumbnails[asset.id],
                    "Missing \(asset.preferredDisplayTitle) thumbnail in \(mode)"
                )
                let bitmap = try XCTUnwrap(thumbnail.representations.first as? NSBitmapImageRep)
                XCTAssertGreaterThan(bitmap.pixelsWide, 64)
                XCTAssertEqual(Double(bitmap.pixelsHigh) / Double(bitmap.pixelsWide), 0.70, accuracy: 0.02)
                return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            }
            XCTAssertNotEqual(renderedThumbnails[0], renderedThumbnails[1], "Distinct source files must produce distinct previews")

            if let path = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !path.isEmpty {
                let outputDirectory = URL(fileURLWithPath: path, isDirectory: true)
                try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
                try await Task.sleep(for: .milliseconds(100))
                host.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let suffix = mode == .list ? "list" : "grid"
                try savePNG(try XCTUnwrap(bitmap.cgImage), to: outputDirectory.appendingPathComponent("clipboard-source-\(suffix).png"))
            }
        }
    }

    func testSingleExternalFileWindowShowsSourceOrEmbeddedPreview() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let sourceURL = directory.appendingPathComponent("sync.ts")
        let documentURL = directory.appendingPathComponent("Project notes.txt")
        let missingURL = directory.appendingPathComponent("Moved file.go")
        let source = """
        import { readFile } from "node:fs/promises";

        interface Snapshot {
        \tpath: string;
        \tbytes: number;
        }

        // 仅用于本地的预览样例
        export async function sync(path: string): Promise<Snapshot> {
        \tconst data = await readFile(path);
        \treturn { path, bytes: data.length };
        }

        const DEFAULT_PATH = "snapshot.json";

        """
        let document = "Synthetic document for Quick Look.\n"
        try source.write(to: sourceURL, atomically: true, encoding: .utf8)
        try document.write(to: documentURL, atomically: true, encoding: .utf8)

        let clipboardRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let deskRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.currentUserSettings.appearance.themeMode = .celadonLight
        controller.clipboardStore = ClipboardStore(repository: clipboardRepository, broker: PasteboardBroker(board: board))
        controller.deskStore = DeskStore(repository: deskRepository, taskEngine: controller.taskEngine)
        defer { controller.assetWindows.closeAll() }

        func fileAsset(_ url: URL, scope: RetentionScope) -> WeaveAsset {
            WeaveAsset(
                kind: .file,
                scopes: [scope],
                payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: url.path),
                contentFingerprint: url.lastPathComponent,
                customAlias: url.lastPathComponent
            )
        }

        func waitFor<T>(_ value: () -> T?, file: StaticString = #filePath, line: UInt = #line) async throws -> T {
            for _ in 0..<100 {
                if let result = value() { return result }
                try await Task.sleep(for: .milliseconds(20))
            }
            return try XCTUnwrap(value(), file: file, line: line)
        }

        func window(for url: URL) -> AssetImageWindow? {
            NSApp.windows.first {
                $0 is AssetImageWindow && $0.isVisible && $0.title == url.lastPathComponent
            } as? AssetImageWindow
        }

        func firstSubview<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
            if let match = view as? T { return match }
            return view.subviews.lazy.compactMap { firstSubview(type, in: $0) }.first
        }

        func capture(_ window: NSWindow, filename: String) throws {
            guard let path = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !path.isEmpty else { return }
            let output = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            let frame = try XCTUnwrap(window.contentView?.superview)
            frame.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let bitmap = try XCTUnwrap(frame.bitmapImageRepForCachingDisplay(in: frame.bounds))
            frame.cacheDisplay(in: frame.bounds, to: bitmap)
            try savePNG(try XCTUnwrap(bitmap.cgImage), to: output.appendingPathComponent(filename))
        }

        let sourceAsset = fileAsset(sourceURL, scope: .clipboardHistory)
        try await clipboardRepository.upsert(sourceAsset)
        controller.openClipboardAssetWindow(sourceAsset)
        let sourceWindow = try await waitFor { window(for: sourceURL) }
        let sourceHost = try XCTUnwrap(sourceWindow.contentView)
        let textView = try await waitFor { firstSubview(NSTextView.self, in: sourceHost) }
        XCTAssertEqual(textView.string, source)
        XCTAssertFalse(textView.isEditable)
        XCTAssertTrue(textView.isSelectable)
        let font = try XCTUnwrap(textView.font)
        let narrow = NSAttributedString(string: "iiii", attributes: [.font: font]).size().width
        let wide = NSAttributedString(string: "WWWW", attributes: [.font: font]).size().width
        XCTAssertEqual(narrow, wide, accuracy: 0.1)
        sourceHost.layoutSubtreeIfNeeded()
        let sourceScrollView = try XCTUnwrap(textView.enclosingScrollView)
        XCTAssertGreaterThan(sourceScrollView.bounds.height, sourceHost.bounds.height * 0.75)
        XCTAssertNil(firstSubview(QLPreviewView.self, in: sourceHost))
        let storage = try XCTUnwrap(textView.textStorage)
        func color(of token: String) throws -> NSColor {
            let range = (source as NSString).range(of: token)
            return try XCTUnwrap(storage.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor)
        }
        let keyword = try color(of: "interface")
        let comment = try color(of: "// 仅用于本地的预览样例")
        let literal = try color(of: "\"snapshot.json\"")
        XCTAssertNotEqual(keyword, comment)
        XCTAssertNotEqual(keyword, literal)
        XCTAssertNotEqual(comment, literal)

        if ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"] != nil {
            sourceWindow.appearance = NSAppearance(named: .aqua)
            try capture(sourceWindow, filename: "source-bamboo-typescript-light.png")
            controller.currentUserSettings.appearance.themeMode = .obsidianDark
            sourceWindow.appearance = NSAppearance(named: .darkAqua)
            try await Task.sleep(for: .milliseconds(100))
            try capture(sourceWindow, filename: "source-bamboo-typescript-dark.png")
        }

        let documentAsset = fileAsset(documentURL, scope: .deskResident)
        try await deskRepository.upsert(documentAsset)
        controller.openDeskAssetWindow(documentAsset)
        let documentWindow = try await waitFor { window(for: documentURL) }
        let documentHost = try XCTUnwrap(documentWindow.contentView)
        let preview = try await waitFor { firstSubview(QLPreviewView.self, in: documentHost) }
        XCTAssertEqual(preview.previewItem?.previewItemURL.resolvingSymlinksInPath(), documentURL.resolvingSymlinksInPath())
        documentHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(preview.bounds.height, documentHost.bounds.height * 0.8)

        let missingAsset = fileAsset(missingURL, scope: .clipboardHistory)
        try await clipboardRepository.upsert(missingAsset)
        controller.openClipboardAssetWindow(missingAsset)
        let missingWindow = try await waitFor { window(for: missingURL) }
        let missingHost = try XCTUnwrap(missingWindow.contentView)
        if ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"] != nil {
            try await Task.sleep(for: .milliseconds(200))
            try capture(missingWindow, filename: "single-file-unavailable.png")
        }
        XCTAssertNil(firstSubview(QLPreviewView.self, in: missingHost))
        XCTAssertNil(firstSubview(NSTextView.self, in: missingHost))
        XCTAssertEqual(try Data(contentsOf: sourceURL), Data(source.utf8))
        XCTAssertEqual(try Data(contentsOf: documentURL), Data(document.utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingURL.path))
    }

    func testMultiFileAssetWindowPreviewsAndNavigatesInPlace() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = ["First document.txt", "Second image.png", "Third source.ts", "Fourth document.txt"]
        let urls = names.map { directory.appendingPathComponent($0) }
        for url in urls where url.pathExtension == "txt" {
            try "Synthetic bundle preview fixture".write(to: url, atomically: true, encoding: .utf8)
        }
        let bundleSource = "export const label: string = \"Fixture\";\n"
        try bundleSource.write(to: urls[2], atomically: true, encoding: .utf8)
        let imageContext = try XCTUnwrap(CGContext(
            data: nil, width: 180, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        imageContext.setFillColor(red: 0.2, green: 0.5, blue: 0.4, alpha: 1)
        imageContext.fill(CGRect(x: 0, y: 0, width: 180, height: 120))
        try savePNG(try XCTUnwrap(imageContext.makeImage()), to: urls[1])

        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.clipboardStore = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board))
        defer { controller.assetWindows.closeAll() }
        let title = "Bundle " + UUID().uuidString
        let asset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: urls[0].path),
            contentFingerprint: title,
            customAlias: title,
            bundledFilePaths: urls.map(\.path)
        )
        try await repository.upsert(asset)
        controller.openClipboardAssetWindow(asset)

        var visibleWindow: AssetImageWindow?
        for _ in 0..<100 {
            visibleWindow = NSApp.windows.first { $0.title == title && $0.isVisible } as? AssetImageWindow
            if visibleWindow != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let window = try XCTUnwrap(visibleWindow)
        let host = try XCTUnwrap(window.contentView)
        func click(x: CGFloat, y: CGFloat) throws {
            let point = CGPoint(x: x, y: window.frame.height - y)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
                ))
                window.sendEvent(event)
            }
        }

        func capture(_ name: String) throws {
            guard let path = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"],
                  let view = host.superview else { return }
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let rect = view.bounds
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: rect))
            view.cacheDisplay(in: rect, to: image)
            try savePNG(try XCTUnwrap(image.cgImage), to: URL(fileURLWithPath: path).appendingPathComponent(name))
        }

        func preview(in view: NSView) -> QLPreviewView? {
            if let preview = view as? QLPreviewView { return preview }
            return view.subviews.lazy.compactMap(preview(in:)).first
        }

        func expectPreview(_ expected: URL?) async throws {
            for _ in 0..<100 {
                if preview(in: host)?.previewItem?.previewItemURL == expected { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(preview(in: host)?.previewItem?.previewItemURL, expected)
        }

        func imageEditorViewport(in view: NSView) -> NSScrollView? {
            if let scrollView = view as? NSScrollView, scrollView is any AssetImageTextSelectionCopying {
                return scrollView
            }
            return view.subviews.lazy.compactMap(imageEditorViewport(in:)).first
        }

        func sourceText(in view: NSView) -> NSTextView? {
            if let textView = view as? NSTextView, textView.accessibilityIdentifier() == "asset.source.text" {
                return textView
            }
            return view.subviews.lazy.compactMap(sourceText(in:)).first
        }

        func expectSource() async throws {
            for _ in 0..<100 {
                if sourceText(in: host)?.string == bundleSource { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            XCTAssertEqual(sourceText(in: host)?.string, bundleSource)
            XCTAssertNil(preview(in: host))
        }

        func sendArrow(_ key: UInt16, character: String) throws {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: character, isARepeat: false, keyCode: key
            ))
            window.sendEvent(event)
        }

        try await expectPreview(nil)
        try await Task.sleep(for: .milliseconds(200))
        try capture("bundle-overview.png")
        try click(x: window.frame.midX - window.frame.minX, y: window.frame.height / 2)
        try await expectPreview(urls[0])
        host.layoutSubtreeIfNeeded()
        let documentPreview = try XCTUnwrap(preview(in: host))
        let previewFrame = documentPreview.convert(documentPreview.bounds, to: nil)
        XCTAssertGreaterThan(previewFrame.height, window.frame.height * 0.8)
        XCTAssertLessThan(previewFrame.minY, 32)
        try capture("bundle-detail.png")

        try sendArrow(124, character: "\u{F703}")
        for _ in 0..<100 {
            if imageEditorViewport(in: host) != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNotNil(imageEditorViewport(in: host))
        try await expectPreview(nil)
        try capture("bundle-image-detail.png")

        try sendArrow(124, character: "\u{F703}")
        try await expectSource()
        try capture("bundle-source-detail.png")
        try sendArrow(124, character: "\u{F703}")
        try await expectPreview(urls[3])
        try sendArrow(124, character: "\u{F703}")
        try await expectPreview(urls[3])
        try sendArrow(123, character: "\u{F702}")
        try await expectSource()

        let detailControlsY = window.frame.height - previewFrame.midY
        try click(x: window.frame.width - 40, y: detailControlsY)
        try await expectPreview(urls[3])
        try click(x: 40, y: detailControlsY)
        try await expectSource()
        try click(x: window.frame.width - 40, y: detailControlsY + 44)
        try await expectPreview(nil)
        for _ in 0..<100 {
            if sourceText(in: host) == nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNil(sourceText(in: host))
        XCTAssertFalse(QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared()?.isVisible == true)
    }

    func testNativeAssetWindowsReadTheirOwnRepositoriesAndCloseForMist() async throws {
        _ = NSApplication.shared
        let deskRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let clipboardRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.clipboardStore = ClipboardStore(repository: clipboardRepository, broker: PasteboardBroker(board: board))
        controller.deskStore = DeskStore(repository: deskRepository, taskEngine: controller.taskEngine)
        defer { controller.assetWindows.closeAll() }

        let id = UUID()
        let deskTitle = "Desk image " + id.uuidString
        let clipboardTitle = "Clipboard image " + id.uuidString

        func makeAsset(scope: RetentionScope, title: String, width: Int) throws -> SQLiteAssetRepository.ManagedAssetDraft {
            let context = try XCTUnwrap(CGContext(
                data: nil,
                width: width,
                height: 464,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(red: 0.25, green: 0.50, blue: 0.75, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: 464))
            context.setFillColor(red: 0.73, green: 0.86, blue: 0.77, alpha: 1)
            context.fillEllipse(in: CGRect(x: 60, y: 180, width: 240, height: 240))
            context.setFillColor(red: 0.21, green: 0.40, blue: 0.37, alpha: 1)
            context.fillEllipse(in: CGRect(x: 190, y: -200, width: 720, height: 432))
            let image = try XCTUnwrap(context.makeImage())
            let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            let asset = WeaveAsset(
                id: id,
                kind: .image,
                scopes: [scope],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                contentFingerprint: title,
                byteCount: Int64(png.count),
                customAlias: title
            )
            return .init(asset: asset, title: title, searchText: title, blobData: png)
        }

        let deskDraft = try makeAsset(scope: .deskResident, title: deskTitle, width: 736)
        let clipboardDraft = try makeAsset(scope: .clipboardHistory, title: clipboardTitle, width: 660)
        _ = try await deskRepository.publishManagedAssets([deskDraft])
        _ = try await clipboardRepository.publishManagedAssets([clipboardDraft])
        let deskImage = await AssetWindowController.loadImage(for: deskDraft.asset, repository: deskRepository)
        let clipboardImage = await AssetWindowController.loadImage(for: clipboardDraft.asset, repository: clipboardRepository)
        XCTAssertEqual(deskImage?.pixels.width, 736)
        XCTAssertEqual(clipboardImage?.pixels.width, 660)

        controller.openDeskAssetWindow(deskDraft.asset)
        controller.openClipboardAssetWindow(clipboardDraft.asset)

        var deskWindow: NSWindow?
        var clipboardWindow: NSWindow?
        for _ in 0..<100 {
            deskWindow = NSApp.windows.first { $0.isVisible && $0.title == deskTitle }
            clipboardWindow = NSApp.windows.first { $0.isVisible && $0.title == clipboardTitle }
            if deskWindow != nil && clipboardWindow != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let visibleDesk = try XCTUnwrap(deskWindow)
        let visibleClipboard = try XCTUnwrap(clipboardWindow)
        XCTAssertFalse(visibleDesk === visibleClipboard)
        XCTAssertNotNil(visibleDesk.contentView)
        XCTAssertNotNil(visibleClipboard.contentView)
        XCTAssertNil(visibleDesk.sheetParent)
        XCTAssertNil(visibleClipboard.sheetParent)
        for window in [visibleDesk, visibleClipboard] {
            XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
            XCTAssertTrue(window.titlebarAppearsTransparent)
            XCTAssertEqual(window.titleVisibility, .hidden)
            XCTAssertEqual(window.toolbarStyle, .unified)
            XCTAssertFalse(try XCTUnwrap(window.standardWindowButton(.closeButton)).isHidden)
        }

        if let path = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !path.isEmpty {
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if let frame = visibleDesk.contentView?.superview,
               let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                frame.layoutSubtreeIfNeeded()
                visibleDesk.displayIfNeeded()
                frame.cacheDisplay(in: frame.bounds, to: bitmap)
                try savePNG(try XCTUnwrap(bitmap.cgImage), to: directory.appendingPathComponent("asset-image-window.png"))
            }
        }
        controller.setMistEnabled(true)
        XCTAssertFalse(visibleDesk.isVisible)
        XCTAssertFalse(visibleClipboard.isVisible)
        XCTAssertNil(visibleDesk.contentView)
        XCTAssertNil(visibleClipboard.contentView)
    }

    func testProductionJadeHubViewsRenderAndExposeControlsInLiveWindow() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let engine = TaskEngine()
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.jade-ui.\(UUID().uuidString)"))

        // Seed realistic non-sensitive fixture items across Desk & Clipboard
        let sampleText = WeaveAsset(
            kind: .text,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .inlineText("func weave() -> String { return \"WeavePivot\" }"),
            contentFingerprint: "jade-ui-text-1",
            sourceBundleID: "com.apple.dt.Xcode",
            isPinned: true,
            byteCount: 48
        )
        _ = try await repo.upsert(sampleText, title: "WeaveSnippet.swift", searchText: "func weave WeavePivot")

        let sampleLink = WeaveAsset(
            kind: .link,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .inlineText("https://pw.studio"),
            contentFingerprint: "jade-ui-link-1",
            sourceBundleID: "com.apple.Safari",
            byteCount: 17
        )
        _ = try await repo.upsert(sampleLink, title: "https://pw.studio", searchText: "https://pw.studio")

        let deskStore = DeskStore(repository: repo, taskEngine: engine)
        await deskStore.reload()

        let clipboardStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        await clipboardStore.reload()

        let flowRunner = FlowPresetRunner(repository: repo, taskEngine: engine)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: engine
        )
        let archiveStore = ArchiveConvertStore(repository: repo, taskEngine: engine)
        let localize: (String) -> String = { key in key }

        // Verify DeskHubView live frame & non-collapsed interactive buttons
        let deskView = ZStack {
            JadeWallpaper()
            DeskHubView(store: deskStore, localize: localize, onSendToFlow: { _ in }, onStartCapture: {})
                .padding(10)
        }
        let deskWindow = makeHostWindow(content: deskView, size: NSSize(width: 1220, height: 820))
        defer { deskWindow.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(120))
        deskWindow.contentView?.layoutSubtreeIfNeeded()
        deskWindow.displayIfNeeded()

        let deskHost = try XCTUnwrap(deskWindow.contentView)
        let deskControls = elements(in: deskHost)
        for key in ["detail.action.openWindow", "capture.action.copy", "desk.action.export", "desk.action.preview"] {
            let match = try XCTUnwrap(
                deskControls.first { ($0.accessibilityLabel?() ?? $0.accessibilityTitle?()) == key },
                "Missing live DeskHubView control: \(key)"
            )
            let frame = try XCTUnwrap(match.accessibilityFrame?())
            XCTAssertGreaterThan(frame.width, 20, "\(key) collapsed horizontally")
            XCTAssertGreaterThan(frame.height, 20, "\(key) collapsed vertically")
        }

        // Verify all 5 upgraded production hub views render cleanly via ImageRenderer at 1220 × 820
        let pages: [(String, AnyView)] = [
            ("desk", AnyView(DeskHubView(store: deskStore, localize: localize, onSendToFlow: { _ in }, onStartCapture: {}))),
            ("clipboard", AnyView(ClipboardHubView(store: clipboardStore, localize: localize))),
            ("capture", AnyView(CaptureHubView(deskStore: deskStore, permissionState: .granted, localize: localize, onStartCapture: {}))),
            ("flow", AnyView(FlowHubView(runner: flowRunner, orchestrator: orchestrator, localize: localize))),
            ("toolbox", AnyView(ToolboxHubView(store: archiveStore, localize: localize)))
        ]

        for (slug, pageView) in pages {
            let cgImage = try XCTUnwrap(
                renderInteractiveViewCGImage(
                    ZStack {
                        JadeWallpaper()
                        pageView.padding(10)
                    }
                    .environment(\.jadeAccentMaterial, .imperialEmerald),
                    size: CGSize(width: 1220, height: 820),
                    scale: 1
                ),
                "Failed to render production \(slug) view"
            )
            XCTAssertEqual(cgImage.width, 1220)
            XCTAssertEqual(cgImage.height, 820)

            if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
                let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(cgImage, to: dirURL.appendingPathComponent("prod-hub-\(slug).png"))
            }
        }
    }

    // MARK: - Settings design system catalog

    func testSettingsDesignSystemNavigatesAndRendersCompleteCatalog() async throws {
        var renderedKeys = Set<String>()
        let window = makeHostWindow(
            content: DesignSystemSettingsPage(text: { key in
                renderedKeys.insert(key)
                return key.components(separatedBy: ".").last?.capitalized ?? key
            })
            .transaction {
                $0.animation = nil
                $0.disablesAnimations = true
            },
            size: NSSize(width: 620, height: 490)
        )
        defer { window.orderOut(nil) }
        let host = try XCTUnwrap(window.contentView)

        func sectionButton(_ name: String) throws -> AnyObject {
            try XCTUnwrap(elements(in: host).first { element in
                element.accessibilityRole?() == .button
                    && element.accessibilityIdentifier?() == "designSystem.section.\(name)"
            }, "Missing Jade section button: \(name)")
        }
        func selectSection(_ name: String) async throws {
            let segment = try sectionButton(name)
            renderedKeys.removeAll()
            XCTAssertEqual(segment.accessibilityPerformPress?(), true)
            try await Task.sleep(for: .milliseconds(40))
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(try sectionButton(name).isAccessibilitySelected?(), true)
        }

        // Visit every viewport so SwiftUI instantiates the actual lazy cells and requests
        // their display text. This works in unhosted XCTest without desktop AX permission.
        func assertRendered(_ expected: Set<String>) async throws {
            let scroller = try XCTUnwrap(
                sequence(first: [host], next: { views in
                    let children = views.flatMap(\.subviews)
                    return children.isEmpty ? nil : children
                }).joined().compactMap { $0 as? NSScrollView }.first
            )
            let document = try XCTUnwrap(scroller.documentView)
            let viewport = scroller.contentView.bounds.height
            XCTAssertGreaterThan(viewport, 0)
            var offset: CGFloat = 0
            while !expected.isSubset(of: renderedKeys) {
                let end = max(0, document.frame.height - viewport)
                scroller.contentView.scroll(to: NSPoint(x: 0, y: min(offset, end)))
                scroller.reflectScrolledClipView(scroller.contentView)
                try await Task.sleep(for: .milliseconds(20))
                host.layoutSubtreeIfNeeded()
                if offset >= document.frame.height - viewport { break }
                offset += max(1, viewport * 0.75)
            }
            XCTAssertEqual(expected.subtracting(renderedKeys).sorted(), [])
        }

        let fieldKinds = ["search", "text", "multiline", "switch", "checkbox", "dropdown", "segments",
                          "filter", "slider", "color", "toolbarSearch", "tag", "count", "status", "keycap", "detail"]
        XCTAssertEqual(try sectionButton("fields").isAccessibilitySelected?(), true)
        // The component library is inside the first settings segment. Drive its buttons
        // through the same AX entry points as the other design-system pages.
        let categories: [(String, [String])] = [
            ("hints", ["hint.tooltip", "hint.format", "hint.validation", "hint.help"]),
            ("feedback", ["feedback.receipt", "feedback.undo", "feedback.banner", "feedback.task",
                          "feedback.error", "feedback.empty", "feedback.permission"]),
            ("overlays", ["overlay.menu", "overlay.popover", "overlay.preview", "overlay.edit",
                          "overlay.confirm", "overlay.alert", "overlay.system"])
        ]
        for (category, items) in categories {
            let control = try XCTUnwrap(elements(in: host).first {
                $0.accessibilityIdentifier?() == "gallery.library.category." + category
            })
            renderedKeys.removeAll()
            XCTAssertEqual(control.accessibilityPerformPress?(), true)
            try await Task.sleep(for: .milliseconds(50))
            host.layoutSubtreeIfNeeded()
            try await assertRendered(Set(items.map { "gallery.present." + $0 }))
        }
        let preview = try XCTUnwrap(elements(in: host).first {
            $0.accessibilityIdentifier?() == "gallery.library.formPreview"
        })
        XCTAssertEqual(preview.accessibilityPerformPress?(), true)
        try await Task.sleep(for: .milliseconds(50))
        host.layoutSubtreeIfNeeded()
        try await assertRendered(Set(fieldKinds.map { "designSystem.field.\($0)" }))

        try await selectSection("tokens")
        let tokenGroups = ["colors", "jadePalette", "type", "jadeType", "spacing", "radii", "layout", "motion", "surfaces"]
        try await assertRendered(Set(tokenGroups.map { "design.tokens.\($0)" }))

        try await selectSection("materials")
        let opticalProperties = ["crown", "body", "deepEdge", "caustic", "rimLight", "castShadow", "foreground", "luster", "isLight"]
        try await assertRendered(Set(
            JadeMaterial.allCases.map { "jade.material.\($0.rawValue)" }
            + opticalProperties.map { "designSystem.optics.\($0)" }
        ))

        try await selectSection("icons")
        try await assertRendered(Set(
            JadeIconName.allCases.map { "designSystem.icon.\($0.rawValue)" }
            + DesignSystemBrandAsset.allCases.map { "designSystem.brand.\($0.rawValue)" }
            + ["file", "archive", "check", "seal"].map { "designSystem.badge.\($0)" }
        ))
    }

    func testRefactoredDesignSystemViewsRenderCleanlyWithLocalizedCopy() throws {
        let stringsURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("WeavePivot/Resources/Localizable.xcstrings")
        var zhTable: [String: String] = [:]
        if let data = try? Data(contentsOf: stringsURL),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let entries = root["strings"] as? [String: [String: Any]] {
            for (key, entry) in entries {
                if let locs = entry["localizations"] as? [String: Any],
                   let zhLoc = locs["zh-Hans"] as? [String: Any],
                   let unit = zhLoc["stringUnit"] as? [String: Any],
                   let value = unit["value"] as? String {
                    zhTable[key] = value
                }
            }
        }
        let zh: (String) -> String = { key in
            zhTable[key] ?? key.components(separatedBy: ".").last?.capitalized ?? key
        }
        let specimens: [(slug: String, width: CGFloat, height: CGFloat, view: AnyView)] = [
            ("ds-foundation", 940, 1280, AnyView(
                ZStack {
                    JadeWallpaper()
                    GalleryFoundationView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-foundation-table", 520, 260, AnyView(
                ZStack {
                    JadeWallpaper()
                    GallerySpecimenCard(title: zh("gallery.base.group.table")) {
                        GalleryFoundationNavigation(group: .table, text: zh)
                    }
                    .padding(14)
                }
            )),
            ("ds-tooltip-specimen", 460, 190, AnyView(
                ZStack {
                    JadeWallpaper()
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            JadeTooltipBubble(zh("capture.action.copy"), icon: .copy, shortcut: "⌘C")
                            JadeTooltipBubble(zh("island.action.mist"), icon: .mistVeil, shortcut: "⇧⌘M")
                        }
                        JadeTooltipBubble(
                            zh("designSystem.icon.designSystem"),
                            detail: "designSystem · 规矩玉尺 · 悬停度量",
                            icon: .designSystem
                        )
                    }
                    .padding(16)
                }
            )),
            ("ds-menu-specimen", 560, 320, AnyView(
                ZStack {
                    JadeWallpaper()
                    HStack(alignment: .top, spacing: 18) {
                        let highlight1: JadeMenuHighlightModel = {
                            let m = JadeMenuHighlightModel()
                            m.highlightedID = "m.15m"
                            return m
                        }()
                        JadeMenuSurface(
                            entries: [
                                .item(zh("gallery.base.shortPause"), id: "m.15m", icon: .clock, shortcut: "⌥1") {},
                                .item(zh("gallery.base.longPause"), id: "m.1h", icon: .clock, shortcut: "⌥2") {},
                                .divider(id: "m.d1"),
                                .submenu(zh("clipboard.action.transform"), id: "m.sub", icon: .textClean, items: [
                                    .item(zh("gallery.present.plain"), icon: .text) {}
                                ])
                            ],
                            highlight: highlight1,
                            onExecute: { _ in }
                        )

                        let highlight2: JadeMenuHighlightModel = {
                            let m = JadeMenuHighlightModel()
                            m.highlightedID = "c.del"
                            return m
                        }()
                        JadeMenuSurface(
                            entries: [
                                .section("Weave.txt"),
                                .item(zh("gallery.present.plain"), id: "c.plain", icon: .text, selected: true) {},
                                .item("Markdown", id: "c.md", icon: .document) {},
                                .divider(id: "c.d1"),
                                .item(zh("clipboard.action.delete"), id: "c.del", icon: .trash, role: .destructive) {}
                            ],
                            highlight: highlight2,
                            onExecute: { _ in }
                        )
                    }
                    .padding(20)
                }
            )),
            ("ds-disclosure-specimen", 560, 290, AnyView(
                ZStack {
                    JadeWallpaper()
                    GallerySpecimenCard(title: zh("gallery.base.group.disclosure")) {
                        VStack(alignment: .leading, spacing: 12) {
                            JadeFoundationDisclosure(
                                title: zh("gallery.base.advanced"),
                                expanded: .constant(false),
                                expandedLabel: zh("gallery.base.expanded"),
                                collapsedLabel: zh("gallery.base.collapsed")
                            ) {
                                EmptyView()
                            }
                            JadeFoundationDisclosure(
                                title: zh("gallery.base.advanced"),
                                expanded: .constant(true),
                                expandedLabel: zh("gallery.base.expanded"),
                                collapsedLabel: zh("gallery.base.collapsed")
                            ) {
                                Toggle(zh("gallery.base.includeInspector"), isOn: .constant(true))
                                    .toggleStyle(.jadeCheckbox)
                            }
                        }
                    }
                    .padding(14)
                }
            )),
            ("ds-popover-alert-specimen", 780, 310, AnyView(
                ZStack {
                    JadeWallpaper()
                    HStack(alignment: .top, spacing: 18) {
                        JadePopoverSurface {
                            JadePopoverContent(title: zh("gallery.present.chooseTypes")) {
                                Toggle(zh("gallery.present.image"), isOn: .constant(true))
                                    .toggleStyle(.jadeCheckbox)
                                Toggle(zh("gallery.present.text"), isOn: .constant(false))
                                    .toggleStyle(.jadeCheckbox)
                                HStack {
                                    JadePill(zh("gallery.present.close"), height: 28) {}
                                    JadePill(zh("gallery.present.apply"), emphasis: .soft, height: 28) {}
                                }
                            }
                        }
                        JadeAlertDialog(
                            tone: .warning,
                            title: zh("gallery.present.nameExists"),
                            message: zh("gallery.present.collisionMessage"),
                            confirmTitle: zh("gallery.present.keepBoth"),
                            cancelTitle: zh("gallery.present.cancel"),
                            onCancel: {},
                            onConfirm: {}
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: JadePalette.deep.opacity(0.16), radius: 14, y: 6)
                    }
                    .padding(20)
                }
            )),
            ("ds-p1-p2-primitives-specimen", 620, 260, AnyView(
                ZStack {
                    JadeWallpaper()
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            JadeSpinner(size: 16)
                            JadeSpinner(size: 22, lineWidth: 2.3, tint: JadeMaterial.imperialEmerald.spec.body)
                            JadeSpinner(size: 22, lineWidth: 2.3, tint: JadeMaterial.amberHoney.spec.body)
                            JadeDivider(orientation: .vertical).frame(height: 24)
                            JadeLoadingPlaceholder(label: zh("gallery.present.loading"))
                                .frame(maxWidth: 250)
                        }
                        JadeDivider()
                        HStack(spacing: 10) {
                            JadeToastBubble(item: JadeToastItem(tone: .success, title: zh("gallery.present.copied")))
                            JadeToastBubble(item: JadeToastItem(tone: .warning, title: zh("gallery.present.paused")))
                            JadeToastBubble(item: JadeToastItem(tone: .error, title: zh("gallery.present.task.failed")))
                        }
                    }
                    .padding(20)
                    .jadeSurface(.card, radius: 18)
                    .padding(16)
                }
            )),
            ("ds-detail-rows-specimen", 360, 220, AnyView(
                ZStack {
                    JadeWallpaper()
                    VStack(alignment: .leading, spacing: 4) {
                        JadeSectionHeader(zh("detail.section.info"), showsRule: true)
                        JadeDetailRow(title: zh("detail.field.type"), value: zh("clipboard.filter.image"), jadeIcon: .tag)
                        JadeDetailRow(title: zh("detail.field.size"), value: "2760 × 1680 · PNG · 5.8 MB", jadeIcon: .actualSize)
                        JadeDetailRow(title: zh("detail.field.time"), value: "11 分钟前", jadeIcon: .clock)
                        JadeDetailRow(title: zh("detail.field.source"), value: "Antigravity", jadeIcon: .sourceApp, valueImage: NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil))
                    }
                    .padding(16)
                    .jadeSurface(.shell, radius: 18)
                    .padding(12)
                }
            )),
            ("ds-page-shell", 980, 900, AnyView(
                ZStack {
                    JadeWallpaper()
                    DesignSystemSettingsPage(text: zh).padding(12)
                }
            )),
            ("ds-hints", 940, 560, AnyView(
                ZStack {
                    JadeWallpaper()
                    GalleryHintsView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-feedback", 940, 1080, AnyView(
                ZStack {
                    JadeWallpaper()
                    GalleryFeedbackView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-overlays", 940, 740, AnyView(
                ZStack {
                    JadeWallpaper()
                    GalleryOverlaysView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-materials", 940, 620, AnyView(
                ZStack {
                    JadeWallpaper()
                    DesignSystemMaterialsView(text: zh).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-form-lab", 940, 780, AnyView(
                ZStack {
                    JadeWallpaper()
                    DesignSystemFieldsView(text: zh, width: 880).padding(18).jadeSurface(.shell, radius: 21).padding(12)
                }
            )),
            ("ds-confirm-sheet", 460, 290, AnyView(
                ConfirmSheet(
                    model: .init(
                        title: zh("gallery.present.confirmTitle"),
                        scopeSummary: String(format: zh("gallery.present.confirmScope"), 3),
                        externalFilesNotice: zh("component.confirm.externalSafe"),
                        confirmTitle: zh("gallery.present.clearExamples"),
                        cancelTitle: zh("gallery.present.cancel")
                    ),
                    onCancel: {},
                    onConfirm: {}
                )
            ))
        ]

        let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"]
        for item in specimens {
            let cgImage = try XCTUnwrap(
                renderInteractiveViewCGImage(
                    item.view
                        .frame(width: item.width, height: item.height, alignment: .topLeading)
                        .foregroundStyle(JadePalette.ink)
                        .environment(\.jadeAccentMaterial, .imperialEmerald)
                        .environment(\.colorScheme, .light),
                    size: CGSize(width: item.width, height: item.height),
                    scale: 1
                ),
                "Failed to render \(item.slug)"
            )
            XCTAssertEqual(cgImage.width, Int(item.width))
            XCTAssertEqual(cgImage.height, Int(item.height))
            if let outputDir, !outputDir.isEmpty {
                let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(cgImage, to: dirURL.appendingPathComponent("\(item.slug).png"))
            }
        }
    }

    func testJadeTooltipPlacementFlipsNearTopEdgeAndClampsInsideScreen() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 140, height: 32)

        // Normal middle anchor places tooltip above the anchor with 6 pt gap.
        let midAnchor = CGRect(x: 700, y: 400, width: 32, height: 32)
        let aboveOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: midAnchor,
            visibleScreenFrame: screen,
            placement: .automatic
        )
        XCTAssertEqual(aboveOrigin.y, midAnchor.maxY + 6, accuracy: 1)
        XCTAssertEqual(aboveOrigin.x, midAnchor.midX - size.width / 2, accuracy: 1)

        // Anchor near top screen edge automatically flips below the anchor.
        let topAnchor = CGRect(x: 700, y: 868, width: 32, height: 28)
        let flippedOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: topAnchor,
            visibleScreenFrame: screen,
            placement: .automatic
        )
        XCTAssertEqual(flippedOrigin.y, topAnchor.minY - 6 - size.height, accuracy: 1)

        // Left and right edge clamping stay within 8 pt screen margin.
        let leftAnchor = CGRect(x: 4, y: 400, width: 24, height: 24)
        let leftOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: leftAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(leftOrigin.x, 8, accuracy: 1)

        let rightAnchor = CGRect(x: 1412, y: 400, width: 24, height: 24)
        let rightOrigin = JadeTooltipPlacement.computeOrigin(
            tooltipSize: size,
            anchorFrame: rightAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(rightOrigin.x, screen.maxX - 8 - size.width, accuracy: 1)

        // Bubble renders cleanly in both standard and opaque fallback modes.
        let bubble = JadeTooltipBubble("置顶", detail: "玉簪定针", icon: .pin, shortcut: "⌘P").padding(16)
        let normal = ImageRenderer(content: bubble)
        normal.scale = 2
        XCTAssertNotNil(normal.cgImage)

        let fallback = ImageRenderer(content: bubble.environment(\.jadeForceOpaqueFallback, true))
        fallback.scale = 2
        XCTAssertNotNil(fallback.cgImage)

        // Compact tooltips shrink-wrap tightly to content while long details cap at 272 pt.
        let compactSize = NSHostingView(rootView: JadeTooltipBubble("复制", icon: .copy, shortcut: "⌘C")).fittingSize
        XCTAssertLessThan(compactSize.width, 150, "Compact JadeTooltipBubble should hug its content width")

        let longDetailSize = NSHostingView(
            rootView: JadeTooltipBubble(
                "设计系统",
                detail: "这是一段故意超长的悬停辅助说明文字用于验证气泡在最大宽度上限处优雅折行而不会无限制拉宽",
                icon: .designSystem
            )
        ).fittingSize
        XCTAssertLessThanOrEqual(longDetailSize.width, 274, "Detailed JadeTooltipBubble should cap at 272 pt max width")

        // Presenter dismiss is safe and idempotent when no tooltip is visible.
        let token = UUID()
        JadeTooltipPresenter.shared.dismiss(token: token)
        XCTAssertFalse(JadeTooltipPresenter.shared.isVisible)
    }

    func testJadeMenuPlacementNavigationAndSurfaceRendering() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let menuSize = CGSize(width: 200, height: 140)

        // Dropdown opens below anchor when space permits.
        let midAnchor = CGRect(x: 300, y: 500, width: 120, height: 34)
        let belowOrigin = JadeMenuPlacement.computeDropdownOrigin(
            menuSize: menuSize,
            anchorFrame: midAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(belowOrigin.x, midAnchor.minX, accuracy: 1)
        XCTAssertEqual(belowOrigin.y, midAnchor.minY - 6 - menuSize.height, accuracy: 1)

        // Dropdown near screen bottom flips cleanly above the anchor.
        let bottomAnchor = CGRect(x: 300, y: 40, width: 120, height: 34)
        let flippedOrigin = JadeMenuPlacement.computeDropdownOrigin(
            menuSize: menuSize,
            anchorFrame: bottomAnchor,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(flippedOrigin.y, bottomAnchor.maxY + 6, accuracy: 1)

        // Context menu flips left and above when cursor is near bottom-right corner.
        let cornerCursor = CGPoint(x: 1410, y: 50)
        let contextOrigin = JadeMenuPlacement.computeContextOrigin(
            menuSize: menuSize,
            cursorPoint: cornerCursor,
            visibleScreenFrame: screen
        )
        XCTAssertLessThanOrEqual(contextOrigin.x + menuSize.width, screen.maxX - 8)
        XCTAssertGreaterThanOrEqual(contextOrigin.y, cornerCursor.y)

        // Submenu flips left when parent menu is close to right screen edge.
        let rightParent = CGRect(x: 1230, y: 400, width: 200, height: 140)
        let subOrigin = JadeMenuPlacement.computeSubmenuOrigin(
            submenuSize: CGSize(width: 180, height: 90),
            parentMenuFrame: rightParent,
            rowTopOffsetFromMenuTop: 32,
            visibleScreenFrame: screen
        )
        XCTAssertLessThan(subOrigin.x, rightParent.minX)

        // Keyboard focus navigation skips sections, dividers, and disabled items.
        let entries: [JadeMenuEntry] = [
            .section("Header", id: "s"),
            .item("One", id: "a", icon: .copy) {},
            .divider(id: "d"),
            .item("Disabled", id: "off", enabled: false) {},
            .item("Two", id: "b", icon: .trash, role: .destructive) {}
        ]
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: nil, step: 1), "a")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "a", step: 1), "b")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "b", step: 1), "a")
        XCTAssertEqual(JadeMenuPlacement.nextFocusableID(in: entries, current: "a", step: -1), "b")

        // JadeMenuSurface renders cleanly in standard and opaque fallback modes.
        let highlight = JadeMenuHighlightModel()
        highlight.highlightedID = "a"
        let surface = JadeMenuSurface(entries: entries, highlight: highlight, onExecute: { _ in }).padding(16)
        let normal = ImageRenderer(content: surface)
        normal.scale = 2
        XCTAssertNotNil(normal.cgImage)

        let fallback = ImageRenderer(content: surface.environment(\.jadeForceOpaqueFallback, true))
        fallback.scale = 2
        XCTAssertNotNil(fallback.cgImage)

        // Dismiss is safe and idempotent when no menu is presented.
        JadeMenuPresenter.shared.dismiss()
        XCTAssertFalse(JadeMenuPresenter.shared.isVisible)
    }

    func testJadePopoverAlertSpinnerSkeletonAndToastPrimitives() throws {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let popSize = CGSize(width: 260, height: 180)

        // Bottom-anchored popover flips above when anchor is near bottom edge.
        let lowAnchor = CGRect(x: 500, y: 40, width: 100, height: 32)
        let flippedUp = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: lowAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .bottom
        )
        XCTAssertEqual(flippedUp.y, lowAnchor.maxY + 7, accuracy: 1)

        // Top-anchored popover flips below when anchor is near top edge.
        let highAnchor = CGRect(x: 500, y: 850, width: 100, height: 32)
        let flippedDown = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: highAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .top
        )
        XCTAssertEqual(flippedDown.y, highAnchor.minY - 7 - popSize.height, accuracy: 1)

        // Leading-anchored popover near left edge flips to trailing side and clamps inside margin.
        let leftAnchor = CGRect(x: 20, y: 400, width: 40, height: 32)
        let flippedRight = JadePopoverPlacement.computeOrigin(
            popoverSize: popSize,
            anchorFrame: leftAnchor,
            visibleScreenFrame: screen,
            preferredEdge: .leading
        )
        XCTAssertGreaterThanOrEqual(flippedRight.x, leftAnchor.maxX)

        // Toast placement centers horizontally near bottom of host window and clamps inside screen.
        let hostFrame = CGRect(x: 200, y: 120, width: 1000, height: 680)
        let toastSize = CGSize(width: 180, height: 36)
        let toastOrigin = JadeToastPlacement.computeOrigin(
            toastSize: toastSize,
            hostFrame: hostFrame,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(toastOrigin.x, hostFrame.midX - toastSize.width / 2, accuracy: 1)
        XCTAssertEqual(toastOrigin.y, hostFrame.minY + JadeToastPlacement.defaultBottomInset, accuracy: 1)

        // Render all P0/P1/P2 primitives in both standard and opaque fallback modes.
        let primitives = VStack(spacing: 12) {
            JadePopoverSurface {
                Text("Popover").padding(12)
            }
            JadeAlertDialog(
                tone: .warning,
                title: "Conflict",
                message: "A sample with this name already exists.",
                confirmTitle: "Keep Both",
                cancelTitle: "Cancel",
                onCancel: {},
                onConfirm: {}
            )
            HStack(spacing: 8) {
                JadeSpinner(size: 18)
                JadeDivider(orientation: .vertical).frame(height: 18)
                JadeSkeleton(width: 120, height: 12)
                JadeToastBubble(item: JadeToastItem(tone: .success, title: "Copied"))
            }
        }
        .padding(16)

        for fallback in [false, true] {
            let cgImage = renderInteractiveViewCGImage(
                primitives
                    .environment(\.jadeForceOpaqueFallback, fallback)
                    .environment(\.colorScheme, .light),
                size: CGSize(width: 520, height: 420),
                scale: 2
            )
            XCTAssertNotNil(cgImage, "Failed to render P0-P2 primitives (fallback=\(fallback))")
        }

        JadePopoverPresenter.shared.dismiss()
        XCTAssertFalse(JadePopoverPresenter.shared.isVisible)
        JadeToastPresenter.shared.dismiss()
        XCTAssertFalse(JadeToastPresenter.shared.isVisible)
    }

    func testJadeCalloutShapeGeometryDirectionalPlacementAndVisualProofs() throws {
        // 1. JadeCalloutShape exact geometry, 4-edge symmetry, inset(by:) parallelism, and tiny-rect safety.
        let rect = CGRect(x: 0, y: 0, width: 240, height: 140)
        for edge in JadeCalloutArrowEdge.allCases {
            for offset in [nil as CGFloat?, 12.0, 70.0, 228.0] {
                let shape = JadeCalloutShape(metrics: .popover, arrow: JadeCalloutArrow(edge: edge, offset: offset))
                let outerPath = shape.path(in: rect)
                let outerBounds = outerPath.boundingRect
                XCTAssertFalse(outerPath.isEmpty, "Path should not be empty for edge=\(edge) offset=\(String(describing: offset))")
                XCTAssertEqual(outerBounds.minX, rect.minX, accuracy: 0.2, "edge=\(edge)")
                XCTAssertEqual(outerBounds.minY, rect.minY, accuracy: 0.2, "edge=\(edge)")
                XCTAssertEqual(outerBounds.maxX, rect.maxX, accuracy: 0.2, "edge=\(edge)")
                XCTAssertEqual(outerBounds.maxY, rect.maxY, accuracy: 0.2, "edge=\(edge)")

                // Verify inset(by: 0.5) stays strictly nested inside outer bounds on all 4 sides.
                let insetBounds = shape.inset(by: 0.5).path(in: rect).boundingRect
                XCTAssertGreaterThanOrEqual(insetBounds.minX, rect.minX + 0.45, "edge=\(edge)")
                XCTAssertGreaterThanOrEqual(insetBounds.minY, rect.minY + 0.45, "edge=\(edge)")
                XCTAssertLessThanOrEqual(insetBounds.maxX, rect.maxX - 0.45, "edge=\(edge)")
                XCTAssertLessThanOrEqual(insetBounds.maxY, rect.maxY - 0.45, "edge=\(edge)")
            }
        }

        // Verify beak protrusion point is inside and corner cutout outside for top-beak centered shape.
        let topShape = JadeCalloutShape(metrics: .popover, arrow: JadeCalloutArrow(edge: .top))
        let topPath = topShape.path(in: rect)
        XCTAssertTrue(topPath.contains(CGPoint(x: rect.midX, y: 2.0)), "Center of top beak should be inside path")
        XCTAssertFalse(topPath.contains(CGPoint(x: 4.0, y: 2.0)), "Area beside top beak should be outside path")
        XCTAssertTrue(topPath.contains(CGPoint(x: rect.midX, y: rect.midY)), "Body center should be inside path")

        // Tiny / narrow surfaces gracefully scale beak without NaN or overflowing rect.
        for tiny in [CGSize(width: 44, height: 28), CGSize(width: 28, height: 24), CGSize(width: 16, height: 16)] {
            let tinyRect = CGRect(origin: .zero, size: tiny)
            for edge in JadeCalloutArrowEdge.allCases {
                let p = JadeCalloutShape(metrics: .tooltip(hasDetail: false), arrow: JadeCalloutArrow(edge: edge)).path(in: tinyRect)
                let b = p.boundingRect
                XCTAssertFalse(b.minX.isNaN || b.minY.isNaN || b.width.isNaN || b.height.isNaN)
                XCTAssertGreaterThanOrEqual(b.minX, -0.2)
                XCTAssertGreaterThanOrEqual(b.minY, -0.2)
                XCTAssertLessThanOrEqual(b.maxX, tiny.width + 0.2)
                XCTAssertLessThanOrEqual(b.maxY, tiny.height + 0.2)
            }
        }

        // 2. JadePopoverPlacement.resolve directional beak, edge flip, and screen-edge beak tracking.
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let popBody = CGSize(width: 240, height: 150)
        let midAnchor = CGRect(x: 660, y: 520, width: 120, height: 35)
        let belowPop = JadePopoverPlacement.resolve(bodySize: popBody, anchorFrame: midAnchor, visibleScreenFrame: screen, preferredEdge: .bottom)
        XCTAssertEqual(belowPop.arrow.edge, .top)
        XCTAssertEqual(belowPop.totalSize.height, popBody.height + JadeCalloutMetrics.popover.arrowHeight, accuracy: 0.1)
        XCTAssertEqual(belowPop.origin.y + belowPop.totalSize.height, midAnchor.minY - JadeCalloutMetrics.popover.tipGap, accuracy: 1.0)
        XCTAssertEqual(belowPop.arrow.offset ?? -1, belowPop.totalSize.width / 2, accuracy: 1.0)

        let lowAnchor = CGRect(x: 660, y: 40, width: 120, height: 35)
        let flippedUpPop = JadePopoverPlacement.resolve(bodySize: popBody, anchorFrame: lowAnchor, visibleScreenFrame: screen, preferredEdge: .bottom)
        XCTAssertEqual(flippedUpPop.arrow.edge, .bottom)
        XCTAssertEqual(flippedUpPop.origin.y, lowAnchor.maxY + JadeCalloutMetrics.popover.tipGap, accuracy: 1.0)

        // Right-edge clamping slides the beak right toward `anchor.midX`.
        let rightEdgeAnchor = CGRect(x: 1360, y: 520, width: 60, height: 35)
        let clampedRightPop = JadePopoverPlacement.resolve(bodySize: popBody, anchorFrame: rightEdgeAnchor, visibleScreenFrame: screen, preferredEdge: .bottom)
        XCTAssertEqual(clampedRightPop.arrow.edge, .top)
        XCTAssertLessThanOrEqual(clampedRightPop.origin.x + clampedRightPop.totalSize.width, screen.maxX - JadePopoverPlacement.defaultScreenMargin + 0.5)
        XCTAssertGreaterThan(clampedRightPop.arrow.offset ?? 0, clampedRightPop.totalSize.width / 2 + 40)

        // Trailing popover near top screen edge converts AppKit Y-up to SwiftUI Y-down offset accurately.
        let highSideAnchor = CGRect(x: 200, y: 830, width: 40, height: 32)
        let trailingPop = JadePopoverPlacement.resolve(bodySize: popBody, anchorFrame: highSideAnchor, visibleScreenFrame: screen, preferredEdge: .trailing)
        XCTAssertEqual(trailingPop.arrow.edge, .leading)
        XCTAssertLessThan(trailingPop.arrow.offset ?? 999, trailingPop.totalSize.height / 2, "High anchor should move side beak toward SwiftUI top")

        // 3. JadeTooltipPlacement.resolve directional beak and clamping.
        let tipBody = CGSize(width: 140, height: 30)
        let aboveTip = JadeTooltipPlacement.resolve(bodySize: tipBody, anchorFrame: midAnchor, visibleScreenFrame: screen, placement: .automatic)
        XCTAssertEqual(aboveTip.arrow.edge, .bottom)
        XCTAssertEqual(aboveTip.origin.y, midAnchor.maxY + JadeCalloutMetrics.tooltip(hasDetail: false).tipGap, accuracy: 1.0)

        let topAnchor = CGRect(x: 700, y: 868, width: 32, height: 28)
        let belowTip = JadeTooltipPlacement.resolve(bodySize: tipBody, anchorFrame: topAnchor, visibleScreenFrame: screen, placement: .automatic)
        XCTAssertEqual(belowTip.arrow.edge, .top)
        XCTAssertEqual(belowTip.origin.y + belowTip.totalSize.height, topAnchor.minY - JadeCalloutMetrics.tooltip(hasDetail: false).tipGap, accuracy: 1.0)

        let farLeftAnchor = CGRect(x: 10, y: 400, width: 28, height: 28)
        let clampedLeftTip = JadeTooltipPlacement.resolve(bodySize: tipBody, anchorFrame: farLeftAnchor, visibleScreenFrame: screen, placement: .automatic)
        XCTAssertEqual(clampedLeftTip.origin.x, 8, accuracy: 1.0)
        XCTAssertEqual(clampedLeftTip.arrow.offset ?? -1, farLeftAnchor.midX - clampedLeftTip.origin.x, accuracy: 1.0)

        // Above-menu-bar / statusBar host (e.g., Weave Island top bar) extends top bound to full screen maxY
        // so tooltips stay `tipGap` below the icon instead of being clamped down below `visibleFrame.maxY - 8`.
        let fullScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visibleWithNotch = CGRect(x: 0, y: 81, width: 1512, height: 868) // maxY = 949
        let islandIconAnchor = CGRect(x: 560, y: 956, width: 28, height: 20)
        let regularBounds = JadeCalloutScreenBounds.boundingFrame(
            visibleFrame: visibleWithNotch,
            fullScreenFrame: fullScreen,
            hostLevelRawValue: NSWindow.Level.normal.rawValue,
            anchorRect: CGRect(x: 560, y: 880, width: 32, height: 32)
        )
        XCTAssertEqual(regularBounds.maxY, visibleWithNotch.maxY, accuracy: 0.1)

        let islandBounds = JadeCalloutScreenBounds.boundingFrame(
            visibleFrame: visibleWithNotch,
            fullScreenFrame: fullScreen,
            hostLevelRawValue: NSWindow.Level.statusBar.rawValue,
            anchorRect: islandIconAnchor
        )
        XCTAssertEqual(islandBounds.maxY, fullScreen.maxY, accuracy: 0.1)
        XCTAssertEqual(islandBounds.minY, visibleWithNotch.minY, accuracy: 0.1)

        let islandTip = JadeTooltipPlacement.resolve(
            bodySize: CGSize(width: 82, height: 28),
            anchorFrame: islandIconAnchor,
            visibleScreenFrame: islandBounds,
            placement: .automatic
        )
        XCTAssertEqual(islandTip.arrow.edge, .top)
        let expectedApexY = islandIconAnchor.minY - JadeCalloutMetrics.tooltip(hasDetail: false).tipGap
        XCTAssertEqual(
            islandTip.origin.y + islandTip.totalSize.height,
            expectedApexY,
            accuracy: 1.0,
            "Island tooltip beak apex must sit directly below the notch-bar icon, not pushed below visibleFrame.maxY"
        )

        // Real NSHostingView + NSPanel regression: `sizingOptions = [.intrinsicContentSize]` prevents
        // 0-width wrapped `.minSize` probes from inflating panel height and adding phantom anchor gaps.
        _ = NSApplication.shared
        let liveHosting = NSHostingView(
            rootView: JadeTooltipBubble("雾隐遮罩", icon: .mistVeil, arrow: JadeCalloutArrow(edge: .top))
                .padding(16)
        )
        liveHosting.sizingOptions = [.intrinsicContentSize]
        let expectedPaddedSize = liveHosting.fittingSize
        let probePanel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        probePanel.isReleasedWhenClosed = false
        defer { probePanel.orderOut(nil) }
        probePanel.minSize = .zero
        let targetPanelFrame = CGRect(x: 420, y: 420, width: expectedPaddedSize.width, height: expectedPaddedSize.height)
        liveHosting.frame = CGRect(origin: .zero, size: expectedPaddedSize)
        probePanel.setFrame(targetPanelFrame, display: false)
        probePanel.contentView = liveHosting
        probePanel.setFrame(targetPanelFrame, display: true)
        XCTAssertEqual(probePanel.frame.height, expectedPaddedSize.height, accuracy: 0.5)
        XCTAssertEqual(probePanel.frame.width, expectedPaddedSize.width, accuracy: 0.5)
        XCTAssertEqual(probePanel.minSize.height, 0, accuracy: 0.5)

        // 4. JadeMenuPlacement.resolveDropdown, resolveContext, resolveSubmenu, and bodyFrame stripping.
        let menuBody = CGSize(width: 210, height: 140)
        let dropLayout = JadeMenuPlacement.resolveDropdown(bodySize: menuBody, anchorFrame: midAnchor, visibleScreenFrame: screen)
        XCTAssertEqual(dropLayout.arrow.edge, .top)
        XCTAssertEqual(dropLayout.arrow.offset ?? -1, dropLayout.totalSize.width / 2, accuracy: 1.0)

        let dropFlipped = JadeMenuPlacement.resolveDropdown(bodySize: menuBody, anchorFrame: lowAnchor, visibleScreenFrame: screen)
        XCTAssertEqual(dropFlipped.arrow.edge, .bottom)

        let centerCursor = CGPoint(x: 720, y: 500)
        let ctxBelow = JadeMenuPlacement.resolveContext(bodySize: menuBody, cursorPoint: centerCursor, visibleScreenFrame: screen)
        XCTAssertEqual(ctxBelow.arrow.edge, .top)
        XCTAssertEqual(ctxBelow.origin.y + ctxBelow.totalSize.height, centerCursor.y - JadeCalloutMetrics.contextMenuTipGap, accuracy: 1.0)
        XCTAssertEqual(ctxBelow.arrow.offset ?? -1, ctxBelow.totalSize.width / 2, accuracy: 1.0)

        let bottomRightCursor = CGPoint(x: 1412, y: 48)
        let ctxFlipped = JadeMenuPlacement.resolveContext(bodySize: menuBody, cursorPoint: bottomRightCursor, visibleScreenFrame: screen)
        XCTAssertEqual(ctxFlipped.arrow.edge, .bottom)
        XCTAssertGreaterThan(ctxFlipped.arrow.offset ?? 0, ctxFlipped.totalSize.width * 0.75)

        let parentCalloutRect = CGRect(origin: ctxBelow.origin, size: ctxBelow.totalSize)
        let parentBodyRect = JadeMenuPlacement.bodyFrame(fromCalloutFrame: parentCalloutRect, arrow: ctxBelow.arrow)
        XCTAssertEqual(parentBodyRect.height, menuBody.height, accuracy: 0.1)
        XCTAssertEqual(parentBodyRect.maxY, parentCalloutRect.maxY - JadeCalloutMetrics.menu.arrowHeight, accuracy: 0.1)

        let subRight = JadeMenuPlacement.resolveSubmenu(
            bodySize: CGSize(width: 180, height: 96),
            parentBodyFrame: parentBodyRect,
            rowTopOffsetFromBodyTop: 37,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(subRight.arrow.edge, .leading)
        XCTAssertGreaterThanOrEqual(subRight.origin.x, parentBodyRect.maxX)

        let rightEdgeParent = CGRect(x: 1220, y: 420, width: 200, height: 140)
        let subLeft = JadeMenuPlacement.resolveSubmenu(
            bodySize: CGSize(width: 180, height: 96),
            parentBodyFrame: rightEdgeParent,
            rowTopOffsetFromBodyTop: 37,
            visibleScreenFrame: screen
        )
        XCTAssertEqual(subLeft.arrow.edge, .trailing)
        XCTAssertLessThan(subLeft.origin.x + subLeft.totalSize.width, rightEdgeParent.minX)

        // 5. Render full Light / Dark / Opaque proof sheets & @4x beak close-up.
        let proofDir = ProcessInfo.processInfo.environment["CALLOUT_PROOF_DIR"]
        let demoEntries: [JadeMenuEntry] = [
            .item("复制", id: "copy", icon: .copy, shortcut: "⌘C") {},
            .item("置顶到织台", id: "pin", icon: .pin, selected: true) {},
            .submenu("交付织流", id: "flow", icon: .flow, items: [
                .item("图压归档", id: "f1", icon: .compressImage) {}
            ]),
            .divider(id: "div1"),
            .item("移除引用", id: "del", icon: .trash, role: .destructive) {}
        ]
        let demoSubEntries: [JadeMenuEntry] = [
            .item("图压归档", id: "s1", icon: .compressImage) {},
            .item("去隐私直出", id: "s2", icon: .exifScrub) {},
            .item("青玉贴屏", id: "s3", icon: .pinOnScreen) {}
        ]
        let hl1 = JadeMenuHighlightModel()
        hl1.highlightedID = "copy"
        let hl2 = JadeMenuHighlightModel()
        hl2.highlightedID = "s1"

        func proofBoard(scheme: ColorScheme, opaque: Bool) -> some View {
            ZStack {
                JadeWallpaper()
                VStack(alignment: .leading, spacing: 22) {
                    JadeSectionHeader("青玉浮层尖角体系 · Popover / Dropdown / Tooltip / Context Menu", showsRule: true)

                    // Row 1: Dropdown trigger + popover matching reference screenshot
                    HStack(alignment: .top, spacing: 28) {
                        VStack(spacing: 3) {
                            HStack(spacing: 12) {
                                Text("字体设置")
                                    .font(JadeTypography.label)
                                    .foregroundStyle(JadePalette.ink)
                                HStack(spacing: 6) {
                                    Text("系统默认 (PingFang SC)")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(JadePalette.ink)
                                    Spacer(minLength: 4)
                                    JadeIcon(name: .chevronDown, size: 14, style: .engraved, monochromeColor: JadePalette.muted)
                                }
                                .padding(.horizontal, 12)
                                .frame(width: 220, height: 35)
                                .background {
                                    JadeStoneSurface(shape: RoundedRectangle(cornerRadius: 17.5, style: .continuous), material: .muttonFatWhite, elevation: 0.72)
                                }
                            }
                            JadePopoverSurface(arrow: JadeCalloutArrow(edge: .top)) {
                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(["系统默认 (PingFang SC)", "Songti SC", "Heiti SC"], id: \.self) { opt in
                                        let sel = opt == "系统默认 (PingFang SC)"
                                        let fg = JadeMaterial.imperialEmerald.resolvedSoftSelectionSpec(for: scheme).foreground
                                        HStack(spacing: 8) {
                                            JadeIcon(name: .check, size: 14, style: .engraved, monochromeColor: fg)
                                                .opacity(sel ? 1 : 0)
                                                .frame(width: 16)
                                            Text(opt)
                                                .font(.system(size: 14, weight: sel ? .semibold : .regular))
                                                .foregroundStyle(sel ? fg : JadePalette.ink)
                                            Spacer(minLength: 8)
                                        }
                                        .padding(.horizontal, 8)
                                        .frame(height: 32)
                                        .background {
                                            if sel { JadeSelectionLozenge(radius: 9) }
                                        }
                                    }
                                }
                                .padding(6)
                                .frame(width: 244)
                            }
                            .offset(x: 34)
                        }

                        // Right-click context menu + side-beak submenu
                        HStack(alignment: .top, spacing: 6) {
                            JadeMenuSurface(
                                entries: demoEntries,
                                highlight: hl1,
                                arrow: JadeCalloutArrow(edge: .top),
                                onExecute: { _ in }
                            )
                            JadeMenuSurface(
                                entries: demoSubEntries,
                                highlight: hl2,
                                arrow: JadeCalloutArrow(edge: .leading, offset: 22),
                                onExecute: { _ in }
                            )
                            .padding(.top, 70)
                        }
                    }

                    // Row 2: Tooltips (bottom / top / detailed / clamped) + flipped bottom popover + side popovers
                    HStack(alignment: .center, spacing: 20) {
                        JadeTooltipBubble("复制", icon: .copy, shortcut: "⌘C", arrow: JadeCalloutArrow(edge: .bottom))
                        JadeTooltipBubble("雾隐护盾", icon: .mistVeil, shortcut: "⇧⌘M", arrow: JadeCalloutArrow(edge: .top))
                        JadeTooltipBubble(
                            "青玉贴屏",
                            detail: "悬浮置顶并支持滚轮缩放与双击穿透",
                            icon: .pinOnScreen,
                            shortcut: "⌥P",
                            arrow: JadeCalloutArrow(edge: .bottom, offset: 42)
                        )
                        JadePopoverSurface(arrow: JadeCalloutArrow(edge: .bottom, offset: 148)) {
                            Text("底部翻转 + 右偏尖角")
                                .font(JadeTypography.controlCompact)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                        }
                        JadePopoverSurface(arrow: JadeCalloutArrow(edge: .trailing)) {
                            Text("侧向尖角")
                                .font(JadeTypography.controlCompact)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                        }
                    }
                }
                .padding(26)
            }
            .frame(width: 980, height: 470)
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.jadeForceOpaqueFallback, opaque)
        }

        let variants: [(String, ColorScheme, Bool)] = [
            ("callout-light", .light, false),
            ("callout-dark", .dark, false),
            ("callout-light-opaque", .light, true)
        ]
        for (name, scheme, opaque) in variants {
            let renderer = ImageRenderer(content: proofBoard(scheme: scheme, opaque: opaque))
            renderer.scale = 2
            let cgImage = try XCTUnwrap(renderer.cgImage, "Failed to render \(name)")
            if let proofDir, !proofDir.isEmpty {
                let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(cgImage, to: dirURL.appendingPathComponent("\(name).png"))
            }
        }

        if let proofDir, !proofDir.isEmpty {
            let zoomCard = ZStack {
                Color(red: 0.90, green: 0.96, blue: 0.94)
                JadePopoverSurface(arrow: JadeCalloutArrow(edge: .top)) {
                    Text("系统默认 (PingFang SC)")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                .padding(24)
            }
            .frame(width: 280, height: 110)
            .environment(\.colorScheme, .light)
            .environment(\.jadeAccentMaterial, .imperialEmerald)

            let zoomRenderer = ImageRenderer(content: zoomCard)
            zoomRenderer.scale = 4
            if let zoomImg = zoomRenderer.cgImage {
                let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
                try savePNG(zoomImg, to: dirURL.appendingPathComponent("callout-beak-4x.png"))
            }
        }
    }

    func testFiligreeDividersAndAllSurfaceTiersRenderCleanly() throws {
        let specimen = ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader("宋式青玉纹样边框与分割线 · Filigree Surfaces & Dividers", showsRule: true)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Shell 面板").font(JadeTypography.sectionHeader)
                        JadeDivider()
                        Text("青玉盘长水平分割线").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        JadeDivider(label: "玉纹分区")
                        Text("素雅细线分割").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        JadeDivider(style: .hairline)
                        HStack(spacing: 12) {
                            Text("织台").font(JadeTypography.controlCompact)
                            JadeDivider(orientation: .vertical).frame(height: 30)
                            Text("织流").font(JadeTypography.controlCompact)
                            JadeDivider(orientation: .vertical, style: .hairline).frame(height: 22)
                            Text("剪贴板").font(JadeTypography.controlCompact)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 11)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 210, alignment: .topLeading)
                    .jadeSurface(.shell, radius: 20)

                    VStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Card 标准卡片").font(JadeTypography.sectionHeader)
                            Text("四角嵌丝折角与首尾盘长织结").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                        .jadeSurface(.card, radius: 16)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Card 选中态卡片").font(JadeTypography.sectionHeader)
                            Text("选中时青玉边饰随之提亮").font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, minHeight: 108, alignment: .topLeading)
                        .jadeSurface(.card, radius: 16, selected: true)
                    }
                    .frame(maxWidth: .infinity)
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Inset 凹面画布（大尺寸显示微纹）").font(JadeTypography.control)
                        Text("小型输入框与分段轨自动保持清爽无装饰").font(JadeTypography.caption).foregroundStyle(JadePalette.muted)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .jadeSurface(.inset, radius: 16)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("FloatingGlass 悬浮玻璃").font(JadeTypography.control)
                        Text("首尾盘长织结 + 三隅嵌丝").font(JadeTypography.caption).foregroundStyle(JadePalette.secondaryInk)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                    .jadeSurface(.floatingGlass, radius: 20)
                }
            }
            .padding(18)
        }
        .frame(width: 780, height: 420)
        .foregroundStyle(JadePalette.ink)
        .environment(\.jadeAccentMaterial, .imperialEmerald)
        .environment(\.colorScheme, .light)

        for fallback in [false, true] {
            let renderer = ImageRenderer(
                content: specimen.environment(\.jadeForceOpaqueFallback, fallback)
            )
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage, "Filigree specimen failed to render (fallback=\(fallback))")
            XCTAssertGreaterThan(image.width, 1000)
            XCTAssertGreaterThan(image.height, 600)

            if !fallback,
               let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
                let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try savePNG(image, to: dirURL.appendingPathComponent("ds-filigree-surfaces-and-dividers.png"))
            }
        }
    }

    @MainActor
    func testBoundedJadeControlsRespectMaxWidthAndActionlessBannerRenders() throws {
        var measuredDropdownWidth: CGFloat = 0
        var measuredSegmentWidth: CGFloat = 0

        let content = VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("保留天数")
                Spacer(minLength: 12)
                JadeDropdown(
                    label: "保留天数",
                    value: .constant("30 天"),
                    options: ["7 天", "30 天"],
                    maxWidth: 210
                )
                .background(GeometryReader { proxy in
                    Color.clear.onAppear { measuredDropdownWidth = proxy.size.width }
                })
            }

            HStack {
                Text("保存方式")
                Spacer(minLength: 12)
                JadeSegmentedControl(
                    titles: ["保存在本机", "仅本次会话"],
                    selection: .constant(0),
                    style: .celadon,
                    height: 30,
                    fontSize: 13,
                    maxWidth: 236
                )
                .background(GeometryReader { proxy in
                    Color.clear.onAppear { measuredSegmentWidth = proxy.size.width }
                })
            }

            JadeDivider(opacity: 0.22)
            JadeActionBanner(tone: .warning, message: "本地数据库降级为仅内存会话。")
            JadeSpinner(size: 16)
        }
        .padding(16)
        .frame(width: 800, alignment: .topLeading)
        .environment(\.jadeAccentMaterial, .imperialEmerald)
        .environment(\.colorScheme, .light)

        let window = makeHostWindow(content: content, size: NSSize(width: 800, height: 260))
        defer { window.orderOut(nil) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))

        XCTAssertGreaterThan(measuredDropdownWidth, 120)
        XCTAssertLessThanOrEqual(measuredDropdownWidth, 210.5)
        XCTAssertGreaterThan(measuredSegmentWidth, 120)
        XCTAssertLessThanOrEqual(measuredSegmentWidth, 236.5)

        let renderer = ImageRenderer(content: content)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 800)
        XCTAssertGreaterThan(image.height, 150)
    }

    /// Enforces `docs/design/JADE_UI_STANDARD.md` across all production SwiftUI views on every test run.
    func testProductionViewsComplyWithJadeUIStandard() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let scanDirs = [
            "WeavePivot/App",
            "WeavePivot/Plugins",
            "WeavePivot/WeaveKernel/StageHosts",
            "WeavePivot/WeaveMediaUI"
        ]
        let iconOnlyScanDirs = [
            "WeavePivot/DesignSystem/Components"
        ]
        let allowlist: [String: Set<String>] = [
            "JUI-09": [
                "WeavePivot/App/GalleryFoundationNavigation.swift",
                "WeavePivot/App/GalleryComponentLibrary.swift"
            ],
            "JUI-10": [
                "WeavePivot/WeaveKernel/StageHosts/WeaveWeftView.swift",
                "WeavePivot/App/GalleryFoundationNavigation.swift"
            ],
            "JUI-15": [
                "WeavePivot/App/Settings/SettingsShellView.swift"
            ]
        ]

        struct StringFrame {
            let isTriple: Bool
            let rawHashes: Int
            var interpParenDepth: Int
        }

        func lexSwift(_ source: String, blankStrings: Bool) -> String {
            let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            let chars = Array(normalized)
            let n = chars.count
            var out: [Character] = []
            out.reserveCapacity(n)
            var i = 0
            var blockDepth = 0
            var frames: [StringFrame] = []

            func matchesHashes(from start: Int, count: Int) -> Bool {
                guard start + count <= n else { return false }
                for offset in 0..<count where chars[start + offset] != "#" {
                    return false
                }
                return true
            }

            func isTripleQuote(at pos: Int) -> Bool {
                pos + 2 < n && chars[pos] == "\"" && chars[pos + 1] == "\"" && chars[pos + 2] == "\""
            }

            while i < n {
                let ch = chars[i]
                let nxt: Character? = (i + 1 < n) ? chars[i + 1] : nil

                if blockDepth > 0 {
                    if ch == "/" && nxt == "*" {
                        blockDepth += 1; out.append(" "); out.append(" "); i += 2
                    } else if ch == "*" && nxt == "/" {
                        blockDepth -= 1; out.append(" "); out.append(" "); i += 2
                    } else {
                        out.append(ch == "\n" ? "\n" : " "); i += 1
                    }
                    continue
                }

                if let top = frames.last, top.interpParenDepth == 0 {
                    let h = top.rawHashes
                    if ch == "\\" && matchesHashes(from: i + 1, count: h) {
                        let afterHashes = i + 1 + h
                        if afterHashes < n && chars[afterHashes] == "(" {
                            frames[frames.count - 1].interpParenDepth = 1
                            if blankStrings {
                                for _ in 0..<(1 + h) { out.append(" ") }
                                out.append("(")
                            } else {
                                out.append(contentsOf: chars[i...afterHashes])
                            }
                            i = afterHashes + 1
                            continue
                        }
                        if afterHashes < n {
                            let escCh = chars[afterHashes]
                            if blankStrings {
                                for _ in 0..<(1 + h) { out.append(" ") }
                                out.append(escCh == "\n" ? "\n" : " ")
                            } else {
                                out.append(contentsOf: chars[i...afterHashes])
                            }
                            i = afterHashes + 1
                            continue
                        }
                    }

                    if top.isTriple {
                        if isTripleQuote(at: i) && matchesHashes(from: i + 3, count: h) {
                            frames.removeLast()
                            out.append("\""); out.append("\""); out.append("\"")
                            for _ in 0..<h { out.append(blankStrings ? " " : "#") }
                            i += 3 + h
                            continue
                        }
                    } else {
                        if ch == "\"" && matchesHashes(from: i + 1, count: h) {
                            frames.removeLast()
                            out.append("\"")
                            for _ in 0..<h { out.append(blankStrings ? " " : "#") }
                            i += 1 + h
                            continue
                        }
                        if ch == "\n" {
                            frames.removeLast()
                            out.append("\n")
                            i += 1
                            continue
                        }
                    }

                    out.append(blankStrings ? (ch == "\n" ? "\n" : " ") : ch)
                    i += 1
                    continue
                }

                if ch == "/" && nxt == "/" {
                    while i < n && chars[i] != "\n" { out.append(" "); i += 1 }
                    continue
                }
                if ch == "/" && nxt == "*" {
                    blockDepth = 1; out.append(" "); out.append(" "); i += 2; continue
                }

                if let top = frames.last, top.interpParenDepth > 0 {
                    if ch == "(" {
                        frames[frames.count - 1].interpParenDepth += 1
                        out.append(ch); i += 1; continue
                    }
                    if ch == ")" {
                        frames[frames.count - 1].interpParenDepth -= 1
                        out.append(ch); i += 1; continue
                    }
                }

                if ch == "#" || ch == "\"" {
                    var k = 0
                    while i + k < n && chars[i + k] == "#" { k += 1 }
                    if isTripleQuote(at: i + k) {
                        frames.append(StringFrame(isTriple: true, rawHashes: k, interpParenDepth: 0))
                        for _ in 0..<k { out.append(blankStrings ? " " : "#") }
                        out.append("\""); out.append("\""); out.append("\"")
                        i += k + 3
                        continue
                    }
                    if i + k < n && chars[i + k] == "\"" {
                        frames.append(StringFrame(isTriple: false, rawHashes: k, interpParenDepth: 0))
                        for _ in 0..<k { out.append(blankStrings ? " " : "#") }
                        out.append("\"")
                        i += k + 1
                        continue
                    }
                }

                out.append(ch)
                i += 1
            }
            return String(out)
        }

        func stripComments(_ source: String) -> String {
            lexSwift(source, blankStrings: false)
        }

        func blankStringLiterals(_ code: String) -> String {
            lexSwift(code, blankStrings: true)
        }

        func extractBalancedCall(in nsText: NSString, openParenIndex: Int) -> String {
            var depth = 0
            var inStr = false
            var escaped = false
            var endIdx = min(nsText.length, openParenIndex + 600)
            for pos in openParenIndex..<nsText.length {
                let u = nsText.character(at: pos)
                if escaped { escaped = false; continue }
                if u == 92 && inStr { escaped = true; continue } // '\\'
                if u == 34 { inStr.toggle(); continue } // '"'
                if inStr { continue }
                if u == 40 { depth += 1 } // '('
                else if u == 41 { // ')'
                    depth -= 1
                    if depth == 0 { endIdx = pos + 1; break }
                }
            }
            return nsText.substring(with: NSRange(location: openParenIndex, length: endIdx - openParenIndex))
        }

        func hasTopLevelArg(_ callBody: String, named argName: String) -> Bool {
            var parenDepth = 0
            var braceDepth = 0
            var bracketDepth = 0
            var topChars: [Character] = []
            for ch in callBody {
                if ch == "(" {
                    parenDepth += 1
                    if parenDepth == 1 { continue }
                    topChars.append(" ")
                    continue
                }
                if ch == ")" {
                    parenDepth -= 1
                    if parenDepth == 0 { break }
                    topChars.append(" ")
                    continue
                }
                if ch == "{" { braceDepth += 1; topChars.append(" "); continue }
                if ch == "}" { braceDepth = max(0, braceDepth - 1); topChars.append(" "); continue }
                if ch == "[" { bracketDepth += 1; topChars.append(" "); continue }
                if ch == "]" { bracketDepth = max(0, bracketDepth - 1); topChars.append(" "); continue }
                topChars.append((parenDepth == 1 && braceDepth == 0 && bracketDepth == 0) ? ch : " ")
            }
            let topLevel = String(topChars)
            return topLevel.range(of: #"\b\#(argName)\s*:"# , options: .regularExpression) != nil
        }

        let simpleRules: [(String, NSRegularExpression)] = try [
            ("JUI-01", #"\bDivider\s*\("#),
            ("JUI-02", #"\bProgressView\s*\("#),
            ("JUI-03", #"\bDisclosureGroup\s*\("#),
            ("JUI-04", #"\b(?:Picker|Slider)\s*\("#),
            ("JUI-05", #"\.(?:alert|confirmationDialog)\s*\("#),
            ("JUI-06", #"\.help\s*\("#),
            ("JUI-09", #"\bJadeDivider\s*\([^)]*\.hairline"#),
            ("JUI-10", #"\b(?:TextField|TextEditor)\s*\("#),
            ("JUI-13", #"\.glassEffect\s*\("#)
        ].map { ($0.0, try NSRegularExpression(pattern: $0.1)) }
        let neonGreenRegex = try NSRegularExpression(pattern: #"27[Ee]684"#)

        let imageSystemRegex = try NSRegularExpression(pattern: #"\bImage\s*\(\s*systemName\s*:"#)
        let labelCallRegex = try NSRegularExpression(pattern: #"\bLabel\s*\("#)
        let weaveSystemRegex = try NSRegularExpression(pattern: #"\bWeaveIcons\.system\s*\("#)
        let weaveFeatureRegex = try NSRegularExpression(pattern: #"\bWeaveIcons\.feature\s*\("#)
        let toggleRegex = try NSRegularExpression(pattern: #"\bToggle\s*\("#)
        let rawSwitchRegex = try NSRegularExpression(pattern: #"\.toggleStyle\s*\(\s*\.switch\s*\)"#)
        let jadeToggleRegex = try NSRegularExpression(pattern: #"\.toggleStyle\s*\(\s*\.(?:jadeSwitch|jadeCheckbox)\s*\)"#)
        let shellRadiusRegex = try NSRegularExpression(pattern: #"\.jadeSurface\s*\(\s*\.shell\s*,\s*radius\s*:\s*([0-9]+(?:\.[0-9]+)?)"#)
        let settingsBoundedRegex = try NSRegularExpression(pattern: #"\b(JadeDropdown|JadeSegmentedControl)\s*\("#)
        let widthArgRegex = try NSRegularExpression(pattern: #"\b(?:fixedWidth|maxWidth)\s*:"#)
        let jui15SwitchRegex = try NSRegularExpression(pattern: #"(?:var|func)\s+\w*[Ii]con\w*(?:\([^)]*\))?\s*(?:->|:)\s*JadeIconName\s*\{([^}]+(?:\{[^}]*\}[^}]*)*)\}"#)
        let jui15CaseRegex = try NSRegularExpression(pattern: #"case\s+([^:]+):\s*(?:return\s+)?(\.[a-zA-Z0-9_]+)"#)
        let jui15TupleArrayRegex = try NSRegularExpression(pattern: #"\[[^\]]*JadeIconName[^\]]*\]\s*(?:=|\{)\s*\[([^\]]+)\]"#, options: [.dotMatchesLineSeparators])
        let jui15TupleEntryRegex = try NSRegularExpression(pattern: #"\(\s*[^,]+,\s*(\.[a-zA-Z0-9_]+)\s*,"#)
        let jui15SemanticForbidden: [(NSRegularExpression, String)] = try [
            (#"rotate90[^)\n]*\.refresh|\.refresh[^)\n]*rotate90"#, "Use dedicated .rotateClockwise instead of .refresh"),
            (#"capture\.tool\.blur[^)\n]*\.mistVeil|\.mistVeil[^)\n]*capture\.tool\.blur"#, "Use dedicated .gaussianBlur instead of .mistVeil"),
            (#"capture\.tool\.spotlight[^)\n]*\.lightbulbHint|\.lightbulbHint[^)\n]*capture\.tool\.spotlight"#, "Use dedicated .spotlight instead of .lightbulbHint"),
            (#"capture\.tool\.magnifier[^)\n]*\.search|\.search[^)\n]*capture\.tool\.magnifier"#, "Use dedicated .loupeMagnifier instead of .search"),
            (#"capture\.tool\.line[^)\n]*\.minus|\.minus[^)\n]*capture\.tool\.line"#, "Use dedicated .lineStroke instead of .minus"),
            (#"pixelRuler[^)\n]*\.crop|\.crop[^)\n]*pixelRuler"#, "Use dedicated .pixelRuler instead of .crop"),
            (#"(?:qrBarcode|qr\.decode)[^)\n]*\.grid|\.grid[^)\n]*(?:qrBarcode|qr\.decode)"#, "Use dedicated .qrCode instead of .grid"),
            (#"(?:aiCutout|cutout\.(?:run|dropHint))[^)\n]*\.(?:crop|sketchGem)|\.(?:crop|sketchGem)[^)\n]*(?:aiCutout|cutout\.(?:run|dropHint))"#, "Use dedicated .subjectCutout instead of .crop/.sketchGem"),
            (#"toolbox\.data\.minify[^)\n]*\.compressImage|\.compressImage[^)\n]*toolbox\.data\.minify"#, "Use dedicated .minifyCode instead of .compressImage")
        ].map { (try NSRegularExpression(pattern: $0.0), $0.1) }

        var filesChecked = 0
        var violations: [String] = []
        let fm = FileManager.default

        func auditJUI07(relPath: String, rawLines: [String], callText: String) {
            if allowlist["JUI-07"]?.contains(relPath) == true { return }
            let nsCall = callText as NSString
            let fullRange = NSRange(location: 0, length: nsCall.length)
            func lineNo(for offset: Int) -> Int {
                nsCall.substring(to: offset).components(separatedBy: "\n").count
            }
            func snippet(at line: Int) -> String {
                (line >= 1 && line <= rawLines.count) ? rawLines[line - 1].trimmingCharacters(in: .whitespaces) : ""
            }
            for match in imageSystemRegex.matches(in: callText, range: fullRange) {
                let ln = lineNo(for: match.range.location)
                violations.append("[JUI-07] \(relPath):\(ln) \(snippet(at: ln))")
            }
            for match in labelCallRegex.matches(in: callText, range: fullRange) {
                let body = extractBalancedCall(in: nsCall, openParenIndex: match.range.location + match.range.length - 1)
                if hasTopLevelArg(body, named: "systemImage") {
                    let ln = lineNo(for: match.range.location)
                    violations.append("[JUI-07] \(relPath):\(ln) \(snippet(at: ln))")
                }
            }
            for match in weaveSystemRegex.matches(in: callText, range: fullRange) {
                let ln = lineNo(for: match.range.location)
                violations.append("[JUI-07] \(relPath):\(ln) \(snippet(at: ln))")
            }
            for match in weaveFeatureRegex.matches(in: callText, range: fullRange) {
                let ln = lineNo(for: match.range.location)
                violations.append("[JUI-07] \(relPath):\(ln) \(snippet(at: ln))")
            }
        }

        for dir in scanDirs {
            let dirURL = repoRoot.appendingPathComponent(dir, isDirectory: true)
            guard let enumerator = fm.enumerator(at: dirURL, includingPropertiesForKeys: nil) else { continue }
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                filesChecked += 1
                let relPath = fileURL.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                let source = try String(contentsOf: fileURL, encoding: .utf8)
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                let rawLines = source.components(separatedBy: "\n")
                let strippedSource = stripComments(source)
                let codeLines = strippedSource.components(separatedBy: "\n")
                let callText = blankStringLiterals(strippedSource)
                let callLines = callText.components(separatedBy: "\n")

                auditJUI07(relPath: relPath, rawLines: rawLines, callText: callText)

                for (idx, line) in codeLines.enumerated() {
                    let callLine = idx < callLines.count ? callLines[idx] : line
                    let nsCodeLine = line as NSString
                    let codeRange = NSRange(location: 0, length: nsCodeLine.length)
                    if nsCodeLine.length > 0,
                       allowlist["JUI-12"]?.contains(relPath) != true,
                       neonGreenRegex.firstMatch(in: line, range: codeRange) != nil {
                        violations.append("[JUI-12] \(relPath):\(idx + 1) \(line.trimmingCharacters(in: .whitespaces))")
                    }

                    let nsLine = callLine as NSString
                    let fullRange = NSRange(location: 0, length: nsLine.length)
                    if nsLine.length == 0 { continue }

                    for (ruleID, regex) in simpleRules {
                        if allowlist[ruleID]?.contains(relPath) == true { continue }
                        if regex.firstMatch(in: callLine, range: fullRange) != nil {
                            let rawSnippet = idx < rawLines.count ? rawLines[idx].trimmingCharacters(in: .whitespaces) : callLine.trimmingCharacters(in: .whitespaces)
                            violations.append("[\(ruleID)] \(relPath):\(idx + 1) \(rawSnippet)")
                        }
                    }

                    if toggleRegex.firstMatch(in: callLine, range: fullRange) != nil {
                        let endIdx = min(callLines.count, idx + 16)
                        let window = callLines[idx..<endIdx].joined(separator: "\n")
                        let winRange = NSRange(location: 0, length: (window as NSString).length)
                        if rawSwitchRegex.firstMatch(in: window, range: winRange) != nil
                            || jadeToggleRegex.firstMatch(in: window, range: winRange) == nil {
                            violations.append("[JUI-08] \(relPath):\(idx + 1) Toggle missing .jadeSwitch/.jadeCheckbox")
                        }
                    }

                    if let match = shellRadiusRegex.firstMatch(in: callLine, range: fullRange),
                       let numRange = Range(match.range(at: 1), in: callLine),
                       let radius = Double(callLine[numRange]),
                       !(20.0...22.0).contains(radius) {
                        violations.append("[JUI-14] \(relPath):\(idx + 1) .shell radius \(radius) outside 20–22 pt")
                    }
                }

                if relPath.hasPrefix("WeavePivot/App/Settings/") {
                    let nsJoined = callText as NSString
                    let matches = settingsBoundedRegex.matches(
                        in: callText,
                        range: NSRange(location: 0, length: nsJoined.length)
                    )
                    for match in matches {
                        let callSlice = extractBalancedCall(in: nsJoined, openParenIndex: match.range.location + match.range.length - 1)
                        let sliceRange = NSRange(location: 0, length: (callSlice as NSString).length)
                        if widthArgRegex.firstMatch(in: callSlice, range: sliceRange) == nil {
                            let prefix = nsJoined.substring(to: match.range.location)
                            let lineNo = prefix.components(separatedBy: "\n").count
                            violations.append("[JUI-11] \(relPath):\(lineNo) unbounded JadeDropdown/JadeSegmentedControl in Settings")
                        }
                    }
                }

                if allowlist["JUI-15"]?.contains(relPath) != true {
                    let nsCall = callText as NSString
                    let fullCallRange = NSRange(location: 0, length: nsCall.length)
                    for m in jui15SwitchRegex.matches(in: callText, range: fullCallRange) {
                        let bodyRange = m.range(at: 1)
                        let body = nsCall.substring(with: bodyRange)
                        let nsBody = body as NSString
                        var seenIcons: [String: String] = [:]
                        for cm in jui15CaseRegex.matches(in: body, range: NSRange(location: 0, length: nsBody.length)) {
                            let caseLabel = nsBody.substring(with: cm.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                            let iconName = nsBody.substring(with: cm.range(at: 2))
                            if let prev = seenIcons[iconName] {
                                let absPos = bodyRange.location + cm.range.location
                                let lineNo = nsCall.substring(to: absPos).components(separatedBy: "\n").count
                                violations.append("[JUI-15] \(relPath):\(lineNo) Duplicate icon '\(iconName)' reused by '\(caseLabel)' and '\(prev)'")
                            } else {
                                seenIcons[iconName] = caseLabel
                            }
                        }
                    }
                    for m in jui15TupleArrayRegex.matches(in: callText, range: fullCallRange) {
                        let arrRange = m.range(at: 1)
                        let arrBody = nsCall.substring(with: arrRange)
                        let nsArr = arrBody as NSString
                        var seenArr: Set<String> = []
                        for tm in jui15TupleEntryRegex.matches(in: arrBody, range: NSRange(location: 0, length: nsArr.length)) {
                            let iconName = nsArr.substring(with: tm.range(at: 1))
                            if !seenArr.insert(iconName).inserted {
                                let absPos = arrRange.location + tm.range.location
                                let lineNo = nsCall.substring(to: absPos).components(separatedBy: "\n").count
                                violations.append("[JUI-15] \(relPath):\(lineNo) Duplicate toolbar icon '\(iconName)'")
                            }
                        }
                    }
                    for (idx, line) in codeLines.enumerated() {
                        let nsLine = line as NSString
                        let lineRange = NSRange(location: 0, length: nsLine.length)
                        for (pat, hint) in jui15SemanticForbidden where pat.firstMatch(in: line, range: lineRange) != nil {
                            violations.append("[JUI-15] \(relPath):\(idx + 1) \(hint)")
                        }
                    }
                }
            }
        }

        for dir in iconOnlyScanDirs {
            let dirURL = repoRoot.appendingPathComponent(dir, isDirectory: true)
            guard let enumerator = fm.enumerator(at: dirURL, includingPropertiesForKeys: nil) else { continue }
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                filesChecked += 1
                let relPath = fileURL.path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                let source = try String(contentsOf: fileURL, encoding: .utf8)
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                let rawLines = source.components(separatedBy: "\n")
                let callText = blankStringLiterals(stripComments(source))
                auditJUI07(relPath: relPath, rawLines: rawLines, callText: callText)
            }
        }

        XCTAssertGreaterThan(filesChecked, 30, "Expected to audit all production SwiftUI files")
        XCTAssertTrue(
            violations.isEmpty,
            "Jade UI Standard violations detected (\(violations.count)):\n" + violations.joined(separator: "\n")
        )
    }

    func testObsidianDarkAssetsIconsAndSurfaceSnapshotsRenderCleanly() throws {
        defer {
            JadeAppearanceRuntime.shared.sync(preferences: .defaults, systemIsDark: false)
        }

        // 1. All 4 App Icon styles render in both Light & Dark schemes (Ivory synthesizes via native CoreGraphics even in bundleless unit tests).
        XCTAssertNotNil(JadeAppIconRenderer.image(for: .ivory, isDark: false))
        XCTAssertNotNil(JadeAppIconRenderer.image(for: .ivory, isDark: true))

        // 2. Dark mode resolves pale stones (`muttonFatWhite` & `celadonJade`) into dark sculpted jade surfaces.
        let lightStone = JadeMaterial.muttonFatWhite.resolvedSpec(for: .light)
        let darkStone = JadeMaterial.muttonFatWhite.resolvedSpec(for: .dark)
        XCTAssertNotEqual(lightStone.body, darkStone.body)
        XCTAssertFalse(darkStone.isLight)
        let darkCeladon = JadeMaterial.celadonJade.resolvedSpec(for: .dark)
        XCTAssertNotEqual(JadeMaterial.celadonJade.spec.body, darkCeladon.body)
        XCTAssertFalse(darkCeladon.isLight)
        XCTAssertNotEqual(
            JadeMaterial.destructiveForeground(for: .light),
            JadeMaterial.destructiveForeground(for: .dark)
        )

        // 3. Offscreen ImageRenderer check of Jade Surface Matrix in BOTH Celadon Light & Obsidian Dark with custom personalization.
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let prefs = AppearancePreferences(
                themeMode: scheme == .dark ? .obsidianDark : .celadonLight,
                backdropStyle: scheme == .dark ? .celadonGlaze : .landscape,
                surfaceTranslucency: scheme == .dark ? .solid : .warm,
                density: scheme == .dark ? .compact : .standard,
                cornerSoftness: scheme == .dark ? .crisp : .plush,
                showsFiligree: scheme == .light,
                sidebarStyle: scheme == .dark ? .compactIcons : .expanded,
                motionRhythm: .spring,
                fontStyle: scheme == .dark ? .serif : .system,
                fontScale: scheme == .dark ? .large : .standard,
                codeFontScale: .standard
            )
            JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: scheme == .dark)
            let view = JadeComponentShowcaseView()
                .environment(\.jadeAppearance, prefs)
                .environment(\.colorScheme, scheme)
                .fontDesign(prefs.fontStyle.swiftUIDesign)
            let cgImage = try XCTUnwrap(
                renderInteractiveViewCGImage(view, size: CGSize(width: 920, height: 640), scale: 1.0),
                "Expected non-nil Jade snapshot for \(scheme)"
            )
            XCTAssertGreaterThan(cgImage.width, 800)
            XCTAssertGreaterThan(cgImage.height, 500)
        }
    }

    /// Guardrail (`JUI-15`): verifies feature-level icon mappings use 100% unique, dedicated Jade icons with zero mis-borrowing.
    func testAllFeatureIconMappingsHaveUniqueDedicatedIcons() {
        let toolboxIcons = ToolboxToolID.allCases.map(\.jadeIcon)
        XCTAssertEqual(Set(toolboxIcons).count, toolboxIcons.count, "Every Toolbox tool must have a unique dedicated JadeIconName")
        XCTAssertEqual(ToolboxToolID.aiCutout.jadeIcon, .subjectCutout)
        XCTAssertEqual(ToolboxToolID.imageStitch.jadeIcon, .imageStitch)
        XCTAssertEqual(ToolboxToolID.textRedactor.jadeIcon, .textRedact)
        XCTAssertEqual(ToolboxToolID.qrBarcode.jadeIcon, .qrCode)

        let workshopIcons = ToolboxWorkshopCategory.allCases.map(\.jadeIcon)
        XCTAssertEqual(Set(workshopIcons).count, workshopIcons.count)

        let captureToolIcons = CaptureAnnotationTool.allCases.map(\.jadeIcon)
        XCTAssertEqual(
            Set(captureToolIcons).count,
            captureToolIcons.count,
            "Every CaptureAnnotationTool must map to a unique dedicated JadeIconName"
        )
        XCTAssertEqual(CaptureAnnotationTool.line.jadeIcon, .lineStroke)
        XCTAssertEqual(CaptureAnnotationTool.blur.jadeIcon, .gaussianBlur)
        XCTAssertEqual(CaptureAnnotationTool.solidRedact.jadeIcon, .solidRedact)
        XCTAssertEqual(CaptureAnnotationTool.seamlessErase.jadeIcon, .eraser)
        XCTAssertEqual(CaptureAnnotationTool.spotlight.jadeIcon, .spotlight)
        XCTAssertEqual(CaptureAnnotationTool.magnifier.jadeIcon, .loupeMagnifier)
        XCTAssertEqual(CaptureAnnotationTool.stepCounter.jadeIcon, .stepBadge)

        let captureChromeExtras: [JadeIconName] = [
            .cursor, .rotateClockwise, .flipHorizontal, .flipVertical,
            .foldCutHorizontal, .foldCutVertical, .eyedropper, .pixelRuler,
            .scrollCapture, .galleryFrame, .subjectCutout
        ]
        let allCaptureIcons = captureToolIcons + captureChromeExtras
        XCTAssertEqual(Set(allCaptureIcons).count, allCaptureIcons.count)
    }

    func testTextTransformKindIconsResolveToUniqueValidJadeIcons() throws {
        XCTAssertEqual(TextTransformKind.allCases.count, 13)

        var resolvedIcons: [JadeIconName] = []
        for kind in TextTransformKind.allCases {
            let icon = try XCTUnwrap(
                JadeIconName(rawValue: kind.iconName),
                "TextTransformKind.\(kind.rawValue) iconName '\(kind.iconName)' is not a canonical JadeIconName"
            )
            XCTAssertTrue(
                JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry,
                "TextTransformKind.\(kind.rawValue) icon .\(icon.rawValue) has empty rest geometry"
            )
            XCTAssertTrue(
                JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry,
                "TextTransformKind.\(kind.rawValue) icon .\(icon.rawValue) has empty hover geometry"
            )
            resolvedIcons.append(icon)
        }

        XCTAssertEqual(
            Set(resolvedIcons).count,
            resolvedIcons.count,
            "All 13 TextTransformKind cases must resolve to 100% unique JadeIconName values"
        )
    }

    func testIslandShellContextMenuEntriesUseNativeSelectionAndUniqueSemanticIcons() throws {
        // 1. Verify IslandStageHost.islandShellContextMenuEntries() source contract directly
        //    (IslandStageHost.swift belongs to the app target rather than the standalone test bundle).
        let hostURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("WeavePivot/WeaveKernel/StageHosts/IslandStageHost.swift")
        let source = try String(contentsOf: hostURL, encoding: .utf8)

        let fnAnchor = try XCTUnwrap(
            source.range(of: "func islandShellContextMenuEntries() -> [JadeMenuEntry]"),
            "IslandStageHost.swift must declare func islandShellContextMenuEntries() -> [JadeMenuEntry]"
        )
        let afterAnchor = source[fnAnchor.upperBound...]
        let openBrace = try XCTUnwrap(afterAnchor.firstIndex(of: "{"))
        var depth = 0
        var closeBrace: String.Index?
        for idx in source[openBrace...].indices {
            let ch = source[idx]
            if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    closeBrace = idx
                    break
                }
            }
        }
        let bodyEnd = try XCTUnwrap(closeBrace, "Unclosed islandShellContextMenuEntries() body")
        let methodBody = String(source[openBrace...bodyEnd])

        // Must never swap leading icons to .check / .checkCircle anywhere in the menu builder.
        XCTAssertFalse(methodBody.contains("icon: .check"), "islandShellContextMenuEntries() must never use .check as a leading icon")
        XCTAssertFalse(methodBody.contains("icon: .checkCircle"), "islandShellContextMenuEntries() must never use .checkCircle as a leading icon")
        XCTAssertFalse(methodBody.contains("? .check"), "islandShellContextMenuEntries() must never conditionally swap leading icons to .check/.checkCircle")

        // Verify native selected: bindings for all 3 surface styles + mistEnabled + hideInScreenCaptureAndSharing.
        XCTAssertTrue(methodBody.contains("selected: surfaceStyle == .obsidianGlass"))
        XCTAssertTrue(methodBody.contains("selected: surfaceStyle == .pureObsidian"))
        XCTAssertTrue(methodBody.contains("selected: surfaceStyle == .celadonLustre"))
        XCTAssertTrue(methodBody.contains("selected: mistEnabled"))
        XCTAssertTrue(methodBody.contains("selected: islandPreferences.hideInScreenCaptureAndSharing"))

        // Parse every `icon: .<rawValue>` declared in islandShellContextMenuEntries() and verify canonical uniqueness.
        let iconRegex = try NSRegularExpression(pattern: #"icon:\s*\.([A-Za-z0-9_]+)"#)
        let nsBody = methodBody as NSString
        let matches = iconRegex.matches(in: methodBody, range: NSRange(location: 0, length: nsBody.length))
        XCTAssertEqual(matches.count, 6, "Expected 6 visible action entries with icons in islandShellContextMenuEntries()")

        var parsedIcons: [JadeIconName] = []
        for match in matches {
            let raw = nsBody.substring(with: match.range(at: 1))
            let icon = try XCTUnwrap(
                JadeIconName(rawValue: raw),
                "islandShellContextMenuEntries() references non-canonical JadeIconName '.\(raw)'"
            )
            XCTAssertNotEqual(icon, .check)
            XCTAssertNotEqual(icon, .checkCircle)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry)
            parsedIcons.append(icon)
        }
        XCTAssertEqual(
            Set(parsedIcons).count,
            parsedIcons.count,
            "All visible entries in islandShellContextMenuEntries() must have unique JadeIconName values"
        )

        // 2. Exercise JadeMenuEntry native isSelectedAction semantics across all 3×2×2 state combinations.
        let surfaceSpecs: [(IslandSurfaceStyle, String, JadeIconName)] = [
            (.obsidianGlass, "settings.island.surface.obsidianGlass", .overlayLayers),
            (.pureObsidian, "settings.island.surface.pureObsidian", .weaveIsland),
            (.celadonLustre, "settings.island.surface.celadonLustre", .jadeMaterial)
        ]

        for (activeStyle, _, _) in surfaceSpecs {
            for mist in [false, true] {
                for hideInCapture in [false, true] {
                    let entries: [JadeMenuEntry] = [
                        JadeMenuEntry.item("settings.island.surface.obsidianGlass", icon: .overlayLayers, selected: activeStyle == .obsidianGlass) {},
                        JadeMenuEntry.item("settings.island.surface.pureObsidian", icon: .weaveIsland, selected: activeStyle == .pureObsidian) {},
                        JadeMenuEntry.item("settings.island.surface.celadonLustre", icon: .jadeMaterial, selected: activeStyle == .celadonLustre) {},
                        JadeMenuEntry.divider(id: "island.shell.ctx.1"),
                        JadeMenuEntry.item("island.action.mist", icon: .mistVeil, selected: mist) {},
                        JadeMenuEntry.item("settings.island.hideInCapture", icon: .eyeSlash, selected: hideInCapture) {},
                        JadeMenuEntry.divider(id: "island.shell.ctx.2"),
                        JadeMenuEntry.item("settings.island.openSettings", icon: .settings) {}
                    ]

                    var actionByTitle: [String: (entry: JadeMenuEntry, icon: JadeIconName)] = [:]
                    var visibleIcons: [JadeIconName] = []
                    for entry in entries {
                        if case let .action(title, icon, _, _, _, _, _) = entry.kind {
                            let resolvedIcon = try XCTUnwrap(icon)
                            XCTAssertNotEqual(resolvedIcon, .check)
                            XCTAssertNotEqual(resolvedIcon, .checkCircle)
                            visibleIcons.append(resolvedIcon)
                            actionByTitle[title] = (entry, resolvedIcon)
                        }
                    }

                    XCTAssertEqual(visibleIcons.count, 6)
                    XCTAssertEqual(Set(visibleIcons).count, visibleIcons.count)

                    var selectedSurfaceCount = 0
                    for (style, key, expectedIcon) in surfaceSpecs {
                        let item = try XCTUnwrap(actionByTitle[key])
                        XCTAssertEqual(item.icon, expectedIcon)
                        XCTAssertEqual(item.entry.isSelectedAction, style == activeStyle)
                        if item.entry.isSelectedAction {
                            selectedSurfaceCount += 1
                        }
                    }
                    XCTAssertEqual(selectedSurfaceCount, 1, "Surface style selection must be mutually exclusive")

                    let mistItem = try XCTUnwrap(actionByTitle["island.action.mist"])
                    XCTAssertEqual(mistItem.icon, .mistVeil)
                    XCTAssertEqual(mistItem.entry.isSelectedAction, mist)

                    let hideItem = try XCTUnwrap(actionByTitle["settings.island.hideInCapture"])
                    XCTAssertEqual(hideItem.icon, .eyeSlash)
                    XCTAssertEqual(hideItem.entry.isSelectedAction, hideInCapture)

                    let settingsItem = try XCTUnwrap(actionByTitle["settings.island.openSettings"])
                    XCTAssertEqual(settingsItem.icon, .settings)
                    XCTAssertFalse(settingsItem.entry.isSelectedAction)
                }
            }
        }
    }

    func testFlowOperatorCatalogHasZeroDuplicateIconsWithinEveryCategory() throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let engine = TaskEngine()
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.flowicons.\(UUID().uuidString)"))
        let clipboardStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        let archiveStore = ArchiveConvertStore(repository: repo, taskEngine: engine)

        let clipboardPlugin = ClipboardPlugin(store: clipboardStore, liveMonitoring: false)
        let archivePlugin = ArchiveConvertPlugin(store: archiveStore)

        // Mirrors ApplicationController+PluginEcosystem.swift native coverage filtering.
        let nativeCoveredStepIDs: Set<String> = ["archive.imageConvert"]

        // 1. Validate canonical icon resolution & non-empty geometry across all three operator sources.
        for template in WorkflowStepTemplate.builtInTemplates {
            let icon = try XCTUnwrap(
                JadeIconName(rawValue: template.iconName),
                "WorkflowStepTemplate.\(template.rawValue) iconName '\(template.iconName)' is not a canonical JadeIconName"
            )
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry)
        }
        for step in archivePlugin.flowSteps + clipboardPlugin.flowSteps {
            let icon = try XCTUnwrap(
                JadeIconName(rawValue: step.iconName),
                "FlowStepDescriptor '\(step.id)' iconName '\(step.iconName)' is not a canonical JadeIconName"
            )
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 0.0).hasGeometry)
            XCTAssertTrue(JadeIconScene.forIcon(icon, progress: 1.0).hasGeometry)
        }

        // 2. Verify zero duplicate iconNames within each standalone source.
        let builtInIcons = WorkflowStepTemplate.builtInTemplates.map(\.iconName)
        XCTAssertEqual(Set(builtInIcons).count, builtInIcons.count, "WorkflowStepTemplate.builtInTemplates must have unique iconNames")

        let archiveIcons = archivePlugin.flowSteps.map(\.iconName)
        XCTAssertEqual(Set(archiveIcons).count, archiveIcons.count, "ArchiveConvertPlugin.flowSteps must have unique iconNames")

        let clipboardIcons = clipboardPlugin.flowSteps.map(\.iconName)
        XCTAssertEqual(Set(clipboardIcons).count, clipboardIcons.count, "ClipboardPlugin.flowSteps must have unique iconNames")

        // 3. Verify merged Flow Studio operator catalog has ZERO duplicate iconNames within any FlowOperatorCategory.
        var byCategory: [FlowOperatorCategory: [(id: String, iconName: String)]] = [:]
        for template in WorkflowStepTemplate.builtInTemplates {
            byCategory[template.category, default: []].append((id: "core.\(template.id)", iconName: template.iconName))
        }
        for step in archivePlugin.flowSteps where !nativeCoveredStepIDs.contains(step.id) {
            byCategory[step.category, default: []].append((id: "archive.\(step.id)", iconName: step.iconName))
        }
        for step in clipboardPlugin.flowSteps {
            byCategory[step.category, default: []].append((id: "clipboard.\(step.id)", iconName: step.iconName))
        }

        for (category, entries) in byCategory {
            var seen: [String: String] = [:]
            for entry in entries {
                if let existingID = seen[entry.iconName] {
                    XCTFail(
                        "Duplicate Flow operator iconName '\(entry.iconName)' in category .\(category.rawValue): '\(existingID)' collides with '\(entry.id)'"
                    )
                } else {
                    seen[entry.iconName] = entry.id
                }
            }
        }
    }

    func testSidebarBrandWordmarksShareUniformInkColor() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let shellURL = repoRoot.appendingPathComponent("WeavePivot/App/ShellViews.swift")
        let source = try String(contentsOf: shellURL, encoding: .utf8)

        let fnAnchor = try XCTUnwrap(source.range(of: "private func sidebar(compact: Bool) -> some View"))
        let afterAnchor = source[fnAnchor.upperBound...]
        let openBrace = try XCTUnwrap(afterAnchor.firstIndex(of: "{"))
        var depth = 0
        var closeBrace: String.Index?
        for idx in source[openBrace...].indices {
            let ch = source[idx]
            if ch == "{" { depth += 1 }
            else if ch == "}" {
                depth -= 1
                if depth == 0 {
                    closeBrace = idx
                    break
                }
            }
        }
        let bodyEnd = try XCTUnwrap(closeBrace)
        let sidebarBody = String(source[openBrace...bodyEnd])

        XCTAssertTrue(sidebarBody.contains(#"Image("brand-weavepivot-wordmark-zh")"#))
        XCTAssertTrue(sidebarBody.contains(#"Image("brand-weavepivot-wordmark-en")"#))
        XCTAssertFalse(
            sidebarBody.contains(".foregroundStyle(JadePalette.muted)"),
            "Sidebar brand wordmarks (zh & en) must not diverge to JadePalette.muted"
        )

        let inkMatches = sidebarBody.components(separatedBy: ".foregroundStyle(JadePalette.ink)").count - 1
        XCTAssertEqual(inkMatches, 2, "Both Chinese and English brand wordmarks in sidebar must use JadePalette.ink")

        for asset in ["brand-weavepivot-wordmark-zh", "brand-weavepivot-wordmark-en"] {
            let svgURL = repoRoot.appendingPathComponent(
                "WeavePivot/Resources/Assets.xcassets/\(asset).imageset/\(asset).svg"
            )
            let svg = try String(contentsOf: svgURL, encoding: .utf8)
            XCTAssertTrue(svg.contains("fill=\"#103e34\""))
            XCTAssertFalse(svg.contains("fill-opacity"))
        }
    }

    func testDeskAndClipboardHubToolbarsOmitDuplicateMistToggleButton() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let shellSource = try String(
            contentsOf: repoRoot.appendingPathComponent("WeavePivot/App/ShellViews.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(
            shellSource.contains("icon: .mistVeil"),
            "Workspace global top bar must retain the global Mist Shield button"
        )

        for relPath in [
            "WeavePivot/Plugins/DeskPlugin/DeskHubView.swift",
            "WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView.swift",
            "WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView+SidebarAndFilters.swift",
            "WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView+ListAndGrid.swift",
            "WeavePivot/Plugins/ClipboardPlugin/ClipboardHubView+InspectorAndSheets.swift"
        ] {
            let hubSource = try String(
                contentsOf: repoRoot.appendingPathComponent(relPath),
                encoding: .utf8
            )
            XCTAssertFalse(
                hubSource.contains("icon: .mistVeil"),
                "\(relPath) must not duplicate the global Mist Shield toggle button"
            )
            XCTAssertFalse(
                hubSource.contains("onToggleMist"),
                "\(relPath) must not retain unused onToggleMist wiring"
            )
        }
    }

    func testGeneralSettingsExcludesDeskControlsMovedToDeskPluginSettings() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let generalURL = repoRoot.appendingPathComponent("WeavePivot/App/Settings/GeneralAndAppearanceSettingsViews.swift")
        let generalSource = try String(contentsOf: generalURL, encoding: .utf8)
        let generalAnchor = try XCTUnwrap(generalSource.range(of: "struct GeneralSettingsView: View"))
        let appearanceAnchor = try XCTUnwrap(generalSource.range(of: "struct AppearanceSettingsView: View"))
        let generalSlice = String(generalSource[generalAnchor.lowerBound..<appearanceAnchor.lowerBound])

        XCTAssertFalse(generalSlice.contains("DeskPlugin.pluginID"))
        XCTAssertFalse(generalSlice.contains("settings.desk."))
        XCTAssertFalse(generalSlice.contains("deskCopyExternalFilesOnImport"))
        XCTAssertFalse(generalSlice.contains("deskUnpinnedCleanupReminderDays"))

        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let deskPlugin = DeskPlugin(store: DeskStore(repository: repo, taskEngine: TaskEngine()))
        guard case .declarative(let schema) = deskPlugin.settingsDescriptor.presentation else {
            return XCTFail("Expected declarative settings schema on DeskPlugin")
        }
        let fieldIDs = schema.sections.flatMap(\.fields).map(\.id)
        XCTAssertTrue(fieldIDs.contains("deskDefaultViewMode"))
        XCTAssertTrue(fieldIDs.contains("deskCopyExternalFilesOnImport"))
        XCTAssertTrue(fieldIDs.contains("deskUnpinnedCleanupReminderDays"))
    }

    func testGeneralPreferencesAllFiveGroupsPersistenceAndPortableBackup() async throws {
        // 1. Legacy JSON without `general` or `lastActiveHubTabRawValue` decodes cleanly to safe defaults.
        let legacyPrefs = try JSONDecoder().decode(PersistedPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(legacyPrefs.userSettings.general, .defaults)
        XCTAssertFalse(legacyPrefs.userSettings.general.launchAtLoginEnabled)
        XCTAssertEqual(legacyPrefs.userSettings.general.appPresenceMode, .islandAndMenuBar)
        XCTAssertEqual(legacyPrefs.lastActiveHubTabRawValue, "desk")

        // 2. Multi-display placement geometry honors cursor, active window, primary display, and rejects degenerate rects.
        let primary = ScreenPlacementCandidate(
            displayID: 1,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 949),
            isPrimary: true
        )
        let external = ScreenPlacementCandidate(
            displayID: 2,
            frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415),
            isPrimary: false
        )
        let degenerate = ScreenPlacementCandidate(
            displayID: 99,
            frame: CGRect(x: -100, y: 0, width: 0, height: 800),
            visibleFrame: CGRect(x: -100, y: 0, width: 0, height: 800),
            isPrimary: false
        )
        let screens = [degenerate, primary, external]

        XCTAssertEqual(
            ShellWindowController.resolveTargetVisibleFrame(
                policy: .mouseCursor,
                screens: screens,
                mouseLocation: CGPoint(x: 2100, y: 600),
                activeWindowDisplayID: 1
            ),
            external.visibleFrame
        )
        XCTAssertEqual(
            ShellWindowController.resolveTargetVisibleFrame(
                policy: .activeWindow,
                screens: screens,
                mouseLocation: CGPoint(x: 300, y: 300),
                activeWindowDisplayID: 2
            ),
            external.visibleFrame
        )
        XCTAssertEqual(
            ShellWindowController.resolveTargetVisibleFrame(
                policy: .primaryDisplay,
                screens: screens,
                mouseLocation: CGPoint(x: 2100, y: 600),
                activeWindowDisplayID: 2
            ),
            primary.visibleFrame
        )

        // 3. Controller runtime wiring: Launch-at-Login opt-in, startup tab memory, portable backup, and reset.
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        let mockLogin = InMemoryLaunchAtLoginController(initialState: .disabled)
        controller.launchAtLoginController = mockLogin

        XCTAssertTrue(controller.setLaunchAtLoginEnabled(true))
        XCTAssertEqual(mockLogin.setCallHistory, [true])
        XCTAssertEqual(controller.launchAtLoginState, .enabled)
        XCTAssertTrue(controller.currentUserSettings.general.launchAtLoginEnabled)

        controller.selectedHubTab = .clipboard
        XCTAssertEqual(controller.settingsStore.current.lastActiveHubTabRawValue, "clipboard")
        XCTAssertEqual(controller.resolvedPreferredHubTab(), .clipboard)

        controller.updateGeneralPreferences { general in
            general.defaultHubTab = .flow
            general.appPresenceMode = .dockAndMenuBar
            general.openHubWindowOnLaunch = true
            general.hubTargetScreen = .activeWindow
            general.hubSpacesBehavior = .stayOnAssignedSpace
            general.autoYieldHubOnExternalDrag = true
            general.autoHideHubOnFocusLoss = true
            general.hapticFeedbackStyle = .crisp
            general.soundEffectsEnabled = false
        }
        var updatedLimits = controller.currentUserSettings
        updatedLimits.clipboardManagedBlobSoftLimitBytes = 1024 * 1024 * 1024
        controller.updateClipboardSettings(updatedLimits)
        controller.apply(.chooseLanguage(.en))
        XCTAssertEqual(controller.resolvedPreferredHubTab(), .flow)

        // Export portable JSON and verify zero launchAtLogin privilege escalation or sensitive payload leakage.
        let exportedData = try controller.exportPortablePreferencesData()
        let exportedJSON = try XCTUnwrap(String(data: exportedData, encoding: .utf8))
        XCTAssertFalse(exportedJSON.contains("customSensitiveRegexPatterns"))
        XCTAssertFalse(exportedJSON.contains("clipboardPinboards"))

        // Reset to factory defaults, then import portable JSON back.
        await controller.resetGeneralAndWorkspacePreferencesToDefaults()
        XCTAssertEqual(controller.currentUserSettings.general, .defaults)
        XCTAssertEqual(controller.launchAtLoginState, .disabled)
        XCTAssertEqual(controller.currentUserSettings.clipboardManagedBlobSoftLimitBytes, UserSettings.defaultManagedBlobSoftLimitBytes)

        try await controller.importPortablePreferencesData(exportedData)
        XCTAssertEqual(controller.state.language, .en)
        XCTAssertEqual(controller.currentUserSettings.general.defaultHubTab, .flow)
        XCTAssertEqual(controller.currentUserSettings.general.appPresenceMode, .dockAndMenuBar)
        XCTAssertTrue(controller.currentUserSettings.general.openHubWindowOnLaunch)
        XCTAssertFalse(controller.currentUserSettings.general.launchAtLoginEnabled, "Importing preferences must never silently enable Launch at Login")
        XCTAssertEqual(controller.currentUserSettings.general.hubTargetScreen, .activeWindow)
        XCTAssertEqual(controller.currentUserSettings.general.hubSpacesBehavior, .stayOnAssignedSpace)
        XCTAssertTrue(controller.currentUserSettings.general.autoYieldHubOnExternalDrag)
        XCTAssertTrue(controller.currentUserSettings.general.autoHideHubOnFocusLoss)
        XCTAssertEqual(controller.currentUserSettings.general.hapticFeedbackStyle, .crisp)
        XCTAssertFalse(controller.currentUserSettings.general.soundEffectsEnabled)
        XCTAssertEqual(controller.currentUserSettings.clipboardManagedBlobSoftLimitBytes, 1024 * 1024 * 1024)

        // 4. Render all 5 groups of GeneralSettingsView in an offscreen host window to verify layout & L0-L4 surfaces.
        let rendered = renderInteractiveViewCGImage(
            SettingsPanelShell(icon: .settings, title: controller.text("settings.tab.general")) {
                GeneralSettingsView(controller: controller)
            }
            .frame(width: 860, height: 960),
            size: CGSize(width: 860, height: 960)
        )
        let cgImage = try XCTUnwrap(rendered)
        XCTAssertGreaterThan(cgImage.width, 800)
        XCTAssertGreaterThan(cgImage.height, 900)
    }

    func testAboutSettingsRedesignedCardsAndNavigationCallbacks() async throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }

        controller.apply(.chooseLanguage(.zhHans))
        controller.revealApplicationDataDirectoryInFinder() // No-op in automated mode

        var openedPrivacy = false
        var openedIsland = false
        var openedDesk = false
        var openedPlugins = false
        var openedShortcuts = false

        let lightImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                SettingsPanelShell(icon: .info, title: controller.text("settings.tab.about")) {
                    AboutSettingsView(
                        controller: controller,
                        onOpenPrivacy: { openedPrivacy = true },
                        onOpenIsland: { openedIsland = true },
                        onOpenDeskSettings: { openedDesk = true },
                        onOpenPlugins: { openedPlugins = true },
                        onOpenShortcuts: { openedShortcuts = true }
                    )
                }
                .environment(\.colorScheme, .light)
                .frame(width: 820, height: 760),
                size: CGSize(width: 820, height: 760)
            )
        )
        XCTAssertGreaterThan(lightImage.width, 800)
        XCTAssertGreaterThan(lightImage.height, 700)

        controller.apply(.chooseLanguage(.en))
        controller.setMistEnabled(true)

        let darkImage = try XCTUnwrap(
            renderInteractiveViewCGImage(
                SettingsPanelShell(icon: .info, title: controller.text("settings.tab.about")) {
                    AboutSettingsView(
                        controller: controller,
                        onOpenPrivacy: { openedPrivacy = true },
                        onOpenIsland: { openedIsland = true },
                        onOpenDeskSettings: { openedDesk = true },
                        onOpenPlugins: { openedPlugins = true },
                        onOpenShortcuts: { openedShortcuts = true }
                    )
                }
                .environment(\.colorScheme, .dark)
                .frame(width: 820, height: 760),
                size: CGSize(width: 820, height: 760)
            )
        )
        XCTAssertGreaterThan(darkImage.width, 800)
        XCTAssertGreaterThan(darkImage.height, 700)
        XCTAssertFalse(openedPrivacy || openedIsland || openedDesk || openedPlugins || openedShortcuts)

        let interactiveWindow = makeHostWindow(
            content: AboutSettingsView(
                controller: controller,
                onOpenPrivacy: { openedPrivacy = true },
                onOpenIsland: { openedIsland = true },
                onOpenDeskSettings: { openedDesk = true },
                onOpenPlugins: { openedPlugins = true },
                onOpenShortcuts: { openedShortcuts = true }
            ),
            size: NSSize(width: 820, height: 760)
        )
        defer { interactiveWindow.orderOut(nil) }
        let rootView = try XCTUnwrap(interactiveWindow.contentView)
        let allElements = elements(in: rootView)
        func pressElement(identifier: String) throws {
            let match = try XCTUnwrap(
                allElements.first(where: { $0.accessibilityIdentifier?() == identifier }),
                "Missing AboutSettingsView element with identifier \(identifier)"
            )
            if match.accessibilityPerformPress?() == true {
                return
            }
            if let childButton = elements(in: match).first(where: { $0.accessibilityPerformPress?() == true }) {
                XCTAssertEqual(childButton.accessibilityPerformPress?(), true)
                return
            }
            XCTFail("Element \(identifier) could not perform press")
        }

        try pressElement(identifier: "settings.about.triad.island")
        try pressElement(identifier: "settings.about.triad.desk")
        try pressElement(identifier: "settings.about.triad.flow")
        try pressElement(identifier: "settings.about.openPrivacy")
        try pressElement(identifier: "settings.about.openShortcuts")
        XCTAssertTrue(openedIsland)
        XCTAssertTrue(openedDesk)
        XCTAssertTrue(openedPlugins)
        XCTAssertTrue(openedPrivacy)
        XCTAssertTrue(openedShortcuts)
    }

    func testJadeSwitchAndCheckboxFocusStateAndLocalizedAccessibilityValues() throws {
        let hostView = VStack(spacing: 12) {
            Toggle("Switch", isOn: .constant(true))
                .toggleStyle(.jadeSwitch)
            Toggle("Checkbox", isOn: .constant(true))
                .toggleStyle(.jadeCheckbox)
        }
        .padding(16)
        let window = makeHostWindow(content: hostView, size: NSSize(width: 320, height: 140))
        defer { window.orderOut(nil) }
        XCTAssertNotNil(window.contentView)

        let catalogURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("WeavePivot/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: [String: Any]])
        let onLocs = strings["a11y.switch.on"]?["localizations"] as? [String: [String: [String: String]]]
        let offLocs = strings["a11y.switch.off"]?["localizations"] as? [String: [String: [String: String]]]
        XCTAssertEqual(onLocs?["en"]?["stringUnit"]?["value"], "On")
        XCTAssertEqual(onLocs?["zh-Hans"]?["stringUnit"]?["value"], "开启")
        XCTAssertEqual(offLocs?["en"]?["stringUnit"]?["value"], "Off")
        XCTAssertEqual(offLocs?["zh-Hans"]?["stringUnit"]?["value"], "关闭")

        let tempBundleRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-l10n-switch-\(UUID().uuidString).bundle", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempBundleRoot) }
        let enLproj = tempBundleRoot.appendingPathComponent("en.lproj", isDirectory: true)
        let zhLproj = tempBundleRoot.appendingPathComponent("zh-Hans.lproj", isDirectory: true)
        try FileManager.default.createDirectory(at: enLproj, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: zhLproj, withIntermediateDirectories: true)
        try "\"a11y.switch.on\" = \"On\";\n\"a11y.switch.off\" = \"Off\";\n".write(
            to: enLproj.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8
        )
        try "\"a11y.switch.on\" = \"开启\";\n\"a11y.switch.off\" = \"关闭\";\n".write(
            to: zhLproj.appendingPathComponent("Localizable.strings"), atomically: true, encoding: .utf8
        )
        let testBundle = try XCTUnwrap(Bundle(url: tempBundleRoot))

        XCTAssertEqual(JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: true, language: .en, bundle: testBundle), "On")
        XCTAssertEqual(JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: false, language: .en, bundle: testBundle), "Off")
        XCTAssertEqual(JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: true, language: .zhHans, bundle: testBundle), "开启")
        XCTAssertEqual(JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: false, language: .zhHans, bundle: testBundle), "关闭")
        XCTAssertEqual(
            JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: true, language: .system, locale: Locale(identifier: "zh_CN"), bundle: testBundle),
            "开启"
        )
        XCTAssertEqual(
            JadeSwitchToggleStyle.localizedAccessibilityValue(isOn: false, language: .system, locale: Locale(identifier: "en_US"), bundle: testBundle),
            "Off"
        )
    }

    func testBuiltInPluginIDsSingleSourceOfTruthIncludesAllEightBuiltIns() async throws {
        XCTAssertEqual(ApplicationController.builtInPluginIDs.count, 8)
        XCTAssertEqual(Set(ApplicationController.builtInPluginIDs).count, 8)
        XCTAssertTrue(ApplicationController.builtInPluginIDs.contains(MediaControlPlugin.pluginID))
        XCTAssertEqual(ApplicationController.builtInOptionalPluginIDs.count, 7)
        XCTAssertFalse(ApplicationController.builtInOptionalPluginIDs.contains(DeskPlugin.pluginID))
        XCTAssertTrue(ApplicationController.builtInOptionalPluginIDs.contains(MediaControlPlugin.pluginID))

        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }
        for _ in 0..<100 {
            await controller.refreshPluginRegistryState()
            if controller.pluginSnapshots.count == 8 { break }
            try await Task.sleep(for: .milliseconds(20))
        }

        let registeredIDs = Set(controller.pluginSnapshots.map(\.id))
        XCTAssertEqual(registeredIDs, Set(ApplicationController.builtInPluginIDs))
        XCTAssertEqual(
            ApplicationController.builtInPluginIDs.filter { controller.isPluginEnabled($0) }.count,
            controller.pluginSnapshots.filter { controller.isPluginEnabled($0.id) }.count
        )
    }

    func testAboutCopyrightAndSloganInBothLanguages() throws {
        let catalogURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("WeavePivot/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: [String: Any]])
        let copyright = strings["settings.about.copyright"]?["localizations"] as? [String: [String: [String: String]]]
        let tagline = strings["settings.about.tagline"]?["localizations"] as? [String: [String: [String: String]]]

        XCTAssertEqual(copyright?["zh-Hans"]?["stringUnit"]?["value"], "© 2026 原初织界")
        XCTAssertEqual(copyright?["en"]?["stringUnit"]?["value"], "© 2026 Primordial Weave")
        XCTAssertEqual(tagline?["zh-Hans"]?["stringUnit"]?["value"], "以织为枢，万事有序")
        XCTAssertEqual(tagline?["en"]?["stringUnit"]?["value"], "Weave your work into harmony.")
    }

    func testAboutGitHubButtonOpensProjectURL() throws {
        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }
        var openedURLs: [URL] = []
        let window = makeHostWindow(
            content: AboutSettingsView(controller: controller, onOpenPrivacy: {})
                .environment(\.openURL, OpenURLAction { url in
                    openedURLs.append(url)
                    return .handled
                }),
            size: NSSize(width: 820, height: 760)
        )
        defer { window.orderOut(nil) }

        let button = try XCTUnwrap(elements(in: try XCTUnwrap(window.contentView)).first {
            $0.accessibilityIdentifier?() == "settings.about.projectLink"
        })
        XCTAssertEqual(button.accessibilityLabel?() ?? button.accessibilityTitle?(), "primordialweave/WeavePivot")
        XCTAssertTrue(openedURLs.isEmpty)
        XCTAssertEqual(button.accessibilityPerformPress?(), true)
        XCTAssertEqual(openedURLs.map(\.absoluteString), ["https://github.com/primordialweave/WeavePivot"])
    }

    // MARK: - Helpers

    private func savePNG(_ cgImage: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }

    private func makeHostWindow<V: View>(content: V, size: NSSize) -> NSWindow {
        _ = NSApplication.shared
        let host = NSHostingController(rootView: content.environment(\.accessibilityEnabled, true))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        window.setContentSize(size)
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.orderBack(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return window
    }

    /// Renders an interactive SwiftUI view containing `@FocusState` inside a real offscreen
    /// `NSWindow` + `NSHostingView` so SwiftUI's FocusGraph is active (avoiding `ImageRenderer`'s
    /// "Accessing FocusState's value outside of the body of a View" runtime warning).
    private func renderInteractiveViewCGImage<V: View>(
        _ content: V,
        size: CGSize,
        scale: CGFloat = 1
    ) -> CGImage? {
        _ = NSApplication.shared
        let host = NSHostingView(
            rootView: content
                .frame(width: size.width, height: size.height)
                .transaction {
                    $0.animation = nil
                    $0.disablesAnimations = true
                }
        )
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        let pixelWidth = max(1, Int((size.width * scale).rounded()))
        let pixelHeight = max(1, Int((size.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }

    private func elements(in parent: AnyObject) -> [AnyObject] {
        let children = (parent.accessibilityChildren?() ?? []).map { $0 as AnyObject }
        return children + children.flatMap { elements(in: $0) }
    }

    func testSourceSyntaxHighlighterLinearTimeOnAdversarialEscapedQuotesAndCancellation() async throws {
        // 1. 16 KiB+ adversarial unclosed escaped-quote payload (previously O(N^2) / ~700ms).
        let payload = "let s = \"" + String(repeating: "\\\"", count: 8_192) + "\nlet ok = true\n"
        let start = CFAbsoluteTimeGetCurrent()
        let tokens = SourceSyntaxHighlighter.tokens(in: payload, language: .typescript)
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        XCTAssertLessThan(elapsed, 0.5, "Adversarial escaped-quote highlighting must stay linear O(N), took \(elapsed)s")
        XCTAssertTrue(tokens.contains {
            $0.kind == .keyword && (payload as NSString).substring(with: $0.range) == "let"
        })

        // 2. Unclosed backtick & malformed HTML tag must complete in linear time as well.
        let unclosedBacktick = "const raw = `" + String(repeating: "\\`", count: 8_192)
        let backtickStart = CFAbsoluteTimeGetCurrent()
        _ = SourceSyntaxHighlighter.tokens(in: unclosedBacktick, language: .javascript)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - backtickStart, 0.5)

        let unclosedHTML = String(repeating: "<div data-a=\"x", count: 2_048)
        let htmlStart = CFAbsoluteTimeGetCurrent()
        _ = SourceSyntaxHighlighter.tokens(in: unclosedHTML, language: .html)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - htmlStart, 0.5)

        // 3. Cooperative task cancellation inside large source (> 4,096 UTF-16 code units).
        let largeSource = String(repeating: "const value = 42;\n", count: 1_024)
        let cancelledTask = Task { () -> [SourceSyntaxHighlighter.Token] in
            try? await Task.sleep(for: .milliseconds(10))
            return SourceSyntaxHighlighter.tokens(in: largeSource, language: .javascript)
        }
        cancelledTask.cancel()
        let cancelledTokens = await cancelledTask.value
        XCTAssertTrue(cancelledTokens.isEmpty)

        // 4. Out-of-bounds token ranges are safely ignored by buildAttributedString.
        let built = SourceSyntaxHighlighter.buildAttributedString(
            text: "let x = 1",
            tokens: [
                SourceSyntaxHighlighter.Token(range: NSRange(location: 0, length: 3), kind: .keyword),
                SourceSyntaxHighlighter.Token(range: NSRange(location: 50, length: 10), kind: .string)
            ],
            fontSize: 13,
            isDark: false,
            highContrast: true
        )
        XCTAssertEqual(built.string, "let x = 1")
    }

    func testAssetWindowRevalidateCancelsOldRepoOpeningPreservesLatestBreaksCycleAndLRU() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-assetwin-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // 1. decodeExternalImage / loadImage(at:) rejects FIFO and directory URLs cleanly.
        let fifoURL = directory.appendingPathComponent("image-pipe.png")
        XCTAssertEqual(mkfifo(fifoURL.path, 0o600), 0)
        let fifoLoaded = await AssetWindowController.loadImage(at: fifoURL)
        XCTAssertNil(fifoLoaded)
        let dirURL = directory.appendingPathComponent("fake.png", isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let dirLoaded = await AssetWindowController.loadImage(at: dirURL)
        XCTAssertNil(dirLoaded)

        // 2. WeakApplicationControllerBox breaks AssetWindowContent <-> ApplicationController retain cycle.
        let retained = autoreleasepool { () -> (content: AssetWindowContent, box: WeakApplicationControllerBox) in
            let ephemeralController = ApplicationController(automated: true)
            let box = WeakApplicationControllerBox(ephemeralController)
            let cycleAsset = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("weak cycle"),
                contentFingerprint: "weak-cycle"
            )
            let content = AssetWindowContent(
                asset: cycleAsset,
                image: nil,
                fileURL: nil,
                bundle: nil,
                scope: .clipboardHistory,
                thumbnailService: ephemeralController.thumbnailService,
                controllerBox: box
            )
            XCTAssertTrue(box.value === ephemeralController)
            return (content, box)
        }
        withExtendedLifetime(retained.content) {
            XCTAssertNil(retained.box.value, "AssetWindowContent must not strongly retain ApplicationController")
        }

        // 3. BoundedAnnotationDocumentCache enforces 16-entry LRU eviction.
        var cache = BoundedAnnotationDocumentCache()
        XCTAssertEqual(BoundedAnnotationDocumentCache.defaultLimit, 16)
        let urls = (0..<17).map { directory.appendingPathComponent("img-\($0).png") }
        var sampleDoc = CaptureAnnotationDocument()
        sampleDoc.rotateClockwise90()
        for idx in 0..<16 {
            cache.set(sampleDoc, for: urls[idx])
        }
        XCTAssertEqual(cache.count, 16)
        cache.touch(urls[0])
        cache.set(sampleDoc, for: urls[16])
        XCTAssertEqual(cache.count, 16)
        XCTAssertNotNil(cache.document(for: urls[0]), "Most recently touched entry should stay cached")
        XCTAssertNil(cache.document(for: urls[1]), "Least recently used entry should be evicted")

        // 4. revalidate cancels stale-repo opening tasks even when windows dictionary is still empty.
        let repoA = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let repoB = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.clipboardStore = ClipboardStore(repository: repoA, broker: PasteboardBroker(board: board))
        defer { controller.assetWindows.closeAll() }

        let titleA = "StaleRepoWindow-\(UUID().uuidString)"
        let assetA = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("from repo A"),
            contentFingerprint: titleA,
            customAlias: titleA
        )
        try await repoA.upsert(assetA)
        controller.assetWindows.show(assetA, scope: .clipboardHistory, repository: repoA, controller: controller)
        controller.clipboardStore = ClipboardStore(repository: repoB, broker: PasteboardBroker(board: board))
        controller.assetWindows.revalidate(scope: .clipboardHistory, repository: repoB)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(
            (NSApp?.windows ?? []).contains { $0 is AssetImageWindow && $0.isVisible && $0.title == titleA },
            "Stale repository opening task must be cancelled on revalidate"
        )
        await repoA.close()
        await repoB.close()
    }

    func testAssetBundleNavigationOverviewMoveAndQLPreviewEventPassThrough() throws {
        // 1. Overview navigation moves overview slice without jumping into detail selection.
        let paths = (0..<5).map { "/tmp/bundle-\($0).txt" }
        let nav = AssetBundleNavigation(paths: paths)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 0..<3)
        XCTAssertFalse(nav.canMovePrevious)
        XCTAssertTrue(nav.canMoveNext)

        nav.move(by: 1)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 1..<4)
        XCTAssertTrue(nav.canMovePrevious)
        XCTAssertTrue(nav.canMoveNext)

        nav.move(by: 1)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 2..<5)
        XCTAssertFalse(nav.canMoveNext)

        nav.select(3)
        XCTAssertEqual(nav.selection, 3)
        nav.move(by: -1)
        XCTAssertEqual(nav.selection, 2)
        nav.showOverview()
        XCTAssertNil(nav.selection)

        // 2. AssetImageWindow does not hijack arrow keys or horizontal scroll from QLPreviewView.
        let window = AssetImageWindow(
            contentRect: CGRect(x: -9000, y: -9000, width: 320, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.orderOut(nil) }

        var navigatedSteps: [Int] = []
        window.onBundleNavigate = { navigatedSteps.append($0) }

        let qlView = try XCTUnwrap(QLPreviewView(frame: CGRect(x: 0, y: 0, width: 320, height: 240), style: .normal))
        qlView.shouldCloseWithWindow = false
        defer { qlView.close() }
        window.contentView = qlView
        window.makeFirstResponder(qlView)

        let rightArrow = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\u{F703}",
            charactersIgnoringModifiers: "\u{F703}",
            isARepeat: false,
            keyCode: 124
        ))
        window.sendEvent(rightArrow)
        XCTAssertTrue(navigatedSteps.isEmpty, "QLPreviewView focused responder must retain arrow keys")

        let screenHeight = NSScreen.screens.first?.frame.height ?? 900
        let qlGlobalPoint = CGPoint(x: 160, y: screenHeight - 120)

        let scrollBegan = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -24, wheel3: 0
        ))
        scrollBegan.location = qlGlobalPoint
        scrollBegan.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1) // .began
        window.sendEvent(try XCTUnwrap(NSEvent(cgEvent: scrollBegan)))

        let scrollChanged = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -60, wheel3: 0
        ))
        scrollChanged.location = qlGlobalPoint
        scrollChanged.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2) // .changed
        window.sendEvent(try XCTUnwrap(NSEvent(cgEvent: scrollChanged)))
        XCTAssertTrue(navigatedSteps.isEmpty, "Horizontal scroll over QLPreviewView must not trigger bundle swipe")

        // When focus is outside QLPreviewView on regular contentView, arrow key navigates.
        let plainContent = NSView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        window.contentView = plainContent
        window.makeFirstResponder(window)
        window.sendEvent(rightArrow)
        XCTAssertEqual(navigatedSteps, [1])

        // 3. AssetViewportZoomModel tracks zoom percentage cleanly in isolation.
        let zoomModel = AssetViewportZoomModel()
        XCTAssertEqual(zoomModel.percent, 100)
        zoomModel.percent = 150
        XCTAssertEqual(zoomModel.percent, 150)
    }

    func testSourceSyntaxHighlighterNestedSwiftCommentsRawStringsGoBackticksAndDigitBoundary() {
        // 1. Swift nested block comments & raw strings (#"..."#, #"""..."""#).
        let swiftNested = "/* outer /* inner */ still comment */ let x = 1"
        let nestedTokens = SourceSyntaxHighlighter.tokens(in: swiftNested, language: .swift)
        XCTAssertEqual(nestedTokens.first?.kind, .comment)
        XCTAssertEqual((swiftNested as NSString).substring(with: nestedTokens[0].range), "/* outer /* inner */ still comment */")
        XCTAssertTrue(nestedTokens.contains { $0.kind == .keyword && (swiftNested as NSString).substring(with: $0.range) == "let" })

        let swiftRaw = "let s = #\"a\\\"b\\#\"c\"# + #\"\"\"\n\"quoted\"\n\"\"\"#"
        let rawTokens = SourceSyntaxHighlighter.tokens(in: swiftRaw, language: .swift)
        let rawStrings = rawTokens.filter { $0.kind == .string }.map { (swiftRaw as NSString).substring(with: $0.range) }
        XCTAssertEqual(rawStrings, ["#\"a\\\"b\\#\"c\"#", "#\"\"\"\n\"quoted\"\n\"\"\"#"])

        // 2. Go backtick raw literal does not treat `\` as an escape.
        let goCode = "var p = `C:\\` return"
        let goTokens = SourceSyntaxHighlighter.tokens(in: goCode, language: .go)
        XCTAssertTrue(goTokens.contains { $0.kind == .string && (goCode as NSString).substring(with: $0.range) == "`C:\\`" })
        XCTAssertTrue(goTokens.contains { $0.kind == .keyword && (goCode as NSString).substring(with: $0.range) == "return" })

        // 3. Digit immediately preceding identifier (`123return`) must not highlight `return` or `123`.
        let malformed = "123return"
        let malformedTokens = SourceSyntaxHighlighter.tokens(in: malformed, language: .swift)
        XCTAssertTrue(malformedTokens.isEmpty)
    }

    func testSourceSyntaxHighlighterMultilineRawStringConsecutiveQuotesBoundary() {
        let cases: [(source: String, expectedString: String, expectedKeyword: String)] = [
            ("#\"\"\"\n\"\"\"\"# let after = 1", "#\"\"\"\n\"\"\"\"#", "let"),
            ("#\"\"\"\n\"\"\"\"\"# return", "#\"\"\"\n\"\"\"\"\"#", "return"),
            ("##\"\"\"\n\"\"\"\"#\"\"\"## func f()", "##\"\"\"\n\"\"\"\"#\"\"\"##", "func"),
            ("#\"\"\"\n\\#\"\"\"\"\"# var x = 0", "#\"\"\"\n\\#\"\"\"\"\"#", "var")
        ]

        for testCase in cases {
            let nsSource = testCase.source as NSString
            let tokens = SourceSyntaxHighlighter.tokens(in: testCase.source, language: .swift)
            let stringTokens = tokens
                .filter { $0.kind == .string }
                .map { nsSource.substring(with: $0.range) }
            XCTAssertEqual(stringTokens, [testCase.expectedString], "Source: \(testCase.source)")

            let keywordTokens = tokens
                .filter { $0.kind == .keyword }
                .map { nsSource.substring(with: $0.range) }
            XCTAssertTrue(
                keywordTokens.contains(testCase.expectedKeyword),
                "Expected keyword '\(testCase.expectedKeyword)' after closing raw string in: \(testCase.source)"
            )
        }
    }

    func testJadeLanguagePropagatesThroughAppearanceRuntimeAndIslandHost() {
        let originalRuntimeLang = JadeAppearanceRuntime.shared.language
        defer { JadeAppearanceRuntime.shared.syncLanguage(originalRuntimeLang) }

        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }
        controller.apply(.chooseLanguage(.en))
        XCTAssertEqual(JadeAppearanceRuntime.shared.language, .en)
        XCTAssertEqual(controller.islandHost.language, .en)

        controller.apply(.chooseLanguage(.zhHans))
        XCTAssertEqual(JadeAppearanceRuntime.shared.language, .zhHans)
        XCTAssertEqual(controller.islandHost.language, .zhHans)
    }
}

// MARK: - Verification Showcase Views (Icon Atlas, Motion Storyboard & Surface Matrix)

private struct JadeIconAtlasShowcaseView: View {
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 14)

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 12) {
                JadeSectionHeader(
                    "液态玉器动态图标图鉴 · Liquid-Glass Jade Icons",
                    subtitle: "\(JadeIconName.allCases.count) 枚分层动态玉器 · 后片玉胎 × 白玉内容 × 液态玉玻璃",
                    showsRule: true
                )

                ForEach(JadeIconName.Category.allCases) { category in
                    let items = JadeIconName.allCases.filter { $0.category == category }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(category.rawValue)（\(items.count)）")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(JadePalette.secondaryInk)
                        LazyVGrid(columns: columns, spacing: 7) {
                            ForEach(items) { icon in
                                VStack(spacing: 3) {
                                    JadeGlyph(icon, size: 32)
                                    Text(icon.displayName)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(JadePalette.secondaryInk)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
            .padding(18)
            .jadeSurface(.shell, radius: 22)
            .padding(14)
        }
        .foregroundStyle(JadePalette.ink)
    }
}

private struct JadeIconMotionStoryboardView: View {
    private let showcaseIcons: [JadeIconName] = [
        .brand, .desk, .flow, .capture,
        .bell, .more, .feedbackWave, .warning,
        .scrollCapture, .loupeMagnifier, .rotateClockwise, .eraser,
        .spotlight, .subjectCutout, .qrCode, .galleryFrame
    ]
    private let frames: [(String, CGFloat)] = [
        ("0% 静置", 0.0),
        ("25% 起势", 0.25),
        ("50% 峰位", 0.50),
        ("75% 回落", 0.75),
        ("100% 悬停", 1.0)
    ]

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 12) {
                JadeSectionHeader(
                    "动态玉器 5 关键帧自检表 · Motion Keyframes",
                    subtitle: "460 ms cubic-bezier(0.22, 1, 0.36, 1) + 实时反缓动零速度收口",
                    showsRule: true
                )

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(showcaseIcons) { icon in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(icon.displayName)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(icon.artifactMotif)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(JadePalette.muted)
                                    .lineLimit(1)
                            }
                            .frame(width: 150, alignment: .leading)

                            Spacer(minLength: 4)

                            HStack(spacing: 6) {
                                ForEach(frames, id: \.0) { label, linearU in
                                    VStack(spacing: 2) {
                                        JadeIcon(name: icon, size: 38, style: .relief, useSemanticMaterial: true)
                                            .environment(\.jadeIconPreviewProgress, JadeIconGeo.rease(linearU))
                                            .environment(\.jadeIconPreviewAnimated, false)
                                        Text(label)
                                            .font(.system(size: 8.2, weight: .medium))
                                            .foregroundStyle(JadePalette.muted)
                                    }
                                    .frame(width: 58)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .jadeSurface(.card, radius: 15)
                    }
                }
            }
            .padding(18)
            .jadeSurface(.shell, radius: 22)
            .padding(14)
        }
        .foregroundStyle(JadePalette.ink)
    }
}

private struct JadeComponentShowcaseView: View {
    @State private var segment = 0
    @State private var sliderValue = 72.0
    @State private var switchOn = true
    @State private var checkboxOn = true
    @State private var dropdown = "简体中文"

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader("玉石材质谱系 · Jade Material Spectrum", showsRule: true)

                HStack(spacing: 8) {
                    ForEach(JadeMaterial.allCases) { stone in
                        JadePill(stone.displayName, emphasis: .prominent, material: stone, height: 31, horizontalPadding: 10)
                    }
                }

                HStack(spacing: 10) {
                    JadePill("全部", selected: true)
                    JadePill("图片")
                    JadePill("应用", icon: .checkCircle, emphasis: .soft)
                    JadeCircleButton(icon: .eye, label: "预览") {}
                    JadeCircleButton(icon: .grid, label: "网格", selected: true) {}
                    JadeCheckBadge(selected: true, size: 24)
                    JadeCheckBadge(selected: false, size: 24, unselectedShape: .roundedSquare)
                }

                HStack(spacing: 12) {
                    JadeSegmentedControl(titles: ["织流工坊", "预设中心"], selection: $segment, style: .gem)
                    JadeSlider(label: "质量", value: $sliderValue, range: 0...100, display: "\(Int(sliderValue))%")
                    Toggle("开", isOn: $switchOn).toggleStyle(.jadeSwitch).labelsHidden()
                    Toggle("保留", isOn: $checkboxOn).toggleStyle(.jadeCheckbox)
                    JadeDropdown(label: "语言", value: $dropdown, options: ["简体中文", "English"], fixedWidth: 130)
                }

                HStack(spacing: 10) {
                    JadeGlyph(.capture, size: 40)
                    JadeFolderGlyph()
                    JadeArchiveBadge(width: 44, height: 48)
                    JadeFileBadge(symbol: "doc.fill", code: "PDF", material: .cinnabarRed, size: 42)
                    JadeTagPill(title: "织枢", icon: .tag)
                    JadeTagPill(title: "重要", material: .cinnabarRed, emphasis: .prominent)
                    JadeBadge(count: 12, style: .subtle)
                    JadeBadge(count: 99, style: .selected)
                    JadeBadge(count: 5, style: .accent, material: .cinnabarRed)
                    JadeStatusPill(text: "已就绪")
                    ForEach(JadeMaterial.accentChoices) { stone in
                        JadeColorSwatch(material: stone, selected: stone == .imperialEmerald) {}
                    }
                }

                JadeFloatingBar(radius: 17, height: 48) {
                    HStack {
                        JadeCheckBadge(selected: true, size: 22)
                        Text("已选择 3 项").font(JadeTypography.control)
                        Spacer()
                        JadeIconGroup {
                            JadeIconButton(icon: .list, title: "列表", selected: true, size: 28, standAlone: false) {}
                            JadeIconButton(icon: .grid, title: "网格", size: 28, standAlone: false) {}
                        }
                    }
                }
            }
            .padding(20)
            .jadeSurface(.shell, radius: 22)
            .padding(16)
        }
        .foregroundStyle(JadePalette.ink)
    }
}

private struct JadeIconInspectorProofShowcaseView: View {
    let text: (String) -> String

    private let diagnosticSample: [JadeIconName] = [
        .eyedropper, .broom, .clipboard, .ocr, .bell, .mosaic, .loupeMagnifier, .galleryFrame
    ]

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 14) {
                JadeSectionHeader("Jade Icon Inspector & Optical Diagnostics Proof", showsRule: true)

                JadeIconInspectorCard(icon: .eyedropper, style: .duoJade, text: text, onCopySnippet: { _ in })

                HStack(spacing: 12) {
                    ForEach(diagnosticSample) { icon in
                        VStack(spacing: 6) {
                            JadeIcon(name: icon, size: 64, style: .duoJade, useSemanticMaterial: true)
                                .environment(\.jadeIconPreviewProgress, JadeIconGeo.rease(0.45))
                                .environment(\.jadeIconPreviewAnimated, false)
                                .environment(\.jadeIconDiagnostics, .all)
                            Text(verbatim: icon.rawValue)
                                .font(JadeTypography.micro.monospaced())
                                .foregroundStyle(JadePalette.secondaryInk)
                                .lineLimit(1)
                            Text(text(icon.motionKind.localizationKey))
                                .font(JadeTypography.micro)
                                .foregroundStyle(JadePalette.muted)
                                .lineLimit(1)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .jadeSurface(.inset, radius: 12)
                    }
                }
                .padding(12)
                .jadeSurface(.card, radius: 16)

                HStack(spacing: 12) {
                    JadeIconInspectorCard(icon: .bell, style: .relief, text: text, onCopySnippet: { _ in })
                        .environment(\.colorScheme, .dark)
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color(red: 0.09, green: 0.12, blue: 0.11))
                        )
                }
            }
            .padding(18)
            .jadeSurface(.shell, radius: 22)
            .padding(14)
        }
        .foregroundStyle(JadePalette.ink)
    }
}

private struct JadeIconTargetedReviewBoardView: View {
    let icons: [JadeIconName]
    var pageIndex: Int = 1
    var pageCount: Int = 1
    var totalIconCount: Int? = nil

    private let sizes: [CGFloat] = [16, 24, 36, 52]
    private let motionStops: [(String, CGFloat)] = [
        ("0%", 0.0),
        ("25%", 0.25),
        ("50%", 0.50),
        ("75%", 0.75),
        ("100%", 1.0)
    ]

    private var headerTitle: String {
        if pageCount > 1 {
            let total = totalIconCount ?? icons.count
            return "Targeted Icon Review Board · Page \(pageIndex)/\(pageCount) (\(icons.count) of \(total) Icons)"
        }
        return "Targeted Icon Review Board · \(icons.count) Icon(s)"
    }

    var body: some View {
        ZStack {
            JadeWallpaper()
            VStack(alignment: .leading, spacing: 10) {
                JadeSectionHeader(
                    headerTitle,
                    showsRule: true
                )

                ForEach(icons) { icon in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: ".\(icon.rawValue)")
                                .font(.system(size: 12, weight: .semibold).monospaced())
                            Text(icon.displayName)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(JadePalette.secondaryInk)
                            Text(icon.motionKind.rawValue)
                                .font(.system(size: 9.5).monospaced())
                                .foregroundStyle(JadePalette.muted)
                        }
                        .frame(width: 126, alignment: .leading)

                        // Light multi-size strip
                        HStack(alignment: .bottom, spacing: 8) {
                            ForEach(sizes, id: \.self) { sz in
                                JadeIcon(name: icon, size: sz, style: .duoJade, useSemanticMaterial: true)
                                    .environment(\.jadeIconPreviewProgress, 0.0)
                                    .environment(\.jadeIconPreviewAnimated, false)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .jadeSurface(.inset, radius: 11)

                        // Dark multi-size + Active luminescence preview
                        HStack(alignment: .bottom, spacing: 8) {
                            JadeIcon(name: icon, size: 24, style: .duoJade, useSemanticMaterial: true)
                                .environment(\.jadeIconPreviewProgress, 0.0)
                                .environment(\.jadeIconPreviewAnimated, false)
                            JadeIcon(name: icon, size: 36, style: .duoJade, useSemanticMaterial: true, active: true)
                                .environment(\.jadeIconPreviewProgress, 0.0)
                                .environment(\.jadeIconPreviewAnimated, false)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color(red: 0.09, green: 0.12, blue: 0.11))
                        )
                        .environment(\.colorScheme, .dark)

                        // Keylines + Bounds diagnostic overlay
                        JadeIcon(name: icon, size: 52, style: .duoJade, useSemanticMaterial: true)
                            .environment(\.jadeIconPreviewProgress, 0.0)
                            .environment(\.jadeIconPreviewAnimated, false)
                            .environment(\.jadeIconDiagnostics, .all)
                            .padding(6)
                            .jadeSurface(.inset, radius: 11)

                        // 5-frame motion strip
                        HStack(spacing: 6) {
                            ForEach(motionStops, id: \.0) { label, linearU in
                                VStack(spacing: 2) {
                                    JadeIcon(name: icon, size: 34, style: .relief, useSemanticMaterial: true)
                                        .environment(\.jadeIconPreviewProgress, JadeIconGeo.rease(linearU))
                                        .environment(\.jadeIconPreviewAnimated, false)
                                    Text(label)
                                        .font(.system(size: 8.5, weight: .medium).monospacedDigit())
                                        .foregroundStyle(JadePalette.muted)
                                }
                                .frame(width: 46)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .jadeSurface(.inset, radius: 11)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .jadeSurface(.card, radius: 15)
                }
            }
            .padding(16)
            .jadeSurface(.shell, radius: 22)
            .padding(12)
        }
        .foregroundStyle(JadePalette.ink)
    }
}
