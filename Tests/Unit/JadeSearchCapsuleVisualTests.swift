import AppKit
import SwiftUI
import WeaveDesignSystem
import WeavePluginKit
import XCTest

@MainActor
final class JadeSearchCapsuleVisualTests: XCTestCase {
    func testBlackGoldSearchRimStaysWarmAtBothStageHeightsAndFocusStates() throws {
        for height: CGFloat in [35, 38] {
            for focused in [false, true] {
                let image = try renderSearch(height: height, focused: focused, showsFiligree: true, opaque: true)
                XCTAssertEqual(image.pixelsHigh, Int(height * 2))
                let rim = try pixel(in: image, y: 1)
                XCTAssertGreaterThan(rim.redComponent, 0.55)
                XCTAssertGreaterThan(rim.redComponent, rim.greenComponent + 0.05)
                XCTAssertGreaterThan(rim.greenComponent, rim.blueComponent + 0.10)
            }
        }
    }

    func testCompactGoldSearchMotifRespondsToTheFiligreePreference() throws {
        for opaque in [false, true] {
            let decorated = try renderSearch(height: 35, focused: false, showsFiligree: true, opaque: opaque)
            let plain = try renderSearch(height: 35, focused: false, showsFiligree: false, opaque: opaque)
            // The compact weave knot sits on the inner line at 2.5 points from the edge.
            let ornament = try pixel(in: decorated, y: 5)
            let inset = try pixel(in: plain, y: 5)
            XCTAssertGreaterThan(ornament.redComponent, inset.redComponent + 0.08)
            XCTAssertGreaterThan(ornament.greenComponent, ornament.blueComponent + 0.04)
            // The finial meets the central rim. Measure the uninterrupted gold outline away from it.
            let rimSampleX = decorated.pixelsWide / 4
            XCTAssertEqual(
                try pixel(in: decorated, x: rimSampleX, y: 1).redComponent,
                try pixel(in: plain, x: rimSampleX, y: 1).redComponent,
                accuracy: 0.03
            )
        }
    }

    private func renderSearch(
        height: CGFloat,
        focused: Bool,
        showsFiligree: Bool,
        opaque: Bool
    ) throws -> NSBitmapImageRep {
        let specimen = JadeSearchCapsule(hasQuery: false, focused: focused, clearLabel: "Clear", clear: {}) {
            Color.clear.frame(maxWidth: .infinity)
        }
        .frame(width: 240, height: height)
        .environment(\.colorScheme, .dark)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.jadeAccentMaterial, .imperialEmerald)
        .environment(\.jadeAppearance, AppearancePreferences(showsFiligree: showsFiligree))
        .environment(\.jadeForceOpaqueFallback, opaque)
        let renderer = ImageRenderer(content: specimen)
        renderer.scale = 2
        return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
    }

    private func pixel(in image: NSBitmapImageRep, x: Int? = nil, y: Int) throws -> NSColor {
        try XCTUnwrap(image.colorAt(x: x ?? image.pixelsWide / 2, y: y)?.usingColorSpace(.sRGB))
    }
}
