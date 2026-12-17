import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

extension JadeIconScene {
    // MARK: - Categories C (Content & Files: 36) & E (System & Settings: 19)

    static func contentAndSettingsScene(_ icon: JadeIconName, t: CGFloat) -> JadeIconScene? {
        let g = JadeIconGeo.self
        let kr = g.kr
        let cr = g.cr

        switch icon {

        // MARK: Category C — Content Types, Files & Smart Groups (22)

        case .text:
            // 雕版字帖 · Carved jade plaque + rising ivory Xuan panel + crisp serif 'T' lifting cleanly
            let frame = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let sheetLift = g.lerp(0, -0.9, t)
            let inner = g.rect(7.6, 4.6 + sheetLift, 15.8, 15.8, r: cr)
            let lift = g.lerp(0, -1.5, t)
            let tGlyph = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 10.6, y: 8.6))
                    p.addLine(to: CGPoint(x: 20.4, y: 8.6))
                    p.move(to: CGPoint(x: 15.5, y: 8.6))
                    p.addLine(to: CGPoint(x: 15.5, y: 17.8))
                    p.move(to: CGPoint(x: 13.0, y: 17.8))
                    p.addLine(to: CGPoint(x: 18.0, y: 17.8))
                },
                translate: (0, lift),
                scaleX: g.lerp(1.0, 1.09, t),
                pivot: CGPoint(x: 15.5, y: 13.2)
            )
            return JadeIconScene(layers: [
                .backJade(frame),
                .ivory(inner),
                .frontGlass(g.rect(5.2, 15.4, 20.6, 7.4, radii: (1.6, 1.6, kr, kr))),
                .stroke(tGlyph, width: 2.3, role: .deepMark)
            ])

        case .image:
            // 青绿山水画 · Two fanned landscape prints (back jade frame + front liquid-glass mist mountains & ivory moon)
            let backFrame = g.transformed(
                g.rect(6.2, 3.0, 18.6, 14.8, r: kr),
                translate: (g.lerp(0, -1.3, t), g.lerp(0, -1.1, t)),
                rotateDeg: g.lerp(0, -9, t),
                pivot: CGPoint(x: 15.5, y: 21.4)
            )
            let frontRect = g.rect(4.2, 5.6, 22.6, 16.0, r: kr)
            let frontX = g.lerp(0, 0.5, t), frontY = g.lerp(0, 0.2, t), frontRot = g.lerp(0, 4, t)
            let frontPivot = CGPoint(x: 15.5, y: 21.4)
            let frontFrame = g.transformed(frontRect, translate: (frontX, frontY), rotateDeg: frontRot, pivot: frontPivot)
            let moon = g.transformed(g.circle(20.6, 9.8, 2.4), translate: (frontX, frontY), rotateDeg: frontRot, pivot: frontPivot)
            let mtn1 = g.transformed(g.poly([(2, 23), (2, 19.6), (11.2, 11.4), (21.6, 20.4), (21.6, 23)], radii: [0, 0, 1.8, 0, 0]), translate: (frontX, frontY), rotateDeg: frontRot, pivot: frontPivot)
            let mtn2 = g.transformed(g.poly([(10, 23), (10, 20.8), (19.8, 13.6), (29, 20.4), (29, 23)], radii: [0, 0, 1.6, 0, 0]), translate: (frontX, frontY), rotateDeg: frontRot, pivot: frontPivot)
            return JadeIconScene(layers: [
                .backJade(backFrame, bandHeight: 14.8),
                .frontGlass(frontFrame, shadow: true),
                .clipped(frontFrame, [
                    .ivory(moon),
                    .backJade(mtn1, shadow: false, outline: false),
                    .fill(mtn2, role: .deepMark, opacity: 0.72)
                ])
            ])

        case .video:
            // 走马影匣 · Layered jade cinema projector whose lens widens and indicator bead glows
            let body = g.rect(4.2, 6.0, 15.8, 13.0, r: kr)
            let wx = g.lerp(7.4, 8.6, t), wy = g.lerp(4.6, 6.0, t)
            let lens = g.poly([(18.8, 9.6), (18.8 + wx, 12.5 - wy), (18.8 + wx, 12.5 + wy), (18.8, 15.4)], radii: [0.6, 1.4, 1.4, 0.6])
            let dot = g.circle(9.0, 10.4, g.lerp(1.8, 2.3, t))
            return JadeIconScene(layers: [
                .backJade(body, bandHeight: 13.0),
                .frontGlass(lens, shadow: true),
                .fill(dot, role: .cinnabarSeal)
            ])

        case .code:
            // 紫玉符码 · Layered lavender jade code bezel framing frosted viewport with high-contrast `< / >` parting outward
            let body = g.rect(4.0, 3.3, 23.0, 18.4, r: kr)
            let viewport = g.rect(6.0, 5.5, 19.0, 14.0, r: cr)
            let spread = g.lerp(0, 0.9, t)
            let leftAngle = g.polyline([(11.8 - spread, 9.2), (8.8 - spread, 12.5), (11.8 - spread, 15.8)])
            let rightAngle = g.polyline([(19.2 + spread, 9.2), (22.2 + spread, 12.5), (19.2 + spread, 15.8)])
            let slash = g.transformed(g.polyline([(16.7, 8.7), (14.3, 16.3)]), rotateDeg: g.lerp(0, -10, t))
            return JadeIconScene(layers: [
                .backJade(body, bandHeight: 18.4),
                .frontGlass(viewport, shadow: true),
                .stroke(leftAngle, width: 2.0, role: .deepMark),
                .stroke(rightAngle, width: 2.0, role: .deepMark),
                .stroke(slash, width: 1.85, role: .deepMark)
            ])

        case .link:
            // 双环玉扣 · Two interlocking blue-water jade rings rotating & drawing snug
            let gap = g.lerp(4.2, 3.4, t)
            let rot = g.lerp(-45, -38, t)
            let r1 = g.transformed(g.capsuleRing(cx: 15.5 - gap, cy: 12.5, w: 15.0, h: 9.2, wall: 2.8), rotateDeg: rot)
            let r2 = g.transformed(g.capsuleRing(cx: 15.5 + gap, cy: 12.5, w: 15.0, h: 9.2, wall: 2.8), rotateDeg: rot)
            return JadeIconScene(layers: [
                .backJade(r1, evenOdd: true),
                .frontGlass(r2, shadow: true, evenOdd: true)
            ])

        case .document:
            // 玉签折页 · Celadon jade page with animated peeling corner fold + ivory text lines + cinnabar seal
            let cut = g.lerp(6.4, 8.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let seal = g.rect(17.6, 16.6, 3.6, 3.6, r: 0.7)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .stroke(g.lines(x: 9.8, y: 11.4, widths: [11.0, 6.6]), width: 1.7, role: .whiteMark),
                .fill(seal, role: .cinnabarSeal),
                .frontGlass(fold, shadow: true)
            ])

        case .archive:
            // 封缄蜜玉匣 · Honey-amber jade coffer with silk ribbon & tightening jade seal clasp
            let box = g.rect(5.4, 2.2, 20.2, 20.6, r: kr)
            let front = g.rect(5.4, 13.6, 20.2, 9.2, radii: (1.8, 1.8, kr, kr))
            let ribbon = g.rect(13.8, 2.2, 3.4, 20.6, r: 0)
            let claspY = g.lerp(11.4, 13.2, t)
            let clasp = g.rect(11.6, claspY, 7.8, 5.2, r: 1.5)
            return JadeIconScene(layers: [
                .backJade(box),
                .ivory(ribbon),
                .frontGlass(front, shadow: true),
                .frontGlass(clasp, shadow: true),
                .fill(g.circle(15.5, claspY + 2.6, 1.3), role: .cinnabarSeal)
            ])

        case .unarchive:
            // 启封蜜玉匣 · Splayed open amber jade coffer with clipped rising ivory slip & knockout-isolated arrow
            let leftLid = g.poly([(5.4, 8.4), (3.8, 3.2), (11.4, 3.2), (12.2, 8.4)], radii: [0.8, 1.5, 1.2, 0.6])
            let rightLid = g.poly([(18.8, 8.4), (19.6, 3.2), (27.2, 3.2), (25.6, 8.4)], radii: [0.6, 1.2, 1.5, 0.8])
            let box = g.rect(5.4, 7.6, 20.2, 14.4, r: kr)
            let apertureClip = g.rect(7.8, 0.6, 15.4, 13.8, r: 0)
            let slip = g.rect(8.8, g.lerp(8.8, 5.4, t), 13.4, 8.2, r: cr)
            let front = g.rect(5.4, 13.4, 20.2, 8.6, radii: (1.8, 1.8, kr, kr))
            let lift = g.lerp(0, -2.0, t)
            let arrow = g.arrow(from: (15.5, 12.2 + lift), to: (15.5, 3.2 + lift), headLength: 3.6, headHalfWidth: 2.9)
            let arrowShape = Path { p in
                p.addPath(arrow.shaft.strokedPath(.init(lineWidth: 2.2, lineCap: .round, lineJoin: .round)))
                p.addPath(arrow.head)
            }
            let arrowMoat = Path { p in
                p.addPath(arrow.shaft.strokedPath(.init(lineWidth: 5.4, lineCap: .round, lineJoin: .round)))
                p.addPath(g.arrowHead(tip: (15.5, 1.5 + lift), dir: (0, -1), length: 6.0, halfWidth: 4.7, corner: 0.8))
            }
            return JadeIconScene(layers: [
                .knockout(mask: arrowMoat, children: [
                    .backJade(leftLid, shadow: false),
                    .backJade(rightLid, shadow: false),
                    .backJade(box, bandHeight: 14.4),
                    .clipped(apertureClip, [
                        .ivory(slip, outline: true)
                    ])
                ]),
                .frontGlass(front, bandHeight: 8.6, shadow: true),
                .backJade(arrowShape, shadow: false)
            ])

        case .tag:
            // 青玉腰佩 · Traditional carved waist jade pendant swinging smoothly around its silk eyelet
            let swing = 12.0 * g.dampedWave(t, cycles: 1.5)
            let pivot = CGPoint(x: 9.6, y: 5.7)
            let body = g.transformed(
                g.poly([(5.2, 3.5), (15.6, 3.5), (25.8, 13.5), (16.4, 22.3), (5.2, 12.1)], r: 2.0),
                rotateDeg: swing,
                pivot: pivot
            )
            let inner = g.transformed(
                g.poly([(9.6, 10.5), (15.6, 10.5), (21.4, 15.5), (16.2, 20.1), (9.6, 14.1)], r: 1.4),
                rotateDeg: swing,
                pivot: pivot
            )
            let hole = g.transformed(g.circle(10.0, 8.1, 2.0), rotateDeg: swing, pivot: pivot)
            return JadeIconScene(layers: [
                .backJade(body),
                .frontGlass(inner),
                .ivory(hole),
                .fill(g.transformed(g.circle(10.0, 8.1, 0.9), rotateDeg: swing, pivot: pivot), role: .cinnabarSeal)
            ])

        case .clock:
            // 玉璧日晷 · Layered jade clock resting at 10:08, advancing 25 minutes with translucent time sweep
            let disc = g.circle(15.5, 12.5, 11.4)
            let dial = g.circle(15.5, 12.5, 8.2)
            let baseMin: CGFloat = 10 * 60 + 8
            let sweepDeg = g.lerp(0, 150, t)
            let mAngle = baseMin * 6 + sweepDeg
            let hAngle = baseMin / 2 + sweepDeg / 12
            let sweepPath = g.sector(startDeg: baseMin * 6, sweepDeg: sweepDeg, r: 7.0)
            let hh = g.transformed(g.polyline([(15.5, 12.5), (15.5, 8.4)]), rotateDeg: hAngle)
            let mh = g.transformed(g.polyline([(15.5, 12.5), (15.5, 6.2)]), rotateDeg: mAngle)
            return JadeIconScene(layers: [
                .backJade(disc),
                .ivory(dial),
                .frontGlass(sweepPath, outline: false),
                .stroke(hh, width: 2.5, role: .accent, opacity: 0.72),
                .stroke(mh, width: 2.0, role: .deepMark),
                .fill(g.circle(15.5, 12.5, 1.7), role: .deepMark)
            ])

        case .stopwatch:
            // 鎏金玉表刻漏 · Amber jade stopwatch with pressing top crown, frosted elapsed sector & revolving hand
            let s = g.springSettle(t)
            let press = g.lerp(0, 0.75, s)
            let sweepDeg = g.lerp(75, 215, s)
            let crown = g.rect(12.6, 1.8 + press, 5.8, 2.6, r: 1.1)
            let pusher = g.transformed(g.rect(21.4, 4.6, 3.0, 2.2, r: 0.9), rotateDeg: 38, pivot: CGPoint(x: 22.9, y: 5.7))
            let disc = g.circle(15.5, 13.6, 9.6)
            let dial = g.circle(15.5, 13.6, 6.8)
            let sweep = g.sector(cx: 15.5, cy: 13.6, startDeg: 0, sweepDeg: sweepDeg, r: 6.2)
            let hand = g.transformed(
                g.polyline([(15.5, 13.6), (15.5, 7.8)]),
                rotateDeg: sweepDeg,
                pivot: CGPoint(x: 15.5, y: 13.6)
            )
            return JadeIconScene(layers: [
                .backJade(crown, shadow: false),
                .backJade(pusher, shadow: false),
                .backJade(disc),
                .ivory(dial),
                .frontGlass(sweep, outline: false),
                .stroke(hand, width: 2.0, role: .deepMark),
                .fill(g.circle(15.5, 13.6, 1.55), role: .cinnabarSeal)
            ])

        case .desktop:
            // 玉屏画案 · Blue-water jade monitor screen with rising frosted card & carved stand
            let stand = g.poly([(13.0, 18.8), (18.0, 18.8), (19.6, 22.8), (11.4, 22.8)], r: 1.0)
            let frame = g.rect(4.0, 2.8, 23.0, 16.4, r: kr)
            let screen = g.rect(6.2, 5.0, 18.6, 12.0, r: cr)
            let card = g.rect(13.8, g.lerp(10.0, 7.6, t), 9.0, 6.6, r: 1.4)
            return JadeIconScene(layers: [
                .backJade(stand, shadow: false),
                .backJade(frame),
                .ivory(screen),
                .frontGlass(card, shadow: true)
            ])

        case .download:
            // 落玉入盘 · Round jade disc back, curved liquid-glass lower bowl (`frontPiece`), descending arrow
            let disc = g.circle(15.5, 12.5, 11.4)
            let tipY = g.lerp(12.6, 14.0, t)
            let chordY = g.lerp(15.8, 17.0, t)
            let bowl = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: chordY, cornerRadius: 2.0)
            let shaft = g.polyline([(15.5, tipY - 7.8), (15.5, tipY - 1.6)])
            let head = g.arrowHead(tip: (15.5, tipY + 0.8), dir: (0, 1), length: 3.8, halfWidth: 3.0)
            return JadeIconScene(layers: [
                .backJade(disc),
                .stroke(shaft, width: 2.3, role: .whiteMark),
                .fill(head, role: .whiteMark),
                .frontGlass(bowl, shadow: true)
            ])

        case .music:
            // 芙蓉玉磬 · Optically centered double jade chime notes lifting as a unified rigid body
            let lift = g.lerp(0, -1.6, t)
            let tilt = g.lerp(0, -6, t)
            let beam = g.transformed(
                g.poly([
                    (11.2, 5.0), (23.6, 2.6), (23.6, 16.8), (21.2, 16.8),
                    (21.2, 6.2), (13.6, 7.8), (13.6, 18.8), (11.2, 18.8)
                ], radii: [0.9, 0.9, 0.6, 0.6, 0.3, 0.3, 0.6, 0.6]),
                translate: (0, lift),
                rotateDeg: tilt
            )
            let h1Rest = g.transformed(g.oval(9.8, 19.0, 3.6, 2.7), rotateDeg: -16, pivot: CGPoint(x: 9.8, y: 19.0))
            let h2Rest = g.transformed(g.oval(19.8, 17.0, 3.6, 2.7), rotateDeg: -16, pivot: CGPoint(x: 19.8, y: 17.0))
            let h1 = g.transformed(h1Rest, translate: (0, lift), rotateDeg: tilt)
            let h2 = g.transformed(h2Rest, translate: (0, lift), rotateDeg: tilt)
            return JadeIconScene(layers: [
                .backJade(beam),
                .frontGlass(h1, shadow: true),
                .frontGlass(h2, shadow: true)
            ])

        case .book:
            // 线装古籍 · Traditional Chinese thread-bound book with visible ivory pages at rest & smooth opening cover
            let backCover = g.rect(6.2, 2.2, 18.6, 20.6, r: kr)
            let pages = g.rect(8.6, 4.0, 14.4, 17.0, r: cr)
            let coverW = g.lerp(15.2, 11.4, t)
            let frontCover = g.rect(6.2, 2.2, coverW, 20.6, radii: (kr, 1.8, 1.8, kr))
            let stitches = Path { p in
                for y in [6.4, 10.4, 14.6, 18.6] as [CGFloat] {
                    p.move(to: CGPoint(x: 6.8, y: y)); p.addLine(to: CGPoint(x: 9.6, y: y))
                }
            }
            let slipX = 6.2 + coverW - 4.6
            let titleSlip = g.rect(slipX, 5.2, 3.2, 9.0, r: 0.7)
            return JadeIconScene(layers: [
                .backJade(backCover, bandHeight: 20.6),
                .ivory(pages),
                .stroke(g.lines(x: 18.2, y: 8.2, widths: [3.4, 3.4, 3.4]), width: 1.4, role: .softLine),
                .frontGlass(frontCover, bandHeight: 20.6, shadow: true),
                .stroke(stitches, width: 1.5, role: .deepMark),
                .ivory(titleSlip),
                .fill(g.circle(slipX + 1.6, 12.2, 0.9), role: .cinnabarSeal)
            ])

        case .workBag:
            // 玉扣公文匣 · Sculpted commuter portfolio satchel with curved anchored flap, twin straps & rising folio slip
            let bodyLift = g.lerp(0, -0.6, t)
            let handleArch = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 11.2, y: 7.0))
                    p.addLine(to: CGPoint(x: 11.2, y: 4.5))
                    p.addQuadCurve(to: CGPoint(x: 12.8, y: 3.0), control: CGPoint(x: 11.2, y: 3.0))
                    p.addLine(to: CGPoint(x: 18.2, y: 3.0))
                    p.addQuadCurve(to: CGPoint(x: 19.8, y: 4.5), control: CGPoint(x: 19.8, y: 3.0))
                    p.addLine(to: CGPoint(x: 19.8, y: 7.0))
                }.strokedPath(.init(lineWidth: 2.0, lineCap: .round, lineJoin: .round)),
                translate: (0, bodyLift)
            )
            let body = g.rect(4.2, 6.2 + bodyLift, 22.6, 16.4, r: kr)
            let slipY = g.lerp(11.4, 9.0, t) + bodyLift
            let folioSlip = g.rect(7.2, slipY, 16.6, 9.2, r: cr)
            let flapSideY = g.lerp(12.2, 10.2, t) + bodyLift
            let flapTipY = g.lerp(15.4, 12.4, t) + bodyLift
            let flap = g.poly([
                (4.2, 6.2 + bodyLift),
                (26.8, 6.2 + bodyLift),
                (26.8, flapSideY),
                (15.5, flapTipY),
                (4.2, flapSideY)
            ], radii: [kr, kr, 1.6, 2.2, 1.6])
            let straps = Path { p in
                p.move(to: CGPoint(x: 9.4, y: 7.6 + bodyLift))
                p.addLine(to: CGPoint(x: 9.4, y: flapSideY + 2.2))
                p.move(to: CGPoint(x: 21.6, y: 7.6 + bodyLift))
                p.addLine(to: CGPoint(x: 21.6, y: flapSideY + 2.2))
            }
            return JadeIconScene(layers: [
                .backJade(handleArch, shadow: false),
                .backJade(body, bandHeight: 16.4),
                .clipped(body, [
                    .ivory(folioSlip)
                ]),
                .frontGlass(flap, shadow: true),
                .stroke(straps, width: 1.8, role: .deepMark),
                .fill(g.circle(15.5, flapTipY - 1.8, 1.35), role: .cinnabarSeal)
            ])

        case .palette:
            // 青玉砚盘 · Carved jade artist palette with notch-clipped frosted glaze & 4 rippling pigment beads
            let body = Path { p in
                p.addArc(center: CGPoint(x: 15.5, y: 12.5), radius: 11.2, startAngle: .degrees(32), endAngle: .degrees(352), clockwise: false)
                p.addQuadCurve(to: CGPoint(x: 19.4, y: 16.2), control: CGPoint(x: 20.6, y: 12.6))
                p.addQuadCurve(to: CGPoint(x: 25.0, y: 18.4), control: CGPoint(x: 19.2, y: 19.8))
                p.closeSubpath()
            }
            let glaze = Path { p in
                p.addArc(center: CGPoint(x: 15.5, y: 12.5), radius: 8.6, startAngle: .degrees(36), endAngle: .degrees(350), clockwise: false)
                p.addQuadCurve(to: CGPoint(x: 17.8, y: 15.4), control: CGPoint(x: 18.8, y: 12.6))
                p.addQuadCurve(to: CGPoint(x: 22.5, y: 17.6), control: CGPoint(x: 17.8, y: 18.2))
                p.closeSubpath()
            }
            let p1 = sin(g.span(t, from: 0.00, to: 0.55) * .pi)
            let p2 = sin(g.span(t, from: 0.15, to: 0.70) * .pi)
            let p3 = sin(g.span(t, from: 0.30, to: 0.85) * .pi)
            let p4 = sin(g.span(t, from: 0.45, to: 1.00) * .pi)
            let r1 = g.lerp(1.85, 2.75, p1)
            let r2 = g.lerp(1.85, 2.75, p2)
            let r3 = g.lerp(1.85, 2.75, p3)
            let r4 = g.lerp(1.85, 2.75, p4)
            return JadeIconScene(layers: [
                .backJade(body),
                .clipped(body, [
                    .frontGlass(glaze, outline: false)
                ]),
                .fill(g.circle(10.0, 10.6 - 0.7 * p1, r1), role: .secondaryStone(.imperialEmerald)),
                .fill(g.circle(14.8, 7.2 - 0.7 * p2, r2), role: .secondaryStone(.blueWater)),
                .fill(g.circle(20.6, 9.2 - 0.7 * p3, r3), role: .secondaryStone(.amberHoney)),
                .fill(g.circle(11.4, 16.6 - 0.7 * p4, r4), role: .cinnabarSeal)
            ])

        case .flask:
            // 青瓷梅瓶 · Balanced lavender jade alchemical flask with clipped glass elixir & high-contrast rising bubbles
            let rim = g.rect(10.0, 1.8, 11.0, 3.6, r: 1.6)
            let bottle = g.poly([
                (11.9, 4.6), (19.1, 4.6), (19.1, 8.4),
                (24.2, 16.8), (22.2, 21.6), (8.8, 21.6), (6.8, 16.8),
                (11.9, 8.4)
            ], radii: [0.6, 0.6, 1.0, 2.4, 2.2, 2.2, 2.4, 1.0])
            let liquid = g.rect(5.5, 13.8, 20.0, 8.6, r: 0.8)
            let bSubY = g.lerp(19.2, 15.8, g.span(t, from: 0.0, to: 0.85))
            let bAirY = g.lerp(12.2, 8.8, g.span(t, from: 0.18, to: 1.0))
            return JadeIconScene(layers: [
                .backJade(bottle),
                .clipped(bottle, [
                    .frontGlass(liquid, outline: false),
                    .fill(g.circle(13.6, bSubY, 1.55), role: .deepMark),
                    .fill(g.circle(17.8, bSubY + 0.6, 1.15), role: .deepMark, opacity: 0.75),
                    .fill(g.circle(16.8, bAirY, 1.35), role: .whiteMark)
                ]),
                .frontGlass(rim, shadow: true)
            ])

        case .numberHash:
            // 井田玉印 · Carved square jade seal framing frosted plaque with high-contrast `#` grid revolving smoothly
            let seal = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let plaque = g.rect(7.6, 4.6, 15.8, 15.8, r: cr)
            let tilt = g.lerp(0, 14, t)
            let tighten = g.lerp(0, 0.55, t)
            let grid = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 10.2 + tighten, y: 10.3 + tighten * 0.4))
                    p.addLine(to: CGPoint(x: 20.8 - tighten, y: 10.3 + tighten * 0.4))
                    p.move(to: CGPoint(x: 10.2 + tighten, y: 14.7 - tighten * 0.4))
                    p.addLine(to: CGPoint(x: 20.8 - tighten, y: 14.7 - tighten * 0.4))
                    p.move(to: CGPoint(x: 13.3 + tighten * 0.4, y: 7.2 + tighten))
                    p.addLine(to: CGPoint(x: 13.3 + tighten * 0.4, y: 17.8 - tighten))
                    p.move(to: CGPoint(x: 17.7 - tighten * 0.4, y: 7.2 + tighten))
                    p.addLine(to: CGPoint(x: 17.7 - tighten * 0.4, y: 17.8 - tighten))
                },
                rotateDeg: tilt
            )
            return JadeIconScene(layers: [
                .backJade(seal, bandHeight: 20.6),
                .frontGlass(plaque, shadow: true),
                .stroke(grid, width: 2.1, role: .deepMark)
            ])

        case .sketchGem:
            // 琢玉宝钻 · Faceted honey-amber jade gem with luminous glass crown gleaming
            let s = g.lerp(1.0, 1.07, t)
            let rot = g.lerp(0, -6, t)
            let gem = g.transformed(
                g.poly([(9.4, 3.2), (21.6, 3.2), (26.4, 9.6), (15.5, 22.8), (4.6, 9.6)], radii: [1.4, 1.4, 1.4, 2.0, 1.4]),
                rotateDeg: rot,
                scaleX: s
            )
            let crown = g.transformed(
                g.poly([(9.4, 3.2), (21.6, 3.2), (26.4, 9.6), (4.6, 9.6)], radii: [1.4, 1.4, 1.0, 1.0]),
                rotateDeg: rot,
                scaleX: s
            )
            let facet = g.transformed(
                g.poly([(11.6, 9.6), (19.4, 9.6), (15.5, 21.4)], r: 0.6),
                rotateDeg: rot,
                scaleX: s
            )
            return JadeIconScene(layers: [
                .backJade(gem),
                .fill(facet, role: .whiteMark, opacity: 0.28),
                .frontGlass(crown, shadow: true)
            ])

        case .mail:
            // 青玉信笺 · Blue-water jade envelope with opening top flap, rising ivory letter & continuous frosted V-pocket
            let envelope = g.rect(4.0, 4.6, 23.0, 15.8, r: kr)
            let openFlap = g.poly([
                (4.6, 5.4), (15.5, g.lerp(5.4, 1.4, t)), (26.4, 5.4)
            ], radii: [0.8, 1.8, 0.8])
            let letterY = g.lerp(6.8, 2.4, t)
            let letter = g.rect(7.2, letterY, 16.6, 11.2, r: cr)
            let frontPocket = g.poly([
                (4.0, 5.4), (15.5, 13.0), (27.0, 5.4), (27.0, 20.4), (4.0, 20.4)
            ], radii: [1.4, 2.0, 1.4, kr, kr])
            return JadeIconScene(layers: [
                .backJade(openFlap, shadow: false),
                .backJade(envelope, bandHeight: 15.8),
                .ivory(letter, outline: true),
                .stroke(g.lines(x: 10.2, y: letterY + 2.8, widths: [10.6, 7.0], spacing: 2.8), width: 1.5, role: .softLine),
                .frontGlass(frontPocket, shadow: true),
                .fill(g.circle(15.5, 13.8, 1.55), role: .cinnabarSeal)
            ])

        case .missingFile:
            // 断签残卷 · Amber jade folded document gently parted along a diagonal seam
            let split = g.lerp(0, 1.1, t)
            let upper = g.transformed(
                g.poly([
                    (6.4, 2.2), (18.4, 2.2), (24.6, 8.4), (24.6, 11.2), (6.4, 13.6)
                ], radii: [kr, 0.7, 0.7, 0.8, 0.8]),
                translate: (-split * 0.4, -split * 0.8)
            )
            let lower = g.transformed(
                g.poly([
                    (6.4, 15.8), (24.6, 13.4), (24.6, 22.8), (6.4, 22.8)
                ], radii: [0.8, 0.8, kr, kr]),
                translate: (split * 0.4, split * 0.8)
            )
            return JadeIconScene(layers: [
                .backJade(upper),
                .stroke(g.transformed(g.lines(x: 9.6, y: 7.4, widths: [7.6]), translate: (-split * 0.4, -split * 0.8)), width: 1.6, role: .whiteMark),
                .frontGlass(lower, shadow: true),
                .fill(g.transformed(g.circle(15.5, 18.6, 1.6), translate: (split * 0.4, split * 0.8)), role: .cinnabarSeal)
            ])

        case .sourceApp:
            // 玉窗溯源 · Sculpted jade application window with lifting liquid-glass origin seal tile
            let windowFrame = g.rect(4.2, 3.3, 22.6, 18.4, r: kr)
            let viewport = g.rect(6.6, 8.4, 17.8, 11.2, r: cr)
            let lift = g.lerp(0, -1.2, t)
            let sealTile = g.transformed(g.rect(11.3, 10.0, 8.4, 8.4, r: 1.8), translate: (0, lift))
            let sealDotR = g.lerp(1.75, 2.15, t)
            let sealDot = g.circle(15.5, 14.2 + lift, sealDotR)
            let dot1 = g.circle(7.6, 5.9, 1.05)
            let dot2 = g.circle(10.8, 5.9, 1.05)
            return JadeIconScene(layers: [
                .backJade(windowFrame, bandHeight: 18.4),
                .fill(dot1, role: .whiteMark, opacity: 0.90),
                .fill(dot2, role: .whiteMark, opacity: 0.62),
                .ivory(viewport),
                .frontGlass(sealTile, shadow: true),
                .fill(sealDot, role: .cinnabarSeal)
            ])

        case .fileSize:
            // 玉量衡筒 · Blue-water jade graduated measuring cylinder with rising frosted level converging onto gauge ticks
            let vessel = g.rect(6.2, 2.2, 18.6, 20.6, r: kr)
            let cavity = g.rect(8.6, 4.6, 13.8, 15.8, r: cr)
            let levelY = g.lerp(13.6, 8.8, t)
            let liquid = g.rect(8.2, levelY, 14.6, 21.0 - levelY, r: 0.8)
            let ticks = Path { p in
                for y in [8.4, 12.2, 16.0] as [CGFloat] {
                    p.move(to: CGPoint(x: 17.6, y: y)); p.addLine(to: CGPoint(x: 21.0, y: y))
                }
            }
            return JadeIconScene(layers: [
                .backJade(vessel, bandHeight: 20.6),
                .ivory(cavity),
                .clipped(cavity, [
                    .frontGlass(liquid, outline: false)
                ]),
                .stroke(ticks, width: 1.6, role: .deepMark),
                .fill(g.circle(11.8, levelY, 1.55), role: .cinnabarSeal)
            ])

        case .cameraLens:
            // 玉瞳光圈 · Blue-water jade optical lens barrel with 6 revolving shutter blades & dilating pupil
            let barrel = g.circle(15.5, 12.5, 11.3)
            let glass = g.circle(15.5, 12.5, 8.0)
            let rot = g.lerp(0, 36, t)
            let pupilR = g.lerp(2.7, 3.9, t)
            let blades = g.transformed(
                Path { p in
                    for i in 0..<6 {
                        let a = Double(i) * .pi / 3.0
                        let ca = CGFloat(cos(a)), sa = CGFloat(sin(a))
                        let tx = -sa, ty = ca
                        let start = CGPoint(x: 15.5 + ca * pupilR, y: 12.5 + sa * pupilR)
                        let end = CGPoint(x: start.x + tx * 8.4, y: start.y + ty * 8.4)
                        p.move(to: start)
                        p.addLine(to: end)
                    }
                },
                rotateDeg: rot
            )
            return JadeIconScene(layers: [
                .backJade(barrel),
                .frontGlass(glass, shadow: true),
                .clipped(glass, [
                    .stroke(blades, width: 1.6, role: .deepMark),
                    .backJade(g.circle(15.5, 12.5, pupilR), shadow: false, outline: false),
                    .fill(g.circle(15.5 - pupilR * 0.34, 12.5 - pupilR * 0.34, 0.95), role: .whiteMark)
                ])
            ])

        case .locationPin:
            // 朱砂地标 · Cinnabar jade map pin rocking smoothly from its grounded base ripple & returning to rest
            let rock = g.rattle(t, amplitude: 14.0, halfTurns: 3.0)
            let hop = -1.5 * g.bump(t)
            let pivot = CGPoint(x: 15.5, y: 21.4)
            let rawPin = Path { p in
                p.addArc(
                    center: CGPoint(x: 15.5, y: 9.8),
                    radius: 7.8,
                    startAngle: .degrees(156),
                    endAngle: .degrees(24),
                    clockwise: false
                )
                p.addQuadCurve(to: CGPoint(x: 15.5, y: 21.4), control: CGPoint(x: 20.6, y: 16.4))
                p.addQuadCurve(to: CGPoint(x: 15.5 - 7.8 * cos(24.0 * .pi / 180.0), y: 9.8 + 7.8 * sin(24.0 * .pi / 180.0)), control: CGPoint(x: 10.4, y: 16.4))
                p.closeSubpath()
            }
            let pin = g.transformed(rawPin, translate: (0, hop), rotateDeg: rock, pivot: pivot)
            let ring = g.transformed(g.circle(15.5, 9.8, 4.1), translate: (0, hop), rotateDeg: rock, pivot: pivot)
            let core = g.transformed(g.circle(15.5, 9.8, 1.85), translate: (0, hop), rotateDeg: rock, pivot: pivot)
            let ground = g.oval(15.5, 22.0, g.lerp(5.8, 6.8, g.bump(t)), 1.7)
            return JadeIconScene(layers: [
                .frontGlass(ground, shadow: false),
                .backJade(pin),
                .ivory(ring, outline: true),
                .fill(core, role: .cinnabarSeal)
            ])

        // MARK: Common File-Format Extension Icons (14)

        case .filePDF:
            // 朱砂折页玉卷 · Crimson jade folded page + clipped ivory parchment with open-aperture PDF trefoil ribbon
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let panel = g.rect(8.4, 9.4, 14.2, 11.4, r: cr)
            let lift = g.lerp(0, -0.45, t)
            let rawRibbon = Path { p in
                p.move(to: CGPoint(x: 11.2, y: 18.4))
                p.addCurve(
                    to: CGPoint(x: 15.5, y: 11.6),
                    control1: CGPoint(x: 12.6, y: 15.8),
                    control2: CGPoint(x: 14.4, y: 12.4)
                )
                p.addCurve(
                    to: CGPoint(x: 19.8, y: 17.4),
                    control1: CGPoint(x: 16.6, y: 12.6),
                    control2: CGPoint(x: 18.2, y: 15.6)
                )
                p.addCurve(
                    to: CGPoint(x: 11.2, y: 18.4),
                    control1: CGPoint(x: 17.6, y: 15.4),
                    control2: CGPoint(x: 13.4, y: 15.4)
                )
            }
            let ribbon = g.transformed(rawRibbon, translate: (0, lift), scaleX: g.lerp(1.0, 1.05, t), pivot: CGPoint(x: 15.5, y: 15.2))
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(panel),
                .clipped(panel, [
                    .stroke(ribbon, width: 1.85, role: .cinnabarSeal)
                ]),
                .frontGlass(fold, shadow: true)
            ])

        case .fileMarkdown:
            // 青玉墨简折页 · Open-layout jade folded page + generous `M ↓` marks + sleek frosted lower band
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let drop = g.lerp(0, 1.2, t)
            let mGlyph = g.polyline([(9.2, 15.6), (9.2, 9.6), (12.2, 13.2), (15.2, 9.6), (15.2, 15.6)])
            let downArrow = g.arrow(from: (20.0, 9.2 + drop * 0.35), to: (20.0, 16.2 + drop), headLength: 2.8, headHalfWidth: 2.2)
            let lowerBand = g.rect(6.4, 18.0, 18.2, 5.2, radii: (1.4, 1.4, kr, kr))
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .stroke(mGlyph, width: 1.95, role: .whiteMark),
                .stroke(downArrow.shaft, width: 1.95, role: .whiteMark),
                .fill(downArrow.head, role: .whiteMark),
                .frontGlass(lowerBand, shadow: false),
                .stroke(g.lines(x: 10.0, y: 20.6, widths: [g.lerp(8.2, 11.0, t)]), width: 1.5, role: .deepMark),
                .frontGlass(fold, shadow: true)
            ])

        case .fileWord:
            // 晴水文书折页 · Blue-water jade folded page + bold `W` crest + frosted lower text band
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let lift = g.lerp(0, -0.7, t)
            let wGlyph = g.polyline([
                (10.0, 9.8 + lift), (12.0, 15.8 + lift), (15.5, 11.4 + lift),
                (19.0, 15.8 + lift), (21.0, 9.8 + lift)
            ])
            let lowerBand = g.rect(6.4, 17.6, 18.2, 5.6, radii: (1.4, 1.4, kr, kr))
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .stroke(wGlyph, width: 2.0, role: .whiteMark),
                .frontGlass(lowerBand, shadow: false),
                .stroke(g.lines(x: 9.8, y: 20.4, widths: [g.lerp(8.6, 11.4, t)]), width: 1.5, role: .deepMark),
                .frontGlass(fold, shadow: true)
            ])

        case .fileSpreadsheet:
            // 翠玉算表折页 · Jade folded page + ivory spreadsheet grid + illuminated sliding header cell
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let gridBox = g.rect(8.8, 9.8, 13.4, 10.6, r: cr)
            let activeCell = g.rect(g.lerp(9.2, 15.6, t), 10.2, 6.2, 3.2, r: 0.7)
            let gridLines = Path { p in
                p.move(to: CGPoint(x: 15.5, y: 9.8)); p.addLine(to: CGPoint(x: 15.5, y: 20.4))
                p.move(to: CGPoint(x: 8.8, y: 13.6)); p.addLine(to: CGPoint(x: 22.2, y: 13.6))
                p.move(to: CGPoint(x: 8.8, y: 17.0)); p.addLine(to: CGPoint(x: 22.2, y: 17.0))
            }
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(gridBox),
                .fill(activeCell, role: .accent, opacity: 0.42),
                .stroke(gridLines, width: 1.4, role: .deepMark),
                .frontGlass(fold, shadow: true)
            ])

        case .filePresentation:
            // 蜜玉幻灯折页 · Honey-amber folded page + ivory slide screen with rising chart bars & stand
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let screen = g.rect(8.6, 9.6, 13.8, 8.6, r: cr)
            let h1 = g.lerp(3.2, 4.4, t)
            let h2 = g.lerp(5.0, 6.2, t)
            let h3 = g.lerp(3.8, 5.4, t)
            let b1 = g.rect(10.6, 17.0 - h1, 2.4, h1, r: 0.6)
            let b2 = g.rect(14.3, 17.0 - h2, 2.4, h2, r: 0.6)
            let b3 = g.rect(18.0, 17.0 - h3, 2.4, h3, r: 0.6)
            let stand = Path { p in
                p.move(to: CGPoint(x: 15.5, y: 18.2)); p.addLine(to: CGPoint(x: 12.6, y: 20.9))
                p.move(to: CGPoint(x: 15.5, y: 18.2)); p.addLine(to: CGPoint(x: 18.4, y: 20.9))
            }
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(screen),
                .clipped(screen, [
                    .fill(b1, role: .accent, opacity: 0.80),
                    .fill(b2, role: .deepMark, opacity: 0.90),
                    .fill(b3, role: .cinnabarSeal, opacity: 0.85)
                ]),
                .stroke(stand, width: 1.6, role: .whiteMark),
                .frontGlass(fold, shadow: true)
            ])

        case .fileJSON:
            // 紫玉花括折页 · Lavender jade folded page + parting `{ }` curly braces & colon beads
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let spread = g.lerp(0, 1.0, t)
            let leftBrace = Path { p in
                p.move(to: CGPoint(x: 13.0 - spread, y: 10.6))
                p.addQuadCurve(to: CGPoint(x: 11.4 - spread, y: 13.2), control: CGPoint(x: 11.4 - spread, y: 10.8))
                p.addQuadCurve(to: CGPoint(x: 10.0 - spread, y: 15.2), control: CGPoint(x: 11.4 - spread, y: 15.0))
                p.addQuadCurve(to: CGPoint(x: 11.4 - spread, y: 17.2), control: CGPoint(x: 11.4 - spread, y: 15.4))
                p.addQuadCurve(to: CGPoint(x: 13.0 - spread, y: 19.8), control: CGPoint(x: 11.4 - spread, y: 19.6))
            }
            let rightBrace = Path { p in
                p.move(to: CGPoint(x: 18.0 + spread, y: 10.6))
                p.addQuadCurve(to: CGPoint(x: 19.6 + spread, y: 13.2), control: CGPoint(x: 19.6 + spread, y: 10.8))
                p.addQuadCurve(to: CGPoint(x: 21.0 + spread, y: 15.2), control: CGPoint(x: 19.6 + spread, y: 15.0))
                p.addQuadCurve(to: CGPoint(x: 19.6 + spread, y: 17.2), control: CGPoint(x: 19.6 + spread, y: 15.4))
                p.addQuadCurve(to: CGPoint(x: 18.0 + spread, y: 19.8), control: CGPoint(x: 19.6 + spread, y: 19.6))
            }
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .stroke(leftBrace, width: 1.9, role: .whiteMark),
                .stroke(rightBrace, width: 1.9, role: .whiteMark),
                .ivory(g.circle(15.5, 13.5, 1.15)),
                .ivory(g.circle(15.5, 16.9, 1.15)),
                .frontGlass(fold, shadow: true)
            ])

        case .fileHTML:
            // 晴水织网折页 · Blue-water jade folded page + parting `< / >` angle tags
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let spread = g.lerp(0, 0.9, t)
            let leftTag = g.polyline([(12.4 - spread, 12.2), (9.6 - spread, 15.2), (12.4 - spread, 18.2)])
            let rightTag = g.polyline([(18.6 + spread, 12.2), (21.4 + spread, 15.2), (18.6 + spread, 18.2)])
            let slash = g.transformed(
                g.polyline([(16.6, 11.4), (14.4, 19.0)]),
                rotateDeg: g.lerp(0, -10, t),
                pivot: CGPoint(x: 15.5, y: 15.2)
            )
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .stroke(leftTag, width: 2.0, role: .whiteMark),
                .stroke(rightTag, width: 2.0, role: .whiteMark),
                .stroke(slash, width: 1.85, role: .whiteMark, opacity: 0.85),
                .frontGlass(fold, shadow: true)
            ])

        case .fileCode:
            // 紫玉符码折页 · Lavender jade folded page + ivory terminal window with lively `>_` prompt advancing
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let screen = g.rect(8.6, 10.0, 13.8, 10.4, r: cr)
            let chevronNudge = g.lerp(0, 0.7, t)
            let cursorNudge = g.lerp(0, 1.6, t)
            let chevron = g.polyline([(10.6 + chevronNudge, 12.8), (13.6 + chevronNudge, 15.2), (10.6 + chevronNudge, 17.6)])
            let cursor = g.polyline([(14.8 + cursorNudge, 17.6), (18.8 + cursorNudge, 17.6)])
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(screen),
                .stroke(chevron, width: 2.0, role: .deepMark),
                .stroke(cursor, width: 2.0, role: .accent, opacity: g.lerp(1.0, 0.45, g.bump(t))),
                .frontGlass(fold, shadow: true)
            ])

        case .fileImage:
            // 晴水山水折页 · Blue-water jade folded page + clipped Song celadon peaks & rising ivory moon
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let frame = g.rect(8.6, 9.8, 13.8, 10.6, r: cr)
            let moon = g.circle(18.8, g.lerp(13.0, 11.7, t), 1.8)
            let peak1 = g.poly([(8.0, 21.0), (13.2, 13.8), (18.4, 21.0)], radii: [0, 1.2, 0])
            let peak2 = g.poly([(13.8, 21.0), (18.4, 15.6), (23.0, 21.0)], radii: [0, 1.0, 0])
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(frame),
                .clipped(frame, [
                    .fill(peak1, role: .accent, opacity: 0.78),
                    .fill(peak2, role: .deepMark, opacity: 0.82),
                    .fill(moon, role: .cinnabarSeal, opacity: 0.90)
                ]),
                .frontGlass(fold, shadow: true)
            ])

        case .fileAudio:
            // 芙蓉玉磬折页 · Rose-hibiscus jade folded page + ivory acoustic slip + bouncing musical chime note
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let panel = g.rect(8.6, 9.8, 13.8, 10.6, r: cr)
            let lift = g.lerp(0, -1.0, t)
            let stem = Path { p in
                p.move(to: CGPoint(x: 13.2, y: 17.6 + lift))
                p.addLine(to: CGPoint(x: 13.2, y: 12.2 + lift))
                p.addLine(to: CGPoint(x: 19.2, y: 11.2 + lift))
                p.addLine(to: CGPoint(x: 19.2, y: 16.4 + lift))
            }
            let n1 = g.oval(11.9, 17.7 + lift, 2.0, 1.5)
            let n2 = g.oval(17.9, 16.6 + lift, 2.0, 1.5)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(panel),
                .stroke(stem, width: 1.8, role: .deepMark),
                .fill(n1, role: .deepMark),
                .fill(n2, role: .deepMark),
                .frontGlass(fold, shadow: true)
            ])

        case .fileVideo:
            // 晴水影镜折页 · Blue-water jade folded page + ivory cinema medallion & advancing play triangle
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let medallion = g.circle(15.5, 15.0, 5.2)
            let push = g.lerp(0, 1.2, t)
            let play = g.transformed(
                g.poly([(13.6, 12.2), (18.6, 15.0), (13.6, 17.8)], r: 0.9),
                translate: (push, 0),
                scaleX: g.lerp(1.0, 1.12, t),
                pivot: CGPoint(x: 15.6, y: 15.0)
            )
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(medallion),
                .fill(play, role: .deepMark),
                .frontGlass(fold, shadow: true)
            ])

        case .fileArchive:
            // 蜜玉封缄折页 · Honey-amber jade folded page + left-shifted zipper track clear of hover fold & sliding clasp
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let zipperTrack = Path { p in
                for (i, y) in [4.8, 7.6, 10.4, 13.2].enumerated() {
                    let x: CGFloat = i.isMultiple(of: 2) ? 9.4 : 12.2
                    p.addRoundedRect(in: CGRect(x: x, y: y, width: 2.6, height: 2.1), cornerSize: CGSize(width: 0.6, height: 0.6))
                }
            }
            let claspY = g.lerp(16.0, 12.8, t)
            let clasp = g.rect(9.2, claspY, 5.8, 4.8, r: 1.3)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(zipperTrack),
                .frontGlass(clasp, shadow: true),
                .fill(g.circle(12.1, claspY + 2.4, 1.15), role: .cinnabarSeal),
                .frontGlass(fold, shadow: true)
            ])

        case .fileFont:
            // 芙蓉碑帖折页 · Rose-hibiscus jade folded page + ivory stele + lifting serif `A` glyph
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let stele = g.rect(8.6, 9.8, 13.8, 10.6, r: cr)
            let lift = g.lerp(0, -0.85, t)
            let aGlyph = Path { p in
                p.move(to: CGPoint(x: 11.4, y: 18.6 + lift))
                p.addLine(to: CGPoint(x: 15.5, y: 11.4 + lift))
                p.addLine(to: CGPoint(x: 19.6, y: 18.6 + lift))
                p.move(to: CGPoint(x: 12.8, y: 16.2 + lift))
                p.addLine(to: CGPoint(x: 18.2, y: 16.2 + lift))
                p.move(to: CGPoint(x: 10.4, y: 18.6 + lift))
                p.addLine(to: CGPoint(x: 12.6, y: 18.6 + lift))
                p.move(to: CGPoint(x: 18.4, y: 18.6 + lift))
                p.addLine(to: CGPoint(x: 20.6, y: 18.6 + lift))
            }
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(stele),
                .stroke(aGlyph, width: 1.85, role: .deepMark),
                .frontGlass(fold, shadow: true)
            ])

        case .fileDatabase:
            // 紫玉三叠玉缸 · Lavender jade folded page + 3 sculpted overlapping 3D cylinder drums parting smoothly
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let spread = g.lerp(0, 0.85, t)
            func cylinderDrum(topY: CGFloat, bodyH: CGFloat, bellyDrop: CGFloat) -> Path {
                Path { p in
                    p.move(to: CGPoint(x: 10.0, y: topY))
                    p.addLine(to: CGPoint(x: 21.0, y: topY))
                    p.addLine(to: CGPoint(x: 21.0, y: topY + bodyH))
                    p.addQuadCurve(
                        to: CGPoint(x: 10.0, y: topY + bodyH),
                        control: CGPoint(x: 15.5, y: topY + bodyH + bellyDrop)
                    )
                    p.closeSubpath()
                }
            }
            let tier3 = cylinderDrum(topY: 15.2 + spread * 0.5, bodyH: 3.4, bellyDrop: 2.8)
            let tier2 = cylinderDrum(topY: 12.2, bodyH: 3.4, bellyDrop: 2.8)
            let tier1 = g.oval(15.5, 11.4 - spread * 0.8, 5.5, 2.1)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(tier3),
                .frontGlass(tier2, shadow: true),
                .ivory(tier1, outline: true),
                .frontGlass(fold, shadow: true)
            ])

        // MARK: Category E — System & Settings (28)

        case .sliders:
            // 玉算调珠 · Carved jade abacus slider tracks with contrast-matched cabochon pearls gliding smoothly
            let frame = g.rect(4.6, 2.8, 21.8, 19.4, r: kr)
            let lowerGlass = g.rect(4.6, 15.0, 21.8, 7.2, radii: (1.6, 1.6, kr, kr))
            let p1 = g.lerp(11.4, 19.2, t)
            let p2 = g.lerp(19.6, 11.4, t)
            let p3 = g.lerp(13.6, 18.4, t)
            let upperTracks = Path { p in
                p.move(to: CGPoint(x: 8.0, y: 7.1)); p.addLine(to: CGPoint(x: 23.0, y: 7.1))
                p.move(to: CGPoint(x: 8.0, y: 11.9)); p.addLine(to: CGPoint(x: 23.0, y: 11.9))
            }
            let lowerTrack = g.polyline([(8.0, 18.5), (23.0, 18.5)])
            return JadeIconScene(layers: [
                .backJade(frame, bandHeight: 19.4),
                .frontGlass(lowerGlass),
                .stroke(upperTracks, width: 1.8, role: .whiteMark),
                .stroke(lowerTrack, width: 1.8, role: .deepMark),
                .ivory(g.circle(p1, 7.1, 2.1), outline: true),
                .ivory(g.circle(p2, 11.9, 2.1), outline: true),
                .backJade(g.circle(p3, 18.5, 2.1), shadow: false),
                .fill(g.circle(p3, 18.5, 0.75), role: .whiteMark)
            ])

        case .layoutSplit:
            // 双扉玉窗 · Jade window with frosted liquid-glass sidebar panel breathing wider
            let body = g.rect(4.2, 3.2, 22.6, 18.6, r: kr)
            let sideW = g.lerp(7.6, 10.2, t)
            let sidebar = g.rect(4.2, 3.2, sideW, 18.6, radii: (kr, 1.4, 1.4, kr))
            let main = g.rect(4.2 + sideW + 2.0, 5.6, max(4.0, 22.6 - sideW - 4.2), 13.8, r: cr)
            return JadeIconScene(layers: [
                .backJade(body),
                .ivory(main),
                .frontGlass(sidebar, shadow: true),
                .stroke(g.lines(x: 6.4, y: 8.0, widths: [3.2, 3.2, 3.2]), width: 1.5, role: .deepMark)
            ])

        case .cloudSync:
            // 祥云流转 · Layered auspicious Eastern cloud (`祥云`) gently swelling with rising sync arrow
            let l: (CGFloat, CGFloat, CGFloat) = (9.2, 16.5, g.lerp(5.8, 6.2, t))
            let top: (CGFloat, CGFloat, CGFloat) = (15.8, 10.5, g.lerp(7.9, 8.3, t))
            let r: (CGFloat, CGFloat, CGFloat) = (22.0, 16.9, g.lerp(5.4, 5.8, t))
            let cloudPath = g.cloud(left: l, top: top, right: r)
            let front = g.frontPiece(leftCircle: l, rightCircle: r, chordY: g.lerp(17.5, 18.3, t), cornerRadius: 1.9)
            let tipY = g.lerp(7.7, 5.9, t)
            let shaft = g.polyline([(15.5, tipY + 7.2), (15.5, tipY + 1.6)])
            let head = g.arrowHead(tip: (15.5, tipY - 0.6), dir: (0, -1), length: 3.6, halfWidth: 2.9)
            return JadeIconScene(layers: [
                .backJade(cloudPath),
                .stroke(shaft, width: 2.2, role: .whiteMark),
                .fill(head, role: .whiteMark),
                .frontGlass(front, shadow: true)
            ])

        case .shield:
            // 玉盾护符 · Sculpted celadon jade shield with low frosted base bevel, sweeping sheen & tracing crest
            let shieldPath = Path { p in
                p.move(to: CGPoint(x: 15.5, y: 2.0))
                p.addLine(to: CGPoint(x: 25.0, y: 5.8))
                p.addQuadCurve(to: CGPoint(x: 15.5, y: 23.2), control: CGPoint(x: 25.2, y: 17.6))
                p.addQuadCurve(to: CGPoint(x: 6.0, y: 5.8), control: CGPoint(x: 5.8, y: 17.6))
                p.closeSubpath()
            }
            let innerCrest = Path { p in
                p.move(to: CGPoint(x: 8.4, y: 7.0))
                p.addLine(to: CGPoint(x: 15.5, y: 4.3))
                p.addLine(to: CGPoint(x: 22.6, y: 7.0))
            }
            let lowerBase = g.rect(5.0, 17.8, 21.0, 6.0, r: 1.2)
            let sheen = g.transformed(
                g.rect(13.2 + g.lerp(-7.5, 7.5, t), 1.0, 4.6, 24.0, r: 1.0),
                rotateDeg: 24
            )
            let check = g.polyline([(11.0, 11.8), (14.3, 14.9), (20.2, 8.8)])
            return JadeIconScene(layers: [
                .backJade(shieldPath),
                .clipped(shieldPath, [
                    .frontGlass(lowerBase, outline: false),
                    .fill(sheen, role: .whiteMark, opacity: 0.24)
                ]),
                .stroke(innerCrest, width: 1.5, role: .whiteMark, opacity: 0.58, trimTo: g.lerp(0.28, 1.0, t)),
                .stroke(check, width: 2.4, role: .whiteMark)
            ])

        case .info:
            // 玉璧铭文 · Jade bi-disc with low frosted crescent and lively hopping white `i` strictly over backJade
            let disc = g.circle(15.5, 12.5, 11.4)
            let lower = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 19.0, cornerRadius: 1.5)
            let pulse = g.bump(t)
            let dot = g.circle(15.5, 7.0 - 1.6 * pulse, g.lerp(1.55, 1.9, pulse))
            let stem = g.polyline([(15.5, 11.0 - 0.6 * pulse), (15.5, 16.4 - 0.4 * pulse)])
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(lower),
                .fill(dot, role: .whiteMark),
                .stroke(stem, width: 2.5, role: .whiteMark)
            ])

        case .github:
            // 玉璧灵猫 · An Octocat silhouette on a jade bi-disc, with a tail that flicks at the tip.
            let center = (g.center.x, g.center.y, CGFloat(11.4))
            let disc = g.circle(center.0, center.1, center.2)
            let bevel = g.frontPiece(leftCircle: center, rightCircle: center, chordY: 20.5, cornerRadius: 1.5)
            let flick = g.dampedWave(t, cycles: 2.0)
            let tail = Path { p in
                p.move(to: CGPoint(x: 14.5, y: 17.4))
                p.addCurve(
                    to: CGPoint(x: 8.1 + 1.1 * flick, y: 16.2 - 5.2 * flick),
                    control1: CGPoint(x: 8.7, y: 20.6),
                    control2: CGPoint(x: 11.7, y: 16.3 - 3.5 * flick)
                )
            }
            let cat = Path { p in
                p.move(to: CGPoint(x: 14.2, y: 15.2))
                p.addCurve(
                    to: CGPoint(x: 10.6, y: 9.0),
                    control1: CGPoint(x: 9.5, y: 14.8),
                    control2: CGPoint(x: 8.9, y: 11.8)
                )
                p.addQuadCurve(to: CGPoint(x: 11.1, y: 5.6), control: CGPoint(x: 10.2, y: 7.3))
                p.addQuadCurve(to: CGPoint(x: 13.7, y: 7.0), control: CGPoint(x: 12.2, y: 5.7))
                p.addQuadCurve(to: CGPoint(x: 18.3, y: 7.0), control: CGPoint(x: 16.0, y: 6.5))
                p.addQuadCurve(to: CGPoint(x: 21.0, y: 5.6), control: CGPoint(x: 19.8, y: 5.7))
                p.addQuadCurve(to: CGPoint(x: 21.4, y: 9.0), control: CGPoint(x: 21.8, y: 7.5))
                p.addCurve(
                    to: CGPoint(x: 17.9, y: 15.2),
                    control1: CGPoint(x: 23.2, y: 11.8),
                    control2: CGPoint(x: 22.6, y: 14.8)
                )
                p.addQuadCurve(to: CGPoint(x: 18.4, y: 18.7), control: CGPoint(x: 18.8, y: 16.3))
                p.addQuadCurve(to: CGPoint(x: 13.7, y: 18.7), control: CGPoint(x: 16.0, y: 20.3))
                p.addQuadCurve(to: CGPoint(x: 14.2, y: 15.2), control: CGPoint(x: 13.3, y: 16.3))
                p.closeSubpath()
            }
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(bevel),
                .stroke(tail, width: 1.9, role: .whiteMark),
                .fill(cat, role: .whiteMark)
            ])

        case .globe:
            // 浑仪玉球 · Blue-water jade celestial sphere whose meridian refracts from whiteMark to deepMark across frontGlass
            let disc = g.circle(15.5, 12.5, 11.4)
            let chordY: CGFloat = 14.8
            let upperHalf = g.rect(3.8, 0.8, 23.4, chordY - 0.8, r: 0)
            let lowerGlass = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: chordY, cornerRadius: 1.8)
            let rx = g.lerp(4.6, 8.6, t)
            let meridian = g.oval(15.5, 12.5, rx, 11.4)
            let equator = g.polyline([(3.4, 12.5), (27.6, 12.5)])
            return JadeIconScene(layers: [
                .backJade(disc),
                .clipped(disc, [
                    .clipped(upperHalf, [
                        .stroke(meridian, width: 1.7, role: .whiteMark)
                    ]),
                    .stroke(equator, width: 1.7, role: .whiteMark),
                    .frontGlass(lowerGlass, outline: false),
                    .clipped(lowerGlass, [
                        .stroke(meridian, width: 1.7, role: .deepMark)
                    ])
                ])
            ])

        case .sunHorizon:
            // 山岚旭日 · Honey-amber jade sun rising smoothly from behind a frosted liquid-glass mountain ridge
            let sky = g.rect(4.2, 3.0, 22.6, 19.0, r: kr)
            let sunY = g.lerp(14.8, 11.2, t)
            let sun = g.circle(15.5, sunY, 5.2)
            let ridge = g.poly([(4.2, 16.0), (11.2, 13.0), (17.2, 15.8), (22.6, 13.6), (26.8, 16.0), (26.8, 22.0), (4.2, 22.0)], radii: [1.4, 2.0, 1.4, 2.0, 1.4, kr, kr])
            return JadeIconScene(layers: [
                .backJade(sky),
                .clipped(sky, [
                    .ivory(sun),
                    .frontGlass(ridge, shadow: true)
                ])
            ])

        case .bookmark:
            // 朱玉流苏签 · Cinnabar-red jade card with extending ivory silk tassel ribbon & gleaming star
            let card = g.rect(6.4, 1.8, 18.2, 21.4, r: kr)
            let ribbonY = g.lerp(13.2, 16.0, t)
            let ribbon = g.poly([(11.2, 1.8), (19.8, 1.8), (19.8, ribbonY), (15.5, ribbonY - 2.8), (11.2, ribbonY)], radii: [0, 0, 0.7, 0.7, 0.7])
            let starS = g.lerp(0.75, 1.05, t)
            let starPath = g.transformed(g.star(cx: 15.5, cy: ribbonY - 6.0, points: 5, rOut: 2.3, rIn: 1.1, corner: 0.35), scaleX: starS, pivot: CGPoint(x: 15.5, y: ribbonY - 6.0))
            let front = g.rect(6.4, 17.2, 18.2, 6.0, radii: (1.6, 1.6, kr, kr))
            return JadeIconScene(layers: [
                .backJade(card, bandHeight: 21.4),
                .ivory(ribbon),
                .fill(starPath, role: .cinnabarSeal),
                .frontGlass(front, shadow: true)
            ])

        case .warning:
            // 悬钟玉警 · Optically balanced crowned honey-amber warning tablet rattling cleanly & returning to rest
            let shake = g.rattle(t, amplitude: 14.0, halfTurns: 3.0)
            let rawTri = g.poly([
                (15.5, 1.4),
                (22.0, 10.4),
                (26.4, 20.8),
                (4.6, 20.8),
                (9.0, 10.4)
            ], radii: [2.6, 3.0, 2.6, 2.6, 3.0])
            let tri = g.transformed(rawTri, rotateDeg: shake)
            let lowerBand = g.transformed(g.rect(3.0, 15.0, 25.0, 7.0, r: 1.4), rotateDeg: shake)
            let stem = g.transformed(g.polyline([(15.5, 7.8), (15.5, 13.0)]), rotateDeg: shake)
            let dot = g.transformed(g.circle(15.5, 16.9, 1.55), rotateDeg: shake)
            return JadeIconScene(layers: [
                .backJade(tri),
                .clipped(tri, [
                    .frontGlass(lowerBand, outline: false)
                ]),
                .stroke(stem, width: 2.4, role: .deepMark),
                .fill(dot, role: .deepMark)
            ])

        case .errorCircle:
            // 朱砂止印 · Cinnabar-red jade bi-disc with low frosted crescent & crisp rattling `×` strictly over backJade
            let disc = g.circle(15.5, 12.5, 11.4)
            let lower = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 19.2, cornerRadius: 1.5)
            let shake = g.rattle(t, amplitude: 16.0, halfTurns: 3.0)
            let xMark = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 11.6, y: 7.7)); p.addLine(to: CGPoint(x: 19.4, y: 15.5))
                    p.move(to: CGPoint(x: 19.4, y: 7.7)); p.addLine(to: CGPoint(x: 11.6, y: 15.5))
                },
                rotateDeg: shake,
                pivot: CGPoint(x: 15.5, y: 11.6)
            )
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(lower),
                .stroke(xMark, width: 2.6, role: .whiteMark)
            ])

        case .permissionKey:
            // 玉钥启权 · Honey-amber carved jade key with bi-disc bow rotating cleanly on hover
            let rot = g.lerp(0, -14, t)
            let pivot = CGPoint(x: 10.2, y: 12.5)
            let bow = g.transformed(g.circle(10.2, 12.5, 6.2), rotateDeg: rot, pivot: pivot)
            let hole = g.transformed(g.circle(10.2, 12.5, 2.3), rotateDeg: rot, pivot: pivot)
            let shaft = g.transformed(
                g.poly([
                    (15.0, 10.6), (26.4, 10.6), (26.4, 14.4), (24.6, 14.4),
                    (24.6, 17.6), (21.6, 17.6), (21.6, 14.4), (19.6, 14.4),
                    (19.6, 16.6), (17.0, 16.6), (17.0, 14.4), (15.0, 14.4)
                ], radii: [0.8, 1.4, 0.8, 0.4, 0.9, 0.9, 0.4, 0.4, 0.8, 0.8, 0.4, 0.8]),
                rotateDeg: rot,
                pivot: pivot
            )
            return JadeIconScene(layers: [
                .frontGlass(shaft, shadow: true),
                .backJade(bow),
                .ivory(hole)
            ])

        case .componentBlock:
            // 玉积构件 · Three modular sculpted jade UI tiles converging cleanly into a tight layout grid
            let draw = g.lerp(0, 1.6, t)
            let lift = g.lerp(0, -0.8, t)
            let topLeft = g.rect(4.2 + draw * 0.5, 2.4 + draw * 0.45, 11.4, 8.2, r: 1.8)
            let botLeft = g.rect(4.2 + draw * 0.5, 14.2 - draw * 0.45, 11.4, 8.4, r: 1.8)
            let rightTall = g.rect(19.0 - draw * 0.5, 2.8 + lift, 7.8, 19.4, r: 2.0)
            return JadeIconScene(layers: [
                .backJade(topLeft),
                .ivory(botLeft, outline: true),
                .frontGlass(rightTall, bandHeight: 19.4, shadow: true),
                .fill(g.circle(22.9 - draw * 0.5, 7.4 + lift, g.lerp(1.5, 2.1, t)), role: .cinnabarSeal)
            ])

        case .designTokens:
            // 玉律色阶 · Symmetrical fanned 3-card jade color & token swatch deck opening smoothly
            let fan = g.lerp(0, 10, t)
            let pivot = CGPoint(x: 15.5, y: 19.8)
            let leftCard = g.transformed(g.rect(11.1, 2.8, 8.8, 19.2, r: 1.9), rotateDeg: -(22 + fan), pivot: pivot)
            let rightCard = g.transformed(g.rect(11.1, 2.8, 8.8, 19.2, r: 1.9), rotateDeg: 22 + fan, pivot: pivot)
            let centerCard = g.rect(11.1, 2.8, 8.8, 19.2, r: 1.9)
            return JadeIconScene(layers: [
                .backJade(leftCard),
                .ivory(rightCard, outline: true),
                .frontGlass(centerCard, shadow: true),
                .fill(g.circle(15.5, 7.0, 1.6), role: .secondaryStone(.imperialEmerald)),
                .fill(g.circle(15.5, 11.6, 1.6), role: .secondaryStone(.blueWater)),
                .fill(g.circle(15.5, 16.2, 1.6), role: .secondaryStone(.amberHoney)),
                .fill(g.circle(15.5, 19.8, 1.1), role: .deepMark)
            ])

        case .iconAtlas:
            // 百印玉谱 · Blue-water jade specimen tablet displaying 4 distinct geometric glyph seals
            let board = g.rect(5.0, 2.2, 21.0, 20.6, r: kr)
            let pulse = g.lerp(1.0, 1.16, t)
            let topRight = g.transformed(
                g.rect(16.6, 4.6, 6.8, 6.8, r: 1.5),
                translate: (g.lerp(0, 0.6, t), g.lerp(0, -0.8, t)),
                scaleX: pulse,
                pivot: CGPoint(x: 20.0, y: 8.0)
            )
            let diamond = g.poly([(10.8, 13.8), (14.2, 17.2), (10.8, 20.6), (7.4, 17.2)], r: 0.9)
            let tri = g.poly([(20.0, 14.0), (23.4, 20.2), (16.6, 20.2)], r: 0.9)
            return JadeIconScene(layers: [
                .backJade(board),
                .ivory(g.circle(10.8, 8.0, 3.2)),
                .ivory(diamond),
                .ivory(tri),
                .frontGlass(topRight, shadow: true),
                .fill(g.circle(20.0 + g.lerp(0, 0.6, t), 8.0 - g.lerp(0, 0.8, t), 1.4), role: .cinnabarSeal)
            ])

        case .lightbulbHint:
            // 灵犀玉灯 · Seamless honey-amber lantern bulb with overlapped frosted screw base & revolving ivory spark
            let globe = g.circle(15.5, 10.6, 7.8)
            let base = g.rect(11.4, 17.6, 8.2, 4.8, radii: (1.2, 1.2, 2.2, 2.2))
            let thread = g.polyline([(13.4, 20.0), (17.6, 20.0)])
            let rot = g.lerp(0, 45, t)
            let spark = g.transformed(
                g.star(cx: 15.5, cy: 10.6, points: 4, rOut: 4.5, rIn: 1.75, corner: 0.45),
                rotateDeg: rot,
                scaleX: g.lerp(0.94, 1.14, t),
                pivot: CGPoint(x: 15.5, y: 10.6)
            )
            return JadeIconScene(layers: [
                .backJade(globe),
                .ivory(spark),
                .frontGlass(base, shadow: true),
                .stroke(thread, width: 1.5, role: .deepMark)
            ])

        case .feedbackWave:
            // 玉磬回响 · Carved jade speech bubble with tail-clipped frosted glaze & rippling upper resonance bars
            let bubble = g.poly([
                (4.6, 3.2), (26.4, 3.2), (26.4, 18.4),
                (12.2, 18.4), (7.6, 22.0), (8.2, 18.4), (4.6, 18.4)
            ], radii: [kr, kr, kr, 0.8, 1.1, 0.8, kr])
            let w1 = 1.6 * g.dampedWave(t, cycles: 1.5)
            let w2 = 2.2 * g.dampedWaveLinear(g.span(t, from: 0.12, to: 1.0), cycles: 1.5)
            let w3 = 1.6 * g.dampedWaveLinear(g.span(t, from: 0.24, to: 1.0), cycles: 1.5)
            let bars = Path { p in
                p.move(to: CGPoint(x: 10.6, y: 11.4 + w1 * 0.5)); p.addLine(to: CGPoint(x: 10.6, y: 7.4 - w1 * 0.6))
                p.move(to: CGPoint(x: 15.5, y: 12.4 + w2 * 0.5)); p.addLine(to: CGPoint(x: 15.5, y: 6.2 - w2 * 0.65))
                p.move(to: CGPoint(x: 20.4, y: 11.4 + w3 * 0.5)); p.addLine(to: CGPoint(x: 20.4, y: 7.4 - w3 * 0.6))
            }
            return JadeIconScene(layers: [
                .backJade(bubble),
                .clipped(bubble, [
                    .frontGlass(g.rect(4.0, 14.4, 23.0, 8.2, r: 1.2), outline: false)
                ]),
                .stroke(bars, width: 2.3, role: .whiteMark)
            ])

        case .overlayLayers:
            // 重阁玉窗 · Wide recessed backdrop app window paired with single elevated frosted modal sheet
            let lift = g.lerp(0, -1.8, t)
            let backdrop = g.rect(3.8, 3.0, 20.4, 15.2, r: kr)
            let modal = g.rect(8.6, 8.2 + lift, 18.6, 13.8, r: kr)
            return JadeIconScene(layers: [
                .backJade(backdrop, bandHeight: 15.2),
                .fill(g.circle(6.8, 5.8, 1.0), role: .whiteMark, opacity: 0.85),
                .fill(g.circle(9.8, 5.8, 1.0), role: .whiteMark, opacity: 0.55),
                .frontGlass(modal, bandHeight: 13.8, shadow: true),
                .fill(g.circle(11.4, 10.9 + lift, 1.15), role: .cinnabarSeal),
                .fill(g.circle(14.4, 10.9 + lift, 0.95), role: .deepMark, opacity: 0.65),
                .stroke(g.lines(x: 11.2, y: 14.8 + lift, widths: [12.8, 8.2], spacing: 3.1), width: 1.6, role: .deepMark)
            ])

        case .scenarioStage:
            // 百戏玉台 · Jade stage frame whose twin frosted curtains part to reveal a cinnabar gem
            let frame = g.rect(4.2, 3.2, 22.6, 18.6, r: kr)
            let stage = g.rect(6.6, 5.6, 17.8, 13.8, r: cr)
            let part = g.lerp(0, 2.0, t)
            let leftCurtain = g.rect(4.2, 3.2, max(4.2, 7.6 - part), 18.6, radii: (kr, 1.4, 1.4, kr))
            let rightCurtain = g.rect(26.8 - max(4.2, 7.6 - part), 3.2, max(4.2, 7.6 - part), 18.6, radii: (1.4, kr, kr, 1.4))
            let gem = g.transformed(
                g.poly([(15.5, 8.8), (19.0, 12.5), (15.5, 16.2), (12.0, 12.5)], r: 0.9),
                scaleX: g.lerp(0.88, 1.14, t)
            )
            return JadeIconScene(layers: [
                .backJade(frame),
                .ivory(stage),
                .fill(gem, role: .cinnabarSeal),
                .frontGlass(leftCurtain, shadow: true),
                .frontGlass(rightCurtain, shadow: true)
            ])

        case .formLab:
            // 玉笺联览 · Carved jade form specimen with ivory input field and live sliding toggle bead
            let card = g.rect(5.4, 2.4, 20.2, 20.2, r: kr)
            let inputBar = g.rect(8.2, 5.4, 14.6, 4.4, r: 1.4)
            let track = g.rect(8.2, 14.2, 14.6, 5.4, r: 2.7)
            let knobX = g.lerp(11.0, 20.0, t)
            return JadeIconScene(layers: [
                .backJade(card, bandHeight: 20.2),
                .ivory(inputBar),
                .stroke(g.lines(x: 9.8, y: 7.6, widths: [7.6]), width: 1.4, role: .softLine),
                .frontGlass(track, shadow: true),
                .ivory(g.circle(knobX, 16.9, 2.2), outline: true)
            ])

        case .goldenWeft:
            // 金纬悬玉 · Honey-amber jade loom tablet with sweeping luminous weft filament & gliding shuttle pearl
            let tablet = g.rect(4.0, 3.6, 23.0, 17.8, r: kr)
            let warps = Path { p in
                for x in [9.5, 15.5, 21.5] as [CGFloat] {
                    p.move(to: CGPoint(x: x, y: 6.0)); p.addLine(to: CGPoint(x: x, y: 12.6))
                }
            }
            let weftWave = Path { p in
                p.move(to: CGPoint(x: 6.6, y: 10.4))
                p.addCurve(to: CGPoint(x: 15.5, y: 9.2), control1: CGPoint(x: 9.8, y: 6.2), control2: CGPoint(x: 12.4, y: 12.4))
                p.addCurve(to: CGPoint(x: 24.4, y: 8.6), control1: CGPoint(x: 18.6, y: 6.0), control2: CGPoint(x: 21.4, y: 11.6))
            }
            let shuttleX = g.lerp(14.8, 22.6, t)
            let shuttleY = g.lerp(9.6, 8.8, t)
            return JadeIconScene(layers: [
                .backJade(tablet, bandHeight: 17.8),
                .clipped(tablet, [
                    .frontGlass(g.rect(4.0, 14.4, 23.0, 7.4, r: 1.2), outline: false)
                ]),
                .stroke(warps, width: 1.45, role: .whiteMark, opacity: 0.42),
                .stroke(weftWave, width: 2.0, role: .whiteMark, opacity: 0.35),
                .stroke(weftWave, width: 2.2, role: .whiteMark, trimTo: g.lerp(0.54, 1.0, t)),
                .ivory(g.circle(shuttleX, shuttleY, 2.1), outline: true),
                .fill(g.circle(shuttleX, shuttleY, 0.95), role: .cinnabarSeal),
                .stroke(g.polyline([(7.4, 17.8), (g.lerp(16.0, 23.6, t), 17.8)]), width: 1.6, role: .deepMark)
            ])

        case .islandShelf:
            // 双层玉架 · Weave Island capsule over an unfolding jade shelf tray with two rising ivory material cards
            let islandCap = g.rect(7.2, 2.0, 16.6, 5.0, r: 2.5)
            let tray = g.rect(4.2, 9.2, 22.6, 13.6, r: kr)
            let spread = g.lerp(0, 0.8, t)
            let lift = g.lerp(0, -1.2, t)
            let cardL = g.rect(6.6 - spread * 0.4, 11.4 + lift, 7.6, 8.2, r: cr)
            let cardR = g.rect(16.8 + spread * 0.4, 11.4 + lift, 7.6, 8.2, r: cr)
            let lipY = g.lerp(16.2, 17.8, t)
            let lip = g.rect(4.2, lipY, 22.6, 22.8 - lipY, radii: (1.5, 1.5, kr, kr))
            return JadeIconScene(layers: [
                .backJade(islandCap),
                .stroke(g.polyline([(13.0, 4.5), (18.0, 4.5)]), width: 1.5, role: .whiteMark, opacity: 0.85),
                .backJade(tray, bandHeight: 13.6),
                .ivory(cardL, outline: true),
                .ivory(cardR, outline: true),
                .frontGlass(lip, shadow: true)
            ])

        case .activityPulse:
            // 灵脉玉波 · Honey-amber live activity medallion with pulsing waveform & concentric ripple halo returning to rest
            let disc = g.circle(15.5, 12.5, 11.2)
            let dial = g.circle(15.5, 12.5, 8.2)
            let pulse = g.bump(t)
            let wPeak = 2.1 * g.dampedWave(t, cycles: 1.5)
            let wDip = 1.7 * g.dampedWaveLinear(g.span(t, from: 0.14, to: 1.0), cycles: 1.5)
            let wave = g.polyline([
                (8.6, 12.5), (11.2, 12.5),
                (13.2, 8.4 - wPeak), (16.0, 16.6 + wDip),
                (18.2, 10.8 - wPeak * 0.5), (19.8, 12.5), (22.2, 12.5)
            ])
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(dial, shadow: true),
                .clipped(dial, [
                    .stroke(g.circle(15.5, 12.5, g.lerp(5.2, 7.6, pulse)), width: 1.5, role: .accent, opacity: g.lerp(0.0, 0.45, pulse))
                ]),
                .stroke(wave, width: 2.0, role: .deepMark),
                .fill(g.circle(21.6, 12.5, g.lerp(1.35, 1.95, pulse)), role: .cinnabarSeal)
            ])

        case .islandDrop:
            // 灵岛纳珠 · Celadon Weave Island receiver capsule with frosted drop card & upward arrow gliding up into dock
            let island = g.rect(4.0, 2.4, 23.0, 8.6, r: 4.3)
            let well = g.rect(10.0, 5.2, 11.0, 3.0, r: 1.5)
            let lift = g.lerp(0, -2.5, t)
            let card = g.rect(7.2, 13.4 + lift, 16.6, 9.2, r: 2.2)
            let dropArrow = g.arrow(from: (15.5, 20.6 + lift), to: (15.5, 15.2 + lift), headLength: 3.0, headHalfWidth: 2.6)
            return JadeIconScene(layers: [
                .backJade(island, bandHeight: 8.6),
                .ivory(well),
                .fill(g.circle(15.5, 6.7, g.lerp(1.1, 1.55, t)), role: .cinnabarSeal),
                .frontGlass(card, bandHeight: 9.2, shadow: true),
                .stroke(dropArrow.shaft, width: 2.1, role: .deepMark),
                .fill(dropArrow.head, role: .deepMark)
            ])

        case .returnFlight:
            // 金弧归岛 · Honey-amber medallion with perched Island dock & sweeping curved return trajectory arrow
            let disc = g.circle(15.5, 12.5, 11.2)
            let innerSky = g.circle(15.5, 12.5, 8.4)
            let dock = g.rect(10.6, 5.4, 9.8, 3.3, r: 1.65)
            let flight = g.arcArrow(cx: 16.5, cy: 17.2, fromDeg: 176, toDeg: g.lerp(232, 260, t), r: 6.2)
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(innerSky, shadow: true),
                .backJade(dock, shadow: false, outline: false),
                .stroke(flight.arc, width: 2.1, role: .deepMark),
                .fill(flight.head, role: .deepMark),
                .fill(g.circle(10.3, 17.6, g.lerp(1.35, 1.8, t)), role: .cinnabarSeal)
            ])

        case .accessibility:
            // 圆璧通达 · Blue-water jade bi-disc framing universal Vitruvian figure opening smoothly with serene symmetry
            let disc = g.circle(15.5, 12.5, 11.2)
            let dial = g.circle(15.5, 12.5, 8.2)
            let headY = 7.6 - g.lerp(0, 0.35, t)
            let armLift = g.lerp(0, -1.2, t)
            let armSpan = g.lerp(4.4, 5.2, t)
            let legSpan = g.lerp(2.7, 3.2, t)
            let arms = g.polyline([(15.5 - armSpan, 10.8 + armLift), (15.5, 11.2), (15.5 + armSpan, 10.8 + armLift)])
            let torso = g.polyline([(15.5, 11.2), (15.5, 14.3)])
            let legs = g.polyline([(15.5 - legSpan, 18.2), (15.5, 14.1), (15.5 + legSpan, 18.2)])
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(dial, shadow: true),
                .fill(g.circle(15.5, headY, 1.65), role: .deepMark),
                .stroke(arms, width: 2.0, role: .deepMark),
                .stroke(torso, width: 2.0, role: .deepMark),
                .stroke(legs, width: 2.0, role: .deepMark)
            ])

        case .reduceMotion:
            // 敛波归静 · Lavender-violet square jade tablet with trailing motion echoes converging into a calm centered orb
            let tablet = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let inner = g.rect(7.6, 4.6, 15.8, 15.8, r: cr)
            let xEcho1 = g.lerp(11.4, 14.3, t)
            let xEcho2 = g.lerp(13.6, 14.9, t)
            let xCore = g.lerp(17.6, 15.5, t)
            return JadeIconScene(layers: [
                .backJade(tablet, bandHeight: 20.6),
                .frontGlass(inner, shadow: true),
                .stroke(g.circle(xEcho1, 12.5, 3.2), width: 1.5, role: .deepMark, opacity: g.lerp(0.38, 0.18, t)),
                .stroke(g.circle(xEcho2, 12.5, 3.2), width: 1.65, role: .deepMark, opacity: g.lerp(0.65, 0.42, t)),
                .backJade(g.circle(xCore, 12.5, 3.4), shadow: false, outline: false),
                .fill(g.circle(xCore - 1.0, 11.5, 0.85), role: .whiteMark)
            ])

        case .highContrast:
            // 阴阳玉璧 · Honey-amber Yin-Yang contrast bi-disc revolving 180° cleanly on hover
            let outer = g.circle(15.5, 12.5, 11.2)
            let inner = g.circle(15.5, 12.5, 8.1)
            let rot = g.lerp(0, 180, t)
            let outerHalf = g.transformed(g.sector(cx: 15.5, cy: 12.5, startDeg: 180, sweepDeg: 180, r: 11.4), rotateDeg: rot)
            let innerHalf = g.transformed(g.sector(cx: 15.5, cy: 12.5, startDeg: 0, sweepDeg: 180, r: 8.3), rotateDeg: rot)
            return JadeIconScene(layers: [
                .backJade(outer),
                .clipped(outer, [
                    .frontGlass(outerHalf, outline: false)
                ]),
                .ivory(inner, outline: true),
                .clipped(inner, [
                    .fill(innerHalf, role: .deepMark)
                ])
            ])

        case .jadeMaterial:
            // 八面琢玉 · Carved octagonal imperial jade cabochon with revolving frosted crown & faceted prism luster
            func octagon(r: CGFloat, corner: CGFloat) -> Path {
                let pts: [(CGFloat, CGFloat)] = (0..<8).map { i in
                    let a = (22.5 + Double(i) * 45.0) * .pi / 180.0
                    return (15.5 + r * CGFloat(cos(a)), 12.5 + r * CGFloat(sin(a)))
                }
                return g.poly(pts, r: corner)
            }
            let rot = g.lerp(0, 45, t)
            let outerOct = octagon(r: 11.1, corner: 1.8)
            let innerOct = g.transformed(octagon(r: 7.2, corner: 1.2), rotateDeg: rot)
            let facetLines = g.transformed(
                Path { p in
                    for i in 0..<4 {
                        let a = (Double(i) * 90.0 + 45.0) * .pi / 180.0
                        let ca = CGFloat(cos(a)), sa = CGFloat(sin(a))
                        p.move(to: CGPoint(x: 15.5 + 6.4 * ca, y: 12.5 + 6.4 * sa))
                        p.addLine(to: CGPoint(x: 15.5 + 11.4 * ca, y: 12.5 + 11.4 * sa))
                    }
                },
                rotateDeg: rot
            )
            let heart = g.transformed(
                g.poly([(15.5, 8.7), (19.3, 12.5), (15.5, 16.3), (11.7, 12.5)], r: 1.0),
                rotateDeg: rot
            )
            return JadeIconScene(layers: [
                .backJade(outerOct),
                .clipped(outerOct, [
                    .stroke(facetLines, width: 1.45, role: .whiteMark, opacity: 0.42)
                ]),
                .frontGlass(innerOct, shadow: true),
                .ivory(heart),
                .fill(g.circle(15.5, 12.5, 1.55), role: .accent)
            ])

        default:
            return nil
        }
    }
}
