import AppKit
import QuartzCore
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

// MARK: - Event-Driven Hardware VSync Link (`0 fps` Hibernation When Settled, `MOT-01..07` & `BKD-12` Compliant)

@MainActor
private final class WukongDisplayLinkProxy: NSObject {
    weak var owner: WukongDisplayLinkHostView?

    init(owner: WukongDisplayLinkHostView) {
        self.owner = owner
    }

    @objc func step(_ sender: CADisplayLink) {
        owner?.handleDisplayLink(sender)
    }
}

@MainActor
private final class WukongDisplayLinkHostView: NSView {
    var isRunning = false {
        didSet {
            if isRunning != oldValue {
                syncDisplayLinkState()
            }
        }
    }
    var onTick: ((TimeInterval) -> Void)?

    private var link: CADisplayLink?
    private var proxy: WukongDisplayLinkProxy?
    private var lastTimestamp: CFTimeInterval?

    isolated deinit {
        sleepDisplayLink()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            sleepDisplayLink()
        } else {
            syncDisplayLinkState()
        }
    }

    private func sleepDisplayLink() {
        link?.invalidate()
        link = nil
        proxy = nil
        lastTimestamp = nil
    }

    private func syncDisplayLinkState() {
        guard window != nil, isRunning else {
            sleepDisplayLink()
            return
        }
        if link == nil {
            let targetProxy = WukongDisplayLinkProxy(owner: self)
            let created = self.displayLink(target: targetProxy, selector: #selector(WukongDisplayLinkProxy.step(_:)))
            created.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            created.add(to: .main, forMode: .common)
            proxy = targetProxy
            link = created
            lastTimestamp = nil
        }
    }

    fileprivate func handleDisplayLink(_ sender: CADisplayLink) {
        let now = sender.timestamp
        let dt: TimeInterval
        if let prev = lastTimestamp, now > prev {
            dt = min(0.05, now - prev)
        } else {
            dt = 1.0 / 120.0
        }
        lastTimestamp = now
        onTick?(dt)
    }
}

private struct WukongVSyncDriver: NSViewRepresentable {
    let isRunning: Bool
    let onTick: (TimeInterval) -> Void

    func makeNSView(context: Context) -> WukongDisplayLinkHostView {
        let view = WukongDisplayLinkHostView(frame: .zero)
        view.onTick = onTick
        view.isRunning = isRunning
        return view
    }

    func updateNSView(_ nsView: WukongDisplayLinkHostView, context: Context) {
        nsView.onTick = onTick
        nsView.isRunning = isRunning
    }
}

// MARK: - V4.5 Full-Menu-Bar-Height Sculpted 3D Obsidian-Gold Jade Monkey Head (`鎏金墨玉灵猴首`, `ADR-030`)

/// Reusable procedural 3D Black-Gold Jade Wukong Monkey Head + Golden Fillet + Dual Fiery Eyes micro-rig (`WEAVE_ISLAND_SPEC.md §11.3`).
/// Scaled directly to full menu-bar height (`38 × 28 pt` at `unitScale == 1.0`) with top-lit Hetian Ink-Nephrite cranium,
/// spring-bouncing twin monkey ears, carved heart-shaped facial mask, enlarged 10-state fiery eyes, and 3D burnished-gold `紧箍儿`
/// so Wukong stands out cleanly on any light or dark wallpaper with zero outer pill background.
struct WukongGoldenVisorView: View {
    @Bindable var motion: IslandMotionTransientState
    let expression: WukongVisorExpression
    let unitScale: CGFloat
    let reduceMotion: Bool

    private static let champagneGold = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    private static let burnishedGold = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
    private static let antiqueBronze = Color(red: 158.0 / 255.0, green: 123.0 / 255.0, blue: 59.0 / 255.0)
    private static let moltenAmber = Color(red: 255.0 / 255.0, green: 164.0 / 255.0, blue: 62.0 / 255.0)
    private static let cinnabarCore = Color(red: 224.0 / 255.0, green: 86.0 / 255.0, blue: 59.0 / 255.0)
    private static let nephriteCrown = Color(red: 46.0 / 255.0, green: 42.0 / 255.0, blue: 37.0 / 255.0)
    private static let nephriteBody = Color(red: 23.0 / 255.0, green: 21.0 / 255.0, blue: 19.0 / 255.0)
    private static let obsidianVoid = Color(red: 9.0 / 255.0, green: 8.5 / 255.0, blue: 8.0 / 255.0)
    private static let maskWarmRecess = Color(red: 31.0 / 255.0, green: 25.0 / 255.0, blue: 18.0 / 255.0)

