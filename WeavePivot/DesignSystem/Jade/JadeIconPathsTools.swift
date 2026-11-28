import SwiftUI

extension JadeIconScene {
    // MARK: - Categories D (Flow & Toolbox: 18) & F (Screenshot Editor Tools: 9)

    static func toolsAndEditorScene(_ icon: JadeIconName, t: CGFloat) -> JadeIconScene? {
        let g = JadeIconGeo.self
        let kr = g.kr
        let cr = g.cr

        switch icon {

        // MARK: Category D — Flow & Toolbox Modules (15)

        case .ocr:
            // 窗棂拓字 · Chinese lattice brackets + ivory text lines + glowing translucent scan bar sweeping vertically
            let base = g.rect(4.6, 2.6, 21.8, 19.8, r: kr)
            let paper = g.rect(8.0, 5.6, 15.0, 13.8, r: cr)
            let scanY = 6.4 + 12.0 * (0.5 - 0.5 * cos(t * .pi))
            let scanBar = g.rect(5.4, scanY - 1.4, 20.2, 2.8, r: 1.4)
            return JadeIconScene(layers: [
                .backJade(base),
                .ivory(paper),
                .stroke(g.lines(x: 10.6, y: 9.2, widths: [9.8, 7.6, 9.2], spacing: 3.1), width: 1.7, role: .deepMark),
                .frontGlass(scanBar, shadow: true)
            ])

        case .textClean:
            // 玉简理行 · Jade slate with uneven text lines tidying smoothly & jade sparkle gliding right
            let slate = g.rect(4.8, 2.6, 21.4, 19.8, r: kr)
            let w1 = g.lerp(11.4, 13.4, t)
            let w2 = g.lerp(7.6, 13.4, t)
            let w3 = g.lerp(13.0, 10.4, t)
            let sparkX = g.lerp(20.4, 22.8, t)
            let sparkY = g.lerp(16.6, 14.4, t)
            let spark = g.transformed(
                g.star(cx: sparkX, cy: sparkY, points: 4, rOut: 3.2, rIn: 1.2, corner: 0.4),
                rotateDeg: g.lerp(0, 45, t),
                pivot: CGPoint(x: sparkX, y: sparkY)
            )
            return JadeIconScene(layers: [
                .backJade(slate),
                .frontGlass(g.rect(4.8, 14.4, 21.4, 8.0, radii: (1.6, 1.6, kr, kr))),
                .stroke(g.lines(x: 8.6, y: 7.4, widths: [w1, w2], spacing: 3.6), width: 2.0, role: .whiteMark),
                .stroke(g.lines(x: 8.6, y: 17.6, widths: [w3]), width: 2.0, role: .deepMark),
                .fill(spark, role: .cinnabarSeal)
            ])

        case .convert:
            // 太极流转 · Layered circular jade medallion with opposing exchange arrows rotating 180°
            let outer = g.circle(15.5, 12.5, 11.4)
            let inner = g.circle(15.5, 12.5, 7.6)
            let rot = g.lerp(0, 180, t)
            let a1 = g.arcArrow(fromDeg: 205, toDeg: 310, r: 4.5)
            let a2 = g.arcArrow(fromDeg: 25, toDeg: 130, r: 4.5)
            return JadeIconScene(layers: [
                .backJade(outer),
                .frontGlass(inner, shadow: true),
                .stroke(g.transformed(a1.arc, rotateDeg: rot), width: 2.0, role: .deepMark),
                .fill(g.transformed(a1.head, rotateDeg: rot), role: .deepMark),
                .stroke(g.transformed(a2.arc, rotateDeg: rot), width: 2.0, role: .deepMark),
                .fill(g.transformed(a2.head, rotateDeg: rot), role: .deepMark)
            ])

        case .split:
            // 玉屏分卷 · Jade window whose single ivory panel splits cleanly into two independent panes
            let body = g.rect(4.2, 3.2, 22.6, 18.6, r: kr)
            let head = g.rect(4.2, 3.2, 22.6, 4.6, radii: (kr, kr, 0, 0))
            let leftW = g.lerp(18.6, 8.6, t)
            let rightX = g.lerp(24.8, 16.2, t)
            let rightW = g.lerp(0.2, 8.6, t)
            return JadeIconScene(layers: [
                .backJade(body),
                .ivory(g.rect(6.2, 9.6, leftW, 10.0, r: cr)),
                .ivory(g.rect(rightX, 9.6, rightW, 10.0, r: cr), opacity: t),
                .stroke(g.lines(x: rightX + 1.8, y: 12.8, widths: [max(0, rightW - 3.6)]), width: 1.6, role: .accent, opacity: t),
                .frontGlass(head, shadow: true)
            ])

        case .compressImage:
            // 缩卷聚玉 · Jade canvas with inward diagonal corner arrows compressing snugly
            let body = g.rect(4.8, 2.6, 21.4, 19.8, r: kr)
            let push = g.lerp(0, 1.5, t)
            let s1 = g.polyline([(7.8 + push * 0.4, 5.6 + push * 0.4), (11.6 + push, 9.4 + push)])
            let h1 = g.arrowHead(tip: (13.6 + push, 11.4 + push), dir: (1, 1), length: 3.4, halfWidth: 2.5)
            let s2 = g.polyline([(23.2 - push * 0.4, 19.4 - push * 0.4), (19.4 - push, 15.6 - push)])
            let h2 = g.arrowHead(tip: (17.4 - push, 13.6 - push), dir: (-1, -1), length: 3.4, halfWidth: 2.5)
            return JadeIconScene(layers: [
                .backJade(body),
                .frontGlass(g.rect(4.8, 14.0, 21.4, 8.4, radii: (1.6, 1.6, kr, kr))),
                .stroke(s1, width: 2.1, role: .whiteMark),
                .fill(h1, role: .whiteMark),
                .stroke(s2, width: 2.1, role: .deepMark),
                .fill(h2, role: .deepMark)
            ])

        case .crop:
            // 雕窗裁框 · Overlapping carved L-shaped jade rulers sliding inward to tighten the frame
            let pinch = g.lerp(0, 1.2, t)
            let back = g.rect(5.2, 2.6, 20.6, 19.8, r: kr)
            let cropBox = g.rect(8.8 + pinch, 6.2 + pinch, 13.4 - pinch * 2, 12.6 - pinch * 2, r: 1.4)
            let l1 = g.polyline([(5.8, 6.6 + pinch), (22.2 - pinch, 6.6 + pinch), (22.2 - pinch, 21.8)])
            let l2 = g.polyline([(8.8 + pinch, 3.2), (8.8 + pinch, 18.4 - pinch), (25.2, 18.4 - pinch)])
            return JadeIconScene(layers: [
                .backJade(back),
                .frontGlass(cropBox, shadow: true),
                .stroke(l1, width: 2.2, role: .whiteMark),
                .stroke(l2, width: 2.2, role: .deepMark)
            ])

        case .eyedropper:
            // 玉露滴管 · Blue-water jade dropper tilting gently and forming a luminous hanging jade droplet
            let tilt = g.lerp(0, -8, t)
            let bulb = g.transformed(g.rect(17.6, 2.4, 6.4, 8.4, r: 3.2), rotateDeg: 45 + tilt, pivot: CGPoint(x: 20.8, y: 6.6))
            let collar = g.transformed(g.rect(14.8, 7.6, 8.2, 3.0, r: 1.4), rotateDeg: 45 + tilt, pivot: CGPoint(x: 18.9, y: 9.1))
            let tube = g.transformed(
                g.poly([(11.6, 9.6), (17.2, 9.6), (16.4, 21.6), (14.4, 23.6), (12.4, 21.6)], radii: [0.8, 0.8, 0.6, 1.0, 0.6]),
                rotateDeg: 45 + tilt,
                pivot: CGPoint(x: 14.4, y: 15.6)
            )
            let dropY = g.lerp(20.6, 22.8, t)
            let drop = g.circle(7.4, dropY, g.lerp(0.9, 2.0, t))
            return JadeIconScene(layers: [
                .backJade(bulb),
                .frontGlass(tube, shadow: true),
                .frontGlass(collar, shadow: true),
                .fill(drop, role: .accent, opacity: g.lerp(0.35, 1.0, t))
            ])

        case .jsonBraces:
            // 花括玉印 · Lavender jade plaque with sculpted `{ }` braces breathing outward around a jade bead
            let plaque = g.rect(4.8, 2.4, 21.4, 20.2, r: kr)
            let spread = g.lerp(0, 1.2, t)
            let leftBrace = Path { p in
                p.move(to: CGPoint(x: 12.6 - spread, y: 6.6))
                p.addQuadCurve(to: CGPoint(x: 10.4 - spread, y: 8.8), control: CGPoint(x: 10.4 - spread, y: 6.6))
                p.addLine(to: CGPoint(x: 10.4 - spread, y: 10.8))
                p.addQuadCurve(to: CGPoint(x: 8.4 - spread, y: 12.5), control: CGPoint(x: 10.4 - spread, y: 12.5))
                p.addQuadCurve(to: CGPoint(x: 10.4 - spread, y: 14.2), control: CGPoint(x: 10.4 - spread, y: 12.5))
                p.addLine(to: CGPoint(x: 10.4 - spread, y: 16.2))
                p.addQuadCurve(to: CGPoint(x: 12.6 - spread, y: 18.4), control: CGPoint(x: 10.4 - spread, y: 18.4))
            }
            let rightBrace = Path { p in
                p.move(to: CGPoint(x: 18.4 + spread, y: 6.6))
                p.addQuadCurve(to: CGPoint(x: 20.6 + spread, y: 8.8), control: CGPoint(x: 20.6 + spread, y: 6.6))
                p.addLine(to: CGPoint(x: 20.6 + spread, y: 10.8))
                p.addQuadCurve(to: CGPoint(x: 22.6 + spread, y: 12.5), control: CGPoint(x: 20.6 + spread, y: 12.5))
                p.addQuadCurve(to: CGPoint(x: 20.6 + spread, y: 14.2), control: CGPoint(x: 20.6 + spread, y: 12.5))
                p.addLine(to: CGPoint(x: 20.6 + spread, y: 16.2))
                p.addQuadCurve(to: CGPoint(x: 18.4 + spread, y: 18.4), control: CGPoint(x: 20.6 + spread, y: 18.4))
            }
            return JadeIconScene(layers: [
                .backJade(plaque),
                .frontGlass(g.rect(4.8, 14.2, 21.4, 8.4, radii: (1.6, 1.6, kr, kr))),
                .stroke(leftBrace, width: 2.1, role: .whiteMark),
                .stroke(rightBrace, width: 2.1, role: .whiteMark),
                .fill(g.circle(15.5, 12.5, g.lerp(1.5, 2.0, t)), role: .cinnabarSeal)
            ])

        case .regexSparkles:
            // 灵犀星芒 · Four-point lavender jade star rotating & shining with orbiting mini jade star
            let mainStar = g.transformed(
                g.star(cx: 14.0, cy: 13.0, points: 4, rOut: 10.2, rIn: 3.8, corner: 0.9),
                rotateDeg: g.lerp(0, 45, t),
                scaleX: g.lerp(1.0, 1.07, t),
                pivot: CGPoint(x: 14.0, y: 13.0)
            )
            let innerStar = g.transformed(
                g.star(cx: 14.0, cy: 13.0, points: 4, rOut: 5.0, rIn: 2.0, corner: 0.45),
                rotateDeg: g.lerp(0, 45, t),
                pivot: CGPoint(x: 14.0, y: 13.0)
            )
            let mini = g.transformed(
                g.star(cx: 23.0, cy: 6.4, points: 4, rOut: 4.0, rIn: 1.5, corner: 0.45),
                rotateDeg: g.lerp(0, -60, t),
                scaleX: g.lerp(0.92, 1.18, t),
                pivot: CGPoint(x: 23.0, y: 6.4)
            )
            return JadeIconScene(layers: [
                .backJade(mainStar),
                .frontGlass(innerStar),
                .frontGlass(mini, shadow: true)
            ])

        case .base64:
            // 玉码方印 · Lavender carved jade seal block with 2×2 binary tiles shimmering on hover
            let seal = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let flip = g.lerp(1.0, 0.78, sin(t * .pi))
            let t1 = g.rect(7.8, 5.0, 6.4, 6.4, r: 1.4)
            let t2 = g.transformed(g.rect(16.8, 5.0, 6.4, 6.4, r: 1.4), scaleX: flip, pivot: CGPoint(x: 20.0, y: 8.2))
            let t3 = g.transformed(g.rect(7.8, 13.8, 6.4, 6.4, r: 1.4), scaleX: flip, pivot: CGPoint(x: 11.0, y: 17.0))
            let t4 = g.rect(16.8, 13.8, 6.4, 6.4, r: 1.4)
            return JadeIconScene(layers: [
                .backJade(seal),
                .ivory(t1),
                .frontGlass(t2, shadow: true),
                .frontGlass(t3, shadow: true),
                .ivory(t4),
                .fill(g.circle(11.0, 8.2, 1.4), role: .deepMark),
                .fill(g.circle(20.0, 17.0, 1.4), role: .deepMark)
            ])

        case .broom:
            // 玉柄拂尘 · Traditional Chinese jade-handled whisk sweeping gracefully with damped arc
            let swing = 18.0 * g.dampedWave(t, cycles: 1.5)
            let dx: CGFloat = 1.9
            let pivot = CGPoint(x: 21.0 + dx, y: 4.4)
            let handle = g.transformed(g.polyline([(21.4 + dx, 3.8), (15.0 + dx, 11.4)]), rotateDeg: swing, pivot: pivot)
            let collar = g.transformed(g.rect(11.6 + dx, 10.6, 6.2, 3.0, r: 1.4), rotateDeg: 40 + swing, pivot: CGPoint(x: 14.7 + dx, y: 12.1))
            let tuft = g.transformed(
                g.poly([(11.6 + dx, 11.8), (18.4 + dx, 16.4), (11.6 + dx, 23.0), (5.0 + dx, 19.0)], radii: [1.6, 1.6, 2.2, 2.2]),
                rotateDeg: swing,
                pivot: pivot
            )
            return JadeIconScene(layers: [
                .stroke(handle, width: 2.8, role: .deepMark),
                .backJade(tuft),
                .frontGlass(collar, shadow: true),
                .stroke(g.transformed(g.polyline([(11.2 + dx, 15.8), (8.6 + dx, 19.6)]), rotateDeg: swing, pivot: pivot), width: 1.5, role: .whiteMark)
            ])

        case .power:
            // 玉环启枢 · Circular jade bi-disc with luminous vertical activation jade pillar
            let disc = g.circle(15.5, 12.5, 11.4)
            var arc = Path()
            arc.addArc(center: CGPoint(x: 15.5, y: 13.0), radius: 5.8, startAngle: .degrees(-52), endAngle: .degrees(232), clockwise: false)
            let lift = g.lerp(0, -1.2, t)
            let pillar = g.polyline([(15.5, 6.0 + lift), (15.5, 12.4 + lift)])
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 16.4, cornerRadius: 1.8)),
                .stroke(arc, width: 2.3, role: .whiteMark),
                .stroke(pillar, width: 2.6, role: .whiteMark)
            ])

        case .command:
            // 盘长中国结 · Sculpted Chinese endless knot (`盘长结`) with frosted glass center & smooth 90° turn
            let rot = g.lerp(0, 90, t)
            let s = g.lerp(1.0, 1.05, t)
            let outer = g.transformed(g.rect(6.2, 3.2, 18.6, 18.6, r: 4.4), rotateDeg: rot, scaleX: s)
            let loops: [(CGFloat, CGFloat)] = [(9.2, 6.2), (21.8, 6.2), (9.2, 18.8), (21.8, 18.8)]
            var knotLoops = Path()
            for (lx, ly) in loops {
                knotLoops.addPath(g.circle(lx, ly, 3.2))
            }
            let centerBox = g.transformed(g.rect(10.8, 7.8, 9.4, 9.4, r: 2.2), rotateDeg: rot, scaleX: s)
            return JadeIconScene(layers: [
                .backJade(outer),
                .frontGlass(g.transformed(knotLoops, rotateDeg: rot, scaleX: s)),
                .frontGlass(centerBox, shadow: true),
                .fill(g.circle(15.5, 12.5, g.lerp(1.7, 2.2, t)), role: .cinnabarSeal)
            ])

        case .bolt:
            // 蜜玉雷纹 · Layered honey-amber jade lightning bolt surging diagonally with frosted inner flash
            let pushX = g.lerp(0, 0.8, t), pushY = g.lerp(0, -1.2, t)
            let bolt = g.transformed(
                g.poly([(17.6, 1.8), (7.6, 13.6), (14.4, 13.6), (12.8, 23.2), (23.6, 11.0), (16.4, 11.0)], r: 1.1),
                translate: (pushX, pushY),
                scaleX: g.lerp(1.0, 1.07, t)
            )
            let flash = g.transformed(
                g.poly([(16.6, 5.4), (11.2, 12.0), (15.6, 12.0), (14.6, 18.6), (20.2, 12.2), (15.6, 12.2)], r: 0.7),
                translate: (pushX, pushY),
                scaleX: g.lerp(1.0, 1.07, t)
            )
            return JadeIconScene(layers: [
                .backJade(bolt),
                .frontGlass(flash, outline: false)
            ])

        case .laptop:
            // 折屏玉案 · Layered jade laptop screen + ivory canvas + opening frosted keyboard deck
            let screen = g.rect(6.2, 3.6, 18.6, 13.2, radii: (kr, kr, 1.0, 1.0))
            let canvas = g.rect(8.2, 5.6, 14.6, 9.2, r: cr)
            let deck = g.poly([
                (g.lerp(3.4, 2.8, t), 17.0),
                (g.lerp(27.6, 28.2, t), 17.0),
                (g.lerp(26.2, 26.8, t), 21.8),
                (g.lerp(4.8, 4.2, t), 21.8)
            ], radii: [1.0, 1.0, 2.0, 2.0])
            return JadeIconScene(layers: [
                .backJade(screen),
                .ivory(canvas),
                .stroke(g.lines(x: 10.6, y: 8.6, widths: [g.lerp(6.4, 9.6, t), 5.4]), width: 1.5, role: .accent),
                .frontGlass(deck, shadow: true)
            ])

        case .queue:
            // 玉简序列 · Three stepped amber jade slips advancing forward in sequential paste order
            let shift = g.lerp(0, 1.6, t)
            let topSlip = g.rect(4.6, 3.0, 21.8, 5.4, r: 1.8)
            let midSlip = g.rect(4.6 + shift * 0.4, 9.8, 21.8 - shift * 0.4, 5.4, r: 1.8)
            let botSlip = g.rect(4.6 + shift, 16.6, 21.8 - shift, 5.4, r: 1.8)
            return JadeIconScene(layers: [
                .backJade(topSlip),
                .ivory(midSlip, outline: true),
                .frontGlass(botSlip, shadow: true),
                .fill(g.circle(8.4 + shift, 19.3, 1.5), role: .cinnabarSeal),
                .stroke(g.lines(x: 11.8 + shift, y: 19.3, widths: [9.8 - shift]), width: 1.7, role: .deepMark)
            ])

        case .presets:
            // 织方玉册 · Layered lavender jade preset recipe cards fanning open with star crest
            let spread = g.lerp(0, 1.4, t)
            let backCard = g.transformed(
                g.rect(4.8, 2.6, 17.6, 19.2, r: kr),
                translate: (-spread * 0.4, -spread * 0.3),
                rotateDeg: g.lerp(0, -6, t)
            )
            let frontCard = g.rect(8.4 + spread * 0.3, 3.4 + spread * 0.2, 17.6, 19.2, r: kr)
            let starCrest = g.transformed(
                g.star(cx: 17.2 + spread * 0.3, cy: 11.4 + spread * 0.2, points: 4, rOut: 4.4, rIn: 1.9, corner: 0.45),
                rotateDeg: g.lerp(0, 45, t),
                pivot: CGPoint(x: 17.2 + spread * 0.3, y: 11.4 + spread * 0.2)
            )
            return JadeIconScene(layers: [
                .backJade(backCard, bandHeight: 19.2),
                .frontGlass(frontCard, bandHeight: 19.2, shadow: true),
                .ivory(starCrest, outline: true),
                .stroke(g.lines(x: 12.2 + spread * 0.3, y: 18.2 + spread * 0.2, widths: [10.0]), width: 1.6, role: .deepMark)
            ])

        case .actualSize:
            // 原寸玉尺 · Jade scale plaque with crisp `1 : 1` carved marks tightening cleanly
            let frame = g.rect(4.6, 3.2, 21.8, 18.6, r: kr)
            let pull = g.lerp(0, 0.7, t)
            let leftOne = g.polyline([(9.6 + pull, 9.6), (11.2 + pull, 8.2), (11.2 + pull, 16.4)])
            let rightOne = g.polyline([(18.8 - pull, 9.6), (20.4 - pull, 8.2), (20.4 - pull, 16.4)])
            return JadeIconScene(layers: [
                .backJade(frame),
                .frontGlass(g.rect(4.6, 14.4, 21.8, 7.4, radii: (1.6, 1.6, kr, kr))),
                .stroke(leftOne, width: 2.1, role: .whiteMark),
                .stroke(rightOne, width: 2.1, role: .whiteMark),
                .fill(g.circle(15.5, 10.4, 1.35), role: .whiteMark),
                .fill(g.circle(15.5, 15.0, 1.35), role: .deepMark)
            ])

        // MARK: Category F — Screenshot Editor Annotation Tools (9)

        case .cursor:
            // 玉羽指针 · Faceted carved jade pointer darting gently up-left with shadow separation
            let shift = g.lerp(0, -1.4, t)
            let body = g.transformed(
                g.poly([(7.4, 3.2), (23.6, 14.2), (16.4, 15.6), (13.0, 22.6)], radii: [1.4, 1.4, 0.8, 1.4]),
                translate: (shift, shift)
            )
            let wing = g.transformed(
                g.poly([(7.4, 3.2), (23.6, 14.2), (16.4, 15.6)], radii: [1.4, 1.4, 0.8]),
                translate: (shift, shift)
            )
            return JadeIconScene(layers: [
                .backJade(body),
                .frontGlass(wing, outline: false)
            ])

        case .rectShape:
            // 雕窗方框 · Layered frosted jade frame with 4 corner anchor pearls blooming
            let frame = g.rect(5.2, 4.2, 20.6, 16.6, r: kr)
            let inner = g.rect(8.4, 7.4, 14.2, 10.2, r: cr)
            let r = g.lerp(1.5, 2.1, t)
            return JadeIconScene(layers: [
                .backJade(frame),
                .frontGlass(inner),
                .ivory(g.circle(6.2, 5.2, r), outline: true),
                .ivory(g.circle(24.8, 5.2, r), outline: true),
                .ivory(g.circle(6.2, 19.8, r), outline: true),
                .ivory(g.circle(24.8, 19.8, r), outline: true)
            ])

        case .ovalShape:
            // 玉环椭镜 · Sculpted oval jade ring with frosted glass inner ellipse gently tilting
            let rot = g.lerp(0, -10, t)
            let outer = g.transformed(g.oval(15.5, 12.5, 11.4, 8.6), rotateDeg: rot)
            let inner = g.transformed(g.oval(15.5, 12.5, 7.4, 5.0), rotateDeg: rot)
            return JadeIconScene(layers: [
                .backJade(outer),
                .frontGlass(inner, shadow: true)
            ])

        case .arrowDiagonal:
            // 飞羽玉矢 · Sculpted diagonal jade shaft + frosted flying arrowhead darting up-right
            let push = g.lerp(0, 1.8, t)
            let shaft = g.transformed(g.rect(6.4, 10.6, 13.6, 3.8, r: 1.9), translate: (push * 0.7, -push * 0.7), rotateDeg: -45)
            let head = g.arrowHead(tip: (24.4 + push, 3.6 - push), dir: (1, -1), length: 8.6, halfWidth: 6.2)
            return JadeIconScene(layers: [
                .backJade(shaft),
                .frontGlass(head, shadow: true)
            ])

        case .pencil:
            // 狼毫玉管笔 · Traditional carved jade brush/pencil writing an ink stroke underneath
            let push = g.lerp(0, 1.5, t)
            let rot: CGFloat = 135
            let tip = g.transformed(
                g.poly([(20.6, 9.4), (21.6, 9.4), (27.6, 12.8), (21.6, 16.2), (20.6, 16.2)], radii: [0, 0, 1.0, 0, 0]),
                translate: (push, 0),
                rotateDeg: rot
            )
            let body = g.transformed(
                g.rect(7.2, 9.4, 14.4, 6.8, radii: (0.8, 0, 0, 0.8)),
                translate: (push, 0),
                rotateDeg: rot
            )
            let cap = g.transformed(
                g.rect(3.2, 9.4, 4.4, 6.8, r: 2.0),
                translate: (push, 0),
                rotateDeg: rot
            )
            let inkLine = g.polyline([(6.8, 22.8), (6.8 + g.lerp(3.2, 10.6, t), 22.8)])
            return JadeIconScene(layers: [
                .stroke(inkLine, width: 2.2, role: .deepMark, opacity: g.lerp(0.35, 1.0, t)),
                .frontGlass(tip, shadow: true),
                .backJade(body),
                .frontGlass(cap, shadow: true)
            ])

        case .stepBadge:
            // 玉珠序号 · Plump jade medallion with crisp `1` numeral & blooming outer halo ring
            let outer = g.circle(15.5, 12.5, g.lerp(10.8, 11.5, t))
            let inner = g.circle(15.5, 12.5, 7.6)
            let num = g.transformed(
                g.polyline([(13.6, 10.0), (15.6, 8.2), (15.6, 16.8)]),
                scaleX: g.lerp(1.0, 1.08, t)
            )
            let foot = g.polyline([(13.4, 16.8), (17.8, 16.8)])
            return JadeIconScene(layers: [
                .backJade(outer),
                .frontGlass(inner, shadow: true),
                .stroke(num, width: 2.2, role: .deepMark),
                .stroke(foot, width: 2.0, role: .deepMark)
            ])

        case .mosaic:
            // 冰裂青瓷纹 · Traditional Song celadon cracked-ice mosaic grid with shimmering frosted tiles
            let base = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let pulse = 0.82 + 0.18 * cos(t * .pi)
            return JadeIconScene(layers: [
                .backJade(base),
                .ivory(g.rect(7.2, 4.2, 5.0, 5.0, r: 1.0)),
                .frontGlass(g.rect(13.0, 4.2, 5.0, 5.0, r: 1.0), outline: false),
                .ivory(g.rect(18.8, 4.2, 5.0, 5.0, r: 1.0), opacity: pulse),
                .frontGlass(g.rect(7.2, 10.0, 5.0, 5.0, r: 1.0), outline: false),
                .ivory(g.rect(13.0, 10.0, 5.0, 5.0, r: 1.0)),
                .frontGlass(g.rect(18.8, 10.0, 5.0, 5.0, r: 1.0), outline: false),
                .ivory(g.rect(7.2, 15.8, 5.0, 5.0, r: 1.0), opacity: pulse),
                .frontGlass(g.rect(13.0, 15.8, 5.0, 5.0, r: 1.0), outline: false),
                .ivory(g.rect(18.8, 15.8, 5.0, 5.0, r: 1.0))
            ])

        case .highlighter:
            // 朱砂蜜玉笔 · Chisel-tip honey-amber jade brush locking seamlessly to its nib & painting a glowing sweep
            let slide = g.lerp(0, 1.8, t)
            let dx: CGFloat = 1.2
            let sweep = g.rect(5.4 + dx, 19.8, g.lerp(11.4, 18.6, t), 3.4, r: 1.7)
            let body = g.transformed(
                g.rect(10.8 + dx, 7.6, 13.8, 7.2, radii: (0.8, 2.2, 2.2, 0.8)),
                translate: (slide, -slide * 0.25),
                rotateDeg: -42
            )
            let nib = g.transformed(
                g.poly([(5.6 + dx, 12.6), (11.2 + dx, 8.2), (11.2 + dx, 14.2), (7.6 + dx, 14.6)], radii: [0.8, 0.4, 0.4, 0.8]),
                translate: (slide, -slide * 0.25),
                rotateDeg: -42
            )
            return JadeIconScene(layers: [
                .frontGlass(sweep, outline: false),
                .frontGlass(nib, shadow: true),
                .backJade(body)
            ])

        case .sticker:
            // 雕玉花贴 · Rounded hibiscus-jade sticker whose bottom-right corner peels upward revealing a jade gem
            let cut = g.lerp(6.2, 9.2, t)
            let card = g.poly([(5.2, 2.2), (25.8, 2.2), (25.8, 22.8 - cut), (25.8 - cut, 22.8), (5.2, 22.8)], radii: [kr, kr, 0.7, 0.7, kr])
            let peel = g.poly([(25.8, 22.8 - cut), (25.8 - cut, 22.8), (25.8 - cut, 22.8 - cut)], radii: [0.6, 0.6, 1.4])
            let flower = g.transformed(
                g.star(cx: 13.4, cy: 10.6, points: 5, rOut: 4.0, rIn: 2.1, corner: 0.6),
                rotateDeg: g.lerp(0, 36, t),
                pivot: CGPoint(x: 13.4, y: 10.6)
            )
            return JadeIconScene(layers: [
                .backJade(card),
                .ivory(flower),
                .fill(g.circle(13.4, 10.6, 1.3), role: .cinnabarSeal),
                .frontGlass(peel, shadow: true)
            ])

        default:
            return nil
        }
    }
}
