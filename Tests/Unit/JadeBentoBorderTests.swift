import AppKit
import SwiftUI
import XCTest
@testable import WeaveDesignSystem
import WeavePluginKit

final class JadeBentoBorderTests: XCTestCase {
    @MainActor
    func testRestingObsidianBentoCardAvoidsGoldDoubleFrameAndSeparatesByLuminance() throws {
        let shellLuminance = JadeObsidianPalette.shellSRGB.relativeLuminance
        let tileLuminance = JadeObsidianPalette.tileSRGB.relativeLuminance
        XCTAssertGreaterThan(
            tileLuminance,
            shellLuminance * 1.8,
            "Smoked Ink-Jade Bento tiles must separate cleanly from the shell by luminance without gold borders"
        )

        for opaque in [false, true] {
            let plain = try render(filigree: false, opaque: opaque, selected: false)
            let filigreeOn = try render(filigree: true, opaque: opaque, selected: false)
            let midX = plain.pixelsWide / 2
            let midY = plain.pixelsHigh / 2
            let edgeBands: [(String, (Int, Int) -> (x: Int, y: Int))] = [
                ("left", { depth, offset in (depth, midY + offset) }),
                ("right", { depth, offset in (plain.pixelsWide - 1 - depth, midY + offset) }),
                ("top", { depth, offset in (midX + offset, depth) }),
                ("bottom", { depth, offset in (midX + offset, plain.pixelsHigh - 1 - depth) }),
            ]

            for (edge, point) in edgeBands {
                for offset in -4...4 {
                    for depth in 0..<4 {
                        let pixel = point(depth, offset)
                        let c = try color(in: plain, x: pixel.x, y: pixel.y)
                        XCTAssertLessThan(
                            c.redComponent - c.blueComponent,
                            0.08,
                            "Resting \(edge) edge must stay neutral without gold outline (opaque: \(opaque))"
                        )
                    }
                }
            }

            // Bento cards never add double-frame corner filigree even when global `showsFiligree` is enabled.
            var maxFiligreeDelta: CGFloat = 0
            for y in 8..<28 {
                for x in 8..<28 {
                    let base = try color(in: plain, x: x, y: y)
                    let withToggle = try color(in: filigreeOn, x: x, y: y)
                    maxFiligreeDelta = max(maxFiligreeDelta, abs(withToggle.redComponent - base.redComponent))
                }
            }
            XCTAssertLessThan(maxFiligreeDelta, 0.03, "Bento cards should not draw inner double-frame corner filigree")
        }
    }

    @MainActor
    func testSelectedObsidianBentoCardHighlightsWithFineGoldRim() throws {
        let selected = try render(filigree: false, opaque: true, selected: true)
        let midX = selected.pixelsWide / 2
        let samples = try (0..<4).map { depth in
            try color(in: selected, x: midX, y: depth)
        }
        let strongest = try XCTUnwrap(samples.max { $0.redComponent < $1.redComponent })
        XCTAssertGreaterThan(strongest.redComponent, 0.50)
        XCTAssertGreaterThan(strongest.redComponent - strongest.blueComponent, 0.16)
    }

