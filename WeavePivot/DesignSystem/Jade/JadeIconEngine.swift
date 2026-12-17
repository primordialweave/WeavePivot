import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Standardized 31 × 29 Layered Geometry Kit (Liquid-Glass × Song Jade)

/// Geometry helpers operating on a standardized `31 × 29` canvas centered at `(15.5, 12.5)`
/// with live keylines: circle Ø23, square 20.6, landscape 23 × 18.4, portrait 18.4 × 23.
public enum JadeIconGeo {
    /// Standard outer body fill corner radius (outside outline +1.0 yields perceived radius 3.2).
    static let kr: CGFloat = 2.2
    /// Standard interior ivory content corner radius.
    static let cr: CGFloat = 1.2
    /// Standard logical canvas center.
    static let center = CGPoint(x: 15.5, y: 12.5)
    /// Logical span mapped onto `min(canvasWidth, canvasHeight)` by `JadeIconRenderer`.
    static let logicalSpan: CGFloat = 29.0
    /// Nominal logical canvas bounds (`0 -2 31 29`).
    static let logicalCanvasSize = CGSize(width: 31.0, height: 29.0)
    /// Four canonical fill keylines around `center = (15.5, 12.5)`.
    static let keylineCircleDiameter: CGFloat = 23.0
    static let keylineSquareSize: CGFloat = 20.6
    static let keylineLandscapeSize = CGSize(width: 23.0, height: 18.4)
    static let keylinePortraitSize = CGSize(width: 18.4, height: 23.0)

