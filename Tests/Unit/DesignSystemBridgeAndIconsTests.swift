import AppKit
import SwiftUI
import XCTest

final class DesignSystemBridgeAndIconsTests: XCTestCase {
    func testTypographyBridgeMatchesTokenSizesAndMonospacedFlag() {
        for token in WeaveTypography.allCases {
            let font = token.nsFont
            let tabular = token.monospacedDigitNSFont
            XCTAssertEqual(Double(font.pointSize), token.metrics.size, accuracy: 0.001, token.rawValue)
            XCTAssertEqual(Double(tabular.pointSize), token.metrics.size, accuracy: 0.001, token.rawValue)
            XCTAssertEqual(Double(token.lineSpacing), token.metrics.lineHeight - token.metrics.size, accuracy: 0.001, token.rawValue)
            XCTAssertGreaterThan(token.lineSpacing, 0, token.rawValue)

            let isFixedPitch = font.fontDescriptor.symbolicTraits.contains(.monoSpace)
            XCTAssertEqual(isFixedPitch, token.metrics.monospaced, token.rawValue)

            // Exercise SwiftUI bridge properties so they compile and construct cleanly.
            _ = token.font
            _ = token.monospacedDigitFont
        }
    }

    func testMotionBridgeHonorsADR012AndReduceMotion() {
        for token in WeaveMotion.allCases {
            XCTAssertEqual(token.durationSeconds, Double(token.milliseconds) / 1000.0, accuracy: 0.0001)
            XCTAssertEqual(token.reducedMotionDurationSeconds, Double(token.reducedMotionMilliseconds) / 1000.0, accuracy: 0.0001)
        }

        // Static hold never creates a SwiftUI Animation curve.
        XCTAssertFalse(WeaveMotion.completionHold.isAnimated(reduceMotion: false))
        XCTAssertFalse(WeaveMotion.completionHold.isAnimated(reduceMotion: true))
        XCTAssertNil(WeaveMotion.completionHold.animation(reduceMotion: false))
        XCTAssertNil(WeaveMotion.completionHold.animation(reduceMotion: true))

        // Hover wake is animated normally, instant (nil) under Reduce Motion (0 ms).
        XCTAssertTrue(WeaveMotion.hoverWake.isAnimated(reduceMotion: false))
        XCTAssertNotNil(WeaveMotion.hoverWake.animation(reduceMotion: false))
        XCTAssertFalse(WeaveMotion.hoverWake.isAnimated(reduceMotion: true))
        XCTAssertNil(WeaveMotion.hoverWake.animation(reduceMotion: true))

        // Expand & collapse produce animations in both modes (linear fade under Reduce Motion).
        for token in [WeaveMotion.compactExpand, .fullExpand, .collapse] {
            XCTAssertNotNil(token.animation(reduceMotion: false), token.rawValue)
            XCTAssertNotNil(token.animation(reduceMotion: true), token.rawValue)
        }
    }

    func testAllThirtySystemIconsExistAsNativeSFSymbols() {
        XCTAssertEqual(WeaveSystemIcon.allCases.count, 30)
        XCTAssertEqual(Set(WeaveSystemIcon.allCases.map(\.rawValue)).count, 30)

        for icon in WeaveSystemIcon.allCases {
            XCTAssertTrue(
                WeaveIcons.systemSymbolExists(icon.preferredSymbolName),
                "Preferred symbol missing on host macOS: \(icon.rawValue) -> \(icon.preferredSymbolName)"
            )
            XCTAssertTrue(
                WeaveIcons.systemSymbolExists(icon.fallbackSymbolName),
                "Fallback symbol missing on host macOS: \(icon.rawValue) -> \(icon.fallbackSymbolName)"
            )
            let image = WeaveIcons.systemNSImage(icon, accessibilityDescription: icon.rawValue)
            XCTAssertNotNil(image, icon.rawValue)
            XCTAssertEqual(image?.isTemplate, true, icon.rawValue)
            _ = WeaveIcons.system(icon)
        }
    }

    func testSymbolResolutionFallbackChain() {
        let preferredHit = WeaveIcons.resolveSystemSymbolName(
            preferred: "custom.preferred",
            fallback: "custom.fallback",
            secondaryFallback: "circle",
            exists: { $0 == "custom.preferred" || $0 == "custom.fallback" }
        )
        XCTAssertEqual(preferredHit, "custom.preferred")

        let fallbackHit = WeaveIcons.resolveSystemSymbolName(
            preferred: "missing.preferred",
            fallback: "custom.fallback",
            secondaryFallback: "circle",
            exists: { $0 == "custom.fallback" }
        )
        XCTAssertEqual(fallbackHit, "custom.fallback")

        let secondaryHit = WeaveIcons.resolveSystemSymbolName(
            preferred: "missing.preferred",
            fallback: "missing.fallback",
            secondaryFallback: "circle",
            exists: { $0 == "circle" }
        )
        XCTAssertEqual(secondaryHit, "circle")
    }

    func testAllEightFeatureIconsResolveSafelyWithFallback() {
        XCTAssertEqual(WeaveFeatureIcon.allCases.count, 8)
        XCTAssertEqual(Set(WeaveFeatureIcon.allCases.map(\.assetName)).count, 8)

        for icon in WeaveFeatureIcon.allCases {
            XCTAssertTrue(icon.assetName.hasPrefix("wp-icon-"), icon.assetName)
            XCTAssertTrue(
                WeaveIcons.systemSymbolExists(icon.fallbackSystemName),
                "Feature fallback symbol missing: \(icon.rawValue) -> \(icon.fallbackSystemName)"
            )
            // Even without Assets.xcassets bundled, featureNSImage resolves cleanly to a template image.
            let image = WeaveIcons.featureNSImage(icon, bundle: .main, accessibilityDescription: icon.rawValue)
            XCTAssertNotNil(image, icon.rawValue)
            XCTAssertEqual(image?.isTemplate, true, icon.rawValue)
            _ = WeaveIcons.feature(icon)
        }
    }
}