    var body: some View {
        let rig = expression.rigTarget
        let canvasW = 38.0 * unitScale
        let canvasH = 28.0 * unitScale

        Canvas(rendersAsynchronously: false) { ctx, size in
            let midX = size.width * 0.5
            let midY = size.height * 0.535
            let s = unitScale
            let flipCos = reduceMotion ? 1.0 : cos(motion.wukongBackflipAngle)
            let flipScaleY = max(0.18, abs(flipCos))
            let headShiftX = (reduceMotion ? 0 : motion.wukongHeadX) * 2.2 * s
            let headShiftY = (reduceMotion ? 0 : motion.wukongHeadY) * 1.6 * s
            let earBounce = (reduceMotion ? 0 : motion.wukongEarBounce) * 0.28 * s
            let jelly = (reduceMotion ? 0 : motion.wukongJellyOffset) * 0.015
            let totalTiltRad = Double(rig.filletTiltDegrees) * .pi / 180.0
                + Double(reduceMotion ? 0 : motion.wukongHeadTilt * 0.85)

            ctx.drawLayer { layer in
                layer.translateBy(x: midX + headShiftX * 0.62, y: midY + headShiftY * 0.52)
                layer.rotate(by: .radians(totalTiltRad))
                layer.scaleBy(x: 1.0 + jelly, y: flipScaleY * (1.0 - jelly * 0.8))

                // 1. Ambient molten-gold / cinnabar aura behind head when active / fiery / sentinel / joy
                if rig.coronaIntensity > 0.10 {
                    let auraColor = rig.cinnabarCore > 0.5 ? Self.cinnabarCore : Self.burnishedGold
                    let auraRect = CGRect(x: -16.5 * s, y: -12.0 * s, width: 33.0 * s, height: 24.5 * s)
                    layer.fill(
                        Path(ellipseIn: auraRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                auraColor.opacity(Double(rig.coronaIntensity) * 0.34),
                                Self.champagneGold.opacity(Double(rig.coronaIntensity) * 0.12),
                                .clear
                            ]),
                            center: .zero,
                            startRadius: 2.0 * s,
                            endRadius: 16.5 * s
                        )
                    )
                }

                // 2. Twin Sculpted Monkey Ears (`灵猴双耳`, reactive to `wukongEarBounce`)
                drawMonkeyEars(in: &layer, earBounce: earBounce, s: s)

                // 3. 3D Sculpted Hetian Ink-Nephrite Cranium & Heart-Shaped Facial Mask (`墨玉猴首 + 桃心面凹雕`)
                drawNephriteHeadAndMask(in: &layer, s: s)

                // 4. Enlarged Ten-State Dual Fiery Eyes (`火眼金睛`)
                drawTenStateEyes(in: &layer, rig: rig, s: s)

                // 5. 3D Burnished-Gold Tightening Fillet (`立体鎏金紧箍儿` + Inward Ruyi Cloud Scrolls)
                drawGoldenFillet(in: &layer, rig: rig, s: s)

                // 6. Celebratory Gold Star Sparks (`joy` / `backflip`)
                if expression == .joy || expression == .backflip {
                    drawCelebrationSparks(in: &layer, s: s)
                }
            }
        }
        .frame(width: canvasW, height: canvasH)
    }

    private func drawMonkeyEars(in layer: inout GraphicsContext, earBounce: CGFloat, s: CGFloat) {
        let parallax = (reduceMotion ? 0 : motion.wukongEyeX) * 0.65 * s
        for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
            let ex = side * 12.9 * s - parallax * 0.45
            let ey = 0.8 * s - earBounce
            let outerRect = CGRect(x: ex - 3.3 * s, y: ey - 4.3 * s, width: 6.6 * s, height: 8.6 * s)
            let outerPath = Path(roundedRect: outerRect, cornerRadius: 3.3 * s)
            layer.fill(
                outerPath,
                with: .linearGradient(
                    Gradient(colors: [Self.nephriteCrown, Self.nephriteBody, Self.obsidianVoid]),
                    startPoint: CGPoint(x: ex, y: outerRect.minY),
                    endPoint: CGPoint(x: ex, y: outerRect.maxY)
                )
            )
            layer.stroke(
                outerPath,
                with: .linearGradient(
                    Gradient(colors: [
                        Self.champagneGold.opacity(0.55),
                        Self.burnishedGold.opacity(0.24)
                    ]),
                    startPoint: CGPoint(x: ex, y: outerRect.minY),
                    endPoint: CGPoint(x: ex, y: outerRect.maxY)
                ),
                style: StrokeStyle(lineWidth: 0.85 * s)
            )

            let innerRect = CGRect(x: ex - 1.75 * s, y: ey - 2.4 * s, width: 3.5 * s, height: 4.8 * s)
            layer.fill(
                Path(roundedRect: innerRect, cornerRadius: 1.75 * s),
                with: .linearGradient(
                    Gradient(colors: [Self.antiqueBronze.opacity(0.62), Self.maskWarmRecess]),
                    startPoint: CGPoint(x: ex, y: innerRect.minY),
                    endPoint: CGPoint(x: ex, y: innerRect.maxY)
                )
            )
        }
    }

    private func drawNephriteHeadAndMask(in layer: inout GraphicsContext, s: CGFloat) {
        // Plump sculpted monkey cranium & rounded cheek silhouette spanning full menu-bar proportion
        let headRect = CGRect(x: -12.4 * s, y: -10.2 * s, width: 24.8 * s, height: 22.0 * s)
        let headPath = Path(roundedRect: headRect, cornerRadius: 9.8 * s)

        layer.fill(
            headPath,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Self.nephriteCrown, location: 0.0),
                    .init(color: Self.nephriteBody, location: 0.48),
                    .init(color: Self.obsidianVoid, location: 1.0)
                ]),
                startPoint: CGPoint(x: 0, y: headRect.minY),
                endPoint: CGPoint(x: 0, y: headRect.maxY)
            )
        )

        // Warm sunlit nephrite dome sheen above the golden headband
        let domeRect = CGRect(x: -9.2 * s, y: -9.4 * s, width: 18.4 * s, height: 5.4 * s)
        layer.fill(
            Path(ellipseIn: domeRect),
            with: .radialGradient(
                Gradient(colors: [Self.champagneGold.opacity(0.18), .clear]),
                center: CGPoint(x: 0, y: -7.8 * s),
                startRadius: 0.4 * s,
                endRadius: 9.2 * s
            )
        )

        // Top-lit champagne-gold & nephrite silhouette rim so Wukong stands out cleanly on light & dark menu bars without a box
        layer.stroke(
            headPath,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Self.champagneGold.opacity(0.68), location: 0.0),
                    .init(color: Self.burnishedGold.opacity(0.32), location: 0.52),
                    .init(color: Self.antiqueBronze.opacity(0.42), location: 1.0)
                ]),
                startPoint: CGPoint(x: 0, y: headRect.minY),
                endPoint: CGPoint(x: 0, y: headRect.maxY)
            ),
            style: StrokeStyle(lineWidth: 1.0 * s)
        )

        // Traditional Sun Wukong Heart-Shaped Facial Mask (`桃心猴面`)
        let maskShiftX = (reduceMotion ? 0 : motion.wukongEyeX) * 0.55 * s
        var mask = Path()
        mask.move(to: CGPoint(x: maskShiftX, y: -2.4 * s))
        // Right brow heart lobe -> cheek -> chin
        mask.addCurve(
            to: CGPoint(x: maskShiftX + 9.6 * s, y: 1.8 * s),
            control1: CGPoint(x: maskShiftX + 3.2 * s, y: -5.6 * s),
            control2: CGPoint(x: maskShiftX + 9.8 * s, y: -3.4 * s)
        )
        mask.addCurve(
            to: CGPoint(x: maskShiftX, y: 9.6 * s),
            control1: CGPoint(x: maskShiftX + 9.4 * s, y: 6.8 * s),
            control2: CGPoint(x: maskShiftX + 4.8 * s, y: 9.8 * s)
        )
        // Chin -> left cheek -> left brow heart lobe
        mask.addCurve(
            to: CGPoint(x: maskShiftX - 9.6 * s, y: 1.8 * s),
            control1: CGPoint(x: maskShiftX - 4.8 * s, y: 9.8 * s),
            control2: CGPoint(x: maskShiftX - 9.4 * s, y: 6.8 * s)
        )
        mask.addCurve(
            to: CGPoint(x: maskShiftX, y: -2.4 * s),
            control1: CGPoint(x: maskShiftX - 9.8 * s, y: -3.4 * s),
            control2: CGPoint(x: maskShiftX - 3.2 * s, y: -5.6 * s)
        )
        mask.closeSubpath()

        layer.fill(
            mask,
            with: .linearGradient(
                Gradient(colors: [Self.maskWarmRecess, Self.obsidianVoid]),
                startPoint: CGPoint(x: maskShiftX, y: -4.8 * s),
                endPoint: CGPoint(x: maskShiftX, y: 9.6 * s)
            )
        )
        layer.stroke(
            mask,
            with: .linearGradient(
                Gradient(colors: [
                    Self.burnishedGold.opacity(0.38),
                    Self.antiqueBronze.opacity(0.18)
                ]),
                startPoint: CGPoint(x: maskShiftX, y: -4.8 * s),
                endPoint: CGPoint(x: maskShiftX, y: 9.6 * s)
            ),
            style: StrokeStyle(lineWidth: 0.72 * s)
        )

        // Subtle sculpted golden monkey nose glint
        var nose = Path()
        let ny = 6.2 * s + (reduceMotion ? 0 : motion.wukongEyeY) * 0.45 * s
        nose.move(to: CGPoint(x: maskShiftX - 1.25 * s, y: ny))
        nose.addQuadCurve(
            to: CGPoint(x: maskShiftX + 1.25 * s, y: ny),
            control: CGPoint(x: maskShiftX, y: ny + 0.95 * s)
        )
        layer.stroke(
            nose,
            with: .color(Self.burnishedGold.opacity(0.54)),
            style: StrokeStyle(lineWidth: 0.85 * s, lineCap: .round)
        )
    }

    private func drawGoldenFillet(in layer: inout GraphicsContext, rig: WukongMicroRigTarget, s: CGFloat) {
        let halfSpan = (12.6 - rig.filletTightness * 5.5) * s
        let filletY = (-5.8 + rig.filletLiftPt * 0.58) * s
        let primary = rig.cinnabarCore > 0.6 ? Self.cinnabarCore : Self.champagneGold
        let secondary = rig.cinnabarCore > 0.6 ? Self.moltenAmber : Self.burnishedGold

        var band = Path()
        band.move(to: CGPoint(x: -halfSpan, y: filletY + 1.8 * s))
        band.addQuadCurve(
            to: CGPoint(x: halfSpan, y: filletY + 1.8 * s),
            control: CGPoint(x: 0, y: filletY - 1.7 * s)
        )

        // Subtle dark recess shadow directly beneath the golden headband
        var bandShadow = band
        bandShadow = bandShadow.applying(CGAffineTransform(translationX: 0, y: 1.05 * s))
        layer.stroke(
            bandShadow,
            with: .color(Color.black.opacity(0.65)),
            style: StrokeStyle(lineWidth: 2.35 * s, lineCap: .round)
        )

        layer.stroke(
            band,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: Self.antiqueBronze, location: 0.0),
                    .init(color: secondary, location: 0.20),
                    .init(color: primary, location: 0.46),
                    .init(color: Color.white.opacity(0.92), location: 0.52),
                    .init(color: primary, location: 0.60),
                    .init(color: secondary, location: 0.82),
                    .init(color: Self.antiqueBronze, location: 1.0)
                ]),
                startPoint: CGPoint(x: -halfSpan, y: filletY),
                endPoint: CGPoint(x: halfSpan, y: filletY)
            ),
            style: StrokeStyle(lineWidth: 2.35 * s, lineCap: .round)
        )

        // Center double inward Ruyi cloud curls (`如意双卷金冠`)
        let crestOffset = (reduceMotion ? 0 : motion.wukongEyeX) * 0.9 * s
        for dir in [-1.0 as CGFloat, 1.0 as CGFloat] {
            var curl = Path()
            curl.move(to: CGPoint(x: crestOffset, y: filletY + 0.1 * s))
            curl.addCurve(
                to: CGPoint(x: crestOffset + dir * 3.9 * s, y: filletY - 2.8 * s),
                control1: CGPoint(x: crestOffset + dir * 1.1 * s, y: filletY - 4.7 * s),
                control2: CGPoint(x: crestOffset + dir * 5.0 * s, y: filletY - 4.3 * s)
            )
            layer.stroke(
                curl,
                with: .linearGradient(
                    Gradient(colors: [primary, secondary]),
                    startPoint: CGPoint(x: crestOffset, y: filletY - 4.5 * s),
                    endPoint: CGPoint(x: crestOffset + dir * 4.2 * s, y: filletY)
                ),
                style: StrokeStyle(lineWidth: 1.50 * s, lineCap: .round)
            )
        }
    }

    private func drawTenStateEyes(in layer: inout GraphicsContext, rig: WukongMicroRigTarget, s: CGFloat) {
        let exShift = (reduceMotion ? 0 : motion.wukongEyeX) * 3.0 * s
        let eyShift = (reduceMotion ? 0 : motion.wukongEyeY) * 1.9 * s
        let baseSpacing = 5.3 * s
        let foreshorten = reduceMotion ? 1.0 : motion.wukongEyeForeshortening

        for (idx, side) in [-1.0 as CGFloat, 1.0 as CGFloat].enumerated() {
            let isFarEye = (side * motion.wukongEyeX) > 0.08
            let xPerspective = isFarEye ? foreshorten : 1.0
            let cx = exShift + side * baseSpacing * (isFarEye ? (0.86 + 0.14 * foreshorten) : 1.0)
            let cy = 1.75 * s + eyShift

            // Case A: Left Chevron Wink (`> ●`)
            if idx == 0 && rig.leftChevronWink > 0.5 {
                var chevron = Path()
                chevron.move(to: CGPoint(x: cx - 2.4 * s, y: cy - 2.0 * s))
                chevron.addLine(to: CGPoint(x: cx + 1.9 * s, y: cy))
                chevron.addLine(to: CGPoint(x: cx - 2.4 * s, y: cy + 2.0 * s))
                layer.stroke(
                    chevron,
                    with: .color(Self.champagneGold),
                    style: StrokeStyle(lineWidth: 1.85 * s, lineCap: .round, lineJoin: .round)
                )
                continue
            }

            // Case B: Dizzy Counter-Rotating Golden Ring (`@ @`)
            if expression == .dizzy {
                var swirl = Path()
                let spinDir: CGFloat = idx == 0 ? 1.0 : -1.0
                let phase = (reduceMotion ? 0 : motion.wukongDizzyPhase) * spinDir
                for step in 0...14 {
                    let t = CGFloat(step) / 14.0
                    let rad = (0.55 + 2.55 * t) * s
                    let theta = phase + t * .pi * 2.7 * spinDir
                    let pt = CGPoint(x: cx + cos(theta) * rad * xPerspective, y: cy + sin(theta) * rad)
                    if step == 0 { swirl.move(to: pt) } else { swirl.addLine(to: pt) }
                }
                layer.stroke(
                    swirl,
                    with: .color(Self.champagneGold),
                    style: StrokeStyle(lineWidth: 1.35 * s, lineCap: .round)
                )
                continue
            }

            // Case C: Joy (`⌒ ⌒`), Savor (`◡ ◡`), or Doze (`– –`) Closed/Arcing Lids
            if rig.upperLidClosure > 0.65 {
                var arc = Path()
                let halfW = 2.85 * s * xPerspective
                if abs(rig.eyeArcCurvature) < 0.42 {
                    // Serene Doze (`– –`)
                    arc.move(to: CGPoint(x: cx - halfW, y: cy + 0.25 * s))
                    arc.addQuadCurve(
                        to: CGPoint(x: cx + halfW, y: cy + 0.25 * s),
                        control: CGPoint(x: cx, y: cy + 1.05 * s)
                    )
                } else if rig.eyeArcCurvature > 0 {
                    // Joy Crescent (`⌒ ⌒`)
                    arc.move(to: CGPoint(x: cx - halfW, y: cy + 1.30 * s))
                    arc.addQuadCurve(
                        to: CGPoint(x: cx + halfW, y: cy + 1.30 * s),
                        control: CGPoint(x: cx, y: cy - 2.75 * s)
                    )
                } else {
                    // Savor Satisfied Smile (`◡ ◡`)
                    arc.move(to: CGPoint(x: cx - halfW, y: cy - 0.65 * s))
                    arc.addQuadCurve(
                        to: CGPoint(x: cx + halfW, y: cy - 0.65 * s),
                        control: CGPoint(x: cx, y: cy + 2.85 * s)
                    )
                }
                layer.stroke(
                    arc,
                    with: .linearGradient(
                        Gradient(colors: [Self.burnishedGold, Self.champagneGold]),
                        startPoint: CGPoint(x: cx - halfW, y: cy - 1.8 * s),
                        endPoint: CGPoint(x: cx + halfW, y: cy + 1.8 * s)
                    ),
                    style: StrokeStyle(lineWidth: 1.85 * s, lineCap: .round)
                )
                continue
            }

            // Case D: Luminous Open Molten-Gold / Cinnabar Eye (`calm`, `fiery`, `curious`, `sentinel`, `backflip`, right eye of `wink`)
            let pupilScale = rig.pupilScale
            let ew = 4.15 * s * pupilScale * xPerspective
            let eh = 5.15 * s * pupilScale
            let eyeRect = CGRect(x: cx - ew * 0.5, y: cy - eh * 0.5, width: ew, height: eh)
            let primaryEye = rig.cinnabarCore > 0.6
                ? Self.cinnabarCore
                : (expression == .fiery ? Self.moltenAmber : Self.burnishedGold)
            let highlightEye = rig.cinnabarCore > 0.6 ? Self.moltenAmber : Self.champagneGold

            // Subtle warm eye socket glow
            let glowRect = eyeRect.insetBy(dx: -1.1 * s, dy: -1.1 * s)
            layer.fill(
                Path(ellipseIn: glowRect),
                with: .radialGradient(
                    Gradient(colors: [primaryEye.opacity(0.32), .clear]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: 0.4 * s,
                    endRadius: max(ew, eh) * 0.72
                )
            )

            layer.fill(
                Path(roundedRect: eyeRect, cornerRadius: min(ew, eh) * 0.48),
                with: .linearGradient(
                    Gradient(colors: [highlightEye, primaryEye]),
                    startPoint: CGPoint(x: cx, y: eyeRect.minY),
                    endPoint: CGPoint(x: cx, y: eyeRect.maxY)
                )
            )

            if rig.pupilSlitRatio < 0.75 {
                // Sharp vertical fiery / sentinel core slit
                let slitW = max(1.0 * s, ew * rig.pupilSlitRatio * 0.56)
                let slitH = eh * 0.72
                let slitRect = CGRect(x: cx - slitW * 0.5, y: cy - slitH * 0.5, width: slitW, height: slitH)
                layer.fill(
                    Path(ellipseIn: slitRect),
                    with: .color(rig.cinnabarCore > 0.6 ? Self.champagneGold : Self.obsidianVoid.opacity(0.84))
                )
            } else {
                // Crisp upper-left champagne specular catchlight
                let dot = 1.38 * s
                let catchRect = CGRect(x: cx - ew * 0.22, y: cy - eh * 0.27, width: dot * xPerspective, height: dot)
                layer.fill(Path(ellipseIn: catchRect), with: .color(Color.white.opacity(0.95)))
            }

            // Heroic / Sentinel slanted golden brow (`\ /`)
            if abs(rig.browSlantDegrees) >= 9 {
                let slant = sin(rig.browSlantDegrees * .pi / 180.0) * 2.5 * s
                var brow = Path()
                brow.move(to: CGPoint(x: cx - side * 2.8 * s, y: eyeRect.minY - 0.35 * s + slant * 0.5))
                brow.addLine(to: CGPoint(x: cx + side * 2.5 * s, y: eyeRect.minY - 1.55 * s - slant * 0.5))
                layer.stroke(
                    brow,
                    with: .color(highlightEye.opacity(0.94)),
                    style: StrokeStyle(lineWidth: 1.35 * s, lineCap: .round)
                )
            }
        }
    }

    private func drawCelebrationSparks(in layer: inout GraphicsContext, s: CGFloat) {
        for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
            let sx = side * 15.6 * s
            let sy = -5.8 * s
            var star = Path()
            star.move(to: CGPoint(x: sx - 1.7 * s, y: sy))
            star.addLine(to: CGPoint(x: sx + 1.7 * s, y: sy))
            star.move(to: CGPoint(x: sx, y: sy - 1.7 * s))
            star.addLine(to: CGPoint(x: sx, y: sy + 1.7 * s))
            layer.stroke(star, with: .color(Self.champagneGold.opacity(0.92)), style: StrokeStyle(lineWidth: 1.05 * s, lineCap: .round))
        }
    }
}

