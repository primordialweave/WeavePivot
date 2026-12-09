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

    /// ADR-012 + MOTION_STANDARD V2.0: perceptual spring single source of truth.
    func testMotionDurationsMatchADR012() {
        XCTAssertEqual(WeaveMotion.allCases.map(\.milliseconds), [150, 240, 300, 200, 600])
        XCTAssertEqual(WeaveMotion.hoverWake.curve, .spring(bounce: 0.08))
        XCTAssertEqual(WeaveMotion.compactExpand.curve, .spring(bounce: 0.18))
        XCTAssertEqual(WeaveMotion.fullExpand.curve, .spring(bounce: 0.16))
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
}
