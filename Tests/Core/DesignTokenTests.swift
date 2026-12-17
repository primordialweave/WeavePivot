import AppKit
import XCTest
@testable import WeavePluginKit
@testable import WeaveDesignSystem

// The token files are compiled into this unhosted unit target as well as the app.
final class DesignTokenTests: XCTestCase {
    private let surfaces: [WeaveColorToken] = [.surfaceCanvas, .surfaceCard, .surfacePanelSubtle]
    private var combinations: [(WeaveAppearance, WeaveContrast)] {
        WeaveAppearance.allCases.flatMap { appearance in WeaveContrast.allCases.map { (appearance, $0) } }
    }

    func testContrastRatioMatchesTheWCAGDefinition() {
        let black = WeaveRGBA(hex: 0x000000), white = WeaveRGBA(hex: 0xFFFFFF)
        XCTAssertEqual(black.contrastRatio(against: white), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrastRatio(against: black), 21, accuracy: 0.001)
        XCTAssertEqual(white.contrastRatio(against: white), 1, accuracy: 0.001)
        // Published reference pair: #767676 on white is the lightest grey that passes AA.
        XCTAssertEqual(WeaveRGBA(hex: 0x767676).contrastRatio(against: white), 4.54, accuracy: 0.01)
        XCTAssertEqual(WeaveRGBA(hex: 0x12AB34).hex, 0x12AB34)
    }

    func testTokenNamesAreUniqueAndFollowTheSpecificationPrefix() {
        let names = WeaveColorToken.allCases.map(\.rawValue)
        XCTAssertEqual(names.count, 18)
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertTrue(names.allSatisfy { $0.hasPrefix("color.") })
    }

    /// ADR-015: the notch collar is pure optical black in every appearance, never translucent.
    func testNotchSurfaceIsOpaqueBlackInEveryAppearance() {
        for (appearance, contrast) in combinations {
            XCTAssertEqual(WeaveColorToken.surfaceNotchPure.value(appearance, contrast: contrast), WeaveRGBA(hex: 0x000000))
        }
    }

    /// AGENTS.md section 4 and ADR-003 retire the neon green of the early concepts.
    func testNoTokenUsesTheRetiredNeonGreen() {
        for token in WeaveColorToken.allCases {
            for (appearance, contrast) in combinations {
                XCTAssertNotEqual(token.value(appearance, contrast: contrast).hex, 0x27E684, token.rawValue)
            }
        }
    }

    func testOnlyTheGlassTintIsTranslucent() {
        for token in WeaveColorToken.allCases {
            for (appearance, contrast) in combinations {
                let alpha = token.value(appearance, contrast: contrast).alpha
                if token == .jadeGlassTint && contrast == .standard {
                    XCTAssertEqual(alpha, appearance == .light ? 0.10 : 0.14)
                } else {
                    XCTAssertEqual(alpha, 1, "\(token.rawValue) \(appearance) \(contrast)")
                }
            }
        }
    }

    func testTokensWithoutAnIncreasedContrastValueKeepTheStandardOne() {
        for token in WeaveColorToken.allCases where token.increasedContrastRule == .sameAsStandard || token.increasedContrastRule == .systemFocusIndicator {
            for appearance in WeaveAppearance.allCases {
                XCTAssertEqual(token.value(appearance, contrast: .increased), token.value(appearance), token.rawValue)
            }
        }
        for appearance in WeaveAppearance.allCases {
            XCTAssertEqual(
                WeaveColorToken.jadeGlassTint.value(appearance, contrast: .increased),
                WeaveColorToken.surfacePanelSubtle.value(appearance, contrast: .increased)
            )
        }
    }

    /// ADR-003 (2026-11-25 ruling): all 48 body-text x surface x appearance/contrast combinations meet WCAG AA (>= 4.5:1).
    func testAllTextTokensMeetWCAGAAOnEverySurfaceInAllAppearances() {
        var shortfalls: [String] = []
        for text in [WeaveColorToken.textPrimary, .textInkAccent, .textSecondary, .jadeDeep] {
            for surface in surfaces {
                for (appearance, contrast) in combinations {
                    let ratio = text.value(appearance, contrast: contrast).contrastRatio(against: surface.value(appearance, contrast: contrast))
                    if ratio < 4.5 {
                        shortfalls.append("\(text.rawValue) on \(surface.rawValue), \(appearance) \(contrast): \(ratio)")
                    }
                }
            }
        }
        XCTAssertTrue(shortfalls.isEmpty, "WCAG AA shortfalls: \(shortfalls)")
    }

    func testSpacingAndRadiusFollowTheFourPointGrid() {
        let spacing = WeaveSpacing.allCases.map(\.rawValue)
        XCTAssertEqual(spacing, [4, 8, 12, 16, 24, 32])
        XCTAssertTrue(spacing.allSatisfy { $0.truncatingRemainder(dividingBy: 4) == 0 })
        XCTAssertEqual(WeaveRadius.allCases.map(\.value), [8, 12, 16, 24])
        let radii = WeaveRadius.allCases.map(\.points)
        XCTAssertEqual(radii.map(\.lowerBound), [8, 12, 16, 24])
        XCTAssertEqual(radii.map(\.upperBound), [8, 12, 16, 24])
    }