    @MainActor
    func testExpandedShellRendersBottomFineGoldLipCleanSideWallsAndOptionalCornerFiligree() throws {
        // 1. `JadeAssetTitlePlaque` under `.obsidianGold` continues to honor `showsFiligree`.
        func renderPlaque(filigree: Bool) throws -> NSBitmapImageRep {
            var appearance = AppearancePreferences.defaults
            appearance.showsFiligree = filigree
            let view = JadeAssetTitlePlaque(title: "织枢铭牌", size: .standard)
                .frame(width: 140, height: 34)
                .background(Color.black)
                .environment(\.jadeAppearance, appearance)
                .environment(\.jadeSurfacePalette, .obsidianGold)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        }
        let plaquePlain = try renderPlaque(filigree: false)
        let plaqueDecorated = try renderPlaque(filigree: true)
        var plaqueDelta: CGFloat = 0
        let plaqueMidX = plaqueDecorated.pixelsWide / 2
        for py in 3...10 {
            let base = try color(in: plaquePlain, x: plaqueMidX, y: py)
            let decorated = try color(in: plaqueDecorated, x: plaqueMidX, y: py)
            plaqueDelta = max(plaqueDelta, abs(decorated.redComponent - base.redComponent))
        }
        XCTAssertGreaterThan(plaqueDelta, 0.10, "Expected Obsidian JadeAssetTitlePlaque to honor showsFiligree with weave knot")

        // 2. Expanded `IslandObsidianSurface` renders bottom fine-gold lip, keeps vertical walls free of gold glow,
        //    hides the lip under `.pureObsidian`, and renders subtle bottom-corner filigree when `showsFiligree == true`.
        func renderExpandedShell(style: IslandSurfaceStyle, filigree: Bool) throws -> NSBitmapImageRep {
            let shape = NotchIslandShape(
                midX: 240,
                width: 440,
                height: 240,
                earRadius: 12,
                bottomRadius: 24,
                isNotchFused: true
            )
            let view = IslandObsidianSurface(
                shape: shape,
                safeAreaTop: 32,
                canvasHeight: 260,
                showSheen: true,
                surfaceStyle: style,
                showsFiligree: filigree,
                showDormantGoldRim: true,
                reduceMotion: true,
                reduceTransparency: false
            )
            .frame(width: 480, height: 260, alignment: .topLeading)
            .background(Color.black)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
        }

        let shellPlain = try renderExpandedShell(style: .obsidianGlass, filigree: false)
        let shellDecorated = try renderExpandedShell(style: .obsidianGlass, filigree: true)
        let pureObsidian = try renderExpandedShell(style: .pureObsidian, filigree: false)
        let gildedLustre = try renderExpandedShell(style: .celadonLustre, filigree: false)

        // Seamless `#000000` top-collar fade + distinct 3-persona temperature separation (zero muddy green cast).
        let centerX = 480
        let collarPixel = try color(in: shellPlain, x: centerX, y: 40)
        let postCollarPixel = try color(in: shellPlain, x: centerX, y: 70)
        let obsidianLowerPixel = try color(in: shellPlain, x: centerX, y: 432)
        let pureMidPixel = try color(in: pureObsidian, x: centerX, y: 190)
        let gildedLowerPixel = try color(in: gildedLustre, x: centerX, y: 432)

        XCTAssertLessThan(collarPixel.redComponent + collarPixel.greenComponent + collarPixel.blueComponent, 0.02, "Expected pure #000000 notch collar")
        XCTAssertLessThan(
            (postCollarPixel.redComponent + postCollarPixel.greenComponent + postCollarPixel.blueComponent) / 3.0,
            0.03,
            "Expected seamless top-black gradient transition immediately below safeAreaTop with zero hard cut line"
        )
        XCTAssertGreaterThan(obsidianLowerPixel.blueComponent, obsidianLowerPixel.redComponent + 0.02, "Expected obsidianGlass lower body to lean clean cool sapphire-slate (zero green cast)")
        XCTAssertGreaterThan(gildedLowerPixel.greenComponent, gildedLowerPixel.redComponent + 0.04, "Expected celadonLustre lower body to lean luminous celadon jade distinct from obsidianGlass")
        XCTAssertGreaterThan(gildedLowerPixel.greenComponent, gildedLowerPixel.blueComponent, "Expected celadonLustre lower body to retain celadon green balance over sapphire blue")
        XCTAssertLessThan(pureMidPixel.redComponent + pureMidPixel.greenComponent + pureMidPixel.blueComponent, 0.05, "Expected pureObsidian stealth body to stay near-black through mid-height")

        // Bottom center lip (`x = 240 pt -> px = 480`, `y = 237...240 pt -> py = 474...481`) shows fine gold.
        var maxBottomWarmth: CGFloat = 0
        for py in 474...482 {
            let c = try color(in: shellPlain, x: centerX, y: py)
            maxBottomWarmth = max(maxBottomWarmth, c.redComponent - c.blueComponent)
        }
        XCTAssertGreaterThan(maxBottomWarmth, 0.18, "Expected expanded obsidianGlass shell to render fine-gold bottom lip")

        // Pure Obsidian stealth persona suppresses the expanded bottom gold lip.
        var pureBottomWarmth: CGFloat = 0
        for py in 474...482 {
            let c = try color(in: pureObsidian, x: centerX, y: py)
            pureBottomWarmth = max(pureBottomWarmth, c.redComponent - c.blueComponent)
        }
        XCTAssertLessThan(pureBottomWarmth, 0.06, "Expected pureObsidian expanded shell to omit bottom gold lip")

        // Left vertical mid-wall (`x = 20 pt -> px = 40`, `y = 120 pt -> py = 240`) has NO warm gold perimeter glow.
        var maxSideWarmth: CGFloat = 0
        for px in 36...44 {
            let c = try color(in: shellPlain, x: px, y: 240)
            maxSideWarmth = max(maxSideWarmth, c.redComponent - c.blueComponent)
        }
        XCTAssertLessThan(maxSideWarmth, 0.08, "Expected expanded shell vertical sides to stay free of gold perimeter glow")

        // Bottom-left corner (`x = 24..46 pt -> px = 48..92`, `y = 216..235 pt -> py = 432..470`) reflects `showsFiligree`.
        var shellCornerDelta: CGFloat = 0
        for py in 432..<470 {
            for px in 48..<92 {
                let base = try color(in: shellPlain, x: px, y: py)
                let decorated = try color(in: shellDecorated, x: px, y: py)
                shellCornerDelta = max(shellCornerDelta, decorated.redComponent - base.redComponent)
            }
        }
        XCTAssertGreaterThan(shellCornerDelta, 0.06, "Expected expanded IslandObsidianSurface to render restrained bottom-corner filigree")
    }

    @MainActor
    private func render(
        width: CGFloat = 132,
        height: CGFloat = 84,
        filigree: Bool,
        opaque: Bool,
        selected: Bool = false
    ) throws -> NSBitmapImageRep {
        var appearance = AppearancePreferences.defaults
        appearance.showsFiligree = filigree

        let renderer = ImageRenderer(content: Color.clear
            .frame(width: width, height: height)
            .jadeSurface(.inset, radius: 14, selected: selected, allowsCompactFiligree: true)
            .background(Color.black)
            .environment(\.jadeAppearance, appearance)
            .environment(\.jadeSurfacePalette, .obsidianGold)
            .environment(\.jadeAccentMaterial, .obsidianGold)
            .environment(\.colorScheme, .dark)
            .environment(\.jadeForceOpaqueFallback, opaque))
        renderer.scale = 2

        return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
    }

    private func color(in bitmap: NSBitmapImageRep, x: Int, y: Int) throws -> NSColor {
        try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
    }
}
