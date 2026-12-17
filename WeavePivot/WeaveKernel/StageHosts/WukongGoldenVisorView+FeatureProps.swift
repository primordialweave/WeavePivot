import AppKit
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

extension WukongGoldenVisorView {
    // MARK: - Phase 2 Animated Feature Props (`ADR-034` Phase 2)

    func drawHeadsetWirelessEarbuds(in layer: inout GraphicsContext, earBounce: CGFloat, phase: CGFloat, s: CGFloat) {
        let pulse: CGFloat = reduceMotion ? 0 : abs(sin(phase * 2.4)) * 0.55 * s
        for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
            let ex = side * 12.6 * s
            let ey = 1.4 * s - earBounce * 0.75
            // Sleek wireless earbud capsule + stem (`玉耳合鸣`)
            let budRect = CGRect(x: ex - 2.3 * s, y: ey - 2.7 * s, width: 4.6 * s, height: 5.4 * s)
            let budPath = Path(roundedRect: budRect, cornerRadius: 2.3 * s)
            layer.fill(
                budPath,
                with: .linearGradient(
                    Gradient(colors: [Self.champagneGold, Self.celadonSky]),
                    startPoint: CGPoint(x: ex, y: budRect.minY),
                    endPoint: CGPoint(x: ex, y: budRect.maxY)
                )
            )
            var stem = Path()
            stem.move(to: CGPoint(x: ex + side * 0.6 * s, y: ey + 2.2 * s))
            stem.addLine(to: CGPoint(x: ex + side * 0.9 * s, y: ey + 5.8 * s))
            layer.stroke(
                stem,
                with: .color(Self.champagneGold.opacity(0.95)),
                style: StrokeStyle(lineWidth: 1.45 * s, lineCap: .round)
            )
            let ringRect = budRect.insetBy(dx: -0.9 * s - pulse, dy: -0.9 * s - pulse)
            layer.stroke(
                Path(ellipseIn: ringRect),
                with: .color(Self.celadonSky.opacity(reduceMotion ? 0.55 : Double(0.72 - pulse / (1.0 * s) * 0.45))),
                style: StrokeStyle(lineWidth: 0.9 * s)
            )
        }
    }

    func drawHeadsetConnectProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let origin = CGPoint(x: 14.4 * s, y: -6.8 * s)
        let ringCount = reduceMotion ? 1 : 2
        for idx in 0..<ringCount {
            let cycle: CGFloat = reduceMotion ? 0.45 : (phase * 0.48 + CGFloat(idx) * 0.5).truncatingRemainder(dividingBy: 1.0)
            let radius = (2.0 + 3.6 * cycle) * s
            let alpha = reduceMotion ? 0.90 : Double(sin(.pi * cycle)) * 0.95
            var arc = Path()
            arc.addArc(center: origin, radius: radius, startAngle: .degrees(-52), endAngle: .degrees(36), clockwise: false)
            layer.stroke(
                arc,
                with: .color((idx == 0 ? Self.celadonSky : Self.champagneGold).opacity(alpha)),
                style: StrokeStyle(lineWidth: 1.15 * s, lineCap: .round)
            )
        }
        let dot = CGRect(x: origin.x - 1.1 * s, y: origin.y - 1.1 * s, width: 2.2 * s, height: 2.2 * s)
        layer.fill(Path(ellipseIn: dot), with: .color(Self.celadonSky.opacity(0.95)))
    }

    func drawNetworkPulseProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let origin = CGPoint(x: 15.2 * s, y: -4.4 * s)
        let pearl = CGRect(x: origin.x - 1.0 * s, y: origin.y - 1.0 * s, width: 2.0 * s, height: 2.0 * s)
        layer.fill(Path(ellipseIn: pearl), with: .color(Self.celadonSky.opacity(0.96)))

        if reduceMotion {
            for idx in 0..<2 {
                var arc = Path()
                arc.addArc(center: origin, radius: (2.7 + CGFloat(idx) * 2.1) * s, startAngle: .degrees(-135), endAngle: .degrees(-45), clockwise: false)
                layer.stroke(
                    arc,
                    with: .color((idx == 0 ? Self.celadonSky : Self.champagneGold).opacity(0.90)),
                    style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round)
                )
            }
            return
        }
        for idx in 0..<3 {
            let cycle = (phase * 0.46 + CGFloat(idx) / 3.0).truncatingRemainder(dividingBy: 1.0)
            let radius = (2.0 + 4.4 * cycle) * s
            let alpha = Double(sin(.pi * cycle)) * 0.96
            var arc = Path()
            arc.addArc(center: origin, radius: radius, startAngle: .degrees(-136), endAngle: .degrees(-44), clockwise: false)
            layer.stroke(
                arc,
                with: .color((cycle < 0.5 ? Self.celadonSky : Self.champagneGold).opacity(alpha)),
                style: StrokeStyle(lineWidth: max(0.8, 1.25 - 0.35 * cycle) * s, lineCap: .round)
            )
        }
    }

    func drawNetworkOfflineProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let origin = CGPoint(x: 15.2 * s, y: -4.4 * s)
        let pulse: Double = reduceMotion ? 0.95 : (0.55 + 0.45 * Double(abs(sin(phase * 2.0))))
        for idx in 0..<2 {
            var arc = Path()
            arc.addArc(center: origin, radius: (2.6 + CGFloat(idx) * 2.0) * s, startAngle: .degrees(-135), endAngle: .degrees(-45), clockwise: false)
            layer.stroke(
                arc,
                with: .color(Self.antiqueBronze.opacity(0.68)),
                style: StrokeStyle(lineWidth: 1.05 * s, lineCap: .round)
            )
        }
        var slash = Path()
        slash.move(to: CGPoint(x: origin.x - 2.6 * s, y: origin.y - 4.8 * s))
        slash.addLine(to: CGPoint(x: origin.x + 2.6 * s, y: origin.y + 0.6 * s))
        layer.stroke(
            slash,
            with: .color(Self.cinnabarCore.opacity(pulse)),
            style: StrokeStyle(lineWidth: 1.45 * s, lineCap: .round)
        )
    }

    func drawDisplayLinkProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let dx = 14.8 * s
        let dy = -6.8 * s
        let slide: CGFloat = reduceMotion ? 1.0 : (0.35 + 0.65 * (0.5 + 0.5 * sin(phase * 1.9)))
        let primaryRect = CGRect(x: dx - 2.6 * s, y: dy - 1.8 * s, width: 4.0 * s, height: 3.1 * s)
        let secondaryRect = CGRect(x: dx - 0.8 * s + slide * 1.7 * s, y: dy - 2.5 * s, width: 4.2 * s, height: 3.2 * s)
        layer.stroke(
            Path(roundedRect: primaryRect, cornerRadius: 0.7 * s),
            with: .color(Self.burnishedGold.opacity(0.82)),
            style: StrokeStyle(lineWidth: 0.95 * s)
        )
        layer.fill(
            Path(roundedRect: secondaryRect, cornerRadius: 0.7 * s),
            with: .color(Self.celadonSky.opacity(0.26))
        )
        layer.stroke(
            Path(roundedRect: secondaryRect, cornerRadius: 0.7 * s),
            with: .color(Self.celadonSky.opacity(0.95)),
            style: StrokeStyle(lineWidth: 1.1 * s)
        )
    }

    func drawFocusQuietProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let mx = 15.2 * s
        let my = -6.8 * s
        let rockRad: Double = reduceMotion ? 0 : Double(sin(phase * 0.9)) * 0.16
        let starAlpha: Double = reduceMotion ? 0.92 : (0.52 + 0.46 * Double(abs(sin(phase * 1.3))))

        layer.drawLayer { moonLayer in
            moonLayer.translateBy(x: mx, y: my)
            moonLayer.rotate(by: .radians(rockRad))
            var crescent = Path()
            crescent.addArc(center: .zero, radius: 2.55 * s, startAngle: .degrees(32), endAngle: .degrees(290), clockwise: false)
            crescent.addArc(center: CGPoint(x: 1.25 * s, y: -0.75 * s), radius: 2.15 * s, startAngle: .degrees(242), endAngle: .degrees(78), clockwise: true)
            crescent.closeSubpath()
            moonLayer.fill(
                crescent,
                with: .linearGradient(
                    Gradient(colors: [Self.champagneGold, Self.lavenderMoon]),
                    startPoint: CGPoint(x: -2.5 * s, y: -2.5 * s),
                    endPoint: CGPoint(x: 2.5 * s, y: 2.5 * s)
                )
            )
        }

        // Twinkling quiet star nestled beside the crescent moon
        let sx = mx + 2.2 * s
        let sy = my - 1.9 * s
        let sr = 0.95 * s
        var star = Path()
        star.move(to: CGPoint(x: sx, y: sy - sr))
        star.addLine(to: CGPoint(x: sx, y: sy + sr))
        star.move(to: CGPoint(x: sx - sr, y: sy))
        star.addLine(to: CGPoint(x: sx + sr, y: sy))
        layer.stroke(
            star,
            with: .color(Self.champagneGold.opacity(starAlpha)),
            style: StrokeStyle(lineWidth: 0.9 * s, lineCap: .round)
        )
    }

    func drawInputSwitchProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let kx = 15.2 * s
        let ky = -6.6 * s
        let scale: CGFloat = reduceMotion ? 1.0 : (0.90 + 0.14 * abs(sin(phase * 2.4)))
        let box = CGRect(x: kx - 2.4 * s * scale, y: ky - 2.1 * s * scale, width: 4.8 * s * scale, height: 4.2 * s * scale)
        layer.fill(Path(roundedRect: box, cornerRadius: 0.9 * s), with: .color(Self.celadonSky.opacity(0.24)))
        layer.stroke(Path(roundedRect: box, cornerRadius: 0.9 * s), with: .color(Self.champagneGold.opacity(0.95)), style: StrokeStyle(lineWidth: 1.0 * s))
        var glyph = Path()
        glyph.move(to: CGPoint(x: kx - 1.1 * s, y: ky + 1.0 * s))
        glyph.addLine(to: CGPoint(x: kx, y: ky - 1.1 * s))
        glyph.addLine(to: CGPoint(x: kx + 1.1 * s, y: ky + 1.0 * s))
        layer.stroke(glyph, with: .color(Self.champagneGold.opacity(0.96)), style: StrokeStyle(lineWidth: 0.95 * s, lineCap: .round, lineJoin: .round))
    }

    func drawExternalDriveProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let dx = 15.2 * s
        let lift: CGFloat = reduceMotion ? 0 : -abs(sin(phase * 2.1)) * 1.1 * s
        let dy = -6.6 * s
        var tri = Path()
        tri.move(to: CGPoint(x: dx, y: dy - 2.3 * s + lift))
        tri.addLine(to: CGPoint(x: dx + 2.2 * s, y: dy + 0.4 * s + lift))
        tri.addLine(to: CGPoint(x: dx - 2.2 * s, y: dy + 0.4 * s + lift))
        tri.closeSubpath()
        layer.fill(tri, with: .color(Self.celadonSky.opacity(0.95)))
        var base = Path()
        base.move(to: CGPoint(x: dx - 2.2 * s, y: dy + 1.8 * s))
        base.addLine(to: CGPoint(x: dx + 2.2 * s, y: dy + 1.8 * s))
        layer.stroke(base, with: .color(Self.champagneGold.opacity(0.95)), style: StrokeStyle(lineWidth: 1.25 * s, lineCap: .round))
    }

    func drawAgentWorkingProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let cx = 15.2 * s
        let cy = -6.7 * s
        let spread: CGFloat = reduceMotion ? 1.8 * s : (1.55 + 0.55 * abs(sin(phase * 2.0))) * s
        var brackets = Path()
        // `<`
        brackets.move(to: CGPoint(x: cx - spread + 1.1 * s, y: cy - 1.8 * s))
        brackets.addLine(to: CGPoint(x: cx - spread - 0.5 * s, y: cy))
        brackets.addLine(to: CGPoint(x: cx - spread + 1.1 * s, y: cy + 1.8 * s))
        // `>`
        brackets.move(to: CGPoint(x: cx + spread - 1.1 * s, y: cy - 1.8 * s))
        brackets.addLine(to: CGPoint(x: cx + spread + 0.5 * s, y: cy))
        brackets.addLine(to: CGPoint(x: cx + spread - 1.1 * s, y: cy + 1.8 * s))
        layer.stroke(
            brackets,
            with: .color(Self.lavenderMoon.opacity(0.96)),
            style: StrokeStyle(lineWidth: 1.15 * s, lineCap: .round, lineJoin: .round)
        )
        let sparkAlpha: Double = reduceMotion ? 0.92 : (0.45 + 0.55 * Double(abs(sin(phase * 2.8))))
        let dot = CGRect(x: cx - 0.75 * s, y: cy - 0.75 * s, width: 1.5 * s, height: 1.5 * s)
        layer.fill(Path(ellipseIn: dot), with: .color(Self.champagneGold.opacity(sparkAlpha)))
    }

    func drawAgentAttentionProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let ax = 15.3 * s
        let ay = -6.8 * s
        let pulse: Double = reduceMotion ? 0.95 : (0.50 + 0.50 * Double(abs(sin(phase * 2.6))))
        let haloR: CGFloat = reduceMotion ? 3.0 * s : (2.6 + 0.9 * abs(sin(phase * 2.6))) * s
        layer.fill(
            Path(ellipseIn: CGRect(x: ax - haloR, y: ay - haloR, width: haloR * 2, height: haloR * 2)),
            with: .radialGradient(
                Gradient(colors: [Self.moltenAmber.opacity(0.36 * pulse), .clear]),
                center: CGPoint(x: ax, y: ay),
                startRadius: 0.3 * s,
                endRadius: haloR
            )
        )
        var stem = Path()
        stem.move(to: CGPoint(x: ax, y: ay - 2.6 * s))
        stem.addLine(to: CGPoint(x: ax, y: ay + 0.4 * s))
        layer.stroke(stem, with: .color(Self.moltenAmber.opacity(pulse)), style: StrokeStyle(lineWidth: 1.45 * s, lineCap: .round))
        let dot = CGRect(x: ax - 0.8 * s, y: ay + 1.6 * s, width: 1.6 * s, height: 1.6 * s)
        layer.fill(Path(ellipseIn: dot), with: .color(Self.champagneGold.opacity(pulse)))
    }

    func drawSunBrightProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let sx = 15.2 * s
        let sy = -6.8 * s
        let spin: CGFloat = reduceMotion ? 0 : phase * 0.65
        let haloR: CGFloat = (reduceMotion ? 3.5 : 3.3 + 0.45 * abs(sin(phase * 1.8))) * s
        layer.fill(
            Path(ellipseIn: CGRect(x: sx - haloR, y: sy - haloR, width: haloR * 2, height: haloR * 2)),
            with: .radialGradient(
                Gradient(colors: [Self.champagneGold.opacity(0.36), .clear]),
                center: CGPoint(x: sx, y: sy),
                startRadius: 0.6 * s,
                endRadius: haloR
            )
        )
        // Classic 8 short uniform solar rays around a clear circular sun disc (distinct from starburst icons)
        var rays = Path()
        for idx in 0..<8 {
            let angle = spin + CGFloat(idx) * (.pi / 4.0)
            let r0 = 2.45 * s
            let r1 = 3.35 * s
            rays.move(to: CGPoint(x: sx + cos(angle) * r0, y: sy + sin(angle) * r0))
            rays.addLine(to: CGPoint(x: sx + cos(angle) * r1, y: sy + sin(angle) * r1))
        }
        layer.stroke(rays, with: .color(Self.champagneGold.opacity(0.92)), style: StrokeStyle(lineWidth: 0.9 * s, lineCap: .round))
        let coreRect = CGRect(x: sx - 1.75 * s, y: sy - 1.75 * s, width: 3.5 * s, height: 3.5 * s)
        layer.fill(Path(ellipseIn: coreRect), with: .color(Self.champagneGold))
        layer.stroke(Path(ellipseIn: coreRect), with: .color(Self.moltenAmber.opacity(0.92)), style: StrokeStyle(lineWidth: 0.75 * s))
    }

    func drawKeyGlowProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let kx = 15.1 * s
        let ky = -5.6 * s
        let pulse: Double = reduceMotion ? 0.90 : (0.58 + 0.42 * Double(abs(sin(phase * 2.1))))
        // Mini glowing keycap bar
        let barRect = CGRect(x: kx - 2.6 * s, y: ky + 0.4 * s, width: 5.2 * s, height: 1.9 * s)
        layer.fill(Path(roundedRect: barRect, cornerRadius: 0.8 * s), with: .color(Self.champagneGold.opacity(0.94)))
        // 3 rising backlight rays above the keybar
        var rays = Path()
        let rayAngles: [CGFloat] = [-2.25, -1.57, -0.89]
        for (idx, angle) in rayAngles.enumerated() {
            let r0 = 1.45 * s
            let lift: CGFloat = reduceMotion ? 0 : abs(sin(phase * 2.1 + CGFloat(idx) * 0.6)) * 0.45 * s
            let r1 = (2.85 + lift) * s
            rays.move(to: CGPoint(x: kx + cos(angle) * r0, y: ky + 0.2 * s + sin(angle) * r0))
            rays.addLine(to: CGPoint(x: kx + cos(angle) * r1, y: ky + 0.2 * s + sin(angle) * r1))
        }
        layer.stroke(rays, with: .color(Self.moltenAmber.opacity(pulse)), style: StrokeStyle(lineWidth: 1.05 * s, lineCap: .round))
    }
}