    /// Exact logical-to-canvas affine transform shared by `JadeIconRenderer.render` and
    /// diagnostic keyline/bounds overlays so overlay geometry has zero coordinate drift.
    static func logicalToCanvasTransform(for canvasSize: CGSize) -> CGAffineTransform {
        let scale = min(canvasSize.width, canvasSize.height) / logicalSpan
        return CGAffineTransform(translationX: canvasSize.width / 2.0, y: canvasSize.height / 2.0)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -center.x, y: -center.y)
    }

    /// Linear interpolation between `a` and `b` for animation progress `t ∈ [0, 1]`.
    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }

    /// Clamped sub-range progress mapping `[start, end] → [0, 1]` for choreographed sequences.
    static func phase(_ t: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
        guard end > start else { return t >= end ? 1 : 0 }
        return min(1, max(0, (t - start) / (end - start)))
    }

    /// Exact closed-form forward evaluation of `cubic-bezier(0.22, 1, 0.36, 1)`:
    /// converts real linear time `u ∈ [0, 1]` (0–460 ms) to eased progress `y ∈ [0, 1]`.
    /// Because `dx/ds = 1.74 s² − 0.48 s + 0.66 ≥ 0.627` everywhere on `[0, 1]`,
    /// 6 Newton iterations converge to machine precision (`< 1e-12`) with zero allocations.
    public static func rease(_ linearTime: CGFloat) -> CGFloat {
        if linearTime <= 0 { return 0 }
        if linearTime >= 1 { return 1 }
        let ax: Double = 0.58, bx: Double = -0.24, cx: Double = 0.66
        let target = Double(linearTime)
        var s = target
        for _ in 0..<6 {
            let x = ((ax * s + bx) * s + cx) * s
            let err = x - target
            if abs(err) < 1e-12 { break }
            let dx = (3 * ax * s + 2 * bx) * s + cx
            s = min(1, max(0, s - err / dx))
        }
        let oneMinusS = 1.0 - s
        return CGFloat(1.0 - oneMinusS * oneMinusS * oneMinusS)
    }

    /// Exact analytical inverse of `cubic-bezier(0.22, 1, 0.36, 1)`:
    /// since `y1 = y2 = 1`, `B_y(s) = 1 − (1 − s)³`, so `s = 1 − cbrt(1 − y)` is exact
    /// to machine precision with zero LUT memory and zero drift near `y → 1`.
    static func unease(_ eased: CGFloat) -> CGFloat {
        if eased <= 0 { return 0 }
        if eased >= 1 { return 1 }
        let s = 1.0 - cbrt(1.0 - Double(eased))
        let x = ((0.58 * s - 0.24) * s + 0.66) * s
        return CGFloat(min(1.0, max(0.0, x)))
    }

    /// Unified smooth liquid timing curve for icons driven directly by progress (without `unease`
    /// helpers): blends gentle quadratic ease-out (`1 − (1 − u)²`) with smoothstep (`u²(3 − 2u)`)
    /// so initial velocity stays calm (`0.90×` vs `4.55×` for `rease`) and motion spans the full
    /// 460 ms hover / 280 ms retreat window in lockstep with `unease`-choreographed icons.
    public static func unifiedSmoothProgress(_ linearTime: CGFloat) -> CGFloat {
        let u = min(1, max(0, linearTime))
        if u <= 0 { return 0 }
        if u >= 1 { return 1 }
        let easeOutQuad = 1 - (1 - u) * (1 - u)
        let smoothstep = u * u * (3 - 2 * u)
        return 0.45 * easeOutQuad + 0.55 * smoothstep
    }

    /// Reshapes real time `u ∈ [0, 1]` so cyclic motions decelerate smoothly to zero velocity at `u = 1`.
    static func settle(_ u: CGFloat) -> CGFloat {
        let clamped = min(1, max(0, u))
        if clamped <= 0.5 { return clamped }
        let d = clamped - 0.5
        return 0.5 + d + 2 * d * d - 4 * d * d * d
    }

    /// Real-time sub-range mapping `[start, end] → [0, 1]` evaluated on `unease(eased)` so staged
    /// choreography spans the full 460 ms instead of bunching into the first ~115 ms.
    static func span(_ eased: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
        phase(unease(eased), from: start, to: end)
    }

    /// Damped oscillation on linear real time `u ∈ [0, 1]`.
    /// Uses a reverse-smoothstep envelope `(1 - s)` and smoothstep phase `s = u²(3 - 2u)` so both
    /// value AND derivative are guaranteed `0` at `u = 0` and `u = 1` for every `cycles` value.
    static func dampedWaveLinear(_ u: CGFloat, cycles: CGFloat = 2.0) -> CGFloat {
        let clamped = min(1, max(0, u))
        let s = clamped * clamped * (3 - 2 * clamped)
        return (1 - s) * sin(cycles * .pi * s)
    }

    /// Smooth damped oscillation starting and ending at `0` with zero terminal velocity snap,
    /// evaluated across real linear time `unease(t)` so swings fill the entire 460 ms hover window.
    static func dampedWave(_ t: CGFloat, cycles: CGFloat = 2.0) -> CGFloat {
        dampedWaveLinear(unease(t), cycles: cycles)
    }

    /// Single out-and-back pulse (`0` at rest and end, `1` near midpoint, zero terminal slope).
    static func bump(_ eased: CGFloat) -> CGFloat {
        sin(.pi * settle(unease(eased)))
    }

    /// Damped angular shake returning smoothly to `0` at rest and end (`halfTurns` capped at 3).
    static func rattle(_ eased: CGFloat, amplitude: CGFloat, halfTurns: CGFloat = 3.0) -> CGFloat {
        let u = unease(eased)
        let s = u * u * (3 - 2 * u)
        let k = min(halfTurns, 3.0)
        return amplitude * 0.75 * (1 - s) * sin(k * .pi * s)
    }

    /// Damped cosine ring starting at `1` and settling smoothly to `0` across real linear time.
    static func dampedCosine(_ eased: CGFloat, cycles: CGFloat = 1.5) -> CGFloat {
        let u = unease(eased)
        let decay = 1 - u
        return decay * decay * cos(cycles * .pi * u)
    }

    /// Tactile 0→1 arrival helper (`1 - (1 - u)³ · cos(cycles · π · u)`) with a restrained
    /// ~5–6% micro-overshoot settling smoothly to exact `1.0` at zero terminal velocity.
    static func springSettle(_ eased: CGFloat, cycles: CGFloat = 1.5) -> CGFloat {
        let u = unease(eased)
        let decay = 1 - u
        return 1 - decay * decay * decay * cos(cycles * .pi * u)
    }

    /// Smooth quadratic-corner rounded polygon with per-vertex radii and optional full-segment corner clamping.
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
    static func arrowHead(
        tip: (CGFloat, CGFloat),
        dir: (CGFloat, CGFloat),
        length: CGFloat = 3.4,
        halfWidth: CGFloat = 2.5,
        corner: CGFloat = 0.45
    ) -> Path {
        let mag = max(1e-5, hypot(dir.0, dir.1))
        let ux = dir.0 / mag, uy = dir.1 / mag
        let nx = -uy, ny = ux
        let baseX = tip.0 - ux * length
        let baseY = tip.1 - uy * length
        return poly([
            (baseX + nx * halfWidth, baseY + ny * halfWidth),
            tip,
            (baseX - nx * halfWidth, baseY - ny * halfWidth)
        ], r: corner)
    }

    /// Straight arrow primitive returning a shaft cleanly embedded inside the arrowhead base
    /// (shortened by `headLength * 0.65` so round stroke caps never poke past the tip).
    static func arrow(
        from start: (CGFloat, CGFloat),
        to end: (CGFloat, CGFloat),
        headLength: CGFloat = 3.6,
        headHalfWidth: CGFloat = 2.5,
        headCorner: CGFloat = 0.45
    ) -> (shaft: Path, head: Path) {
        let dx = end.0 - start.0
        let dy = end.1 - start.1
        let len = hypot(dx, dy)
        guard len > 1e-4 else {
            return (Path(), Path())
        }
        let ux = dx / len
        let uy = dy / len
        let shaftStop = max(0, len - headLength * 0.65)
        var shaft = Path()
        if shaftStop > 1e-3 {
            shaft.move(to: CGPoint(x: start.0, y: start.1))
            shaft.addLine(to: CGPoint(x: start.0 + ux * shaftStop, y: start.1 + uy * shaftStop))
        }
        let head = arrowHead(
            tip: end,
            dir: (ux, uy),
            length: headLength,
            halfWidth: headHalfWidth,
            corner: headCorner
        )
        return (shaft, head)
    }

    /// Precision mechanical gear wheel with trapezoidal involute teeth and optional circular bore
    /// (pair with `evenOdd: true` when `holeRadius > 0`).
    static func gear(
        cx: CGFloat = 15.5,
        cy: CGFloat = 12.5,
        teeth: Int = 8,
        rOut: CGFloat = 11.2,
        rIn: CGFloat = 8.4,
        toothRatio: CGFloat = 0.44,
        corner: CGFloat = 0.8,
        holeRadius: CGFloat = 0
    ) -> Path {
        let count = max(3, teeth)
        let step = (2.0 * Double.pi) / Double(count)
        let ratio = min(0.8, max(0.15, Double(toothRatio)))
        let toothHalf = step * ratio * 0.5
        let bevel = step * (1.0 - ratio) * 0.16
        var pts: [(CGFloat, CGFloat)] = []
        pts.reserveCapacity(count * 4)
        for i in 0..<count {
            let centerAngle = Double(i) * step - Double.pi / 2.0
            let angles: [(Double, CGFloat)] = [
                (centerAngle - toothHalf - bevel, rIn),
                (centerAngle - toothHalf, rOut),
                (centerAngle + toothHalf, rOut),
                (centerAngle + toothHalf + bevel, rIn)
            ]
            for (angle, radius) in angles {
                pts.append((cx + radius * CGFloat(cos(angle)), cy + radius * CGFloat(sin(angle))))
            }
        }
        var path = poly(pts, r: corner)
        if holeRadius > 0.2 {
            path.addPath(circle(cx, cy, holeRadius))
        }
        return path
    }

    /// Scale a path around an explicit `CGPoint` pivot without shifting the pivot coordinate.
    static func scaleAt(
        _ path: Path,
        _ scaleX: CGFloat,
        scaleY: CGFloat? = nil,
        pivot: CGPoint = center
    ) -> Path {
        transformed(path, scaleX: scaleX, scaleY: scaleY ?? scaleX, pivot: pivot)
    }

    /// Tuple-coordinate overload of `scaleAt` for concise icon geometry authoring.
    static func scaleAt(
        _ path: Path,
        _ scaleX: CGFloat,
        scaleY: CGFloat? = nil,
        at pivot: (CGFloat, CGFloat)
    ) -> Path {
        transformed(path, scaleX: scaleX, scaleY: scaleY ?? scaleX, pivot: CGPoint(x: pivot.0, y: pivot.1))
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

    /// Isolated sub-layers punched cleanly by `mask` via `.destinationOut` (e.g. corner seals & off slashes).
    case knockout(mask: Path, opacity: CGFloat = 1.0, children: [JadeIconLayer])
}