// MARK: - 120 Hz Flying Champagne-Gold Copy Bead Arc (`飞金入眼`, Zero Polling Timers)

private struct FlyingCopyBeadArcCanvas: View, Animatable {
    var progress: Double
    let origin: CGPoint
    let destination: CGPoint

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private static let champagne = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    private static let burnished = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)

    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, _ in
            guard progress > 0.01 && progress < 0.99 else { return }
            let t = CGFloat(progress)
            let control = CGPoint(
                x: (origin.x + destination.x) * 0.5 - 24,
                y: min(origin.y, destination.y) - 22
            )
            func point(at u: CGFloat) -> CGPoint {
                let inv = 1.0 - u
                return CGPoint(
                    x: inv * inv * origin.x + 2 * inv * u * control.x + u * u * destination.x,
                    y: inv * inv * origin.y + 2 * inv * u * control.y + u * u * destination.y
                )
            }

            let tailStart = max(0, t - 0.24)
            var trail = Path()
            let segments = 10
            for i in 0...segments {
                let u = tailStart + (t - tailStart) * (CGFloat(i) / CGFloat(segments))
                let pt = point(at: u)
                if i == 0 { trail.move(to: pt) } else { trail.addLine(to: pt) }
            }
            let fade = Double(sin(.pi * min(1.0, t)))
            ctx.stroke(
                trail,
                with: .linearGradient(
                    Gradient(colors: [.clear, Self.burnished.opacity(0.55 * fade), Self.champagne.opacity(0.95 * fade)]),
                    startPoint: point(at: tailStart),
                    endPoint: point(at: t)
                ),
                style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
            )

            let head = point(at: t)
            let glowR: CGFloat = 7.5
            ctx.fill(
                Path(ellipseIn: CGRect(x: head.x - glowR, y: head.y - glowR, width: glowR * 2, height: glowR * 2)),
                with: .radialGradient(
                    Gradient(colors: [Self.champagne.opacity(0.92 * fade), Self.burnished.opacity(0.32 * fade), .clear]),
                    center: head,
                    startRadius: 0.5,
                    endRadius: glowR
                )
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: head.x - 2.4, y: head.y - 2.4, width: 4.8, height: 4.8)),
                with: .color(Color.white.opacity(0.96 * fade))
            )
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Diegetic Ruyi Golden Lip, Somersault Cloud & Flying Gold Bead Shell Overlay (`ADR-029`, `ADR-030`)

