import SwiftUI

extension JadeIconScene {
    /// Master router producing an animated 3-layer Liquid-Glass Jade scene at `progress ∈ [0, 1]`.
    static func forIcon(_ icon: JadeIconName, progress t: CGFloat) -> JadeIconScene {
        let p = min(1, max(0, t))
        if let core = coreScene(icon, t: p) { return core }
        if let content = contentAndSettingsScene(icon, t: p) { return content }
        if let tools = toolsAndEditorScene(icon, t: p) { return tools }
        return JadeIconScene(layers: [])
    }

    // MARK: - Categories A (Core Modules: 12) & B (Toolbar & Actions: 42)

    private static func coreScene(_ icon: JadeIconName, t: CGFloat) -> JadeIconScene? {
        let g = JadeIconGeo.self
        let kr = g.kr
        let cr = g.cr

        switch icon {

        // MARK: Category A — Core Workspace Modules (8)

        case .brand:
            // 四方青玉云结 · Four-fold Song-ruyi woven jade knot + warm satin-gold diamond pivot
            let rot = g.lerp(0, 15, t)
            let spread = g.lerp(5.8, 6.2, t)
            let pivotOuter = g.lerp(3.9, 4.3, t)
            let pivotInner = g.lerp(2.05, 2.25, t)
            let cx: CGFloat = 15.5
            let cy: CGFloat = 12.5

            // Vertical pair (Top + Bottom interlocking ruyi rings) as sculpted back jade
            var verticalPair = Path()
            verticalPair.addPath(g.capsuleRing(cx: cx, cy: cy - spread, w: 9.8, h: 8.8, wall: 2.65))
            verticalPair.addPath(g.capsuleRing(cx: cx, cy: cy + spread, w: 9.8, h: 8.8, wall: 2.65))
            verticalPair = g.transformed(verticalPair, rotateDeg: rot)

            // Horizontal pair (Left + Right interlocking ruyi rings) as translucent front liquid glass
            var horizontalPair = Path()
            horizontalPair.addPath(g.capsuleRing(cx: cx - spread, cy: cy, w: 8.8, h: 9.8, wall: 2.65))
            horizontalPair.addPath(g.capsuleRing(cx: cx + spread, cy: cy, w: 8.8, h: 9.8, wall: 2.65))
            horizontalPair = g.transformed(horizontalPair, rotateDeg: rot)

            // Central hollow warm-gold diamond pivot (`金枢`)
            var goldPivot = g.poly([
                (cx, cy - pivotOuter),
                (cx + pivotOuter, cy),
                (cx, cy + pivotOuter),
                (cx - pivotOuter, cy)
            ], r: 0.45)
            goldPivot.addPath(g.poly([
                (cx, cy - pivotInner),
                (cx + pivotInner, cy),
                (cx, cy + pivotInner),
                (cx - pivotInner, cy)
            ], r: 0.25))
            goldPivot = g.transformed(goldPivot, rotateDeg: g.lerp(0, -15, t))

            return JadeIconScene(layers: [
                .backJade(verticalPair, evenOdd: true),
                .frontGlass(horizontalPair, shadow: true, evenOdd: true),
                .fill(goldPivot, role: .secondaryStone(.amberHoney), evenOdd: true)
            ])

        case .desk:
            // 三叠如意玉案 · Three plump stacked carved jade slabs fanning upward revealing ivory Xuan scroll
            let backY = g.lerp(2.6, 1.3, t)
            let midY = g.lerp(7.9, 7.3, t)
            let frontY = g.lerp(12.2, 13.4, t)
            let backSlab = g.poly([(4.8, backY + 5.1), (15.5, backY), (26.2, backY + 5.1), (15.5, backY + 10.2)], r: 1.9)
            let ivoryScroll = g.poly([(6.8, midY + 3.8), (15.5, midY - 0.5), (24.2, midY + 3.8), (15.5, midY + 8.1)], r: 1.4)
            let frontSlab = g.poly([(3.8, frontY + 5.2), (15.5, frontY), (27.2, frontY + 5.2), (15.5, frontY + 10.4)], r: 2.0)
            return JadeIconScene(layers: [
                .backJade(backSlab),
                .ivory(ivoryScroll, outline: true),
                .frontGlass(frontSlab, shadow: true),
                .fill(g.circle(15.5, frontY + 5.2, g.lerp(1.6, 2.1, t)), role: .cinnabarSeal)
            ])

        case .flow:
            // 玉珠连环织流 · Jade silk stream linking 3 sculpted jade beads sliding gracefully
            let base = g.rect(4.6, 2.6, 21.8, 19.8, r: kr)
            let ribbon = Path { p in
                p.move(to: CGPoint(x: 9.8, y: 7.4))
                p.addCurve(to: CGPoint(x: 15.5, y: 12.5), control1: CGPoint(x: 14.4, y: 7.4), control2: CGPoint(x: 11.4, y: 12.5))
                p.addCurve(to: CGPoint(x: 21.2, y: 17.6), control1: CGPoint(x: 19.6, y: 12.5), control2: CGPoint(x: 16.6, y: 17.6))
            }
            let b1X = g.lerp(9.6, 11.0, t)
            let b3X = g.lerp(21.4, 20.0, t)
            let midR = g.lerp(3.2, 3.8, t)
            let frontLip = g.rect(4.6, 14.8, 21.8, 7.6, radii: (1.8, 1.8, kr, kr))
            return JadeIconScene(layers: [
                .backJade(base, bandHeight: 19.8),
                .stroke(ribbon, width: 2.0, role: .whiteMark),
                .frontGlass(frontLip),
                .fill(g.circle(b1X, 7.4, 2.3), role: .whiteMark),
                .frontGlass(g.circle(15.5, 12.5, midR), shadow: true),
                .fill(g.circle(15.5, 12.5, 1.4), role: .cinnabarSeal),
                .fill(g.circle(b3X, 17.6, 2.3), role: .deepMark)
            ])

        case .clipboard:
            // 如意玉夹手札 · Carved jade board, ivory slip, frosted ruyi clasp, live animated checkmark
            let board = g.rect(6.3, 3.0, 18.4, 20.4, r: kr)
            let paper = g.rect(8.7, 7.0, 13.6, 14.0, r: cr)
            let clasp = g.rect(10.6, g.lerp(1.2, 0.7, t), 9.8, 4.4, radii: (1.8, 1.8, 1.2, 1.2))
            let check = g.polyline([(11.8, 15.6), (14.4, 18.2), (19.2, 13.2)])
            return JadeIconScene(layers: [
                .backJade(board),
                .ivory(paper),
                .stroke(g.lines(x: 11.2, y: 10.2, widths: [8.6]), width: 1.6, role: .softLine),
                .stroke(check, width: 2.2, role: .deepMark, trimTo: g.lerp(0.32, 1.0, t)),
                .frontGlass(clasp, shadow: true),
                .fill(g.circle(15.5, g.lerp(3.4, 2.9, t), 1.1), role: .cinnabarSeal)
            ])

        case .capture:
            // 回纹窗棂取景 · Jade aperture frame with 4 Chinese lattice brackets snapping inward + shutter bead
            let inset = g.lerp(0.0, 1.1, t)
            let base = g.rect(4.8, 2.6, 21.4, 19.8, r: kr)
            let x0 = 7.8 + inset, x1 = 23.2 - inset, y0 = 5.6 + inset, y1 = 19.4 - inset
            let arm: CGFloat = 3.6
            var corners = Path()
            corners.addPath(g.polyline([(x0, y0 + arm), (x0, y0), (x0 + arm, y0)]))
            corners.addPath(g.polyline([(x1 - arm, y0), (x1, y0), (x1, y0 + arm)]))
            corners.addPath(g.polyline([(x0, y1 - arm), (x0, y1), (x0 + arm, y1)]))
            corners.addPath(g.polyline([(x1 - arm, y1), (x1, y1), (x1, y1 - arm)]))
            let ring = g.circle(15.5, 12.5, g.lerp(4.6, 4.1, t))
            let iris = g.circle(15.5, 12.5, g.lerp(2.2, 1.3, t))
            return JadeIconScene(layers: [
                .backJade(base),
                .stroke(corners, width: 1.8, role: .whiteMark),
                .frontGlass(ring, shadow: true),
                .fill(iris, role: .deepMark)
            ])

        case .files:
            // 青玉书匣卷夹 · Kubai-inspired layered jade folio: ruyi back tab, rising ivory scroll w/ red seal, opening frosted glass flap
            let back = g.ruyiFolderBack(
                x: 4.2,
                y: g.lerp(2.2, 3.0, t),
                w: 22.6,
                h: g.lerp(20.6, 19.8, t),
                tabW: 8.2,
                tabH: 3.0,
                tiltX: g.lerp(0, 0.5, t)
            )
            let scrollY = g.lerp(9.0, 7.6, t)
            let scrollX = g.lerp(7.2, 8.0, t)
            let scroll = g.rect(scrollX, scrollY, 16.4, 9.4, r: cr)
            let front = g.poly([
                (g.lerp(4.2, 6.4, t), g.lerp(7.6, 12.6, t)),
                (g.lerp(26.8, 28.6, t), g.lerp(7.6, 12.6, t)),
                (g.lerp(26.8, 27.3, t), 22.8),
                (g.lerp(4.2, 5.1, t), 22.8)
            ], radii: [g.lerp(1.9, 1.7, t), g.lerp(1.9, 1.7, t), kr, kr])
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 19.8),
                .ivory(scroll),
                .stroke(g.lines(x: scrollX + 3.0, y: scrollY + 2.6, widths: [7.4]), width: 1.3, role: .softLine),
                .fill(g.rect(scrollX + 12.2, scrollY + 1.8, 2.2, 2.2, r: 0.5), role: .cinnabarSeal),
                .frontGlass(front, bandHeight: g.lerp(15.2, 10.2, t), shadow: true)
            ])

        case .toolbox:
            // 百宝青玉匣 · Traditional jade treasure coffer with curved ruyi handle & tilting liquid-glass lid
            let handle = Path { p in
                p.move(to: CGPoint(x: 11.4, y: 6.4))
                p.addLine(to: CGPoint(x: 11.4, y: 4.4))
                p.addQuadCurve(to: CGPoint(x: 13.2, y: 2.8), control: CGPoint(x: 11.4, y: 2.8))
                p.addLine(to: CGPoint(x: 17.8, y: 2.8))
                p.addQuadCurve(to: CGPoint(x: 19.6, y: 4.4), control: CGPoint(x: 19.6, y: 2.8))
                p.addLine(to: CGPoint(x: 19.6, y: 6.4))
            }
            let base = g.rect(4.4, 7.6, 22.2, 15.2, r: kr)
            let tray = g.rect(7.2, g.lerp(9.6, 7.2, t), 16.6, 6.2, r: cr)
            let lid = g.transformed(
                g.rect(4.4, 6.4, 22.2, 7.8, radii: (kr, kr, 1.6, 1.6)),
                translate: (0, g.lerp(0, -1.9, t)),
                rotateDeg: g.lerp(0, -5, t),
                pivot: CGPoint(x: 15.5, y: 10.3)
            )
            let clasp = g.transformed(
                g.rect(13.3, 12.0, 4.4, 3.6, r: 1.1),
                translate: (0, g.lerp(0, -1.6, t)),
                rotateDeg: g.lerp(0, -5, t),
                pivot: CGPoint(x: 15.5, y: 10.3)
            )
            return JadeIconScene(layers: [
                .stroke(g.transformed(handle, translate: (0, g.lerp(0, -1.6, t)), rotateDeg: g.lerp(0, -5, t), pivot: CGPoint(x: 15.5, y: 10.3)), width: 2.2, role: .deepMark),
                .backJade(base, bandHeight: 15.2),
                .ivory(tray),
                .frontGlass(lid, shadow: true),
                .fill(clasp, role: .deepMark)
            ])

        case .settings:
            // 宋式梅花玉璧 · Song Dynasty 8-petal plum jade bi-disc rotating smoothly while top light stays fixed
            let rot = g.lerp(0, 45, t)
            let disc = g.transformed(g.plumBiDisc(petals: 8, rOut: 11.4, rIn: 9.0), rotateDeg: rot)
            let ivoryRing = g.circle(15.5, 12.5, 5.7)
            let hub = g.circle(15.5, 12.5, g.lerp(3.4, 2.8, t))
            return JadeIconScene(layers: [
                .backJade(disc),
                .ivory(ivoryRing),
                .frontGlass(hub, shadow: true)
            ])

        case .plugins:
            // 榫卯玉件 · Traditional Chinese mortise-and-tenon jade puzzle blocks gliding cleanly into lock (zero internal seam)
            let slide = g.lerp(0, -1.6, t)
            let leftBlock = g.poly([
                (4.4, 4.0), (16.4, 4.0), (16.4, 9.2), (13.4, 9.2),
                (13.4, 15.8), (16.4, 15.8), (16.4, 21.0), (4.4, 21.0)
            ], radii: [kr, 1.5, 0.9, 1.4, 1.4, 0.9, 1.5, kr])
            let rightBlock = g.transformed(
                g.poly([
                    (17.6, 4.0), (26.6, 4.0), (26.6, 21.0), (17.6, 21.0),
                    (17.6, 15.6), (14.4, 15.6), (14.4, 9.4), (17.6, 9.4)
                ], radii: [1.5, kr, kr, 1.5, 0.8, 1.5, 1.5, 0.8]),
                translate: (slide, 0)
            )
            let pin = g.transformed(
                g.circle(22.0, 12.5, g.lerp(1.4, 1.8, t)),
                translate: (slide, 0)
            )
            return JadeIconScene(layers: [
                .backJade(leftBlock, bandHeight: 17.0),
                .frontGlass(rightBlock, bandHeight: 17.0, shadow: true),
                .fill(pin, role: .cinnabarSeal)
            ])

        case .designSystem:
            // 规矩玉尺 · Traditional jade L-square ruler paired with luminous rotating drafting compass disc
            let ruler = g.poly([
                (5.2, 2.6), (11.6, 2.6), (11.6, 16.0),
                (25.8, 16.0), (25.8, 22.4), (5.2, 22.4)
            ], radii: [kr, 1.4, 1.2, 1.4, kr, kr])
            let ticks = Path { p in
                for y in [6.4, 9.6, 12.8] as [CGFloat] {
                    p.move(to: CGPoint(x: 5.8, y: y)); p.addLine(to: CGPoint(x: 8.6, y: y))
                }
                for x in [15.4, 18.8, 22.2] as [CGFloat] {
                    p.move(to: CGPoint(x: x, y: 19.2)); p.addLine(to: CGPoint(x: x, y: 21.8))
                }
            }
            let rot = g.lerp(0, 45, t)
            let disc = g.circle(18.6, 9.4, g.lerp(6.4, 6.9, t))
            let cross = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 15.8, y: 9.4)); p.addLine(to: CGPoint(x: 21.4, y: 9.4))
                    p.move(to: CGPoint(x: 18.6, y: 6.6)); p.addLine(to: CGPoint(x: 18.6, y: 12.2))
                },
                rotateDeg: rot,
                pivot: CGPoint(x: 18.6, y: 9.4)
            )
            return JadeIconScene(layers: [
                .backJade(ruler),
                .stroke(ticks, width: 1.5, role: .whiteMark, opacity: 0.85),
                .frontGlass(disc, shadow: true),
                .stroke(cross, width: 1.7, role: .deepMark),
                .fill(g.circle(18.6, 9.4, 1.5), role: .cinnabarSeal)
            ])

        case .workspaceProfiles:
            // 织席玉盘 · Three stepped jade workspace profile plaques fanning smoothly
            let fan = g.lerp(0, 1.3, t)
            let back = g.rect(4.2 - fan * 0.5, 3.4 - fan * 0.5, 15.6, 12.6, r: kr)
            let mid = g.rect(7.7, 6.2, 15.6, 12.6, r: kr)
            let front = g.rect(11.2 + fan * 0.5, 9.0 + fan * 0.5, 15.6, 12.6, r: kr)
            return JadeIconScene(layers: [
                .backJade(back),
                .ivory(mid, outline: true),
                .frontGlass(front, bandHeight: 12.6, shadow: true),
                .stroke(g.lines(x: 14.2 + fan * 0.5, y: 13.4 + fan * 0.5, widths: [7.6, 5.2], spacing: 3.1), width: 1.5, role: .deepMark),
                .fill(g.circle(23.6 + fan * 0.5, 12.4 + fan * 0.5, 1.3), role: .cinnabarSeal)
            ])

        case .mistVeil:
            // 云雾玉屏 · Jade screen plaque with clear upper eye veiled by rising celadon auspicious cloud band
            let plaque = g.rect(4.4, 3.0, 22.2, 19.0, r: kr)
            let eyeArc = Path { p in
                p.move(to: CGPoint(x: 9.0, y: 9.0))
                p.addQuadCurve(to: CGPoint(x: 22.0, y: 9.0), control: CGPoint(x: 15.5, y: 4.4))
                p.addQuadCurve(to: CGPoint(x: 9.0, y: 9.0), control: CGPoint(x: 15.5, y: 13.6))
                p.closeSubpath()
            }
            let lift = g.lerp(0, -2.8, t)
            let l: (CGFloat, CGFloat, CGFloat) = (10.2, 19.2 + lift, 3.9)
            let top: (CGFloat, CGFloat, CGFloat) = (15.5, 16.8 + lift, 4.7)
            let r: (CGFloat, CGFloat, CGFloat) = (20.8, 19.2 + lift, 3.8)
            let veilCloud = g.cloud(left: l, top: top, right: r)
            return JadeIconScene(layers: [
                .backJade(plaque, bandHeight: 19.0),
                .ivory(eyeArc),
                .fill(g.circle(15.5, 9.0, 2.0), role: .deepMark),
                .frontGlass(veilCloud, shadow: true)
            ])

        // MARK: Category B — Window Toolbar & Common Actions (42)

        case .bell:
            // 青玉编钟 · Traditional Chinese chime bell swinging with smooth damped pendulum oscillation
            let swing = 16.0 * g.dampedWave(t, cycles: 2.0)
            let clapShift = -1.6 * g.dampedWave(t, cycles: 2.0)
            let pivot = CGPoint(x: 15.5, y: 4.0)
            let crown = g.transformed(g.circle(15.5, 4.0, 1.9), rotateDeg: swing, pivot: pivot)
            let clapper = g.transformed(g.circle(15.5 + clapShift, 21.2, 2.2), rotateDeg: swing, pivot: pivot)
            let body = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 7.8, y: 18.2))
                    p.addCurve(to: CGPoint(x: 9.3, y: 11.8), control1: CGPoint(x: 9.0, y: 16.6), control2: CGPoint(x: 9.3, y: 14.8))
                    p.addCurve(to: CGPoint(x: 15.5, y: 5.0), control1: CGPoint(x: 9.3, y: 7.8), control2: CGPoint(x: 12.0, y: 5.0))
                    p.addCurve(to: CGPoint(x: 21.7, y: 11.8), control1: CGPoint(x: 19.0, y: 5.0), control2: CGPoint(x: 21.7, y: 7.8))
                    p.addCurve(to: CGPoint(x: 23.2, y: 18.2), control1: CGPoint(x: 21.7, y: 14.8), control2: CGPoint(x: 22.0, y: 16.6))
                    p.closeSubpath()
                },
                rotateDeg: swing,
                pivot: pivot
            )
            let rim = g.transformed(g.rect(5.6, 17.2, 19.8, 3.8, r: 1.9), rotateDeg: swing, pivot: pivot)
            return JadeIconScene(layers: [
                .fill(crown, role: .deepMark),
                .fill(clapper, role: .cinnabarSeal),
                .backJade(body),
                .frontGlass(rim, shadow: true)
            ])

        case .help:
            // 玉璧问津 · Jade bi-disc with frosted lower glass arc and gently bobbing question glyph
            let disc = g.circle(15.5, 12.5, 11.4)
            let lower = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 16.2, cornerRadius: 1.8)
            let hop = -1.3 * g.dampedWave(t, cycles: 1.5)
            let qArc = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 12.5, y: 9.2))
                    p.addCurve(to: CGPoint(x: 15.5, y: 6.4), control1: CGPoint(x: 12.5, y: 7.4), control2: CGPoint(x: 13.8, y: 6.4))
                    p.addCurve(to: CGPoint(x: 18.5, y: 9.2), control1: CGPoint(x: 17.3, y: 6.4), control2: CGPoint(x: 18.5, y: 7.5))
                    p.addCurve(to: CGPoint(x: 15.5, y: 13.4), control1: CGPoint(x: 18.5, y: 11.4), control2: CGPoint(x: 15.5, y: 11.5))
                },
                translate: (0, hop)
            )
            let dot = g.circle(15.5, 17.4 + hop * 0.5, 1.5)
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(lower),
                .stroke(qArc, width: 2.3, role: .whiteMark),
                .fill(dot, role: .deepMark)
            ])

        case .profile:
            // 玉佩人影 · Jade medallion with ivory scholar silhouette gently nodding upward
            let disc = g.circle(15.5, 12.5, 11.4)
            let lift = g.lerp(0, -1.3, t)
            let shoulders = g.transformed(
                g.poly([(5.2, 26.5), (5.2, 21.8), (10.4, 17.2), (20.6, 17.2), (25.8, 21.8), (25.8, 26.5)], radii: [0, 0, 4.0, 4.0, 0, 0]),
                translate: (0, lift * 0.45)
            )
            let head = g.circle(15.5, 10.2 + lift, 4.3)
            return JadeIconScene(layers: [
                .backJade(disc),
                .clipped(disc, [
                    .ivory(shoulders),
                    .frontGlass(g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 18.8, cornerRadius: 1.4), outline: false)
                ]),
                .ivory(head)
            ])

        case .search:
            // 玉柄观镜 · Jade-backed scroll page with frosted pocket & gliding liquid-glass magnifier
            let page = g.rect(4.2, 1.4, 16.8, 20.0, r: kr)
            let pocket = g.rect(4.2, 11.2, 16.8, 10.2, radii: (1.7, 1.7, kr, kr))
            let lx = g.lerp(19.6, 13.6, t)
            let ly = g.lerp(16.4, 10.6, t)
            let ls = g.lerp(1.0, 1.07, t)
            let pivot = CGPoint(x: lx, y: ly)
            let lensGlass = g.transformed(g.circle(lx, ly, 4.1), scaleX: ls, pivot: pivot)
            let lensRim = g.transformed(g.circle(lx, ly, 4.6), scaleX: ls, pivot: pivot)
            let handle = g.transformed(g.polyline([(lx + 3.4, ly + 3.4), (lx + 6.4, ly + 6.4)]), scaleX: ls, pivot: pivot)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 20.0),
                .stroke(g.lines(x: 7.4, y: 5.0, widths: [9.8, 6.4]), width: 1.6, role: .whiteMark),
                .frontGlass(pocket),
                .ivory(lensGlass, opacity: 0.85),
                .frontGlass(lensGlass, outline: false),
                .stroke(lensRim, width: 1.9, role: .deepMark),
                .stroke(handle, width: 2.3, role: .deepMark)
            ])

        case .eye:
            // 青玉明眸 · Almond jade eye bezel with liquid-glass iris that smoothly focuses/blinks
            let sy = 1.0 - 0.55 * sin(t * .pi)
            let eyeShape = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 3.6, y: 12.5))
                    p.addQuadCurve(to: CGPoint(x: 27.4, y: 12.5), control: CGPoint(x: 15.5, y: 2.2))
                    p.addQuadCurve(to: CGPoint(x: 3.6, y: 12.5), control: CGPoint(x: 15.5, y: 22.8))
                    p.closeSubpath()
                },
                scaleX: 1.0,
                scaleY: max(0.25, sy)
            )
            let sclera = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 6.2, y: 12.5))
                    p.addQuadCurve(to: CGPoint(x: 24.8, y: 12.5), control: CGPoint(x: 15.5, y: 5.2))
                    p.addQuadCurve(to: CGPoint(x: 6.2, y: 12.5), control: CGPoint(x: 15.5, y: 19.8))
                    p.closeSubpath()
                },
                scaleX: 1.0,
                scaleY: max(0.25, sy)
            )
            let iris = g.circle(15.5, 12.5, g.lerp(4.6, 5.0, t))
            let pupil = g.circle(15.5, 12.5, g.lerp(2.2, 1.8, t))
            return JadeIconScene(layers: [
                .backJade(eyeShape),
                .clipped(eyeShape, [
                    .ivory(sclera),
                    .frontGlass(iris, shadow: true),
                    .fill(pupil, role: .deepMark),
                    .fill(g.circle(14.1, 11.1, 1.0), role: .whiteMark)
                ])
            ])

        case .sortFilter:
            // 青玉漏筛 · Sculpted jade funnel with frosted upper collar & settling jade drops
            let funnel = g.poly([(4.6, 5.2), (26.4, 5.2), (18.4, 14.0), (18.4, 21.8), (12.6, 20.0), (12.6, 14.0)], radii: [1.8, 1.8, 1.2, 1.2, 1.2, 1.2])
            let rim = g.rect(4.2, g.lerp(3.4, 2.6, t), 22.6, 4.0, r: 1.9)
            let dropY = g.lerp(16.6, 18.8, t)
            return JadeIconScene(layers: [
                .backJade(funnel),
                .frontGlass(rim, shadow: true),
                .fill(g.circle(15.5, dropY, 1.4), role: .whiteMark)
            ])

        case .sortOrder:
            // 阴阳双矢 · Circular jade bi-disc with opposing up & down carved arrows gliding past each other
            let disc = g.circle(15.5, 12.5, 11.4)
            let shift = g.lerp(0, 1.8, t)
            let upShaft = g.polyline([(11.6, 18.2 - shift), (11.6, 9.2 - shift)])
            let upHead = g.arrowHead(tip: (11.6, 6.6 - shift), dir: (0, -1), length: 3.6, halfWidth: 2.5)
            let dnShaft = g.polyline([(19.4, 6.8 + shift), (19.4, 15.8 + shift)])
            let dnHead = g.arrowHead(tip: (19.4, 18.4 + shift), dir: (0, 1), length: 3.6, halfWidth: 2.5)
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 16.0, cornerRadius: 1.8)),
                .stroke(upShaft, width: 2.2, role: .whiteMark),
                .fill(upHead, role: .whiteMark),
                .stroke(dnShaft, width: 2.2, role: .deepMark),
                .fill(dnHead, role: .deepMark)
            ])

        case .grid:
            // 四格博古架 · Square jade bogu-shelf with 4 ivory display niches, top-right tile lifts out!
            let frame = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let tiles: [(CGFloat, CGFloat)] = [(7.4, 4.4), (7.4, 13.4), (16.4, 13.4)]
            let liftS = g.lerp(1.0, 1.16, t)
            let liftTile = g.transformed(
                g.rect(16.4, 4.4, 7.2, 7.2, r: cr),
                translate: (g.lerp(0, 0.8, t), g.lerp(0, -1.4, t)),
                scaleX: liftS,
                pivot: CGPoint(x: 20.0, y: 8.0)
            )
            let bead = g.transformed(
                g.circle(20.0, 8.0, 1.6),
                translate: (g.lerp(0, 0.8, t), g.lerp(0, -1.4, t)),
                scaleX: liftS,
                pivot: CGPoint(x: 20.0, y: 8.0)
            )
            return JadeIconScene(layers: [
                .backJade(frame),
                .ivory(g.rect(tiles[0].0, tiles[0].1, 7.2, 7.2, r: cr)),
                .ivory(g.rect(tiles[1].0, tiles[1].1, 7.2, 7.2, r: cr)),
                .ivory(g.rect(tiles[2].0, tiles[2].1, 7.2, 7.2, r: cr)),
                .frontGlass(liftTile, shadow: true),
                .fill(bead, role: .cinnabarSeal)
            ])

        case .list:
            // 竹玉简条 · Carved jade tablet with 3 ivory slip rows staggering subtly
            let board = g.rect(5.2, 2.4, 20.6, 20.2, r: kr)
            let s1 = g.lerp(0, 1.1, t)
            let s2 = g.lerp(0, 1.7, g.phase(t, from: 0.15, to: 1.0))
            let s3 = g.lerp(0, 0.9, g.phase(t, from: 0.30, to: 1.0))
            return JadeIconScene(layers: [
                .backJade(board),
                .frontGlass(g.rect(5.2, 15.2, 20.6, 7.4, radii: (1.6, 1.6, kr, kr))),
                .fill(g.circle(9.2, 7.4, 1.4), role: .whiteMark),
                .stroke(g.polyline([(12.6 + s1, 7.4), (21.6 + s1 * 0.4, 7.4)]), width: 2.0, role: .whiteMark),
                .fill(g.circle(9.2, 12.5, 1.4), role: .whiteMark),
                .stroke(g.polyline([(12.6 + s2, 12.5), (21.0 + s2 * 0.4, 12.5)]), width: 2.0, role: .whiteMark),
                .fill(g.circle(9.2, 17.6, 1.4), role: .deepMark),
                .stroke(g.polyline([(12.6 + s3, 17.6), (20.2 + s3 * 0.4, 17.6)]), width: 2.0, role: .deepMark)
            ])

        case .columns:
            // 三扇玉屏风 · Traditional 3-panel Chinese jade folding screen gently unfolding
            let spread = g.lerp(0, 1.1, t)
            let leftP = g.rect(4.2 - spread * 0.5, 3.6, 6.6, 17.8, r: 1.8)
            let midP = g.rect(12.2, 2.8 - spread * 0.4, 6.6, 19.4, r: 1.8)
            let rightP = g.rect(20.2 + spread * 0.5, 3.6, 6.6, 17.8, r: 1.8)
            return JadeIconScene(layers: [
                .backJade(leftP),
                .backJade(rightP),
                .frontGlass(midP, shadow: true),
                .ivory(g.rect(13.8, 5.4 - spread * 0.4, 3.4, 10.6, r: 0.9))
            ])

        case .copy:
            // 双叠玉简 · Back jade slip + front frosted jade slip sliding out gracefully
            let back = g.transformed(g.rect(10.8, 2.4, 14.0, 16.0, r: kr), translate: (g.lerp(0, 1.1, t), g.lerp(0, -0.9, t)))
            let front = g.transformed(g.rect(6.2, 6.6, 14.0, 16.0, r: kr), translate: (g.lerp(0, -1.2, t), g.lerp(0, 0.8, t)))
            let line = g.transformed(g.lines(x: 9.0, y: 11.4, widths: [8.2, 5.6]), translate: (g.lerp(0, -1.2, t), g.lerp(0, 0.8, t)))
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 16.0),
                .frontGlass(front, bandHeight: 16.0, shadow: true),
                .stroke(line, width: 1.7, role: .deepMark)
            ])

        case .moveFolder:
            // 青玉书匣加印 · Jade folio with rising frosted glass plus seal
            let back = g.ruyiFolderBack(x: 4.2, y: 3.0, w: 22.6, h: 19.4, tabW: 8.0, tabH: 2.8)
            let front = g.rect(4.2, g.lerp(8.2, 10.4, t), 22.6, g.lerp(14.2, 12.0, t), radii: (1.8, 1.8, kr, kr))
            let badgeY = g.lerp(15.2, 13.6, t)
            let plusS = g.lerp(1.0, 1.12, t)
            let plusH = g.transformed(g.polyline([(12.6, badgeY), (18.4, badgeY)]), scaleX: plusS, pivot: CGPoint(x: 15.5, y: badgeY))
            let plusV = g.transformed(g.polyline([(15.5, badgeY - 2.9), (15.5, badgeY + 2.9)]), scaleX: plusS, pivot: CGPoint(x: 15.5, y: badgeY))
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 19.4),
                .ivory(g.rect(7.8, g.lerp(8.6, 6.8, t), 15.4, 7.0, r: cr)),
                .frontGlass(front, shadow: true),
                .stroke(plusH, width: 2.2, role: .deepMark),
                .stroke(plusV, width: 2.2, role: .deepMark)
            ])

        case .export:
            // 玉盘升云 · Jade disc & frosted lower tray with upward arrow rising clear
            let back = g.rect(5.2, 3.0, 20.6, 19.6, r: kr)
            let tray = g.rect(5.2, 14.6, 20.6, 8.0, radii: (1.8, 1.8, kr, kr))
            let lift = g.lerp(0, -2.4, t)
            let shaft = g.polyline([(15.5, 14.0 + lift), (15.5, 7.6 + lift)])
            let head = g.arrowHead(tip: (15.5, 5.0 + lift), dir: (0, -1), length: 4.0, halfWidth: 3.1)
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 19.6),
                .stroke(shaft, width: 2.3, role: .whiteMark),
                .fill(head, role: .whiteMark),
                .frontGlass(tray, shadow: true)
            ])

        case .openExternal:
            // 破窗展卷 · Layered jade window with diagonal corner arrow launching outward
            let body = g.rect(4.8, 4.4, 18.6, 18.2, r: kr)
            let front = g.rect(4.8, 13.6, 18.6, 9.0, radii: (1.6, 1.6, kr, kr))
            let push = g.lerp(0, 1.8, t)
            let shaft = g.polyline([(14.4 + push * 0.4, 13.6 - push * 0.4), (22.6 + push, 5.4 - push)])
            let head = g.arrowHead(tip: (25.0 + push, 3.0 - push), dir: (1, -1), length: 4.2, halfWidth: 3.1)
            return JadeIconScene(layers: [
                .backJade(body),
                .ivory(g.rect(7.2, 6.8, 13.8, 9.0, r: cr)),
                .frontGlass(front, shadow: true),
                .stroke(shaft, width: 2.3, role: .deepMark),
                .fill(head, role: .deepMark)
            ])

        case .pin, .pinFilled:
            // 玉簪定针 · Carved Chinese jade hairpin pressing downward cleanly to pin
            let press = g.lerp(0, 2.0, t)
            let rot = g.lerp(28, 18, t)
            let cx: CGFloat = 14.2
            let pivot = CGPoint(x: cx, y: 12.5)
            let head = g.transformed(g.rect(cx - 5.5, 3.4 + press, 11.0, 5.0, r: 2.4), rotateDeg: rot, pivot: pivot)
            let waist = g.transformed(g.poly([(cx - 3.9, 8.2 + press), (cx + 3.9, 8.2 + press), (cx + 6.1, 14.8 + press), (cx - 6.1, 14.8 + press)], r: 1.5), rotateDeg: rot, pivot: pivot)
            let needle = g.transformed(g.polyline([(cx, 14.6 + press), (cx, 22.6 + press * 0.6)]), rotateDeg: rot, pivot: pivot)
            return JadeIconScene(layers: [
                .stroke(needle, width: 2.2, role: .deepMark),
                .backJade(waist),
                .frontGlass(head, shadow: true),
                .fill(g.transformed(g.circle(cx, 5.9 + press, 1.3), rotateDeg: rot, pivot: pivot), role: icon == .pinFilled ? .whiteMark : .cinnabarSeal)
            ])

        case .star, .starFilled:
            // 海棠玉星 · Layered double jade begonia-star rotating one petal & blooming
            let rot = g.lerp(0, 72, t)
            let s = g.lerp(1.0, 1.07, t)
            let big = g.transformed(g.star(cx: 15.5, cy: 13.0, points: 5, rOut: 11.5, rIn: 5.5, corner: 1.0), rotateDeg: rot, scaleX: s, pivot: CGPoint(x: 15.5, y: 13.0))
            let small = g.transformed(g.star(cx: 15.5, cy: 13.0, points: 5, rOut: 5.6, rIn: 2.7, corner: 0.55), rotateDeg: rot, scaleX: s, pivot: CGPoint(x: 15.5, y: 13.0))
            return JadeIconScene(layers: [
                .backJade(big),
                .frontGlass(small, shadow: true)
            ])

        case .trash:
            // 青玉鼎簏 · Fluted celadon vessel with rising ivory slip & tilting jade lid
            let back = g.poly([(7.6, 6.8), (23.4, 6.8), (22.2, 22.8), (8.8, 22.8)], radii: [0.8, 0.8, 2.6, 2.6])
            let slip = g.transformed(
                g.rect(10.8, g.lerp(11.6, 3.6, t), 9.4, 6.8, r: cr),
                rotateDeg: g.lerp(0, -8, t),
                pivot: CGPoint(x: 15.5, y: 10.0)
            )
            let front = g.poly([(6.8, 7.2), (24.2, 7.2), (22.4, 22.8), (8.6, 22.8)], radii: [1.3, 1.3, 2.6, 2.6])
            let lid = g.transformed(
                g.poly([(5.6, 7.0), (5.6, 4.4), (12.2, 4.4), (12.2, 2.0), (18.8, 2.0), (18.8, 4.4), (25.4, 4.4), (25.4, 7.0)], radii: [1.1, 1.1, 0.5, 0.9, 0.9, 0.5, 1.1, 1.1]),
                translate: (0, g.lerp(0, -3.6, t)),
                rotateDeg: g.lerp(0, -9, t),
                pivot: CGPoint(x: 15.5, y: 5.5)
            )
            let ribs = Path { p in
                p.move(to: CGPoint(x: 12.6, y: 10.6)); p.addLine(to: CGPoint(x: 13.0, y: 19.6))
                p.move(to: CGPoint(x: 18.4, y: 10.6)); p.addLine(to: CGPoint(x: 18.0, y: 19.6))
            }
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 16.0),
                .ivory(slip, outline: true),
                .frontGlass(front, bandHeight: 15.6, shadow: true),
                .stroke(ribs, width: 1.6, role: .deepMark, opacity: 0.65),
                .frontGlass(lid, shadow: true)
            ])

        case .more:
            // 三珠玉串 · Translucent frosted jade capsule with 3 pulsing jade beads
            let cap = g.rect(4.0, 6.8, 23.0, 11.4, r: 5.7)
            let b1 = -1.5 * g.dampedWave(t, cycles: 1.5)
            let b2 = -1.9 * g.dampedWave(g.phase(t, from: 0.12, to: 1.0), cycles: 1.5)
            let b3 = -1.5 * g.dampedWave(g.phase(t, from: 0.24, to: 1.0), cycles: 1.5)
            return JadeIconScene(layers: [
                .backJade(cap),
                .frontGlass(g.rect(4.0, 11.6, 23.0, 6.6, radii: (2.2, 2.2, 5.7, 5.7))),
                .fill(g.circle(9.4, 12.5 + b1, 1.85), role: .whiteMark),
                .fill(g.circle(15.5, 12.5 + b2, 1.85), role: .deepMark),
                .fill(g.circle(21.6, 12.5 + b3, 1.85), role: .whiteMark)
            ])

        case .plus:
            // 玉印加号 · Two plump interlocking carved jade bars (clean in small circles & rich at 42pt) rotating 90°
            let rot = g.lerp(0, 90, t)
            let s = g.lerp(1.0, 1.08, t)
            let hBar = g.transformed(g.rect(6.2, 10.1, 18.6, 4.8, r: 2.4), rotateDeg: rot, scaleX: s)
            let vBar = g.transformed(g.rect(13.1, 3.2, 4.8, 18.6, r: 2.4), rotateDeg: rot, scaleX: s)
            return JadeIconScene(layers: [
                .backJade(hBar),
                .frontGlass(vBar, shadow: true)
            ])

        case .minus:
            // 玉印减号 · Clean plump horizontal carved jade bar (symmetric twin of `.plus`)
            let sx = g.lerp(1.0, 0.86, t)
            let hBar = g.transformed(g.rect(6.2, 10.1, 18.6, 4.8, r: 2.4), scaleX: sx, scaleY: 1.0)
            let glassHalf = g.transformed(g.rect(13.2, 10.1, 11.6, 4.8, r: 2.4), scaleX: sx, scaleY: 1.0)
            return JadeIconScene(layers: [
                .backJade(hBar),
                .frontGlass(glassHalf, shadow: false, outline: false)
            ])

        case .xmark:
            // 交玉轻阖 · Two crossed carved jade bars rotating cleanly on hover
            let rot = g.lerp(0, 90, t)
            let s = g.lerp(1.0, 0.92, t)
            let b1 = g.transformed(g.rect(6.2, 10.2, 18.6, 4.6, r: 2.3), rotateDeg: 45 + rot, scaleX: s)
            let b2 = g.transformed(g.rect(6.2, 10.2, 18.6, 4.6, r: 2.3), rotateDeg: -45 + rot, scaleX: s)
            return JadeIconScene(layers: [
                .backJade(b1),
                .frontGlass(b2, shadow: true)
            ])

        case .check:
            // 玉钩 · Crisp carved jade check mark sweeping smoothly on hover
            let s = g.lerp(1.0, 1.12, t)
            let path = g.transformed(g.polyline([(7.4, 13.0), (13.0, 18.6), (23.6, 7.6)]), scaleX: s)
            return JadeIconScene(layers: [
                .stroke(path, width: 3.1, role: .deepMark, trimTo: g.lerp(1.0, 1.0, t))
            ])

        case .checkCircle:
            // 玉璧勾印 · Circular jade bi-disc + frosted lower arc + bold checkmark sweeping in
            let disc = g.circle(15.5, 12.5, 11.4)
            let lower = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 16.4, cornerRadius: 1.8)
            let chk = g.polyline([(10.2, 12.8), (14.0, 16.6), (21.2, 8.8)])
            let s = g.lerp(1.0, 1.10, t)
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(lower),
                .stroke(g.transformed(chk, scaleX: s), width: 2.6, role: .whiteMark)
            ])

        case .play:
            // 玉圭启行 · Round jade medallion with luminous play triangle nudging forward
            let disc = g.circle(15.5, 12.5, 11.4)
            let tri = g.transformed(
                g.poly([(12.2, 7.4), (21.4, 12.5), (12.2, 17.6)], r: 1.5),
                translate: (g.lerp(0, 1.1, t), 0),
                scaleX: g.lerp(1.0, 1.08, t)
            )
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(tri, shadow: true)
            ])

        case .pause:
            // 双柱玉停 · Amber jade medallion with twin frosted glass pause pillars breathing subtly apart
            let disc = g.circle(15.5, 12.5, 11.4)
            let shift = g.lerp(0, 0.9, t)
            let leftBar = g.rect(10.0 - shift, 7.2, 3.8, 10.6, r: 1.7)
            let rightBar = g.rect(17.2 + shift, 7.2, 3.8, 10.6, r: 1.7)
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(leftBar, shadow: true),
                .frontGlass(rightBar, shadow: true)
            ])

        case .stop:
            // 止步玉印 · Cinnabar jade medallion with frosted rounded-square stop seal settling firmly
            let disc = g.circle(15.5, 12.5, 11.4)
            let s = g.lerp(1.0, 0.88, t)
            let seal = g.transformed(g.rect(10.4, 7.4, 10.2, 10.2, r: 2.3), scaleX: s)
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(seal, shadow: true)
            ])

        case .undo:
            // 回纹返步 · Sculpted curved jade return ribbon & frosted arrowhead arcing smoothly
            let rot = g.lerp(0, -18, t)
            let pivot = CGPoint(x: 16.4, y: 14.2)
            let arc = Path { p in
                p.addArc(center: pivot, radius: 6.8, startAngle: .degrees(38), endAngle: .degrees(242), clockwise: true)
            }
            let head = g.arrowHead(tip: (8.2, 9.6), dir: (-0.85, -0.42), length: 5.4, halfWidth: 4.0)
            return JadeIconScene(layers: [
                .stroke(g.transformed(arc, rotateDeg: rot, pivot: pivot), width: 3.4, role: .accent),
                .frontGlass(g.transformed(head, rotateDeg: rot, pivot: pivot), shadow: true)
            ])

        case .redo:
            // 回纹进步 · Sculpted curved jade forward ribbon & frosted arrowhead arcing smoothly
            let rot = g.lerp(0, 18, t)
            let pivot = CGPoint(x: 14.6, y: 14.2)
            let arc = Path { p in
                p.addArc(center: pivot, radius: 6.8, startAngle: .degrees(142), endAngle: .degrees(-62), clockwise: false)
            }
            let head = g.arrowHead(tip: (22.8, 9.6), dir: (0.85, -0.42), length: 5.4, halfWidth: 4.0)
            return JadeIconScene(layers: [
                .stroke(g.transformed(arc, rotateDeg: rot, pivot: pivot), width: 3.4, role: .accent),
                .frontGlass(g.transformed(head, rotateDeg: rot, pivot: pivot), shadow: true)
            ])

        case .refresh:
            // 双弧玉环 · Layered double jade disc with twin chasing arrows turning 180°
            let outer = g.circle(15.5, 12.5, 11.4)
            let inner = g.circle(15.5, 12.5, 7.8)
            let rot = g.lerp(0, 180, t)
            let a1 = g.arcArrow(fromDeg: 215, toDeg: 300, r: 4.5)
            let a2 = g.arcArrow(fromDeg: 35, toDeg: 120, r: 4.5)
            return JadeIconScene(layers: [
                .backJade(outer),
                .frontGlass(inner, shadow: true),
                .stroke(g.transformed(a1.arc, rotateDeg: rot), width: 2.1, role: .deepMark),
                .fill(g.transformed(a1.head, rotateDeg: rot), role: .deepMark),
                .stroke(g.transformed(a2.arc, rotateDeg: rot), width: 2.1, role: .deepMark),
                .fill(g.transformed(a2.head, rotateDeg: rot), role: .deepMark)
            ])

        case .arrowLeft:
            let shift = g.lerp(0, -1.8, t)
            return JadeIconScene(layers: [
                .stroke(g.polyline([(22.6 + shift, 12.5), (10.6 + shift, 12.5)]), width: 2.6, role: .deepMark),
                .fill(g.arrowHead(tip: (7.4 + shift, 12.5), dir: (-1, 0), length: 4.8, halfWidth: 3.6), role: .deepMark)
            ])

        case .arrowRight:
            let shift = g.lerp(0, 1.8, t)
            return JadeIconScene(layers: [
                .stroke(g.polyline([(8.4 + shift, 12.5), (20.4 + shift, 12.5)]), width: 2.6, role: .deepMark),
                .fill(g.arrowHead(tip: (23.6 + shift, 12.5), dir: (1, 0), length: 4.8, halfWidth: 3.6), role: .deepMark)
            ])

        case .arrowUp:
            let shift = g.lerp(0, -1.8, t)
            return JadeIconScene(layers: [
                .stroke(g.polyline([(15.5, 19.6 + shift), (15.5, 8.2 + shift)]), width: 2.6, role: .deepMark),
                .fill(g.arrowHead(tip: (15.5, 5.2 + shift), dir: (0, -1), length: 4.8, halfWidth: 3.6), role: .deepMark)
            ])

        case .arrowDown:
            let shift = g.lerp(0, 1.8, t)
            return JadeIconScene(layers: [
                .stroke(g.polyline([(15.5, 5.4 + shift), (15.5, 16.8 + shift)]), width: 2.6, role: .deepMark),
                .fill(g.arrowHead(tip: (15.5, 19.8 + shift), dir: (0, 1), length: 4.8, halfWidth: 3.6), role: .deepMark)
            ])

        case .chevronRight:
            let shift = g.lerp(0, 1.6, t)
            return JadeIconScene(layers: [
                .stroke(g.polyline([(11.8 + shift, 6.2), (18.4 + shift, 12.5), (11.8 + shift, 18.8)]), width: 2.8, role: .deepMark)
            ])

        case .chevronDown:
            let shift = g.lerp(0, 1.4, t)
            return JadeIconScene(layers: [
                .stroke(g.polyline([(9.2, 9.6 + shift), (15.5, 16.0 + shift), (21.8, 9.6 + shift)]), width: 2.8, role: .deepMark)
            ])

        case .expand:
            // 展卷四方 · Jade square frame with diagonal corner arrowheads expanding outward
            let body = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let push = g.lerp(0, 1.4, t)
            let s1 = g.polyline([(13.8 - push * 0.4, 10.8 - push * 0.4), (9.8 - push, 6.8 - push)])
            let h1 = g.arrowHead(tip: (7.8 - push, 4.8 - push), dir: (-1, -1), length: 3.4, halfWidth: 2.6)
            let s2 = g.polyline([(17.2 + push * 0.4, 14.2 + push * 0.4), (21.2 + push, 18.2 + push)])
            let h2 = g.arrowHead(tip: (23.2 + push, 20.2 + push), dir: (1, 1), length: 3.4, halfWidth: 2.6)
            return JadeIconScene(layers: [
                .backJade(body),
                .frontGlass(g.rect(5.2, 14.2, 20.6, 8.6, radii: (1.8, 1.8, kr, kr))),
                .stroke(s1, width: 2.1, role: .whiteMark),
                .fill(h1, role: .whiteMark),
                .stroke(s2, width: 2.1, role: .deepMark),
                .fill(h2, role: .deepMark)
            ])

        case .save:
            // 藏玉存卷 · Chamfered jade archival coffer with sliding frosted shutter & ivory slip
            let body = g.poly([
                (5.2, 2.2), (21.6, 2.2), (25.8, 6.4), (25.8, 22.8), (5.2, 22.8)
            ], radii: [kr, 1.0, 1.0, kr, kr])
            let shutter = g.rect(8.8 + g.lerp(0, 1.4, t), 2.2, 10.2, 7.2, radii: (0.8, 0.8, 1.6, 1.6))
            let slip = g.rect(8.4, g.lerp(12.6, 11.8, t), 14.2, 8.6, r: cr)
            return JadeIconScene(layers: [
                .backJade(body, bandHeight: 20.6),
                .ivory(slip),
                .stroke(g.lines(x: 11.2, y: g.lerp(15.6, 14.8, t), widths: [8.6, 5.8], spacing: 2.8), width: 1.4, role: .softLine),
                .frontGlass(shutter, shadow: true),
                .fill(g.rect(15.2 + g.lerp(0, 1.4, t), 4.0, 2.2, 3.6, r: 0.7), role: .deepMark)
            ])

        case .folderOpen:
            // 启匣选卷 · Wide-mouthed jade folio with splayed open frosted front cover
            let back = g.ruyiFolderBack(x: 4.2, y: 2.8, w: 20.4, h: 19.4, tabW: 7.8, tabH: 2.8)
            let slip = g.rect(7.8, g.lerp(7.6, 5.8, t), 14.6, 8.8, r: cr)
            let flare = g.lerp(0, 1.2, t)
            let front = g.poly([
                (6.8 + flare * 0.4, g.lerp(10.6, 12.0, t)),
                (27.0 + flare * 0.6, g.lerp(10.6, 12.0, t)),
                (24.6, 22.2),
                (4.2, 22.2)
            ], radii: [1.8, 1.8, kr, kr])
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 19.4),
                .ivory(slip, outline: true),
                .frontGlass(front, bandHeight: 10.6, shadow: true)
            ])

        case .merge:
            // 合璧玉扣 · Jade plaque with twin upper channels converging into one downward arrow
            let plaque = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let pinch = g.lerp(0, 1.1, t)
            let leftBranch = Path { p in
                p.move(to: CGPoint(x: 10.4 + pinch, y: 6.8))
                p.addQuadCurve(to: CGPoint(x: 15.5, y: 12.6), control: CGPoint(x: 10.4 + pinch, y: 11.4))
            }
            let rightBranch = Path { p in
                p.move(to: CGPoint(x: 20.6 - pinch, y: 6.8))
                p.addQuadCurve(to: CGPoint(x: 15.5, y: 12.6), control: CGPoint(x: 20.6 - pinch, y: 11.4))
            }
            let stem = g.polyline([(15.5, 12.0), (15.5, 17.6 + pinch * 0.5)])
            let head = g.arrowHead(tip: (15.5, 20.4 + pinch * 0.5), dir: (0, 1), length: 3.6, halfWidth: 2.8)
            return JadeIconScene(layers: [
                .backJade(plaque),
                .frontGlass(g.rect(5.2, 13.8, 20.6, 9.0, radii: (1.8, 1.8, kr, kr))),
                .stroke(leftBranch, width: 2.1, role: .whiteMark),
                .stroke(rightBranch, width: 2.1, role: .whiteMark),
                .fill(g.circle(10.4 + pinch, 6.8, 1.7), role: .whiteMark),
                .fill(g.circle(20.6 - pinch, 6.8, 1.7), role: .whiteMark),
                .stroke(stem, width: 2.2, role: .deepMark),
                .fill(head, role: .deepMark)
            ])

        case .locateFile:
            // 寻卷玉针 · Jade document paired with a rotating liquid-glass compass target
            let page = g.rect(5.4, 2.2, 16.4, 20.2, r: kr)
            let target = g.circle(19.6, 16.2, 6.4)
            let rot = g.lerp(0, 35, t)
            let ticks = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 19.6, y: 11.2)); p.addLine(to: CGPoint(x: 19.6, y: 13.0))
                    p.move(to: CGPoint(x: 19.6, y: 19.4)); p.addLine(to: CGPoint(x: 19.6, y: 21.2))
                    p.move(to: CGPoint(x: 14.6, y: 16.2)); p.addLine(to: CGPoint(x: 16.4, y: 16.2))
                    p.move(to: CGPoint(x: 22.8, y: 16.2)); p.addLine(to: CGPoint(x: 24.6, y: 16.2))
                },
                rotateDeg: rot,
                pivot: CGPoint(x: 19.6, y: 16.2)
            )
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 20.2),
                .stroke(g.lines(x: 8.6, y: 6.4, widths: [9.6, 7.2], spacing: 3.2), width: 1.6, role: .whiteMark),
                .frontGlass(target, shadow: true),
                .stroke(ticks, width: 1.7, role: .deepMark),
                .fill(g.circle(19.6, 16.2, 1.8), role: .cinnabarSeal)
            ])

        default:
            return nil
        }
    }
}
