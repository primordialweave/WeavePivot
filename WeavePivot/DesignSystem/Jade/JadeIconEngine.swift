import SwiftUI

// MARK: - Standardized 31 × 29 Layered Geometry Kit (Kubai-Inspired × Song Jade)

/// Geometry helpers operating on a standardized `31 × 29` canvas centered at `(15.5, 12.5)`
/// with live keylines: circle Ø23, square 20.6, landscape 23 × 18.4, portrait 18.4 × 23.
enum JadeIconGeo {
    /// Standard outer body fill corner radius (outside outline +1.0 yields perceived radius 3.2).
    static let kr: CGFloat = 2.2
    /// Standard interior ivory content corner radius.
    static let cr: CGFloat = 1.2
    /// Standard canvas center.
    static let center = CGPoint(x: 15.5, y: 12.5)

    /// Linear interpolation between `a` and `b` for animation progress `t ∈ [0, 1]`.
    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    /// Clamped sub-range progress mapping `[start, end] → [0, 1]` for choreographed sequences.
    static func phase(_ t: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
        guard end > start else { return t >= end ? 1 : 0 }
        return min(1, max(0, (t - start) / (end - start)))
    }

    /// Smooth damped oscillation starting and ending at `0` with zero terminal velocity snap.
    static func dampedWave(_ t: CGFloat, cycles: CGFloat = 2.0) -> CGFloat {
        let clamped = min(1, max(0, t))
        return (1 - clamped) * sin(cycles * .pi * clamped)
    }

    /// Smooth quadratic-corner rounded polygon matching Kubai's `rp(pts, r, full)`.
    static func poly(_ pts: [(CGFloat, CGFloat)], radii: [CGFloat], full: Bool = false) -> Path {
        let n = pts.count
        guard n >= 3 else { return Path() }
        var path = Path()
        let lim: CGFloat = full ? 1.0 : 0.5
        for i in 0..<n {
            let v = pts[i]
            let a = pts[(i + n - 1) % n]
            let b = pts[(i + 1) % n]
            let ri = i < radii.count ? radii[i] : (radii.last ?? kr)
            let la = max(1e-5, hypot(a.0 - v.0, a.1 - v.1))
            let lb = max(1e-5, hypot(b.0 - v.0, b.1 - v.1))
            let k1 = min(ri, la * lim) / la
            let k2 = min(ri, lb * lim) / lb
            let p1 = CGPoint(x: v.0 + (a.0 - v.0) * k1, y: v.1 + (a.1 - v.1) * k1)
            let p2 = CGPoint(x: v.0 + (b.0 - v.0) * k2, y: v.1 + (b.1 - v.1) * k2)
            if i == 0 {
                path.move(to: p1)
            } else {
                path.addLine(to: p1)
            }
            path.addQuadCurve(to: p2, control: CGPoint(x: v.0, y: v.1))
        }
        path.closeSubpath()
        return path
    }

    static func poly(_ pts: [(CGFloat, CGFloat)], r: CGFloat = kr, full: Bool = false) -> Path {
        poly(pts, radii: Array(repeating: r, count: pts.count), full: full)
    }

