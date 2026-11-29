import SwiftUI

extension JadeIconScene {
    // MARK: - Categories C (Content & Files: 36) & E (System & Settings: 19)

    static func contentAndSettingsScene(_ icon: JadeIconName, t: CGFloat) -> JadeIconScene? {
        let g = JadeIconGeo.self
        let kr = g.kr
        let cr = g.cr

        switch icon {

        // MARK: Category C — Content Types, Files & Smart Groups (19)

        case .text:
            // 雕版字帖 · Carved jade plaque + ivory Xuan panel + crisp serif 'T' rising smoothly
            let frame = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let inner = g.rect(7.6, 4.6, 15.8, 15.8, r: cr)
            let lift = g.lerp(0, -1.0, t)
            let tGlyph = Path { p in
                p.move(to: CGPoint(x: 10.6, y: 8.6 + lift))
                p.addLine(to: CGPoint(x: 20.4, y: 8.6 + lift))
                p.move(to: CGPoint(x: 15.5, y: 8.6 + lift))
                p.addLine(to: CGPoint(x: 15.5, y: 17.8 + lift))
                p.move(to: CGPoint(x: 13.0, y: 17.8 + lift))
                p.addLine(to: CGPoint(x: 18.0, y: 17.8 + lift))
            }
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
            // 紫玉符码 · Layered lavender jade code plaque with `< / >` angle brackets parting outward
            let body = g.rect(4.2, 3.4, 22.6, 18.2, r: kr)
            let spread = g.lerp(0, 1.3, t)
            let leftAngle = g.polyline([(11.6 - spread, 8.6), (7.8 - spread, 12.5), (11.6 - spread, 16.4)])
            let rightAngle = g.polyline([(19.4 + spread, 8.6), (23.2 + spread, 12.5), (19.4 + spread, 16.4)])
            let slash = g.transformed(g.polyline([(16.8, 8.2), (14.2, 16.8)]), rotateDeg: g.lerp(0, -10, t))
            return JadeIconScene(layers: [
                .backJade(body),
                .frontGlass(g.rect(4.2, 14.0, 22.6, 7.6, radii: (1.6, 1.6, kr, kr))),
                .stroke(leftAngle, width: 2.2, role: .whiteMark),
                .stroke(rightAngle, width: 2.2, role: .whiteMark),
                .stroke(slash, width: 2.0, role: .deepMark)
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
            // 启封蜜玉匣 · Open amber jade coffer with upward lifting ivory slip & arrow
            let box = g.rect(5.4, 7.2, 20.2, 15.6, r: kr)
            let slip = g.rect(8.6, g.lerp(9.6, 5.4, t), 13.8, 8.6, r: cr)
            let front = g.rect(5.4, 13.2, 20.2, 9.6, radii: (1.8, 1.8, kr, kr))
            let lift = g.lerp(0, -2.2, t)
            let shaft = g.polyline([(15.5, 11.4 + lift), (15.5, 5.6 + lift)])
            let head = g.arrowHead(tip: (15.5, 3.0 + lift), dir: (0, -1), length: 3.6, halfWidth: 2.8)
            return JadeIconScene(layers: [
                .backJade(box),
                .ivory(slip, outline: true),
                .stroke(shaft, width: 2.1, role: .deepMark),
                .fill(head, role: .deepMark),
                .frontGlass(front, shadow: true)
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
            // 芙蓉玉磬 · Sculpted double jade chime notes bouncing joyfully on hover
            let lift = g.lerp(0, -1.6, t)
            let tilt = g.lerp(0, -7, t)
            let beam = g.transformed(
                g.poly([(12.2, 5.0), (24.6, 2.4), (24.6, 16.8), (22.2, 16.8), (22.2, 6.8), (14.6, 8.4), (14.6, 18.8), (12.2, 18.8)], radii: [0.9, 0.9, 0.6, 0.6, 0.3, 0.3, 0.6, 0.6]),
                translate: (0, lift),
                rotateDeg: tilt
            )
            let h1 = g.transformed(g.oval(10.8, 19.0, 3.6, 2.7), translate: (0, lift), rotateDeg: tilt - 16, pivot: CGPoint(x: 10.8, y: 19.0))
            let h2 = g.transformed(g.oval(20.8, 17.0, 3.6, 2.7), translate: (0, lift), rotateDeg: tilt - 16, pivot: CGPoint(x: 20.8, y: 17.0))
            return JadeIconScene(layers: [
                .backJade(beam),
                .frontGlass(h1, shadow: true),
                .frontGlass(h2, shadow: true)
            ])

        case .book:
            // 线装古籍 · Traditional Chinese thread-bound book whose liquid-glass cover opens revealing ivory pages
            let backCover = g.rect(6.2, 2.2, 18.6, 20.6, r: kr)
            let pages = g.rect(8.6, 4.4, 14.2, 16.2, r: cr)
            let coverW = g.lerp(18.6, 13.8, t)
            let frontCover = g.rect(6.2, 2.2, coverW, 20.6, radii: (kr, 1.8, 1.8, kr))
            let stitches = Path { p in
                for y in [6.4, 10.4, 14.6, 18.6] as [CGFloat] {
                    p.move(to: CGPoint(x: 6.8, y: y)); p.addLine(to: CGPoint(x: 9.8, y: y))
                }
            }
            let titleSlip = g.rect(min(coverW - 2.4, 14.2), 5.0, 3.4, 8.8, r: 0.7)
            return JadeIconScene(layers: [
                .backJade(backCover),
                .ivory(pages),
                .stroke(g.lines(x: 17.4, y: 8.2, widths: [3.6, 3.6, 3.6]), width: 1.3, role: .softLine),
                .frontGlass(frontCover, shadow: true),
                .stroke(stitches, width: 1.5, role: .deepMark),
                .ivory(titleSlip)
            ])

        case .workBag:
            // 玉扣公文匣 · Celadon briefcase with curved handle, frosted glass flap & bouncing clasp
            let handle = Path { p in
                p.move(to: CGPoint(x: 11.4, y: 6.8))
                p.addLine(to: CGPoint(x: 11.4, y: 4.4))
                p.addQuadCurve(to: CGPoint(x: 13.0, y: 2.8), control: CGPoint(x: 11.4, y: 2.8))
                p.addLine(to: CGPoint(x: 18.0, y: 2.8))
                p.addQuadCurve(to: CGPoint(x: 19.6, y: 4.4), control: CGPoint(x: 19.6, y: 2.8))
                p.addLine(to: CGPoint(x: 19.6, y: 6.8))
            }
            let lift = g.lerp(0, -1.2, t)
            let body = g.transformed(g.rect(4.4, 6.8, 22.2, 15.8, r: kr), translate: (0, lift))
            let flap = g.transformed(g.rect(4.4, 6.8, 22.2, 7.6, radii: (kr, kr, 2.2, 2.2)), translate: (0, lift))
            let clasp = g.transformed(g.rect(13.4, 12.6, 4.2, 3.4, r: 1.0), translate: (0, lift))
            return JadeIconScene(layers: [
                .stroke(g.transformed(handle, translate: (0, lift)), width: 2.2, role: .deepMark),
                .backJade(body, bandHeight: 15.8),
                .frontGlass(flap, shadow: true),
                .fill(clasp, role: .deepMark)
            ])

        case .palette:
            // 青玉砚盘 · Carved jade artist palette with 4 multicolored jade pigment beads rippling
            let body = Path { p in
                p.addArc(center: CGPoint(x: 15.5, y: 12.5), radius: 11.2, startAngle: .degrees(32), endAngle: .degrees(352), clockwise: false)
                p.addQuadCurve(to: CGPoint(x: 19.6, y: 16.4), control: CGPoint(x: 20.6, y: 12.6))
                p.addQuadCurve(to: CGPoint(x: 25.0, y: 18.4), control: CGPoint(x: 19.4, y: 19.8))
                p.closeSubpath()
            }
            let r1 = g.lerp(1.9, 2.4, g.phase(t, from: 0.0, to: 0.5))
            let r2 = g.lerp(1.9, 2.4, g.phase(t, from: 0.15, to: 0.7))
            let r3 = g.lerp(1.9, 2.4, g.phase(t, from: 0.30, to: 0.85))
            let r4 = g.lerp(1.9, 2.4, g.phase(t, from: 0.45, to: 1.0))
            return JadeIconScene(layers: [
                .backJade(body),
                .frontGlass(g.circle(15.5, 12.5, 8.6), outline: false),
                .fill(g.circle(10.0, 10.6, r1), role: .secondaryStone(.imperialEmerald)),
                .fill(g.circle(14.8, 7.2, r2), role: .secondaryStone(.blueWater)),
                .fill(g.circle(20.6, 9.2, r3), role: .secondaryStone(.amberHoney)),
                .fill(g.circle(11.4, 16.6, r4), role: .cinnabarSeal)
            ])

        case .flask:
            // 青瓷梅瓶 · Song Dynasty celadon jade research flask with bubbling luminous liquid
            let rim = g.rect(11.4, 2.0, 8.2, 3.0, r: 1.4)
            let bottle = g.poly([
                (12.6, 4.8), (18.4, 4.8), (18.4, 9.4),
                (24.2, 19.6), (22.6, 22.8), (8.4, 22.8), (6.8, 19.6),
                (12.6, 9.4)
            ], radii: [0.6, 0.6, 0.8, 2.2, 2.0, 2.0, 2.2, 0.8])
            let liquid = g.poly([
                (9.6, 15.4), (21.4, 15.4), (24.0, 19.6), (22.4, 22.6), (8.6, 22.6), (7.0, 19.6)
            ], radii: [1.0, 1.0, 2.0, 1.8, 1.8, 2.0])
            let b1Y = g.lerp(19.2, 13.8, t)
            let b2Y = g.lerp(17.8, 11.4, g.phase(t, from: 0.2, to: 1.0))
            return JadeIconScene(layers: [
                .backJade(bottle),
                .frontGlass(liquid, shadow: true),
                .fill(g.circle(13.8, b1Y, 1.4), role: .whiteMark),
                .fill(g.circle(17.4, b2Y, 1.1), role: .whiteMark),
                .frontGlass(rim, shadow: true)
            ])

        case .numberHash:
            // 井田玉印 · Carved square jade seal with well-field `#` grid tightening smoothly
            let seal = g.rect(5.2, 2.2, 20.6, 20.6, r: kr)
            let tilt = g.lerp(0, 6, t)
            let grid = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 9.2, y: 9.8)); p.addLine(to: CGPoint(x: 21.8, y: 9.8))
                    p.move(to: CGPoint(x: 9.2, y: 15.2)); p.addLine(to: CGPoint(x: 21.8, y: 15.2))
                    p.move(to: CGPoint(x: 12.8, y: 6.4)); p.addLine(to: CGPoint(x: 12.8, y: 18.6))
                    p.move(to: CGPoint(x: 18.2, y: 6.4)); p.addLine(to: CGPoint(x: 18.2, y: 18.6))
                },
                rotateDeg: tilt
            )
            return JadeIconScene(layers: [
                .backJade(seal),
                .frontGlass(g.rect(5.2, 14.4, 20.6, 8.4, radii: (1.8, 1.8, kr, kr))),
                .stroke(grid, width: 2.2, role: .whiteMark)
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
            // 青玉信笺 · Blue-water jade envelope with rising ivory letter, single clean frosted V-flap & cinnabar wax seal
            let envelope = g.rect(4.0, 4.2, 23.0, 16.6, r: kr)
            let letter = g.rect(6.8, g.lerp(7.6, 4.0, t), 17.4, 10.4, r: cr)
            let flapY = g.lerp(13.4, 10.8, t)
            let flap = g.poly([
                (4.0, 4.2), (27.0, 4.2), (15.5, flapY)
            ], radii: [kr, kr, 1.8])
            let lowerRim = g.rect(4.0, 13.6, 23.0, 7.2, radii: (1.4, 1.4, kr, kr))
            return JadeIconScene(layers: [
                .backJade(envelope, bandHeight: 16.6),
                .ivory(letter, outline: true),
                .frontGlass(lowerRim, bandHeight: 7.2, shadow: false),
                .frontGlass(flap, shadow: true),
                .fill(g.circle(15.5, flapY - 0.8, 1.6), role: .cinnabarSeal)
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

        // MARK: Common File-Format Extension Icons (14)

        case .filePDF:
            // 朱砂折页玉卷 · Crimson jade folded page + ivory parchment + iconic PDF trefoil scroll loop & seal
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let panel = g.rect(8.6, 10.0, 13.8, 10.4, r: cr)
            let lift = g.lerp(0, -0.7, t)
            // Classic flowing 3-lobe PDF trefoil ribbon (distinct from `.fileFont` serif 'A')
            let ribbon = Path { p in
                p.move(to: CGPoint(x: 11.4, y: 18.0 + lift))
                p.addCurve(
                    to: CGPoint(x: 15.6, y: 11.6 + lift),
                    control1: CGPoint(x: 9.8, y: 17.6 + lift),
                    control2: CGPoint(x: 14.8, y: 14.6 + lift)
                )
                p.addCurve(
                    to: CGPoint(x: 14.6, y: 13.6 + lift),
                    control1: CGPoint(x: 16.5, y: 10.4 + lift),
                    control2: CGPoint(x: 13.8, y: 11.0 + lift)
                )
                p.addCurve(
                    to: CGPoint(x: 20.1, y: 16.6 + lift),
                    control1: CGPoint(x: 15.6, y: 16.4 + lift),
                    control2: CGPoint(x: 20.6, y: 14.8 + lift)
                )
                p.addCurve(
                    to: CGPoint(x: 11.4, y: 18.0 + lift),
                    control1: CGPoint(x: 19.4, y: 18.2 + lift),
                    control2: CGPoint(x: 13.6, y: 15.2 + lift)
                )
            }
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(panel),
                .stroke(ribbon, width: 1.75, role: .cinnabarSeal),
                .frontGlass(fold, shadow: true)
            ])

        case .fileMarkdown:
            // 青玉墨简折页 · Jade folded page + ivory slip + crisp `M` & descending arrow
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let panel = g.rect(8.6, 10.0, 13.8, 10.4, r: cr)
            let drop = g.lerp(0, 1.0, t)
            let mGlyph = g.polyline([(10.3, 18.0), (10.3, 12.2), (12.8, 15.2), (15.3, 12.2), (15.3, 18.0)])
            let shaft = g.polyline([(19.3, 11.8 + drop * 0.4), (19.3, 16.0 + drop)])
            let head = g.arrowHead(tip: (19.3, 18.4 + drop), dir: (0, 1), length: 2.7, halfWidth: 2.1)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(panel),
                .stroke(mGlyph, width: 1.85, role: .deepMark),
                .stroke(shaft, width: 1.85, role: .deepMark),
                .fill(head, role: .deepMark),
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
                .stroke(slash, width: 1.85, role: .deepMark),
                .frontGlass(fold, shadow: true)
            ])

        case .fileCode:
            // 紫玉符码折页 · Lavender jade folded page + ivory terminal window with `>_` prompt sliding
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let screen = g.rect(8.6, 10.0, 13.8, 10.4, r: cr)
            let nudge = g.lerp(0, 0.9, t)
            let chevron = g.polyline([(10.8, 12.8), (13.8, 15.2), (10.8, 17.6)])
            let cursor = g.polyline([(15.4 + nudge, 17.6), (19.4 + nudge, 17.6)])
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(screen),
                .stroke(chevron, width: 2.0, role: .deepMark),
                .stroke(cursor, width: 2.0, role: .accent),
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
            let push = g.lerp(0, 0.85, t)
            let play = g.poly([(13.8 + push, 12.2), (18.8 + push, 15.0), (13.8 + push, 17.8)], r: 0.9)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(medallion),
                .fill(play, role: .deepMark),
                .frontGlass(fold, shadow: true)
            ])

