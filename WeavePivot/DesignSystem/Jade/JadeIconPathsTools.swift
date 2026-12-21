import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension JadeIconScene {
    // MARK: - Categories D (Flow & Toolbox: 56) & F (Screenshot Editor Tools: 16)

    static func toolsAndEditorScene(_ icon: JadeIconName, t: CGFloat) -> JadeIconScene? {
        let g = JadeIconGeo.self
        let kr = g.kr
        let cr = g.cr

        switch icon {

        // MARK: Category D — Flow & Toolbox Modules (56)

        case .ocr:
            // 窗棂拓字 · Chinese lattice brackets + ivory text lines + glowing translucent scan bar sweeping evenly in real time
            let base = g.rect(4.6, 2.6, 21.8, 19.8, r: kr)
            let paper = g.rect(8.0, 5.6, 15.0, 13.8, r: cr)
            let u = g.unease(t)
            let scanY = 6.4 + 12.0 * (0.5 - 0.5 * cos(u * .pi))
            let scanBar = g.rect(5.4, scanY - 1.4, 20.2, 2.8, r: 1.4)
            return JadeIconScene(layers: [
                .backJade(base),
                .ivory(paper),
                .stroke(g.lines(x: 10.6, y: 9.2, widths: [9.8, 7.6, 9.2], spacing: 3.1), width: 1.7, role: .deepMark),
                .frontGlass(scanBar, shadow: true)
            ])

        case .textClean:
            // 玉简理行 · Jade slate with uneven ivory text lines tidying smoothly & knockout-moated cleaning sparkle
            let slate = g.rect(4.6, 2.6, 21.8, 19.8, r: kr)
            let paper = g.rect(7.0, 5.0, 17.0, 15.0, r: cr)
            let w1 = g.lerp(9.6, 12.4, t)
            let w2 = g.lerp(6.4, 12.4, t)
            let w3 = g.lerp(6.8, 8.2, t)
            let sheenX = g.lerp(6.4, 17.2, t)
            let sheen = g.rect(sheenX, 5.0, 4.8, 15.0, r: 1.0)
            let sparkX = g.lerp(21.4, 22.6, t)
            let sparkY = g.lerp(17.4, 16.4, t)
            let spark = g.transformed(
                g.star(cx: sparkX, cy: sparkY, points: 4, rOut: 3.6, rIn: 1.4, corner: 0.4),
                rotateDeg: g.lerp(0, 45, t),
                pivot: CGPoint(x: sparkX, y: sparkY)
            )
            let sparkMoat = g.circle(sparkX, sparkY, 4.5)
            let baseScene = JadeIconScene(layers: [
                .backJade(slate),
                .ivory(paper),
                .clipped(paper, [
                    .frontGlass(sheen, outline: false),
                    .stroke(g.lines(x: 9.2, y: 8.4, widths: [w1, w2], spacing: 3.6), width: 1.9, role: .deepMark),
                    .stroke(g.lines(x: 9.2, y: 15.6, widths: [w3]), width: 1.9, role: .softLine)
                ])
            ])
            return baseScene.withCornerSeal(
                mask: sparkMoat,
                opacity: 1.0,
                sealLayers: [
                    .fill(spark, role: .cinnabarSeal)
                ]
            )

        case .convert:
            // 太极流转 · Two staggered distinct jade & glass format tokens linked by opposing exchange arcs
            let orbit = g.lerp(0, 16, t)
            let cardA = g.transformed(g.rect(4.6, 2.8, 10.6, 10.6, r: kr), rotateDeg: orbit * 0.5)
            let cardB = g.transformed(g.rect(15.8, 11.6, 10.6, 10.6, r: kr), rotateDeg: orbit * 0.5)
            let circleMark = g.transformed(g.circle(9.9, 8.1, 2.5), rotateDeg: orbit * 0.5)
            let diamondMark = g.transformed(
                g.poly([(21.1, 14.2), (23.8, 16.9), (21.1, 19.6), (18.4, 16.9)], r: 0.55),
                rotateDeg: orbit * 0.5
            )
            let a1 = g.arcArrow(cx: 15.5, cy: 12.5, fromDeg: -74, toDeg: -16, r: 9.0)
            let a2 = g.arcArrow(cx: 15.5, cy: 12.5, fromDeg: 106, toDeg: 164, r: 9.0)
            let arcRot = g.lerp(0, 26, t)
            let arcStrokeStyle = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
            let a1Ribbon = g.transformed(Path { p in
                p.addPath(a1.arc.strokedPath(arcStrokeStyle))
                p.addPath(a1.head)
            }, rotateDeg: arcRot)
            let a2Ribbon = g.transformed(Path { p in
                p.addPath(a2.arc.strokedPath(arcStrokeStyle))
                p.addPath(a2.head)
            }, rotateDeg: arcRot)
            return JadeIconScene(layers: [
                .backJade(cardA),
                .fill(circleMark, role: .whiteMark),
                .frontGlass(cardB, shadow: true),
                .fill(diamondMark, role: .deepMark),
                .backJade(a1Ribbon, shadow: false),
                .backJade(a2Ribbon, shadow: false)
            ])

        case .split:
            // 玉屏分卷 · Jade window with twin clearly separated ivory panes widening smoothly around a central seam
            let expand = g.lerp(0, 0.9, t)
            let body = g.rect(4.2 - expand * 0.5, 3.0, 22.6 + expand, 19.0, r: kr)
            let head = g.rect(4.2 - expand * 0.5, 3.0, 22.6 + expand, 4.6, radii: (kr, kr, 0.8, 0.8))
            let leftPane = g.rect(6.0 - expand, 9.2, 8.4, 10.8, r: cr)
            let rightPane = g.rect(16.6 + expand, 9.2, 8.4, 10.8, r: cr)
            let divider = g.polyline([(15.5, 9.8), (15.5, 19.4)])
            return JadeIconScene(layers: [
                .backJade(body),
                .ivory(leftPane),
                .ivory(rightPane),
                .stroke(g.lines(x: 7.8 - expand, y: 12.6, widths: [4.8, 3.6], spacing: 3.2), width: 1.6, role: .softLine),
                .stroke(g.lines(x: 18.4 + expand, y: 12.6, widths: [4.8, 3.4], spacing: 3.2), width: 1.6, role: .deepMark),
                .stroke(divider, width: 1.6, role: .whiteMark),
                .frontGlass(head, shadow: true)
            ])

        case .compressImage:
            // 缩卷聚玉 · Framed miniature landscape picture squeezed by four inward-pinching corner arrowheads
            let body = g.rect(4.4, 2.8, 22.2, 19.4, r: kr)
            let squeeze = g.lerp(0, 1.3, t)
            let frameRect = g.rect(8.6 + squeeze * 0.65, 6.2 + squeeze * 0.65, 13.8 - squeeze * 1.3, 12.6 - squeeze * 1.3, r: 1.5)
            let picRect = g.rect(9.6 + squeeze * 0.65, 7.2 + squeeze * 0.65, 11.8 - squeeze * 1.3, 10.6 - squeeze * 1.3, r: 1.0)
            let mtn = g.poly([
                (9.4 + squeeze * 0.65, 18.0 - squeeze * 0.65),
                (13.2 + squeeze * 0.25, 12.2 + squeeze * 0.2),
                (16.2, 15.2),
                (18.6 - squeeze * 0.2, 13.0 + squeeze * 0.2),
                (21.6 - squeeze * 0.65, 18.0 - squeeze * 0.65)
            ], r: 0.7)
            let tlHead = g.arrowHead(tip: (8.6 + squeeze, 6.2 + squeeze), dir: (1, 1), length: 3.0, halfWidth: 2.0)
            let trHead = g.arrowHead(tip: (22.4 - squeeze, 6.2 + squeeze), dir: (-1, 1), length: 3.0, halfWidth: 2.0)
            let blHead = g.arrowHead(tip: (8.6 + squeeze, 18.8 - squeeze), dir: (1, -1), length: 3.0, halfWidth: 2.0)
            let brHead = g.arrowHead(tip: (22.4 - squeeze, 18.8 - squeeze), dir: (-1, -1), length: 3.0, halfWidth: 2.0)
            return JadeIconScene(layers: [
                .backJade(body),
                .frontGlass(frameRect, shadow: true),
                .ivory(picRect),
                .clipped(picRect, [
                    .backJade(mtn, shadow: false, outline: false),
                    .fill(g.circle(18.2 - squeeze * 0.35, 9.8 + squeeze * 0.3, 1.3), role: .cinnabarSeal)
                ]),
                .fill(tlHead, role: .whiteMark),
                .fill(trHead, role: .whiteMark),
                .fill(blHead, role: .whiteMark),
                .fill(brHead, role: .whiteMark)
            ])

        case .crop:
            // 雕窗裁框 · Interlocking sculpted L-shaped jade & glass crop blades tightening around an ivory aperture
            let p = g.lerp(0, 1.25, t)
            let aperture = g.rect(10.0 + p, 7.2 + p, 11.0 - p * 2, 10.6 - p * 2, r: 1.0)
            let upperL = g.poly([
                (4.6, 5.4 + p),
                (22.8 - p, 5.4 + p),
                (22.8 - p, 22.6),
                (19.4 - p, 22.6),
                (19.4 - p, 8.8 + p),
                (4.6, 8.8 + p)
            ], radii: [1.3, 1.6, 1.3, 1.3, 0.7, 1.3])
            let lowerL = g.poly([
                (8.2 + p, 2.4),
                (11.6 + p, 2.4),
                (11.6 + p, 16.2 - p),
                (26.4, 16.2 - p),
                (26.4, 19.6 - p),
                (8.2 + p, 19.6 - p)
            ], radii: [1.3, 1.3, 0.7, 1.3, 1.3, 1.6])
            let lowerMoat = g.poly([
                (7.2 + p, 1.6),
                (12.6 + p, 1.6),
                (12.6 + p, 15.2 - p),
                (27.2, 15.2 - p),
                (27.2, 20.6 - p),
                (7.2 + p, 20.6 - p)
            ], radii: [1.5, 1.5, 0.9, 1.5, 1.5, 1.8])
            return JadeIconScene(layers: [
                .ivory(aperture),
                .fill(g.circle(15.5, 12.5, 1.25), role: .cinnabarSeal),
                .knockout(mask: lowerMoat, children: [
                    .backJade(upperL)
                ]),
                .frontGlass(lowerL, shadow: true)
            ])

        case .eyedropper:
            // 玉露滴管 · Blue-water jade dropper rotating as one rigid assembly & forming a hanging jade droplet
            let angleDeg = 45.0 + g.lerp(0, -12.0, t)
            let pivot = CGPoint(x: 15.5, y: 12.5)
            let bulb = g.transformed(g.rect(12.6, 1.8, 5.8, 7.4, r: 2.9), rotateDeg: angleDeg, pivot: pivot)
            let collar = g.transformed(g.rect(11.4, 8.2, 8.2, 2.8, r: 1.3), rotateDeg: angleDeg, pivot: pivot)
            let tube = g.transformed(
                g.poly([(12.8, 10.6), (18.2, 10.6), (17.4, 19.8), (15.5, 22.0), (13.6, 19.8)], radii: [0.8, 0.8, 0.6, 1.0, 0.6]),
                rotateDeg: angleDeg,
                pivot: pivot
            )
            let rad = angleDeg * .pi / 180.0
            let tipX = pivot.x - 9.5 * sin(rad)
            let tipY = pivot.y + 9.5 * cos(rad)
            let drop = g.circle(tipX - 0.4, tipY + g.lerp(1.1, 2.3, t), g.lerp(1.0, 2.0, t))
            return JadeIconScene(layers: [
                .backJade(bulb),
                .frontGlass(tube, shadow: true),
                .frontGlass(collar, shadow: true),
                .fill(drop, role: .accent, opacity: g.lerp(0.45, 1.0, t))
            ])

        case .jsonBraces:
            // 花括玉印 · Lavender jade plaque with centered frosted tablet & deep-carved `{ }` braces breathing outward
            let plaque = g.rect(4.6, 2.4, 21.8, 20.2, r: kr)
            let tablet = g.rect(7.0, 4.8, 17.0, 15.4, r: 1.7)
            let spread = g.lerp(0, 1.0, t)
            let leftBrace = Path { p in
                p.move(to: CGPoint(x: 13.0 - spread, y: 7.4))
                p.addQuadCurve(to: CGPoint(x: 11.0 - spread, y: 9.4), control: CGPoint(x: 11.0 - spread, y: 7.4))
                p.addLine(to: CGPoint(x: 11.0 - spread, y: 11.0))
                p.addQuadCurve(to: CGPoint(x: 9.2 - spread, y: 12.5), control: CGPoint(x: 11.0 - spread, y: 12.5))
                p.addQuadCurve(to: CGPoint(x: 11.0 - spread, y: 14.0), control: CGPoint(x: 11.0 - spread, y: 12.5))
                p.addLine(to: CGPoint(x: 11.0 - spread, y: 15.6))
                p.addQuadCurve(to: CGPoint(x: 13.0 - spread, y: 17.6), control: CGPoint(x: 11.0 - spread, y: 17.6))
            }
            let rightBrace = Path { p in
                p.move(to: CGPoint(x: 18.0 + spread, y: 7.4))
                p.addQuadCurve(to: CGPoint(x: 20.0 + spread, y: 9.4), control: CGPoint(x: 20.0 + spread, y: 7.4))
                p.addLine(to: CGPoint(x: 20.0 + spread, y: 11.0))
                p.addQuadCurve(to: CGPoint(x: 21.8 + spread, y: 12.5), control: CGPoint(x: 20.0 + spread, y: 12.5))
                p.addQuadCurve(to: CGPoint(x: 20.0 + spread, y: 14.0), control: CGPoint(x: 20.0 + spread, y: 12.5))
                p.addLine(to: CGPoint(x: 20.0 + spread, y: 15.6))
                p.addQuadCurve(to: CGPoint(x: 18.0 + spread, y: 17.6), control: CGPoint(x: 20.0 + spread, y: 17.6))
            }
            return JadeIconScene(layers: [
                .backJade(plaque),
                .frontGlass(tablet, shadow: true),
                .stroke(leftBrace, width: 2.1, role: .deepMark),
                .stroke(rightBrace, width: 2.1, role: .deepMark),
                .fill(g.circle(15.5, 12.5, g.lerp(1.45, 1.95, t)), role: .cinnabarSeal)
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
            // 玉码方印 · Lavender cipher plaque with alternating dot-bar encoding rows & `=` pad rippling cleanly
            let plaque = g.rect(4.6, 2.6, 21.8, 19.8, r: kr)
            let header = g.rect(4.6, 2.6, 21.8, 4.4, radii: (kr, kr, 0.8, 0.8))
            let bed = g.rect(7.0, 8.2, 17.0, 12.0, r: cr)
            let w1 = g.dampedWaveLinear(g.span(t, from: 0.00, to: 0.65), cycles: 1.0)
            let w2 = g.dampedWaveLinear(g.span(t, from: 0.17, to: 0.82), cycles: 1.0)
            let w3 = g.dampedWaveLinear(g.span(t, from: 0.35, to: 1.00), cycles: 1.0)
            let row1Bar = g.polyline([(12.6 + w1 * 1.4, 10.6), (17.0 + w1 * 1.4, 10.6)])
            let row2Left = g.polyline([(8.8 - w2 * 1.0, 14.2), (12.8 - w2 * 1.0, 14.2)])
            let row2Right = g.polyline([(18.2 + w2 * 1.0, 14.2), (22.2 + w2 * 1.0, 14.2)])
            let row3Bar = g.polyline([(12.6 + w3 * 1.2, 17.8), (17.2 + w3 * 1.2, 17.8)])
            let eqPad = g.lines(x: 19.6, y: 17.0, widths: [2.6, 2.6], spacing: 1.6)
            return JadeIconScene(layers: [
                .backJade(plaque),
                .ivory(bed),
                .fill(g.circle(9.8, 10.6, 1.35 + w1 * 0.35), role: .deepMark),
                .stroke(row1Bar, width: 1.8, role: .deepMark),
                .fill(g.circle(20.6, 10.6, 1.35 + w1 * 0.35), role: .softLine),
                .stroke(row2Left, width: 1.8, role: .softLine),
                .fill(g.circle(15.5, 14.2, 1.4 + w2 * 0.4), role: .cinnabarSeal),
                .stroke(row2Right, width: 1.8, role: .deepMark),
                .fill(g.circle(9.8, 17.8, 1.35 + w3 * 0.35), role: .deepMark),
                .stroke(row3Bar, width: 1.8, role: .softLine),
                .stroke(eqPad, width: 1.5, role: .cinnabarSeal),
                .frontGlass(header, shadow: true),
                .fill(g.circle(8.2, 4.8, 1.0), role: .cinnabarSeal),
                .stroke(g.polyline([(11.2, 4.8), (22.0, 4.8)]), width: 1.6, role: .deepMark)
            ])

        case .broom:
            // 玉柄拂尘 · Balanced jade-handled whisk with plump tapered shaft & rigid unified pivot rattle
            let pivot = CGPoint(x: 15.5, y: 12.5)
            let angle = 34.0 + g.rattle(t, amplitude: 16.0, halfTurns: 3.0)
            let rawShaft = g.poly([
                (13.8, 1.4),
                (17.2, 1.4),
                (16.7, 11.4),
                (14.3, 11.4)
            ], radii: [1.7, 1.7, 0.7, 0.7])
            let rawCollar = g.rect(11.6, 10.2, 7.8, 3.2, r: 1.4)
            let rawTuft = g.poly([
                (12.2, 12.6),
                (18.8, 12.6),
                (20.6, 21.2),
                (10.4, 21.2)
            ], radii: [1.0, 1.0, 2.2, 2.2])
            let rawFlute1 = g.polyline([(13.8, 15.4), (13.1, 19.2)])
            let rawFlute2 = g.polyline([(17.2, 15.4), (17.9, 19.2)])
            let rawFinial = g.circle(15.5, 3.8, 1.1)
            let shiftX: CGFloat = 0.4
            let shaft = g.transformed(rawShaft, translate: (shiftX, 0), rotateDeg: angle, pivot: pivot)
            let collar = g.transformed(rawCollar, translate: (shiftX, 0), rotateDeg: angle, pivot: pivot)
            let tuft = g.transformed(rawTuft, translate: (shiftX, 0), rotateDeg: angle, pivot: pivot)
            let flute1 = g.transformed(rawFlute1, translate: (shiftX, 0), rotateDeg: angle, pivot: pivot)
            let flute2 = g.transformed(rawFlute2, translate: (shiftX, 0), rotateDeg: angle, pivot: pivot)
            let finial = g.transformed(rawFinial, translate: (shiftX, 0), rotateDeg: angle, pivot: pivot)
            return JadeIconScene(layers: [
                .backJade(shaft),
                .fill(finial, role: .cinnabarSeal),
                .backJade(tuft),
                .stroke(flute1, width: 1.6, role: .whiteMark),
                .stroke(flute2, width: 1.6, role: .whiteMark),
                .frontGlass(collar, shadow: true)
            ])

        case .power:
            // 玉环启枢 · Circular jade bi-disc housing a centered frosted medallion with deep-carved power ring & pillar
            let disc = g.circle(15.5, 12.5, 11.2)
            let inner = g.circle(15.5, 12.5, 8.2)
            var rawArc = Path()
            rawArc.addArc(center: CGPoint(x: 15.5, y: 13.0), radius: 4.8, startAngle: .degrees(-50), endAngle: .degrees(230), clockwise: false)
            let arc = g.transformed(rawArc, scaleX: g.lerp(1.0, 1.09, t), pivot: CGPoint(x: 15.5, y: 13.0))
            let lift = g.lerp(0, -1.7, t)
            let pillar = g.polyline([(15.5, 7.2 + lift), (15.5, 12.4 + lift)])
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(inner, shadow: true),
                .stroke(arc, width: 2.2, role: .deepMark),
                .stroke(pillar, width: 2.4, role: .deepMark),
                .fill(g.circle(15.5, 12.6 + lift, 1.1), role: .cinnabarSeal)
            ])

        case .command:
            // 盘长中国结 · Sculpted four-loop Pan-Chang / ⌘ knot with open corner loops & frosted square aperture
            let rot = g.lerp(0, 90, t)
            let s = g.lerp(1.0, 1.04, t)
            let loopCenters: [(CGFloat, CGFloat)] = [
                (8.6, 5.6), (22.4, 5.6), (8.6, 19.4), (22.4, 19.4)
            ]
            var rawLoops = Path()
            for (lx, ly) in loopCenters {
                rawLoops.addPath(g.circle(lx, ly, 3.8))
                rawLoops.addPath(g.circle(lx, ly, 1.5))
            }
            var rawCenter = g.rect(10.5, 7.5, 10.0, 10.0, r: 1.6)
            rawCenter.addPath(g.rect(13.1, 10.1, 4.8, 4.8, r: 0.9))
            return JadeIconScene(layers: [
                .backJade(g.transformed(rawLoops, rotateDeg: rot, scaleX: s), evenOdd: true),
                .frontGlass(g.transformed(rawCenter, rotateDeg: rot, scaleX: s), shadow: true, evenOdd: true)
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
            // 折屏玉案 · Hinged jade laptop whose screen bottom locks cleanly into the deck while opening upward
            let open = g.lerp(0, 1.1, t)
            let screen = g.rect(6.2, 3.6 - open, 18.6, 14.0 + open, radii: (kr, kr, 1.0, 1.0))
            let canvas = g.rect(8.2, 5.6 - open * 0.85, 14.6, 9.6 + open * 0.85, r: cr)
            let widen = g.lerp(0, 0.9, t)
            let deck = g.poly([
                (3.8 - widen, 16.8),
                (27.2 + widen, 16.8),
                (26.0 + widen, 21.8),
                (5.0 - widen, 21.8)
            ], radii: [1.0, 1.0, 2.0, 2.0])
            return JadeIconScene(layers: [
                .backJade(screen),
                .ivory(canvas),
                .stroke(g.lines(x: 10.4, y: 8.6 - open * 0.5, widths: [g.lerp(6.4, 10.2, t), g.lerp(4.8, 8.2, t)], spacing: 3.0), width: 1.5, role: .accent),
                .frontGlass(deck, shadow: true),
                .stroke(g.polyline([(13.2, 19.3), (17.8, 19.3)]), width: 1.5, role: .deepMark)
            ])

        case .queue:
            // 玉简序列 · Three staggered fixed-width amber jade slips stepping smoothly forward in paste order
            let shift = g.lerp(0, 1.4, t)
            let topSlip = g.rect(4.6 + shift * 0.35, 3.0, 18.0, 5.2, r: 1.7)
            let midSlip = g.rect(6.2 + shift * 0.65, 9.8, 18.0, 5.2, r: 1.7)
            let botSlip = g.rect(7.8 + shift, 16.6, 18.0, 5.2, r: 1.7)
            let headCue = g.arrowHead(tip: (12.4 + shift, 19.2), dir: (1, 0), length: 2.6, halfWidth: 1.8)
            return JadeIconScene(layers: [
                .backJade(topSlip),
                .stroke(g.lines(x: 7.4 + shift * 0.35, y: 5.6, widths: [10.4]), width: 1.6, role: .whiteMark),
                .ivory(midSlip, outline: true),
                .stroke(g.lines(x: 9.0 + shift * 0.65, y: 12.4, widths: [11.2]), width: 1.6, role: .softLine),
                .frontGlass(botSlip, shadow: true),
                .fill(headCue, role: .cinnabarSeal),
                .stroke(g.lines(x: 14.0 + shift, y: 19.2, widths: [9.0]), width: 1.7, role: .deepMark)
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
            // 原寸玉尺 · Jade scale plaque housing a centered frosted tablet with unified `1 : 1` marks converging cleanly
            let frame = g.rect(4.4, 3.0, 22.2, 19.0, r: kr)
            let tablet = g.rect(6.8, 5.4, 17.4, 14.2, r: 1.6)
            let pull = g.lerp(0, 1.3, t)
            let dotR = g.lerp(1.25, 1.6, t)
            let leftOne = g.polyline([(9.2 + pull, 10.2), (11.0 + pull, 8.4), (11.0 + pull, 16.6)])
            let rightOne = g.polyline([(18.6 - pull, 10.2), (20.4 - pull, 8.4), (20.4 - pull, 16.6)])
            return JadeIconScene(layers: [
                .backJade(frame),
                .frontGlass(tablet, shadow: true),
                .stroke(leftOne, width: 2.1, role: .deepMark),
                .stroke(rightOne, width: 2.1, role: .deepMark),
                .fill(g.circle(15.5, 10.4, dotR), role: .cinnabarSeal),
                .fill(g.circle(15.5, 14.6, dotR), role: .cinnabarSeal)
            ])

        case .rotateClockwise:
            // 旋玉九十度 · Optically balanced centered jade plaque crowned by a sculpted clockwise 90° arc arrow
            let pivot = CGPoint(x: 15.5, y: 15.0)
            let rot = g.lerp(0, 28, t)
            let base = g.rect(9.3, 8.8, 12.4, 12.4, r: kr)
            let inner = g.transformed(g.rect(11.7, 11.2, 7.6, 7.6, r: cr), rotateDeg: rot, pivot: pivot)
            let arc = g.arcArrow(cx: 15.5, cy: 13.2, fromDeg: -162, toDeg: -18, r: 9.0)
            let arcRot = g.lerp(0, 22, t)
            let arcRibbon = g.transformed(Path { p in
                p.addPath(arc.arc.strokedPath(.init(lineWidth: 2.0, lineCap: .round, lineJoin: .round)))
                p.addPath(arc.head)
            }, rotateDeg: arcRot, pivot: CGPoint(x: 15.5, y: 13.2))
            return JadeIconScene(layers: [
                .backJade(base),
                .frontGlass(inner, shadow: true),
                .backJade(arcRibbon, shadow: false),
                .fill(g.circle(pivot.x, pivot.y, 1.35), role: .cinnabarSeal)
            ])

        case .flipHorizontal:
            // 对镜左右翻 · Twin horizontally mirrored jade wings converging across a sculpted vertical mirror spine
            let shift = g.lerp(0, 1.0, t)
            let leftWing = g.poly([(4.4 + shift, 19.8), (12.6 + shift, 4.4), (12.6 + shift, 20.6)], radii: [1.6, 1.4, 1.6])
            let rightWing = g.poly([(26.6 - shift, 19.8), (18.4 - shift, 4.4), (18.4 - shift, 20.6)], radii: [1.6, 1.4, 1.6])
            let spine = g.rect(14.7, 2.8, 1.6, 19.4, r: 0.8)
            return JadeIconScene(layers: [
                .backJade(leftWing),
                .frontGlass(rightWing, shadow: true),
                .backJade(spine, shadow: false),
                .fill(g.circle(15.5, 12.5, 1.5), role: .cinnabarSeal)
            ])

        case .flipVertical:
            // 对镜上下翻 · Twin vertically mirrored jade wings converging across a sculpted horizontal mirror spine
            let shift = g.lerp(0, 1.0, t)
            let topWing = g.poly([(6.4, 9.8 + shift), (24.6, 9.8 + shift), (15.5, 2.4 + shift)], radii: [1.6, 1.6, 1.4])
            let botWing = g.poly([(6.4, 15.2 - shift), (24.6, 15.2 - shift), (15.5, 22.6 - shift)], radii: [1.6, 1.6, 1.4])
            let spine = g.rect(4.6, 11.7, 21.8, 1.6, r: 0.8)
            return JadeIconScene(layers: [
                .backJade(topWing),
                .frontGlass(botWing, shadow: true),
                .backJade(spine, shadow: false),
                .fill(g.circle(15.5, 12.5, 1.5), role: .cinnabarSeal)
            ])

        case .foldCutHorizontal:
            // 横折裁玉刃 · Upper & lower jade panels pinching smoothly across a serrated horizontal fold-cut seam
            let pinch = g.lerp(0, 1.4, t)
            let upper = g.rect(4.4, 2.6 + pinch, 22.2, 7.2, radii: (kr, kr, 1.0, 1.0))
            let lower = g.rect(4.4, 15.2 - pinch, 22.2, 7.2, radii: (1.0, 1.0, kr, kr))
            let seam = g.polyline([(5.4, 12.5), (8.8, 11.3), (12.2, 13.7), (15.5, 11.3), (18.8, 13.7), (22.2, 11.3), (25.6, 12.5)])
            return JadeIconScene(layers: [
                .backJade(upper),
                .frontGlass(lower, shadow: true),
                .stroke(seam, width: 2.0, role: .cinnabarSeal),
                .stroke(g.lines(x: 7.8, y: 6.2 + pinch, widths: [15.4]), width: 1.5, role: .whiteMark),
                .stroke(g.lines(x: 7.8, y: 18.8 - pinch, widths: [11.2]), width: 1.5, role: .deepMark)
            ])

        case .foldCutVertical:
            // 纵折裁玉刃 · Left & right jade panels pinching smoothly across a serrated vertical fold-cut seam
            let pinch = g.lerp(0, 1.4, t)
            let leftPanel = g.rect(4.2 + pinch, 2.8, 8.4, 19.4, radii: (kr, 1.0, 1.0, kr))
            let rightPanel = g.rect(18.4 - pinch, 2.8, 8.4, 19.4, radii: (1.0, kr, kr, 1.0))
            let seam = g.polyline([(15.5, 3.8), (14.3, 6.7), (16.7, 9.6), (14.3, 12.5), (16.7, 15.4), (14.3, 18.3), (15.5, 21.2)])
            return JadeIconScene(layers: [
                .backJade(leftPanel),
                .frontGlass(rightPanel, shadow: true),
                .stroke(seam, width: 2.0, role: .cinnabarSeal),
                .stroke(g.polyline([(8.4 + pinch, 6.8), (8.4 + pinch, 18.2)]), width: 1.5, role: .whiteMark),
                .stroke(g.polyline([(22.6 - pinch, 6.8), (22.6 - pinch, 14.8)]), width: 1.5, role: .deepMark)
            ])

        case .pixelRuler:
            // 玉度直尺 · Diagonal carved celadon jade ruler with graduation ticks and sliding cinnabar vernier notch
            let rot: CGFloat = -36
            let bar = g.transformed(g.rect(4.3, 8.3, 22.4, 8.4, r: kr), rotateDeg: rot)
            let glaze = g.transformed(g.rect(4.3, 12.7, 22.4, 4.0, radii: (0.8, 0.8, kr, kr)), rotateDeg: rot)
            var ticks = Path()
            for (i, tx) in [8.0, 11.75, 15.5, 19.25, 23.0].enumerated() {
                let len: CGFloat = i % 2 == 0 ? 3.8 : 2.5
                ticks.move(to: CGPoint(x: tx, y: 8.6))
                ticks.addLine(to: CGPoint(x: tx, y: 8.6 + len))
            }
            let vernierX = g.lerp(11.6, 19.4, t)
            let vernier = g.transformed(g.circle(vernierX, 14.6, 1.5), rotateDeg: rot)
            return JadeIconScene(layers: [
                .backJade(bar),
                .frontGlass(glaze, shadow: false),
                .stroke(g.transformed(ticks, rotateDeg: rot), width: 1.7, role: .whiteMark),
                .fill(vernier, role: .cinnabarSeal)
            ])

        case .scrollCapture:
            // 卷轴长图截 · Tall jade scroll viewfinder whose inner parchment scrolls smoothly downward
            let scrollShift = g.lerp(0, 3.2, t)
            let body = g.rect(6.3, 1.6, 18.4, 21.8, r: kr)
            let topRoller = g.rect(4.8, 1.6, 21.4, 3.6, r: 1.6)
            let botRoller = g.rect(4.8, 19.8, 21.4, 3.6, r: 1.6)
            let aperture = g.rect(8.5, 5.4, 14.0, 14.2, r: cr)
            let downHead = g.arrowHead(tip: (15.5, 17.8 + g.lerp(0, 0.8, t)), dir: (0, 1), length: 3.4, halfWidth: 2.8)
            return JadeIconScene(layers: [
                .backJade(body),
                .ivory(aperture),
                .clipped(aperture, [
                    .stroke(g.lines(x: 10.6, y: 6.2 + scrollShift, widths: [9.8, 7.6, 9.2], spacing: 3.0), width: 1.5, role: .softLine),
                    .fill(downHead, role: .deepMark)
                ]),
                .frontGlass(topRoller, shadow: true),
                .frontGlass(botRoller, shadow: true)
            ])

        case .subjectCutout:
            // 玉剪灵抠影 · Checkered transparent backdrop tile with a floating foreground silhouette lifting free
            let lift = g.lerp(0, 1.4, t)
            let tile = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let head = g.circle(15.5 + lift * 0.5, 9.2 - lift * 0.6, 3.3)
            let shoulders = g.rect(10.0 + lift * 0.5, 13.6 - lift * 0.6, 11.0, 6.2, radii: (4.4, 4.4, 1.8, 1.8))
            let spark = g.transformed(
                g.star(cx: 22.0, cy: 6.0, points: 4, rOut: 2.8, rIn: 1.0, corner: 0.35),
                rotateDeg: g.lerp(0, 45, t),
                pivot: CGPoint(x: 22.0, y: 6.0)
            )
            return JadeIconScene(layers: [
                .backJade(tile),
                .ivory(g.rect(7.2, 4.2, 5.2, 5.2, r: 0.8), opacity: 0.62),
                .ivory(g.rect(18.6, 15.6, 5.2, 5.2, r: 0.8), opacity: 0.62),
                .ivory(g.rect(7.2, 15.6, 5.2, 5.2, r: 0.8), opacity: 0.32),
                .frontGlass(shoulders, shadow: true),
                .frontGlass(head, shadow: true),
                .fill(spark, role: .cinnabarSeal)
            ])

        case .imageStitch:
            // 双璧拼图版 · Twin framed jade photo panels sliding together seamlessly into one panorama
            let close = g.lerp(0, 1.3, t)
            let leftCard = g.rect(4.2 + close, 3.4, 10.2, 18.2, r: kr)
            let rightCard = g.rect(16.6 - close, 3.4, 10.2, 18.2, r: kr)
            let leftWindow = g.rect(6.0 + close, 5.4, 6.6, 14.2, r: cr)
            let rightWindow = g.rect(18.4 - close, 5.4, 6.6, 14.2, r: cr)
            let mtnL = g.poly([(5.6 + close, 19.8), (9.4 + close, 12.6), (13.2 + close, 19.8)], r: 0.8)
            let mtnR = g.poly([(17.8 - close, 19.8), (21.6 - close, 11.4), (25.4 - close, 19.8)], r: 0.8)
            return JadeIconScene(layers: [
                .backJade(leftCard),
                .ivory(leftWindow),
                .clipped(leftWindow, [
                    .fill(mtnL, role: .deepMark, opacity: 0.68),
                    .fill(g.circle(9.2 + close, 8.6, 1.6), role: .cinnabarSeal)
                ]),
                .frontGlass(rightCard, shadow: true),
                .ivory(rightWindow),
                .clipped(rightWindow, [
                    .fill(mtnR, role: .accent, opacity: 0.78)
                ])
            ])

        case .qrCode:
            // 玄玉方阵码 · Square jade QR plaque with 3 unmistakable finder squares and sweeping scan sheen
            let plaque = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let scanY = g.lerp(4.4, 17.8, t)
            return JadeIconScene(layers: [
                .backJade(plaque),
                .ivory(g.rect(7.4, 4.4, 6.4, 6.4, r: 1.1)),
                .fill(g.rect(9.4, 6.4, 2.4, 2.4, r: 0.4), role: .deepMark),
                .ivory(g.rect(17.2, 4.4, 6.4, 6.4, r: 1.1)),
                .fill(g.rect(19.2, 6.4, 2.4, 2.4, r: 0.4), role: .deepMark),
                .ivory(g.rect(7.4, 14.2, 6.4, 6.4, r: 1.1)),
                .fill(g.rect(9.4, 16.2, 2.4, 2.4, r: 0.4), role: .deepMark),
                .ivory(g.rect(17.2, 14.2, 2.6, 2.6, r: 0.5)),
                .ivory(g.rect(21.0, 14.2, 2.6, 2.6, r: 0.5)),
                .ivory(g.rect(17.2, 18.0, 6.4, 2.6, r: 0.5)),
                .frontGlass(g.rect(6.2, scanY, 18.6, 2.6, r: 1.2), shadow: true)
            ])

        case .textRedact:
            // 密文玉遮印 · Portrait amber jade page with visible text lines & high-contrast sweeping character redaction bars
            let board = g.rect(6.2, 2.2, 18.6, 20.6, r: kr)
            let slip = g.rect(8.4, 4.4, 14.2, 16.2, r: cr)
            let clasp = g.rect(11.4, 1.4, 8.2, 3.2, r: 1.3)
            let sweepW = g.lerp(7.2, 11.0, t)
            let redactBar = g.rect(10.0, 10.2, sweepW, 3.6, r: 0.9)
            let scrubCap = g.rect(10.0 + sweepW - 1.2, 9.6, 2.4, 4.8, r: 1.0)
            let lowerRedact = g.rect(10.0, 15.6, g.lerp(4.2, 6.2, t), 2.4, r: 0.7)
            return JadeIconScene(layers: [
                .backJade(board),
                .ivory(slip),
                .stroke(g.lines(x: 10.2, y: 7.4, widths: [10.6]), width: 1.6, role: .softLine),
                .fill(redactBar, role: .deepMark),
                .clipped(redactBar, [
                    .fill(g.circle(12.0, 12.0, 0.85), role: .whiteMark),
                    .fill(g.circle(14.8, 12.0, 0.85), role: .whiteMark),
                    .fill(g.circle(17.6, 12.0, 0.85), role: .whiteMark)
                ]),
                .fill(lowerRedact, role: .deepMark),
                .stroke(g.polyline([(17.8, 16.8), (20.8, 16.8)]), width: 1.6, role: .softLine),
                .frontGlass(scrubCap, shadow: true),
                .frontGlass(clasp, shadow: true),
                .fill(g.circle(15.5, 3.0, 0.9), role: .cinnabarSeal)
            ])

        case .minifyCode:
            // 收括凝码印 · Lavender jade plaque with bold `{ }` braces compressing inward flanked by squeeze arrows
            let plaque = g.rect(4.2, 3.2, 22.6, 18.6, r: kr)
            let pinch = g.lerp(0, 1.4, t)
            let corePanel = g.rect(9.0 + pinch * 0.45, 5.4, 13.0 - pinch * 0.9, 14.2, r: 1.6)
            let leftBrace = Path { p in
                let x = 13.4 + pinch * 0.5
                p.move(to: CGPoint(x: x, y: 8.2))
                p.addQuadCurve(to: CGPoint(x: x - 1.5, y: 9.8), control: CGPoint(x: x - 1.5, y: 8.2))
                p.addLine(to: CGPoint(x: x - 1.5, y: 11.2))
                p.addQuadCurve(to: CGPoint(x: x - 2.8, y: 12.5), control: CGPoint(x: x - 1.5, y: 12.5))
                p.addQuadCurve(to: CGPoint(x: x - 1.5, y: 13.8), control: CGPoint(x: x - 1.5, y: 12.5))
                p.addLine(to: CGPoint(x: x - 1.5, y: 15.2))
                p.addQuadCurve(to: CGPoint(x: x, y: 16.8), control: CGPoint(x: x - 1.5, y: 16.8))
            }
            let rightBrace = Path { p in
                let x = 17.6 - pinch * 0.5
                p.move(to: CGPoint(x: x, y: 8.2))
                p.addQuadCurve(to: CGPoint(x: x + 1.5, y: 9.8), control: CGPoint(x: x + 1.5, y: 8.2))
                p.addLine(to: CGPoint(x: x + 1.5, y: 11.2))
                p.addQuadCurve(to: CGPoint(x: x + 2.8, y: 12.5), control: CGPoint(x: x + 1.5, y: 12.5))
                p.addQuadCurve(to: CGPoint(x: x + 1.5, y: 13.8), control: CGPoint(x: x + 1.5, y: 12.5))
                p.addLine(to: CGPoint(x: x + 1.5, y: 15.2))
                p.addQuadCurve(to: CGPoint(x: x, y: 16.8), control: CGPoint(x: x + 1.5, y: 16.8))
            }
            let leftArr = g.arrowHead(tip: (8.4 + pinch * 0.6, 12.5), dir: (1, 0), length: 2.9, halfWidth: 2.1)
            let rightArr = g.arrowHead(tip: (22.6 - pinch * 0.6, 12.5), dir: (-1, 0), length: 2.9, halfWidth: 2.1)
            return JadeIconScene(layers: [
                .backJade(plaque),
                .frontGlass(corePanel, shadow: true),
                .stroke(leftBrace, width: 1.9, role: .deepMark),
                .stroke(rightBrace, width: 1.9, role: .deepMark),
                .fill(g.circle(15.5, 12.5, g.lerp(1.45, 1.15, t)), role: .cinnabarSeal),
                .fill(leftArr, role: .whiteMark),
                .fill(rightArr, role: .whiteMark)
            ])

        case .timestampCron:
            // 玉历刻晷 · Amber jade schedule plaque with twin calendar header tabs & revolving recessed clock dial
            let plaque = g.rect(5.0, 3.6, 21.0, 19.2, r: kr)
            let leftTab = g.rect(8.6, 1.8, 3.0, 4.4, r: 1.3)
            let rightTab = g.rect(19.4, 1.8, 3.0, 4.4, r: 1.3)
            let dialCenter = CGPoint(x: 15.5, y: 14.4)
            let dial = g.circle(dialCenter.x, dialCenter.y, 6.4)
            let minuteHand = g.transformed(
                g.polyline([(dialCenter.x, dialCenter.y), (dialCenter.x, 10.0)]),
                rotateDeg: g.lerp(0, 90, t),
                pivot: dialCenter
            )
            let hourHand = g.transformed(
                g.polyline([(dialCenter.x, dialCenter.y), (18.6, dialCenter.y)]),
                rotateDeg: g.lerp(0, 30, t),
                pivot: dialCenter
            )
            return JadeIconScene(layers: [
                .backJade(plaque),
                .frontGlass(leftTab, shadow: true),
                .frontGlass(rightTab, shadow: true),
                .ivory(dial),
                .stroke(minuteHand, width: 1.9, role: .deepMark),
                .stroke(hourHand, width: 2.1, role: .deepMark),
                .fill(g.circle(dialCenter.x, dialCenter.y, 1.2), role: .cinnabarSeal)
            ])

        case .iconSlicer:
            // 方璧裁片 · Rounded blue-water app-icon squircle subdivided into converging 3x/2x/1x slice tiles
            let squircle = g.rect(5.0, 2.0, 21.0, 21.0, r: 5.0)
            let pull = g.lerp(0, 0.85, t)
            let tile3x = g.rect(7.2 + pull * 0.45, 4.2 + pull * 0.45, 9.8, 9.8, r: 2.2)
            let tile2x = g.rect(18.6 - pull * 0.5, 4.2 + pull * 0.45, 5.2, 5.4, r: 1.3)
            let tile1x = g.rect(18.6 - pull * 0.5, 11.0 - pull * 0.25, 5.2, 3.2, r: 1.0)
            let bottomTile = g.rect(7.2 + pull * 0.45, 15.8 - pull * 0.5, 16.6 - pull * 0.95, 5.0, r: 1.5)
            let gem = g.poly([
                (12.1 + pull * 0.45, 6.8 + pull * 0.45),
                (14.4 + pull * 0.45, 9.1 + pull * 0.45),
                (12.1 + pull * 0.45, 11.4 + pull * 0.45),
                (9.8 + pull * 0.45, 9.1 + pull * 0.45)
            ], r: 0.45)
            return JadeIconScene(layers: [
                .backJade(squircle),
                .frontGlass(tile3x, shadow: true),
                .fill(gem, role: .deepMark),
                .ivory(tile2x),
                .fill(g.circle(21.2 - pull * 0.5, 6.9 + pull * 0.45, 1.05), role: .cinnabarSeal),
                .ivory(tile1x),
                .frontGlass(bottomTile, shadow: true),
                .stroke(g.lines(x: 9.6 + pull * 0.45, y: 18.3 - pull * 0.5, widths: [10.6 - pull * 0.9]), width: 1.6, role: .deepMark)
            ])

        case .batchRename:
            // 联签更名 · Stacked jade file slips featuring an illuminated editable filename pill & sweeping text cursor
            let backSlip = g.rect(4.6, 2.2, 17.4, 16.6, r: kr)
            let frontSlip = g.rect(8.6, 5.4, 17.8, 17.2, r: kr)
            let pill = g.rect(10.6, 10.4, 13.8, 6.4, r: 1.6)
            let typedW = g.lerp(4.0, 8.2, t)
            let cursorX = 12.2 + typedW + 1.4
            let cursorBar = g.polyline([(cursorX, 11.8), (cursorX, 15.4)])
            return JadeIconScene(layers: [
                .backJade(backSlip),
                .stroke(g.lines(x: 7.0, y: 5.0, widths: [7.2]), width: 1.6, role: .whiteMark),
                .frontGlass(frontSlip, shadow: true),
                .ivory(pill),
                .stroke(g.lines(x: 12.2, y: 13.6, widths: [typedW]), width: 1.9, role: .deepMark),
                .stroke(cursorBar, width: 1.8, role: .cinnabarSeal),
                .stroke(g.lines(x: 11.2, y: 19.4, widths: [8.8]), width: 1.5, role: .softLine)
            ])

        case .jwtToken:
            // 三节玉符 · Lavender three-part cryptographic jade crest pulsing in staggered header-payload-signature ripple
            let outer = g.circle(15.5, 12.5, 11.0)
            let hub = g.circle(15.5, 12.5, 4.4)
            let w0 = g.dampedWaveLinear(g.span(t, from: 0.00, to: 0.62), cycles: 1.0)
            let w1 = g.dampedWaveLinear(g.span(t, from: 0.19, to: 0.81), cycles: 1.0)
            let w2 = g.dampedWaveLinear(g.span(t, from: 0.38, to: 1.00), cycles: 1.0)
            var seg0 = Path()
            seg0.addArc(center: g.center, radius: 7.4 + w0 * 1.1, startAngle: .degrees(-135), endAngle: .degrees(-45), clockwise: false)
            var seg1 = Path()
            seg1.addArc(center: g.center, radius: 7.4 + w1 * 1.1, startAngle: .degrees(-15), endAngle: .degrees(75), clockwise: false)
            var seg2 = Path()
            seg2.addArc(center: g.center, radius: 7.4 + w2 * 1.1, startAngle: .degrees(105), endAngle: .degrees(195), clockwise: false)
            let dotAngles: [Double] = [-30, 90, 210]
            let dot0 = g.circle(15.5 + 7.4 * CGFloat(cos(dotAngles[0] * .pi / 180)), 12.5 + 7.4 * CGFloat(sin(dotAngles[0] * .pi / 180)), 1.0)
            let dot1 = g.circle(15.5 + 7.4 * CGFloat(cos(dotAngles[1] * .pi / 180)), 12.5 + 7.4 * CGFloat(sin(dotAngles[1] * .pi / 180)), 1.0)
            let dot2 = g.circle(15.5 + 7.4 * CGFloat(cos(dotAngles[2] * .pi / 180)), 12.5 + 7.4 * CGFloat(sin(dotAngles[2] * .pi / 180)), 1.0)
            return JadeIconScene(layers: [
                .backJade(outer),
                .stroke(seg0, width: 2.3, role: .whiteMark),
                .stroke(seg1, width: 2.3, role: .whiteMark),
                .stroke(seg2, width: 2.3, role: .cinnabarSeal),
                .ivory(dot0),
                .ivory(dot1),
                .ivory(dot2),
                .frontGlass(hub, shadow: true),
                .fill(g.circle(15.5, 12.5, 1.4), role: .deepMark)
            ])

        case .hashChecksum:
            // 密纹校验印 · Sculpted lavender verification seal with converging `#` digest rails & knockout check medallion
            let seal = g.rect(4.6, 2.4, 20.6, 19.6, r: 3.2)
            let bed = g.rect(7.0, 4.8, 15.8, 14.8, r: 1.7)
            let pinch = g.lerp(0, 0.9, t)
            let v1 = g.polyline([(12.2 + pinch * 0.5, 7.4), (12.2 + pinch * 0.5, 16.4)])
            let v2 = g.polyline([(17.4 - pinch * 0.5, 7.4), (17.4 - pinch * 0.5, 16.4)])
            let h1 = g.polyline([(9.6, 10.2 + pinch * 0.45), (20.0, 10.2 + pinch * 0.45)])
            let h2 = g.polyline([(9.6, 13.8 - pinch * 0.45), (20.0, 13.8 - pinch * 0.45)])
            let badgeCenter = CGPoint(x: 21.8, y: 18.0)
            let badgeR = g.lerp(4.4, 4.9, t)
            let check = g.polyline([
                (badgeCenter.x - 1.9, badgeCenter.y + 0.1),
                (badgeCenter.x - 0.5, badgeCenter.y + 1.6),
                (badgeCenter.x + 2.1, badgeCenter.y - 1.5)
            ])
            let baseScene = JadeIconScene(layers: [
                .backJade(seal),
                .ivory(bed),
                .stroke(v1, width: 1.9, role: .deepMark),
                .stroke(v2, width: 1.9, role: .deepMark),
                .stroke(h1, width: 1.9, role: .deepMark),
                .stroke(h2, width: 1.9, role: .deepMark)
            ])
            return baseScene.withCornerSeal(
                mask: g.circle(badgeCenter.x, badgeCenter.y, badgeR + 1.2),
                opacity: 1.0,
                sealLayers: [
                    .frontGlass(g.circle(badgeCenter.x, badgeCenter.y, badgeR), shadow: true),
                    .stroke(check, width: 1.9, role: .cinnabarSeal)
                ]
            )

        case .base64Decode:
            // 玉码启译 · Opening lavender cipher flap unfolding downward to reveal decoded ivory text lines rising
            let back = g.rect(4.6, 2.4, 21.8, 20.2, r: kr)
            let rise = g.lerp(0, 2.2, t)
            let sheet = g.rect(7.2, 6.2 - rise, 16.6, 12.6, r: cr)
            let open = g.lerp(0, 3.0, t)
            let flapY = 11.4 + open
            let flap = g.rect(4.6, flapY, 21.8, 11.2 - open, radii: (1.6, 1.6, kr, kr))
            let markY = flapY + (11.2 - open) * 0.52
            return JadeIconScene(layers: [
                .backJade(back),
                .ivory(sheet),
                .stroke(g.lines(x: 9.6, y: 8.8 - rise, widths: [11.8, 8.6], spacing: 3.0), width: 1.7, role: .deepMark),
                .frontGlass(flap, bandHeight: max(8.0, 11.2 - open), shadow: true),
                .fill(g.circle(9.4, markY, 1.25), role: .deepMark),
                .stroke(g.polyline([(12.2, markY), (16.4, markY)]), width: 1.8, role: .deepMark),
                .stroke(g.lines(x: 18.6, y: markY - 0.8, widths: [2.8, 2.8], spacing: 1.6), width: 1.5, role: .cinnabarSeal)
            ])

        case .exifScrub:
            // 净影去痕 · Amber photo frame with diagonal frosted wipe bar scrubbing away corner EXIF metadata dots
            let frame = g.rect(4.4, 3.0, 22.2, 19.0, r: kr)
            let viewport = g.rect(6.8, 5.4, 17.4, 14.2, r: cr)
            let mtn = g.poly([(6.6, 19.6), (11.6, 12.2), (15.4, 15.8), (18.8, 13.0), (24.4, 19.6)], r: 0.8)
            let dotR = g.lerp(1.2, 0.45, t)
            let dotOpacity = g.lerp(1.0, 0.28, t)
            let sweep = g.lerp(-2.4, 2.8, t)
            let wiper = g.transformed(
                g.rect(14.0, 4.2, 3.2, 16.6, r: 1.4),
                translate: (sweep, sweep * 0.25),
                rotateDeg: 32
            )
            return JadeIconScene(layers: [
                .backJade(frame),
                .ivory(viewport),
                .clipped(viewport, [
                    .backJade(mtn, shadow: false, outline: false),
                    .fill(g.circle(10.8, 8.6, 1.5), role: .accent),
                    .fill(g.circle(21.0, 7.6, dotR), role: .cinnabarSeal, opacity: dotOpacity),
                    .fill(g.circle(18.2, 7.6, dotR), role: .cinnabarSeal, opacity: dotOpacity),
                    .fill(g.circle(21.0, 10.4, dotR), role: .cinnabarSeal, opacity: dotOpacity),
                    .frontGlass(wiper, shadow: true)
                ])
            ])

        case .mediaTranscode:
            // 影卷流转 · Blue-water jade filmstrip paired with a knockout-separated revolving transcode arrow seal
            let body = g.rect(4.4, 3.2, 20.2, 18.6, r: kr)
            let screen = g.rect(9.2, 6.2, 10.6, 12.6, r: 1.2)
            let playTri = g.poly([(13.0, 10.0), (16.8, 12.5), (13.0, 15.0)], r: 0.55)
            let sealCenter = CGPoint(x: 21.8, y: 17.6)
            let sealR: CGFloat = 4.9
            let rot = g.lerp(0, 150, t)
            let a1 = g.arcArrow(cx: sealCenter.x, cy: sealCenter.y, fromDeg: 205, toDeg: 315, r: 2.7)
            let a2 = g.arcArrow(cx: sealCenter.x, cy: sealCenter.y, fromDeg: 25, toDeg: 135, r: 2.7)
            let baseScene = JadeIconScene(layers: [
                .backJade(body),
                .ivory(g.rect(6.0, 6.0, 2.0, 2.2, r: 0.5)),
                .ivory(g.rect(6.0, 11.4, 2.0, 2.2, r: 0.5)),
                .ivory(g.rect(6.0, 16.8, 2.0, 2.2, r: 0.5)),
                .ivory(g.rect(21.0, 6.0, 2.0, 2.2, r: 0.5)),
                .ivory(g.rect(21.0, 11.4, 2.0, 2.2, r: 0.5)),
                .ivory(screen),
                .fill(playTri, role: .deepMark)
            ])
            return baseScene.withCornerSeal(
                mask: g.circle(sealCenter.x, sealCenter.y, sealR + 1.2),
                opacity: 1.0,
                sealLayers: [
                    .frontGlass(g.circle(sealCenter.x, sealCenter.y, sealR), shadow: true),
                    .stroke(g.transformed(a1.arc, rotateDeg: rot, pivot: sealCenter), width: 1.5, role: .deepMark),
                    .fill(g.transformed(a1.head, rotateDeg: rot, pivot: sealCenter), role: .deepMark),
                    .stroke(g.transformed(a2.arc, rotateDeg: rot, pivot: sealCenter), width: 1.5, role: .deepMark),
                    .fill(g.transformed(a2.head, rotateDeg: rot, pivot: sealCenter), role: .deepMark)
                ]
            )

        case .dataConvert:
            // 双简互译 · Overlapping JSON `{ }` card & structured table card exchanging via revolving conversion arcs
            let jsonCard = g.rect(4.4, 2.4, 12.2, 11.4, r: kr)
            let tableCard = g.rect(14.4, 11.2, 12.2, 11.4, r: kr)
            let tableMoat = g.rect(13.2, 10.0, 14.6, 13.8, r: kr + 0.8)
            let tableBed = g.rect(16.2, 13.0, 8.6, 7.8, r: 1.0)
            let miniLBrace = Path { p in
                p.move(to: CGPoint(x: 9.4, y: 5.4))
                p.addQuadCurve(to: CGPoint(x: 8.2, y: 6.6), control: CGPoint(x: 8.2, y: 5.4))
                p.addQuadCurve(to: CGPoint(x: 7.2, y: 8.1), control: CGPoint(x: 8.2, y: 8.1))
                p.addQuadCurve(to: CGPoint(x: 8.2, y: 9.6), control: CGPoint(x: 8.2, y: 8.1))
                p.addQuadCurve(to: CGPoint(x: 9.4, y: 10.8), control: CGPoint(x: 8.2, y: 10.8))
            }
            let miniRBrace = Path { p in
                p.move(to: CGPoint(x: 11.6, y: 5.4))
                p.addQuadCurve(to: CGPoint(x: 12.8, y: 6.6), control: CGPoint(x: 12.8, y: 5.4))
                p.addQuadCurve(to: CGPoint(x: 13.8, y: 8.1), control: CGPoint(x: 12.8, y: 8.1))
                p.addQuadCurve(to: CGPoint(x: 12.8, y: 9.6), control: CGPoint(x: 12.8, y: 8.1))
                p.addQuadCurve(to: CGPoint(x: 11.6, y: 10.8), control: CGPoint(x: 12.8, y: 10.8))
            }
            let rot = g.lerp(0, 26, t)
            let a1 = g.arcArrow(cx: 15.5, cy: 12.5, fromDeg: -72, toDeg: -16, r: 9.2)
            let a2 = g.arcArrow(cx: 15.5, cy: 12.5, fromDeg: 108, toDeg: 164, r: 9.2)
            let a2Ribbon = g.transformed(Path { p in
                p.addPath(a2.arc.strokedPath(.init(lineWidth: 1.8, lineCap: .round, lineJoin: .round)))
                p.addPath(a2.head)
            }, rotateDeg: rot)
            return JadeIconScene(layers: [
                .knockout(mask: tableMoat, children: [
                    .backJade(jsonCard),
                    .stroke(miniLBrace, width: 1.6, role: .whiteMark),
                    .stroke(miniRBrace, width: 1.6, role: .whiteMark)
                ]),
                .frontGlass(tableCard, shadow: true),
                .ivory(tableBed),
                .stroke(g.polyline([(16.8, 16.9), (24.2, 16.9)]), width: 1.5, role: .deepMark),
                .stroke(g.polyline([(20.5, 13.6), (20.5, 20.2)]), width: 1.5, role: .deepMark),
                .stroke(g.transformed(a1.arc, rotateDeg: rot), width: 1.7, role: .cinnabarSeal),
                .fill(g.transformed(a1.head, rotateDeg: rot), role: .cinnabarSeal),
                .backJade(a2Ribbon, shadow: false)
            ])

        case .pdfToImage:
            // 赤卷化图 · Folded crimson document slip fanning smoothly open into a frosted mountain picture frame
            let fan = g.lerp(0, 1.4, t)
            let docPivot = CGPoint(x: 11.2, y: 12.5)
            let docRot = g.lerp(-5, -12, t)
            let docCard = g.transformed(
                g.rect(4.8, 2.8, 13.2, 18.6, r: kr),
                translate: (-fan * 0.45, -fan * 0.2),
                rotateDeg: docRot,
                pivot: docPivot
            )
            let docLines = g.transformed(
                g.lines(x: 7.4, y: 7.4, widths: [6.4, 4.6], spacing: 3.0),
                translate: (-fan * 0.45, -fan * 0.2),
                rotateDeg: docRot,
                pivot: docPivot
            )
            let imgPivot = CGPoint(x: 18.8, y: 12.8)
            let imgRot = g.lerp(4, 10, t)
            let imgCard = g.transformed(
                g.rect(11.4, 4.4, 14.8, 16.6, r: kr),
                translate: (fan * 0.5, fan * 0.2),
                rotateDeg: imgRot,
                pivot: imgPivot
            )
            let imgMat = g.transformed(
                g.rect(13.4, 6.4, 10.8, 12.6, r: cr),
                translate: (fan * 0.5, fan * 0.2),
                rotateDeg: imgRot,
                pivot: imgPivot
            )
            let mtn = g.transformed(
                g.poly([(13.2, 19.2), (16.8, 12.4), (19.6, 15.6), (21.8, 13.4), (24.4, 19.2)], r: 0.7),
                translate: (fan * 0.5, fan * 0.2),
                rotateDeg: imgRot,
                pivot: imgPivot
            )
            let sun = g.transformed(
                g.circle(21.2, 9.4, 1.45),
                translate: (fan * 0.5, fan * 0.2),
                rotateDeg: imgRot,
                pivot: imgPivot
            )
            return JadeIconScene(layers: [
                .backJade(docCard),
                .stroke(docLines, width: 1.6, role: .whiteMark),
                .frontGlass(imgCard, shadow: true),
                .ivory(imgMat),
                .clipped(imgMat, [
                    .backJade(mtn, shadow: false, outline: false),
                    .fill(sun, role: .cinnabarSeal)
                ])
            ])

        case .videoToGif:
            // 走马动帧 · Overlapping hibiscus twin film frames with looping sparkle pulse returning cleanly to rest
            let w1 = g.dampedWaveLinear(g.span(t, from: 0.00, to: 0.68), cycles: 1.0)
            let w2 = g.dampedWaveLinear(g.span(t, from: 0.22, to: 0.94), cycles: 1.0)
            let w3 = g.dampedWaveLinear(g.span(t, from: 0.12, to: 0.88), cycles: 1.0)
            let backFrame = g.rect(4.6 - w1 * 1.1, 2.8 - w1 * 0.7, 15.6, 13.6, r: kr)
            let frontFrame = g.rect(10.8 + w2 * 1.1, 8.6 + w2 * 0.7, 15.6, 13.6, r: kr)
            let screen = g.rect(13.0 + w2 * 1.1, 10.8 + w2 * 0.7, 11.2, 9.2, r: 1.0)
            let playTri = g.poly([
                (17.0 + w2 * 1.1, 13.3 + w2 * 0.7),
                (20.6 + w2 * 1.1, 15.4 + w2 * 0.7),
                (17.0 + w2 * 1.1, 17.5 + w2 * 0.7)
            ], r: 0.5)
            let spark = g.transformed(
                g.star(cx: 23.2, cy: 5.4, points: 4, rOut: 2.9 + w3 * 0.95, rIn: 1.1 + w3 * 0.3, corner: 0.35),
                rotateDeg: w3 * 55,
                pivot: CGPoint(x: 23.2, y: 5.4)
            )
            return JadeIconScene(layers: [
                .backJade(backFrame),
                .ivory(g.rect(7.0 - w1 * 1.1, 5.0 - w1 * 0.7, 2.2, 2.0, r: 0.45)),
                .ivory(g.rect(11.0 - w1 * 1.1, 5.0 - w1 * 0.7, 2.2, 2.0, r: 0.45)),
                .frontGlass(frontFrame, shadow: true),
                .ivory(screen),
                .fill(playTri, role: .deepMark),
                .fill(spark, role: .cinnabarSeal)
            ])

        case .textReplace:
            // 易字玉简 · Upper source bar linked by a sculpted curved swap arrow into an illuminated replacement bar
            let srcPill = g.rect(4.6, 3.0, 17.4, 6.8, r: 2.0)
            let dstPill = g.rect(9.0, 15.2, 17.4, 6.8, r: 2.0)
            let dstField = g.rect(10.6, 16.6, 14.2, 4.0, r: 1.2)
            let swapArc = g.arcArrow(cx: 21.0, cy: 12.4, fromDeg: -42, toDeg: g.lerp(24, 48, t), r: 4.8)
            let swapRibbon = Path { p in
                p.addPath(swapArc.arc.strokedPath(.init(lineWidth: 1.8, lineCap: .round, lineJoin: .round)))
                p.addPath(swapArc.head)
            }
            return JadeIconScene(layers: [
                .backJade(srcPill),
                .stroke(g.lines(x: 7.4, y: 6.4, widths: [9.0]), width: 1.9, role: .whiteMark),
                .fill(g.circle(19.0, 6.4, 1.2), role: .cinnabarSeal),
                .frontGlass(dstPill, shadow: true),
                .ivory(dstField),
                .stroke(g.lines(x: 12.2, y: 18.6, widths: [g.lerp(4.8, 10.8, t)]), width: 1.9, role: .deepMark),
                .backJade(swapRibbon, shadow: false)
            ])

        case .screenRecord:
            // 朱瞳录屏 · Crimson-accent viewfinder frame housing a concentric luminous record core pulsing cleanly
            let frame = g.rect(4.4, 3.0, 22.2, 19.0, r: kr)
            let aperture = g.rect(7.0, 5.6, 17.0, 13.8, r: cr)
            let w1 = g.dampedWaveLinear(g.span(t, from: 0.00, to: 0.72), cycles: 1.0)
            let w2 = g.dampedWaveLinear(g.span(t, from: 0.22, to: 1.00), cycles: 1.0)
            let pulseRing = g.circle(15.5, 12.5, 5.0 + w2 * 1.2)
            let coreDot = g.circle(15.5, 12.5, 3.0 + w1 * 0.9)
            let glint = g.circle(14.5, 11.5, 0.85 + w1 * 0.2)
            return JadeIconScene(layers: [
                .backJade(frame),
                .ivory(aperture),
                .clipped(aperture, [
                    .frontGlass(pulseRing, shadow: true),
                    .fill(coreDot, role: .cinnabarSeal),
                    .fill(glint, role: .whiteMark)
                ])
            ])

        case .videoTrim:
            // 玉夹裁影 · Horizontal amber filmstrip timeline clamped by twin vertical jade trim handles sliding inward
            let pinch = g.lerp(0, 1.8, t)
            let strip = g.rect(5.2, 6.2, 20.6, 12.6, r: 1.8)
            let activeTrack = g.rect(8.4 + pinch, 7.2, 14.2 - pinch * 2, 10.6, r: 1.0)
            let topRail = g.rect(7.4 + pinch, 4.0, 16.2 - pinch * 2, 2.4, r: 0.8)
            let botRail = g.rect(7.4 + pinch, 18.6, 16.2 - pinch * 2, 2.4, r: 0.8)
            let leftHandle = g.rect(4.4 + pinch, 3.6, 4.4, 17.8, r: 1.6)
            let rightHandle = g.rect(22.2 - pinch, 3.6, 4.4, 17.8, r: 1.6)
            let dividers = Path { p in
                for dx: CGFloat in [12.4, 15.5, 18.6] {
                    p.move(to: CGPoint(x: dx, y: 7.4))
                    p.addLine(to: CGPoint(x: dx, y: 17.6))
                }
            }
            return JadeIconScene(layers: [
                .ivory(strip, outline: true),
                .clipped(strip, [
                    .frontGlass(activeTrack, outline: false),
                    .stroke(dividers, width: 1.5, role: .softLine)
                ]),
                .frontGlass(topRail, shadow: false),
                .frontGlass(botRail, shadow: false),
                .backJade(leftHandle),
                .stroke(g.polyline([(6.6 + pinch, 10.2), (6.6 + pinch, 14.8)]), width: 1.6, role: .deepMark),
                .backJade(rightHandle),
                .stroke(g.polyline([(24.4 - pinch, 10.2), (24.4 - pinch, 14.8)]), width: 1.6, role: .deepMark)
            ])

        case .clickRipple:
            // 点羽漾波 · Crisp blue-water cursor tip radiating two concentric frosted touch rings rippling cleanly to rest
            let w1 = g.dampedWaveLinear(g.span(t, from: 0.00, to: 0.72), cycles: 1.0)
            let w2 = g.dampedWaveLinear(g.span(t, from: 0.22, to: 1.00), cycles: 1.0)
            let origin = CGPoint(x: 13.0, y: 10.4)
            let innerRing = g.circle(origin.x, origin.y, 4.8 + w1 * 1.3)
            let outerRing = g.circle(origin.x, origin.y, 8.0 + w2 * 1.4)
            let press = -w1 * 0.65
            let cursorBody = g.transformed(
                g.poly([(13.0, 10.4), (25.2, 16.0), (19.6, 17.6), (17.2, 22.8)], radii: [1.0, 1.2, 0.7, 1.2]),
                translate: (press, press)
            )
            let cursorWing = g.transformed(
                g.poly([(13.0, 10.4), (25.2, 16.0), (19.6, 17.6)], radii: [1.0, 1.2, 0.7]),
                translate: (press, press)
            )
            return JadeIconScene(layers: [
                .stroke(outerRing, width: 1.8, role: .accent, opacity: 0.78 + w2 * 0.22),
                .frontGlass(innerRing, shadow: false),
                .backJade(cursorBody),
                .frontGlass(cursorWing, outline: false),
                .fill(g.circle(origin.x, origin.y, 1.3 + w1 * 0.45), role: .cinnabarSeal)
            ])

        case .clickThrough:
            // 透屏飞矢 · Translucent frosted lavender ghost window frame cleanly pierced by a gliding cursor with knockout moat
            let glide = g.lerp(0, 1.7, t)
            let glassPane = g.rect(6.4, 6.8, 13.8, 9.6, r: 1.0)
            var frame = g.rect(4.4, 2.6, 17.8, 15.8, r: kr)
            frame.addPath(glassPane)
            let cursorBody = g.transformed(
                g.poly([(13.2, 10.4), (25.4, 15.8), (19.8, 17.4), (17.4, 22.6)], radii: [1.0, 1.2, 0.7, 1.2]),
                translate: (glide * 0.65, glide * 0.55)
            )
            let cursorMoat = g.transformed(
                g.poly([(11.8, 9.0), (26.8, 15.4), (20.8, 18.4), (17.6, 24.0)], radii: [1.4, 1.6, 1.0, 1.6]),
                translate: (glide * 0.65, glide * 0.55)
            )
            let cursorWing = g.transformed(
                g.poly([(13.2, 10.4), (25.4, 15.8), (19.8, 17.4)], radii: [1.0, 1.2, 0.7]),
                translate: (glide * 0.65, glide * 0.55)
            )
            return JadeIconScene(layers: [
                .knockout(mask: cursorMoat, children: [
                    .ivory(glassPane, opacity: 0.45),
                    .frontGlass(frame, shadow: true, evenOdd: true),
                    .fill(g.circle(7.4, 4.8, 0.9), role: .deepMark),
                    .fill(g.circle(10.0, 4.8, 0.9), role: .cinnabarSeal)
                ]),
                .backJade(cursorBody),
                .frontGlass(cursorWing, outline: false)
            ])

        case .dockToEdge:
            // 玉片归缘 · Floating jade card gliding smoothly right toward a bold vertical screen-edge rail
            let glide = g.lerp(0, 2.4, t)
            let rail = g.rect(21.6, 2.2, 4.8, 20.6, r: 1.8)
            let card = g.rect(4.6 + glide, 4.8, 12.8, 15.4, r: kr)
            let cardBed = g.rect(6.6 + glide, 7.0, 8.8, 11.0, r: cr)
            let arr = g.arrow(from: (8.2 + glide, 12.5), to: (15.2 + glide, 12.5), headLength: 3.3, headHalfWidth: 2.3)
            return JadeIconScene(layers: [
                .backJade(rail),
                .stroke(g.polyline([(24.0, 9.4), (24.0, 15.6)]), width: 1.6, role: .whiteMark),
                .fill(g.circle(24.0, 6.0, 1.0), role: .cinnabarSeal),
                .frontGlass(card, shadow: true),
                .ivory(cardBed),
                .stroke(arr.shaft, width: 2.0, role: .deepMark),
                .fill(arr.head, role: .deepMark)
            ])

        case .translateText:
            // 双文玉笺 · Overlapping Eastern calligraphy `文` plaque & Latin `A` plaque fanning cleanly apart
            let fan = g.lerp(0, 1.25, t)
            let dxL = -fan * 0.45
            let dyL = -fan * 0.3
            let dxR = fan * 0.45
            let dyR = fan * 0.3
            let backPlaque = g.rect(4.6 + dxL, 2.6 + dyL, 13.8, 13.8, r: kr)
            let wenGlyph = Path { p in
                p.move(to: CGPoint(x: 11.5 + dxL, y: 5.2 + dyL))
                p.addLine(to: CGPoint(x: 11.5 + dxL, y: 6.4 + dyL))
                p.move(to: CGPoint(x: 7.8 + dxL, y: 7.3 + dyL))
                p.addLine(to: CGPoint(x: 15.2 + dxL, y: 7.3 + dyL))
                p.move(to: CGPoint(x: 13.8 + dxL, y: 7.5 + dyL))
                p.addLine(to: CGPoint(x: 8.4 + dxL, y: 13.4 + dyL))
                p.move(to: CGPoint(x: 9.4 + dxL, y: 8.6 + dyL))
                p.addLine(to: CGPoint(x: 14.4 + dxL, y: 13.4 + dyL))
            }
            let frontPlaque = g.rect(12.6 + dxR, 8.6 + dyR, 13.8, 13.8, r: kr)
            let frontMoat = g.rect(11.4 + dxR, 7.4 + dyR, 16.2, 16.2, r: kr + 0.8)
            let latinA = Path { p in
                p.move(to: CGPoint(x: 16.4 + dxR, y: 19.2 + dyR))
                p.addLine(to: CGPoint(x: 19.5 + dxR, y: 11.8 + dyR))
                p.addLine(to: CGPoint(x: 22.6 + dxR, y: 19.2 + dyR))
                p.move(to: CGPoint(x: 17.5 + dxR, y: 16.8 + dyR))
                p.addLine(to: CGPoint(x: 21.5 + dxR, y: 16.8 + dyR))
            }
            return JadeIconScene(layers: [
                .knockout(mask: frontMoat, children: [
                    .backJade(backPlaque),
                    .stroke(wenGlyph, width: 1.65, role: .whiteMark)
                ]),
                .frontGlass(frontPlaque, shadow: true),
                .stroke(latinA, width: 1.85, role: .deepMark),
                .fill(g.circle(23.2 + dxR, 11.4 + dyR, 1.0), role: .cinnabarSeal)
            ])

        case .flowInput:
            // 纳流玉斗 · Open funnel-topped jade staging basin receiving an incoming asset slip gliding smoothly downward
            let drop = g.lerp(0, 2.6, t)
            let slip = g.rect(10.0, 2.2 + drop, 11.0, 8.0, r: 1.6)
            let inArr = g.arrow(from: (15.5, 3.8 + drop), to: (15.5, 8.6 + drop), headLength: 2.7, headHalfWidth: 2.0)
            let backBasin = g.poly([
                (4.6, 9.6),
                (9.4, 9.6),
                (11.4, 13.0),
                (19.6, 13.0),
                (21.6, 9.6),
                (26.4, 9.6),
                (25.2, 22.4),
                (5.8, 22.4)
            ], radii: [1.8, 1.4, 1.1, 1.1, 1.4, 1.8, kr, kr])
            let frontLip = g.poly([
                (5.2, 13.6),
                (10.6, 13.6),
                (12.2, 16.0),
                (18.8, 16.0),
                (20.4, 13.6),
                (25.8, 13.6),
                (25.0, 22.4),
                (6.0, 22.4)
            ], radii: [1.2, 1.0, 1.0, 1.0, 1.0, 1.2, kr, kr])
            return JadeIconScene(layers: [
                .backJade(backBasin),
                .ivory(slip, outline: true),
                .stroke(inArr.shaft, width: 1.8, role: .cinnabarSeal),
                .fill(inArr.head, role: .cinnabarSeal),
                .frontGlass(frontLip, shadow: true),
                .stroke(g.polyline([(12.2, 19.2), (18.8, 19.2)]), width: 1.8, role: .deepMark)
            ])

        case .flowBranch:
            // 玉岐分脉 · Rounded jade decision plaque with centered frosted diamond seal routing twin branch arrows outward
            let settle = g.springSettle(t)
            let dx = g.lerp(0, 0.75, settle)
            let dy = g.lerp(0, 1.15, settle)
            let plaque = g.rect(4.8, 2.2, 21.4, 20.6, r: kr)
            let plate = g.rect(7.0, 4.4, 17.0, 16.2, r: cr)
            let diamond = g.poly([
                (15.5, 5.6),
                (19.3, 9.4),
                (15.5, 13.2),
                (11.7, 9.4)
            ], r: 0.9)
            let leftArr = g.arrow(
                from: (12.4, 12.1),
                to: (9.7 - dx, 17.5 + dy),
                headLength: 2.7,
                headHalfWidth: 1.95
            )
            let rightArr = g.arrow(
                from: (18.6, 12.1),
                to: (21.3 + dx, 17.5 + dy),
                headLength: 2.7,
                headHalfWidth: 1.95
            )
            return JadeIconScene(layers: [
                .backJade(plaque),
                .ivory(plate),
                .stroke(leftArr.shaft, width: 2.0, role: .deepMark),
                .fill(leftArr.head, role: .deepMark),
                .stroke(rightArr.shaft, width: 2.0, role: .accent),
                .fill(rightArr.head, role: .accent),
                .frontGlass(diamond, shadow: true),
                .fill(g.circle(15.5, 9.4, 1.25), role: .cinnabarSeal)
            ])

        case .flowFork:
            // 玉杈并行 · Upper jade junction bar splitting into twin frosted parallel channel cards fanning cleanly apart
            let settle = g.springSettle(t)
            let spread = g.lerp(0, 0.95, settle)
            let drop = g.lerp(0, 0.75, settle)
            let topBar = g.rect(4.4, 2.6, 22.2, 6.2, r: kr)
            let nodeSlot = g.rect(11.6, 4.5, 7.8, 2.4, r: 1.1)
            let leftCard = g.rect(4.8 - spread * 0.5, 10.4 + drop, 9.6, 12.0, r: kr)
            let rightCard = g.rect(16.6 + spread * 0.5, 10.4 + drop, 9.6, 12.0, r: kr)
            let leftStem = g.polyline([(9.6 - spread * 0.5, 7.8), (9.6 - spread * 0.5, 11.4 + drop)])
            let rightStem = g.polyline([(21.4 + spread * 0.5, 7.8), (21.4 + spread * 0.5, 11.4 + drop)])
            let leftArr = g.arrow(
                from: (9.6 - spread * 0.5, 13.0 + drop),
                to: (9.6 - spread * 0.5, 19.6 + drop),
                headLength: 2.6,
                headHalfWidth: 1.9
            )
            let rightArr = g.arrow(
                from: (21.4 + spread * 0.5, 13.0 + drop),
                to: (21.4 + spread * 0.5, 19.6 + drop),
                headLength: 2.6,
                headHalfWidth: 1.9
            )
            return JadeIconScene(layers: [
                .backJade(topBar),
                .ivory(nodeSlot),
                .stroke(leftStem, width: 2.0, role: .deepMark),
                .stroke(rightStem, width: 2.0, role: .deepMark),
                .frontGlass(leftCard, shadow: true),
                .frontGlass(rightCard, shadow: true),
                .stroke(leftArr.shaft, width: 2.0, role: .deepMark),
                .fill(leftArr.head, role: .deepMark),
                .stroke(rightArr.shaft, width: 2.0, role: .deepMark),
                .fill(rightArr.head, role: .deepMark)
            ])

        case .folderWatch:
            // 玉匣守望 · Ruyi-eared jade folio whose translucent front flap lowers to reveal a carved sentinel eye beacon
            let back = g.ruyiFolderBack(
                x: 4.2,
                y: g.lerp(2.2, 2.9, t),
                w: 22.6,
                h: g.lerp(20.6, 19.9, t),
                tabW: 8.2,
                tabH: 3.0,
                tiltX: g.lerp(0, 0.45, t)
            )
            let slipY = g.lerp(8.2, 5.8, t)
            let slip = g.rect(7.2, slipY, 16.6, 10.2, r: cr)
            let eyeCenterY = slipY + 4.4
            let eyeArch = Path { p in
                p.move(to: CGPoint(x: 10.5, y: eyeCenterY))
                p.addQuadCurve(to: CGPoint(x: 20.5, y: eyeCenterY), control: CGPoint(x: 15.5, y: eyeCenterY - 4.0))
                p.addQuadCurve(to: CGPoint(x: 10.5, y: eyeCenterY), control: CGPoint(x: 15.5, y: eyeCenterY + 4.0))
                p.closeSubpath()
            }
            let front = g.poly([
                (g.lerp(4.2, 6.2, t), g.lerp(8.6, 13.0, t)),
                (g.lerp(26.8, 28.4, t), g.lerp(8.6, 13.0, t)),
                (g.lerp(26.8, 27.3, t), 22.8),
                (g.lerp(4.2, 5.1, t), 22.8)
            ], radii: [g.lerp(1.9, 1.7, t), g.lerp(1.9, 1.7, t), kr, kr])
            return JadeIconScene(layers: [
                .backJade(back, bandHeight: 19.8),
                .ivory(slip),
                .stroke(eyeArch, width: 1.8, role: .deepMark),
                .fill(g.circle(15.5, eyeCenterY, 1.35), role: .cinnabarSeal),
                .frontGlass(front, bandHeight: g.lerp(14.2, 9.8, t), shadow: true)
            ])

        case .aiSpark:
            // 灵犀玉星 · Lavender jade bi medallion framing a four-point compass star & orbiting beads pulsing to rest
            let w1 = g.dampedWaveLinear(g.span(t, from: 0.00, to: 0.85), cycles: 1.0)
            let w2 = g.dampedWaveLinear(g.span(t, from: 0.16, to: 1.00), cycles: 1.0)
            let halo = g.circle(15.5, 12.5, 10.1 + w1 * 0.75)
            let dial = g.circle(15.5, 12.5, 7.6 + w2 * 0.45)
            let star = g.transformed(
                g.star(cx: 15.5, cy: 12.5, points: 4, rOut: 6.2 + w1 * 0.85, rIn: 2.3 + w1 * 0.35, corner: 0.55),
                rotateDeg: w1 * 24,
                pivot: CGPoint(x: 15.5, y: 12.5)
            )
            let orbitAngle = (w2 * 45 - 45) * .pi / 180.0
            let satX = 15.5 + 8.6 * CGFloat(cos(orbitAngle))
            let satY = 12.5 + 8.6 * CGFloat(sin(orbitAngle))
            return JadeIconScene(layers: [
                .backJade(halo),
                .frontGlass(dial, shadow: true),
                .ivory(star),
                .fill(g.circle(15.5, 12.5, 1.45 + w1 * 0.35), role: .cinnabarSeal),
                .fill(g.circle(satX, satY, 1.35 + w2 * 0.25), role: .cinnabarSeal)
            ])

        case .promptFlow:
            // 玉言织脉 · Carved jade speech plaque feeding into a sweeping frosted flow ribbon with gliding cinnabar bead
            let speechCard = g.rect(4.2, 2.4, 15.8, 11.4, r: kr)
            let speechBody = g.rect(6.2, 4.2, 11.8, 7.8, r: cr)
            let ribbon = g.rect(9.0, 14.4, 17.6, 7.8, r: 3.9)
            let sweepOffset = g.lerp(0, 2.8, t)
            let arr = g.arrow(
                from: (12.0 + sweepOffset * 0.4, 18.3),
                to: (23.6, 18.3),
                headLength: 2.8,
                headHalfWidth: 2.0
            )
            return JadeIconScene(layers: [
                .backJade(speechCard),
                .ivory(speechBody),
                .stroke(
                    g.lines(x: 8.0, y: 6.6, widths: [g.lerp(6.8, 8.2, t), g.lerp(4.4, 6.2, t)], spacing: 2.9),
                    width: 1.65,
                    role: .deepMark
                ),
                .frontGlass(ribbon, shadow: true),
                .stroke(arr.shaft, width: 1.9, role: .deepMark),
                .fill(arr.head, role: .deepMark),
                .fill(g.circle(12.2 + sweepOffset * 1.4, 18.3, 1.45), role: .cinnabarSeal)
            ])

        case .recipeAudit:
            // 玉印审契 · Amber jade recipe tablet inspected by a converging frosted circular verification seal
            let conv = g.lerp(1.2, 0.0, t)
            let tablet = g.rect(4.8, 2.2, 17.8, 20.2, r: kr)
            let sheet = g.rect(7.0, 4.4, 13.4, 15.8, r: cr)
            let badgeCenter = (20.8 + conv, 16.4 + conv)
            let seal = g.circle(badgeCenter.0, badgeCenter.1, 5.2)
            let check = g.polyline([
                (badgeCenter.0 - 2.3, badgeCenter.1 + 0.1),
                (badgeCenter.0 - 0.6, badgeCenter.1 + 1.8),
                (badgeCenter.0 + 2.5, badgeCenter.1 - 1.6)
            ])
            return JadeIconScene(layers: [
                .backJade(tablet),
                .ivory(sheet),
                .stroke(g.lines(x: 9.2, y: 7.4, widths: [8.8, 7.0, 5.2], spacing: 3.1), width: 1.65, role: .deepMark),
                .fill(g.circle(10.0, 17.6, 1.15), role: .cinnabarSeal),
                .frontGlass(seal, shadow: true),
                .stroke(check, width: 1.9, role: .deepMark)
            ])

        case .terminalBridge:
            // 玉符通契 · Blue-water jade terminal plaque with top bezel dot, bold `>_` prompt chevron & sliding cursor
            let frame = g.rect(4.2, 2.8, 22.6, 19.4, r: kr)
            let screen = g.rect(6.4, 6.4, 18.2, 13.6, r: cr)
            let chevron = g.polyline([(9.2, 10.2), (12.8, 13.2), (9.2, 16.2)])
            let cursorShift = g.lerp(0, 2.6, t)
            let cursorLine = g.polyline([(14.6 + cursorShift, 16.0), (19.6 + cursorShift, 16.0)])
            return JadeIconScene(layers: [
                .backJade(frame),
                .fill(g.circle(7.8, 4.6, 0.95), role: .cinnabarSeal),
                .stroke(g.polyline([(10.6, 4.6), (16.4, 4.6)]), width: 1.4, role: .whiteMark, opacity: 0.72),
                .ivory(screen),
                .stroke(chevron, width: 2.0, role: .deepMark),
                .stroke(cursorLine, width: 2.0, role: .cinnabarSeal)
            ])

        case .runHistory:
            // 溯录玉笺 · Stepped execution-log card paired with a knockout-separated counter-clockwise history arc seal
            let card = g.rect(4.6, 2.4, 19.2, 19.2, r: kr)
            let sheet = g.rect(7.0, 4.8, 14.4, 14.4, r: cr)
            let sealCenter = CGPoint(x: 21.4, y: 17.6)
            let sealR: CGFloat = 5.1
            let rot = g.lerp(0, -45, t)
            var rawArc = Path()
            rawArc.addArc(center: sealCenter, radius: 2.9, startAngle: .degrees(-135), endAngle: .degrees(135), clockwise: false)
            let headAngle = -135.0 * .pi / 180.0
            let headAnchor = (
                sealCenter.x + 2.9 * CGFloat(cos(headAngle)),
                sealCenter.y + 2.9 * CGFloat(sin(headAngle))
            )
            let rawHead = g.arrowHead(
                tip: (headAnchor.0 - 0.9, headAnchor.1 + 1.0),
                dir: (-0.7, 0.7),
                length: 2.3,
                halfWidth: 1.65,
                corner: 0.35
            )
            let baseScene = JadeIconScene(layers: [
                .backJade(card),
                .ivory(sheet),
                .fill(g.circle(9.4, 7.8, 1.05), role: .cinnabarSeal),
                .stroke(g.lines(x: 11.8, y: 7.8, widths: [7.4]), width: 1.7, role: .deepMark),
                .fill(g.circle(9.4, 11.4, 1.05), role: .accent),
                .stroke(g.lines(x: 11.8, y: 11.4, widths: [5.8]), width: 1.7, role: .softLine),
                .stroke(g.lines(x: 9.0, y: 15.0, widths: [5.6]), width: 1.7, role: .softLine)
            ])
            return baseScene.withCornerSeal(
                mask: g.circle(sealCenter.x, sealCenter.y, sealR + 1.2),
                opacity: 1.0,
                sealLayers: [
                    .frontGlass(g.circle(sealCenter.x, sealCenter.y, sealR), shadow: true),
                    .stroke(g.transformed(rawArc, rotateDeg: rot, pivot: sealCenter), width: 1.6, role: .deepMark),
                    .fill(g.transformed(rawHead, rotateDeg: rot, pivot: sealCenter), role: .deepMark),
                    .fill(g.circle(sealCenter.x, sealCenter.y, 0.95), role: .cinnabarSeal)
                ]
            )

        case .compactLines:
            // 收行聚简 · Spaced horizontal text bars compressing tightly inward between sliding frosted clamp rails
            let plaque = g.rect(4.6, 2.6, 21.8, 19.8, r: kr)
            let field = g.rect(7.0, 5.4, 17.0, 14.2, r: cr)
            let pinch = g.lerp(0, 1.5, t)
            let topClamp = g.rect(4.6, 2.6 + pinch * 0.45, 21.8, 3.8, radii: (kr, kr, 1.0, 1.0))
            let botClamp = g.rect(4.6, 18.6 - pinch * 0.45, 21.8, 3.8, radii: (1.0, 1.0, kr, kr))
            let downCue = g.arrowHead(tip: (15.5, 5.4 + pinch * 0.45), dir: (0, 1), length: 2.0, halfWidth: 1.8)
            let upCue = g.arrowHead(tip: (15.5, 19.6 - pinch * 0.45), dir: (0, -1), length: 2.0, halfWidth: 1.8)
            return JadeIconScene(layers: [
                .backJade(plaque),
                .ivory(field),
                .stroke(g.lines(x: 9.2, y: 8.6 + pinch, widths: [12.6]), width: 1.9, role: .deepMark),
                .stroke(g.lines(x: 9.2, y: 12.5, widths: [9.8]), width: 1.9, role: .accent),
                .stroke(g.lines(x: 9.2, y: 16.4 - pinch, widths: [12.6]), width: 1.9, role: .deepMark),
                .frontGlass(topClamp, shadow: true),
                .fill(downCue, role: .cinnabarSeal),
                .frontGlass(botClamp, shadow: true),
                .fill(upCue, role: .cinnabarSeal)
            ])

        case .textUppercase:
            // 升楷玉印 · Sculpted double-cap `AA` glyph on a frosted jade tablet rising crisply on hover
            let frame = g.rect(4.4, 2.8, 22.2, 19.4, r: kr)
            let tablet = g.rect(6.8, 5.2, 17.4, 14.6, r: 1.6)
            let lift = g.lerp(0, -1.4, t)
            let leftA = Path { p in
                p.move(to: CGPoint(x: 8.8, y: 16.8 + lift))
                p.addLine(to: CGPoint(x: 11.7, y: 8.8 + lift))
                p.addLine(to: CGPoint(x: 14.6, y: 16.8 + lift))
                p.move(to: CGPoint(x: 9.8, y: 14.3 + lift))
                p.addLine(to: CGPoint(x: 13.6, y: 14.3 + lift))
            }
            let rightA = Path { p in
                p.move(to: CGPoint(x: 16.4, y: 16.8 + lift))
                p.addLine(to: CGPoint(x: 19.3, y: 8.8 + lift))
                p.addLine(to: CGPoint(x: 22.2, y: 16.8 + lift))
                p.move(to: CGPoint(x: 17.4, y: 14.3 + lift))
                p.addLine(to: CGPoint(x: 21.2, y: 14.3 + lift))
            }
            let upCue = g.arrowHead(tip: (15.5, 6.8 + lift * 0.8), dir: (0, -1), length: 2.1, halfWidth: 1.7)
            return JadeIconScene(layers: [
                .backJade(frame),
                .frontGlass(tablet, shadow: true),
                .stroke(leftA, width: 1.95, role: .deepMark),
                .stroke(rightA, width: 1.95, role: .deepMark),
                .fill(upCue, role: .cinnabarSeal)
            ])

        case .textLowercase:
            // 落楷玉印 · Sculpted lowercase `aa` glyph on a frosted jade tablet settling gently on hover
            let frame = g.rect(4.4, 2.8, 22.2, 19.4, r: kr)
            let tablet = g.rect(6.8, 5.2, 17.4, 14.6, r: 1.6)
            let settle = g.lerp(0, 1.35, t)
            let leftBowl = g.circle(11.7, 13.6 + settle, 2.35)
            let leftStem = g.polyline([(14.05, 11.1 + settle), (14.05, 16.0 + settle)])
            let rightBowl = g.circle(19.3, 13.6 + settle, 2.35)
            let rightStem = g.polyline([(21.65, 11.1 + settle), (21.65, 16.0 + settle)])
            let downCue = g.arrowHead(tip: (15.5, 9.6 + settle * 0.8), dir: (0, 1), length: 2.1, halfWidth: 1.7)
            return JadeIconScene(layers: [
                .backJade(frame),
                .frontGlass(tablet, shadow: true),
                .stroke(leftBowl, width: 1.9, role: .deepMark),
                .stroke(leftStem, width: 1.9, role: .deepMark),
                .stroke(rightBowl, width: 1.9, role: .deepMark),
                .stroke(rightStem, width: 1.9, role: .deepMark),
                .fill(downCue, role: .cinnabarSeal)
            ])

        case .textCamelCase:
            // 峰韵玉印 · Stepped `aA` glyph with cinnabar crown centered above tall `A` so `a` stays crisp & unambiguous
            let frame = g.rect(4.4, 2.8, 22.2, 19.4, r: kr)
            let tablet = g.rect(6.8, 5.2, 17.4, 14.6, r: 1.6)
            let step = g.lerp(0, 1.25, t)
            let smallBowl = g.circle(11.4, 14.6 + step * 0.45, 2.2)
            let smallStem = g.polyline([(13.6, 12.3 + step * 0.45), (13.6, 16.9 + step * 0.45)])
            let bigA = Path { p in
                p.move(to: CGPoint(x: 16.0, y: 16.9 - step * 0.35))
                p.addLine(to: CGPoint(x: 18.9, y: 9.8 - step * 0.75))
                p.addLine(to: CGPoint(x: 21.8, y: 16.9 - step * 0.35))
                p.move(to: CGPoint(x: 17.0, y: 14.6 - step * 0.5))
                p.addLine(to: CGPoint(x: 20.8, y: 14.6 - step * 0.5))
            }
            return JadeIconScene(layers: [
                .backJade(frame),
                .frontGlass(tablet, shadow: true),
                .stroke(smallBowl, width: 1.85, role: .deepMark),
                .stroke(smallStem, width: 1.85, role: .deepMark),
                .stroke(bigA, width: 1.95, role: .deepMark),
                .fill(g.circle(18.9, 7.1 - step * 0.55, 0.95), role: .cinnabarSeal)
            ])

        case .urlEncode:
            // 链码玉印 · Blue-water jade link-capsule housing a carved `%` encoding glyph with sweeping frosted sheen
            let capsule = g.rect(4.2, 5.2, 22.6, 14.6, r: 7.3)
            let bed = g.rect(6.6, 7.4, 17.8, 10.2, r: 5.1)
            let sweepX = g.lerp(5.8, 19.2, t)
            let sheen = g.transformed(
                g.rect(sweepX, 6.2, 4.6, 12.6, r: 1.2),
                rotateDeg: 18,
                pivot: CGPoint(x: sweepX + 2.3, y: 12.5)
            )
            let slash = g.polyline([(12.6, 15.5), (18.4, 9.5)])
            return JadeIconScene(layers: [
                .backJade(capsule),
                .ivory(bed),
                .clipped(bed, [
                    .frontGlass(sheen, outline: false),
                    .stroke(slash, width: 2.0, role: .deepMark),
                    .fill(g.circle(12.2, 10.1, 1.45), role: .cinnabarSeal),
                    .fill(g.circle(18.8, 14.9, 1.45), role: .cinnabarSeal)
                ])
            ])

        case .urlDecode:
            // 链译玉印 · Opening blue-water jade plaque translating `%` into an emerging linked-chain silhouette
            let back = g.rect(4.6, 2.4, 21.8, 20.2, r: kr)
            let rise = g.lerp(0, 2.0, t)
            let sheet = g.rect(7.0, 5.6 - rise, 17.0, 11.4, r: cr)
            let leftLink = g.rect(9.0, 7.6 - rise, 5.6, 3.6, r: 1.8)
            let rightLink = g.rect(16.4, 7.6 - rise, 5.6, 3.6, r: 1.8)
            let bridge = g.polyline([(13.4, 9.4 - rise), (17.6, 9.4 - rise)])
            let open = g.lerp(0, 2.8, t)
            let flapY = 11.4 + open
            let flapH = 11.2 - open
            let flap = g.rect(4.6, flapY, 21.8, flapH, radii: (1.6, 1.6, kr, kr))
            let cy = flapY + flapH * 0.5
            let pctSlash = g.polyline([(13.5, cy + 2.1), (17.5, cy - 2.1)])
            return JadeIconScene(layers: [
                .backJade(back),
                .ivory(sheet),
                .stroke(leftLink, width: 1.7, role: .deepMark),
                .stroke(rightLink, width: 1.7, role: .deepMark),
                .stroke(bridge, width: 1.8, role: .cinnabarSeal),
                .frontGlass(flap, bandHeight: max(8.0, flapH), shadow: true),
                .stroke(pctSlash, width: 1.9, role: .deepMark),
                .fill(g.circle(12.9, cy - 1.5, 1.15), role: .cinnabarSeal),
                .fill(g.circle(18.1, cy + 1.5, 1.15), role: .cinnabarSeal)
            ])

        // MARK: Dedicated Translation Engine Icons (`ADR-040`, `JUI-15`)

        case .engineAppleLocal:
            // 青玉端核芯片 · On-device carved celadon jade silicon processor die with 4-side pins & neural core
            let center = JadeIconGeo.center
            let settle = g.springSettle(t)
            let pinOut = g.lerp(0.0, 0.85, settle)
            let pins = Path { p in
                for offset: CGFloat in [-3.0, 3.0] {
                    p.move(to: CGPoint(x: center.x + offset, y: 4.5))
                    p.addLine(to: CGPoint(x: center.x + offset, y: 2.0 - pinOut))
                    p.move(to: CGPoint(x: center.x + offset, y: 20.5))
                    p.addLine(to: CGPoint(x: center.x + offset, y: 23.0 + pinOut))
                    p.move(to: CGPoint(x: 7.5, y: center.y + offset))
                    p.addLine(to: CGPoint(x: 5.0 - pinOut, y: center.y + offset))
                    p.move(to: CGPoint(x: 23.5, y: center.y + offset))
                    p.addLine(to: CGPoint(x: 26.0 + pinOut, y: center.y + offset))
                }
            }
            let packageBody = g.rect(7.3, 4.3, 16.4, 16.4, r: kr)
            let substrate = g.rect(9.5, 6.5, 12.0, 12.0, r: cr)
            let dieScale = g.lerp(1.0, 1.07, settle)
            let frontDie = g.scaleAt(g.rect(10.5, 7.5, 10.0, 10.0, r: 1.7), dieScale, pivot: center)
            let coreDiamond = g.scaleAt(
                g.poly([
                    (center.x, center.y - 2.9),
                    (center.x + 2.9, center.y),
                    (center.x, center.y + 2.9),
                    (center.x - 2.9, center.y)
                ], r: 0.55),
                dieScale,
                pivot: center
            )
            let coreBead = g.circle(center.x, center.y, g.lerp(1.25, 1.55, settle))
            return JadeIconScene(layers: [
                .stroke(pins, width: 1.9, role: .deepMark),
                .backJade(packageBody, bandHeight: 16.4),
                .ivory(substrate),
                .frontGlass(frontDie, shadow: true),
                .stroke(coreDiamond, width: 1.65, role: .deepMark),
                .fill(coreBead, role: .cinnabarSeal)
            ])

        case .engineGoogle:
            // 晴蓝玉环译徽 · Clear blue-water jade circular medallion with bold upright G ring & orbiting jewel bead
            let center = JadeIconGeo.center
            let settle = g.springSettle(t)
            let bezelRot = g.lerp(0.0, 42.0, settle)
            let glyphScale = g.lerp(1.0, 1.07, settle)
            let medallion = g.circle(center.x, center.y, 11.0)
            let innerLens = g.circle(center.x, center.y, 8.45)
            let rawBezelArcs = Path { p in
                p.addArc(
                    center: center,
                    radius: 9.75,
                    startAngle: .degrees(-66),
                    endAngle: .degrees(-18),
                    clockwise: false
                )
                p.move(to: CGPoint(
                    x: center.x + 9.75 * CGFloat(cos(114.0 * .pi / 180.0)),
                    y: center.y + 9.75 * CGFloat(sin(114.0 * .pi / 180.0))
                ))
                p.addArc(
                    center: center,
                    radius: 9.75,
                    startAngle: .degrees(114),
                    endAngle: .degrees(162),
                    clockwise: false
                )
            }
            let bezelArcs = g.transformed(rawBezelArcs, rotateDeg: bezelRot, pivot: center)
            let glyphR: CGFloat = 5.0
            let rawG = Path { p in
                p.addArc(
                    center: center,
                    radius: glyphR,
                    startAngle: .degrees(-44),
                    endAngle: .degrees(0),
                    clockwise: true
                )
                p.move(to: CGPoint(x: center.x - 0.1, y: center.y))
                p.addLine(to: CGPoint(x: center.x + glyphR, y: center.y))
            }
            let scaledG = g.scaleAt(rawG, glyphScale, pivot: center)
            let jewelDeg = g.lerp(-34.0, -16.0, settle)
            let jewelAngle = jewelDeg * .pi / 180.0
            let jewel = g.circle(
                center.x + 5.4 * CGFloat(cos(jewelAngle)),
                center.y + 5.4 * CGFloat(sin(jewelAngle)),
                g.lerp(1.3, 1.5, settle)
            )
            return JadeIconScene(layers: [
                .backJade(medallion),
                .stroke(bezelArcs, width: 1.5, role: .whiteMark, opacity: 0.68),
                .frontGlass(innerLens, shadow: true),
                .stroke(scaledG, width: 2.45, role: .deepMark),
                .fill(jewel, role: .cinnabarSeal)
            ])

        case .engineMicrosoft:
            // 四格玉棂窗 · Four-pane Song-style jade lattice window breathing cleanly apart on hover
            let center = JadeIconGeo.center
            let settle = g.springSettle(t)
            let halfGap = g.lerp(1.15, 1.65, settle)
            let pane: CGFloat = 8.6
            let pr: CGFloat = 1.85
            let leftX = center.x - halfGap - pane
            let rightX = center.x + halfGap
            let topY = center.y - halfGap - pane
            let bottomY = center.y + halfGap

            let tl = g.rect(leftX, topY, pane, pane, r: pr)
            let tr = g.rect(rightX, topY, pane, pane, r: pr)
            let bl = g.rect(leftX, bottomY, pane, pane, r: pr)
            let br = g.rect(rightX, bottomY, pane, pane, r: pr)
            let tlGlint = g.rect(leftX + 2.5, topY + 2.5, 3.6, 3.6, r: 0.9)
            let brGlint = g.rect(rightX + 2.5, bottomY + 2.5, 3.6, 3.6, r: 0.9)
            let pivotSeal = g.circle(center.x, center.y, g.lerp(1.0, 1.45, settle))
            return JadeIconScene(layers: [
                .backJade(tl),
                .backJade(br),
                .ivory(tlGlint, opacity: 0.78),
                .fill(brGlint, role: .whiteMark, opacity: 0.72),
                .frontGlass(tr, shadow: true),
                .frontGlass(bl, shadow: true),
                .fill(pivotSeal, role: .cinnabarSeal)
            ])

        case .engineOpenAI:
            // 六瓣盘长智玉 · Six-petal lavender-jade neural rosette spiraling around a hexagonal core
            let center = JadeIconGeo.center
            let settle = g.springSettle(t)
            let rot = g.lerp(0.0, 30.0, settle)
            let rosette = g.transformed(
                g.plumBiDisc(cx: center.x, cy: center.y, petals: 6, rOut: 10.9, rIn: 8.8),
                rotateDeg: rot * 0.5,
                pivot: center
            )
            let innerDisc = g.circle(center.x, center.y, 7.65)

            let innerR = g.lerp(2.7, 3.1, settle)
            let hexPoints: [(CGFloat, CGFloat)] = (0..<6).map { idx in
                let a = (Double(idx) * 60.0 - 90.0) * .pi / 180.0
                return (center.x + innerR * CGFloat(cos(a)), center.y + innerR * CGFloat(sin(a)))
            }
            let hexCore = g.transformed(g.poly(hexPoints, r: 0.45), rotateDeg: rot, pivot: center)

            let rawSpiral = Path { p in
                for idx in 0..<6 {
                    let a0 = (Double(idx) * 60.0 - 90.0) * .pi / 180.0
                    let a1 = (Double(idx) * 60.0 - 38.0) * .pi / 180.0
                    let start = CGPoint(
                        x: center.x + innerR * CGFloat(cos(a0)),
                        y: center.y + innerR * CGFloat(sin(a0))
                    )
                    let end = CGPoint(
                        x: center.x + 6.75 * CGFloat(cos(a1)),
                        y: center.y + 6.75 * CGFloat(sin(a1))
                    )
                    let ctrl = CGPoint(
                        x: center.x + 5.35 * CGFloat(cos(a0 + 0.35)),
                        y: center.y + 5.35 * CGFloat(sin(a0 + 0.35))
                    )
                    p.move(to: start)
                    p.addQuadCurve(to: end, control: ctrl)
                }
            }
            let turnedSpiral = g.transformed(rawSpiral, rotateDeg: rot, pivot: center)
            let coreBead = g.circle(center.x, center.y, 1.25)
            return JadeIconScene(layers: [
                .backJade(rosette),
                .frontGlass(innerDisc, shadow: true),
                .stroke(turnedSpiral, width: 1.85, role: .deepMark),
                .ivory(hexCore),
                .fill(coreBead, role: .cinnabarSeal)
            ])

        case .engineCustomHTTP:
            // 金玉双环通桥 · Amber-honey jade API webhook gateway with symmetric rest brackets & gliding data bead
            let center = JadeIconGeo.center
            let settle = g.springSettle(t)
            let spread = g.lerp(0.0, 1.0, settle)
            let packetX = g.lerp(center.x, 18.2, settle)

            let backPlaque = g.rect(4.2, 3.2, 22.6, 18.6, r: kr)
            let channelBed = g.rect(6.4, 5.4, 18.2, 14.2, r: cr)
            let bridgeGlass = g.rect(5.4, 8.2, 20.2, 8.6, r: 4.3)
            let leftBracket = g.polyline([
                (11.1 - spread, 9.8),
                (8.3 - spread, center.y),
                (11.1 - spread, 15.2)
            ])
            let rightBracket = g.polyline([
                (19.9 + spread, 9.8),
                (22.7 + spread, center.y),
                (19.9 + spread, 15.2)
            ])
            let wire = g.polyline([
                (11.8 - spread * 0.35, center.y),
                (19.2 + spread * 0.35, center.y)
            ])
            let packet = g.circle(packetX, center.y, 1.7)
            return JadeIconScene(layers: [
                .backJade(backPlaque, bandHeight: 17.2),
                .ivory(channelBed),
                .frontGlass(bridgeGlass, shadow: true),
                .stroke(wire, width: 1.55, role: .softLine),
                .stroke(leftBracket, width: 2.05, role: .deepMark),
                .stroke(rightBracket, width: 2.05, role: .deepMark),
                .fill(packet, role: .cinnabarSeal)
            ])

        // MARK: Category F — Screenshot Editor Annotation Tools (16)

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
            // 玉环椭镜 · Sculpted oval jade ring with four cardinal ivory anchor pearls converging cleanly
            let squeeze = g.lerp(0, 0.85, t)
            let rx = 9.8 - squeeze * 0.5
            let ry = 7.6 - squeeze * 0.4
            let outer = g.oval(15.5, 12.5, rx, ry)
            let inner = g.oval(15.5, 12.5, 6.2 - squeeze * 0.35, 4.4 - squeeze * 0.3)
            let beadR = g.lerp(1.5, 2.05, t)
            return JadeIconScene(layers: [
                .backJade(outer),
                .frontGlass(inner, shadow: true),
                .ivory(g.circle(15.5, 12.5 - ry, beadR), outline: true),
                .ivory(g.circle(15.5, 12.5 + ry, beadR), outline: true),
                .ivory(g.circle(15.5 - rx, 12.5, beadR), outline: true),
                .ivory(g.circle(15.5 + rx, 12.5, beadR), outline: true)
            ])

        case .arrowDiagonal:
            // 飞羽玉矢 · Sculpted diagonal jade shaft + frosted flying arrowhead darting up-right
            let push = g.lerp(0, 1.8, t)
            let shaft = g.transformed(g.rect(6.4, 10.6, 13.6, 3.8, r: 1.9), translate: (push, -push), rotateDeg: -45)
            let head = g.arrowHead(tip: (24.4 + push, 3.6 - push), dir: (1, -1), length: 8.6, halfWidth: 6.2)
            return JadeIconScene(layers: [
                .backJade(shaft),
                .frontGlass(head, shadow: true)
            ])

        case .lineStroke:
            // 直尺玉墨线 · Diagonal carved jade segment anchored by twin luminous circular endpoints
            let stretch = g.lerp(0, 1.1, t)
            let shaft = g.transformed(g.rect(6.8 - stretch, 10.7, 17.4 + stretch * 2, 3.6, r: 1.8), rotateDeg: -40)
            let p1 = CGPoint(x: 7.4 - stretch * 0.76, y: 19.3 + stretch * 0.64)
            let p2 = CGPoint(x: 23.6 + stretch * 0.76, y: 5.7 - stretch * 0.64)
            return JadeIconScene(layers: [
                .backJade(shaft),
                .frontGlass(g.circle(p1.x, p1.y, 2.9), shadow: true),
                .frontGlass(g.circle(p2.x, p2.y, 2.9), shadow: true),
                .fill(g.circle(p1.x, p1.y, 1.1), role: .deepMark),
                .fill(g.circle(p2.x, p2.y, 1.1), role: .deepMark)
            ])

        case .pencil:
            // 狼毫玉管笔 · Carved jade pencil whose graphite nib glides directly along the growing ink baseline
            let glide = g.lerp(0, 3.4, t)
            let nibX = 8.6 + glide
            let nibY: CGFloat = 19.8
            let rot: CGFloat = -45
            let rawTip = g.poly([(0, 0), (4.8, -2.9), (5.4, -2.9), (5.4, 2.9), (4.8, 2.9)], radii: [0.6, 0.3, 0, 0, 0.3])
            let rawGraphite = g.poly([(0, 0), (2.1, -1.25), (2.1, 1.25)], radii: [0.45, 0.2, 0.2])
            let rawBody = g.rect(4.6, -2.9, 10.6, 5.8, radii: (0.4, 0.4, 0.4, 0.4))
            let rawCap = g.rect(14.6, -2.9, 4.2, 5.8, radii: (0.5, 1.9, 1.9, 0.5))
            let tip = g.transformed(rawTip, translate: (nibX, nibY), rotateDeg: rot, pivot: .zero)
            let graphite = g.transformed(rawGraphite, translate: (nibX, nibY), rotateDeg: rot, pivot: .zero)
            let body = g.transformed(rawBody, translate: (nibX, nibY), rotateDeg: rot, pivot: .zero)
            let cap = g.transformed(rawCap, translate: (nibX, nibY), rotateDeg: rot, pivot: .zero)
            let inkBar = g.rect(5.4, nibY - 1.0, nibX - 4.6, 2.0, r: 1.0)
            return JadeIconScene(layers: [
                .backJade(inkBar, shadow: false),
                .frontGlass(tip, shadow: true),
                .fill(graphite, role: .deepMark),
                .backJade(body),
                .frontGlass(cap, shadow: true)
            ])

        case .stepBadge:
            // 玉珠序号 · Plump jade medallion with unified `1` numeral + foot scaling cleanly & blooming outer halo
            let outer = g.circle(15.5, 12.5, g.lerp(10.5, 11.8, t))
            let inner = g.circle(15.5, 12.5, g.lerp(7.5, 8.0, t))
            let numScale = g.lerp(1.0, 1.15, t)
            let num = g.transformed(
                g.polyline([(13.6, 10.0), (15.6, 8.2), (15.6, 16.8)]),
                scaleX: numScale
            )
            let foot = g.transformed(
                g.polyline([(13.4, 16.8), (17.8, 16.8)]),
                scaleX: numScale
            )
            return JadeIconScene(layers: [
                .backJade(outer),
                .frontGlass(inner, shadow: true),
                .stroke(num, width: 2.2, role: .deepMark),
                .stroke(foot, width: 2.0, role: .deepMark)
            ])

        case .mosaic:
            // 冰裂青瓷纹 · Traditional Song celadon cracked-ice mosaic grid with 4 staggered shimmering tiles
            let base = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let w1 = sin(g.span(t, from: 0.00, to: 0.58) * .pi)
            let w2 = sin(g.span(t, from: 0.14, to: 0.72) * .pi)
            let w3 = sin(g.span(t, from: 0.28, to: 0.86) * .pi)
            let w4 = sin(g.span(t, from: 0.42, to: 1.00) * .pi)
            let t00 = g.transformed(g.rect(7.2, 4.2, 5.0, 5.0, r: 1.0), scaleX: g.lerp(1.0, 0.78, w1), pivot: CGPoint(x: 9.7, y: 6.7))
            let t02 = g.transformed(g.rect(18.8, 4.2, 5.0, 5.0, r: 1.0), scaleX: g.lerp(1.0, 0.78, w2), pivot: CGPoint(x: 21.3, y: 6.7))
            let t11 = g.transformed(g.rect(13.0, 10.0, 5.0, 5.0, r: 1.0), scaleX: g.lerp(1.0, 0.78, w3), pivot: CGPoint(x: 15.5, y: 12.5))
            let t20 = g.transformed(g.rect(7.2, 15.8, 5.0, 5.0, r: 1.0), scaleX: g.lerp(1.0, 0.78, w4), pivot: CGPoint(x: 9.7, y: 18.3))
            return JadeIconScene(layers: [
                .backJade(base),
                .ivory(t00, opacity: g.lerp(1.0, 0.48, w1)),
                .frontGlass(g.rect(13.0, 4.2, 5.0, 5.0, r: 1.0), outline: false),
                .ivory(t02, opacity: g.lerp(1.0, 0.48, w2)),
                .frontGlass(g.rect(7.2, 10.0, 5.0, 5.0, r: 1.0), outline: false),
                .ivory(t11, opacity: g.lerp(1.0, 0.48, w3)),
                .frontGlass(g.rect(18.8, 10.0, 5.0, 5.0, r: 1.0), outline: false),
                .ivory(t20, opacity: g.lerp(1.0, 0.48, w4)),
                .frontGlass(g.rect(13.0, 15.8, 5.0, 5.0, r: 1.0), outline: false),
                .ivory(g.rect(18.8, 15.8, 5.0, 5.0, r: 1.0))
            ])

        case .gaussianBlur:
            // 水墨玉滴晕 · Blue-water sculpted blur droplet with frosted mist lens & diffusing bokeh pearls
            let spread = g.lerp(0, 1.2, t)
            let drop = Path { p in
                p.move(to: CGPoint(x: 15.5, y: 1.8))
                p.addCurve(to: CGPoint(x: 23.6, y: 15.2), control1: CGPoint(x: 19.8, y: 6.4), control2: CGPoint(x: 23.6, y: 10.8))
                p.addArc(center: CGPoint(x: 15.5, y: 15.2), radius: 8.1, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                p.addCurve(to: CGPoint(x: 15.5, y: 1.8), control1: CGPoint(x: 7.4, y: 10.8), control2: CGPoint(x: 11.2, y: 6.4))
                p.closeSubpath()
            }
            let frostDisc = g.circle(15.5, 15.0, g.lerp(5.4, 6.2, t))
            return JadeIconScene(layers: [
                .backJade(drop),
                .frontGlass(frostDisc, shadow: true),
                .ivory(g.circle(13.2 - spread * 0.5, 13.8 - spread * 0.4, 1.5)),
                .ivory(g.circle(17.8 + spread * 0.5, 13.8 - spread * 0.4, 1.5)),
                .ivory(g.circle(15.5, 17.6 + spread * 0.4, 1.7))
            ])

        case .solidRedact:
            // 玄墨封条印 · Framed jade card crossed by a bold solid blackout cover bar sweeping smoothly
            let card = g.rect(4.4, 3.2, 22.2, 18.6, r: kr)
            let inner = g.rect(6.8, 5.6, 17.4, 13.8, r: cr)
            let barW = g.lerp(18.0, 21.8, t)
            let barX = 15.5 - barW * 0.5
            let coverBar = g.rect(barX, 9.2, barW, 6.6, r: 1.8)
            return JadeIconScene(layers: [
                .backJade(card),
                .ivory(inner),
                .stroke(g.lines(x: 9.0, y: 7.7, widths: [11.0]), width: 1.4, role: .softLine),
                .stroke(g.lines(x: 9.0, y: 17.3, widths: [8.8]), width: 1.4, role: .softLine),
                .frontGlass(coverBar, shadow: true),
                .fill(g.rect(barX + 1.2, 10.2, barW - 2.4, 4.6, r: 1.1), role: .deepMark)
            ])

        case .eraser:
            // 羊脂玉擦块 · Two-tone hibiscus-jade & ivory eraser seated directly on the ink baseline, wiping in 1:1 lockstep
            let glide = g.lerp(0, 3.2, t)
            let contactX = 11.6 + glide
            let baseY: CGFloat = 20.4
            let rot: CGFloat = -38
            let rawGrip = g.rect(5.6, -8.4, 9.8, 8.4, radii: (0.7, 2.0, 2.0, 0.7))
            let rawTip = g.rect(0.0, -8.4, 6.4, 8.4, radii: (2.0, 0.7, 0.7, 2.0))
            let rawRubber = g.rect(1.2, -7.0, 3.8, 5.6, r: 1.0)
            let grip = g.transformed(rawGrip, translate: (contactX, baseY), rotateDeg: rot, pivot: .zero)
            let tip = g.transformed(rawTip, translate: (contactX, baseY), rotateDeg: rot, pivot: .zero)
            let rubber = g.transformed(rawRubber, translate: (contactX, baseY), rotateDeg: rot, pivot: .zero)
            let groundBar = g.rect(contactX - 0.6, baseY - 1.0, 26.0 - contactX, 2.0, r: 1.0)
            return JadeIconScene(layers: [
                .backJade(groundBar, shadow: false),
                .backJade(grip),
                .frontGlass(tip, shadow: true),
                .ivory(rubber)
            ])

        case .spotlight:
            // 玉镜聚光圆 · Dimmed jade frame with a bright circular spotlight aperture expanding cleanly
            let r = g.lerp(5.5, 6.5, t)
            var frame = g.rect(4.4, 3.2, 22.2, 18.6, r: kr)
            frame.addPath(g.circle(15.5, 12.5, r))
            let beam = g.circle(15.5, 12.5, r - 0.8)
            return JadeIconScene(layers: [
                .ivory(beam),
                .frontGlass(g.circle(15.5, 12.5, r - 2.4), outline: false),
                .backJade(frame, evenOdd: true),
                .stroke(g.circle(15.5, 12.5, r), width: 1.8, role: .whiteMark)
            ])

        case .loupeMagnifier:
            // 光学玉放大镜 · Blue-water optical magnifier loupe gliding & expanding `+` zoom cross on hover
            let lensR = g.lerp(7.4, 8.4, t)
            let shift = g.lerp(0, -0.8, t)
            let cx: CGFloat = 13.4 + shift
            let cy: CGFloat = 10.4 + shift
            let handle = g.transformed(
                g.rect(18.6 + shift, 16.0 + shift, 7.2, 3.6, r: 1.8),
                rotateDeg: 45,
                pivot: CGPoint(x: 20.6 + shift, y: 17.8 + shift)
            )
            let outer = g.circle(cx, cy, lensR)
            let glass = g.circle(cx, cy, lensR - 2.2)
            let plusArm = g.lerp(2.4, 3.6, t)
            var plusPath = Path()
            plusPath.move(to: CGPoint(x: cx - plusArm, y: cy))
            plusPath.addLine(to: CGPoint(x: cx + plusArm, y: cy))
            plusPath.move(to: CGPoint(x: cx, y: cy - plusArm))
            plusPath.addLine(to: CGPoint(x: cx, y: cy + plusArm))
            return JadeIconScene(layers: [
                .backJade(handle),
                .backJade(outer),
                .frontGlass(glass, shadow: true),
                .stroke(plusPath, width: 2.0, role: .deepMark)
            ])

        case .highlighter:
            // 朱砂蜜玉笔 · Chisel-tip honey-amber jade marker locked 1:1 to its advancing horizontal highlight bar
            let glide = g.lerp(0, 3.6, t)
            let contactX = 10.0 + glide
            let barY: CGFloat = 19.2
            let rot: CGFloat = -42
            let sweep = g.rect(4.6, barY - 1.6, (contactX - 4.6) + 2.6, 3.2, r: 1.6)
            let rawNib = g.poly([(0.0, 0.0), (5.0, -3.2), (5.6, -3.2), (5.6, 3.2), (2.0, 1.8)], radii: [0.55, 0.35, 0, 0, 0.55])
            let rawBody = g.rect(5.0, -3.4, 13.6, 6.8, radii: (0.7, 2.1, 2.1, 0.7))
            let nib = g.transformed(rawNib, translate: (contactX, barY), rotateDeg: rot, pivot: .zero)
            let body = g.transformed(rawBody, translate: (contactX, barY), rotateDeg: rot, pivot: .zero)
            return JadeIconScene(layers: [
                .frontGlass(sweep, shadow: false),
                .frontGlass(nib, shadow: true),
                .backJade(body)
            ])

        case .galleryFrame:
            // 宋瓷画框轴 · Song-porcelain mounted picture frame expanding with parallax moon, mountains & popping seal
            let expand = g.lerp(0, 1.4, t)
            let outer = g.rect(4.4 - expand * 0.5, 3.2 - expand * 0.5, 22.2 + expand, 18.6 + expand, r: kr)
            let mat = g.rect(7.2, 5.6, 16.6, 13.8, r: cr)
            let mtnLift = g.lerp(0, -0.9, t)
            let mtn = g.poly([(7.2, 19.4), (12.2, 11.4 + mtnLift), (16.0, 15.4 + mtnLift), (19.2, 12.6 + mtnLift), (23.8, 19.4)], r: 0.9)
            let moonY = g.lerp(9.0, 7.7, t)
            let sealLift = g.lerp(0, -1.3, t)
            let seal = g.transformed(
                g.rect(19.6, 15.0 + sealLift, 2.6, 2.6, r: 0.45),
                scaleX: g.lerp(1.0, 1.15, t),
                pivot: CGPoint(x: 20.9, y: 16.3 + sealLift)
            )
            return JadeIconScene(layers: [
                .backJade(outer),
                .ivory(mat),
                .clipped(mat, [
                    .backJade(mtn, shadow: false, outline: false),
                    .frontGlass(g.circle(18.6, moonY, 1.8), outline: false),
                    .fill(seal, role: .cinnabarSeal)
                ])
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