    static func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, r: CGFloat = kr) -> Path {
        poly([(x, y), (x + w, y), (x + w, y + h), (x, y + h)], r: r)
    }

    static func rect(
        _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
        radii: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Path {
        poly([(x, y), (x + w, y), (x + w, y + h), (x, y + h)], radii: [radii.0, radii.1, radii.2, radii.3])
    }

    static func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
    }

    static func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
    }

    /// Rounded capsule ring centered at `(cx, cy)` using even-odd cutout.
    static func capsuleRing(cx: CGFloat, cy: CGFloat, w: CGFloat, h: CGFloat, wall: CGFloat) -> Path {
        var p = rect(cx - w / 2, cy - h / 2, w, h, r: h / 2)
        let iw = max(0.2, w - wall * 2)
        let ih = max(0.2, h - wall * 2)
        p.addPath(rect(cx - iw / 2, cy - ih / 2, iw, ih, r: ih / 2))
        return p
    }

    /// Horizontal content lines spaced 3 units apart (readable at 16–24 pt).
    static func lines(x: CGFloat, y: CGFloat, widths: [CGFloat], spacing: CGFloat = 3.0) -> Path {
        var p = Path()
        for (i, w) in widths.enumerated() where w > 0.2 {
            let ly = y + CGFloat(i) * spacing
            p.move(to: CGPoint(x: x, y: ly))
            p.addLine(to: CGPoint(x: x + w, y: ly))
        }
        return p
    }

    static func polyline(_ pts: [(CGFloat, CGFloat)], closed: Bool = false) -> Path {
        guard let first = pts.first else { return Path() }
        var p = Path()
        p.move(to: CGPoint(x: first.0, y: first.1))
        for pt in pts.dropFirst() {
            p.addLine(to: CGPoint(x: pt.0, y: pt.1))
        }
        if closed { p.closeSubpath() }
        return p
    }

    /// Curved front liquid-glass piece sliced cleanly from the lower chord of circles `A` and `B`,
    /// with rounded upper corners `rc` so the darker jade back piece peeks out behind the corners.
    static func frontPiece(
        leftCircle a: (CGFloat, CGFloat, CGFloat),
        rightCircle b: (CGFloat, CGFloat, CGFloat),
        chordY c: CGFloat,
        cornerRadius rc: CGFloat = 2.0
    ) -> Path {
        let dyA = c - a.1
        let dyB = c - b.1
        guard abs(dyA) < a.2, abs(dyB) < b.2 else { return Path() }
        let xl = a.0 - sqrt(max(0, a.2 * a.2 - dyA * dyA))
        let xr = b.0 + sqrt(max(0, b.2 * b.2 - dyB * dyB))
        let aL = atan2(dyA, xl - a.0) - rc / a.2
        let aR = atan2(dyB, xr - b.0) + rc / b.2
        let bL = CGPoint(x: a.0 + a.2 * cos(aL), y: a.1 + a.2 * sin(aL))

        var p = Path()
        p.move(to: CGPoint(x: xl + rc, y: c))
        p.addQuadCurve(to: bL, control: CGPoint(x: xl, y: c))
        p.addArc(
            center: CGPoint(x: a.0, y: a.1),
            radius: a.2,
            startAngle: .radians(Double(aL)),
            endAngle: .radians(.pi / 2),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: b.0, y: b.1 + b.2))
        p.addArc(
            center: CGPoint(x: b.0, y: b.1),
            radius: b.2,
            startAngle: .radians(.pi / 2),
            endAngle: .radians(Double(aR)),
            clockwise: true
        )
        p.addQuadCurve(to: CGPoint(x: xr - rc, y: c), control: CGPoint(x: xr, y: c))
        p.closeSubpath()
        return p
    }

    /// Triple-lobe Eastern auspicious cloud (`祥云`) formed from three intersecting tangent circles.
    static func cloud(
        left l: (CGFloat, CGFloat, CGFloat),
        top t: (CGFloat, CGFloat, CGFloat),
        right r: (CGFloat, CGFloat, CGFloat)
    ) -> Path {
        func upperCross(_ c1: (CGFloat, CGFloat, CGFloat), _ c2: (CGFloat, CGFloat, CGFloat)) -> CGPoint {
            let dx = c2.0 - c1.0, dy = c2.1 - c1.1
            let d = max(1e-4, hypot(dx, dy))
            let len = (c1.2 * c1.2 - c2.2 * c2.2 + d * d) / (2 * d)
            let h = sqrt(max(0, c1.2 * c1.2 - len * len))
            let mx = c1.0 + dx * len / d, my = c1.1 + dy * len / d
            let p1 = CGPoint(x: mx + h * dy / d, y: my - h * dx / d)
            let p2 = CGPoint(x: mx - h * dy / d, y: my + h * dx / d)
            return p1.y < p2.y ? p1 : p2
        }

        let start = CGPoint(x: l.0, y: l.1 + l.2)
        let i1 = upperCross(l, t)
        let i2 = upperCross(t, r)

        var p = Path()
        p.move(to: start)
        p.addArc(
            center: CGPoint(x: l.0, y: l.1), radius: l.2,
            startAngle: .radians(.pi / 2),
            endAngle: .radians(Double(atan2(i1.y - l.1, i1.x - l.0))),
            clockwise: false
        )
        p.addArc(
            center: CGPoint(x: t.0, y: t.1), radius: t.2,
            startAngle: .radians(Double(atan2(i1.y - t.1, i1.x - t.0))),
            endAngle: .radians(Double(atan2(i2.y - t.1, i2.x - t.0))),
            clockwise: false
        )
        p.addArc(
            center: CGPoint(x: r.0, y: r.1), radius: r.2,
            startAngle: .radians(Double(atan2(i2.y - r.1, i2.x - r.0))),
            endAngle: .radians(.pi / 2),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }

    /// Song Dynasty carved 8-petal plum-blossom jade bi-disc (`宋式梅花玉璧`).
    static func plumBiDisc(cx: CGFloat = 15.5, cy: CGFloat = 12.5, petals: Int = 8, rOut: CGFloat = 11.4, rIn: CGFloat = 9.0) -> Path {
        var pts: [(CGFloat, CGFloat)] = []
        let step = 360.0 / Double(petals)
        for i in 0..<petals {
            let base = Double(i) * step
            let offsets: [(CGFloat, Double)] = [
                (rIn, base - step * 0.30),
                (rOut, base - step * 0.16),
                (rOut, base + step * 0.16),
                (rIn, base + step * 0.30)
            ]
            for (rad, deg) in offsets {
                let a = deg * .pi / 180.0
                pts.append((cx + rad * CGFloat(sin(a)), cy - rad * CGFloat(cos(a))))
            }
        }
        return poly(pts, r: 1.05)
    }

    /// Carved Chinese begonia-star (`海棠玉星`).
    static func star(cx: CGFloat = 15.5, cy: CGFloat = 12.5, points: Int = 5, rOut: CGFloat = 11.4, rIn: CGFloat = 5.5, corner: CGFloat = 0.85) -> Path {
        var pts: [(CGFloat, CGFloat)] = []
        let total = points * 2
        for i in 0..<total {
            let a = -.pi / 2.0 + Double(i) * .pi / Double(points)
            let r = i.isMultiple(of: 2) ? rOut : rIn
            pts.append((cx + CGFloat(cos(a)) * r, cy + CGFloat(sin(a)) * r))
        }
        return poly(pts, r: corner)
    }

    /// Circular sector starting at `startDeg` (0° = 12 o'clock, clockwise) spanning `sweepDeg`.
    static func sector(cx: CGFloat = 15.5, cy: CGFloat = 12.5, startDeg: CGFloat, sweepDeg: CGFloat, r: CGFloat) -> Path {
        guard sweepDeg > 0.5 else { return Path() }
        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy))
        p.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: r,
            startAngle: .degrees(Double(startDeg - 90)),
            endAngle: .degrees(Double(startDeg + sweepDeg - 90)),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }

    /// Smooth curved circular arc + crisp solid rounded triangular arrowhead (never blots!).
    static func arcArrow(cx: CGFloat = 15.5, cy: CGFloat = 12.5, fromDeg a0: CGFloat, toDeg a1: CGFloat, r: CGFloat) -> (arc: Path, head: Path) {
        let rad0 = Double(a0) * .pi / 180.0
        let rad1 = Double(a1) * .pi / 180.0
        let end = CGPoint(x: cx + r * CGFloat(cos(rad1)), y: cy + r * CGFloat(sin(rad1)))
        let tx = -CGFloat(sin(rad1)), ty = CGFloat(cos(rad1))
        let nx = CGFloat(cos(rad1)), ny = CGFloat(sin(rad1))

        var arc = Path()
        arc.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: r,
            startAngle: .radians(rad0),
            endAngle: .radians(rad1),
            clockwise: false
        )
        let tip = (end.x + tx * 3.1, end.y + ty * 3.1)
        let p1 = (end.x + nx * 2.4, end.y + ny * 2.4)
        let p2 = (end.x - nx * 2.4, end.y - ny * 2.4)
        let head = poly([p1, tip, p2], r: 0.45)
        return (arc, head)
    }

    /// Solid crisp rounded arrowhead pointing along direction `(dx, dy)` anchored at tip `(tx, ty)`.
    static func arrowHead(tip: (CGFloat, CGFloat), dir: (CGFloat, CGFloat), length: CGFloat = 3.4, halfWidth: CGFloat = 2.5) -> Path {
        let mag = max(1e-5, hypot(dir.0, dir.1))
        let ux = dir.0 / mag, uy = dir.1 / mag
        let nx = -uy, ny = ux
        let baseX = tip.0 - ux * length
        let baseY = tip.1 - uy * length
        return poly([
            (baseX + nx * halfWidth, baseY + ny * halfWidth),
            tip,
            (baseX - nx * halfWidth, baseY - ny * halfWidth)
        ], r: 0.45)
    }

    /// Traditional Chinese Ruyi-eared top tab (`如意云耳`) on a jade folio or coffer.
    static func ruyiFolderBack(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, tabW: CGFloat = 8.4, tabH: CGFloat = 3.2, tiltX: CGFloat = 0) -> Path {
        poly([
            (x, y),
            (x + tabW * 0.85, y),
            (x + tabW + 2.6, y + tabH),
            (x + w, y + tabH),
            (x + w + tiltX, y + h),
            (x + tiltX, y + h)
        ], radii: [kr, 1.5, 1.5, kr, kr, kr])
    }

    /// Transform a path by translation, rotation (degrees around pivot), and uniform/XY scale.
    static func transformed(
        _ path: Path,
        translate: (CGFloat, CGFloat) = (0, 0),
        rotateDeg: CGFloat = 0,
        scaleX: CGFloat = 1,
        scaleY: CGFloat? = nil,
        pivot: CGPoint = center
    ) -> Path {
        let sy = scaleY ?? scaleX
        if translate.0 == 0, translate.1 == 0, rotateDeg == 0, scaleX == 1, sy == 1 {
            return path
        }
        var t = CGAffineTransform.identity
        t = t.translatedBy(x: translate.0 + pivot.x, y: translate.1 + pivot.y)
        if rotateDeg != 0 {
            t = t.rotated(by: rotateDeg * .pi / 180.0)
        }
        if scaleX != 1 || sy != 1 {
            t = t.scaledBy(x: scaleX, y: sy)
        }
        t = t.translatedBy(x: -pivot.x, y: -pivot.y)
        return path.applying(t)
    }
}