    func testReduceTransparencyOnlyDegradesGlassWithoutForcingHighContrast() throws {
        let standardGlass = WeaveColorToken.glassSurfaceFallback(reduceTransparency: false, contrast: .standard)
        XCTAssertEqual(standardGlass.fill, .jadeGlassTint)
        XCTAssertNil(standardGlass.border)

        let reduceOnly = WeaveColorToken.glassSurfaceFallback(reduceTransparency: true, contrast: .standard)
        XCTAssertEqual(reduceOnly.fill, .surfacePanelSubtle)
        XCTAssertEqual(reduceOnly.border, .borderSoft)

        for appearance in WeaveAppearance.allCases {
            let ns = WeaveColorToken.glassFallbackNSColor(appearance, contrast: .standard, reduceTransparency: true)
            let expectedStandard = WeaveColorToken.surfacePanelSubtle.value(appearance, contrast: .standard)
            let highContrast = WeaveColorToken.surfacePanelSubtle.value(appearance, contrast: .increased)
            XCTAssertEqual(try channels(ns), [expectedStandard.red, expectedStandard.green, expectedStandard.blue])
            XCTAssertNotEqual([expectedStandard.red, expectedStandard.green, expectedStandard.blue], [highContrast.red, highContrast.green, highContrast.blue])
        }
    }