/// Complete layered scene evaluated for a given animation progress `t ∈ [0, 1]`.
public struct JadeIconScene: Sendable {
    let layers: [JadeIconLayer]

    public var hasGeometry: Bool {
        !layers.isEmpty
    }

    /// Canonical fill keyline shape inferred from an icon's rest `contentBounds`.
    public enum KeylineFit: String, CaseIterable, Sendable {
        case circle
        case square
        case landscape
        case portrait

        public var localizationKey: String { "designSystem.inspector.keyline.\(rawValue)" }
    }

    /// Structural layer inventory for an evaluated `JadeIconScene`.
    struct LayerBreakdown: Equatable, Sendable {
        var backJade = 0
        var ivory = 0
        var frontGlass = 0
        var fill = 0
        var stroke = 0
        var clippedGroups = 0
        var opacityGroups = 0
        var knockoutGroups = 0

        var totalDrawables: Int {
            backJade + ivory + frontGlass + fill + stroke
        }
    }

    /// Combined logical bounding box of all visible vector paths in this scene, including
    /// stroke half-width, outside-outline expansion (`+1.0`), opacity filtering, and clip-path intersection.
    public var contentBounds: CGRect {
        Self.unionBounds(of: layers)
    }

    /// Breakdown of primitive layers across the scene tree (recursing through `.clipped` and `.group`).
    var layerBreakdown: LayerBreakdown {
        var breakdown = LayerBreakdown()
        Self.accumulateBreakdown(of: layers, into: &breakdown)
        return breakdown
    }

    /// Total number of leaf drawable layers (`.backJade`, `.ivory`, `.frontGlass`, `.fill`, `.stroke`).
    public var flattenedLayerCount: Int {
        layerBreakdown.totalDrawables
    }

    /// Best-matching canonical keyline (`Ø23`, `20.6²`, `23×18.4`, `18.4×23`) from `contentBounds`.
    public var inferredKeyline: KeylineFit {
        let bounds = contentBounds
        guard !bounds.isNull, !bounds.isEmpty else { return .square }
        let ratio = bounds.width / max(0.01, bounds.height)
        if ratio >= 1.14 { return .landscape }
        if ratio <= 0.88 { return .portrait }
        let span = max(bounds.width, bounds.height)
        return span >= 23.6 ? .circle : .square
    }

    private static func accumulateBreakdown(of layers: [JadeIconLayer], into breakdown: inout LayerBreakdown) {
        for layer in layers {
            switch layer {
            case .backJade: breakdown.backJade += 1
            case .ivory: breakdown.ivory += 1
            case .frontGlass: breakdown.frontGlass += 1
            case .fill: breakdown.fill += 1
            case .stroke: breakdown.stroke += 1
            case let .clipped(_, children):
                breakdown.clippedGroups += 1
                accumulateBreakdown(of: children, into: &breakdown)
            case let .group(_, children):
                breakdown.opacityGroups += 1
                accumulateBreakdown(of: children, into: &breakdown)
            case let .knockout(_, _, children):
                breakdown.knockoutGroups += 1
                accumulateBreakdown(of: children, into: &breakdown)
            }
        }
    }

    /// Headless vector motion telemetry computed directly from `CGPath` geometry and layer parameters
    /// across real-time keyframes (`0%...100%` of the 460 ms hover window) with zero GPU readback.
    struct MotionMetrics: Sendable {
        let restBounds: CGRect
        let unionBounds: CGRect
        let restToEndCoordDelta: CGFloat
        let maxMidFlightCoordDelta: CGFloat
        let restToEndTrimDelta: CGFloat
        let maxMidFlightTrimDelta: CGFloat
        let restToEndOpacityDelta: CGFloat
        let maxMidFlightOpacityDelta: CGFloat
        let layerCountChanged: Bool
        let flattenedLayerCount: Int
        let inferredKeyline: KeylineFit

        var restToEndTotalDelta: CGFloat {
            max(restToEndCoordDelta, max(restToEndTrimDelta * 2.0, restToEndOpacityDelta * 2.0))
        }

        var maxMidFlightTotalDelta: CGFloat {
            max(maxMidFlightCoordDelta, max(maxMidFlightTrimDelta * 2.0, maxMidFlightOpacityDelta * 2.0))
        }

        var hasMeasurableMotion: Bool {
            layerCountChanged
                || maxMidFlightCoordDelta >= 0.25
                || restToEndCoordDelta >= 0.25
                || maxMidFlightTrimDelta >= 0.15
                || restToEndTrimDelta >= 0.15
                || maxMidFlightOpacityDelta >= 0.15
                || restToEndOpacityDelta >= 0.15
        }
    }

    private struct FlatLayerSample {
        let points: [CGPoint]
        let trimTo: CGFloat
        let opacity: CGFloat
        let width: CGFloat
        let bandHeight: CGFloat
    }

    private static func collectSamples(of layers: [JadeIconLayer], groupOpacity: CGFloat, into out: inout [FlatLayerSample]) {
        for layer in layers {
            switch layer {
            case let .backJade(path, bandHeight, _, _, _),
                 let .frontGlass(path, bandHeight, _, _, _):
                out.append(FlatLayerSample(
                    points: extractPoints(from: path),
                    trimTo: 1.0,
                    opacity: groupOpacity,
                    width: 0,
                    bandHeight: bandHeight ?? 0
                ))
            case let .ivory(path, _, opacity):
                out.append(FlatLayerSample(
                    points: extractPoints(from: path),
                    trimTo: 1.0,
                    opacity: groupOpacity * opacity,
                    width: 0,
                    bandHeight: 0
                ))
            case let .fill(path, _, opacity, _):
                out.append(FlatLayerSample(
                    points: extractPoints(from: path),
                    trimTo: 1.0,
                    opacity: groupOpacity * opacity,
                    width: 0,
                    bandHeight: 0
                ))
            case let .stroke(path, width, _, opacity, trimTo):
                out.append(FlatLayerSample(
                    points: extractPoints(from: path),
                    trimTo: trimTo,
                    opacity: groupOpacity * opacity,
                    width: width,
                    bandHeight: 0
                ))
            case let .clipped(clipPath, children):
                out.append(FlatLayerSample(
                    points: extractPoints(from: clipPath),
                    trimTo: 1.0,
                    opacity: groupOpacity,
                    width: 0,
                    bandHeight: 0
                ))
                collectSamples(of: children, groupOpacity: groupOpacity, into: &out)
            case let .group(opacity, children):
                collectSamples(of: children, groupOpacity: groupOpacity * opacity, into: &out)
            case let .knockout(mask, opacity, children):
                out.append(FlatLayerSample(
                    points: extractPoints(from: mask),
                    trimTo: 1.0,
                    opacity: groupOpacity * min(1, max(0, opacity)),
                    width: 0,
                    bandHeight: 0
                ))
                collectSamples(of: children, groupOpacity: groupOpacity, into: &out)
            }
        }
    }