// MARK: - Declarative Layered Liquid-Glass Jade Drawing Commands

enum JadeMarkRole: Sendable {
    /// Crisp white carved symbol sitting over mid-tone back jade piece.
    case whiteMark
    /// Deep carved emerald/stone mark sitting on light front liquid-glass or ivory content.
    case deepMark
    /// Soft subtle secondary line on ivory content.
    case softLine
    /// Primary jade accent stroke/fill.
    case accent
    /// Traditional cinnabar-red seal stamp accent (`朱砂红玉印`).
    case cinnabarSeal
    /// Secondary translucent jade bead/accent (e.g. lower hand, palette bead).
    case secondaryStone(JadeMaterial)
}

/// Ordered back-to-front visual layers rendered by `JadeIconRenderer`.
enum JadeIconLayer: Sendable {
    /// Mid-tone translucent jade stone back piece with drop shadow, subsurface caustic glow,
    /// optional bottom bevel thickness band, top wet-polish highlight, and true outside outline.
    case backJade(Path, bandHeight: CGFloat? = nil, shadow: Bool = true, outline: Bool = true, evenOdd: Bool = false)

    /// Crisp warm mutton-fat ivory content (`羊脂白玉片 / 宣纸`) nestled between back and front pieces.
    case ivory(Path, outline: Bool = false, opacity: CGFloat = 1.0)

