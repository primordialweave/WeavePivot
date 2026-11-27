import SwiftUI

struct JadeLandscape: View {
    enum Variant: Equatable {
        case mountain, lake, branch
    }

    let seed: Int
    let variant: Variant

    init(seed: Int = 0, variant: Variant = .mountain) {
        self.seed = seed
        self.variant = variant
    }

    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            var scene = context
            scene.scaleBy(x: size.width / 1000, y: size.height / 600)
            var painter = LandscapePainter(context: scene, seed: seed)
            switch variant {
            case .mountain, .lake:
                painter.paintLandscape(withShore: variant == .lake)
            case .branch:
                painter.paintBlossoms()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct LandscapePainter {
    private let sky = Color(red: 0.63, green: 0.87, blue: 0.94)
    private let mist = Color(red: 0.93, green: 0.99, blue: 0.96)
    private let blueJade = Color(red: 0.15, green: 0.62, blue: 0.55)
    private let pine = Color(red: 0.025, green: 0.36, blue: 0.28)
    private let gold = Color(red: 1, green: 0.78, blue: 0.32)
    private let context: GraphicsContext
    private var random: UInt64

    init(context: GraphicsContext, seed: Int) {
        self.context = context
        random = UInt64(truncatingIfNeeded: seed) &+ 5231
    }

    mutating func paintLandscape(withShore: Bool) {
        gradient(rect: CGRect(x: 0, y: 0, width: 1000, height: 600), colors: [sky, mist, mist, blueJade.opacity(0.8)])
        ellipse(
            CGRect(x: 110, y: 12, width: 380, height: 185),
            shading: .radialGradient(
                Gradient(colors: [Color(red: 1, green: 0.93, blue: 0.74).opacity(withShore ? 0.88 : 0.48), .clear]),
                center: CGPoint(x: 300, y: 95), startRadius: 8, endRadius: 188
            )
        )

        for _ in 0..<18 {
            let x = uniform(-120, 970)
            let y = uniform(26, 222)
            let length = uniform(120, 390)
            let cloud = CGRect(x: x, y: y, width: length, height: uniform(8, 24))
            ellipse(cloud, shading: .radialGradient(
                Gradient(colors: [.white.opacity(0.56), .clear]),
                center: CGPoint(x: cloud.midX, y: cloud.midY),
                startRadius: 0, endRadius: length / 2
            ))
        }

        if withShore {
            ridge(x: -160, width: 1260, height: 192, base: 371, color: sky.mix(with: blueJade, by: 0.26), strength: 0.75)
            ridge(x: -40, width: 630, height: 166, base: 389, color: sky.mix(with: blueJade, by: 0.48), strength: 0.81)
            ridge(x: 518, width: 700, height: 191, base: 397, color: sky.mix(with: blueJade, by: 0.58), strength: 0.88)
            ridge(x: 171, width: 389, height: 92, base: 419, color: blueJade.opacity(0.57), strength: 0.90)
            ridge(x: 544, width: 569, height: 116, base: 428, color: blueJade.opacity(0.68), strength: 0.91)
            paintWater(horizon: 417)
            ridge(x: -199, width: 600, height: 246, base: 504, color: pine, strength: 0.98)
            ridge(x: 733, width: 358, height: 108, base: 505, color: pine.mix(with: blueJade, by: 0.25), strength: 0.98)
            grove(x: -20, y: 484, width: 318, height: 72)
            grove(x: 749, y: 489, width: 282, height: 45)
            pavilion(at: CGPoint(x: 808, y: 466), scale: 1)
        } else {
            ridge(x: -60, width: 1110, height: 168, base: 425, color: sky.mix(with: blueJade, by: 0.38), strength: 0.69)
            ridge(x: -156, width: 650, height: 198, base: 467, color: blueJade.opacity(0.62), strength: 0.76)
            ridge(x: 556, width: 685, height: 228, base: 484, color: blueJade.opacity(0.72), strength: 0.80)
            ridge(x: 95, width: 654, height: 123, base: 513, color: blueJade.opacity(0.65), strength: 0.79)
            paintWater(horizon: 507)
        }
    }

    private mutating func ridge(x: CGFloat, width: CGFloat, height: CGFloat, base: CGFloat, color: Color, strength: Double) {
        let knots: [CGPoint] = [
            .init(x: 0, y: 0.11),
            .init(x: uniform(0.10, 0.23), y: uniform(0.43, 0.68)),
            .init(x: uniform(0.29, 0.41), y: uniform(0.47, 0.75)),
            .init(x: uniform(0.43, 0.57), y: 1),
            .init(x: uniform(0.61, 0.70), y: uniform(0.54, 0.72)),
            .init(x: uniform(0.75, 0.88), y: uniform(0.28, 0.49)),
            .init(x: 1, y: 0.08)
        ]
        var profile: [CGPoint] = []
        for index in 0..<78 {
            let t = CGFloat(index) / 77
            let end = knots.firstIndex(where: { $0.x >= t && $0.x > 0 }) ?? (knots.count - 1)
            let a = knots[end - 1]
            let b = knots[end]
            let fraction = (t - a.x) / (b.x - a.x)
            let slope = fraction * fraction * (3 - 2 * fraction)
            let shape = a.y + (b.y - a.y) * slope
            let edge = sin(t * 42) * 0.027 + sin(t * 110) * 0.008 + uniform(-0.006, 0.006)
            profile.append(CGPoint(x: x + t * width, y: base - height * (shape + edge)))
        }
        let ridge = Path { path in
            guard let first = profile.first, let last = profile.last else { return }
            path.move(to: first)
            for index in 1..<profile.count {
                let a = profile[index - 1]
                let b = profile[index]
                path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
            }
            path.addLine(to: last)
            path.addLine(to: CGPoint(x: x + width, y: base + 5))
            path.addLine(to: CGPoint(x: x, y: base + 5))
            path.closeSubpath()
        }
        context.fill(ridge, with: .linearGradient(
            Gradient(stops: [
                .init(color: color.mix(with: gold, by: 0.16), location: 0),
                .init(color: color.opacity(strength), location: 0.44),
                .init(color: color.mix(with: sky, by: 0.27).opacity(strength * 0.68), location: 0.76),
                .init(color: mist.opacity(0.05), location: 1)
            ]),
            startPoint: CGPoint(x: x, y: base - height),
            endPoint: CGPoint(x: x + width * 0.26, y: base + 4)
        ))

        var texture = context
        texture.clip(to: ridge)
        for index in 2..<(profile.count - 2) {
            let top = profile[index]
            let deviation = (index % 4 == 0 ? -1.0 : 1.0) * uniform(9, 36)
            let depth = uniform(20, 115)
            let face = Path { path in
                path.move(to: CGPoint(x: top.x, y: top.y - 4))
                path.addQuadCurve(
                    to: CGPoint(x: top.x + deviation, y: min(top.y + depth, base)),
                    control: CGPoint(x: top.x + deviation * 0.36, y: top.y + 42)
                )
            }
            texture.stroke(face, with: .linearGradient(
                Gradient(colors: [
                    (index % 4 == 0 ? gold : pine).opacity(strength * (index % 4 == 0 ? 0.35 : 0.22)),
                    .clear
                ]),
                startPoint: top,
                endPoint: CGPoint(x: top.x + deviation, y: top.y + depth)
            ), style: StrokeStyle(lineWidth: index % 6 == 0 ? 7 : 3, lineCap: .round))
        }

        for index in 0..<110 {
            let t = uniform(0.04, 0.96)
            let upper = profile[min(profile.count - 1, Int(t * CGFloat(profile.count)))]
            let y = min(upper.y + uniform(6, height * 0.61), base)
            let span = uniform(3, 10)
            let detail = CGRect(x: upper.x + uniform(-5, 5), y: y, width: span, height: span * 0.51)
            texture.fill(Path(ellipseIn: detail), with: .color(
                (index % 4 == 0 ? gold : pine).opacity(strength * 0.12)
            ))
        }
    }

    private mutating func paintWater(horizon: CGFloat) {
        gradient(
            rect: CGRect(x: 0, y: horizon, width: 1000, height: 600 - horizon),
            colors: [mist.opacity(0.86), sky.mix(with: blueJade, by: 0.52), blueJade.opacity(0.91), sky]
        )
        for index in 0..<85 {
            let y = uniform(horizon + 5, 600)
            let x = uniform(-10, 1000)
            let width = uniform(8, 162) * max(0.2, (y - horizon) / (600 - horizon))
            let alpha = uniform(0.14, 0.48)
            let line = CGRect(x: x, y: y, width: width, height: index % 8 == 0 ? 2.6 : 1.1)
            ellipse(line, shading: .linearGradient(
                Gradient(colors: [.clear, (index % 5 == 0 ? blueJade : .white).opacity(alpha), .clear]),
                startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x + width, y: y)
            ))
        }
    }

    private mutating func grove(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        for _ in 0..<90 {
            let t = uniform(0, 1)
            let centerX = x + t * width
            let centerY = y - sin(t * .pi) * height - uniform(-8, 28)
            let radius = uniform(8, 25)
            ellipse(CGRect(x: centerX, y: centerY, width: radius * 2, height: radius * 1.2), shading: .linearGradient(
                Gradient(colors: [pine.mix(with: gold, by: uniform(0.24, 0.54)), pine]),
                startPoint: CGPoint(x: centerX, y: centerY),
                endPoint: CGPoint(x: centerX + radius, y: centerY + radius)
            ))
        }
    }

    private func pavilion(at base: CGPoint, scale: CGFloat) {
        var stage = context
        stage.translateBy(x: base.x, y: base.y)
        stage.scaleBy(x: scale, y: scale)

        let wood = Color(red: 0.51, green: 0.24, blue: 0.12)
        let vermilion = Color(red: 0.69, green: 0.24, blue: 0.10)
        let roofBottom: CGFloat = -56
        let silhouette = Path { path in
            path.move(to: CGPoint(x: -80, y: roofBottom - 13))
            path.addQuadCurve(to: CGPoint(x: -35, y: roofBottom - 20), control: CGPoint(x: -59, y: roofBottom + 5))
            path.addQuadCurve(to: CGPoint(x: 0, y: -108), control: CGPoint(x: -10, y: roofBottom - 34))
            path.addQuadCurve(to: CGPoint(x: 39, y: roofBottom - 19), control: CGPoint(x: 12, y: roofBottom - 33))
            path.addQuadCurve(to: CGPoint(x: 78, y: roofBottom - 14), control: CGPoint(x: 63, y: roofBottom + 3))
            path.addQuadCurve(to: CGPoint(x: 0, y: roofBottom), control: CGPoint(x: 50, y: roofBottom + 7))
            path.addQuadCurve(to: CGPoint(x: -80, y: roofBottom - 13), control: CGPoint(x: -49, y: roofBottom + 7))
            path.closeSubpath()
        }
        stage.fill(Path(CGRect(x: -67, y: -4, width: 134, height: 6)), with: .color(wood))
        stage.fill(Path(CGRect(x: -61, y: -7, width: 122, height: 3)), with: .color(gold))
        for x in [-49.0, -23.0, 21.0, 48.0] {
            stage.fill(Path(CGRect(x: x, y: roofBottom, width: 5, height: 50)), with: .color(vermilion))
            stage.fill(Path(CGRect(x: x, y: roofBottom, width: 1.5, height: 50)), with: .color(gold.opacity(0.8)))
        }
        for y in [-45.0, -26.0, -9.0] {
            stage.fill(Path(CGRect(x: -57, y: y, width: 116, height: 2.5)), with: .color(wood))
        }
        stage.fill(silhouette, with: .linearGradient(
            Gradient(colors: [blueJade, pine, Color(red: 0.02, green: 0.23, blue: 0.23)]),
            startPoint: CGPoint(x: -28, y: -103), endPoint: CGPoint(x: 27, y: roofBottom)
        ))
        stage.stroke(silhouette, with: .color(wood), lineWidth: 2.3)
        for index in -4...4 {
            let x = CGFloat(index) * 14
            let rib = Path { line in
                line.move(to: CGPoint(x: 0, y: -103))
                line.addQuadCurve(to: CGPoint(x: x, y: roofBottom + abs(x) * 0.01), control: CGPoint(x: x * 0.22, y: roofBottom - 12))
            }
            stage.stroke(rib, with: .color(sky.opacity(0.57)), lineWidth: 1.5)
        }
        stage.fill(Path(ellipseIn: CGRect(x: -3, y: -118, width: 6, height: 11)), with: .color(gold))
    }

    mutating func paintBlossoms() {
        let bark = Color(red: 0.28, green: 0.12, blue: 0.10)
        let centers = [
            CGPoint(x: 796, y: 168), CGPoint(x: 639, y: 180), CGPoint(x: 584, y: 105),
            CGPoint(x: 451, y: 130), CGPoint(x: 364, y: 78), CGPoint(x: 306, y: 186),
            CGPoint(x: 144, y: 149), CGPoint(x: 242, y: 64), CGPoint(x: 534, y: 252),
            CGPoint(x: 734, y: 284), CGPoint(x: 861, y: 134), CGPoint(x: 899, y: 270)
        ]
        let trunk = Path { path in
            path.move(to: CGPoint(x: 1040, y: 306))
            path.addCurve(to: CGPoint(x: 144, y: 149),
                          control1: CGPoint(x: 798, y: 262), control2: CGPoint(x: 652, y: 35))
        }
        context.stroke(trunk, with: .color(bark), style: StrokeStyle(lineWidth: 21, lineCap: .round))
        for (index, point) in centers.enumerated() {
            let branch = Path { path in
                path.move(to: CGPoint(x: min(point.x + 200, 1000), y: point.x > 600 ? 215 : 148))
                path.addQuadCurve(to: point, control: CGPoint(x: point.x + 73, y: point.y + 38))
            }
            context.stroke(branch, with: .color(bark.opacity(0.89)), style: StrokeStyle(lineWidth: index % 3 == 0 ? 6 : 3, lineCap: .round))

            for _ in 0..<8 {
                let x = point.x + uniform(-47, 47)
                let y = point.y + uniform(-38, 36)
                let petal = uniform(6, 17)
                let pink = Color(red: 1, green: uniform(0.66, 0.89), blue: uniform(0.70, 0.87))
                for index in 0..<5 {
                    let angle = CGFloat(index) * .pi * 0.4
                    let offsetX = x + cos(angle) * petal * 0.48
                    let offsetY = y + sin(angle) * petal * 0.48
                    ellipse(CGRect(x: offsetX - petal / 2, y: offsetY - petal / 2, width: petal, height: petal),
                            shading: .color(index % 4 == 0 ? .white.opacity(0.9) : pink))
                }
                ellipse(CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5), shading: .color(gold))
            }
        }
    }

    private func gradient(rect: CGRect, colors: [Color]) {
        context.fill(Path(rect), with: .linearGradient(
            Gradient(colors: colors), startPoint: CGPoint(x: rect.midX, y: rect.minY),
            endPoint: CGPoint(x: rect.midX, y: rect.maxY)
        ))
    }

    private func ellipse(_ rect: CGRect, shading: GraphicsContext.Shading) {
        context.fill(Path(ellipseIn: rect), with: shading)
    }

    private mutating func uniform(_ low: CGFloat, _ high: CGFloat) -> CGFloat {
        random = random &* 6_364_136_223_846_793_005 &+ 1
        return low + (high - low) * CGFloat((random >> 32) & 0xffff) / 65535
    }
}

extension Color {
    fileprivate func mix(with second: Color, by fraction: Double) -> Color {
        self.mix(with: second, by: fraction, in: .perceptual)
    }
}