struct IslandWukongStageOverlay: View {
    let host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let layout: IslandLayout
    let liveIslandRect: CGRect
    let state: IslandDisplayState
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let reduceTransparency: Bool

    @State private var copyBeadProgress: Double = 1.0

    private static let warmGold = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)
    private static let brightGold = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    private static let antiqueBronze = Color(red: 158.0 / 255.0, green: 123.0 / 255.0, blue: 59.0 / 255.0)
    private static let cinnabarWarn = Color(red: 224.0 / 255.0, green: 86.0 / 255.0, blue: 59.0 / 255.0)

    private var shellState: WukongShellState {
        switch state {
        case .dormant: .dormant
        case .awake: .awake
        case .compact: .compact
        case .expanded: .expanded
        case .result: .result
        case .error: .error
        }
    }

    private var isMediaPlaying: Bool {
        guard !host.mistEnabled, let wing = host.activeWidgetLiveWing else { return false }
        return wing.widgetID.localizedCaseInsensitiveContains("media")
    }

    private var projection: WukongStageProjection {
        let hasQuery = !host.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return WukongStateProjector.project(
            state: shellState,
            isDetachedCapsule: layout.mode == .detachedCapsule,
            companionMode: host.islandPreferences.companionMode,
            isDragMagnetActive: host.context.isDragMagnetActive,
            activeTasks: host.previewTaskBeamActive ? max(1, host.context.activeTasks) : host.context.activeTasks,
            mistEnabled: host.mistEnabled,
            isWeftVisible: host.isWeftVisible,
            rakeLockTarget: motion.wukongRakeLockTargetInPanel,
            isMediaPlaying: isMediaPlaying,
            searchRowIndex: hasQuery ? host.searchSelection : nil,
            searchRowCount: hasQuery ? host.searchHits.count : 0,
            overrideTemperament: motion.wukongOverrideTemperament
        )
    }

    /// Computes the Top-Left Collar `金箍火眼` Visor center in `IslandPanel` canvas coordinates
    /// for 3D Rodrigues spherical cursor tracking and the Flying Gold Copy Bead arc.
    static func wukongHeadCenter(liveIslandRect: CGRect, layout: IslandLayout, state: IslandDisplayState) -> CGPoint {
        if let external = layout.externalCompanionRect {
            return CGPoint(x: external.midX, y: external.midY)
        }
        let hasWing = (layout.cameraExclusionRect.map { liveIslandRect.minX < $0.minX - 4 }) ?? true
        if let pill = layout.wukongCollarPillRect(showsWukong: true, hasDormantCollar: hasWing) {
            let deltaX = liveIslandRect.minX - layout.islandRect.minX
            return CGPoint(x: pill.midX + deltaX, y: pill.midY)
        }
        let exclusionLeft = layout.cameraExclusionRect?.minX ?? liveIslandRect.midX
        let x = state == .dormant ? min(liveIslandRect.minX + 24, exclusionLeft - 18) : (liveIslandRect.minX + 34)
        let y = layout.mode == .notchFused
            ? (liveIslandRect.minY + max(16, layout.safeAreaTop * 0.5))
            : (liveIslandRect.minY + (state == .expanded ? 22 : min(18, liveIslandRect.height * 0.5)))
        return CGPoint(x: max(20, x), y: y)
    }

    var body: some View {
        let proj = projection
        if proj.companionMode == .classic {
            EmptyView()
        } else {
            let audioActive = !reduceMotion
                && proj.propForm == .audioWaveString
                && (state != .dormant || host.livePreviewMode != .off)
            let shouldTick = !reduceMotion
                && host.liveMonitoringEnabled
                && (motion.needsWukongVSyncTick || audioActive)
            let visorCenter = Self.wukongHeadCenter(liveIslandRect: liveIslandRect, layout: layout, state: state)
            let beadOriginInPanel = CGPoint(
                x: liveIslandRect.minX + motion.copyGoldBeadOrigin.x,
                y: liveIslandRect.minY + motion.copyGoldBeadOrigin.y
            )

            ZStack(alignment: .topLeading) {
                WukongVSyncDriver(isRunning: shouldTick) { dt in
                    motion.stepWukongPhysics(dt: dt, isAudioWaveActive: audioActive)
                }
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)

                Canvas(rendersAsynchronously: false) { ctx, _ in
                    if proj.showsSomersaultCloud {
                        drawSomersaultCloud(in: &ctx, rect: liveIslandRect)
                    }

                    if proj.companionMode.usesRuyiStaffProps {
                        drawRuyiSpine(in: &ctx, form: proj.propForm, rect: liveIslandRect)
                    }

                    if proj.hairCloneCount > 0 && state != .dormant {
                        drawHairCloneSparks(in: &ctx, count: proj.hairCloneCount, visorCenter: visorCenter)
                    }
                }
                .frame(width: layout.panelFrame.width, height: layout.panelFrame.height)
                .allowsHitTesting(false)

                if !reduceMotion && copyBeadProgress < 0.99 {
                    FlyingCopyBeadArcCanvas(
                        progress: copyBeadProgress,
                        origin: beadOriginInPanel,
                        destination: visorCenter
                    )
                    .frame(width: layout.panelFrame.width, height: layout.panelFrame.height)
                }
            }
            .onChange(of: motion.copyGoldBeadToken) { _, _ in
                guard !reduceMotion else { return }
                copyBeadProgress = 0.0
                withAnimation(JadeMotion.resolve(.smooth(duration: 0.42), reduceMotion: reduceMotion)) {
                    copyBeadProgress = 1.0
                }
            }
        }
    }

    // MARK: - Layer A: Notchless Somersault Cloud (`筋斗云托底`)

    private func drawSomersaultCloud(in ctx: inout GraphicsContext, rect: CGRect) {
        let baseY = rect.maxY - 1.2
        let midX = rect.midX
        let span = min(124, max(60, rect.width * 0.42))

        var cloud = Path()
        cloud.addEllipse(in: CGRect(x: midX - span * 0.5, y: baseY - 4.2, width: span * 0.36, height: 7.5))
        cloud.addEllipse(in: CGRect(x: midX - span * 0.24, y: baseY - 5.5, width: span * 0.48, height: 9.5))
        cloud.addEllipse(in: CGRect(x: midX + span * 0.14, y: baseY - 4.2, width: span * 0.36, height: 7.5))

        let fillOpacity = reduceTransparency ? 0.72 : 0.24
        ctx.fill(
            cloud,
            with: .linearGradient(
                Gradient(colors: [Self.brightGold.opacity(fillOpacity), Self.warmGold.opacity(fillOpacity * 0.65)]),
                startPoint: CGPoint(x: midX, y: baseY - 5),
                endPoint: CGPoint(x: midX, y: baseY + 5)
            )
        )
    }

    // MARK: - Layer B: Conserved Ruyi Golden Lip & Fulcrum (`如意金箍棒 · 单棒守恒`)

    private func drawRuyiSpine(in ctx: inout GraphicsContext, form: RuyiPropForm, rect: CGRect) {
        switch form {
        case .nineToothedRake, .goldenWeftBeam:
            return

        case .dormantNeedle:
            let y = rect.maxY - 1.1
            let halfSpan = min(28, rect.width * 0.22)
            drawRuyiRod(
                in: &ctx,
                from: CGPoint(x: rect.midX - halfSpan, y: y),
                to: CGPoint(x: rect.midX + halfSpan, y: y),
                thickness: 1.15,
                ferruleSize: 2.0,
                opacity: 0.54
            )

        case .awakeShimmer:
            let y = rect.maxY - 1.4
            let inset: CGFloat = min(24, rect.width * 0.14)
            drawRuyiRod(
                in: &ctx,
                from: CGPoint(x: rect.minX + inset, y: y),
                to: CGPoint(x: rect.maxX - inset, y: y),
                thickness: 1.75,
                ferruleSize: 3.0,
                opacity: 0.88
            )

        case .expandedFrame, .searchRing:
            // Minimalist bottom champagne-gold Ruyi lip (zero clutter inside inner Bento stage).
            let y = rect.maxY - 1.4
            let halfSpan = min(56, rect.width * 0.18)
            drawRuyiRod(
                in: &ctx,
                from: CGPoint(x: rect.midX - halfSpan, y: y),
                to: CGPoint(x: rect.midX + halfSpan, y: y),
                thickness: 1.5,
                ferruleSize: 2.6,
                opacity: 0.76
            )

        case .fulcrumRake:
            let splitX = rect.minX + 14 + max(120, rect.width - 36) * 0.60 + 4
            let topY = rect.minY + (layout.mode == .notchFused ? max(28, layout.safeAreaTop) + 8 : 12)
            let bottomY = min(rect.maxY - 14, topY + 54)
            let tilt: CGFloat = switch host.context.hoveredDropZone {
            case .desk: -0.12
            case .weft: 0.14
            default: 0
            }
            ctx.drawLayer { layer in
                layer.translateBy(x: splitX, y: (topY + bottomY) * 0.5)
                layer.rotate(by: .radians(Double(tilt)))
                let halfH = (bottomY - topY) * 0.5
                drawRuyiRod(
                    in: &layer,
                    from: CGPoint(x: 0, y: -halfH + 6),
                    to: CGPoint(x: 0, y: halfH),
                    thickness: 2.0,
                    ferruleSize: 2.8,
                    opacity: 0.92
                )
                var beam = Path()
                beam.move(to: CGPoint(x: -10.5, y: -halfH + 6))
                beam.addQuadCurve(to: CGPoint(x: 10.5, y: -halfH + 6), control: CGPoint(x: 0, y: -halfH + 3.2))
                layer.stroke(beam, with: .color(Self.brightGold), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                for idx in 0..<9 {
                    let tx = -9.2 + CGFloat(idx) * 2.3
                    var tine = Path()
                    tine.move(to: CGPoint(x: tx, y: -halfH + 5.4))
                    tine.addLine(to: CGPoint(x: tx, y: -halfH + 0.6))
                    layer.stroke(tine, with: .color(Self.warmGold), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                }
            }

        case .audioWaveString:
            let y = rect.maxY - 1.5
            let x0 = rect.midX - min(78, rect.width * 0.25)
            let x1 = rect.midX + min(78, rect.width * 0.25)
            guard x1 > x0 + 16 else { return }
            var wave = Path()
            let steps = 22
            for i in 0...steps {
                let f = CGFloat(i) / CGFloat(steps)
                let x = x0 + (x1 - x0) * f
                let env = sin(.pi * f)
                let amp: CGFloat = reduceMotion ? 1.1 : (2.2 * sin(f * .pi * 4.0 + motion.wukongAudioPhase))
                let py = y + amp * env
                if i == 0 { wave.move(to: CGPoint(x: x, y: py)) } else { wave.addLine(to: CGPoint(x: x, y: py)) }
            }
            ctx.stroke(
                wave,
                with: .linearGradient(
                    Gradient(colors: [Self.antiqueBronze, Self.brightGold, Self.warmGold, Self.antiqueBronze]),
                    startPoint: CGPoint(x: x0, y: y),
                    endPoint: CGPoint(x: x1, y: y)
                ),
                style: StrokeStyle(lineWidth: 1.55, lineCap: .round)
            )
            drawFerruleBead(in: &ctx, at: CGPoint(x: x0, y: y), radius: 2.2, vertical: false)
            drawFerruleBead(in: &ctx, at: CGPoint(x: x1, y: y), radius: 2.2, vertical: false)

        case .pillarBang:
            let px = rect.maxX - 18
            let topY = rect.minY + (layout.mode == .notchFused ? max(28, layout.safeAreaTop) + 8 : 10)
            let stemBottom = min(rect.maxY - 18, topY + 26)
            guard stemBottom > topY + 8 else { return }
            drawRuyiRod(
                in: &ctx,
                from: CGPoint(x: px, y: topY),
                to: CGPoint(x: px, y: stemBottom),
                thickness: 2.6,
                ferruleSize: 3.2,
                opacity: 0.94
            )
            let dotRect = CGRect(x: px - 2.2, y: stemBottom + 4.4, width: 4.4, height: 4.4)
            ctx.fill(Path(ellipseIn: dotRect), with: .color(Self.cinnabarWarn))
        }
    }

    private func drawRuyiRod(
        in ctx: inout GraphicsContext,
        from a: CGPoint,
        to b: CGPoint,
        thickness: CGFloat,
        ferruleSize: CGFloat,
        opacity: Double
    ) {
        var core = Path()
        core.move(to: a)
        core.addLine(to: b)
        ctx.stroke(
            core,
            with: .linearGradient(
                Gradient(colors: [
                    Self.antiqueBronze.opacity(opacity),
                    Self.warmGold.opacity(opacity),
                    Self.brightGold.opacity(opacity),
                    Self.warmGold.opacity(opacity),
                    Self.antiqueBronze.opacity(opacity)
                ]),
                startPoint: a,
                endPoint: b
            ),
            style: StrokeStyle(lineWidth: thickness, lineCap: .round)
        )
        let isVertical = abs(b.y - a.y) > abs(b.x - a.x)
        drawFerruleBead(in: &ctx, at: a, radius: ferruleSize * 0.5, vertical: !isVertical)
        drawFerruleBead(in: &ctx, at: b, radius: ferruleSize * 0.5, vertical: !isVertical)
    }

    private func drawFerruleBead(in ctx: inout GraphicsContext, at center: CGPoint, radius: CGFloat, vertical: Bool) {
        let w = vertical ? radius * 1.15 : radius * 2.0
        let h = vertical ? radius * 2.0 : radius * 1.15
        let rect = CGRect(x: center.x - w * 0.5, y: center.y - h * 0.5, width: w, height: h)
        ctx.fill(
            Path(roundedRect: rect, cornerRadius: min(w, h) * 0.45),
            with: .linearGradient(
                Gradient(colors: [Self.brightGold, Self.warmGold]),
                startPoint: CGPoint(x: rect.minX, y: rect.minY),
                endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
            )
        )
    }

    // MARK: - Layer C: Hair-Clone Gold Beads (`毫毛分身` Active Task Sparks)

    private func drawHairCloneSparks(in ctx: inout GraphicsContext, count: Int, visorCenter: CGPoint) {
        for idx in 0..<min(3, count) {
            let cx = visorCenter.x + 19 + CGFloat(idx) * 6.5
            let cy = visorCenter.y - 5 + CGFloat(idx % 2) * 2.0
            let glow = CGRect(x: cx - 3.4, y: cy - 3.4, width: 6.8, height: 6.8)
            ctx.fill(Path(ellipseIn: glow), with: .color(Self.warmGold.opacity(0.26)))
            let dot = CGRect(x: cx - 1.5, y: cy - 1.5, width: 3.0, height: 3.0)
            ctx.fill(Path(ellipseIn: dot), with: .color(Self.brightGold))
        }
    }
}

// MARK: - Unclipped Standalone Left-of-Notch Wukong & 120 Hz 360° Backflip Wing Vault (`ADR-030` V4.4)

/// Animatable 120 Hz somersault kinematics modifier driving Wukong's `-360°` backflip & downward screen-space
/// parabolic arc (`y > 0`, zero top-bezel clipping) from his standalone left-of-notch dormant perch into `leftWingRect`.
private struct WukongWingVaultTransformModifier: ViewModifier, Animatable {
    var progress: Double
    let direction: CGFloat

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let clamped = min(1.0, max(0.0, progress))
        let isActive = clamped > 0.002 && clamped < 0.998
        let arcSin = isActive ? sin(.pi * clamped) : 0.0
        let enteringWing = direction >= 0

        // Downward parabolic jump (`+y` into visible screen space below the top bezel `y = 0`) + athletic push-off whip.
        let jumpY: CGFloat = enteringWing ? CGFloat(14.5 * arcSin) : CGFloat(6.0 * arcSin)
        let whipX: CGFloat = (enteringWing && isActive) ? CGFloat(-6.0 * sin(2.0 * .pi * clamped)) : 0
        // Full `-360°` acrobatic backflip (`后空翻`) when vaulting into the left wing; subtle `+14°` hop tilt when returning.
        let rotationDeg: Double = isActive
            ? (enteringWing ? (-360.0 * clamped) : (14.0 * arcSin))
            : 0.0
        // Crisp tactile landing cushion in the final 22% of the backflip vault.
        let landingPhase = (enteringWing && clamped > 0.78 && clamped < 0.998)
            ? sin(.pi * (clamped - 0.78) / 0.22)
            : 0.0
        let scaleX: CGFloat = 1.0 + CGFloat(0.08 * landingPhase)
        let scaleY: CGFloat = 1.0 - CGFloat(0.07 * landingPhase)

        content
            .scaleEffect(x: scaleX, y: scaleY)
            .rotationEffect(.degrees(rotationDeg))
            .offset(x: whipX, y: jumpY)
    }
}