    /// Signature translucent Liquid-Glass × Ice Jade front piece: semi-transparent frosted glaze
    /// allowing gentle refraction of layers behind, diagonal glass sheen, bright upper glass rim,
    /// lower caustic glow, and true outside outline.
    case frontGlass(Path, bandHeight: CGFloat? = nil, shadow: Bool = false, outline: Bool = true, evenOdd: Bool = false)

    /// Solid filled glyph/bead/seal mark with semantic role.
    case fill(Path, role: JadeMarkRole, opacity: CGFloat = 1.0, evenOdd: Bool = false)

    /// Crisp rounded stroke mark (supports optional partial stroke trim for animated writing/checkmarks).
    case stroke(Path, width: CGFloat = 1.8, role: JadeMarkRole, opacity: CGFloat = 1.0, trimTo: CGFloat = 1.0)

    /// Clipped sub-layers masked strictly inside `clipPath` (e.g. rising scroll, meridian, landscape).
    case clipped(Path, [JadeIconLayer])

    /// Group with overall opacity modulation (e.g. smoothly fading motion lines or revealed seal).
    case group(opacity: CGFloat, [JadeIconLayer])
}

/// Complete layered scene evaluated for a given animation progress `t ∈ [0, 1]`.
struct JadeIconScene: Sendable {
    let layers: [JadeIconLayer]

