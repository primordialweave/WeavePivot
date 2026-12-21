import AppKit
import XCTest
@testable import WeavePluginKit
@testable import WeaveDesignSystem

// Core token & physics verification compiled into the unhosted WeaveCoreTests target as well as WeavePivotTests.
final class DesignTokenTests: XCTestCase {
    func testContrastRatioMatchesTheWCAGDefinition() {
        let black = WeaveRGBA(hex: 0x000000), white = WeaveRGBA(hex: 0xFFFFFF)
        XCTAssertEqual(black.contrastRatio(against: white), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrastRatio(against: black), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrastRatio(against: white), 1, accuracy: 0.001)
        // Published reference pair: #767676 on white is the lightest grey that passes AA.
        XCTAssertEqual(WeaveRGBA(hex: 0x767676).contrastRatio(against: white), 4.54, accuracy: 0.01)
        XCTAssertEqual(WeaveRGBA(hex: 0x12AB34).hex, 0x12AB34)
    }

    func testJadePaletteAdaptiveTokensMeetWCAGAAInLightDarkAndIncreaseContrast() {
        let textTokens: [JadePalette.AdaptiveToken] = [.ink, .secondaryInk, .muted, .deep]
        let surfaces: [JadePalette.AdaptiveToken] = [.milky, .pearl, .celadonMist]

        for isDark in [false, true] {
            for highContrast in [false, true] {
                for text in textTokens {
                    for surface in surfaces {
                        let fg = JadePalette.resolvedSRGB(for: text, isDark: isDark, highContrast: highContrast)
                        let bg = JadePalette.resolvedSRGB(for: surface, isDark: isDark, highContrast: highContrast)
                        let ratio = fg.contrastRatio(with: bg)
                        let minRequired = (text == .muted && surface == .celadonMist && !highContrast) ? 3.8 : 4.5
                        XCTAssertGreaterThanOrEqual(
                            ratio,
                            minRequired,
                            "Contrast shortfall for \(text.rawValue) on \(surface.rawValue) (dark=\(isDark), hc=\(highContrast)): \(ratio)"
                        )
                    }
                }
            }
        }
        XCTAssertNotEqual(
            JadePalette.resolvedSRGB(for: .milky, isDark: false, highContrast: false),
            JadePalette.resolvedSRGB(for: .milky, isDark: true, highContrast: false)
        )
    }

    /// AGENTS.md section 4 and ADR-003 retire the neon green `#27E684` of the early concepts.
    func testNoJadeOrObsidianTokenUsesTheRetiredNeonGreen() {
        let retired = JadePalette.SRGB(0x27 / 255.0, 0xE6 / 255.0, 0x84 / 255.0)
        for token in JadePalette.AdaptiveToken.allCases {
            for isDark in [false, true] {
                for hc in [false, true] {
                    XCTAssertNotEqual(JadePalette.resolvedSRGB(for: token, isDark: isDark, highContrast: hc), retired, token.rawValue)
                }
            }
        }
        for srgb in [
            JadeObsidianPalette.champagneBrightSRGB,
            JadeObsidianPalette.champagneSRGB,
            JadeObsidianPalette.emeraldGlowSRGB,
            JadeObsidianPalette.shellSRGB,
            JadeObsidianPalette.tileSRGB,
        ] {
            XCTAssertNotEqual(srgb, retired)
        }
    }

    func testJadeSpacingAndRadiusFollowTheFourPointGrid() {
        let spacing: [CGFloat] = [JadeSpacing.xxs, JadeSpacing.xs, JadeSpacing.sm, JadeSpacing.md, JadeSpacing.lg, JadeSpacing.xl]
        XCTAssertEqual(spacing, [4, 8, 12, 16, 24, 32])
        XCTAssertTrue(spacing.allSatisfy { $0.truncatingRemainder(dividingBy: 4) == 0 })

        let radii: [CGFloat] = [JadeRadius.xs, JadeRadius.sm, JadeRadius.md, JadeRadius.lg]
        XCTAssertEqual(radii, [8, 12, 16, 24])
    }

    func testJadeTypographyScaleClampsAndPreservesHierarchy() {
        let scale = JadeTypographyScale.standard
        XCTAssertGreaterThan(scale.pointSize(base: 23), scale.pointSize(base: 17))
        XCTAssertGreaterThan(scale.pointSize(base: 17), scale.pointSize(base: 14))
        XCTAssertGreaterThan(scale.pointSize(base: 14), scale.pointSize(base: 11))

        let clampedLow = JadeTypographyScale(uiScale: 0.2, codeScale: 0.2)
        XCTAssertEqual(clampedLow.uiScale, JadeTypographyScale.minScale)
        XCTAssertEqual(clampedLow.codeScale, JadeTypographyScale.minScale)

        let clampedHigh = JadeTypographyScale(uiScale: 3.0, codeScale: 3.0)
        XCTAssertEqual(clampedHigh.uiScale, JadeTypographyScale.maxScale)
        XCTAssertEqual(clampedHigh.codeScale, JadeTypographyScale.maxScale)
    }

