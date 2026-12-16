import AppKit
import SwiftUI
import XCTest
@testable import WeaveDesignSystem
import WeavePluginKit

final class JadeBentoBorderTests: XCTestCase {
    @MainActor
    func testCompactBlackGoldInsetKeepsVisibleGoldRimWithFiligreeOff() throws {
        for opaque in [false, true] {
            let bitmap = try render(filigree: false, opaque: opaque)
            let midX = bitmap.pixelsWide / 2
            let midY = bitmap.pixelsHigh / 2
            let center = try color(in: bitmap, x: midX, y: midY)
            let edgeBands: [(String, (Int, Int) -> (x: Int, y: Int))] = [
                ("left", { depth, offset in (depth, midY + offset) }),
                ("right", { depth, offset in (bitmap.pixelsWide - 1 - depth, midY + offset) }),
                ("top", { depth, offset in (midX + offset, depth) }),
                ("bottom", { depth, offset in (midX + offset, bitmap.pixelsHigh - 1 - depth) }),
            ]

            // A 1.2 pt stroke spans more than two 2× pixels. Sample the strongest ink across
            // the four-pixel band so fractional edge coverage does not drive the assertion.
            for (edge, point) in edgeBands {
                let samples = try (-4...4).flatMap { offset in
                    try (0..<4).map { depth in
                        let pixel = point(depth, offset)
                        return try color(in: bitmap, x: pixel.x, y: pixel.y)
                    }
                }
                let rim = try XCTUnwrap(samples.max { $0.redComponent < $1.redComponent })
                let context = "\(edge) rim (opaque fallback: \(opaque))"
                XCTAssertGreaterThan(rim.redComponent - center.redComponent, 0.20, context)
                XCTAssertGreaterThan(rim.redComponent - rim.blueComponent, 0.11, context)
            }
        }
    }

    @MainActor
    func testCompactBlackGoldInsetAddsCornerFiligreeWhenEnabled() throws {
        let unornamented = try render(filigree: false, opaque: false)
        let ornamented = try render(filigree: true, opaque: false)
        var strongestCornerChange: CGFloat = 0

        for y in 8..<28 {
            for x in 8..<28 {
                let base = try color(in: unornamented, x: x, y: y)
                let decorated = try color(in: ornamented, x: x, y: y)
                strongestCornerChange = max(strongestCornerChange, decorated.redComponent - base.redComponent)
            }
        }

        XCTAssertGreaterThan(strongestCornerChange, 0.18)
    }

    @MainActor
    func testWideObsidianBentoInsetRendersCenteredWeaveKnotAndTitlePlaqueAndShellHonorFiligree() throws {
        // 1. Wide 2×1 Obsidian Gold Bento tile (`306 × 100`) renders centered Song-dynasty `盘长织结印`.
        let widePlain = try render(width: 306, height: 100, filigree: false, opaque: false)
        let wideDecorated = try render(width: 306, height: 100, filigree: true, opaque: false)
        let knotX = wideDecorated.pixelsWide / 2
        var knotDelta: CGFloat = 0
        for py in 4...11 {
            let base = try color(in: widePlain, x: knotX, y: py)
            let decorated = try color(in: wideDecorated, x: knotX, y: py)
            knotDelta = max(knotDelta, decorated.redComponent - base.redComponent)
        }
        XCTAssertGreaterThan(knotDelta, 0.14, "Expected wide Obsidian Bento tile to render centered top weave knot")

        // 2. `JadeAssetTitlePlaque` under `.obsidianGold` responds to `showsFiligree` identically to Celadon.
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
        XCTAssertGreaterThan(plaqueDelta, 0.12, "Expected Obsidian JadeAssetTitlePlaque to honor showsFiligree with weave knot")

        // 3. Expanded `IslandObsidianSurface` renders bottom-corner Song-dynasty filigree when `showsFiligree == true`.
        func renderExpandedShell(filigree: Bool) throws -> NSBitmapImageRep {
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
                surfaceStyle: .obsidianGlass,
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
        let shellPlain = try renderExpandedShell(filigree: false)
        let shellDecorated = try renderExpandedShell(filigree: true)
        var shellCornerDelta: CGFloat = 0
        // Bottom-left corner of bodyBox (x = 20..52 pt -> px = 40..104, y = 212..238 pt -> px = 424..476)
        for py in 432..<470 {
            for px in 48..<92 {
                let base = try color(in: shellPlain, x: px, y: py)
                let decorated = try color(in: shellDecorated, x: px, y: py)
                shellCornerDelta = max(shellCornerDelta, decorated.redComponent - base.redComponent)
            }
        }
        XCTAssertGreaterThan(shellCornerDelta, 0.10, "Expected expanded IslandObsidianSurface to render bottom-corner filigree")
    }

    @MainActor
    private func render(width: CGFloat = 132, height: CGFloat = 84, filigree: Bool, opaque: Bool) throws -> NSBitmapImageRep {
        var appearance = AppearancePreferences.defaults
        appearance.showsFiligree = filigree

        let renderer = ImageRenderer(content: Color.clear
            .frame(width: width, height: height)
            .jadeSurface(.inset, radius: 15, allowsCompactFiligree: true)
            .background(Color.black)
            .environment(\.jadeAppearance, appearance)
            .environment(\.jadeSurfacePalette, .obsidianGold)
            .environment(\.jadeAccentMaterial, .celadonJade)
            .environment(\.colorScheme, .dark)
            .environment(\.jadeForceOpaqueFallback, opaque))
        renderer.scale = 2

        return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
    }

    private func color(in bitmap: NSBitmapImageRep, x: Int, y: Int) throws -> NSColor {
        try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
    }
}