    func testTypographyScaleIsOrderedAndLeavesLeading() {
        let scale = WeaveTypography.allCases.filter { $0 != .codeSnippet }.map(\.metrics)
        XCTAssertEqual(scale.map(\.size), [28, 20, 16, 14, 12, 11])
        XCTAssertEqual(scale.map(\.size), scale.map(\.size).sorted(by: >))
        for token in WeaveTypography.allCases {
            XCTAssertGreaterThan(token.metrics.lineHeight, token.metrics.size, token.rawValue)
            XCTAssertEqual(token.metrics.monospaced, token == .codeSnippet)
        }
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

    private func channels(_ color: NSColor?) throws -> [UInt8] {
        let converted = try XCTUnwrap(color?.usingColorSpace(.sRGB))
        return [converted.redComponent, converted.greenComponent, converted.blueComponent].map { UInt8(($0 * 255).rounded()) }
    }

    func testFixedBridgedColorsEqualTheTokenValues() throws {
        for token in WeaveColorToken.allCases {
            for (appearance, contrast) in combinations {
                let color = token.nsColor(appearance, contrast: contrast)
                if contrast == .increased, token.increasedContrastRule == .systemFocusIndicator {
                    XCTAssertEqual(color, NSColor.keyboardFocusIndicatorColor, token.rawValue)
                    continue
                }
                let expected = token.value(appearance, contrast: contrast)
                XCTAssertEqual(try channels(color), [expected.red, expected.green, expected.blue], "\(token.rawValue) \(appearance) \(contrast)")
                XCTAssertEqual(Double(try XCTUnwrap(color.usingColorSpace(.sRGB)).alphaComponent), expected.alpha, accuracy: 0.001, token.rawValue)
            }
        }
    }

    /// The dynamic colour picks light or dark from the appearance it is drawn in, and the contrast
    /// from the system setting, whatever that setting is on the machine running the test.
    func testDynamicBridgedColorFollowsTheDrawingAppearance() throws {
        let contrast: WeaveContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? .increased : .standard
        print("system Increase Contrast during this test: \(contrast)")
        for (name, appearance) in [(NSAppearance.Name.aqua, WeaveAppearance.light), (.darkAqua, .dark)] {
            let drawing = try XCTUnwrap(NSAppearance(named: name))
            for token in WeaveColorToken.allCases {
                var dynamic: NSColor?, fixed: NSColor?
                drawing.performAsCurrentDrawingAppearance {
                    dynamic = token.nsColor.usingColorSpace(.sRGB)
                    fixed = token.nsColor(appearance, contrast: contrast).usingColorSpace(.sRGB)
                }
                XCTAssertEqual(try channels(dynamic), try channels(fixed), "\(token.rawValue) in \(name.rawValue)")
            }
        }
        // The two appearances must differ for at least the surfaces, or the check above proves nothing.
        XCTAssertNotEqual(WeaveColorToken.surfaceCanvas.value(.light), WeaveColorToken.surfaceCanvas.value(.dark))
    }

    func testJadeCursorStackResolverPriorityAndNesting() {
        var resolver = JadeCursorStackResolver()
        XCTAssertTrue(resolver.isEmpty)
        XCTAssertEqual(resolver.resolvedStyle, .automatic)

        let cardToken = UUID()
        let searchToken = UUID()
        let buttonToken = UUID()
        let resizeToken = UUID()

        // Draggable card -> open hand (.grab)
        XCTAssertEqual(resolver.upsert(token: cardToken, style: .grab), .grab)

        // Search input well inside card -> I-beam (.text) outranks .grab
        XCTAssertEqual(resolver.upsert(token: searchToken, style: .text), .text)

        // Inner clickable button (e.g. unpin / clear) -> pointing hand (.pointer) outranks .text and .grab
        XCTAssertEqual(resolver.upsert(token: buttonToken, style: .pointer), .pointer)

        // Split/timeline resize handle outranks .pointer
        XCTAssertEqual(resolver.upsert(token: resizeToken, style: .resizeHorizontal), .resizeHorizontal)

        // Active dragging (.grabbing) outranks everything
        XCTAssertEqual(resolver.upsert(token: cardToken, style: .grabbing), .grabbing)

        // Releasing drag restores highest remaining affordance
        XCTAssertEqual(resolver.upsert(token: cardToken, style: .grab), .resizeHorizontal)
        XCTAssertEqual(resolver.remove(token: resizeToken), .pointer)
        XCTAssertEqual(resolver.remove(token: buttonToken), .text)
        XCTAssertEqual(resolver.remove(token: searchToken), .grab)

        // Updating to .automatic removes the entry cleanly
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

        // 1. Semantic priority beats depth/area/order: clickable button (.pointer) beats draggable card (.grab)
        //    and enclosing search field (.text), while active drag (.grabbing) beats everything.
        let card = JadeCursorCandidate(token: UUID(), style: .grab, hierarchyDepth: 3, area: 40_000, order: 1)
        let search = JadeCursorCandidate(token: UUID(), style: .text, hierarchyDepth: 4, area: 8_000, order: 2)
        let clearButton = JadeCursorCandidate(token: UUID(), style: .pointer, hierarchyDepth: 5, area: 400, order: 3)
        let resize = JadeCursorCandidate(token: UUID(), style: .resizeHorizontal, hierarchyDepth: 2, area: 600, order: 4)
        let dragging = JadeCursorCandidate(token: UUID(), style: .grabbing, hierarchyDepth: 1, area: 50_000, order: 5)

        XCTAssertEqual(JadeCursorHitResolver.resolve([card, search]), .text)
        XCTAssertEqual(JadeCursorHitResolver.resolve([card, search, clearButton]), .pointer)
        XCTAssertEqual(JadeCursorHitResolver.resolve([card, search, clearButton, resize]), .resizeHorizontal)
        XCTAssertEqual(JadeCursorHitResolver.resolve([card, search, clearButton, resize, dragging]), .grabbing)

        // 2. Equal priority: deeper hierarchy depth beats shallower ancestor.
        let outerButton = JadeCursorCandidate(token: UUID(), style: .pointer, hierarchyDepth: 3, area: 2_000, order: 10)
        let innerButton = JadeCursorCandidate(token: UUID(), style: .pointer, hierarchyDepth: 6, area: 4_000, order: 1)
        XCTAssertEqual(JadeCursorHitResolver.resolve([outerButton, innerButton]), .pointer)

        // 3. Equal priority & depth: smaller area beats larger container (flat ZStack nesting).
        let outerResize = JadeCursorCandidate(token: UUID(), style: .resizeVertical, hierarchyDepth: 4, area: 9_000, order: 20)
        let innerResize = JadeCursorCandidate(token: UUID(), style: .resizeHorizontal, hierarchyDepth: 4, area: 400, order: 1)
        XCTAssertEqual(JadeCursorHitResolver.resolve([outerResize, innerResize]), .resizeHorizontal)

        // 4. Equal priority, depth, and area: newer registration order wins deterministically.
        let older = JadeCursorCandidate(token: UUID(), style: .resizeVertical, hierarchyDepth: 4, area: 400, order: 1)
        let newer = JadeCursorCandidate(token: UUID(), style: .resizeHorizontal, hierarchyDepth: 4, area: 400, order: 2)
        XCTAssertEqual(JadeCursorHitResolver.resolve([older, newer]), .resizeHorizontal)
    }

    func testJadeCursorNativeMacOSPolicyNormalizesPointerAndIdleGrabToAutomatic() {
        // Plan A (macOS HIG KISS policy): standard buttons/links/lists and idle draggable surfaces
        // stay on the system arrow (`.automatic`), while genuine interaction affordances survive.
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

        // External plugin IDs must also map deterministically without mutating across calls.
        let externalA = JadePluginTagPalette.material(forPluginID: "com.example.pomodoro")
        XCTAssertEqual(externalA, JadePluginTagPalette.material(forPluginID: "com.example.pomodoro"))
        XCTAssertNotEqual(externalA, .muttonFatWhite)

        // Co-occurring capability tags within each built-in plugin must remain visually distinct,
        // while identical capabilities across plugins always resolve to the same color.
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