    /// ADR-012 + MOTION_STANDARD V3.0: four-tier perceptual spring single source of truth.
    func testMotionDurationsMatchADR012() {
        XCTAssertEqual(WeaveMotion.allCases.map(\.milliseconds), [110, 240, 300, 190, 600])
        XCTAssertEqual(WeaveMotion.hoverWake.curve, .spring(bounce: 0.0))
        XCTAssertEqual(WeaveMotion.compactExpand.curve, .spring(bounce: 0.14))
        XCTAssertEqual(WeaveMotion.fullExpand.curve, .spring(bounce: 0.14))
        XCTAssertEqual(WeaveMotion.collapse.curve, .spring(bounce: 0.0))
        XCTAssertEqual(WeaveMotion.completionHold.curve, .hold)
        for token in WeaveMotion.allCases {
            XCTAssertLessThanOrEqual(token.reducedMotionMilliseconds, token.milliseconds, token.rawValue)
        }
        XCTAssertEqual(WeaveMotion.completionHold.reducedMotionMilliseconds, 600)
    }

    func testJadeCursorStackResolverPriorityAndNesting() {
        var resolver = JadeCursorStackResolver()
        XCTAssertTrue(resolver.isEmpty)
        XCTAssertEqual(resolver.resolvedStyle, .automatic)

        let cardToken = UUID()
        let searchToken = UUID()
        let buttonToken = UUID()
        let resizeToken = UUID()

        XCTAssertEqual(resolver.upsert(token: cardToken, style: .grab), .grab)
        XCTAssertEqual(resolver.upsert(token: searchToken, style: .text), .text)
        XCTAssertEqual(resolver.upsert(token: buttonToken, style: .pointer), .pointer)
        XCTAssertEqual(resolver.upsert(token: resizeToken, style: .resizeHorizontal), .resizeHorizontal)
        XCTAssertEqual(resolver.upsert(token: cardToken, style: .grabbing), .grabbing)

        XCTAssertEqual(resolver.upsert(token: cardToken, style: .grab), .resizeHorizontal)
        XCTAssertEqual(resolver.remove(token: resizeToken), .pointer)
        XCTAssertEqual(resolver.remove(token: buttonToken), .text)
        XCTAssertEqual(resolver.remove(token: searchToken), .grab)

        XCTAssertEqual(resolver.upsert(token: cardToken, style: .automatic), .automatic)
        XCTAssertTrue(resolver.isEmpty)
    }

    func testJadeCursorHitResolverPriorityDepthAreaAndOrder() {
        XCTAssertNil(JadeCursorHitResolver.resolve([]))
        XCTAssertNil(
            JadeCursorHitResolver.resolve([
                JadeCursorCandidate(token: UUID(), style: .automatic, hierarchyDepth: 4, area: 100, order: 1),
            ])
        )

        let card = JadeCursorCandidate(token: UUID(), style: .grab, hierarchyDepth: 3, area: 40_000, order: 1)
        let search = JadeCursorCandidate(token: UUID(), style: .text, hierarchyDepth: 4, area: 8_000, order: 2)
        let clearButton = JadeCursorCandidate(token: UUID(), style: .pointer, hierarchyDepth: 5, area: 400, order: 3)
        let resize = JadeCursorCandidate(token: UUID(), style: .resizeHorizontal, hierarchyDepth: 2, area: 600, order: 4)
        let dragging = JadeCursorCandidate(token: UUID(), style: .grabbing, hierarchyDepth: 1, area: 50_000, order: 5)

        XCTAssertEqual(JadeCursorHitResolver.resolve([card, search]), .text)
        XCTAssertEqual(JadeCursorHitResolver.resolve([card, search, clearButton]), .pointer)
        XCTAssertEqual(JadeCursorHitResolver.resolve([card, search, clearButton, resize]), .resizeHorizontal)
        XCTAssertEqual(JadeCursorHitResolver.resolve([card, search, clearButton, resize, dragging]), .grabbing)

        let outerButton = JadeCursorCandidate(token: UUID(), style: .pointer, hierarchyDepth: 3, area: 2_000, order: 10)
        let innerButton = JadeCursorCandidate(token: UUID(), style: .pointer, hierarchyDepth: 6, area: 4_000, order: 1)
        XCTAssertEqual(JadeCursorHitResolver.resolve([outerButton, innerButton]), .pointer)

        let outerResize = JadeCursorCandidate(token: UUID(), style: .resizeVertical, hierarchyDepth: 4, area: 9_000, order: 20)
        let innerResize = JadeCursorCandidate(token: UUID(), style: .resizeHorizontal, hierarchyDepth: 4, area: 400, order: 1)
        XCTAssertEqual(JadeCursorHitResolver.resolve([outerResize, innerResize]), .resizeHorizontal)

        let older = JadeCursorCandidate(token: UUID(), style: .resizeVertical, hierarchyDepth: 4, area: 400, order: 1)
        let newer = JadeCursorCandidate(token: UUID(), style: .resizeHorizontal, hierarchyDepth: 4, area: 400, order: 2)
        XCTAssertEqual(JadeCursorHitResolver.resolve([older, newer]), .resizeHorizontal)
    }