    private static func extractPoints(from path: Path) -> [CGPoint] {
        var pts: [CGPoint] = []
        path.cgPath.applyWithBlock { elementPtr in
            let element = elementPtr.pointee
            switch element.type {
            case .moveToPoint, .addLineToPoint:
                pts.append(element.points[0])
            case .addQuadCurveToPoint:
                pts.append(element.points[0])
                pts.append(element.points[1])
            case .addCurveToPoint:
                pts.append(element.points[0])
                pts.append(element.points[1])
                pts.append(element.points[2])
            case .closeSubpath:
                break
            @unknown default:
                break
            }
        }
        return pts
    }

    private static func compareSamples(
        _ a: [FlatLayerSample],
        _ b: [FlatLayerSample]
    ) -> (coord: CGFloat, trim: CGFloat, opacity: CGFloat, structureChanged: Bool) {
        if a.count != b.count {
            return (coord: 4.0, trim: 0, opacity: 0, structureChanged: true)
        }
        var maxCoord: CGFloat = 0
        var maxTrim: CGFloat = 0
        var maxOpacity: CGFloat = 0
        var structureChanged = false
        for (la, lb) in zip(a, b) {
            let aVisible = la.opacity > 0.01 && la.trimTo > 0.01
            let bVisible = lb.opacity > 0.01 && lb.trimTo > 0.01
            if !aVisible && !bVisible {
                continue
            }
            maxOpacity = max(maxOpacity, abs(la.opacity - lb.opacity))
            if la.opacity > 0.01 || lb.opacity > 0.01 {
                maxTrim = max(maxTrim, abs(la.trimTo - lb.trimTo))
            }
            if aVisible && bVisible {
                maxCoord = max(maxCoord, abs(la.bandHeight - lb.bandHeight) * 0.25)
                if la.points.count != lb.points.count {
                    structureChanged = true
                    maxCoord = max(maxCoord, 2.0)
                } else {
                    for (pa, pb) in zip(la.points, lb.points) {
                        let d = hypot(pa.x - pb.x, pa.y - pb.y)
                        if d > maxCoord { maxCoord = d }
                    }
                }
            }
        }
        return (coord: maxCoord, trim: maxTrim, opacity: maxOpacity, structureChanged: structureChanged)
    }

    /// Evaluates headless vector motion metrics for `icon` across real-time samples `u ∈ [0, 1]`.
    static func motionMetrics(
        for icon: JadeIconName,
        realTimeSamples: [CGFloat] = [0.0, 0.25, 0.45, 0.65, 0.85, 1.0]
    ) -> MotionMetrics {
        let restScene = forIcon(icon, progress: 0.0)
        let endScene = forIcon(icon, progress: 1.0)
        let restBounds = restScene.contentBounds
        var unionBounds = restBounds

        var restSamples: [FlatLayerSample] = []
        collectSamples(of: restScene.layers, groupOpacity: 1.0, into: &restSamples)
        var endSamples: [FlatLayerSample] = []
        collectSamples(of: endScene.layers, groupOpacity: 1.0, into: &endSamples)

        let endDiff = compareSamples(restSamples, endSamples)
        if !endScene.contentBounds.isNull && !endScene.contentBounds.isEmpty {
            unionBounds = unionBounds.isNull ? endScene.contentBounds : unionBounds.union(endScene.contentBounds)
        }

        var maxMidCoord: CGFloat = 0
        var maxMidTrim: CGFloat = 0
        var maxMidOpacity: CGFloat = 0
        var anyStructureChanged = endDiff.structureChanged

        for u in realTimeSamples where u > 0.001 && u < 0.999 {
            let eased = JadeIconGeo.rease(u)
            let scene = forIcon(icon, progress: eased)
            let b = scene.contentBounds
            if !b.isNull && !b.isEmpty {
                unionBounds = unionBounds.isNull ? b : unionBounds.union(b)
            }
            var curSamples: [FlatLayerSample] = []
            collectSamples(of: scene.layers, groupOpacity: 1.0, into: &curSamples)
            let diff = compareSamples(restSamples, curSamples)
            maxMidCoord = max(maxMidCoord, diff.coord)
            maxMidTrim = max(maxMidTrim, diff.trim)
            maxMidOpacity = max(maxMidOpacity, diff.opacity)
            anyStructureChanged = anyStructureChanged || diff.structureChanged
        }

        return MotionMetrics(
            restBounds: restBounds,
            unionBounds: unionBounds,
            restToEndCoordDelta: endDiff.coord,
            maxMidFlightCoordDelta: maxMidCoord,
            restToEndTrimDelta: endDiff.trim,
            maxMidFlightTrimDelta: maxMidTrim,
            restToEndOpacityDelta: endDiff.opacity,
            maxMidFlightOpacityDelta: maxMidOpacity,
            layerCountChanged: anyStructureChanged,
            flattenedLayerCount: restScene.flattenedLayerCount,
            inferredKeyline: restScene.inferredKeyline
        )
    }