        case .fileArchive:
            // 蜜玉封缄折页 · Honey-amber jade folded page + vertical ivory zipper teeth & sliding clasp
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let zipperTrack = Path { p in
                for (i, y) in [5.4, 8.2, 11.0, 13.8].enumerated() {
                    let xOffset: CGFloat = i.isMultiple(of: 2) ? -1.4 : 0.2
                    p.addRoundedRect(in: CGRect(x: 15.5 + xOffset, y: y, width: 2.2, height: 1.5), cornerSize: CGSize(width: 0.5, height: 0.5))
                }
            }
            let claspY = g.lerp(15.8, 12.8, t)
            let clasp = g.rect(12.6, claspY, 5.8, 4.6, r: 1.2)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(zipperTrack),
                .frontGlass(clasp, shadow: true),
                .fill(g.circle(15.5, claspY + 2.3, 1.05), role: .cinnabarSeal),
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
            // 紫玉三叠玉缸 · Lavender jade folded page + 3 stacked jade cylinder tiers lifting apart
            let cut = g.lerp(5.8, 7.6, t)
            let page = g.poly([(6.4, 1.8), (24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6, 23.2), (6.4, 23.2)], radii: [kr, 0.7, 0.7, kr, kr])
            let fold = g.poly([(24.6 - cut, 1.8), (24.6, 1.8 + cut), (24.6 - cut, 1.8 + cut)], radii: [0.5, 0.5, 1.2])
            let spread = g.lerp(0, 0.9, t)
            let tier3 = g.rect(10.0, 16.6 + spread * 0.4, 11.0, 3.2, r: 1.5)
            let tier2 = g.rect(10.0, 13.4, 11.0, 3.2, r: 1.5)
            let tier1 = g.oval(15.5, 11.2 - spread * 0.8, 5.5, 2.0)
            return JadeIconScene(layers: [
                .backJade(page, bandHeight: 21.4),
                .ivory(tier3),
                .frontGlass(tier2, shadow: true),
                .ivory(tier1, outline: true),
                .frontGlass(fold, shadow: true)
            ])