/// Luminous Champagne-Gold somersault ribbon trail (`筋斗金虹`) rendered behind Wukong strictly during the 0.48 s backflip vault (`0 FPS` at rest).
private struct WukongSomersaultRibbonArcCanvas: View, Animatable {
    var progress: Double
    let origin: CGPoint
    let destination: CGPoint

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private static let champagne = Color(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0)
    private static let burnished = Color(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0)

    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, _ in
            guard progress > 0.02 && progress < 0.97 else { return }
            let t = CGFloat(progress)
            let control = CGPoint(
                x: (origin.x + destination.x) * 0.5 - 8,
                y: max(origin.y, destination.y) + 27
            )
            func arcPoint(at u: CGFloat) -> CGPoint {
                let inv = 1.0 - u
                return CGPoint(
                    x: inv * inv * origin.x + 2 * inv * u * control.x + u * u * destination.x,
                    y: inv * inv * origin.y + 2 * inv * u * control.y + u * u * destination.y
                )
            }

            let tailStart = max(0, t - 0.38)
            var ribbon = Path()
            let steps = 12
            for idx in 0...steps {
                let u = tailStart + (t - tailStart) * (CGFloat(idx) / CGFloat(steps))
                let pt = arcPoint(at: u)
                if idx == 0 { ribbon.move(to: pt) } else { ribbon.addLine(to: pt) }
            }

