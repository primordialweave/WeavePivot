import AppKit
import SwiftUI
import WeaveDesignSystem
import WeavePluginKit
import XCTest

@MainActor
final class JadeSearchCapsuleVisualTests: XCTestCase {
    func testObsidianSearchCapsuleRestStateIsNeutralAndFocusIlluminatesFineGoldRim() throws {
        for height: CGFloat in [35, 38] {
            for opaque in [false, true] {
                let unfocused = try renderSearch(
                    height: height,
                    focused: false,
                    showsFiligree: true,
                    opaque: opaque,
                    accentMaterial: .obsidianGold
                )
                let focused = try renderSearch(
                    height: height,
                    focused: true,
                    showsFiligree: true,
                    opaque: opaque,
                    accentMaterial: .obsidianGold
                )
                XCTAssertEqual(unfocused.pixelsHigh, Int(height * 2))
                XCTAssertEqual(focused.pixelsHigh, Int(height * 2))

                // Resting search capsule stays calm and un-gilded (does not compete with primary Play CTA).
                let restingRim = try pixel(in: unfocused, y: 1)
                XCTAssertLessThan(
                    restingRim.redComponent - restingRim.blueComponent,
                    0.08,
                    "Unfocused search capsule must stay neutral without gold rim (height: \(height), opaque: \(opaque))"
                )

                // Focused search capsule illuminates with refined fine-gold rim.
                let focusedRim = try pixel(in: focused, y: 1)
                XCTAssertGreaterThan(focusedRim.redComponent, 0.55)
                XCTAssertGreaterThan(focusedRim.redComponent, focusedRim.greenComponent + 0.04)
                XCTAssertGreaterThan(focusedRim.greenComponent, focusedRim.blueComponent + 0.10)
            }
        }
    }

    func testObsidianSearchCapsuleOmitsInnerDoubleFrameFiligreeAndFollowsCustomAccent() throws {
        let withFiligree = try renderSearch(height: 35, focused: false, showsFiligree: true, opaque: true, accentMaterial: .obsidianGold)
        let plain = try renderSearch(height: 35, focused: false, showsFiligree: false, opaque: true, accentMaterial: .obsidianGold)
        let ornament = try pixel(in: withFiligree, y: 5)
        let inset = try pixel(in: plain, y: 5)
        XCTAssertLessThan(abs(ornament.redComponent - inset.redComponent), 0.03)

        // When rimPalette == .followAccent injects a custom JadeMaterial, focus rim honors that accent.
        let blueFocused = try renderSearch(height: 35, focused: true, showsFiligree: false, opaque: true, accentMaterial: .blueWater)
        let rim = try pixel(in: blueFocused, y: 1)
        XCTAssertGreaterThan(rim.blueComponent, rim.redComponent + 0.15)
    }

    private func renderSearch(
        height: CGFloat,
        focused: Bool,
        showsFiligree: Bool,
        opaque: Bool,
        accentMaterial: JadeMaterial
    ) throws -> NSBitmapImageRep {
        let specimen = JadeSearchCapsule(hasQuery: false, focused: focused, clearLabel: "Clear", clear: {}) {
            Color.clear.frame(maxWidth: .infinity)
        }
        .frame(width: 240, height: height)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.jadeAccentMaterial, accentMaterial)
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