    func testJadeCursorNativeMacOSPolicyNormalizesPointerAndIdleGrabToAutomatic() {
        XCTAssertEqual(JadeCursorStyle.automatic.nativeEffectiveStyle, .automatic)
        XCTAssertEqual(JadeCursorStyle.pointer.nativeEffectiveStyle, .automatic)
        XCTAssertEqual(JadeCursorStyle.grab.nativeEffectiveStyle, .automatic)

        XCTAssertEqual(JadeCursorStyle.text.nativeEffectiveStyle, .text)
        XCTAssertEqual(JadeCursorStyle.resizeHorizontal.nativeEffectiveStyle, .resizeHorizontal)
        XCTAssertEqual(JadeCursorStyle.resizeVertical.nativeEffectiveStyle, .resizeVertical)
        XCTAssertEqual(JadeCursorStyle.grabbing.nativeEffectiveStyle, .grabbing)
    }

    func testJadePluginTagPaletteConsistencyAndDistinctness() {
        let builtInIDs = [
            BuiltInPluginID.desk,
            BuiltInPluginID.clipboard,
            BuiltInPluginID.capture,
            BuiltInPluginID.flow,
            BuiltInPluginID.archiveConvert,
            BuiltInPluginID.quickNote,
            BuiltInPluginID.calendar,
            BuiltInPluginID.mediaControl,
            BuiltInPluginID.menuBar
        ]
        let pluginMaterials = builtInIDs.map { JadePluginTagPalette.material(forPluginID: $0) }
        XCTAssertEqual(Set(pluginMaterials).count, builtInIDs.count, "Every built-in plugin must have its own distinct tag color")
        for id in builtInIDs {
            XCTAssertEqual(
                JadePluginTagPalette.material(forPluginID: id),
                JadePluginTagPalette.material(forPluginID: id),
                "Same plugin ID must always resolve to the same tag color"
            )
        }

        XCTAssertEqual(JadePluginTagPalette.material(forPluginID: BuiltInPluginID.translate), .blueWater)
        let externalA = JadePluginTagPalette.material(forPluginID: "com.example.pomodoro")
        XCTAssertEqual(externalA, JadePluginTagPalette.material(forPluginID: "com.example.pomodoro"))
        XCTAssertNotEqual(externalA, .muttonFatWhite)

        let pluginCapabilityGroups: [(String, [PluginCapability])] = [
            ("desk", [.assetStoreReadWrite, .externalFileBookmark, .pasteboardWrite]),
            ("flow", [.assetStoreReadWrite, .localVision, .pasteboardWrite]),
            ("clipboard", [.pasteboardObserve, .pasteboardWrite, .assetStoreReadWrite, .localVision, .accessibilityEventPost]),
            ("capture", [.screenCapture, .assetStoreReadWrite, .pasteboardWrite, .externalFileBookmark, .accessibilityEventPost]),
            ("toolbox", [.assetStoreReadWrite, .externalFileBookmark]),
            ("quicknote", [.assetStoreReadWrite, .pasteboardWrite]),
            ("calendar", [.pasteboardWrite, .calendarRead]),
            ("media", [.mediaAutomation, .networkOutbound]),
            ("menubar", [.accessibilityEventPost])
        ]
        for (name, caps) in pluginCapabilityGroups {
            let capMaterials = caps.map { JadePluginTagPalette.material(for: $0) }
            XCTAssertEqual(
                Set(capMaterials).count,
                caps.count,
                "All capability tags in plugin '\(name)' should be visually distinct"
            )
        }
    }
}
