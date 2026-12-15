import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension JadeIconScene {
    /// Master router producing an animated 3-layer Liquid-Glass Jade scene at `progress ∈ [0, 1]`.
    public static func forIcon(_ icon: JadeIconName, progress t: CGFloat) -> JadeIconScene {
        let p = min(1, max(0, t))
        if let core = coreScene(icon, t: p) { return core }
        if let action = actionsScene(icon, t: p) { return action }
        if let content = contentAndSettingsScene(icon, t: p) { return content }
        if let tools = toolsAndEditorScene(icon, t: p) { return tools }
        return JadeIconScene(layers: [])
    }

    // MARK: - Category A (Core Workspace Modules)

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
        default:
            return nil
        }
    }
}
