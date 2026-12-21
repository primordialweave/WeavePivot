import AppKit
import SwiftUI
import XCTest
@testable import WeaveDesignSystem

final class DesignSystemBridgeAndIconsTests: XCTestCase {
    func testJadeTypographyScaleResolvesEveryCanonicalStyle() {
        let scale = JadeTypographyScale.standard
        let fonts: [Font] = [
            scale.brandTitle, scale.brandSubtitle, scale.panelTitle, scale.sectionHeader,
            scale.navItem, scale.navItemSelected, scale.cardTitle, scale.cardTitleProminent,
            scale.body, scale.label, scale.control, scale.controlCompact,
            scale.caption, scale.captionMedium, scale.micro,
            scale.islandCaption, scale.islandCompact, scale.islandCompactDigits, scale.code
        ]
        XCTAssertEqual(fonts.count, 19)
        XCTAssertEqual(scale.pointSize(base: 14), 14, accuracy: 0.001)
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
}