    private static func unionBounds(of layers: [JadeIconLayer], groupOpacity: CGFloat = 1.0) -> CGRect {
        guard groupOpacity > 0.05 else { return .null }
        var result = CGRect.null
        for layer in layers {
            let rect: CGRect
            switch layer {
            case let .backJade(p, _, _, outline, _),
                 let .frontGlass(p, _, _, outline, _):
                if p.isEmpty {
                    rect = .null
                } else {
                    let pad: CGFloat = outline ? 1.0 : 0.0
                    rect = p.boundingRect.insetBy(dx: -pad, dy: -pad)
                }
            case let .ivory(p, outline, opacity):
                if p.isEmpty || (groupOpacity * opacity) <= 0.05 {
                    rect = .null
                } else {
                    let pad: CGFloat = outline ? 0.95 : 0.0
                    rect = p.boundingRect.insetBy(dx: -pad, dy: -pad)
                }
            case let .fill(p, _, opacity, _):
                rect = (p.isEmpty || (groupOpacity * opacity) <= 0.05) ? .null : p.boundingRect
            case let .stroke(p, width, _, opacity, trimTo):
                if p.isEmpty || (groupOpacity * opacity) <= 0.05 || trimTo <= 0.01 {
                    rect = .null
                } else {
                    let drawPath = trimTo < 0.999 ? p.trimmedPath(from: 0, to: min(1, max(0, trimTo))) : p
                    let half = max(0, width) * 0.5
                    rect = drawPath.isEmpty ? .null : drawPath.boundingRect.insetBy(dx: -half, dy: -half)
                }
            case let .clipped(clip, children):
                if clip.isEmpty {
                    rect = .null
                } else {
                    let childBounds = unionBounds(of: children, groupOpacity: groupOpacity)
                    let clipRect = clip.boundingRect
                    rect = childBounds.isNull ? .null : childBounds.intersection(clipRect)
                }
            case let .group(opacity, children):
                let combined = groupOpacity * opacity
                rect = combined <= 0.05 ? .null : unionBounds(of: children, groupOpacity: combined)
            case let .knockout(_, _, children):
                rect = unionBounds(of: children, groupOpacity: groupOpacity)
            }
            if !rect.isNull && !rect.isEmpty {
                result = result.isNull ? rect : result.union(rect)
            }
        }
        return result
    }

    // MARK: - Composable Corner Seal & Slash Modifiers

    /// Canonical anchor positions for corner jade seals (`角印`) inside the `31 × 29` canvas.
    enum CornerSealPosition: CaseIterable, Sendable {
        case bottomRight
        case topRight
        case bottomLeft
        case topLeft

        var center: CGPoint {
            switch self {
            case .bottomRight: return CGPoint(x: 22.6, y: 18.4)
            case .topRight: return CGPoint(x: 22.6, y: 6.6)
            case .bottomLeft: return CGPoint(x: 8.4, y: 18.4)
            case .topLeft: return CGPoint(x: 8.4, y: 6.6)
            }
        }
    }

    /// Composes a circular corner seal with an automatic `.knockout` moat around the base scene.
    func withCornerSeal(
        at position: CornerSealPosition = .bottomRight,
        radius: CGFloat = 4.8,
        gap: CGFloat = 1.4,
        role: JadeMarkRole = .cinnabarSeal,
        scale: CGFloat = 1.0,
        opacity: CGFloat = 1.0,
        glyph: ((CGPoint, CGFloat) -> [JadeIconLayer])? = nil
    ) -> JadeIconScene {
        let clampedOpacity = min(1, max(0, opacity))
        let clampedScale = max(0, scale)
        let clampedGap = max(0, gap)
        let effectiveRadius = radius * clampedScale
        guard clampedOpacity > 0.01, effectiveRadius > 0.01 else {
            return self
        }
        let anchor = position.center
        let maskRadius = effectiveRadius + clampedGap * clampedScale
        let mask = JadeIconGeo.circle(anchor.x, anchor.y, maskRadius)
        let badge = JadeIconGeo.circle(anchor.x, anchor.y, effectiveRadius)
        var sealLayers: [JadeIconLayer] = [
            .fill(badge, role: role, opacity: 1.0)
        ]
        if let glyph {
            sealLayers.append(contentsOf: glyph(anchor, effectiveRadius))
        }
        return withCornerSeal(
            mask: mask,
            opacity: clampedOpacity,
            sealLayers: clampedOpacity < 0.999 ? [.group(opacity: clampedOpacity, sealLayers)] : sealLayers
        )
    }

    /// General corner-seal combinator taking an arbitrary knockout mask and overlay layers.
    func withCornerSeal(mask: Path, opacity: CGFloat = 1.0, sealLayers: [JadeIconLayer]) -> JadeIconScene {
        let clampedOpacity = min(1, max(0, opacity))
        guard !sealLayers.isEmpty, clampedOpacity > 0.01 else { return self }
        let baseLayers: [JadeIconLayer] = mask.isEmpty
            ? layers
            : [.knockout(mask: mask, opacity: clampedOpacity, children: layers)]
        return JadeIconScene(layers: baseLayers + sealLayers)
    }

    /// Composes a diagonal slash (e.g. `-off` / muted state) with a crisp closed-capsule `.knockout` channel.
    func withSlash(
        from start: (CGFloat, CGFloat) = (5.0, 2.6),
        to end: (CGFloat, CGFloat) = (26.0, 22.4),
        width: CGFloat = 2.0,
        gap: CGFloat = 1.15,
        role: JadeMarkRole = .cinnabarSeal,
        trimTo: CGFloat = 1.0,
        opacity: CGFloat = 1.0
    ) -> JadeIconScene {
        let clampedTrim = min(1, max(0, trimTo))
        let clampedOpacity = min(1, max(0, opacity))
        let clampedGap = max(0, gap)
        let span = hypot(end.0 - start.0, end.1 - start.1)
        guard clampedTrim > 0.01, clampedOpacity > 0.01, width > 0.01, span > 1e-3 else {
            return self
        }
        var line = Path()
        line.move(to: CGPoint(x: start.0, y: start.1))
        line.addLine(to: CGPoint(x: end.0, y: end.1))
        let activeLine = clampedTrim < 0.999 ? line.trimmedPath(from: 0, to: clampedTrim) : line
        let maskWidth = max(0.2, width + clampedGap * 2.0)
        let mask = activeLine.strokedPath(StrokeStyle(lineWidth: maskWidth, lineCap: .round, lineJoin: .round))
        let baseLayers: [JadeIconLayer] = mask.isEmpty
            ? layers
            : [.knockout(mask: mask, opacity: clampedOpacity, children: layers)]
        return JadeIconScene(
            layers: baseLayers + [
                .stroke(line, width: width, role: role, opacity: clampedOpacity, trimTo: clampedTrim)
            ]
        )
    }
}