            let envelope = Double(sin(.pi * min(1.0, t)))
            ctx.stroke(
                ribbon,
                with: .linearGradient(
                    Gradient(colors: [
                        .clear,
                        Self.burnished.opacity(0.45 * envelope),
                        Self.champagne.opacity(0.92 * envelope)
                    ]),
                    startPoint: arcPoint(at: tailStart),
                    endPoint: arcPoint(at: t)
                ),
                style: StrokeStyle(lineWidth: 2.1, lineCap: .round)
            )

            let spark = arcPoint(at: t)
            let glowR: CGFloat = 8.0
            ctx.fill(
                Path(ellipseIn: CGRect(x: spark.x - glowR, y: spark.y - glowR, width: glowR * 2, height: glowR * 2)),
                with: .radialGradient(
                    Gradient(colors: [
                        Self.champagne.opacity(0.55 * envelope),
                        Self.burnished.opacity(0.20 * envelope),
                        .clear
                    ]),
                    center: spark,
                    startRadius: 0.5,
                    endRadius: glowR
                )
            )
        }
        .allowsHitTesting(false)
    }
}

/// Single persistent, unclipped Wukong collar overlay mounted in `IslandAnimatedShellContainer`:
/// - Sits standalone `9 pt` to the left of the physical wingless notch in `.dormant` (`28 pt` menu-bar height).
/// - On hover (alongside Golden Weft unfurl), vaults across the notch boundary with a 360° backflip into the expanding left wing.
struct IslandFloatingWukongCollarOverlay: View {
    @Bindable var host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let layout: IslandLayout
    let liveIslandRect: CGRect
    let state: IslandDisplayState
    let showDormantCollar: Bool
    let reduceMotion: Bool

