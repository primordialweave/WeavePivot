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
    private func render(filigree: Bool, opaque: Bool) throws -> NSBitmapImageRep {
        var appearance = AppearancePreferences.defaults
        appearance.showsFiligree = filigree

        let renderer = ImageRenderer(content: Color.clear
            .frame(width: 132, height: 84)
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
