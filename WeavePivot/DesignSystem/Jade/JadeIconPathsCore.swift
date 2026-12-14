import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension JadeIconScene {
    /// Master router producing an animated 3-layer Liquid-Glass Jade scene at `progress ∈ [0, 1]`.
    public static func forIcon(_ icon: JadeIconName, progress t: CGFloat) -> JadeIconScene {
        let p = min(1, max(0, t))
        if let core = coreScene(icon, t: p) { return core }
        if let content = contentAndSettingsScene(icon, t: p) { return content }
        if let tools = toolsAndEditorScene(icon, t: p) { return tools }
        return JadeIconScene(layers: [])
    }

    // MARK: - Categories A (Core Modules: 13) & B (Toolbar & Actions: 57)

    private static func coreScene(_ icon: JadeIconName, t: CGFloat) -> JadeIconScene? {
        let g = JadeIconGeo.self
        let kr = g.kr
        let cr = g.cr

        switch icon {

        // MARK: Category A — Core Workspace Modules (13)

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

        case .weaveIsland:
            // 玄墨玉屏灵岛 · Sculpted jade display frame with top-anchored liquid-glass notch island unfolding downward on hover
            let s = g.springSettle(t)
            let frame = g.rect(4.2, 3.5, 22.6, 18.0, r: kr)
            let screen = g.rect(6.2, 5.5, 18.6, 14.0, r: cr)
            let islandW = g.lerp(8.6, 14.0, s)
            let islandH = g.lerp(4.0, 7.8, s)
            let islandX = 15.5 - islandW * 0.5
            let islandY: CGFloat = 5.0
            let island = g.rect(
                islandX,
                islandY,
                islandW,
                islandH,
                radii: (0.7, 0.7, g.lerp(1.9, 2.3, s), g.lerp(1.9, 2.3, s))
            )
            let coreBarW = g.lerp(3.6, 6.6, s)
            let coreBarY = g.lerp(6.4, 7.6, s)
            let coreBar = g.rect(15.5 - coreBarW * 0.5 - g.lerp(0, 1.4, s), coreBarY, coreBarW, 1.4, r: 0.7)
            let sealDotX = g.lerp(15.5, 19.6, s)
            let sealDotY = g.lerp(7.1, 8.3, s)
            let sealDotR = g.lerp(0.0, 1.25, g.span(t, from: 0.25, to: 0.85))
            let dockHint = g.lines(x: 12.5, y: 17.5, widths: [6.0])
            var layers: [JadeIconLayer] = [
                .backJade(frame, bandHeight: 16.4),
                .ivory(screen),
                .stroke(dockHint, width: 1.4, role: .softLine),
                .frontGlass(island, shadow: true),
                .fill(coreBar, role: .deepMark)
            ]
            if sealDotR > 0.1 {
                layers.append(.fill(g.circle(sealDotX, sealDotY, sealDotR), role: .cinnabarSeal))
            }
            return JadeIconScene(layers: layers)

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
            // 玉珠连环织流 · Continuous S-curve jade stream sweeping through 3 anchored luminous jade nodes
            let base = g.rect(4.6, 2.6, 21.8, 19.8, r: kr)
            let p0 = CGPoint(x: 9.4, y: 7.6)
            let c1 = CGPoint(x: 14.2, y: 7.6)
            let c2 = CGPoint(x: 11.0, y: 12.5)
            let pMid = CGPoint(x: 15.5, y: 12.5)
            let c3 = CGPoint(x: 20.0, y: 12.5)
            let c4 = CGPoint(x: 16.8, y: 17.4)
            let pEnd = CGPoint(x: 21.6, y: 17.4)
            let ribbon = Path { p in
                p.move(to: p0)
                p.addCurve(to: pMid, control1: c1, control2: c2)
                p.addCurve(to: pEnd, control1: c3, control2: c4)
            }
            let flowU = g.lerp(0.14, 0.86, t)
            let isFirstHalf = flowU <= 0.5
            let s = isFirstHalf ? flowU * 2.0 : (flowU - 0.5) * 2.0
            let inv = 1.0 - s
            let a = isFirstHalf ? p0 : pMid
            let b = isFirstHalf ? c1 : c3
            let c = isFirstHalf ? c2 : c4
            let d = isFirstHalf ? pMid : pEnd
            let beadX = inv * inv * inv * a.x + 3 * inv * inv * s * b.x + 3 * inv * s * s * c.x + s * s * s * d.x
            let beadY = inv * inv * inv * a.y + 3 * inv * inv * s * b.y + 3 * inv * s * s * c.y + s * s * s * d.y

            let r1 = g.lerp(2.45, 2.75, g.span(t, from: 0.0, to: 0.45))
            let rMid = g.lerp(3.2, 3.65, g.span(t, from: 0.25, to: 0.75))
            let r3 = g.lerp(2.45, 2.85, g.span(t, from: 0.55, to: 1.0))
            return JadeIconScene(layers: [
                .backJade(base, bandHeight: 19.8),
                .stroke(ribbon, width: 2.0, role: .whiteMark, opacity: 0.34),
                .stroke(ribbon, width: 2.2, role: .whiteMark, opacity: 0.96, trimTo: g.lerp(0.28, 1.0, t)),
                .fill(g.circle(beadX, beadY, 1.35), role: .whiteMark),
                .frontGlass(g.circle(p0.x, p0.y, r1), shadow: true),
                .frontGlass(g.circle(pEnd.x, pEnd.y, r3), shadow: true),
                .frontGlass(g.circle(pMid.x, pMid.y, rMid), shadow: true),
                .fill(g.circle(pMid.x, pMid.y, 1.35), role: .cinnabarSeal)
            ])

        case .clipboard:
            // 如意玉夹手札 · Carved jade board, rising ivory slip, frosted ruyi clasp & complete checkmark popping cleanly
            let paperLift = g.lerp(0, -1.4, t)
            let claspLift = g.lerp(0, -0.9, t)
            let board = g.rect(6.3, 3.0, 18.4, 20.4, r: kr)
            let paper = g.rect(8.7, 7.0 + paperLift, 13.6, 14.0, r: cr)
            let clasp = g.rect(10.6, 1.2 + claspLift, 9.8, 4.4, radii: (1.8, 1.8, 1.2, 1.2))
            let check = g.transformed(
                g.polyline([(11.8, 15.6), (14.4, 18.2), (19.2, 13.2)]),
                translate: (0, paperLift),
                scaleX: g.lerp(1.0, 1.12, t),
                pivot: CGPoint(x: 15.5, y: 15.7)
            )
            return JadeIconScene(layers: [
                .backJade(board),
                .ivory(paper),
                .stroke(g.lines(x: 11.2, y: 10.2 + paperLift, widths: [8.6]), width: 1.6, role: .softLine),
                .stroke(check, width: 2.2, role: .deepMark),
                .frontGlass(clasp, shadow: true),
                .fill(g.circle(15.5, 3.4 + claspLift, 1.1), role: .cinnabarSeal)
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
            // 青玉书匣卷夹 · Layered jade folio: ruyi back tab, rising ivory scroll w/ red seal, opening frosted glass flap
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
                .stroke(g.lines(x: scrollX + 3.0, y: scrollY + 2.6, widths: [7.4]), width: 1.4, role: .softLine),
                .fill(g.rect(scrollX + 12.2, scrollY + 1.8, 2.2, 2.2, r: 0.5), role: .cinnabarSeal),
                .frontGlass(front, bandHeight: g.lerp(15.2, 10.2, t), shadow: true)
            ])

        case .toolbox:
            // 百宝青玉工匠箱 · Stepped craftsman jade tool chest with rugged bar handle, rising tool tray & twin side clasps
            let lidLift = g.lerp(0, -2.2, t)
            let trayY = g.lerp(10.6, 8.2, t)
            var handle = g.rect(10.0, 2.5 + lidLift, 11.0, 4.6, r: 1.4)
            handle.addPath(g.rect(12.2, 4.4 + lidLift, 6.6, 2.8, r: 0.6))
            let base = g.rect(4.4, 10.0, 22.2, 12.4, radii: (1.4, 1.4, kr, kr))
            let tray = g.rect(6.8, trayY, 17.4, 5.4, r: cr)
            let trayDividers = Path { p in
                p.move(to: CGPoint(x: 12.4, y: trayY + 1.3)); p.addLine(to: CGPoint(x: 12.4, y: trayY + 4.1))
                p.move(to: CGPoint(x: 18.6, y: trayY + 1.3)); p.addLine(to: CGPoint(x: 18.6, y: trayY + 4.1))
            }
            let lid = g.poly([
                (6.0, 6.2 + lidLift),
                (25.0, 6.2 + lidLift),
                (26.6, 9.2 + lidLift),
                (26.6, 12.6 + lidLift),
                (4.4, 12.6 + lidLift),
                (4.4, 9.2 + lidLift)
            ], radii: [1.6, 1.6, 1.0, 1.4, 1.4, 1.0])
            let leftClasp = g.rect(8.2, 10.6 + lidLift, 2.8, 3.6, r: 0.9)
            let rightClasp = g.rect(20.0, 10.6 + lidLift, 2.8, 3.6, r: 0.9)
            return JadeIconScene(layers: [
                .backJade(handle, evenOdd: true),
                .backJade(base, bandHeight: 12.4),
                .ivory(tray),
                .stroke(trayDividers, width: 1.5, role: .softLine),
                .fill(g.rect(14.3, trayY + 1.6, 2.4, 2.2, r: 0.5), role: .deepMark),
                .frontGlass(lid, shadow: true),
                .ivory(leftClasp, outline: true),
                .fill(g.circle(9.6, 12.4 + lidLift, 0.85), role: .cinnabarSeal),
                .ivory(rightClasp, outline: true),
                .fill(g.circle(21.4, 12.4 + lidLift, 0.85), role: .cinnabarSeal)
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

        case .quickNote:
            // 竹简青玉便签 · Carved square jade pad, ivory memo slip with carved lines + cinnabar seal & peeling frosted corner
            let s = g.springSettle(t)
            let fold = g.lerp(4.4, 7.0, s)
            let pad = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let sheet = g.poly([
                (7.8, 4.8),
                (23.2, 4.8),
                (23.2, 20.2 - fold),
                (23.2 - fold, 20.2),
                (7.8, 20.2)
            ], radii: [cr, cr, 0.4, 0.4, cr])
            let curl = g.poly([
                (23.2 - fold, 20.2),
                (23.2 - fold, 20.2 - fold),
                (23.2, 20.2 - fold)
            ], radii: [0.6, 1.7, 0.6])
            let line1 = g.lines(x: 10.2, y: 8.4, widths: [10.4])
            let line2 = g.lines(x: 10.2, y: 12.0, widths: [7.2])
            return JadeIconScene(layers: [
                .backJade(pad, bandHeight: 20.6),
                .ivory(sheet),
                .stroke(line1, width: 1.6, role: .deepMark),
                .stroke(line2, width: 1.6, role: .softLine),
                .fill(g.circle(11.3, 16.4, 1.3), role: .cinnabarSeal),
                .frontGlass(curl, shadow: true)
            ])

        case .calendar:
            // 月令青玉历牌 · Square jade calendar plaque with twin top clasps, ivory date face, cinnabar today-seal & flipping lower leaf
            let s = g.springSettle(t)
            let body = g.rect(5.2, 3.8, 20.6, 19.2, r: kr)
            let leftRing = g.rect(9.3, 2.0, 2.4, 4.2, r: 1.1)
            let rightRing = g.rect(19.3, 2.0, 2.4, 4.2, r: 1.1)
            let page = g.rect(7.4, 9.2, 16.2, 11.4, r: cr)
            let flapTop = g.lerp(15.0, 17.6, s)
            let flapBottom = g.lerp(20.6, 22.4, s)
            let lowerFlap = g.rect(7.4, flapTop, 16.2, flapBottom - flapTop, radii: (1.5, 1.5, cr, cr))
            return JadeIconScene(layers: [
                .backJade(body, bandHeight: 19.2),
                .ivory(page),
                .fill(g.circle(10.8, 12.1, 1.25), role: .deepMark),
                .fill(g.circle(15.5, 12.1, 1.25), role: .deepMark),
                .fill(g.circle(20.2, 12.1, 1.4), role: .cinnabarSeal),
                .fill(g.circle(10.8, 17.2, 1.25), role: .softLine),
                .fill(g.circle(15.5, 17.2, 1.25), role: .softLine),
                .frontGlass(lowerFlap, shadow: true),
                .frontGlass(leftRing, shadow: true),
                .frontGlass(rightRing, shadow: true)
            ])

        case .menuBarStars:
            // 玉檐敛星 · Jade plaque with top macOS menu-bar transom (left bar pill + gathering right star pips) & liquid-glass drawer popover
            let s = g.springSettle(t)
            let gather = g.lerp(0, 2.2, s)
            let drawerY = g.lerp(11.6, 10.7, s)
            let body = g.rect(4.2, 3.0, 22.6, 19.0, r: kr)
            let transom = g.rect(6.4, 4.9, 18.2, 4.8, r: cr)
            let leftBarPill = g.rect(8.0, 6.5, 4.4, 1.6, r: 0.8)
            let rightPipA = g.circle(18.0 - gather * 0.45, 7.3, 1.15)
            let rightPipB = g.circle(21.8 - gather, 7.3, 1.15)
            let drawer = g.rect(6.2, drawerY, 18.6, 8.4, r: 2.1)
            let drawerMidY = drawerY + 4.2
            let starSeal = g.transformed(
                g.star(cx: 11.2, cy: drawerMidY, points: 4, rOut: g.lerp(2.2, 2.6, s), rIn: 0.95, corner: 0.25),
                rotateDeg: g.lerp(0, 22, s),
                pivot: CGPoint(x: 11.2, y: drawerMidY)
            )
            let drawerLines = g.lines(x: 15.0, y: drawerMidY - 1.5, widths: [7.4, 5.2], spacing: 3.0)
            return JadeIconScene(layers: [
                .backJade(body, bandHeight: 19.0),
                .ivory(transom),
                .fill(leftBarPill, role: .softLine),
                .fill(rightPipA, role: .deepMark),
                .fill(rightPipB, role: .deepMark),
                .frontGlass(drawer, bandHeight: 8.4, shadow: true),
                .fill(starSeal, role: .cinnabarSeal),
                .stroke(drawerLines, width: 1.65, role: .whiteMark)
            ])

        case .zhiweiPulse:
            // 观微浑仪玉璧 · Jade astrolabe medallion with concentric meridian arcs & pulsing micro-sensor core
            let disc = g.circle(15.5, 12.5, 11.2)
            let dial = g.circle(15.5, 12.5, 7.6)
            let pulse = g.bump(t)
            let sideShift = 1.6 * g.dampedWaveLinear(g.span(t, from: 0.06, to: 0.92), cycles: 1.5)
            let crossV = g.polyline([(15.5, 6.3), (15.5, 18.7)])
            let crossH = g.polyline([(9.3, 12.5), (21.7, 12.5)])
            let halo = g.circle(15.5, 12.5, g.lerp(4.4, 6.8, pulse))
            let leftPip = g.circle(9.2 - sideShift * 0.45, 12.5, 1.25)
            let rightPip = g.circle(21.8 + sideShift * 0.45, 12.5, 1.25)
            let core = g.circle(15.5, 12.5, g.lerp(2.0, 3.0, pulse))
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(dial, shadow: true),
                .clipped(dial, [
                    .stroke(crossV, width: 1.45, role: .softLine, opacity: 0.72),
                    .stroke(crossH, width: 1.45, role: .softLine, opacity: 0.72),
                    .stroke(halo, width: 1.65, role: .deepMark, opacity: g.lerp(0.28, 0.85, pulse))
                ]),
                .fill(leftPip, role: .whiteMark),
                .fill(rightPip, role: .whiteMark),
                .fill(core, role: .cinnabarSeal)
            ])

        // MARK: Category B — Window Toolbar & Common Actions (57)

        case .bell:
            // 青玉编钟 · Traditional Chinese chime bell swinging with smooth damped pendulum oscillation & trailing clapper
            let swing = 16.0 * g.dampedWave(t, cycles: 2.0)
            let clapShift = -2.2 * g.dampedWaveLinear(g.span(t, from: 0.08, to: 1.0), cycles: 2.0)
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
                .backJade(crown, shadow: false),
                .fill(clapper, role: .cinnabarSeal),
                .backJade(body),
                .frontGlass(rim, shadow: true)
            ])

        case .help:
            // 玉璧问津 · Jade bi-disc with frosted lower glass arc and clean upward real-time hop
            let disc = g.circle(15.5, 12.5, 11.4)
            let lower = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 16.2, cornerRadius: 1.8)
            let hop = -2.2 * g.bump(t)
            let dotHop = -1.1 * g.bump(t)
            let qArc = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 12.5, y: 9.2))
                    p.addCurve(to: CGPoint(x: 15.5, y: 6.4), control1: CGPoint(x: 12.5, y: 7.4), control2: CGPoint(x: 13.8, y: 6.4))
                    p.addCurve(to: CGPoint(x: 18.5, y: 9.2), control1: CGPoint(x: 17.3, y: 6.4), control2: CGPoint(x: 18.5, y: 7.5))
                    p.addCurve(to: CGPoint(x: 15.5, y: 13.4), control1: CGPoint(x: 18.5, y: 11.4), control2: CGPoint(x: 15.5, y: 11.5))
                },
                translate: (0, hop)
            )
            let dot = g.circle(15.5, 17.4 + dotHop, g.lerp(1.5, 1.75, g.bump(t)))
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
            // 玉柄观镜 · Pure sculpted jade magnifying lens with frosted disc, specular arc & balanced jade handle
            let shiftX = g.lerp(0, -1.1, t)
            let shiftY = g.lerp(0, -0.9, t)
            let ls = g.lerp(1.0, 1.06, t)
            let cx = 13.6 + shiftX
            let cy = 10.6 + shiftY
            let pivot = CGPoint(x: cx, y: cy)
            var bezelRing = g.circle(cx, cy, 8.0)
            bezelRing.addPath(g.circle(cx, cy, 5.0))
            bezelRing = g.transformed(bezelRing, scaleX: ls, pivot: pivot)
            let lensDisc = g.transformed(g.circle(cx, cy, 5.4), scaleX: ls, pivot: pivot)
            let glintArc = g.transformed(
                Path { p in
                    p.addArc(center: pivot, radius: 3.1, startAngle: .degrees(200), endAngle: .degrees(260), clockwise: false)
                },
                scaleX: ls,
                pivot: pivot
            )
            let hMidX = cx + 7.9
            let hMidY = cy + 7.9
            let handle = g.transformed(
                g.rect(hMidX - 4.6, hMidY - 2.0, 9.2, 4.0, r: 2.0),
                rotateDeg: 45,
                pivot: CGPoint(x: hMidX, y: hMidY)
            )
            let cMidX = cx + 6.3
            let cMidY = cy + 6.3
            let collar = g.transformed(
                g.rect(cMidX - 1.7, cMidY - 2.2, 3.4, 4.4, r: 1.4),
                rotateDeg: 45,
                pivot: CGPoint(x: cMidX, y: cMidY)
            )
            return JadeIconScene(layers: [
                .backJade(handle),
                .ivory(lensDisc, opacity: 0.65),
                .frontGlass(lensDisc, shadow: false, outline: false),
                .stroke(glintArc, width: 1.5, role: .softLine, opacity: 0.78),
                .backJade(bezelRing, evenOdd: true),
                .frontGlass(collar, shadow: true)
            ])

        case .eye:
            // 青玉明眸 · Almond jade eye bezel with liquid-glass iris performing a natural real-time blink
            let blink = g.bump(t)
            let sy = max(0.25, 1.0 - 0.62 * blink)
            let eyeShape = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 3.6, y: 12.5))
                    p.addQuadCurve(to: CGPoint(x: 27.4, y: 12.5), control: CGPoint(x: 15.5, y: 2.2))
                    p.addQuadCurve(to: CGPoint(x: 3.6, y: 12.5), control: CGPoint(x: 15.5, y: 22.8))
                    p.closeSubpath()
                },
                scaleX: 1.0,
                scaleY: sy
            )
            let sclera = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 6.2, y: 12.5))
                    p.addQuadCurve(to: CGPoint(x: 24.8, y: 12.5), control: CGPoint(x: 15.5, y: 5.2))
                    p.addQuadCurve(to: CGPoint(x: 6.2, y: 12.5), control: CGPoint(x: 15.5, y: 19.8))
                    p.closeSubpath()
                },
                scaleX: 1.0,
                scaleY: sy
            )
            let iris = g.circle(15.5, 12.5, g.lerp(4.6, 5.1, blink))
            let pupil = g.circle(15.5, 12.5, g.lerp(2.2, 1.7, blink))
            return JadeIconScene(layers: [
                .backJade(eyeShape),
                .clipped(eyeShape, [
                    .ivory(sclera),
                    .frontGlass(iris, shadow: true),
                    .fill(pupil, role: .deepMark),
                    .fill(g.circle(14.1, 11.1, 1.0), role: .whiteMark)
                ])
            ])

        case .eyeSlash:
            // 掩眸云遮 · Almond jade eye narrowed beneath a crisp sweeping diagonal knockout slash
            let sy = g.lerp(1.0, 0.68, t)
            let eyeShape = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 3.6, y: 12.5))
                    p.addQuadCurve(to: CGPoint(x: 27.4, y: 12.5), control: CGPoint(x: 15.5, y: 2.2))
                    p.addQuadCurve(to: CGPoint(x: 3.6, y: 12.5), control: CGPoint(x: 15.5, y: 22.8))
                    p.closeSubpath()
                },
                scaleX: 1.0,
                scaleY: sy
            )
            let sclera = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 6.2, y: 12.5))
                    p.addQuadCurve(to: CGPoint(x: 24.8, y: 12.5), control: CGPoint(x: 15.5, y: 5.2))
                    p.addQuadCurve(to: CGPoint(x: 6.2, y: 12.5), control: CGPoint(x: 15.5, y: 19.8))
                    p.closeSubpath()
                },
                scaleX: 1.0,
                scaleY: sy
            )
            let iris = g.circle(15.5, 12.5, 4.4)
            let pupil = g.circle(15.5, 12.5, 2.0)
            let baseEye = JadeIconScene(layers: [
                .backJade(eyeShape),
                .clipped(eyeShape, [
                    .ivory(sclera),
                    .frontGlass(iris, shadow: true),
                    .fill(pupil, role: .deepMark)
                ])
            ])
            let sweep = g.lerp(0, 1.8, t)
            return baseEye.withSlash(
                from: (6.6 - sweep, 5.4 - sweep * 0.75),
                to: (24.4 + sweep, 19.6 + sweep * 0.75),
                width: 2.3,
                gap: 1.35,
                role: .cinnabarSeal,
                trimTo: 1.0
            )

        case .sortFilter:
            // 青玉漏筛 · Sculpted jade funnel with frosted upper collar & two staggered settling jade drops
            let funnel = g.poly([(4.6, 5.2), (26.4, 5.2), (18.4, 14.0), (18.4, 21.8), (12.6, 20.0), (12.6, 14.0)], radii: [1.8, 1.8, 1.2, 1.2, 1.2, 1.2])
            let rim = g.rect(4.2, g.lerp(3.4, 2.0, t), 22.6, 4.0, r: 1.9)
            let d1 = g.span(t, from: 0.0, to: 0.80)
            let d2 = g.span(t, from: 0.25, to: 1.0)
            let drop1Y = g.lerp(15.4, 19.2, d1)
            let drop2Y = g.lerp(11.4, 15.4, d2)
            return JadeIconScene(layers: [
                .backJade(funnel),
                .frontGlass(rim, shadow: true),
                .fill(g.circle(15.5, drop1Y, 1.45), role: .whiteMark),
                .fill(g.circle(15.5, drop2Y, 1.15), role: .whiteMark, opacity: g.lerp(0.45, 1.0, d2))
            ])

        case .sortOrder:
            // 阴阳双矢 · Vertically split jade bi-disc with white up-arrow on backJade & deep down-arrow on frontGlass
            let disc = g.circle(15.5, 12.5, 11.4)
            let rightHalf = g.rect(15.5, 1.0, 11.6, 23.0, r: 0)
            let shift = g.lerp(0, 1.6, t)
            let upShaft = g.polyline([(10.9, 17.6 - shift), (10.9, 9.6 - shift)])
            let upHead = g.arrowHead(tip: (10.9, 7.0 - shift), dir: (0, -1), length: 3.4, halfWidth: 2.4)
            let dnShaft = g.polyline([(20.1, 7.4 + shift), (20.1, 15.4 + shift)])
            let dnHead = g.arrowHead(tip: (20.1, 18.0 + shift), dir: (0, 1), length: 3.4, halfWidth: 2.4)
            return JadeIconScene(layers: [
                .backJade(disc),
                .clipped(disc, [
                    .frontGlass(rightHalf, outline: false)
                ]),
                .stroke(upShaft, width: 2.2, role: .whiteMark),
                .fill(upHead, role: .whiteMark),
                .stroke(dnShaft, width: 2.2, role: .deepMark),
                .fill(dnHead, role: .deepMark)
            ])

        case .swapHorizontal:
            // 双羽对易 · Opposing horizontal sculpted jade arrows revolving 180° to exchange places
            let rot = g.lerp(0, 180, t)
            let topShaft = g.transformed(g.rect(6.2, 6.4, 13.2, 3.2, r: 1.6), rotateDeg: rot)
            let topHead = g.transformed(g.arrowHead(tip: (24.8, 8.0), dir: (1, 0), length: 6.4, halfWidth: 4.2, corner: 0.6), rotateDeg: rot)
            let botShaft = g.transformed(g.rect(11.6, 15.4, 13.2, 3.2, r: 1.6), rotateDeg: rot)
            let botHead = g.transformed(g.arrowHead(tip: (6.2, 17.0), dir: (-1, 0), length: 6.4, halfWidth: 4.2, corner: 0.6), rotateDeg: rot)
            return JadeIconScene(layers: [
                .backJade(topShaft),
                .frontGlass(topHead, shadow: true),
                .backJade(botShaft),
                .frontGlass(botHead, shadow: true)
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
            // 竹玉简条 · Carved jade tablet with 3 ivory slip rows staggering smoothly across real time
            let board = g.rect(5.2, 2.4, 20.6, 20.2, r: kr)
            let s1 = g.lerp(0, 1.6, g.span(t, from: 0.0, to: 0.72))
            let s2 = g.lerp(0, 2.1, g.span(t, from: 0.14, to: 0.86))
            let s3 = g.lerp(0, 1.4, g.span(t, from: 0.28, to: 1.0))
            return JadeIconScene(layers: [
                .backJade(board),
                .frontGlass(g.rect(5.2, 15.2, 20.6, 7.4, radii: (1.6, 1.6, kr, kr))),
                .fill(g.circle(9.2, 7.4, 1.4), role: .whiteMark),
                .stroke(g.polyline([(12.6 + s1, 7.4), (21.6 + s1 * 0.35, 7.4)]), width: 2.0, role: .whiteMark),
                .fill(g.circle(9.2, 12.5, 1.4), role: .whiteMark),
                .stroke(g.polyline([(12.6 + s2, 12.5), (21.0 + s2 * 0.35, 12.5)]), width: 2.0, role: .whiteMark),
                .fill(g.circle(9.2, 17.6, 1.4), role: .deepMark),
                .stroke(g.polyline([(12.6 + s3, 17.6), (20.2 + s3 * 0.35, 17.6)]), width: 2.0, role: .deepMark)
            ])

        case .columns:
            // 三扇玉屏风 · Traditional 3-panel Chinese jade folding screen unfolding cleanly
            let spread = g.lerp(0, 1.8, t)
            let midLift = g.lerp(0, -1.3, t)
            let leftP = g.rect(4.2 - spread * 0.5, 3.6, 6.6, 17.8, r: 1.8)
            let midP = g.rect(12.2, 2.8 + midLift, 6.6, 19.4, r: 1.8)
            let rightP = g.rect(20.2 + spread * 0.5, 3.6, 6.6, 17.8, r: 1.8)
            return JadeIconScene(layers: [
                .backJade(leftP),
                .backJade(rightP),
                .frontGlass(midP, shadow: true),
                .ivory(g.rect(13.8, 5.4 + midLift, 3.4, 10.6, r: 0.9))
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

        case .copyRichFormat:
            // 锦笺双叠 · Layered twin jade slips unfolding to reveal rich typography "A", cinnabar swatch & formatted lines
            let fan = g.lerp(0, 1.3, t)
            let back = g.transformed(g.rect(10.8, 2.4, 14.2, 16.0, r: kr), translate: (fan, -fan * 0.7))
            let dx = -fan
            let dy = fan * 0.6
            let front = g.transformed(g.rect(6.0, 6.6, 14.2, 16.0, r: kr), translate: (dx, dy))
            let glyphA = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 8.6, y: 14.6))
                    p.addLine(to: CGPoint(x: 10.8, y: 9.6))
                    p.addLine(to: CGPoint(x: 13.0, y: 14.6))
                    p.move(to: CGPoint(x: 9.4, y: 13.0))
                    p.addLine(to: CGPoint(x: 12.2, y: 13.0))
                },
                translate: (dx, dy)
            )
            let swatch = g.circle(16.6 + dx, 11.8 + dy, g.lerp(1.5, 1.8, t))
            let rules = g.transformed(g.lines(x: 8.6, y: 17.6, widths: [8.8, 5.8], spacing: 2.6), translate: (dx, dy))
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 16.0),
                .frontGlass(front, shadow: true),
                .stroke(glyphA, width: 1.7, role: .deepMark),
                .fill(swatch, role: .cinnabarSeal),
                .stroke(rules, width: 1.5, role: .softLine)
            ])

        case .copyPath:
            // 径碑玉拓 · Layered twin jade cards with crisp breadcrumb path nodes & slash gliding on hover
            let shift = g.lerp(0, 1.1, t)
            let back = g.transformed(g.rect(10.6, 2.4, 14.4, 16.0, r: kr), translate: (shift, -shift * 0.75))
            let dx = -shift
            let dy = shift * 0.75
            let front = g.transformed(g.rect(6.0, 6.6, 14.4, 16.0, r: kr), translate: (dx, dy))
            let glyphPush = g.lerp(0, 0.7, t)
            let slash = g.transformed(
                g.polyline([(11.6, 17.8), (14.4, 11.4)]),
                translate: (dx + glyphPush, dy)
            )
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 16.0),
                .frontGlass(front, bandHeight: 16.0, shadow: true),
                .fill(g.circle(9.0 + dx + glyphPush, 14.6 + dy, 1.55), role: .cinnabarSeal),
                .stroke(slash, width: 2.1, role: .deepMark),
                .fill(g.circle(17.2 + dx + glyphPush, 14.6 + dy, 1.55), role: .deepMark)
            ])

        case .moveFolder:
            // 青玉移匣 · Opening ruyi jade folio receiving a sculpted rightward transfer arrow inside a clean knockout moat
            let back = g.ruyiFolderBack(x: 4.4, y: 2.6, w: 22.2, h: 19.8, tabW: 8.2, tabH: 2.8)
            let scroll = g.rect(7.6, g.lerp(8.6, 6.6, t), 15.8, 8.2, r: cr)
            let front = g.poly([
                (g.lerp(4.4, 5.8, t), g.lerp(8.4, 11.0, t)),
                (g.lerp(26.6, 27.6, t), g.lerp(8.4, 11.0, t)),
                (26.6, 22.4),
                (4.4, 22.4)
            ], radii: [1.8, 1.8, kr, kr])
            let shift = g.lerp(0, 2.4, t)
            let shaft = g.rect(4.6 + shift, 13.6, 10.6, 3.2, r: 1.6)
            let head = g.arrowHead(tip: (19.4 + shift, 15.2), dir: (1, 0), length: 5.4, halfWidth: 4.1, corner: 0.6)
            var moat = g.rect(3.4 + shift, 12.3, 12.6, 5.8, r: 2.8)
            moat.addPath(g.arrowHead(tip: (21.1 + shift, 15.2), dir: (1, 0), length: 7.4, halfWidth: 5.6, corner: 0.9))
            return JadeIconScene(layers: [
                .knockout(mask: moat, children: [
                    .backJade(back, bandHeight: 19.8),
                    .ivory(scroll),
                    .frontGlass(front, bandHeight: g.lerp(14.0, 11.4, t), shadow: true)
                ]),
                .backJade(shaft, shadow: true),
                .frontGlass(head, shadow: true)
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

        case .importFile:
            // 迎卷入匣 · Chamfered jade document receiving a sculpted incoming arrow through a clean knockout moat
            let page = g.poly([
                (8.8, 2.6), (19.6, 2.6), (24.8, 7.8), (24.8, 22.4), (8.8, 22.4)
            ], radii: [kr, 0.9, 0.9, kr, kr])
            let cornerFlap = g.poly([(19.0, 2.6), (24.8, 8.4), (19.0, 8.4)], radii: [0.6, 0.6, 1.2])
            let slide = g.lerp(0, 2.4, t)
            let shaft = g.rect(4.2 + slide, 12.6, 8.2, 3.2, r: 1.6)
            let head = g.arrowHead(tip: (16.2 + slide, 14.2), dir: (1, 0), length: 5.2, halfWidth: 3.9, corner: 0.55)
            var moat = g.rect(3.0 + slide, 11.4, 9.8, 5.6, r: 2.6)
            moat.addPath(g.arrowHead(tip: (17.8 + slide, 14.2), dir: (1, 0), length: 7.0, halfWidth: 5.4, corner: 0.85))
            return JadeIconScene(layers: [
                .knockout(mask: moat, children: [
                    .backJade(page, bandHeight: 19.8),
                    .stroke(g.lines(x: 14.8, y: 11.0, widths: [6.8, 5.2], spacing: 3.4), width: 1.6, role: .whiteMark),
                    .frontGlass(cornerFlap, shadow: true)
                ]),
                .backJade(shaft, shadow: true),
                .frontGlass(head, shadow: true)
            ])

        case .saveToDesk:
            // 玉盘纳卷 · Jade scroll card & descending arrow settling cleanly into a faceted WeavePivot desk platter
            let backCard = g.rect(6.2, 2.6, 18.6, 12.6, r: kr)
            let deskTray = g.poly([
                (4.4, 15.6), (7.6, 12.8), (23.4, 12.8), (26.6, 15.6), (26.6, 22.2), (4.4, 22.2)
            ], radii: [1.4, 1.5, 1.5, 1.4, kr, kr])
            let drop = g.lerp(0, 2.2, t)
            let shaft = g.polyline([(15.5, 5.2 + drop), (15.5, 10.6 + drop)])
            let head = g.arrowHead(tip: (15.5, 13.4 + drop), dir: (0, 1), length: 4.0, halfWidth: 3.2, corner: 0.5)
            return JadeIconScene(layers: [
                .backJade(backCard),
                .stroke(shaft, width: 2.3, role: .whiteMark),
                .fill(head, role: .whiteMark),
                .frontGlass(deskTray, shadow: true),
                .fill(g.rect(13.3, 17.8, 4.4, 1.8, r: 0.9), role: .cinnabarSeal)
            ])

        case .openExternal:
            // 破窗展卷 · Layered jade window cleanly cut by knockout moat as a sculpted diagonal arrow launches outward
            let body = g.rect(5.2, 5.0, 17.6, 17.6, r: kr)
            let screen = g.rect(7.6, 7.4, 12.8, 8.6, r: cr)
            let front = g.rect(5.2, 14.2, 17.6, 8.4, radii: (1.6, 1.6, kr, kr))
            let push = g.lerp(0, 1.8, t)
            let arrow = g.arrow(
                from: (15.0 + push * 0.5, 13.4 - push * 0.5),
                to: (25.8 + push, 2.6 - push),
                headLength: 5.2,
                headHalfWidth: 3.9,
                headCorner: 0.55
            )
            let shaftBody = arrow.shaft.strokedPath(StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            var moat = arrow.shaft.strokedPath(StrokeStyle(lineWidth: 5.4, lineCap: .round, lineJoin: .round))
            moat.addPath(g.arrowHead(tip: (27.2 + push, 1.2 - push), dir: (1, -1), length: 7.2, halfWidth: 5.4, corner: 0.85))
            return JadeIconScene(layers: [
                .knockout(mask: moat, children: [
                    .backJade(body),
                    .ivory(screen),
                    .frontGlass(front, shadow: true)
                ]),
                .backJade(shaftBody, shadow: true),
                .frontGlass(arrow.head, shadow: true)
            ])

        case .pin:
            // 玉簪虚影 · Tilted hollow-cut jade thumbtack poised above a level jade anchor bar
            let press = g.lerp(0, 1.8, t)
            let rot = g.lerp(22, 10, t)
            let pivot = CGPoint(x: 15.5, y: 12.8)
            var hollowBody = g.poly([
                (10.0, 3.8 + press), (21.0, 3.8 + press),
                (21.0, 7.6 + press), (18.8, 8.6 + press),
                (22.0, 15.4 + press), (9.0, 15.4 + press),
                (12.2, 8.6 + press), (10.0, 7.6 + press)
            ], radii: [2.0, 2.0, 1.2, 0.8, 1.6, 1.6, 0.8, 1.2])
            hollowBody.addPath(g.poly([
                (13.2, 7.8 + press), (17.8, 7.8 + press),
                (19.0, 13.2 + press), (12.0, 13.2 + press)
            ], r: 0.9))
            let body = g.transformed(hollowBody, rotateDeg: rot, pivot: pivot)
            let capRim = g.transformed(g.rect(10.0, 3.8 + press, 11.0, 3.8, r: 1.9), rotateDeg: rot, pivot: pivot)
            let needle = g.transformed(
                g.poly([(14.0, 15.0 + press), (17.0, 15.0 + press), (15.5, 21.2 + press * 0.45)], r: 0.5),
                rotateDeg: rot,
                pivot: pivot
            )
            let anchor = g.rect(10.6, 19.6, 9.8, 2.4, r: 1.2)
            return JadeIconScene(layers: [
                .backJade(needle),
                .backJade(body, evenOdd: true),
                .frontGlass(capRim, shadow: true),
                .frontGlass(anchor)
            ])

        case .pinFilled:
            // 玉簪定针 · Upright solid sculpted cinnabar-jade thumbtack pressing firmly into its anchor pad
            let press = g.lerp(0, 1.8, t)
            let cap = g.rect(9.6, 3.6 + press, 11.8, 4.8, r: 2.3)
            let body = g.poly([
                (11.6, 7.6 + press), (19.4, 7.6 + press),
                (22.4, 15.4 + press), (8.6, 15.4 + press)
            ], radii: [1.2, 1.2, 1.8, 1.8])
            let needle = g.poly([
                (14.0, 15.0 + press), (17.0, 15.0 + press), (15.5, 21.4 + press * 0.35)
            ], r: 0.5)
            let anchor = g.rect(9.8, 19.4, 11.4, 2.8, r: 1.4)
            return JadeIconScene(layers: [
                .backJade(needle),
                .backJade(body),
                .fill(g.circle(15.5, 11.8 + press, 1.7), role: .whiteMark),
                .frontGlass(cap, shadow: true),
                .frontGlass(anchor, shadow: true)
            ])

        case .pinOnScreen:
            // 悬屏玉钉 · Floating jade window plaque pinned at top-right by an angled thumbtack inside a knockout moat
            let windowBack = g.rect(4.4, 5.2, 19.4, 17.2, r: kr)
            let windowBody = g.rect(6.6, 9.6, 15.0, 10.6, r: cr)
            let press = g.lerp(0, 1.8, t)
            let dx = -press * 0.65
            let dy = press * 0.65
            let pivot = CGPoint(x: 22.4, y: 8.0)
            let pinCap = g.transformed(g.rect(18.6, 2.4, 7.6, 3.4, r: 1.7), translate: (dx, dy), rotateDeg: 35, pivot: pivot)
            let pinSkirt = g.transformed(
                g.poly([(19.8, 5.6), (25.0, 5.6), (26.6, 9.6), (18.2, 9.6)], r: 1.0),
                translate: (dx, dy),
                rotateDeg: 35,
                pivot: pivot
            )
            let pinTip = g.transformed(
                g.poly([(21.3, 9.4), (23.5, 9.4), (22.4, 13.8)], r: 0.4),
                translate: (dx, dy),
                rotateDeg: 35,
                pivot: pivot
            )
            let pinDot = g.transformed(g.circle(22.4, 7.6, 1.05), translate: (dx, dy), rotateDeg: 35, pivot: pivot)
            let moat = g.circle(22.2 + dx, 7.8 + dy, 6.2)
            return JadeIconScene(layers: [
                .knockout(mask: moat, children: [
                    .backJade(windowBack, bandHeight: 17.2),
                    .ivory(windowBody),
                    .fill(g.circle(7.8, 7.4, 0.95), role: .whiteMark),
                    .fill(g.circle(10.6, 7.4, 0.95), role: .whiteMark)
                ]),
                .backJade(pinTip),
                .backJade(pinSkirt),
                .fill(pinDot, role: .whiteMark),
                .frontGlass(pinCap, shadow: true)
            ])

        case .star:
            // 海棠玉星框 · Hollow carved jade begonia-star ring with slim frosted inner bevel revolving one petal
            let rot = g.lerp(0, 72, t)
            let s = g.lerp(1.0, 1.07, t)
            let pivot = CGPoint(x: 15.5, y: 13.5)
            var outerRing = g.star(cx: 15.5, cy: 13.5, points: 5, rOut: 11.2, rIn: 5.5, corner: 1.0)
            outerRing.addPath(g.star(cx: 15.5, cy: 13.5, points: 5, rOut: 6.2, rIn: 3.0, corner: 0.6))
            outerRing = g.transformed(outerRing, rotateDeg: rot, scaleX: s, pivot: pivot)
            var innerRim = g.star(cx: 15.5, cy: 13.5, points: 5, rOut: 7.1, rIn: 3.5, corner: 0.65)
            innerRim.addPath(g.star(cx: 15.5, cy: 13.5, points: 5, rOut: 5.2, rIn: 2.5, corner: 0.5))
            innerRim = g.transformed(innerRim, rotateDeg: rot, scaleX: s, pivot: pivot)
            return JadeIconScene(layers: [
                .backJade(outerRing, evenOdd: true),
                .frontGlass(innerRim, shadow: false, evenOdd: true)
            ])

        case .starFilled:
            // 海棠实玉星 · Rich solid multi-facet amber-jade star with frosted star core & cinnabar center jewel
            let rot = g.lerp(0, 72, t)
            let s = g.lerp(1.0, 1.08, t)
            let pivot = CGPoint(x: 15.5, y: 13.5)
            let big = g.transformed(
                g.star(cx: 15.5, cy: 13.5, points: 5, rOut: 11.2, rIn: 5.5, corner: 1.0),
                rotateDeg: rot,
                scaleX: s,
                pivot: pivot
            )
            let mid = g.transformed(
                g.star(cx: 15.5, cy: 13.5, points: 5, rOut: 6.8, rIn: 3.4, corner: 0.65),
                rotateDeg: rot,
                scaleX: s,
                pivot: pivot
            )
            return JadeIconScene(layers: [
                .backJade(big),
                .frontGlass(mid, shadow: true),
                .ivory(g.circle(15.5, 13.5, g.lerp(2.1, 2.4, t))),
                .fill(g.circle(15.5, 13.5, 1.25), role: .cinnabarSeal)
            ])

        case .trash:
            // 青玉鼎簏 · Fluted celadon vessel with rising ivory slip & tilting jade lid
            let back = g.poly([(7.6, 6.8), (23.4, 6.8), (22.2, 22.8), (8.8, 22.8)], radii: [0.8, 0.8, 2.6, 2.6])
            let slip = g.transformed(
                g.rect(10.8, g.lerp(11.6, 4.4, t), 9.4, 6.8, r: cr),
                rotateDeg: g.lerp(0, -8, t),
                pivot: CGPoint(x: 15.5, y: 10.0)
            )
            let front = g.poly([(6.8, 7.2), (24.2, 7.2), (22.4, 22.8), (8.6, 22.8)], radii: [1.3, 1.3, 2.6, 2.6])
            let lid = g.transformed(
                g.poly([(5.6, 7.0), (5.6, 4.4), (12.2, 4.4), (12.2, 2.0), (18.8, 2.0), (18.8, 4.4), (25.4, 4.4), (25.4, 7.0)], radii: [1.1, 1.1, 0.5, 0.9, 0.9, 0.5, 1.1, 1.1]),
                translate: (0, g.lerp(0, -2.4, t)),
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
            // 三珠玉串 · Sculpted jade capsule framing a uniform frosted glass face with 3 pulsing deep-carved beads
            let cap = g.rect(4.0, 6.8, 23.0, 11.4, r: 5.7)
            let face = g.rect(5.4, 8.2, 20.2, 8.6, r: 4.3)
            let b1 = -1.4 * g.dampedWave(t, cycles: 1.5)
            let b2 = -1.8 * g.dampedWaveLinear(g.span(t, from: 0.12, to: 1.0), cycles: 1.5)
            let b3 = -1.4 * g.dampedWaveLinear(g.span(t, from: 0.24, to: 1.0), cycles: 1.5)
            return JadeIconScene(layers: [
                .backJade(cap),
                .frontGlass(face, shadow: true),
                .fill(g.circle(9.6, 12.5 + b1, 1.75), role: .deepMark),
                .fill(g.circle(15.5, 12.5 + b2, 1.75), role: .deepMark),
                .fill(g.circle(21.4, 12.5 + b3, 1.75), role: .deepMark)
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
            // 玉钩 · Sculpted 2-layer Liquid-Glass Jade checkmark sweeping boldly upward on hover
            let lift = g.lerp(0, -0.7, t)
            let tailX = g.lerp(23.2, 24.8, t)
            let tailY = g.lerp(7.5, 5.9, t)
            let strokeStyle = StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round)
            let leftLeg = g.polyline([(7.8, 12.1 + lift), (13.2, 17.5 + lift)]).strokedPath(strokeStyle)
            let rightLeg = g.polyline([(13.2, 17.5 + lift), (tailX, tailY + lift)]).strokedPath(strokeStyle)
            return JadeIconScene(layers: [
                .backJade(leftLeg),
                .frontGlass(rightLeg, shadow: true)
            ])

        case .checkCircle:
            // 玉璧勾印 · Circular jade bi-disc + low frosted crescent + bold white checkmark strictly over backJade
            let disc = g.circle(15.5, 12.5, 11.4)
            let lower = g.frontPiece(
                leftCircle: (15.5, 12.5, 11.4),
                rightCircle: (15.5, 12.5, 11.4),
                chordY: g.lerp(19.2, 18.8, t),
                cornerRadius: 1.5
            )
            let chk = g.polyline([(10.0, 11.8), (13.8, 15.2), (g.lerp(21.0, 21.8, t), g.lerp(8.2, 7.2, t))])
            let s = g.lerp(1.0, 1.12, t)
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(lower),
                .stroke(g.transformed(chk, translate: (0, g.lerp(0, -0.5, t)), scaleX: s), width: 2.6, role: .whiteMark)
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
            // 回纹返步 · Sculpted curved jade return ribbon & tangent-locked frosted arrowhead (exact mirror of .redo)
            let rot = g.lerp(0, -20, t)
            let redoPivot = CGPoint(x: 16.0, y: 13.5)
            let undoPivot = CGPoint(x: 15.0, y: 13.5)
            let r: CGFloat = 7.0
            let rad1 = 315.0 * Double.pi / 180.0
            let endX = redoPivot.x + r * CGFloat(cos(rad1))
            let endY = redoPivot.y + r * CGFloat(sin(rad1))
            let tx = -CGFloat(sin(rad1))
            let ty = CGFloat(cos(rad1))
            let rawArc = Path { p in
                p.addArc(center: redoPivot, radius: r, startAngle: .degrees(115), endAngle: .degrees(315), clockwise: false)
            }
            let rawRibbon = rawArc.strokedPath(StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round))
            let rawHead = g.arrowHead(
                tip: (endX + tx * 4.3, endY + ty * 4.3),
                dir: (tx, ty),
                length: 5.8,
                halfWidth: 4.2,
                corner: 0.6
            )
            let mirroredRibbon = g.transformed(rawRibbon, scaleX: -1, scaleY: 1, pivot: JadeIconGeo.center)
            let mirroredHead = g.transformed(rawHead, scaleX: -1, scaleY: 1, pivot: JadeIconGeo.center)
            return JadeIconScene(layers: [
                .backJade(g.transformed(mirroredRibbon, rotateDeg: rot, pivot: undoPivot)),
                .frontGlass(g.transformed(mirroredHead, rotateDeg: rot, pivot: undoPivot), shadow: true)
            ])

        case .redo:
            // 回纹进步 · Sculpted curved jade forward ribbon & tangent-locked frosted arrowhead revolving smoothly
            let rot = g.lerp(0, 20, t)
            let pivot = CGPoint(x: 16.0, y: 13.5)
            let r: CGFloat = 7.0
            let rad1 = 315.0 * Double.pi / 180.0
            let endX = pivot.x + r * CGFloat(cos(rad1))
            let endY = pivot.y + r * CGFloat(sin(rad1))
            let tx = -CGFloat(sin(rad1))
            let ty = CGFloat(cos(rad1))
            let rawArc = Path { p in
                p.addArc(center: pivot, radius: r, startAngle: .degrees(115), endAngle: .degrees(315), clockwise: false)
            }
            let ribbon = rawArc.strokedPath(StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round))
            let head = g.arrowHead(
                tip: (endX + tx * 4.3, endY + ty * 4.3),
                dir: (tx, ty),
                length: 5.8,
                halfWidth: 4.2,
                corner: 0.6
            )
            return JadeIconScene(layers: [
                .backJade(g.transformed(ribbon, rotateDeg: rot, pivot: pivot)),
                .frontGlass(g.transformed(head, rotateDeg: rot, pivot: pivot), shadow: true)
            ])

        case .refresh:
            // 双弧玉轮 · Open dual-arc chasing jade reload cycle with opposing frosted arrowheads revolving 180°
            let rot = g.lerp(0, 180, t)
            let r: CGFloat = 8.4
            let rad1 = 305.0 * Double.pi / 180.0
            let endX = 15.5 + r * CGFloat(cos(rad1))
            let endY = 12.5 + r * CGFloat(sin(rad1))
            let tx = -CGFloat(sin(rad1))
            let ty = CGFloat(cos(rad1))
            let arc1 = Path { p in
                p.addArc(center: JadeIconGeo.center, radius: r, startAngle: .degrees(195), endAngle: .degrees(305), clockwise: false)
            }
            let ribbon1 = arc1.strokedPath(StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
            let head1 = g.arrowHead(
                tip: (endX + tx * 4.0, endY + ty * 4.0),
                dir: (tx, ty),
                length: 5.4,
                halfWidth: 3.9,
                corner: 0.55
            )
            let ribbon2 = g.transformed(ribbon1, rotateDeg: 180)
            let head2 = g.transformed(head1, rotateDeg: 180)
            return JadeIconScene(layers: [
                .backJade(g.transformed(ribbon1, rotateDeg: rot)),
                .backJade(g.transformed(ribbon2, rotateDeg: rot)),
                .frontGlass(g.transformed(head1, rotateDeg: rot), shadow: true),
                .frontGlass(g.transformed(head2, rotateDeg: rot), shadow: true)
            ])

        case .revertOriginal:
            // 溯初玉环 · Counter-clockwise full-history return arc encircling a fixed central origin seal
            let rot = g.lerp(0, -35, t)
            let r: CGFloat = 8.0
            let rad1 = 335.0 * Double.pi / 180.0
            let endX = 15.5 + r * CGFloat(cos(rad1))
            let endY = 12.5 + r * CGFloat(sin(rad1))
            let tx = -CGFloat(sin(rad1))
            let ty = CGFloat(cos(rad1))
            let cwArc = Path { p in
                p.addArc(center: JadeIconGeo.center, radius: r, startAngle: .degrees(65), endAngle: .degrees(335), clockwise: false)
            }
            let cwRibbon = cwArc.strokedPath(StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
            let cwHead = g.arrowHead(
                tip: (endX + tx * 3.6, endY + ty * 3.6),
                dir: (tx, ty),
                length: 5.0,
                halfWidth: 3.6,
                corner: 0.55
            )
            let ccwRibbon = g.transformed(cwRibbon, scaleX: -1, scaleY: 1)
            let ccwHead = g.transformed(cwHead, scaleX: -1, scaleY: 1)
            return JadeIconScene(layers: [
                .backJade(g.transformed(ccwRibbon, rotateDeg: rot)),
                .frontGlass(g.transformed(ccwHead, rotateDeg: rot), shadow: true),
                .frontGlass(g.circle(15.5, 12.5, 4.1), shadow: true),
                .fill(g.circle(15.5, 12.5, 1.85), role: .cinnabarSeal)
            ])

        case .resetTransform:
            // 归正四隅 · Four carved jade corner brackets converging inward as the central frosted square snaps upright
            let pinch = g.lerp(0, 1.5, t)
            let x0 = 5.6 + pinch, x1 = 25.4 - pinch
            let y0 = 3.2 + pinch, y1 = 21.8 - pinch
            let arm: CGFloat = 4.4
            var corners = Path()
            corners.addPath(g.polyline([(x0, y0 + arm), (x0, y0), (x0 + arm, y0)]))
            corners.addPath(g.polyline([(x1 - arm, y0), (x1, y0), (x1, y0 + arm)]))
            corners.addPath(g.polyline([(x0, y1 - arm), (x0, y1), (x0 + arm, y1)]))
            corners.addPath(g.polyline([(x1 - arm, y1), (x1, y1), (x1, y1 - arm)]))
            let brackets = corners.strokedPath(StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            let rot = g.lerp(18, 0, t)
            let centerCard = g.transformed(g.rect(10.5, 7.5, 10.0, 10.0, r: 2.0), rotateDeg: rot)
            return JadeIconScene(layers: [
                .backJade(brackets),
                .frontGlass(centerCard, shadow: true),
                .fill(g.circle(15.5, 12.5, g.lerp(1.5, 1.85, t)), role: .cinnabarSeal)
            ])

        case .arrowLeft:
            // 左矢玉圭 · Sculpted 2-layer Liquid-Glass Jade leftward arrow gliding cleanly
            let shift = g.lerp(0, -2.0, t)
            let shaft = g.rect(11.6 + shift, 10.6, 13.6, 3.8, r: 1.9)
            let head = g.arrowHead(tip: (5.8 + shift, 12.5), dir: (-1, 0), length: 7.6, halfWidth: 5.6, corner: 0.75)
            return JadeIconScene(layers: [
                .backJade(shaft),
                .frontGlass(head, shadow: true)
            ])

        case .arrowRight:
            // 右矢玉圭 · Sculpted 2-layer Liquid-Glass Jade rightward arrow gliding cleanly
            let shift = g.lerp(0, 2.0, t)
            let shaft = g.rect(5.8 + shift, 10.6, 13.6, 3.8, r: 1.9)
            let head = g.arrowHead(tip: (25.2 + shift, 12.5), dir: (1, 0), length: 7.6, halfWidth: 5.6, corner: 0.75)
            return JadeIconScene(layers: [
                .backJade(shaft),
                .frontGlass(head, shadow: true)
            ])

        case .arrowUp:
            // 上矢玉圭 · Sculpted 2-layer Liquid-Glass Jade upward arrow gliding cleanly
            let shift = g.lerp(0, -2.0, t)
            let shaft = g.rect(13.6, 8.6 + shift, 3.8, 13.6, r: 1.9)
            let head = g.arrowHead(tip: (15.5, 2.8 + shift), dir: (0, -1), length: 7.6, halfWidth: 5.6, corner: 0.75)
            return JadeIconScene(layers: [
                .backJade(shaft),
                .frontGlass(head, shadow: true)
            ])

        case .arrowDown:
            // 下矢玉圭 · Sculpted 2-layer Liquid-Glass Jade downward arrow gliding cleanly
            let shift = g.lerp(0, 2.0, t)
            let shaft = g.rect(13.6, 2.8 + shift, 3.8, 13.6, r: 1.9)
            let head = g.arrowHead(tip: (15.5, 22.2 + shift), dir: (0, 1), length: 7.6, halfWidth: 5.6, corner: 0.75)
            return JadeIconScene(layers: [
                .backJade(shaft),
                .frontGlass(head, shadow: true)
            ])

        case .chevronRight:
            // 右折玉角 · Two overlapping sculpted Liquid-Glass Jade arms gliding smoothly rightward
            let shift = g.lerp(0, 1.8, t)
            let armStyle = StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round)
            let upperArm = g.polyline([(12.1 + shift, 5.8), (18.9 + shift, 12.5)]).strokedPath(armStyle)
            let lowerArm = g.polyline([(18.9 + shift, 12.5), (12.1 + shift, 19.2)]).strokedPath(armStyle)
            return JadeIconScene(layers: [
                .backJade(upperArm),
                .frontGlass(lowerArm, shadow: true)
            ])

        case .chevronDown:
            // 下折玉角 · Two overlapping sculpted Liquid-Glass Jade arms gliding smoothly downward
            let shift = g.lerp(0, 1.8, t)
            let armStyle = StrokeStyle(lineWidth: 4.0, lineCap: .round, lineJoin: .round)
            let leftArm = g.polyline([(8.8, 9.1 + shift), (15.5, 15.9 + shift)]).strokedPath(armStyle)
            let rightArm = g.polyline([(15.5, 15.9 + shift), (22.2, 9.1 + shift)]).strokedPath(armStyle)
            return JadeIconScene(layers: [
                .backJade(leftArm),
                .frontGlass(rightArm, shadow: true)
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
            // 合璧玉扣 · Jade plaque with twin upper white channels refracting at the glass seam into a deep arrow
            let plaque = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let seamY: CGFloat = 13.4
            let upperClip = g.rect(5.2, 2.2, 20.6, seamY - 2.2, r: 0)
            let lowerGlass = g.rect(5.2, seamY, 20.6, 22.8 - seamY, radii: (1.8, 1.8, kr, kr))
            let pinch = g.lerp(0, 1.1, t)
            let leftBranch = Path { p in
                p.move(to: CGPoint(x: 10.4 + pinch, y: 6.6))
                p.addQuadCurve(to: CGPoint(x: 15.5, y: 12.2), control: CGPoint(x: 10.4 + pinch, y: 11.0))
                p.addLine(to: CGPoint(x: 15.5, y: seamY + 0.4))
            }
            let rightBranch = Path { p in
                p.move(to: CGPoint(x: 20.6 - pinch, y: 6.6))
                p.addQuadCurve(to: CGPoint(x: 15.5, y: 12.2), control: CGPoint(x: 20.6 - pinch, y: 11.0))
                p.addLine(to: CGPoint(x: 15.5, y: seamY + 0.4))
            }
            let stem = g.polyline([(15.5, seamY - 0.2), (15.5, 18.0 + pinch * 0.4)])
            let head = g.arrowHead(tip: (15.5, 20.8 + pinch * 0.4), dir: (0, 1), length: 3.6, halfWidth: 2.8)
            return JadeIconScene(layers: [
                .backJade(plaque),
                .clipped(upperClip, [
                    .stroke(leftBranch, width: 2.1, role: .whiteMark),
                    .stroke(rightBranch, width: 2.1, role: .whiteMark),
                    .fill(g.circle(10.4 + pinch, 6.6, 1.7), role: .whiteMark),
                    .fill(g.circle(20.6 - pinch, 6.6, 1.7), role: .whiteMark)
                ]),
                .frontGlass(lowerGlass),
                .clipped(lowerGlass, [
                    .stroke(stem, width: 2.2, role: .deepMark),
                    .fill(head, role: .deepMark)
                ])
            ])

        case .mergeComma:
            // 玉珠逗号合 · Twin jade slips converging inward around a frosted liquid-glass comma seal
            let pinch = g.lerp(0, 1.8, t)
            let s = g.lerp(1.0, 1.08, t)
            let leftSlip = g.rect(4.2 + pinch, 3.6, 7.6, 17.8, r: 2.0)
            let rightSlip = g.rect(19.2 - pinch, 3.6, 7.6, 17.8, r: 2.0)
            let badgeCenter = CGPoint(x: 15.5, y: 12.5)
            let moat = g.circle(15.5, 12.5, 6.4 * s)
            let badge = g.circle(15.5, 12.5, 5.2 * s)
            let commaDot = g.transformed(g.circle(15.7, 11.2, 1.85), scaleX: s, pivot: badgeCenter)
            let commaTail = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 17.1, y: 12.0))
                    p.addQuadCurve(to: CGPoint(x: 14.1, y: 15.7), control: CGPoint(x: 16.8, y: 14.9))
                },
                scaleX: s,
                pivot: badgeCenter
            )
            return JadeIconScene(layers: [
                .knockout(mask: moat, children: [
                    .backJade(leftSlip, bandHeight: 17.8),
                    .stroke(g.lines(x: 6.1 + pinch, y: 8.6, widths: [3.6, 2.8], spacing: 3.4), width: 1.5, role: .whiteMark),
                    .backJade(rightSlip, bandHeight: 17.8),
                    .stroke(g.lines(x: 21.1 - pinch, y: 8.6, widths: [3.6, 2.8], spacing: 3.4), width: 1.5, role: .whiteMark)
                ]),
                .frontGlass(badge, shadow: true),
                .fill(commaDot, role: .deepMark),
                .stroke(commaTail, width: 2.0, role: .deepMark)
            ])

        case .mergeSpace:
            // 留白玉桥合 · Twin jade slips converging inward around a frosted pill seal carrying the spacebar bracket
            let pinch = g.lerp(0, 1.8, t)
            let s = g.lerp(1.0, 1.07, t)
            let leftSlip = g.rect(4.2 + pinch, 3.6, 7.6, 17.8, r: 2.0)
            let rightSlip = g.rect(19.2 - pinch, 3.6, 7.6, 17.8, r: 2.0)
            let moat = g.transformed(g.rect(8.5, 6.7, 14.0, 11.6, r: 5.4), scaleX: s)
            let badge = g.transformed(g.rect(9.7, 7.9, 11.6, 9.2, r: 4.3), scaleX: s)
            let bracket = g.transformed(
                g.polyline([(12.2, 11.5), (12.2, 14.2), (18.8, 14.2), (18.8, 11.5)]),
                scaleX: s
            )
            return JadeIconScene(layers: [
                .knockout(mask: moat, children: [
                    .backJade(leftSlip, bandHeight: 17.8),
                    .stroke(g.lines(x: 6.1 + pinch, y: 8.6, widths: [3.6, 2.8], spacing: 3.4), width: 1.5, role: .whiteMark),
                    .backJade(rightSlip, bandHeight: 17.8),
                    .stroke(g.lines(x: 21.1 - pinch, y: 8.6, widths: [3.6, 2.8], spacing: 3.4), width: 1.5, role: .whiteMark)
                ]),
                .frontGlass(badge, shadow: true),
                .stroke(bracket, width: 2.1, role: .deepMark)
            ])

        case .locateFile:
            // 寻卷玉针 · Jade document with knockout-isolated frosted target reticle gliding smoothly into lock
            let page = g.rect(5.8, 2.4, 15.8, 19.8, r: kr)
            let tx = g.lerp(20.8, 18.6, t)
            let ty = g.lerp(16.8, 14.8, t)
            let moat = g.circle(tx, ty, 6.8)
            let target = g.circle(tx, ty, 5.5)
            let ticks = Path { p in
                p.move(to: CGPoint(x: tx, y: ty - 4.2)); p.addLine(to: CGPoint(x: tx, y: ty - 2.4))
                p.move(to: CGPoint(x: tx, y: ty + 2.4)); p.addLine(to: CGPoint(x: tx, y: ty + 4.2))
                p.move(to: CGPoint(x: tx - 4.2, y: ty)); p.addLine(to: CGPoint(x: tx - 2.4, y: ty))
                p.move(to: CGPoint(x: tx + 2.4, y: ty)); p.addLine(to: CGPoint(x: tx + 4.2, y: ty))
            }
            return JadeIconScene(layers: [
                .knockout(mask: moat, children: [
                    .backJade(page, bandHeight: 19.8),
                    .stroke(g.lines(x: 9.0, y: 6.6, widths: [9.2, 6.8], spacing: 3.2), width: 1.6, role: .whiteMark)
                ]),
                .frontGlass(target, shadow: true),
                .stroke(ticks, width: 1.6, role: .deepMark),
                .fill(g.circle(tx, ty, 1.7), role: .cinnabarSeal)
            ])

        case .hourglass:
            // 流沙玉漏 · Symmetrical carved jade hourglass with amber sand mounds revolving 180° on hover
            let rot = g.lerp(0, 180, t)
            let topCap = g.transformed(g.rect(7.2, 2.6, 16.6, 3.0, r: 1.5), rotateDeg: rot)
            let botCap = g.transformed(g.rect(7.2, 19.4, 16.6, 3.0, r: 1.5), rotateDeg: rot)
            let rawGlass = Path { p in
                p.move(to: CGPoint(x: 9.0, y: 5.0))
                p.addLine(to: CGPoint(x: 22.0, y: 5.0))
                p.addCurve(to: CGPoint(x: 17.0, y: 12.5), control1: CGPoint(x: 22.0, y: 9.4), control2: CGPoint(x: 17.0, y: 10.6))
                p.addCurve(to: CGPoint(x: 22.0, y: 20.0), control1: CGPoint(x: 17.0, y: 14.4), control2: CGPoint(x: 22.0, y: 15.6))
                p.addLine(to: CGPoint(x: 9.0, y: 20.0))
                p.addCurve(to: CGPoint(x: 14.0, y: 12.5), control1: CGPoint(x: 9.0, y: 15.6), control2: CGPoint(x: 14.0, y: 14.4))
                p.addCurve(to: CGPoint(x: 9.0, y: 5.0), control1: CGPoint(x: 14.0, y: 10.6), control2: CGPoint(x: 9.0, y: 9.4))
                p.closeSubpath()
            }
            let glassBody = g.transformed(rawGlass, rotateDeg: rot)
            let upperSand = g.transformed(g.poly([(11.0, 7.4), (20.0, 7.4), (15.5, 11.8)], r: 0.9), rotateDeg: rot)
            let lowerSand = g.transformed(g.poly([(15.5, 15.6), (20.6, 19.8), (10.4, 19.8)], r: 1.0), rotateDeg: rot)
            let grain = g.transformed(g.circle(15.5, 13.7, 1.05), rotateDeg: rot)
            return JadeIconScene(layers: [
                .frontGlass(glassBody, shadow: true),
                .clipped(glassBody, [
                    .fill(upperSand, role: .deepMark, opacity: 0.78),
                    .fill(lowerSand, role: .deepMark, opacity: 0.92),
                    .fill(grain, role: .cinnabarSeal)
                ]),
                .backJade(topCap),
                .backJade(botCap)
            ])

        case .skipPrevious:
            // 回简轻跃 · Sculpted jade rewind wedge gliding toward a frosted left vertical stop pillar
            let triShift = g.lerp(0, -1.6, t)
            let barShift = g.lerp(0, -0.9, t)
            let tri = g.transformed(g.poly([(25.2, 4.4), (12.4, 12.5), (25.2, 20.6)], r: 2.0), translate: (triShift, 0))
            let bar = g.rect(6.0 + barShift, 4.6, 4.2, 15.8, r: 2.0)
            return JadeIconScene(layers: [
                .backJade(tri),
                .frontGlass(bar, shadow: true),
                .fill(g.circle(8.1 + barShift, 12.5, 1.3), role: .cinnabarSeal)
            ])

        case .skipNext:
            // 越简轻跃 · Sculpted jade forward wedge gliding toward a frosted vertical stop pillar
            let triShift = g.lerp(0, 1.6, t)
            let barShift = g.lerp(0, 0.9, t)
            let tri = g.transformed(g.poly([(5.8, 4.4), (18.6, 12.5), (5.8, 20.6)], r: 2.0), translate: (triShift, 0))
            let bar = g.rect(20.8 + barShift, 4.6, 4.2, 15.8, r: 2.0)
            return JadeIconScene(layers: [
                .backJade(tri),
                .frontGlass(bar, shadow: true),
                .fill(g.circle(22.9 + barShift, 12.5, 1.3), role: .cinnabarSeal)
            ])

        case .playShuffle:
            // 交织玉带 · Crisscrossing S-curved jade ribbons with gliding arrowheads
            let shift = g.lerp(0, 1.3, t)
            let strokeStyle = StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
            let risingTrack = Path { p in
                p.move(to: CGPoint(x: 5.8, y: 17.6))
                p.addCurve(
                    to: CGPoint(x: 21.4 + shift * 0.5, y: 7.4),
                    control1: CGPoint(x: 12.4, y: 17.6),
                    control2: CGPoint(x: 14.8, y: 7.4)
                )
            }.strokedPath(strokeStyle)
            let fallingTrack = Path { p in
                p.move(to: CGPoint(x: 5.8, y: 7.4))
                p.addCurve(
                    to: CGPoint(x: 21.4 + shift * 0.5, y: 17.6),
                    control1: CGPoint(x: 12.4, y: 7.4),
                    control2: CGPoint(x: 14.8, y: 17.6)
                )
            }.strokedPath(strokeStyle)
            let topHead = g.arrowHead(
                tip: (25.6 + shift, 7.4),
                dir: (1, 0),
                length: 4.8,
                halfWidth: 3.3,
                corner: 0.45
            )
            let bottomHead = g.arrowHead(
                tip: (25.6 + shift, 17.6),
                dir: (1, 0),
                length: 4.8,
                halfWidth: 3.3,
                corner: 0.45
            )
            return JadeIconScene(layers: [
                .backJade(risingTrack),
                .backJade(topHead),
                .frontGlass(fallingTrack, shadow: true),
                .frontGlass(bottomHead, shadow: true)
            ])

        case .playSequential:
            // 序简玉行 · Ordered horizontal jade bars with a forward-gliding play arrow
            let shift = g.lerp(0, 1.4, t)
            let topBar = g.rect(5.4, 4.4, 19.6, 3.0, r: 1.5)
            let midBar = g.rect(5.4, 10.4, 15.2, 3.0, r: 1.5)
            let botBar = g.rect(5.4, 16.4, 15.4 + shift * 0.5, 3.0, r: 1.5)
            let head = g.arrowHead(
                tip: (25.4 + shift, 17.9),
                dir: (1, 0),
                length: 5.0,
                halfWidth: 3.4,
                corner: 0.45
            )
            return JadeIconScene(layers: [
                .backJade(topBar),
                .backJade(midBar),
                .frontGlass(botBar, shadow: true),
                .frontGlass(head, shadow: true)
            ])

        case .repeatAll:
            // 连环玉轨 · Symmetric rounded dual-track loop with opposing chasing arrowheads
            let shift = g.lerp(0, 1.2, t)
            let strokeStyle = StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
            let upperTrack = Path { p in
                p.move(to: CGPoint(x: 6.2, y: 12.2))
                p.addLine(to: CGPoint(x: 6.2, y: 9.4))
                p.addQuadCurve(to: CGPoint(x: 9.2, y: 6.6), control: CGPoint(x: 6.2, y: 6.6))
                p.addLine(to: CGPoint(x: 21.4 + shift * 0.5, y: 6.6))
            }.strokedPath(strokeStyle)
            let upperHead = g.arrowHead(
                tip: (25.4 + shift, 6.6),
                dir: (1, 0),
                length: 4.8,
                halfWidth: 3.3,
                corner: 0.45
            )
            let lowerTrack = Path { p in
                p.move(to: CGPoint(x: 24.8, y: 12.8))
                p.addLine(to: CGPoint(x: 24.8, y: 15.6))
                p.addQuadCurve(to: CGPoint(x: 21.8, y: 18.4), control: CGPoint(x: 24.8, y: 18.4))
                p.addLine(to: CGPoint(x: 9.6 - shift * 0.5, y: 18.4))
            }.strokedPath(strokeStyle)
            let lowerHead = g.arrowHead(
                tip: (5.6 - shift, 18.4),
                dir: (-1, 0),
                length: 4.8,
                halfWidth: 3.3,
                corner: 0.45
            )
            return JadeIconScene(layers: [
                .backJade(upperTrack),
                .backJade(upperHead),
                .frontGlass(lowerTrack, shadow: true),
                .frontGlass(lowerHead, shadow: true)
            ])

        case .repeatOne:
            // 独韵玉环 · Symmetric dual-track loop framing a crisp central numeral "1"
            let shift = g.lerp(0, 1.1, t)
            let scale = g.lerp(1.0, 1.10, t)
            let strokeStyle = StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
            let upperTrack = Path { p in
                p.move(to: CGPoint(x: 6.2, y: 11.8))
                p.addLine(to: CGPoint(x: 6.2, y: 8.8))
                p.addQuadCurve(to: CGPoint(x: 9.2, y: 6.0), control: CGPoint(x: 6.2, y: 6.0))
                p.addLine(to: CGPoint(x: 21.4 + shift * 0.5, y: 6.0))
            }.strokedPath(strokeStyle)
            let upperHead = g.arrowHead(
                tip: (25.4 + shift, 6.0),
                dir: (1, 0),
                length: 4.6,
                halfWidth: 3.1,
                corner: 0.45
            )
            let lowerTrack = Path { p in
                p.move(to: CGPoint(x: 24.8, y: 13.2))
                p.addLine(to: CGPoint(x: 24.8, y: 16.2))
                p.addQuadCurve(to: CGPoint(x: 21.8, y: 19.0), control: CGPoint(x: 24.8, y: 19.0))
                p.addLine(to: CGPoint(x: 9.6 - shift * 0.5, y: 19.0))
            }.strokedPath(strokeStyle)
            let lowerHead = g.arrowHead(
                tip: (5.6 - shift, 19.0),
                dir: (-1, 0),
                length: 4.6,
                halfWidth: 3.1,
                corner: 0.45
            )
            let numeralOne = g.scaleAt(
                g.polyline([(13.8, 10.6), (15.7, 9.3), (15.7, 15.7)]),
                scale
            )
            return JadeIconScene(layers: [
                .backJade(upperTrack),
                .backJade(upperHead),
                .frontGlass(lowerTrack, shadow: true),
                .frontGlass(lowerHead, shadow: true),
                .stroke(numeralOne, width: 2.1, role: .cinnabarSeal)
            ])

        case .clearRecent:
            // 拂晷净刻 · Amber jade sundial with sweeping glass wipe sector & bottom-right cinnabar clear seal
            let cx: CGFloat = 13.6
            let cy: CGFloat = 11.4
            let dialCenter = CGPoint(x: cx, y: cy)
            let outer = g.circle(cx, cy, 9.2)
            let face = g.circle(cx, cy, 6.6)
            let wipe = g.sector(cx: cx, cy: cy, startDeg: 0, sweepDeg: g.lerp(55, 195, t), r: 6.6)
            let hourHand = g.polyline([(cx, cy), (cx, cy - 3.8)])
            let minuteHand = g.transformed(
                g.polyline([(cx, cy), (cx + 3.8, cy)]),
                rotateDeg: g.lerp(0, 75, t),
                pivot: dialCenter
            )
            let baseClock = JadeIconScene(layers: [
                .backJade(outer),
                .ivory(face),
                .clipped(face, [
                    .frontGlass(wipe, shadow: false, outline: false)
                ]),
                .stroke(hourHand, width: 1.8, role: .deepMark),
                .stroke(minuteHand, width: 1.8, role: .deepMark),
                .fill(g.circle(cx, cy, 1.2), role: .deepMark)
            ])
            return baseClock.withCornerSeal(
                at: .bottomRight,
                radius: 4.9,
                gap: 1.35,
                role: .cinnabarSeal
            ) { center, _ in
                var xCross = Path()
                xCross.move(to: CGPoint(x: center.x - 1.9, y: center.y - 1.9))
                xCross.addLine(to: CGPoint(x: center.x + 1.9, y: center.y + 1.9))
                xCross.move(to: CGPoint(x: center.x + 1.9, y: center.y - 1.9))
                xCross.addLine(to: CGPoint(x: center.x - 1.9, y: center.y + 1.9))
                return [.stroke(xCross, width: 1.9, role: .whiteMark)]
            }

        case .clearUnpinned:
            // 释簪净卷 · Balanced cinnabar-jade thumbtack crossed by a symmetrically sweeping knockout clear slash
            let drop = g.lerp(0, 0.9, t)
            let sweep = g.lerp(0, 1.8, t)
            let cap = g.rect(9.8, 3.6 + drop, 11.4, 4.6, r: 2.2)
            let body = g.poly([
                (11.6, 7.6 + drop), (19.4, 7.6 + drop),
                (22.2, 15.2 + drop), (8.8, 15.2 + drop)
            ], radii: [1.2, 1.2, 1.8, 1.8])
            let needle = g.poly([
                (14.1, 14.8 + drop), (16.9, 14.8 + drop), (15.5, 21.8 + drop * 0.4)
            ], r: 0.5)
            let anchor = g.rect(10.6, 19.6, 9.8, 2.4, r: 1.2)
            let basePin = JadeIconScene(layers: [
                .backJade(needle),
                .backJade(body),
                .frontGlass(cap, shadow: true),
                .frontGlass(anchor)
            ])
            return basePin.withSlash(
                from: (6.6 - sweep, 4.8 - sweep * 0.85),
                to: (24.4 + sweep, 20.2 + sweep * 0.85),
                width: 2.3,
                gap: 1.4,
                role: .cinnabarSeal,
                trimTo: 1.0
            )

        case .batteryCharge:
            // 琥珀玉匣蓄能 · Amber-honey jade battery housing with surging glass charge bar & crisp bolt
            let s = g.springSettle(t)
            let body = g.rect(4.2, 5.4, 20.4, 14.2, r: kr)
            let cap = g.rect(24.0, 9.6, 2.8, 5.8, r: 1.2)
            let cavity = g.rect(6.4, 7.6, 16.0, 9.8, r: cr)
            let fillW = g.lerp(7.6, 14.2, s)
            let energyBar = g.rect(7.3, 8.4, fillW, 8.2, r: 1.2)
            let bolt = g.polyline([
                (15.6, 8.8), (12.8, 12.6), (16.0, 12.6), (13.6, 16.2)
            ])
            return JadeIconScene(layers: [
                .backJade(cap, shadow: false),
                .backJade(body, bandHeight: 14.2),
                .ivory(cavity),
                .frontGlass(energyBar, bandHeight: 8.2, shadow: true),
                .stroke(bolt, width: 1.9, role: .deepMark)
            ])

        case .volume:
            // 青玉音盂声波 · Sculpted jade acoustic vessel with staggered concentric sound-wave arcs
            let rWave1 = 1.3 * g.dampedWaveLinear(g.span(t, from: 0.0, to: 0.72), cycles: 1.0)
            let rWave2 = 1.7 * g.dampedWaveLinear(g.span(t, from: 0.16, to: 0.96), cycles: 1.0)
            let box = g.rect(5.2, 8.3, 5.8, 8.4, r: 1.8)
            let horn = g.poly([
                (9.4, 8.4), (16.4, 4.0), (16.4, 21.0), (9.4, 16.6)
            ], r: 1.6)
            let arc1 = Path { p in
                p.addArc(
                    center: CGPoint(x: 16.2, y: 12.5),
                    radius: 4.8 + rWave1,
                    startAngle: .degrees(-40),
                    endAngle: .degrees(40),
                    clockwise: false
                )
            }
            let arc2 = Path { p in
                p.addArc(
                    center: CGPoint(x: 16.2, y: 12.5),
                    radius: 8.4 + rWave2,
                    startAngle: .degrees(-44),
                    endAngle: .degrees(44),
                    clockwise: false
                )
            }
            return JadeIconScene(layers: [
                .backJade(box, bandHeight: 8.4),
                .frontGlass(horn, shadow: true),
                .stroke(arc1, width: 2.0, role: .deepMark),
                .stroke(arc2, width: 2.0, role: .accent)
            ])

        case .volumeMuted:
            // 静默玉盂 · Sculpted jade acoustic vessel crossed by a sweeping diagonal knockout mute slash
            let sweep = g.lerp(0, 1.6, t)
            let box = g.rect(6.4, 8.3, 5.8, 8.4, r: 1.8)
            let horn = g.poly([
                (10.6, 8.4), (17.6, 4.0), (17.6, 21.0), (10.6, 16.6)
            ], r: 1.6)
            let arc1 = Path { p in
                p.addArc(
                    center: CGPoint(x: 17.4, y: 12.5),
                    radius: 5.0,
                    startAngle: .degrees(-38),
                    endAngle: .degrees(38),
                    clockwise: false
                )
            }
            let baseSpeaker = JadeIconScene(layers: [
                .backJade(box, bandHeight: 8.4),
                .frontGlass(horn, shadow: true),
                .stroke(arc1, width: 1.9, role: .softLine)
            ])
            return baseSpeaker.withSlash(
                from: (6.6 - sweep, 4.8 - sweep * 0.7),
                to: (24.4 + sweep, 20.2 + sweep * 0.7),
                width: 2.2,
                gap: 1.5,
                role: .cinnabarSeal,
                trimTo: 1.0
            )

        case .microphone:
            // 玉管司声筒 · Hibiscus-jade studio microphone capsule with U-cradle & live pickup ripples
            let lift = -1.5 * g.bump(t)
            let tickShift = 1.35 * g.dampedWaveLinear(g.span(t, from: 0.1, to: 0.92), cycles: 1.0)
            let capsule = g.rect(11.3, 2.4 + lift, 8.4, 12.2, r: 4.2)
            let collar = g.rect(11.3, 8.6 + lift, 8.4, 6.0, radii: (1.5, 1.5, 4.2, 4.2))
            let grille = g.lines(x: 13.6, y: 5.0 + lift, widths: [3.8, 3.8], spacing: 2.3)
            let cradle = Path { p in
                p.addArc(
                    center: CGPoint(x: 15.5, y: 10.6),
                    radius: 6.8,
                    startAngle: .degrees(0),
                    endAngle: .degrees(180),
                    clockwise: false
                )
            }
            let stem = g.polyline([(15.5, 17.4), (15.5, 20.8)])
            let base = g.rect(10.5, 20.2, 10.0, 2.6, r: 1.3)
            let leftDot = g.circle(7.6 - tickShift * 0.6, 6.8, 1.25)
            let rightDot = g.circle(23.4 + tickShift * 0.6, 6.8, 1.25)
            return JadeIconScene(layers: [
                .backJade(capsule),
                .frontGlass(collar, shadow: true),
                .stroke(grille, width: 1.5, role: .whiteMark),
                .stroke(cradle, width: 2.2, role: .deepMark),
                .stroke(stem, width: 2.2, role: .deepMark),
                .backJade(base, shadow: false),
                .fill(leftDot, role: .cinnabarSeal),
                .fill(rightDot, role: .cinnabarSeal)
            ])

        case .microphoneMuted:
            // 缄声玉管 · Studio jade microphone silenced by a sweeping diagonal knockout slash
            let sweep = g.lerp(0, 1.6, t)
            let capsule = g.rect(11.3, 2.4, 8.4, 12.2, r: 4.2)
            let collar = g.rect(11.3, 8.6, 8.4, 6.0, radii: (1.5, 1.5, 4.2, 4.2))
            let grille = g.lines(x: 13.6, y: 5.0, widths: [3.8, 3.8], spacing: 2.3)
            let cradle = Path { p in
                p.addArc(
                    center: CGPoint(x: 15.5, y: 10.6),
                    radius: 6.8,
                    startAngle: .degrees(0),
                    endAngle: .degrees(180),
                    clockwise: false
                )
            }
            let stem = g.polyline([(15.5, 17.4), (15.5, 20.8)])
            let base = g.rect(10.5, 20.2, 10.0, 2.6, r: 1.3)
            let baseMic = JadeIconScene(layers: [
                .backJade(capsule),
                .frontGlass(collar, shadow: true),
                .stroke(grille, width: 1.5, role: .whiteMark),
                .stroke(cradle, width: 2.2, role: .deepMark),
                .stroke(stem, width: 2.2, role: .deepMark),
                .backJade(base, shadow: false)
            ])
            return baseMic.withSlash(
                from: (6.8 - sweep, 4.8 - sweep * 0.7),
                to: (24.2 + sweep, 20.2 + sweep * 0.7),
                width: 2.2,
                gap: 1.5,
                role: .cinnabarSeal,
                trimTo: 1.0
            )

        case .headphones:
            // 玉磬双耳 · Sculpted celadon headphone arch with dual jade earcups & resonant center bead
            let pulse = 1.15 * g.dampedWaveLinear(g.span(t, from: 0.0, to: 0.92), cycles: 1.0)
            let arch = Path { p in
                p.addArc(
                    center: CGPoint(x: 15.5, y: 12.8),
                    radius: 9.2,
                    startAngle: .degrees(-174),
                    endAngle: .degrees(-6),
                    clockwise: false
                )
            }
            let leftOuter = g.rect(4.6 + pulse * 0.55, 11.4, 5.4, 9.4, r: 2.4)
            let rightOuter = g.rect(21.0 - pulse * 0.55, 11.4, 5.4, 9.4, r: 2.4)
            let leftInner = g.rect(7.6 + pulse * 0.55, 12.4, 3.6, 7.4, r: 1.6)
            let rightInner = g.rect(19.8 - pulse * 0.55, 12.4, 3.6, 7.4, r: 1.6)
            let bead = g.circle(15.5, 16.0 - pulse * 0.6, 1.35)
            return JadeIconScene(layers: [
                .stroke(arch, width: 2.3, role: .deepMark),
                .backJade(leftOuter, bandHeight: 9.4),
                .backJade(rightOuter, bandHeight: 9.4),
                .frontGlass(leftInner, shadow: true),
                .frontGlass(rightInner, shadow: true),
                .fill(bead, role: .cinnabarSeal)
            ])

        case .wifi:
            // 玉扇涟波 · Sculpted jade fan silhouette with staggered concentric ripple arcs & acoustic pearl
            let w1 = 1.05 * g.dampedWaveLinear(g.span(t, from: 0.0, to: 0.68), cycles: 1.0)
            let w2 = 1.3 * g.dampedWaveLinear(g.span(t, from: 0.14, to: 0.84), cycles: 1.0)
            let w3 = 1.55 * g.dampedWaveLinear(g.span(t, from: 0.28, to: 0.98), cycles: 1.0)
            let origin = CGPoint(x: 15.5, y: 18.2)
            let fanBack = Path { p in
                p.addArc(center: origin, radius: 13.8, startAngle: .degrees(-136), endAngle: .degrees(-44), clockwise: false)
                p.addArc(center: origin, radius: 4.8, startAngle: .degrees(-44), endAngle: .degrees(-136), clockwise: true)
                p.closeSubpath()
            }
            let arc1 = Path { p in
                p.addArc(center: origin, radius: 6.2 + w1, startAngle: .degrees(-130), endAngle: .degrees(-50), clockwise: false)
            }
            let arc2 = Path { p in
                p.addArc(center: origin, radius: 9.6 + w2, startAngle: .degrees(-132), endAngle: .degrees(-48), clockwise: false)
            }
            let arc3 = Path { p in
                p.addArc(center: origin, radius: 13.0 + w3, startAngle: .degrees(-134), endAngle: .degrees(-46), clockwise: false)
            }
            let pearl = g.circle(15.5, 18.8, 2.6)
            return JadeIconScene(layers: [
                .backJade(fanBack),
                .stroke(arc1, width: 2.0, role: .whiteMark),
                .stroke(arc2, width: 2.0, role: .whiteMark),
                .stroke(arc3, width: 2.0, role: .deepMark),
                .frontGlass(pearl, shadow: true)
            ])

        case .wifiOffline:
            // 断波玉扇 · Sculpted jade wireless fan silenced by a sweeping diagonal knockout slash
            let sweep = g.lerp(0, 1.5, t)
            let origin = CGPoint(x: 15.5, y: 18.2)
            let fanBack = Path { p in
                p.addArc(center: origin, radius: 13.8, startAngle: .degrees(-136), endAngle: .degrees(-44), clockwise: false)
                p.addArc(center: origin, radius: 4.8, startAngle: .degrees(-44), endAngle: .degrees(-136), clockwise: true)
                p.closeSubpath()
            }
            let arc1 = Path { p in
                p.addArc(center: origin, radius: 6.2, startAngle: .degrees(-130), endAngle: .degrees(-50), clockwise: false)
            }
            let arc2 = Path { p in
                p.addArc(center: origin, radius: 9.6, startAngle: .degrees(-132), endAngle: .degrees(-48), clockwise: false)
            }
            let arc3 = Path { p in
                p.addArc(center: origin, radius: 13.0, startAngle: .degrees(-134), endAngle: .degrees(-46), clockwise: false)
            }
            let pearl = g.circle(15.5, 18.8, 2.6)
            let baseWifi = JadeIconScene(layers: [
                .backJade(fanBack),
                .stroke(arc1, width: 2.0, role: .whiteMark),
                .stroke(arc2, width: 2.0, role: .whiteMark),
                .stroke(arc3, width: 2.0, role: .softLine),
                .frontGlass(pearl, shadow: true)
            ])
            return baseWifi.withSlash(
                from: (6.4 - sweep, 4.6 - sweep * 0.7),
                to: (24.6 + sweep, 20.4 + sweep * 0.7),
                width: 2.2,
                gap: 1.5,
                role: .cinnabarSeal,
                trimTo: 1.0
            )

        case .focusQuiet:
            // 玄月静息 · Night-sky jade disc housing a sculpted crescent moon & quiet four-point star
            let s = g.springSettle(t)
            let disc = g.circle(15.5, 12.5, 10.6)
            let outerC = CGPoint(x: 15.0, y: 12.6)
            let outerR: CGFloat = 6.5
            let aBot: CGFloat = 35 * .pi / 180
            let aTop: CGFloat = 285 * .pi / 180
            let pBot = CGPoint(x: outerC.x + outerR * cos(aBot), y: outerC.y + outerR * sin(aBot))
            let pTop = CGPoint(x: outerC.x + outerR * cos(aTop), y: outerC.y + outerR * sin(aTop))
            let mid = CGPoint(x: (pBot.x + pTop.x) * 0.5, y: (pBot.y + pTop.y) * 0.5)
            let chordLen = hypot(pBot.x - pTop.x, pBot.y - pTop.y)
            let nx = (pBot.y - pTop.y) / chordLen
            let ny = -(pBot.x - pTop.x) / chordLen
            let offset: CGFloat = 1.9
            let innerC = CGPoint(x: mid.x + nx * offset, y: mid.y + ny * offset)
            let innerR = hypot(pTop.x - innerC.x, pTop.y - innerC.y)
            let innerStart = atan2(pTop.y - innerC.y, pTop.x - innerC.x)
            let innerEnd = atan2(pBot.y - innerC.y, pBot.x - innerC.x)
            let crescentRaw = Path { p in
                p.addArc(center: outerC, radius: outerR, startAngle: .radians(Double(aBot)), endAngle: .radians(Double(aTop)), clockwise: false)
                p.addArc(center: innerC, radius: innerR, startAngle: .radians(Double(innerStart)), endAngle: .radians(Double(innerEnd)), clockwise: true)
                p.closeSubpath()
            }
            let crescent = g.transformed(crescentRaw, rotateDeg: g.lerp(0, -10.0, s))
            let starR = g.lerp(2.2, 2.8, s)
            let starCenter = CGPoint(x: 19.6, y: 8.8 - g.lerp(0, 0.7, s))
            let star = Path { p in
                p.move(to: CGPoint(x: starCenter.x, y: starCenter.y - starR))
                p.addQuadCurve(to: CGPoint(x: starCenter.x + starR, y: starCenter.y), control: CGPoint(x: starCenter.x + starR * 0.22, y: starCenter.y - starR * 0.22))
                p.addQuadCurve(to: CGPoint(x: starCenter.x, y: starCenter.y + starR), control: CGPoint(x: starCenter.x + starR * 0.22, y: starCenter.y + starR * 0.22))
                p.addQuadCurve(to: CGPoint(x: starCenter.x - starR, y: starCenter.y), control: CGPoint(x: starCenter.x - starR * 0.22, y: starCenter.y + starR * 0.22))
                p.addQuadCurve(to: CGPoint(x: starCenter.x, y: starCenter.y - starR), control: CGPoint(x: starCenter.x - starR * 0.22, y: starCenter.y - starR * 0.22))
                p.closeSubpath()
            }
            let sealDot = g.circle(20.6, 13.0, 1.15)
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(crescent, shadow: true),
                .ivory(star, outline: false),
                .fill(sealDot, role: .cinnabarSeal)
            ])

        case .inputMethod:
            // 玉印字简 · Sculpted jade keycap tile with bilingual stroke glyph & revolving corner flip cue
            let s = g.springSettle(t)
            let baseTile = g.rect(4.8, 3.0, 21.4, 19.0, r: kr)
            let faceGlass = g.rect(6.8, 4.6, 17.4, 14.2, r: 1.8)
            let glyphA = g.polyline([
                (11.4, 15.2), (14.4, 7.6), (17.4, 15.2)
            ])
            let glyphBar = g.polyline([(12.5, 13.0), (16.3, 13.0)])
            let rotatedGlyph = g.transformed(glyphA, rotateDeg: g.lerp(0, 10.0, s), pivot: CGPoint(x: 14.4, y: 11.6))
            let rotatedBar = g.transformed(glyphBar, rotateDeg: g.lerp(0, 10.0, s), pivot: CGPoint(x: 14.4, y: 11.6))
            let badgeDot = g.circle(20.6, 8.2 + g.lerp(0, 2.2, s), 1.45)
            return JadeIconScene(layers: [
                .backJade(baseTile, bandHeight: 19.0),
                .frontGlass(faceGlass, bandHeight: 14.2, shadow: true),
                .stroke(rotatedGlyph, width: 1.9, role: .deepMark),
                .stroke(rotatedBar, width: 1.7, role: .deepMark),
                .fill(badgeDot, role: .cinnabarSeal)
            ])

        case .capsLock:
            // 青玉升符 · Sculpted jade key plaque with rising upward chevron arrow & locked baseline bar
            let s = g.springSettle(t)
            let lift = -1.6 * s
            let plaque = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let arrowHead = g.poly([
                (15.5, 5.2 + lift),
                (22.0, 12.2 + lift),
                (18.5, 12.2 + lift),
                (18.5, 15.4 + lift),
                (12.5, 15.4 + lift),
                (12.5, 12.2 + lift),
                (9.0, 12.2 + lift)
            ], r: 1.2)
            let lockBar = g.rect(10.6, 17.4, 9.8, 2.5, r: 1.2)
            return JadeIconScene(layers: [
                .backJade(plaque, bandHeight: 20.6),
                .frontGlass(arrowHead, shadow: true),
                .ivory(lockBar, outline: false)
            ])

        case .externalDrive:
            // 玄玉行匣 · Sculpted external jade enclosure with eject chevron & glowing status bead
            let s = g.springSettle(t)
            let body = g.rect(4.2, 4.4, 22.6, 16.2, r: kr)
            let bay = g.rect(6.2, 13.2, 18.6, 5.8, radii: (1.5, 1.5, 1.8, 1.8))
            let lift = -1.5 * s
            let ejectTri = g.poly([
                (15.5, 6.2 + lift),
                (19.6, 10.8 + lift),
                (11.4, 10.8 + lift)
            ], r: 1.0)
            let slotLine = g.polyline([(9.2, 16.1), (18.2, 16.1)])
            let statusLed = g.circle(21.4, 16.1, 1.25)
            return JadeIconScene(layers: [
                .backJade(body, bandHeight: 16.2),
                .frontGlass(bay, shadow: true),
                .ivory(ejectTri, outline: false),
                .stroke(slotLine, width: 1.8, role: .deepMark),
                .fill(statusLed, role: .cinnabarSeal)
            ])

        case .agentBot:
            // 灵枢玉傀 · Sculpted lavender-jade mechanical head with antenna pearl & luminous twin code-eyes
            let wave = g.dampedWaveLinear(g.span(t, from: 0.0, to: 0.94), cycles: 1.0)
            let antennaStem = g.polyline([(15.5, 5.4), (15.5, 2.8 - wave * 0.8)])
            let antennaPearl = g.circle(15.5, 2.4 - wave * 0.8, 1.55)
            let head = g.rect(5.2, 5.6, 20.6, 16.0, r: 3.4)
            let visor = g.rect(7.8, 8.6, 15.4, 8.0, r: 2.4)
            let leftEye = g.circle(12.0, 12.6, 1.55 + wave * 0.25)
            let rightEye = g.circle(19.0, 12.6, 1.55 + wave * 0.25)
            let mouth = g.polyline([(12.2, 18.8), (18.8, 18.8)])
            return JadeIconScene(layers: [
                .stroke(antennaStem, width: 2.0, role: .deepMark),
                .fill(antennaPearl, role: .cinnabarSeal),
                .backJade(head, bandHeight: 16.0),
                .frontGlass(visor, bandHeight: 8.0, shadow: true),
                .fill(leftEye, role: .deepMark),
                .fill(rightEye, role: .deepMark),
                .stroke(mouth, width: 1.6, role: .whiteMark)
            ])

        case .brightness:
            // 朝阳玉轮 · Sculpted amber-jade sun disc surrounded by 8 revolving luminous rays
            let s = g.springSettle(t)
            let center = CGPoint(x: 15.5, y: 12.5)
            let disc = g.circle(15.5, 12.5, 5.8)
            let core = g.circle(15.5, 12.5, 3.6)
            var raysRaw = Path()
            for idx in 0..<8 {
                let angle = Double(idx) * (.pi / 4.0)
                let innerR: CGFloat = 8.1
                let outerR: CGFloat = 10.6 + g.lerp(0, 0.7, s)
                raysRaw.move(to: CGPoint(x: center.x + innerR * CGFloat(cos(angle)), y: center.y + innerR * CGFloat(sin(angle))))
                raysRaw.addLine(to: CGPoint(x: center.x + outerR * CGFloat(cos(angle)), y: center.y + outerR * CGFloat(sin(angle))))
            }
            let rays = g.transformed(raysRaw, rotateDeg: g.lerp(0, 22.5, s))
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(core, shadow: true),
                .stroke(rays, width: 2.1, role: .deepMark)
            ])

        case .keyboardBacklight:
            // 键灯玉辉 · Sculpted jade keycap bar with glowing backlight arch & 5 rippling upward rays
            let w1 = 1.15 * g.dampedWaveLinear(g.span(t, from: 0.0, to: 0.78), cycles: 1.0)
            let w2 = 1.45 * g.dampedWaveLinear(g.span(t, from: 0.16, to: 0.96), cycles: 1.0)
            let keyBase = g.rect(5.0, 14.2, 21.0, 5.8, r: kr)
            let keyCap = g.rect(7.6, 15.2, 15.8, 3.4, r: 1.2)
            let glowArch = Path { p in
                p.addArc(center: CGPoint(x: 15.5, y: 14.4), radius: 7.2, startAngle: .degrees(-180), endAngle: .degrees(0), clockwise: false)
                p.closeSubpath()
            }
            let origin = CGPoint(x: 15.5, y: 13.4)
            let angles: [Double] = [-146, -118, -90, -62, -34]
            var rays = Path()
            for (idx, deg) in angles.enumerated() {
                let rad = deg * .pi / 180.0
                let boost = (idx == 2 ? w2 : w1)
                let r0: CGFloat = 7.6
                let r1: CGFloat = (idx == 2 ? 9.8 : 9.1) + boost
                rays.move(to: CGPoint(x: origin.x + r0 * CGFloat(cos(rad)), y: origin.y + r0 * CGFloat(sin(rad))))
                rays.addLine(to: CGPoint(x: origin.x + r1 * CGFloat(cos(rad)), y: origin.y + r1 * CGFloat(sin(rad))))
            }
            let centerBead = g.circle(15.5, 16.9, 1.15)
            return JadeIconScene(layers: [
                .backJade(glowArch, shadow: false),
                .backJade(keyBase),
                .frontGlass(keyCap, shadow: true),
                .stroke(rays, width: 2.0, role: .deepMark),
                .fill(centerBead, role: .cinnabarSeal)
            ])

        default:
            return nil
        }
    }
}