    @State private var vaultProgress: Double = 1.0
    @State private var vaultOrigin: CGPoint = .zero
    @State private var vaultTarget: CGPoint = .zero
    @State private var lastStableCenter: CGPoint?

    var body: some View {
        let showsWukong = host.islandPreferences.companionMode.showsWukongCharacter
            || host.isHoveringDormantIsland
            || host.context.pointerInside
        let hasSearchQuery = !host.queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let basePillRect = layout.wukongCollarPillRect(
            showsWukong: showsWukong,
            isDragMagnetActive: host.context.isDragMagnetActive,
            hasDormantCollar: showDormantCollar,
            hasExpandedSearchQuery: hasSearchQuery
        ) {
            let isExternal = layout.externalCompanionRect != nil
            let stretchShiftX = isExternal ? 0 : (liveIslandRect.minX - layout.islandRect.minX)
            let center = CGPoint(x: basePillRect.midX + stretchShiftX, y: basePillRect.midY)

            ZStack(alignment: .topLeading) {
                if !reduceMotion && motion.wukongWingVaultDirection > 0 && vaultProgress < 0.97 {
                    WukongSomersaultRibbonArcCanvas(
                        progress: vaultProgress,
                        origin: vaultOrigin,
                        destination: vaultTarget
                    )
                    .frame(width: layout.panelFrame.width, height: layout.panelFrame.height)
                }

                WukongGoldenVisorCollarPill(
                    host: host,
                    state: state,
                    isStandaloneExternal: isExternal,
                    reduceMotion: reduceMotion
                )
                .modifier(
                    WukongWingVaultTransformModifier(
                        progress: reduceMotion ? 1.0 : vaultProgress,
                        direction: motion.wukongWingVaultDirection
                    )
                )
                .position(x: center.x, y: center.y)
            }
            .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)
            .onAppear {
                lastStableCenter = center
            }
            .onChange(of: center) { oldValue, newValue in
                lastStableCenter = oldValue
                vaultTarget = newValue
            }
            .onChange(of: motion.wukongWingVaultToken) { _, _ in
                guard !reduceMotion else { return }
                let entering = motion.wukongWingVaultDirection >= 0
                vaultOrigin = lastStableCenter ?? CGPoint(
                    x: entering ? (center.x + 24) : (center.x - 24),
                    y: center.y
                )
                vaultTarget = center
                vaultProgress = 0.0
                let curve: Animation = entering
                    ? .timingCurve(0.20, 0.90, 0.32, 1.0, duration: 0.48)
                    : .timingCurve(0.25, 0.88, 0.36, 1.0, duration: 0.30)
                withAnimation(curve) {
                    vaultProgress = 1.0
                }
            }
        }
    }
}