        // MARK: Category E — System & Settings (19)

        case .sliders:
            // 玉算调珠 · Carved jade abacus slider tracks with 3 cabochon pearls gliding smoothly
            let frame = g.rect(4.6, 2.8, 21.8, 19.4, r: kr)
            let p1 = g.lerp(11.4, 19.2, t)
            let p2 = g.lerp(19.6, 11.4, t)
            let p3 = g.lerp(13.6, 18.4, t)
            let tracks = Path { p in
                p.move(to: CGPoint(x: 8.0, y: 7.4)); p.addLine(to: CGPoint(x: 23.0, y: 7.4))
                p.move(to: CGPoint(x: 8.0, y: 12.5)); p.addLine(to: CGPoint(x: 23.0, y: 12.5))
                p.move(to: CGPoint(x: 8.0, y: 17.6)); p.addLine(to: CGPoint(x: 23.0, y: 17.6))
            }
            return JadeIconScene(layers: [
                .backJade(frame),
                .frontGlass(g.rect(4.6, 14.6, 21.8, 7.6, radii: (1.6, 1.6, kr, kr))),
                .stroke(tracks, width: 1.8, role: .whiteMark),
                .ivory(g.circle(p1, 7.4, 2.2), outline: true),
                .ivory(g.circle(p2, 12.5, 2.2), outline: true),
                .ivory(g.circle(p3, 17.6, 2.2), outline: true)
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
            // 玉盾护符 · Sculpted celadon jade shield with frosted lower chevron & crisp animated checkmark
            let shieldPath = Path { p in
                p.move(to: CGPoint(x: 15.5, y: 2.0))
                p.addLine(to: CGPoint(x: 25.0, y: 5.8))
                p.addQuadCurve(to: CGPoint(x: 15.5, y: 23.2), control: CGPoint(x: 25.2, y: 17.6))
                p.addQuadCurve(to: CGPoint(x: 6.0, y: 5.8), control: CGPoint(x: 5.8, y: 17.6))
                p.closeSubpath()
            }
            let lower = g.poly([(6.4, 12.8), (24.6, 12.8), (22.6, 18.6), (15.5, 23.2), (8.4, 18.6)], radii: [1.6, 1.6, 1.6, 2.0, 1.6])
            let check = g.polyline([(11.2, 12.6), (14.4, 15.8), (20.4, 9.4)])
            return JadeIconScene(layers: [
                .backJade(shieldPath),
                .clipped(shieldPath, [
                    .frontGlass(lower, outline: false)
                ]),
                .stroke(check, width: 2.4, role: .whiteMark, trimTo: g.lerp(0.65, 1.0, t))
            ])

        case .info:
            // 玉璧铭文 · Jade bi-disc with frosted lower glass arc and gently lifting `i` pearl
            let disc = g.circle(15.5, 12.5, 11.4)
            let lower = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 16.4, cornerRadius: 1.8)
            let lift = g.lerp(0, -1.2, t)
            let dot = g.circle(15.5, 7.8 + lift, 1.6)
            let stem = g.polyline([(15.5, 11.8), (15.5, 18.0)])
            return JadeIconScene(layers: [
                .backJade(disc),
                .frontGlass(lower),
                .fill(dot, role: .whiteMark),
                .stroke(stem, width: 2.5, role: .whiteMark)
            ])

        case .globe:
            // 浑仪玉球 · Blue-water jade celestial sphere whose meridian swings round smoothly
            let disc = g.circle(15.5, 12.5, 11.4)
            let rx = g.lerp(4.6, 8.6, t)
            let meridian = g.oval(15.5, 12.5, rx, 11.4)
            let equator = g.polyline([(3.4, 12.5), (27.6, 12.5)])
            return JadeIconScene(layers: [
                .backJade(disc),
                .clipped(disc, [
                    .frontGlass(g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 14.8, cornerRadius: 1.8), outline: false),
                    .stroke(equator, width: 1.7, role: .whiteMark),
                    .stroke(meridian, width: 1.7, role: .whiteMark)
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
            // 悬钟玉警 · Rounded honey-amber jade warning tablet oscillating gently on hover
            let shake = 7.5 * g.dampedWave(t, cycles: 2.0)
            let tri = g.transformed(
                g.poly([(15.5, 2.6), (26.8, 22.4), (4.2, 22.4)], r: 2.6),
                rotateDeg: shake
            )
            let lowerBand = g.transformed(g.rect(3.0, 16.2, 25.0, 7.0, r: 1.4), rotateDeg: shake)
            let stem = g.transformed(g.polyline([(15.5, 9.2), (15.5, 14.4)]), rotateDeg: shake)
            let dot = g.transformed(g.circle(15.5, 18.2, 1.55), rotateDeg: shake)
            return JadeIconScene(layers: [
                .backJade(tri),
                .clipped(tri, [
                    .frontGlass(lowerBand, outline: false)
                ]),
                .stroke(stem, width: 2.4, role: .deepMark),
                .fill(dot, role: .deepMark)
            ])

        case .errorCircle:
            // 朱砂止印 · Cinnabar-red jade bi-disc with frosted lower arc & crisp `×` seal
            let disc = g.circle(15.5, 12.5, 11.4)
            let lower = g.frontPiece(leftCircle: (15.5, 12.5, 11.4), rightCircle: (15.5, 12.5, 11.4), chordY: 16.4, cornerRadius: 1.8)
            let shake = 10.0 * g.dampedWave(t, cycles: 2.0)
            let xMark = g.transformed(
                Path { p in
                    p.move(to: CGPoint(x: 11.4, y: 8.4)); p.addLine(to: CGPoint(x: 19.6, y: 16.6))
                    p.move(to: CGPoint(x: 19.6, y: 8.4)); p.addLine(to: CGPoint(x: 11.4, y: 16.6))
                },
                rotateDeg: shake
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
            // 玉积构件 · Three modular sculpted jade UI tiles locking into a tight layout grid
            let draw = g.lerp(0, 0.9, t)
            let topLeft = g.rect(4.6 + draw * 0.5, 2.8 + draw * 0.4, 11.4, 8.2, r: 1.8)
            let botLeft = g.rect(4.6 + draw * 0.5, 13.8 - draw * 0.4, 11.4, 8.4, r: 1.8)
            let rightTall = g.rect(18.6 - draw * 0.5, 2.8, 7.8, 19.4, r: 2.0)
            return JadeIconScene(layers: [
                .backJade(topLeft),
                .ivory(botLeft, outline: true),
                .frontGlass(rightTall, bandHeight: 19.4, shadow: true),
                .fill(g.circle(22.5 - draw * 0.5, 7.4, 1.5), role: .cinnabarSeal)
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
            // 灵犀玉灯 · Luminous honey-amber jade lantern globe with blooming ivory core spark
            let lift = g.lerp(0, -0.9, t)
            let globe = g.circle(15.5, 10.4 + lift, 7.6)
            let base = g.rect(11.3, 18.2, 8.4, 4.4, radii: (1.0, 1.0, 2.0, 2.0))
            let spark = g.transformed(
                g.star(cx: 15.5, cy: 10.4 + lift, points: 4, rOut: 4.4, rIn: 1.8, corner: 0.45),
                rotateDeg: g.lerp(0, 45, t),
                scaleX: g.lerp(0.95, 1.16, t),
                pivot: CGPoint(x: 15.5, y: 10.4 + lift)
            )
            return JadeIconScene(layers: [
                .backJade(globe),
                .ivory(spark),
                .frontGlass(base, shadow: true)
            ])

        case .feedbackWave:
            // 玉磬回响 · Carved jade status speech bubble with three gently rising resonance bars
            let bubble = g.poly([
                (4.6, 3.2), (26.4, 3.2), (26.4, 18.4),
                (12.2, 18.4), (7.6, 22.0), (8.2, 18.4), (4.6, 18.4)
            ], radii: [kr, kr, kr, 0.8, 1.1, 0.8, kr])
            let w1 = 1.6 * g.dampedWave(t, cycles: 1.5)
            let w2 = 2.4 * g.dampedWave(g.phase(t, from: 0.12, to: 1.0), cycles: 1.5)
            let w3 = 1.6 * g.dampedWave(g.phase(t, from: 0.24, to: 1.0), cycles: 1.5)
            let bars = Path { p in
                p.move(to: CGPoint(x: 10.6, y: 13.6 + w1 * 0.4)); p.addLine(to: CGPoint(x: 10.6, y: 8.6 - w1))
                p.move(to: CGPoint(x: 15.5, y: 14.4 + w2 * 0.4)); p.addLine(to: CGPoint(x: 15.5, y: 7.2 - w2))
                p.move(to: CGPoint(x: 20.4, y: 13.6 + w3 * 0.4)); p.addLine(to: CGPoint(x: 20.4, y: 8.6 - w3))
            }
            return JadeIconScene(layers: [
                .backJade(bubble),
                .frontGlass(g.rect(4.6, 13.2, 21.8, 5.2, radii: (1.6, 1.6, kr, kr))),
                .stroke(bars, width: 2.3, role: .whiteMark)
            ])

        case .overlayLayers:
            // 重阁玉窗 · Base jade window paired with an elevated frosted modal sheet lifting smoothly
            let lift = g.lerp(0, -1.5, t)
            let baseWin = g.rect(4.4, 2.8, 17.8, 14.6, r: kr)
            let modal = g.rect(8.8, 7.6 + lift, 17.8, 14.6, r: kr)
            let topBar = g.rect(8.8, 7.6 + lift, 17.8, 4.2, radii: (kr, kr, 0.6, 0.6))
            return JadeIconScene(layers: [
                .backJade(baseWin),
                .ivory(modal, outline: true),
                .frontGlass(modal, shadow: true),
                .frontGlass(topBar, outline: false),
                .fill(g.circle(11.6, 9.7 + lift, 1.15), role: .cinnabarSeal),
                .stroke(g.lines(x: 11.6, y: 15.2 + lift, widths: [11.6, 7.4], spacing: 3.1), width: 1.5, role: .deepMark)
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

        default:
            return nil
        }
    }
}