/// Optional optical inspection overlays rendered on top of a `JadeIconScene` inside the
/// Design System Icon Inspector (zero overhead when empty).
public struct JadeIconDiagnosticOptions: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let keylines = JadeIconDiagnosticOptions(rawValue: 1 << 0)
    public static let centerCrosshair = JadeIconDiagnosticOptions(rawValue: 1 << 1)
    public static let contentBounds = JadeIconDiagnosticOptions(rawValue: 1 << 2)
    public static let safeSpan = JadeIconDiagnosticOptions(rawValue: 1 << 3)
    public static let all: JadeIconDiagnosticOptions = [.keylines, .centerCrosshair, .contentBounds, .safeSpan]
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
        strokeScale: CGFloat,
        colorScheme: ColorScheme = .light,
        activeIntensity: CGFloat = 0
    ) {
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }
        // Map the `0 -2 31 29` optical center (15.5, 12.5) directly onto the exact center
        // of the SwiftUI Canvas at a tight 29.0 logical span (exact viewBox height) so every icon
        // renders fuller and dead-center while preserving ±14.5-unit headroom for outlines & hover lift.
        var ctx = context
        ctx.concatenate(JadeIconGeo.logicalToCanvasTransform(for: canvasSize))

        let side = min(canvasSize.width, canvasSize.height)
        // Optical outline weight stays crisp at 14–18pt without thickening at large sizes.
        let outlineWidth: CGFloat = {
            if side <= 15 { return 1.15 }
            if side <= 22 { return 1.02 }
            return 0.96
        }() * strokeScale

        let strokeBoost: CGFloat = side <= 16 ? 1.12 : 1.0
        let clampedActive = min(1.0, max(0.0, activeIntensity))
        let spec = material.resolvedIconBackSpec(for: colorScheme)
        let glassSpec = material.iconGlassSpec

        for layer in scene.layers {
            drawLayer(
                layer,
                in: &ctx,
                style: style,
                spec: spec,
                glassSpec: glassSpec,
                monochromeColor: monochromeColor,
                flat: flat,
                outlineWidth: outlineWidth,
                strokeBoost: strokeBoost * strokeScale,
                colorScheme: colorScheme,
                activeIntensity: clampedActive
            )
        }
    }

    /// Draws optical keylines (`Ø23`, `20.6²`, `23×18.4`, `18.4×23`), `(15.5, 12.5)` center crosshair,
    /// `29.0` logical span box, and live `scene.contentBounds` using the exact renderer transform.
    static func renderDiagnostics(
        scene: JadeIconScene,
        in context: inout GraphicsContext,
        size canvasSize: CGSize,
        options: JadeIconDiagnosticOptions,
        colorScheme: ColorScheme = .light
    ) {
        guard !options.isEmpty, canvasSize.width > 0, canvasSize.height > 0 else { return }
        let transform = JadeIconGeo.logicalToCanvasTransform(for: canvasSize)
        let isDark = colorScheme == .dark
        let guideColor = isDark
            ? Color(red: 0.56, green: 0.88, blue: 0.78).opacity(0.45)
            : Color(red: 0.08, green: 0.36, blue: 0.28).opacity(0.38)
        let boundsColor = isDark
            ? Color(red: 0.96, green: 0.56, blue: 0.44).opacity(0.88)
            : Color(red: 0.82, green: 0.24, blue: 0.16).opacity(0.82)
        let centerColor = isDark
            ? Color(red: 0.46, green: 0.94, blue: 0.80).opacity(0.72)
            : Color(red: 0.05, green: 0.48, blue: 0.38).opacity(0.68)

        let c = JadeIconGeo.center

        if options.contains(.safeSpan) {
            let spanRect = CGRect(
                x: c.x - JadeIconGeo.logicalSpan / 2,
                y: c.y - JadeIconGeo.logicalSpan / 2,
                width: JadeIconGeo.logicalSpan,
                height: JadeIconGeo.logicalSpan
            )
            let p = Path(spanRect).applying(transform)
            context.stroke(p, with: .color(guideColor.opacity(0.55)), style: StrokeStyle(lineWidth: 0.75, dash: [2, 2]))
        }

        if options.contains(.keylines) {
            let d = JadeIconGeo.keylineCircleDiameter
            let circle = Path(ellipseIn: CGRect(x: c.x - d / 2, y: c.y - d / 2, width: d, height: d)).applying(transform)
            context.stroke(circle, with: .color(guideColor), style: StrokeStyle(lineWidth: 0.85, dash: [3, 2.5]))

            let sq = JadeIconGeo.keylineSquareSize
            let square = Path(roundedRect: CGRect(x: c.x - sq / 2, y: c.y - sq / 2, width: sq, height: sq), cornerRadius: 2.2).applying(transform)
            context.stroke(square, with: .color(guideColor), style: StrokeStyle(lineWidth: 0.75, dash: [2.5, 2.5]))

            let ls = JadeIconGeo.keylineLandscapeSize
            let landscape = Path(CGRect(x: c.x - ls.width / 2, y: c.y - ls.height / 2, width: ls.width, height: ls.height)).applying(transform)
            context.stroke(landscape, with: .color(guideColor.opacity(0.60)), style: StrokeStyle(lineWidth: 0.65, dash: [2, 3]))

            let ps = JadeIconGeo.keylinePortraitSize
            let portrait = Path(CGRect(x: c.x - ps.width / 2, y: c.y - ps.height / 2, width: ps.width, height: ps.height)).applying(transform)
            context.stroke(portrait, with: .color(guideColor.opacity(0.60)), style: StrokeStyle(lineWidth: 0.65, dash: [2, 3]))
        }

        if options.contains(.centerCrosshair) {
            var cross = Path()
            cross.move(to: CGPoint(x: c.x - 14.5, y: c.y))
            cross.addLine(to: CGPoint(x: c.x + 14.5, y: c.y))
            cross.move(to: CGPoint(x: c.x, y: c.y - 14.5))
            cross.addLine(to: CGPoint(x: c.x, y: c.y + 14.5))
            context.stroke(cross.applying(transform), with: .color(centerColor), style: StrokeStyle(lineWidth: 0.8))

            let dotCenter = c.applying(transform)
            let dot = Path(ellipseIn: CGRect(x: dotCenter.x - 2, y: dotCenter.y - 2, width: 4, height: 4))
            context.fill(dot, with: .color(centerColor))
        }

        if options.contains(.contentBounds) {
            let bounds = scene.contentBounds
            if !bounds.isNull, !bounds.isEmpty {
                let bp = Path(bounds).applying(transform)
                context.stroke(bp, with: .color(boundsColor), style: StrokeStyle(lineWidth: 1.0))
            }
        }
    }

    private static func defaultEngravedInk(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark
            ? Color(red: 0.918, green: 0.961, blue: 0.941)
            : Color(red: 0.110, green: 0.180, blue: 0.165)
    }

    private static func drawLayer(
        _ layer: JadeIconLayer,
        in ctx: inout GraphicsContext,
        style: JadeIconStyle,
        spec: JadeMaterial.OpticalSpec,
        glassSpec: JadeMaterial.OpticalSpec,
        monochromeColor: Color?,
        flat: Bool,
        outlineWidth: CGFloat,
        strokeBoost: CGFloat,
        colorScheme: ColorScheme,
        activeIntensity: CGFloat
    ) {
        let isDark = colorScheme == .dark
        let activeBoost = Double(activeIntensity)

        switch layer {
        case let .backJade(path, bandHeight, shadow, outline, evenOdd):
            guard !path.isEmpty else { return }
            let fillStyle = FillStyle(eoFill: evenOdd)

            if style == .engraved {
                let ink = monochromeColor ?? defaultEngravedInk(for: colorScheme)
                ctx.fill(path, with: .color(ink.opacity(min(0.42, 0.28 + 0.10 * activeBoost))), style: fillStyle)
                if outline {
                    drawOutsideOutline(path, in: &ctx, color: ink.opacity(min(1.0, 0.92 + 0.08 * activeBoost)), width: outlineWidth * 1.05, evenOdd: evenOdd)
                }
                return
            }
            let bounds = path.boundingRect

            let shadowOpacity: Double = flat ? 0 : (style == .relief ? (isDark ? 0.34 : 0.25) : (isDark ? 0.20 : 0.14))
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
                        let baseCausticOpacity = spec.isLight ? 0.54 : 0.42
                        let causticGrad = Gradient(stops: [
                            .init(color: spec.caustic.opacity(min(0.84, baseCausticOpacity + 0.22 * activeBoost)), location: 0.0),
                            .init(color: spec.caustic.opacity(min(0.36, 0.14 + 0.14 * activeBoost)), location: 0.52),
                            .init(color: spec.caustic.opacity(0.0), location: 1.0)
                        ])
                        piece.fill(
                            Path(bounds),
                            with: .radialGradient(causticGrad, center: causticCenter, startRadius: 0.4, endRadius: causticRadius)
                        )

                        // 3. Top wet-polish jade inner highlight rim (y + 0.80)
                        let shifted = path.applying(CGAffineTransform(translationX: 0, y: 0.80))
                        piece.drawLayer { hi in
                            hi.fill(path, with: .color(spec.rimLight.opacity(min(0.90, 0.64 + 0.20 * activeBoost))), style: fillStyle)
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
                let rimColor: Color = {
                    if isDark {
                        return flat ? spec.crown.opacity(0.90) : spec.crown.opacity(0.58)
                    }
                    return flat ? spec.deepEdge : spec.deepEdge.opacity(0.76)
                }()
                drawOutsideOutline(path, in: &ctx, color: rimColor, width: outlineWidth, evenOdd: evenOdd)
            }

        case let .ivory(path, outline, opacity):
            guard !path.isEmpty, opacity > 0.01 else { return }
            ctx.drawLayer { layerCtx in
                layerCtx.opacity = Double(opacity)
                if style == .engraved {
                    let ink = monochromeColor ?? defaultEngravedInk(for: colorScheme)
                    layerCtx.fill(path, with: .color(ink.opacity(0.92)))
                } else {
                    let bounds = path.boundingRect
                    let topPt = CGPoint(x: bounds.midX, y: bounds.minY)
                    let botPt = CGPoint(x: bounds.midX, y: bounds.maxY)
                    let ivoryGrad = isDark
                        ? Gradient(colors: [
                            Color(red: 0.935, green: 0.968, blue: 0.955),
                            Color(red: 0.845, green: 0.908, blue: 0.885)
                        ])
                        : Gradient(colors: [
                            Color(red: 0.996, green: 1.000, blue: 0.998),
                            Color(red: 0.940, green: 0.978, blue: 0.962)
                        ])
                    let flatIvory = isDark
                        ? Color(red: 0.910, green: 0.948, blue: 0.935)
                        : Color.white
                    layerCtx.fill(path, with: flat ? .color(flatIvory) : .linearGradient(ivoryGrad, startPoint: topPt, endPoint: botPt))
                    if outline {
                        let rimColor = isDark ? spec.crown.opacity(0.68) : spec.deepEdge.opacity(0.78)
                        drawOutsideOutline(path, in: &layerCtx, color: rimColor, width: outlineWidth * 0.95, evenOdd: false)
                    }
                }
            }

        case let .frontGlass(path, bandHeight, shadow, outline, evenOdd):
            guard !path.isEmpty else { return }
            let fillStyle = FillStyle(eoFill: evenOdd)

            if style == .engraved {
                let ink = monochromeColor ?? defaultEngravedInk(for: colorScheme)
                ctx.fill(path, with: .color(ink.opacity(0.45)), style: fillStyle)
                if outline {
                    drawOutsideOutline(path, in: &ctx, color: ink, width: outlineWidth * 1.05, evenOdd: evenOdd)
                }
                return
            }
            let bounds = path.boundingRect

            let shadowOpacity: Double = flat ? 0 : (style == .relief ? (isDark ? 0.24 : 0.16) : (isDark ? 0.16 : 0.10))
            let renderGlass: (inout GraphicsContext) -> Void = { target in
                target.drawLayer { glass in
                    glass.clip(to: path, style: fillStyle)
                    let topPt = CGPoint(x: bounds.midX, y: bounds.minY)
                    let botPt = CGPoint(x: bounds.midX, y: bounds.maxY)

                    // 1. Translucent Ice-Jade × Liquid-Glass frosted body glaze (refracts underlying ivory & back jade)
                    if flat {
                        glass.fill(path, with: .color(glassSpec.body), style: fillStyle)
                    } else if let h = bandHeight, h >= 8.0 {
                        let cut = max(0.55, 1.0 - 1.30 / h)
                        let grad = Gradient(stops: [
                            .init(color: glassSpec.crown.opacity(isDark ? 0.84 : 0.86), location: 0.0),
                            .init(color: glassSpec.body.opacity(isDark ? 0.78 : 0.76), location: cut),
                            .init(color: glassSpec.deepEdge.opacity(isDark ? 0.68 : 0.62), location: min(0.99, cut + 0.01)),
                            .init(color: glassSpec.caustic.opacity(isDark ? 0.88 : 0.92), location: 1.0)
                        ])
                        glass.fill(path, with: .linearGradient(grad, startPoint: topPt, endPoint: botPt), style: fillStyle)
                    } else {
                        let grad = Gradient(stops: [
                            .init(color: glassSpec.crown.opacity(isDark ? 0.82 : 0.84), location: 0.0),
                            .init(color: glassSpec.body.opacity(isDark ? 0.76 : 0.74), location: 0.76),
                            .init(color: glassSpec.deepEdge.opacity(isDark ? 0.62 : 0.54), location: 1.0)
                        ])
                        glass.fill(path, with: .linearGradient(grad, startPoint: topPt, endPoint: botPt), style: fillStyle)
                    }

                    if !flat {
                        // 2. Liquid Glass diagonal specular refraction band (vitreous wet sheen)
                        let sheenGrad = Gradient(stops: [
                            .init(color: .white.opacity(min(0.84, (isDark ? 0.54 : 0.62) + 0.16 * activeBoost)), location: 0.0),
                            .init(color: .white.opacity(min(0.42, (isDark ? 0.20 : 0.24) + 0.12 * activeBoost)), location: 0.34),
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
                            .init(color: glassSpec.caustic.opacity(min(0.90, 0.66 + 0.18 * activeBoost)), location: 0.0),
                            .init(color: glassSpec.caustic.opacity(0.0), location: 1.0)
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
                            rim.fill(path, with: .color(.white.opacity(isDark ? 0.84 : 0.92)), style: fillStyle)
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
                let rimColor: Color = {
                    if isDark {
                        return flat ? spec.crown.opacity(0.92) : spec.crown.opacity(0.72)
                    }
                    return flat ? spec.deepEdge : spec.body.opacity(0.76)
                }()
                drawOutsideOutline(path, in: &ctx, color: rimColor, width: outlineWidth, evenOdd: evenOdd)
            }

        case let .fill(path, role, opacity, evenOdd):
            guard !path.isEmpty, opacity > 0.01 else { return }
            let color = resolveMarkColor(
                role: role,
                style: style,
                spec: spec,
                glassSpec: glassSpec,
                monochromeColor: monochromeColor,
                flat: flat,
                colorScheme: colorScheme
            )
            ctx.drawLayer { layerCtx in
                layerCtx.opacity = Double(opacity)
                layerCtx.fill(path, with: .color(color), style: FillStyle(eoFill: evenOdd))
            }

        case let .stroke(path, width, role, opacity, trimTo):
            guard !path.isEmpty, opacity > 0.01, trimTo > 0.01 else { return }
            let drawPath = trimTo < 0.999 ? path.trimmedPath(from: 0, to: min(1, max(0, trimTo))) : path
            let color = resolveMarkColor(
                role: role,
                style: style,
                spec: spec,
                glassSpec: glassSpec,
                monochromeColor: monochromeColor,
                flat: flat,
                colorScheme: colorScheme
            )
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
                        spec: spec,
                        glassSpec: glassSpec,
                        monochromeColor: monochromeColor,
                        flat: flat,
                        outlineWidth: outlineWidth,
                        strokeBoost: strokeBoost,
                        colorScheme: colorScheme,
                        activeIntensity: activeIntensity
                    )
                }
            }

        case let .group(opacity, children):
            let clampedOpacity = min(1, max(0, opacity))
            guard clampedOpacity > 0.01 else { return }
            var outerCtx = ctx
            outerCtx.opacity *= Double(clampedOpacity)
            outerCtx.drawLayer { groupCtx in
                for child in children {
                    drawLayer(
                        child,
                        in: &groupCtx,
                        style: style,
                        spec: spec,
                        glassSpec: glassSpec,
                        monochromeColor: monochromeColor,
                        flat: flat,
                        outlineWidth: outlineWidth,
                        strokeBoost: strokeBoost,
                        colorScheme: colorScheme,
                        activeIntensity: activeIntensity
                    )
                }
            }

        case let .knockout(mask, opacity, children):
            guard !children.isEmpty else { return }
            let clampedOpacity = min(1, max(0, opacity))
            if mask.isEmpty || clampedOpacity <= 0.01 {
                for child in children {
                    drawLayer(
                        child,
                        in: &ctx,
                        style: style,
                        spec: spec,
                        glassSpec: glassSpec,
                        monochromeColor: monochromeColor,
                        flat: flat,
                        outlineWidth: outlineWidth,
                        strokeBoost: strokeBoost,
                        colorScheme: colorScheme,
                        activeIntensity: activeIntensity
                    )
                }
                return
            }
            ctx.drawLayer { koCtx in
                for child in children {
                    drawLayer(
                        child,
                        in: &koCtx,
                        style: style,
                        spec: spec,
                        glassSpec: glassSpec,
                        monochromeColor: monochromeColor,
                        flat: flat,
                        outlineWidth: outlineWidth,
                        strokeBoost: strokeBoost,
                        colorScheme: colorScheme,
                        activeIntensity: activeIntensity
                    )
                }
                koCtx.blendMode = .destinationOut
                koCtx.fill(mask, with: .color(.black.opacity(clampedOpacity)))
            }
        }
    }

    /// True outside outline: strokes `2 * width` then punches out the interior with `.destinationOut`
    /// so the fill retains 100% plump area and translucent liquid-glass fills never get muddied.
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
        spec: JadeMaterial.OpticalSpec,
        glassSpec: JadeMaterial.OpticalSpec,
        monochromeColor: Color?,
        flat: Bool,
        colorScheme: ColorScheme
    ) -> Color {
        if style == .engraved {
            let ink = monochromeColor ?? defaultEngravedInk(for: colorScheme)
            switch role {
            case .softLine: return ink.opacity(0.55)
            case .cinnabarSeal: return ink.opacity(0.95)
            default: return ink
            }
        }
        switch role {
        case .whiteMark:
            return spec.isLight ? glassSpec.foreground : .white.opacity(flat ? 1.0 : 0.96)
        case .deepMark:
            return glassSpec.foreground
        case .softLine:
            return glassSpec.deepEdge.opacity(0.58)
        case .accent:
            return spec.body
        case .cinnabarSeal:
            return JadeMaterial.cinnabarRed.spec.body
        case let .secondaryStone(other):
            return other.resolvedIconBackSpec(for: colorScheme).body
        }
    }
}