    var hasGeometry: Bool {
        !layers.isEmpty
    }

    /// Combined logical bounding box of all vector paths in this scene (for centering verification).
    var contentBounds: CGRect {
        Self.unionBounds(of: layers)
    }

    private static func unionBounds(of layers: [JadeIconLayer]) -> CGRect {
        var result = CGRect.null
        for layer in layers {
            let rect: CGRect
            switch layer {
            case let .backJade(p, _, _, _, _),
                 let .ivory(p, _, _),
                 let .frontGlass(p, _, _, _, _),
                 let .fill(p, _, _, _),
                 let .stroke(p, _, _, _, _):
                rect = p.isEmpty ? .null : p.boundingRect
            case let .clipped(clip, _):
                rect = clip.isEmpty ? .null : clip.boundingRect
            case let .group(_, children):
                rect = unionBounds(of: children)
            }
            if !rect.isNull {
                result = result.isNull ? rect : result.union(rect)
            }
        }
        return result
    }
}

// MARK: - Native Metal-Backed Liquid-Glass Jade Renderer

enum JadeIconRenderer {
    /// Renders a `JadeIconScene` into a SwiftUI `GraphicsContext` on the `31 × 29` canvas.
    static func render(
        scene: JadeIconScene,
        in context: inout GraphicsContext,
        size canvasSize: CGSize,
        style: JadeIconStyle,
        material: JadeMaterial,
        monochromeColor: Color?,
        flat: Bool,
        strokeScale: CGFloat
    ) {
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }
        // Map Kubai's `0 -2 31 29` optical center (15.5, 12.5) directly onto the exact center
        // of the SwiftUI Canvas at a tight 29.0 logical span (exact viewBox height) so every icon
        // renders fuller and dead-center while preserving ±14.5-unit headroom for outlines & hover lift.
        let logicalSpan: CGFloat = 29.0
        let scale = min(canvasSize.width, canvasSize.height) / logicalSpan

        var ctx = context
        ctx.translateBy(x: canvasSize.width / 2.0, y: canvasSize.height / 2.0)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -JadeIconGeo.center.x, y: -JadeIconGeo.center.y)

        let side = min(canvasSize.width, canvasSize.height)
        // Optical outline weight stays crisp at 14–18pt without thickening at large sizes.
        let outlineWidth: CGFloat = {
            if side <= 15 { return 1.15 }
            if side <= 22 { return 1.02 }
            return 0.96
        }() * strokeScale

        let strokeBoost: CGFloat = side <= 16 ? 1.12 : 1.0

        for layer in scene.layers {
            drawLayer(
                layer,
                in: &ctx,
                style: style,
                material: material,
                monochromeColor: monochromeColor,
                flat: flat,
                outlineWidth: outlineWidth,
                strokeBoost: strokeBoost * strokeScale
            )
        }
    }

    private static func drawLayer(
        _ layer: JadeIconLayer,
        in ctx: inout GraphicsContext,
        style: JadeIconStyle,
        material: JadeMaterial,
        monochromeColor: Color?,
        flat: Bool,
        outlineWidth: CGFloat,
        strokeBoost: CGFloat
    ) {
        let spec = material.spec
        let soft = material.softSelectionSpec

        switch layer {
        case let .backJade(path, bandHeight, shadow, outline, evenOdd):
            guard !path.isEmpty else { return }
            let fillStyle = FillStyle(eoFill: evenOdd)
            let bounds = path.boundingRect

            if style == .engraved {
                let ink = monochromeColor ?? JadePalette.ink
                ctx.fill(path, with: .color(ink.opacity(0.28)), style: fillStyle)
                if outline {
                    drawOutsideOutline(path, in: &ctx, color: ink.opacity(0.92), width: outlineWidth * 1.05, evenOdd: evenOdd)
                }
                return
            }

            let shadowOpacity: Double = flat ? 0 : (style == .relief ? 0.25 : 0.14)
            let renderBody: (inout GraphicsContext) -> Void = { target in
                target.drawLayer { piece in
                    piece.clip(to: path, style: fillStyle)

                    // 1. Primary carved jade stone body gradient (+ optional 1.25-unit bottom bevel thickness band)
                    let topPt = CGPoint(x: bounds.midX, y: bounds.minY)
                    let botPt = CGPoint(x: bounds.midX, y: bounds.maxY)
                    if flat {
                        piece.fill(path, with: .color(spec.body), style: fillStyle)
                    } else if let h = bandHeight, h >= 8.0 {
                        let cut = max(0.55, 1.0 - 1.35 / h)
                        let grad = Gradient(stops: [
                            .init(color: spec.crown, location: 0.0),
                            .init(color: spec.body, location: cut),
                            .init(color: spec.deepEdge, location: min(0.99, cut + 0.01)),
                            .init(color: spec.caustic.opacity(0.92), location: 1.0)
                        ])
                        piece.fill(path, with: .linearGradient(grad, startPoint: topPt, endPoint: botPt), style: fillStyle)
                    } else {
                        let grad = Gradient(stops: [
                            .init(color: spec.crown, location: 0.0),
                            .init(color: spec.body, location: 0.72),
                            .init(color: spec.deepEdge.opacity(0.92), location: 1.0)
                        ])
                        piece.fill(path, with: .linearGradient(grad, startPoint: topPt, endPoint: botPt), style: fillStyle)
                    }

                    // 2. Warm subsurface jade luminescence ("水头") pooled inside lower-center stone
                    if !flat {
                        let causticCenter = CGPoint(x: bounds.minX + bounds.width * 0.45, y: bounds.maxY + bounds.height * 0.05)
                        let causticRadius = max(bounds.width, bounds.height) * 0.84
                        let causticGrad = Gradient(stops: [
                            .init(color: spec.caustic.opacity(spec.isLight ? 0.54 : 0.42), location: 0.0),
                            .init(color: spec.caustic.opacity(0.14), location: 0.52),
                            .init(color: spec.caustic.opacity(0.0), location: 1.0)
                        ])
                        piece.fill(
                            Path(bounds),
                            with: .radialGradient(causticGrad, center: causticCenter, startRadius: 0.4, endRadius: causticRadius)
                        )

                        // 3. Top wet-polish jade inner highlight rim (y + 0.80)
                        let shifted = path.applying(CGAffineTransform(translationX: 0, y: 0.80))
                        piece.drawLayer { hi in
                            hi.fill(path, with: .color(spec.rimLight.opacity(0.64)), style: fillStyle)
                            hi.blendMode = .destinationOut
                            hi.fill(shifted, with: .color(.black), style: fillStyle)
                        }
                    }
                }
            }

            if shadow && shadowOpacity > 0 {
                ctx.drawLayer { shaded in
                    shaded.addFilter(.shadow(color: spec.castShadow.opacity(shadowOpacity), radius: 2.0, x: 0, y: 1.75))
                    renderBody(&shaded)
                }
            } else {
                renderBody(&ctx)
            }

            if outline {
                let rimColor = flat ? spec.deepEdge : spec.deepEdge.opacity(0.76)
                drawOutsideOutline(path, in: &ctx, color: rimColor, width: outlineWidth, evenOdd: evenOdd)
            }

        case let .ivory(path, outline, opacity):
            guard !path.isEmpty, opacity > 0.01 else { return }
            let bounds = path.boundingRect
            ctx.drawLayer { layerCtx in
                layerCtx.opacity = Double(opacity)
                if style == .engraved {
                    let ink = monochromeColor ?? JadePalette.ink
                    layerCtx.fill(path, with: .color(ink.opacity(0.92)))
                } else {
                    let topPt = CGPoint(x: bounds.midX, y: bounds.minY)
                    let botPt = CGPoint(x: bounds.midX, y: bounds.maxY)
                    let ivoryGrad = Gradient(colors: [
                        Color(red: 0.996, green: 1.000, blue: 0.998),
                        Color(red: 0.940, green: 0.978, blue: 0.962)
                    ])
                    layerCtx.fill(path, with: flat ? .color(.white) : .linearGradient(ivoryGrad, startPoint: topPt, endPoint: botPt))
                    if outline {
                        drawOutsideOutline(path, in: &layerCtx, color: spec.deepEdge.opacity(0.78), width: outlineWidth * 0.95, evenOdd: false)
                    }
                }
            }

        case let .frontGlass(path, bandHeight, shadow, outline, evenOdd):
            guard !path.isEmpty else { return }
            let fillStyle = FillStyle(eoFill: evenOdd)
            let bounds = path.boundingRect

            if style == .engraved {
                let ink = monochromeColor ?? JadePalette.ink
                ctx.fill(path, with: .color(ink.opacity(0.45)), style: fillStyle)
                if outline {
                    drawOutsideOutline(path, in: &ctx, color: ink, width: outlineWidth * 1.05, evenOdd: evenOdd)
                }
                return
            }

            let shadowOpacity: Double = flat ? 0 : (style == .relief ? 0.16 : 0.10)
            let renderGlass: (inout GraphicsContext) -> Void = { target in
                target.drawLayer { glass in
                    glass.clip(to: path, style: fillStyle)
                    let topPt = CGPoint(x: bounds.midX, y: bounds.minY)
                    let botPt = CGPoint(x: bounds.midX, y: bounds.maxY)

                    // 1. Translucent Ice-Jade × Liquid-Glass frosted body glaze (refracts underlying ivory & back jade)
                    if flat {
                        glass.fill(path, with: .color(soft.body), style: fillStyle)
                    } else if let h = bandHeight, h >= 8.0 {
                        let cut = max(0.55, 1.0 - 1.30 / h)
                        let grad = Gradient(stops: [
                            .init(color: soft.crown.opacity(0.86), location: 0.0),
                            .init(color: soft.body.opacity(0.76), location: cut),
                            .init(color: soft.deepEdge.opacity(0.62), location: min(0.99, cut + 0.01)),
                            .init(color: soft.caustic.opacity(0.92), location: 1.0)
                        ])
                        glass.fill(path, with: .linearGradient(grad, startPoint: topPt, endPoint: botPt), style: fillStyle)
                    } else {
                        let grad = Gradient(stops: [
                            .init(color: soft.crown.opacity(0.84), location: 0.0),
                            .init(color: soft.body.opacity(0.74), location: 0.76),
                            .init(color: soft.deepEdge.opacity(0.54), location: 1.0)
                        ])
                        glass.fill(path, with: .linearGradient(grad, startPoint: topPt, endPoint: botPt), style: fillStyle)
                    }

                    if !flat {
                        // 2. Liquid Glass diagonal specular refraction band (vitreous wet sheen)
                        let sheenGrad = Gradient(stops: [
                            .init(color: .white.opacity(0.62), location: 0.0),
                            .init(color: .white.opacity(0.24), location: 0.34),
                            .init(color: .white.opacity(0.0), location: 0.64)
                        ])
                        glass.fill(
                            Path(bounds),
                            with: .linearGradient(
                                sheenGrad,
                                startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                                endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)
                            )
                        )

                        // 3. Lower translucent jade caustic bounce (warm internal glow)
                        let causticGrad = Gradient(stops: [
                            .init(color: soft.caustic.opacity(0.66), location: 0.0),
                            .init(color: soft.caustic.opacity(0.0), location: 1.0)
                        ])
                        glass.fill(
                            Path(bounds),
                            with: .radialGradient(
                                causticGrad,
                                center: CGPoint(x: bounds.midX, y: bounds.maxY),
                                startRadius: 0.4,
                                endRadius: max(bounds.width, bounds.height) * 0.72
                            )
                        )

                        // 4. Crisp bright Liquid-Glass upper bevel rim highlight (dy = 0.90)
                        let shifted = path.applying(CGAffineTransform(translationX: 0, y: 0.90))
                        glass.drawLayer { rim in
                            rim.fill(path, with: .color(.white.opacity(0.92)), style: fillStyle)
                            rim.blendMode = .destinationOut
                            rim.fill(shifted, with: .color(.black), style: fillStyle)
                        }
                    }
                }
            }

            if shadow && shadowOpacity > 0 {
                ctx.drawLayer { shaded in
                    shaded.addFilter(.shadow(color: spec.castShadow.opacity(shadowOpacity), radius: 1.65, x: 0, y: 1.35))
                    renderGlass(&shaded)
                }
            } else {
                renderGlass(&ctx)
            }

            if outline {
                let rimColor = flat ? spec.deepEdge : spec.body.opacity(0.76)
                drawOutsideOutline(path, in: &ctx, color: rimColor, width: outlineWidth, evenOdd: evenOdd)
            }

        case let .fill(path, role, opacity, evenOdd):
            guard !path.isEmpty, opacity > 0.01 else { return }
            let color = resolveMarkColor(role: role, style: style, material: material, monochromeColor: monochromeColor, flat: flat)
            ctx.drawLayer { layerCtx in
                layerCtx.opacity = Double(opacity)
                layerCtx.fill(path, with: .color(color), style: FillStyle(eoFill: evenOdd))
            }

        case let .stroke(path, width, role, opacity, trimTo):
            guard !path.isEmpty, opacity > 0.01, trimTo > 0.01 else { return }
            let drawPath = trimTo < 0.999 ? path.trimmedPath(from: 0, to: min(1, max(0, trimTo))) : path
            let color = resolveMarkColor(role: role, style: style, material: material, monochromeColor: monochromeColor, flat: flat)
            ctx.drawLayer { layerCtx in
                layerCtx.opacity = Double(opacity)
                layerCtx.stroke(
                    drawPath,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: width * strokeBoost, lineCap: .round, lineJoin: .round)
                )
            }

        case let .clipped(clipPath, children):
            guard !clipPath.isEmpty else { return }
            ctx.drawLayer { clippedCtx in
                clippedCtx.clip(to: clipPath)
                for child in children {
                    drawLayer(
                        child,
                        in: &clippedCtx,
                        style: style,
                        material: material,
                        monochromeColor: monochromeColor,
                        flat: flat,
                        outlineWidth: outlineWidth,
                        strokeBoost: strokeBoost
                    )
                }
            }

        case let .group(opacity, children):
            guard opacity > 0.01 else { return }
            ctx.drawLayer { groupCtx in
                groupCtx.opacity = Double(opacity)
                for child in children {
                    drawLayer(
                        child,
                        in: &groupCtx,
                        style: style,
                        material: material,
                        monochromeColor: monochromeColor,
                        flat: flat,
                        outlineWidth: outlineWidth,
                        strokeBoost: strokeBoost
                    )
                }
            }
        }
    }

    /// True Kubai-style OUTSIDE outline: strokes `2 * width` then punches out the interior
    /// with `.destinationOut` so the fill retains 100% plump area and translucent liquid-glass
    /// fills never get muddied by interior stroke bleed.
    private static func drawOutsideOutline(
        _ path: Path,
        in ctx: inout GraphicsContext,
        color: Color,
        width: CGFloat,
        evenOdd: Bool
    ) {
        ctx.drawLayer { strokeLayer in
            strokeLayer.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: width * 2.0, lineCap: .round, lineJoin: .round)
            )
            strokeLayer.blendMode = .destinationOut
            strokeLayer.fill(path, with: .color(.black), style: FillStyle(eoFill: evenOdd))
        }
    }

    private static func resolveMarkColor(
        role: JadeMarkRole,
        style: JadeIconStyle,
        material: JadeMaterial,
        monochromeColor: Color?,
        flat: Bool
    ) -> Color {
        if style == .engraved {
            let ink = monochromeColor ?? JadePalette.ink
            switch role {
            case .softLine: return ink.opacity(0.55)
            case .cinnabarSeal: return ink.opacity(0.95)
            default: return ink
            }
        }
        let spec = material.spec
        let soft = material.softSelectionSpec
        switch role {
        case .whiteMark:
            return spec.isLight ? soft.foreground : .white.opacity(flat ? 1.0 : 0.96)
        case .deepMark:
            return soft.foreground
        case .softLine:
            return soft.deepEdge.opacity(0.55)
        case .accent:
            return spec.body
        case .cinnabarSeal:
            return JadeMaterial.cinnabarRed.spec.body
        case let .secondaryStone(other):
            return other.spec.body
        }
    }
}
