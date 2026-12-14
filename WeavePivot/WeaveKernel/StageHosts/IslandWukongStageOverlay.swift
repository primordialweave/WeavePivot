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
    private static let celadonEmerald = Color(red: 102.0 / 255.0, green: 214.0 / 255.0, blue: 164.0 / 255.0)
    private static let celadonSky = Color(red: 118.0 / 255.0, green: 204.0 / 255.0, blue: 242.0 / 255.0)
    private static let lavenderMoon = Color(red: 184.0 / 255.0, green: 152.0 / 255.0, blue: 242.0 / 255.0)
    private static let nephriteCrown = Color(red: 46.0 / 255.0, green: 42.0 / 255.0, blue: 37.0 / 255.0)
    private static let nephriteBody = Color(red: 23.0 / 255.0, green: 21.0 / 255.0, blue: 19.0 / 255.0)
    private static let obsidianVoid = Color(red: 9.0 / 255.0, green: 8.5 / 255.0, blue: 8.0 / 255.0)
    private static let maskWarmRecess = Color(red: 31.0 / 255.0, green: 25.0 / 255.0, blue: 18.0 / 255.0)

    var body: some View {
        let rig = expression.rigTarget
        let canvasW = 38.0 * unitScale
        let canvasH = 28.0 * unitScale
        // Observe only the high-frequency phase matching the active expression so idle/other states stay 0 fps.
        let groovePhase: CGFloat = (expression == .groove && !reduceMotion) ? motion.wukongAudioPhase : 0
        let livePhase: CGFloat = (expression.hasContinuousLiveAnimation && expression != .groove && !reduceMotion) ? motion.wukongLivePhase : 0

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
            let liveBobY: CGFloat = if !reduceMotion {
                switch expression {
                case .groove: sin(groovePhase * 1.4) * 0.9 * s
                case .focusClock: sin(livePhase * 0.9) * 0.45 * s
                case .acoustic: -abs(sin(livePhase * 1.8)) * 0.55 * s
                case .downloadFlow: sin(livePhase * 1.7) * 0.55 * s
                case .charging: -abs(sin(livePhase * 1.5)) * 0.65 * s
                case .lowBattery: abs(sin(livePhase * 0.85)) * 0.85 * s
                case .headsetConnect: -abs(sin(livePhase * 2.0)) * 0.72 * s
                case .networkPulse: sin(livePhase * 1.4) * 0.48 * s
                case .networkOffline: abs(sin(livePhase * 1.2)) * 0.45 * s
                case .displayLink: -abs(sin(livePhase * 1.6)) * 0.52 * s
                case .focusQuiet: sin(livePhase * 0.75) * 0.55 * s
                case .inputSwitch: -abs(sin(livePhase * 2.2)) * 0.50 * s
                case .externalDrive: -abs(sin(livePhase * 1.7)) * 0.58 * s
                case .agentWorking: sin(livePhase * 1.5) * 0.52 * s
                case .agentAttention: -abs(sin(livePhase * 2.4)) * 0.78 * s
                case .sunBright: -abs(sin(livePhase * 1.7)) * 0.62 * s
                case .keyGlow: sin(livePhase * 1.6) * 0.46 * s
                default: 0
                }
            } else {
                0
            }
            let liveSwayRad: Double = if !reduceMotion {
                switch expression {
                case .groove: Double(sin(groovePhase * 0.7)) * 0.085
                case .focusClock: Double(sin(livePhase * 0.75)) * 0.035
                case .acoustic: Double(sin(livePhase * 1.8)) * 0.06
                case .acousticMuted: Double(sin(livePhase * 1.6)) * 0.085
                case .lowBattery: Double(sin(livePhase * 0.85)) * 0.075
                case .headsetConnect: Double(sin(livePhase * 1.3)) * 0.075
                case .networkPulse: Double(sin(livePhase * 1.1)) * 0.045
                case .networkOffline: Double(sin(livePhase * 1.5)) * 0.095
                case .displayLink: Double(sin(livePhase * 1.2)) * 0.04
                case .focusQuiet: Double(sin(livePhase * 0.65)) * 0.045
                case .inputSwitch: Double(sin(livePhase * 2.1)) * 0.07
                case .externalDrive: Double(sin(livePhase * 1.3)) * 0.05
                case .agentWorking: Double(sin(livePhase * 1.4)) * 0.045
                case .agentAttention: Double(sin(livePhase * 2.0)) * 0.085
                case .sunBright: Double(sin(livePhase * 1.2)) * 0.045
                case .keyGlow: Double(sin(livePhase * 1.5)) * 0.055
                default: 0
                }
            } else {
                0
            }
            let totalTiltRad = Double(rig.filletTiltDegrees) * .pi / 180.0
                + Double(reduceMotion ? 0 : motion.wukongHeadTilt * 0.85)
                + liveSwayRad

            ctx.drawLayer { layer in
                layer.translateBy(x: midX + headShiftX * 0.62, y: midY + headShiftY * 0.52 + liveBobY)
                layer.rotate(by: .radians(totalTiltRad))
                layer.scaleBy(x: 1.0 + jelly, y: flipScaleY * (1.0 - jelly * 0.8))

                // 1. Ambient molten-gold / emerald / sky / cinnabar aura behind head
                if rig.coronaIntensity > 0.10 {
                    let auraColor: Color = switch expression {
                    case .charging: Self.celadonEmerald
                    case .downloadFlow, .headsetConnect, .networkPulse, .displayLink, .inputSwitch, .externalDrive: Self.celadonSky
                    case .focusQuiet, .agentWorking: Self.lavenderMoon
                    case .agentAttention, .sunBright, .keyGlow: Self.moltenAmber
                    default: rig.cinnabarCore > 0.5 ? Self.cinnabarCore : Self.burnishedGold
                    }
                    let auraBreath: Double = if !reduceMotion {
                        switch expression {
                        case .charging, .lowBattery, .sentinel, .networkOffline, .agentAttention, .sunBright:
                            0.78 + 0.28 * Double(sin(livePhase * 2.1))
                        case .downloadFlow, .acoustic, .headsetConnect, .networkPulse, .displayLink, .inputSwitch, .externalDrive, .agentWorking, .keyGlow:
                            0.84 + 0.20 * Double(sin(livePhase * 1.8))
                        case .focusQuiet:
                            0.76 + 0.22 * Double(sin(livePhase * 0.9))
                        default:
                            1.0
                        }
                    } else {
                        1.0
                    }
                    let auraRect = CGRect(x: -16.5 * s, y: -12.0 * s, width: 33.0 * s, height: 24.5 * s)
                    layer.fill(
                        Path(ellipseIn: auraRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                auraColor.opacity(Double(rig.coronaIntensity) * 0.34 * auraBreath),
                                Self.champagneGold.opacity(Double(rig.coronaIntensity) * 0.12 * auraBreath),
                                .clear
                            ]),
                            center: .zero,
                            startRadius: 2.0 * s,
                            endRadius: 16.5 * s
                        )
                    )
                }

                // 1b. Sculpted Golden Headband Arch behind cranium during `.groove`
                if expression == .groove {
                    drawGrooveHeadband(in: &layer, s: s)
                }

                // 2. Twin Sculpted Monkey Ears (`灵猴双耳`, reactive to `wukongEarBounce` + live expression rhythm)
                drawMonkeyEars(in: &layer, earBounce: earBounce, livePhase: livePhase, s: s)

                // 3. 3D Sculpted Hetian Ink-Nephrite Cranium & Heart-Shaped Facial Mask (`墨玉猴首 + 桃心面凹雕`)
                drawNephriteHeadAndMask(in: &layer, s: s)

                // 3b. Ink-Nephrite & Champagne-Gold Over-Ear Headphones (`墨玉鎏金耳罩`) during `.groove`
                //     or Sleek Sky-Gold Wireless Earbuds (`玉耳合鸣`) during `.headsetConnect`
                if expression == .groove {
                    drawGrooveEarcups(in: &layer, earBounce: earBounce, phase: groovePhase, s: s)
                } else if expression == .headsetConnect {
                    drawHeadsetWirelessEarbuds(in: &layer, earBounce: earBounce, phase: livePhase, s: s)
                }

                // 4. Enlarged Eleven-State Dual Fiery Eyes (`火眼金睛`) & Sculpted Micro-Mouth
                drawTenStateEyes(in: &layer, rig: rig, livePhase: livePhase, s: s)
                drawExpressiveMouth(in: &layer, s: s)

                // 5. 3D Burnished-Gold Tightening Fillet (`立体鎏金紧箍儿` + Inward Ruyi Cloud Scrolls)
                drawGoldenFillet(in: &layer, rig: rig, s: s)

                // 6. Celebratory Sparks, Musical Notes, or Zhiwei Live Activity Feature Props (`ADR-034`)
                switch expression {
                case .joy, .backflip:
                    drawCelebrationSparks(in: &layer, s: s)
                case .groove:
                    drawGrooveMusicalNotes(in: &layer, phase: groovePhase, s: s)
                case .focusClock:
                    drawFocusHourglassProp(in: &layer, phase: livePhase, s: s)
                case .acoustic:
                    drawAcousticWavesProp(in: &layer, phase: livePhase, s: s)
                case .acousticMuted:
                    drawAcousticMutedProp(in: &layer, phase: livePhase, s: s)
                case .downloadFlow:
                    drawDownloadStreamProp(in: &layer, phase: livePhase, s: s)
                case .charging:
                    drawChargingBoltProp(in: &layer, phase: livePhase, s: s)
                case .lowBattery:
                    drawLowBatteryAlertProp(in: &layer, phase: livePhase, s: s)
                case .headsetConnect:
                    drawHeadsetConnectProp(in: &layer, phase: livePhase, s: s)
                case .networkPulse:
                    drawNetworkPulseProp(in: &layer, phase: livePhase, s: s)
                case .networkOffline:
                    drawNetworkOfflineProp(in: &layer, phase: livePhase, s: s)
                case .displayLink:
                    drawDisplayLinkProp(in: &layer, phase: livePhase, s: s)
                case .focusQuiet:
                    drawFocusQuietProp(in: &layer, phase: livePhase, s: s)
                case .inputSwitch:
                    drawInputSwitchProp(in: &layer, phase: livePhase, s: s)
                case .externalDrive:
                    drawExternalDriveProp(in: &layer, phase: livePhase, s: s)
                case .agentWorking:
                    drawAgentWorkingProp(in: &layer, phase: livePhase, s: s)
                case .agentAttention:
                    drawAgentAttentionProp(in: &layer, phase: livePhase, s: s)
                case .sunBright:
                    drawSunBrightProp(in: &layer, phase: livePhase, s: s)
                case .keyGlow:
                    drawKeyGlowProp(in: &layer, phase: livePhase, s: s)
                default:
                    break
                }
            }
        }
        .frame(width: canvasW, height: canvasH)
    }

    private func drawMonkeyEars(in layer: inout GraphicsContext, earBounce: CGFloat, livePhase: CGFloat, s: CGFloat) {
        let parallax = (reduceMotion ? 0 : motion.wukongEyeX) * 0.65 * s
        let postureShift: CGFloat = switch expression {
        case .acoustic: -1.35 * s - (reduceMotion ? 0 : abs(sin(livePhase * 2.2)) * 0.85 * s)
        case .acousticMuted: 1.0 * s + (reduceMotion ? 0 : sin(livePhase * 1.6) * 0.4 * s)
        case .lowBattery: 1.45 * s + (reduceMotion ? 0 : abs(sin(livePhase * 0.85)) * 0.55 * s)
        case .charging: -0.9 * s - (reduceMotion ? 0 : abs(sin(livePhase * 2.4)) * 0.6 * s)
        case .headsetConnect: -0.75 * s - (reduceMotion ? 0 : abs(sin(livePhase * 2.0)) * 0.55 * s)
        case .networkPulse, .displayLink, .inputSwitch, .externalDrive: -0.85 * s - (reduceMotion ? 0 : abs(sin(livePhase * 1.6)) * 0.5 * s)
        case .agentWorking: -0.65 * s - (reduceMotion ? 0 : abs(sin(livePhase * 1.8)) * 0.45 * s)
        case .agentAttention: -1.45 * s - (reduceMotion ? 0 : abs(sin(livePhase * 2.5)) * 0.75 * s)
        case .sunBright: -1.15 * s - (reduceMotion ? 0 : abs(sin(livePhase * 1.9)) * 0.58 * s)
        case .keyGlow: -0.70 * s - (reduceMotion ? 0 : abs(sin(livePhase * 1.7)) * 0.42 * s)
        case .networkOffline: 0.75 * s + (reduceMotion ? 0 : sin(livePhase * 1.8) * 0.45 * s)
        case .focusQuiet: 0.55 * s + (reduceMotion ? 0 : sin(livePhase * 0.75) * 0.25 * s)
        default: 0
        }
        for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
            let ex = side * 12.9 * s - parallax * 0.45
            let ey = 0.8 * s - earBounce + postureShift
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

    private func drawTenStateEyes(in layer: inout GraphicsContext, rig: WukongMicroRigTarget, livePhase: CGFloat, s: CGFloat) {
        let exShift = (reduceMotion ? 0 : motion.wukongEyeX) * 3.0 * s
        let eyShift = (reduceMotion ? 0 : motion.wukongEyeY) * 1.9 * s
        let baseSpacing = 5.3 * s
        let foreshorten = reduceMotion ? 1.0 : motion.wukongEyeForeshortening

        for (idx, side) in [-1.0 as CGFloat, 1.0 as CGFloat].enumerated() {
            let isFarEye = (side * motion.wukongEyeX) > 0.08
            let xPerspective = isFarEye ? foreshorten : 1.0
            let cx = exShift + side * baseSpacing * (isFarEye ? (0.86 + 0.14 * foreshorten) : 1.0)
            let cy = 1.55 * s + eyShift

            // Case A: Left Chevron Wink (`> ●`)
            if idx == 0 && rig.leftChevronWink > 0.5 {
                var chevron = Path()
                chevron.move(to: CGPoint(x: cx - 2.6 * s, y: cy - 2.3 * s))
                chevron.addLine(to: CGPoint(x: cx + 2.2 * s, y: cy))
                chevron.addLine(to: CGPoint(x: cx - 2.6 * s, y: cy + 2.3 * s))
                layer.stroke(
                    chevron,
                    with: .color(Self.champagneGold),
                    style: StrokeStyle(lineWidth: 2.05 * s, lineCap: .round, lineJoin: .round)
                )
                continue
            }

            // Case B: Dizzy Counter-Rotating Golden Spiral (`@ @`)
            if expression == .dizzy {
                var swirl = Path()
                let spinDir: CGFloat = idx == 0 ? 1.0 : -1.0
                let phase = (reduceMotion ? 0 : motion.wukongDizzyPhase) * spinDir
                for step in 0...16 {
                    let t = CGFloat(step) / 16.0
                    let rad = (0.55 + 2.75 * t) * s
                    let theta = phase + t * .pi * 2.9 * spinDir
                    let pt = CGPoint(x: cx + cos(theta) * rad * xPerspective, y: cy + sin(theta) * rad)
                    if step == 0 { swirl.move(to: pt) } else { swirl.addLine(to: pt) }
                }
                layer.stroke(
                    swirl,
                    with: .color(Self.champagneGold),
                    style: StrokeStyle(lineWidth: 1.5 * s, lineCap: .round)
                )
                continue
            }

            // Case C: Backflip Four-Point Golden Star-Spark Eyes (`✦ ✦`)
            if expression == .backflip {
                var star = Path()
                let rx = 3.25 * s * xPerspective
                let ry = 3.45 * s
                let inner = 1.05 * s
                star.move(to: CGPoint(x: cx, y: cy - ry))
                star.addQuadCurve(to: CGPoint(x: cx + rx, y: cy), control: CGPoint(x: cx + inner, y: cy - inner))
                star.addQuadCurve(to: CGPoint(x: cx, y: cy + ry), control: CGPoint(x: cx + inner, y: cy + inner))
                star.addQuadCurve(to: CGPoint(x: cx - rx, y: cy), control: CGPoint(x: cx - inner, y: cy + inner))
                star.addQuadCurve(to: CGPoint(x: cx, y: cy - ry), control: CGPoint(x: cx - inner, y: cy - inner))
                star.closeSubpath()
                layer.fill(
                    star,
                    with: .radialGradient(
                        Gradient(colors: [Color.white, Self.champagneGold, Self.moltenAmber]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: 0.3 * s,
                        endRadius: 3.5 * s
                    )
                )
                continue
            }

            // Case D0: Acoustic Muted (`– –`) — Calm hushed closed horizontal bars
            if expression == .acousticMuted {
                let barW = 4.4 * s * xPerspective
                var slit = Path()
                slit.move(to: CGPoint(x: cx - barW * 0.5, y: cy + 0.2 * s))
                slit.addLine(to: CGPoint(x: cx + barW * 0.5, y: cy + 0.2 * s))
                layer.stroke(
                    slit,
                    with: .color(Self.burnishedGold.opacity(0.84)),
                    style: StrokeStyle(lineWidth: 1.7 * s, lineCap: .round)
                )
                continue
            }

            // Case D1: Low Battery (`◒ ◒`) — Heavy drooping lids with dim breathing cinnabar-amber core
            if expression == .lowBattery {
                let lidBreath: CGFloat = reduceMotion ? 0 : CGFloat(0.45 * sin(livePhase * 0.85)) * s
                let ew = 4.2 * s * xPerspective
                let eh = max(1.4 * s, 2.6 * s - lidBreath * 0.5)
                let eyeRect = CGRect(x: cx - ew * 0.5, y: cy - 0.1 * s + lidBreath * 0.5, width: ew, height: eh)
                layer.fill(
                    Path(roundedRect: eyeRect, cornerRadius: eh * 0.48),
                    with: .linearGradient(
                        Gradient(colors: [Self.moltenAmber.opacity(0.85), Self.cinnabarCore.opacity(0.90)]),
                        startPoint: CGPoint(x: cx, y: eyeRect.minY),
                        endPoint: CGPoint(x: cx, y: eyeRect.maxY)
                    )
                )
                var heavyLid = Path()
                heavyLid.move(to: CGPoint(x: cx - ew * 0.58, y: eyeRect.minY - 0.25 * s))
                heavyLid.addLine(to: CGPoint(x: cx + ew * 0.58, y: eyeRect.minY + side * 0.35 * s))
                layer.stroke(
                    heavyLid,
                    with: .color(Self.antiqueBronze.opacity(0.95)),
                    style: StrokeStyle(lineWidth: 1.45 * s, lineCap: .round)
                )
                continue
            }

            // Case D: Joy (`⌒ ⌒`), Savor (`◡ ◡`), or Doze (`︶ ︶`) Closed/Arcing Lids
            if rig.upperLidClosure > 0.65 {
                var arc = Path()
                let halfW = 3.05 * s * xPerspective
                if abs(rig.eyeArcCurvature) < 0.42 {
                    // Serene Doze (`︶ ︶`)
                    arc.move(to: CGPoint(x: cx - halfW, y: cy + 0.1 * s))
                    arc.addQuadCurve(
                        to: CGPoint(x: cx + halfW, y: cy + 0.1 * s),
                        control: CGPoint(x: cx, y: cy + 1.55 * s)
                    )
                } else if rig.eyeArcCurvature > 0 {
                    // Joy Crescent (`⌒ ⌒`)
                    arc.move(to: CGPoint(x: cx - halfW, y: cy + 1.45 * s))
                    arc.addQuadCurve(
                        to: CGPoint(x: cx + halfW, y: cy + 1.45 * s),
                        control: CGPoint(x: cx, y: cy - 3.15 * s)
                    )
                } else {
                    // Savor Satisfied Smile (`◡ ◡`)
                    arc.move(to: CGPoint(x: cx - halfW, y: cy - 0.85 * s))
                    arc.addQuadCurve(
                        to: CGPoint(x: cx + halfW, y: cy - 0.85 * s),
                        control: CGPoint(x: cx, y: cy + 3.15 * s)
                    )
                }
                layer.stroke(
                    arc,
                    with: .linearGradient(
                        Gradient(colors: abs(rig.eyeArcCurvature) < 0.42
                            ? [Self.antiqueBronze.opacity(0.88), Self.burnishedGold.opacity(0.84)]
                            : [Self.burnishedGold, Self.champagneGold]),
                        startPoint: CGPoint(x: cx - halfW, y: cy - 1.8 * s),
                        endPoint: CGPoint(x: cx + halfW, y: cy + 1.8 * s)
                    ),
                    style: StrokeStyle(lineWidth: abs(rig.eyeArcCurvature) < 0.42 ? 1.7 * s : 2.15 * s, lineCap: .round)
                )
                if expression == .savor || expression == .joy || expression == .groove || expression == .headsetConnect {
                    let blushRect = CGRect(x: cx - 1.75 * s, y: cy + 2.35 * s, width: 3.5 * s, height: 1.45 * s)
                    let blushAlpha: Double = expression == .savor ? 0.50 : (expression == .headsetConnect ? 0.40 : (expression == .groove ? 0.36 : 0.34))
                    let blushColor: Color = expression == .headsetConnect ? Self.celadonSky : Self.moltenAmber
                    layer.fill(
                        Path(ellipseIn: blushRect),
                        with: .color(blushColor.opacity(blushAlpha))
                    )
                }
                continue
            }

            // Case E: Sentinel Guard — Glowing Cinnabar-Red Narrowed Visor Bars (`▬ ▬`) + Scanning Shimmer
            if expression == .sentinel {
                let barW = 4.9 * s * xPerspective
                let barH = 2.1 * s
                let barRect = CGRect(x: cx - barW * 0.5, y: cy - barH * 0.5, width: barW, height: barH)
                let glowBreath: Double = reduceMotion ? 0.45 : (0.38 + 0.16 * Double(sin(livePhase * 2.1)))
                layer.fill(
                    Path(ellipseIn: barRect.insetBy(dx: -1.4 * s, dy: -1.2 * s)),
                    with: .radialGradient(
                        Gradient(colors: [Self.cinnabarCore.opacity(glowBreath), .clear]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: 0.3 * s,
                        endRadius: barW * 0.72
                    )
                )
                layer.fill(
                    Path(roundedRect: barRect, cornerRadius: barH * 0.48),
                    with: .linearGradient(
                        Gradient(colors: [Self.moltenAmber, Self.cinnabarCore]),
                        startPoint: CGPoint(x: cx, y: barRect.minY),
                        endPoint: CGPoint(x: cx, y: barRect.maxY)
                    )
                )
                if !reduceMotion {
                    let scanX = cx + sin(livePhase * 1.5) * barW * 0.34
                    let glintRect = CGRect(x: scanX - 0.65 * s, y: cy - barH * 0.36, width: 1.3 * s, height: barH * 0.72)
                    layer.fill(Path(ellipseIn: glintRect), with: .color(Self.champagneGold.opacity(0.90)))
                }
                var brow = Path()
                brow.move(to: CGPoint(x: cx - side * 2.9 * s, y: barRect.minY - 0.8 * s))
                brow.addLine(to: CGPoint(x: cx + side * 2.8 * s, y: barRect.minY - 1.45 * s))
                layer.stroke(brow, with: .color(Self.cinnabarCore.opacity(0.95)), style: StrokeStyle(lineWidth: 1.4 * s, lineCap: .round))
                continue
            }

            // Case F: Fiery Golden (`火眼金睛`) — Sharp Slanted Flame-Almond Eyes (`⟋ ⟍`) + Heroic V-Brows
            if expression == .fiery {
                var fieryEye = layer
                fieryEye.translateBy(x: cx, y: cy)
                fieryEye.rotate(by: .degrees(-side * 16.0))
                let fw = 5.4 * s * xPerspective
                let fh = 3.55 * s
                var almond = Path()
                almond.move(to: CGPoint(x: -fw * 0.5, y: 0))
                almond.addQuadCurve(to: CGPoint(x: fw * 0.5, y: 0), control: CGPoint(x: 0, y: -fh * 0.92))
                almond.addQuadCurve(to: CGPoint(x: -fw * 0.5, y: 0), control: CGPoint(x: 0, y: fh * 0.85))
                almond.closeSubpath()

                fieryEye.fill(
                    Path(ellipseIn: CGRect(x: -fw * 0.72, y: -fh * 0.78, width: fw * 1.44, height: fh * 1.56)),
                    with: .radialGradient(
                        Gradient(colors: [Self.moltenAmber.opacity(0.54), .clear]),
                        center: .zero,
                        startRadius: 0.4 * s,
                        endRadius: fw * 0.76
                    )
                )
                fieryEye.fill(
                    almond,
                    with: .linearGradient(
                        Gradient(colors: [Color.white, Self.champagneGold, Self.moltenAmber]),
                        startPoint: CGPoint(x: 0, y: -fh * 0.55),
                        endPoint: CGPoint(x: 0, y: fh * 0.55)
                    )
                )
                let slitRect = CGRect(x: -0.68 * s, y: -fh * 0.36, width: 1.36 * s, height: fh * 0.72)
                fieryEye.fill(Path(ellipseIn: slitRect), with: .color(Self.obsidianVoid.opacity(0.88)))

                var brow = Path()
                brow.move(to: CGPoint(x: cx - side * 3.1 * s, y: cy - 1.75 * s))
                brow.addLine(to: CGPoint(x: cx + side * 2.9 * s, y: cy - 3.35 * s))
                layer.stroke(
                    brow,
                    with: .color(Self.champagneGold.opacity(0.96)),
                    style: StrokeStyle(lineWidth: 1.55 * s, lineCap: .round)
                )
                continue
            }

            // Case G: Luminous Open Eyes (`calm`, `curious`, `focusClock`, `acoustic`, `downloadFlow`, `charging`, right eye of `wink`)
            let curiousScale: CGFloat = expression == .curious ? (idx == 0 ? 1.16 : 0.76) : 1.0
            let pupilScale = rig.pupilScale * curiousScale
            let ew = 4.05 * s * pupilScale * xPerspective
            let eh = (expression == .curious ? 4.45 : (expression == .focusClock ? 4.15 : 5.05)) * s * pupilScale
            let eyeRect = CGRect(x: cx - ew * 0.5, y: cy - eh * 0.5, width: ew, height: eh)
            let primaryEye: Color = switch expression {
            case .curious, .acoustic, .inputSwitch: Self.champagneGold
            case .charging: Self.celadonEmerald
            case .downloadFlow, .networkPulse, .displayLink, .externalDrive: Self.celadonSky
            case .agentWorking: Self.lavenderMoon
            case .agentAttention, .sunBright, .keyGlow: Self.moltenAmber
            case .networkOffline: Self.cinnabarCore
            default: Self.burnishedGold
            }
            let highlightEye: Color = expression == .networkOffline ? Self.moltenAmber : Self.champagneGold

            let scanShiftX: CGFloat = (expression == .networkOffline && !reduceMotion)
                ? sin(livePhase * 1.8) * 1.15 * s
                : 0
            let shiftedEyeRect = eyeRect.offsetBy(dx: scanShiftX, dy: 0)
            let glowRect = shiftedEyeRect.insetBy(dx: -1.1 * s, dy: -1.1 * s)
            layer.fill(
                Path(ellipseIn: glowRect),
                with: .radialGradient(
                    Gradient(colors: [primaryEye.opacity(0.32), .clear]),
                    center: CGPoint(x: cx + scanShiftX, y: cy),
                    startRadius: 0.4 * s,
                    endRadius: max(ew, eh) * 0.72
                )
            )

            layer.fill(
                Path(roundedRect: shiftedEyeRect, cornerRadius: min(ew, eh) * 0.48),
                with: .linearGradient(
                    Gradient(colors: [highlightEye, primaryEye]),
                    startPoint: CGPoint(x: cx + scanShiftX, y: shiftedEyeRect.minY),
                    endPoint: CGPoint(x: cx + scanShiftX, y: shiftedEyeRect.maxY)
                )
            )

            // Crisp upper-left specular catchlight (+ secondary star glint on `.curious` & `.displayLink`)
            let dot = (expression == .curious || expression == .displayLink ? 1.65 : 1.38) * s
            let catchRect = CGRect(x: cx + scanShiftX - ew * 0.22, y: cy - eh * 0.27, width: dot * xPerspective, height: dot)
            layer.fill(Path(ellipseIn: catchRect), with: .color(Color.white.opacity(0.96)))
            if expression == .displayLink || expression == .agentWorking || expression == .sunBright || expression == .keyGlow {
                let subDot = 0.96 * s
                let subRect = CGRect(x: cx + ew * 0.08, y: cy + eh * 0.14, width: subDot * xPerspective, height: subDot)
                layer.fill(Path(ellipseIn: subRect), with: .color(Self.champagneGold.opacity(0.92)))
            }
            if expression == .focusClock {
                // Composed determined chrono focus brows (`— —`)
                var brow = Path()
                brow.move(to: CGPoint(x: cx - 2.4 * s, y: eyeRect.minY - 1.15 * s))
                brow.addLine(to: CGPoint(x: cx + 2.4 * s, y: eyeRect.minY - 0.85 * s))
                layer.stroke(
                    brow,
                    with: .color(Self.champagneGold.opacity(0.92)),
                    style: StrokeStyle(lineWidth: 1.25 * s, lineCap: .round)
                )
            } else if expression == .networkOffline {
                // Worried searching angled brows (`/ \`)
                let side: CGFloat = idx == 0 ? -1 : 1
                var brow = Path()
                brow.move(to: CGPoint(x: cx - 2.3 * s, y: eyeRect.minY - (side < 0 ? 0.55 : 1.55) * s))
                brow.addLine(to: CGPoint(x: cx + 2.3 * s, y: eyeRect.minY - (side < 0 ? 1.55 : 0.55) * s))
                layer.stroke(
                    brow,
                    with: .color(Self.moltenAmber.opacity(0.92)),
                    style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round)
                )
            } else if expression == .curious || expression == .agentAttention {
                let subDot = 0.92 * s
                let subRect = CGRect(x: cx + ew * 0.08, y: cy + eh * 0.12, width: subDot * xPerspective, height: subDot)
                layer.fill(Path(ellipseIn: subRect), with: .color(Color.white.opacity(0.86)))

                // Distinct asymmetric curious raised brow (`⌒` high on left, flat on right)
                let lift: CGFloat = idx == 0 ? 1.85 * s : 0.45 * s
                var arch = Path()
                arch.move(to: CGPoint(x: cx - 2.55 * s, y: eyeRect.minY - lift))
                arch.addQuadCurve(
                    to: CGPoint(x: cx + 2.55 * s, y: eyeRect.minY - lift * 0.75),
                    control: CGPoint(x: cx, y: eyeRect.minY - lift - (idx == 0 ? 1.75 : 0.4) * s)
                )
                layer.stroke(
                    arch,
                    with: .color(Self.champagneGold.opacity(0.95)),
                    style: StrokeStyle(lineWidth: 1.3 * s, lineCap: .round)
                )
            }
        }
    }

    private func drawExpressiveMouth(in layer: inout GraphicsContext, s: CGFloat) {
        let mx = (reduceMotion ? 0 : motion.wukongEyeX) * 1.4 * s
        let my = 6.25 * s + (reduceMotion ? 0 : motion.wukongEyeY) * 0.6 * s
        switch expression {
        case .joy, .backflip:
            var grin = Path()
            grin.move(to: CGPoint(x: mx - 2.3 * s, y: my - 0.5 * s))
            grin.addQuadCurve(to: CGPoint(x: mx + 2.3 * s, y: my - 0.5 * s), control: CGPoint(x: mx, y: my + 2.1 * s))
            grin.closeSubpath()
            layer.fill(grin, with: .color(Self.champagneGold.opacity(0.92)))
        case .wink:
            var smirk = Path()
            smirk.move(to: CGPoint(x: mx - 1.6 * s, y: my + 0.35 * s))
            smirk.addQuadCurve(to: CGPoint(x: mx + 2.4 * s, y: my - 0.85 * s), control: CGPoint(x: mx + 0.6 * s, y: my + 0.9 * s))
            layer.stroke(smirk, with: .color(Self.champagneGold.opacity(0.90)), style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round))
        case .savor:
            var smile = Path()
            smile.move(to: CGPoint(x: mx - 2.1 * s, y: my - 0.25 * s))
            smile.addQuadCurve(to: CGPoint(x: mx + 2.1 * s, y: my - 0.25 * s), control: CGPoint(x: mx, y: my + 1.55 * s))
            layer.stroke(smile, with: .color(Self.champagneGold.opacity(0.92)), style: StrokeStyle(lineWidth: 1.25 * s, lineCap: .round))
        case .curious:
            let oRect = CGRect(x: mx - 1.05 * s, y: my - 0.95 * s, width: 2.1 * s, height: 2.1 * s)
            layer.stroke(Path(ellipseIn: oRect), with: .color(Self.champagneGold.opacity(0.88)), style: StrokeStyle(lineWidth: 1.05 * s))
        case .dizzy:
            var wave = Path()
            wave.move(to: CGPoint(x: mx - 2.1 * s, y: my + 0.1 * s))
            wave.addCurve(
                to: CGPoint(x: mx + 2.1 * s, y: my + 0.1 * s),
                control1: CGPoint(x: mx - 0.7 * s, y: my - 1.2 * s),
                control2: CGPoint(x: mx + 0.7 * s, y: my + 1.4 * s)
            )
            layer.stroke(wave, with: .color(Self.champagneGold.opacity(0.88)), style: StrokeStyle(lineWidth: 1.15 * s, lineCap: .round))
        case .fiery, .sentinel:
            var grim = Path()
            grim.move(to: CGPoint(x: mx - 2.0 * s, y: my + 0.4 * s))
            grim.addQuadCurve(to: CGPoint(x: mx + 2.0 * s, y: my + 0.4 * s), control: CGPoint(x: mx, y: my - 0.65 * s))
            layer.stroke(
                grim,
                with: .color((expression == .sentinel ? Self.cinnabarCore : Self.moltenAmber).opacity(0.88)),
                style: StrokeStyle(lineWidth: 1.15 * s, lineCap: .round)
            )
        case .calm, .focusClock:
            var calmLine = Path()
            calmLine.move(to: CGPoint(x: mx - 1.5 * s, y: my))
            calmLine.addQuadCurve(to: CGPoint(x: mx + 1.5 * s, y: my), control: CGPoint(x: mx, y: my + 0.75 * s))
            layer.stroke(calmLine, with: .color(Self.burnishedGold.opacity(0.76)), style: StrokeStyle(lineWidth: 0.95 * s, lineCap: .round))
        case .acoustic:
            let oRect = CGRect(x: mx - 0.95 * s, y: my - 0.75 * s, width: 1.9 * s, height: 1.7 * s)
            layer.stroke(Path(ellipseIn: oRect), with: .color(Self.champagneGold.opacity(0.88)), style: StrokeStyle(lineWidth: 1.0 * s))
        case .acousticMuted:
            var hush = Path()
            hush.move(to: CGPoint(x: mx - 1.35 * s, y: my + 0.1 * s))
            hush.addLine(to: CGPoint(x: mx + 1.35 * s, y: my + 0.1 * s))
            layer.stroke(hush, with: .color(Self.burnishedGold.opacity(0.70)), style: StrokeStyle(lineWidth: 0.95 * s, lineCap: .round))
        case .downloadFlow:
            var eager = Path()
            eager.move(to: CGPoint(x: mx - 1.85 * s, y: my - 0.15 * s))
            eager.addQuadCurve(to: CGPoint(x: mx + 1.85 * s, y: my - 0.15 * s), control: CGPoint(x: mx, y: my + 1.35 * s))
            layer.stroke(eager, with: .color(Self.celadonSky.opacity(0.90)), style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round))
        case .charging:
            var energized = Path()
            energized.move(to: CGPoint(x: mx - 2.1 * s, y: my - 0.35 * s))
            energized.addQuadCurve(to: CGPoint(x: mx + 2.1 * s, y: my - 0.35 * s), control: CGPoint(x: mx, y: my + 1.85 * s))
            layer.stroke(energized, with: .color(Self.celadonEmerald.opacity(0.95)), style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round))
        case .lowBattery:
            var weary = Path()
            weary.move(to: CGPoint(x: mx - 1.65 * s, y: my + 0.55 * s))
            weary.addQuadCurve(to: CGPoint(x: mx + 1.65 * s, y: my + 0.55 * s), control: CGPoint(x: mx, y: my - 0.55 * s))
            layer.stroke(weary, with: .color(Self.cinnabarCore.opacity(0.84)), style: StrokeStyle(lineWidth: 1.05 * s, lineCap: .round))
        case .headsetConnect, .displayLink, .externalDrive:
            var upbeat = Path()
            upbeat.move(to: CGPoint(x: mx - 2.1 * s, y: my - 0.35 * s))
            upbeat.addQuadCurve(to: CGPoint(x: mx + 2.1 * s, y: my - 0.35 * s), control: CGPoint(x: mx, y: my + 1.85 * s))
            layer.stroke(upbeat, with: .color(Self.celadonSky.opacity(0.94)), style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round))
        case .networkPulse, .inputSwitch:
            var connected = Path()
            connected.move(to: CGPoint(x: mx - 1.8 * s, y: my - 0.15 * s))
            connected.addQuadCurve(to: CGPoint(x: mx + 1.8 * s, y: my - 0.15 * s), control: CGPoint(x: mx, y: my + 1.25 * s))
            layer.stroke(connected, with: .color(Self.celadonSky.opacity(0.90)), style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round))
        case .agentWorking:
            var focusLine = Path()
            focusLine.move(to: CGPoint(x: mx - 1.65 * s, y: my + 0.05 * s))
            focusLine.addQuadCurve(to: CGPoint(x: mx + 1.65 * s, y: my + 0.05 * s), control: CGPoint(x: mx, y: my + 0.85 * s))
            layer.stroke(focusLine, with: .color(Self.lavenderMoon.opacity(0.92)), style: StrokeStyle(lineWidth: 1.05 * s, lineCap: .round))
        case .agentAttention:
            let oRect = CGRect(x: mx - 1.05 * s, y: my - 0.9 * s, width: 2.1 * s, height: 2.0 * s)
            layer.stroke(Path(ellipseIn: oRect), with: .color(Self.moltenAmber.opacity(0.94)), style: StrokeStyle(lineWidth: 1.1 * s))
        case .sunBright:
            var beaming = Path()
            beaming.move(to: CGPoint(x: mx - 2.0 * s, y: my - 0.25 * s))
            beaming.addQuadCurve(to: CGPoint(x: mx + 2.0 * s, y: my - 0.25 * s), control: CGPoint(x: mx, y: my + 1.65 * s))
            layer.stroke(beaming, with: .color(Self.champagneGold.opacity(0.95)), style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round))
        case .keyGlow:
            var glowSmile = Path()
            glowSmile.move(to: CGPoint(x: mx - 1.75 * s, y: my - 0.1 * s))
            glowSmile.addQuadCurve(to: CGPoint(x: mx + 1.75 * s, y: my - 0.1 * s), control: CGPoint(x: mx, y: my + 1.15 * s))
            layer.stroke(glowSmile, with: .color(Self.moltenAmber.opacity(0.92)), style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round))
        case .networkOffline:
            var wave = Path()
            wave.move(to: CGPoint(x: mx - 1.85 * s, y: my + 0.25 * s))
            wave.addCurve(
                to: CGPoint(x: mx + 1.85 * s, y: my + 0.25 * s),
                control1: CGPoint(x: mx - 0.6 * s, y: my - 0.85 * s),
                control2: CGPoint(x: mx + 0.6 * s, y: my + 1.05 * s)
            )
            layer.stroke(wave, with: .color(Self.cinnabarCore.opacity(0.88)), style: StrokeStyle(lineWidth: 1.1 * s, lineCap: .round))
        case .focusQuiet:
            var serene = Path()
            serene.move(to: CGPoint(x: mx - 1.45 * s, y: my + 0.05 * s))
            serene.addQuadCurve(to: CGPoint(x: mx + 1.45 * s, y: my + 0.05 * s), control: CGPoint(x: mx, y: my + 0.85 * s))
            layer.stroke(serene, with: .color(Self.lavenderMoon.opacity(0.86)), style: StrokeStyle(lineWidth: 1.0 * s, lineCap: .round))
        case .groove:
            // Relaxed melodic humming wave-smile (`~`)
            var hum = Path()
            hum.move(to: CGPoint(x: mx - 2.05 * s, y: my - 0.15 * s))
            hum.addCurve(
                to: CGPoint(x: mx + 2.05 * s, y: my - 0.45 * s),
                control1: CGPoint(x: mx - 0.55 * s, y: my + 1.55 * s),
                control2: CGPoint(x: mx + 0.75 * s, y: my + 0.95 * s)
            )
            layer.stroke(hum, with: .color(Self.champagneGold.opacity(0.92)), style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round))
        case .doze:
            break
        }
    }

    private func drawGrooveHeadband(in layer: inout GraphicsContext, s: CGFloat) {
        var band = Path()
        band.move(to: CGPoint(x: -13.2 * s, y: -2.0 * s))
        band.addCurve(
            to: CGPoint(x: 13.2 * s, y: -2.0 * s),
            control1: CGPoint(x: -11.5 * s, y: -14.8 * s),
            control2: CGPoint(x: 11.5 * s, y: -14.8 * s)
        )
        layer.stroke(
            band,
            with: .linearGradient(
                Gradient(colors: [Self.antiqueBronze, Self.champagneGold, Self.burnishedGold, Self.antiqueBronze]),
                startPoint: CGPoint(x: -13.2 * s, y: -12.0 * s),
                endPoint: CGPoint(x: 13.2 * s, y: -2.0 * s)
            ),
            style: StrokeStyle(lineWidth: 1.65 * s, lineCap: .round)
        )
    }

    private func drawGrooveEarcups(in layer: inout GraphicsContext, earBounce: CGFloat, phase: CGFloat, s: CGFloat) {
        let pulse: Double = reduceMotion ? 0.72 : (0.52 + 0.42 * Double(sin(phase * 1.8)))
        for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
            let ex = side * 13.3 * s
            let ey = 0.7 * s - earBounce
            // Sculpted obsidian-jade over-ear shell
            let cupRect = CGRect(x: ex - 2.65 * s, y: ey - 4.45 * s, width: 5.3 * s, height: 8.9 * s)
            let cupPath = Path(roundedRect: cupRect, cornerRadius: 2.6 * s)
            layer.fill(
                cupPath,
                with: .linearGradient(
                    Gradient(colors: [Self.nephriteCrown, Self.nephriteBody, Self.obsidianVoid]),
                    startPoint: CGPoint(x: ex - side * 2.0 * s, y: cupRect.minY),
                    endPoint: CGPoint(x: ex + side * 2.0 * s, y: cupRect.maxY)
                )
            )
            layer.stroke(
                cupPath,
                with: .linearGradient(
                    Gradient(colors: [Self.champagneGold, Self.burnishedGold, Self.antiqueBronze]),
                    startPoint: CGPoint(x: ex, y: cupRect.minY),
                    endPoint: CGPoint(x: ex, y: cupRect.maxY)
                ),
                style: StrokeStyle(lineWidth: 0.9 * s)
            )
            // Pulsing molten-amber acoustic strip on the outer cup face
            let barX = ex + side * 0.75 * s
            var acousticBar = Path()
            acousticBar.move(to: CGPoint(x: barX, y: ey - 2.1 * s))
            acousticBar.addLine(to: CGPoint(x: barX, y: ey + 2.1 * s))
            layer.stroke(
                acousticBar,
                with: .color(Self.moltenAmber.opacity(pulse)),
                style: StrokeStyle(lineWidth: 1.15 * s, lineCap: .round)
            )
        }
    }

    private func drawGrooveMusicalNotes(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let rightBob: CGFloat = reduceMotion ? 0 : sin(phase * 1.15) * 1.1 * s
        let leftBob: CGFloat = reduceMotion ? 0 : cos(phase * 1.05 + 0.6) * 0.95 * s

        // Upper-right luminous eighth note (`♪`)
        let rx = 15.1 * s
        let ry = -8.4 * s + rightBob
        let headRect = CGRect(x: rx - 1.35 * s, y: ry - 0.75 * s, width: 2.1 * s, height: 1.55 * s)
        layer.fill(Path(ellipseIn: headRect), with: .color(Self.champagneGold.opacity(0.95)))
        var stemAndFlag = Path()
        stemAndFlag.move(to: CGPoint(x: rx + 0.55 * s, y: ry - 0.1 * s))
        stemAndFlag.addLine(to: CGPoint(x: rx + 0.55 * s, y: ry - 4.2 * s))
        stemAndFlag.addQuadCurve(
            to: CGPoint(x: rx + 2.35 * s, y: ry - 2.35 * s),
            control: CGPoint(x: rx + 2.2 * s, y: ry - 3.9 * s)
        )
        layer.stroke(
            stemAndFlag,
            with: .color(Self.champagneGold.opacity(0.95)),
            style: StrokeStyle(lineWidth: 0.95 * s, lineCap: .round, lineJoin: .round)
        )

        // Upper-left beamed mini double note (`♫`)
        let lx = -15.6 * s
        let ly = -7.8 * s + leftBob
        let leftHead1 = CGRect(x: lx - 1.0 * s, y: ly - 0.55 * s, width: 1.65 * s, height: 1.25 * s)
        let leftHead2 = CGRect(x: lx + 1.45 * s, y: ly - 1.15 * s, width: 1.65 * s, height: 1.25 * s)
        layer.fill(Path(ellipseIn: leftHead1), with: .color(Self.burnishedGold.opacity(0.92)))
        layer.fill(Path(ellipseIn: leftHead2), with: .color(Self.champagneGold.opacity(0.92)))
        var beamed = Path()
        beamed.move(to: CGPoint(x: lx + 0.5 * s, y: ly - 0.1 * s))
        beamed.addLine(to: CGPoint(x: lx + 0.5 * s, y: ly - 3.2 * s))
        beamed.addLine(to: CGPoint(x: lx + 2.95 * s, y: ly - 3.8 * s))
        beamed.addLine(to: CGPoint(x: lx + 2.95 * s, y: ly - 0.7 * s))
        layer.stroke(
            beamed,
            with: .color(Self.champagneGold.opacity(0.90)),
            style: StrokeStyle(lineWidth: 0.85 * s, lineCap: .round, lineJoin: .round)
        )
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

    private func drawFocusHourglassProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let hx = 15.4 * s
        let hy = -6.8 * s
        let hw = 2.0 * s
        let hh = 2.6 * s
        let tiltRad = reduceMotion ? 0.0 : Double(sin(phase * 1.1)) * 0.11

        layer.drawLayer { glassLayer in
            glassLayer.translateBy(x: hx, y: hy)
            glassLayer.rotate(by: .radians(tiltRad))

            var glass = Path()
            glass.move(to: CGPoint(x: -hw, y: -hh))
            glass.addLine(to: CGPoint(x: hw, y: -hh))
            glass.addLine(to: CGPoint(x: -hw, y: hh))
            glass.addLine(to: CGPoint(x: hw, y: hh))
            glass.closeSubpath()
            glassLayer.stroke(
                glass,
                with: .color(Self.champagneGold.opacity(0.94)),
                style: StrokeStyle(lineWidth: 1.0 * s, lineCap: .round, lineJoin: .round)
            )

            // Pinch core glow + cascading golden sand grain looping top -> center -> bottom chamber
            let dotR = (reduceMotion ? 0.65 : (0.58 + 0.14 * abs(sin(phase * 2.2)))) * s
            glassLayer.fill(
                Path(ellipseIn: CGRect(x: -dotR, y: -dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(Self.moltenAmber.opacity(0.95))
            )
            if !reduceMotion {
                let sandProgress = (phase * 0.38).truncatingRemainder(dividingBy: 1.0)
                let grainY = (-hh * 0.7 + sandProgress * hh * 1.45)
                let grainRect = CGRect(x: -0.45 * s, y: grainY - 0.45 * s, width: 0.9 * s, height: 0.9 * s)
                glassLayer.fill(
                    Path(ellipseIn: grainRect),
                    with: .color(Self.champagneGold.opacity(Double(0.95 - 0.35 * sandProgress)))
                )
            }
        }
    }

    private func drawAcousticWavesProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        // Propagating golden acoustic arcs radiating continuously off Wukong's right ear (`顺风耳`)
        let origin = CGPoint(x: 14.2 * s, y: -1.4 * s)
        if reduceMotion {
            for (idx, radius) in [2.6 * s, 4.6 * s].enumerated() {
                var arc = Path()
                arc.addArc(center: origin, radius: radius, startAngle: .degrees(-44), endAngle: .degrees(38), clockwise: false)
                layer.stroke(
                    arc,
                    with: .color(idx == 0 ? Self.champagneGold.opacity(0.96) : Self.burnishedGold.opacity(0.76)),
                    style: StrokeStyle(lineWidth: (idx == 0 ? 1.15 : 0.95) * s, lineCap: .round)
                )
            }
            return
        }
        for idx in 0..<3 {
            let cycle = (phase * 0.44 + CGFloat(idx) / 3.0).truncatingRemainder(dividingBy: 1.0)
            let radius = (1.9 + 4.1 * cycle) * s
            let alpha = Double(sin(.pi * cycle)) * 0.95
            var arc = Path()
            arc.addArc(center: origin, radius: radius, startAngle: .degrees(-46), endAngle: .degrees(40), clockwise: false)
            layer.stroke(
                arc,
                with: .color((cycle < 0.45 ? Self.champagneGold : Self.burnishedGold).opacity(alpha)),
                style: StrokeStyle(lineWidth: max(0.75, 1.25 - 0.40 * cycle) * s, lineCap: .round)
            )
        }
    }

    private func drawAcousticMutedProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let cx = 15.5 * s
        let cy = -6.3 * s
        let scale: CGFloat = reduceMotion ? 1.0 : (0.90 + 0.14 * abs(sin(phase * 2.0)))
        let r = 1.85 * s * scale
        let alpha: Double = reduceMotion ? 0.95 : (0.70 + 0.28 * Double(abs(sin(phase * 2.0))))
        var cross = Path()
        cross.move(to: CGPoint(x: cx - r, y: cy - r))
        cross.addLine(to: CGPoint(x: cx + r, y: cy + r))
        cross.move(to: CGPoint(x: cx + r, y: cy - r))
        cross.addLine(to: CGPoint(x: cx - r, y: cy + r))
        layer.stroke(
            cross,
            with: .color(Self.cinnabarCore.opacity(alpha)),
            style: StrokeStyle(lineWidth: 1.35 * s, lineCap: .round)
        )
    }

    private func drawDownloadStreamProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let dx = 15.4 * s
        let bobY: CGFloat = reduceMotion ? 0 : sin(phase * 2.4) * 0.95 * s
        let dy = -6.8 * s + bobY

        // Cascading golden data droplets gliding cleanly into the downward stream arrow
        if !reduceMotion {
            for idx in 0..<2 {
                let frac = (phase * 0.55 + CGFloat(idx) * 0.5).truncatingRemainder(dividingBy: 1.0)
                let dropY = (-12.2 + 7.2 * frac) * s
                let alpha = Double(sin(.pi * frac))
                let dotRect = CGRect(x: dx - 0.70 * s, y: dropY - 0.70 * s, width: 1.40 * s, height: 1.40 * s)
                layer.fill(
                    Path(ellipseIn: dotRect),
                    with: .color((idx == 0 ? Self.champagneGold : Self.celadonSky).opacity(alpha))
                )
            }
        } else {
            let spark = CGRect(x: dx - 0.75 * s, y: dy - 4.2 * s, width: 1.5 * s, height: 1.5 * s)
            layer.fill(Path(ellipseIn: spark), with: .color(Self.champagneGold.opacity(0.92)))
        }

        var arrow = Path()
        arrow.move(to: CGPoint(x: dx, y: dy - 2.6 * s))
        arrow.addLine(to: CGPoint(x: dx, y: dy + 2.2 * s))
        arrow.move(to: CGPoint(x: dx - 1.9 * s, y: dy + 0.3 * s))
        arrow.addLine(to: CGPoint(x: dx, y: dy + 2.4 * s))
        arrow.addLine(to: CGPoint(x: dx + 1.9 * s, y: dy + 0.3 * s))
        layer.stroke(
            arrow,
            with: .color(Self.celadonSky.opacity(0.96)),
            style: StrokeStyle(lineWidth: 1.2 * s, lineCap: .round, lineJoin: .round)
        )
    }

    private func drawChargingBoltProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let bx = 15.3 * s
        let by = -6.8 * s
        let pulseScale: CGFloat = reduceMotion ? 1.0 : (0.94 + 0.14 * sin(phase * 3.4))
        let glowOpacity: Double = reduceMotion ? 0.25 : (0.28 + 0.24 * Double(sin(phase * 3.4)))

        layer.drawLayer { boltLayer in
            boltLayer.translateBy(x: bx, y: by)
            boltLayer.scaleBy(x: pulseScale, y: pulseScale)
            boltLayer.fill(
                Path(ellipseIn: CGRect(x: -3.2 * s, y: -3.6 * s, width: 6.4 * s, height: 7.2 * s)),
                with: .radialGradient(
                    Gradient(colors: [Self.celadonEmerald.opacity(glowOpacity), .clear]),
                    center: .zero,
                    startRadius: 0.4 * s,
                    endRadius: 3.6 * s
                )
            )
            var bolt = Path()
            bolt.move(to: CGPoint(x: 0.6 * s, y: -3.1 * s))
            bolt.addLine(to: CGPoint(x: -1.5 * s, y: 0.2 * s))
            bolt.addLine(to: CGPoint(x: 0.1 * s, y: 0.2 * s))
            bolt.addLine(to: CGPoint(x: -0.7 * s, y: 3.2 * s))
            bolt.addLine(to: CGPoint(x: 1.7 * s, y: -0.4 * s))
            bolt.addLine(to: CGPoint(x: 0.1 * s, y: -0.4 * s))
            bolt.closeSubpath()
            boltLayer.fill(
                bolt,
                with: .linearGradient(
                    Gradient(colors: [Self.champagneGold, Self.celadonEmerald]),
                    startPoint: CGPoint(x: 0, y: -3.1 * s),
                    endPoint: CGPoint(x: 0, y: 3.2 * s)
                )
            )
        }

        if !reduceMotion {
            for idx in 0..<2 {
                let frac = (phase * 0.62 + CGFloat(idx) * 0.5).truncatingRemainder(dividingBy: 1.0)
                let sy = (by + 2.5 * s) - frac * 6.5 * s
                let sx = bx + (idx == 0 ? 2.4 : -2.2) * s * sin(frac * .pi)
                let r = 0.58 * s
                layer.fill(
                    Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)),
                    with: .color(Self.champagneGold.opacity(Double(sin(.pi * frac)) * 0.90))
                )
            }
        }
    }

    private func drawLowBatteryAlertProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let ax = 15.5 * s
        let ay = -6.8 * s
        let heartbeat: Double = reduceMotion ? 0.96 : (0.48 + 0.52 * Double(abs(sin(phase * 1.9))))
        let haloAlpha: Double = reduceMotion ? 0.24 : (0.14 + 0.32 * Double(abs(sin(phase * 1.9))))

        layer.fill(
            Path(ellipseIn: CGRect(x: ax - 3.0 * s, y: ay - 3.6 * s, width: 6.0 * s, height: 7.2 * s)),
            with: .radialGradient(
                Gradient(colors: [Self.cinnabarCore.opacity(haloAlpha), .clear]),
                center: CGPoint(x: ax, y: ay),
                startRadius: 0.3 * s,
                endRadius: 3.5 * s
            )
        )
        var stem = Path()
        stem.move(to: CGPoint(x: ax, y: ay - 2.7 * s))
        stem.addLine(to: CGPoint(x: ax, y: ay + 0.5 * s))
        layer.stroke(
            stem,
            with: .color(Self.cinnabarCore.opacity(heartbeat)),
            style: StrokeStyle(lineWidth: 1.45 * s, lineCap: .round)
        )
        let dot = CGRect(x: ax - 0.8 * s, y: ay + 1.7 * s, width: 1.6 * s, height: 1.6 * s)
        layer.fill(Path(ellipseIn: dot), with: .color(Self.moltenAmber.opacity(heartbeat)))
    }

    // MARK: - Phase 2 Animated Feature Props (`ADR-034` Phase 2)

    private func drawHeadsetWirelessEarbuds(in layer: inout GraphicsContext, earBounce: CGFloat, phase: CGFloat, s: CGFloat) {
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

    private func drawHeadsetConnectProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawNetworkPulseProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawNetworkOfflineProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawDisplayLinkProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawFocusQuietProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawInputSwitchProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawExternalDriveProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawAgentWorkingProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawAgentAttentionProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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

    private func drawSunBrightProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
        let sx = 15.2 * s
        let sy = -7.0 * s
        let spin: CGFloat = reduceMotion ? 0 : phase * 0.85
        let haloR: CGFloat = (reduceMotion ? 3.2 : 2.9 + 0.55 * abs(sin(phase * 2.0))) * s
        layer.fill(
            Path(ellipseIn: CGRect(x: sx - haloR, y: sy - haloR, width: haloR * 2, height: haloR * 2)),
            with: .radialGradient(
                Gradient(colors: [Self.moltenAmber.opacity(0.42), .clear]),
                center: CGPoint(x: sx, y: sy),
                startRadius: 0.4 * s,
                endRadius: haloR
            )
        )
        var rays = Path()
        for idx in 0..<6 {
            let angle = spin + CGFloat(idx) * (.pi / 3.0)
            let r0 = 2.0 * s
            let r1 = (idx.isMultiple(of: 2) ? 3.4 : 2.9) * s
            rays.move(to: CGPoint(x: sx + cos(angle) * r0, y: sy + sin(angle) * r0))
            rays.addLine(to: CGPoint(x: sx + cos(angle) * r1, y: sy + sin(angle) * r1))
        }
        layer.stroke(rays, with: .color(Self.champagneGold.opacity(0.94)), style: StrokeStyle(lineWidth: 1.0 * s, lineCap: .round))
        let coreRect = CGRect(x: sx - 1.35 * s, y: sy - 1.35 * s, width: 2.7 * s, height: 2.7 * s)
        layer.fill(Path(ellipseIn: coreRect), with: .color(Self.moltenAmber))
    }

    private func drawKeyGlowProp(in layer: inout GraphicsContext, phase: CGFloat, s: CGFloat) {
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
    @State private var lastRuyiProgressValue: Double = 0.0
    @State private var lastRuyiProgressTone: JadeDeclarativeTone = .blue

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
        host.isMediaPlaybackActive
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
            isHoveringDormant: host.isHoveringDormantIsland,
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
        if let pill = layout.wukongCollarPillRect(hasDormantCollar: hasWing) {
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
        let canAnimateContinuously = !reduceMotion
            && host.liveMonitoringEnabled
            && !host.isScreenAsleep
            && !host.isSessionInactive
            && !host.isPanelOccluded
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let audioActive = canAnimateContinuously
            && (proj.propForm == .audioWaveString
                || (state != .expanded && host.isMediaPlaybackActive))
        let currentExpression = host.currentWukongVisorExpression
        let isWukongVisorVisible = state != .dormant
            || host.hasLiveDormantWings
            || host.isHoveringDormantIsland
            || host.showsResidentWukong
        let liveExpressionActive = canAnimateContinuously
            && isWukongVisorVisible
            && currentExpression.hasContinuousLiveAnimation
            && currentExpression != .groove
        let shouldTick = !reduceMotion
            && host.liveMonitoringEnabled
            && (motion.needsWukongVSyncTick || audioActive || liveExpressionActive)
        let hasDormantWingsGeometry = layout.mode != .notchFused || layout.leftWingRect != nil
        let belowNotchProgress = (state == .dormant && !host.isWeftVisible && hasDormantWingsGeometry)
            ? IslandWingStatusView.belowNotchProgressIndicator(for: host)
            : nil
        let visorCenter = Self.wukongHeadCenter(liveIslandRect: liveIslandRect, layout: layout, state: state)
        let beadOriginInPanel = CGPoint(
            x: liveIslandRect.minX + motion.copyGoldBeadOrigin.x,
            y: liveIslandRect.minY + motion.copyGoldBeadOrigin.y
        )

        ZStack(alignment: .topLeading) {
            WukongVSyncDriver(isRunning: shouldTick) { dt in
                motion.stepWukongPhysics(
                    dt: dt,
                    isAudioWaveActive: audioActive,
                    isLiveExpressionActive: liveExpressionActive
                )
            }
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)

            if proj.showsSomersaultCloud {
                let cloudSpan = min(124, max(60, liveIslandRect.width * 0.42))
                let fillOpacity = reduceTransparency ? 0.72 : 0.24
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Self.brightGold.opacity(fillOpacity), Self.warmGold.opacity(fillOpacity * 0.65)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: cloudSpan, height: 8)
                    .position(x: liveIslandRect.midX, y: liveIslandRect.maxY - 1.5)
                    .allowsHitTesting(false)
            }

            if proj.companionMode.usesRuyiStaffProps {
                ruyiSpineOverlay(
                    form: proj.propForm,
                    rect: liveIslandRect,
                    belowNotchProgress: belowNotchProgress
                )
            }

            if proj.companionMode.usesRuyiStaffProps && !reduceMotion && copyBeadProgress < 0.99 {
                FlyingCopyBeadArcCanvas(
                    progress: copyBeadProgress,
                    origin: beadOriginInPanel,
                    destination: visorCenter
                )
                .frame(width: layout.panelFrame.width, height: layout.panelFrame.height)
            }
        }
        .onAppear {
            if let p = belowNotchProgress?.progress {
                lastRuyiProgressValue = min(1.0, max(0.0, p))
            }
            if let t = belowNotchProgress?.tone {
                lastRuyiProgressTone = t
            }
        }
        .onChange(of: belowNotchProgress?.progress) { _, next in
            if let next {
                lastRuyiProgressValue = min(1.0, max(0.0, next))
            }
        }
        .onChange(of: belowNotchProgress?.tone) { _, next in
            if let next {
                lastRuyiProgressTone = next
            }
        }
        .onChange(of: motion.copyGoldBeadToken) { _, _ in
            guard proj.companionMode.usesRuyiStaffProps, !reduceMotion else { return }
            copyBeadProgress = 0.0
            withAnimation(JadeMotion.resolve(.smooth(duration: 0.42), reduceMotion: reduceMotion)) {
                copyBeadProgress = 1.0
            }
        }
    }

    // MARK: - Layer B: Conserved Ruyi Golden Lip & Fulcrum (`如意金箍棒 · 单棒守恒`)

    /// Tightly bounded synchronous vector `Canvas` delegating to the shared `RuyiStaffCanvasRenderer`
    /// so Weave Island's bottom Jingu Bang shares identical obsidian-cinnabar shaft metallurgy and
    /// sculpted dual cloud-scroll end-hoops with Golden Weft — without full-panel offscreen surfaces.
    @ViewBuilder
    private func ruyiSpineOverlay(
        form: RuyiPropForm,
        rect: CGRect,
        belowNotchProgress: IslandWingStatusView.Indicator?
    ) -> some View {
        let showDormantProgressMorph = state == .dormant
            && !host.isWeftVisible
            && (form == .dormantNeedle || belowNotchProgress != nil)

        if showDormantProgressMorph {
            let isProgressMode = belowNotchProgress?.progress != nil
            let clampedFill = isProgressMode
                ? min(1.0, max(0.0, belowNotchProgress?.progress ?? lastRuyiProgressValue))
                : lastRuyiProgressValue
            let activeTone = belowNotchProgress?.tone ?? lastRuyiProgressTone
            let targetSpan = isProgressMode
                ? max(84, rect.width - 28)
                : min(92, rect.width * 0.60)
            let targetY = isProgressMode
                ? (rect.maxY - 9.0)
                : (rect.maxY - 0.3)

            RuyiDormantStaffMorphView(
                morphProgress: isProgressMode ? 1.0 : 0.0,
                fillProgress: clampedFill,
                targetSpan: targetSpan,
                targetAnchorY: targetY,
                maxSpan: max(296, rect.width),
                midX: rect.midX,
                tone: activeTone
            )
            .animation(
                reduceMotion ? nil : (isProgressMode ? .spring(duration: 0.24, bounce: 0.06) : .spring(duration: 0.15, bounce: 0.0)),
                value: isProgressMode
            )
            .animation(
                reduceMotion ? nil : (isProgressMode ? .spring(duration: 0.22, bounce: 0.0) : .spring(duration: 0.15, bounce: 0.0)),
                value: targetSpan
            )
            .animation(
                reduceMotion ? nil : (isProgressMode ? .spring(duration: 0.22, bounce: 0.0) : WeaveMotion.hoverWake.animation(reduceMotion: reduceMotion)),
                value: targetY
            )
            .animation(reduceMotion ? nil : .spring(duration: 0.14, bounce: 0.0), value: clampedFill)
            .accessibilityHidden(true)
            .accessibilityIdentifier(isProgressMode ? "island.dormant.belowNotchProgress" : "island.dormant.ruyiNeedle")
        } else {
            switch form {
            case .nineToothedRake, .goldenWeftBeam:
                EmptyView()

            case .dormantNeedle:
                horizontalRuyiLipView(
                    midX: rect.midX,
                    y: rect.maxY - 0.3,
                    span: min(92, rect.width * 0.60),
                    shaftThickness: 2.5,
                    ferruleLength: 14.0,
                    ferruleRadius: 2.8,
                    opacity: 0.90
                )

            case .awakeShimmer:
                let inset: CGFloat = min(22, rect.width * 0.10)
                horizontalRuyiLipView(
                    midX: rect.midX,
                    y: rect.maxY,
                    span: max(56, rect.width - inset * 2),
                    shaftThickness: 3.4,
                    ferruleLength: 21.0,
                    ferruleRadius: 3.9,
                    opacity: 0.98
                )

            case .expandedFrame, .searchRing:
                horizontalRuyiLipView(
                    midX: rect.midX,
                    y: rect.maxY + 0.4,
                    span: min(296, max(168, rect.width * 0.64)),
                    shaftThickness: 3.8,
                    ferruleLength: 25.0,
                    ferruleRadius: 4.4,
                    opacity: 0.99
                )

            case .audioWaveString:
                audioWaveStringLipView(rect: rect)

            case .fulcrumRake, .pillarBang:
                Canvas(rendersAsynchronously: false) { ctx, _ in
                    drawRuyiSpine(in: &ctx, form: form, rect: rect)
                }
                .frame(width: layout.panelFrame.width, height: layout.panelFrame.height)
                .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func audioWaveStringLipView(rect: CGRect) -> some View {
        let isDormant = state == .dormant
        let isExpanded = state == .expanded
        let span: CGFloat = if isDormant {
            min(132, max(68, rect.width * 0.62))
        } else if isExpanded {
            min(312, max(172, rect.width * 0.66))
        } else {
            min(232, max(96, rect.width * 0.66))
        }
        let ferruleLength: CGFloat = isDormant ? 15.0 : (isExpanded ? 24.0 : 20.0)
        let ferruleRadius: CGFloat = isDormant ? 3.0 : (isExpanded ? 4.2 : 3.8)
        let maxAmp: CGFloat = isDormant ? 3.0 : (isExpanded ? 4.4 : 3.8)
        let canvasHeight: CGFloat = isDormant ? 20 : (isExpanded ? 24 : 22)
        let yPos: CGFloat = isDormant ? (rect.maxY - 0.1) : (isExpanded ? (rect.maxY + 0.4) : (rect.maxY + 0.1))

        if span > 32 {
            let padX: CGFloat = 14
            let localWidth = span + padX * 2
            let phase = motion.wukongAudioPhase
            Canvas(rendersAsynchronously: false) { ctx, size in
                let cy = size.height * 0.5
                let x0 = padX
                let x1 = size.width - padX
                let stringInset = min(ferruleLength * 0.42, (x1 - x0) * 0.18)
                let sx0 = x0 + stringInset
                let sx1 = x1 - stringInset
                let stringSpan = max(12, sx1 - sx0)

                var primaryWave = Path()
                var harmonicEcho = Path()
                let steps = 44
                let pi = CGFloat.pi
                let breath: CGFloat = reduceMotion ? 1.0 : (0.78 + 0.22 * sin(phase * 0.65))
                for i in 0...steps {
                    let f = CGFloat(i) / CGFloat(steps)
                    let x = sx0 + stringSpan * f
                    let envBase: CGFloat = max(0, min(1, sin(pi * f)))
                    let env: CGFloat = pow(envBase, 1.35)
                    let primaryOffset: CGFloat
                    let echoOffset: CGFloat
                    if reduceMotion {
                        primaryOffset = maxAmp * 0.55 * sin(f * pi * 4.0) * env
                        echoOffset = -primaryOffset * 0.45
                    } else {
                        let h1: CGFloat = sin(f * pi * 4.0 + phase)
                        let h2: CGFloat = 0.42 * sin(f * pi * 7.0 - phase * 1.45)
                        let h3: CGFloat = 0.20 * sin(f * pi * 11.0 + phase * 2.15)
                        primaryOffset = maxAmp * breath * (0.58 * h1 + h2 + h3) * env

                        let e1: CGFloat = sin(f * pi * 3.0 - phase * 0.92 + 0.8)
                        let e2: CGFloat = 0.35 * sin(f * pi * 6.0 + phase * 1.35)
                        echoOffset = maxAmp * 0.62 * (0.65 * e1 + e2) * env
                    }
                    let py = cy + primaryOffset
                    let ey = cy + echoOffset
                    if i == 0 {
                        primaryWave.move(to: CGPoint(x: x, y: py))
                        harmonicEcho.move(to: CGPoint(x: x, y: ey))
                    } else {
                        primaryWave.addLine(to: CGPoint(x: x, y: py))
                        harmonicEcho.addLine(to: CGPoint(x: x, y: ey))
                    }
                }

                // Ground shadow
                ctx.stroke(
                    primaryWave.offsetBy(dx: 0, dy: 1.15),
                    with: .color(Color.black.opacity(0.42)),
                    style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round)
                )
                // Warm acoustic golden aura
                ctx.stroke(
                    primaryWave,
                    with: .color(RuyiStaffCanvasRenderer.burnishedGold.opacity(0.30)),
                    style: StrokeStyle(lineWidth: 5.2, lineCap: .round, lineJoin: .round)
                )
                // Secondary harmonic resonance overtone thread
                ctx.stroke(
                    harmonicEcho,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: RuyiStaffCanvasRenderer.burnishedGold.opacity(0.08), location: 0.0),
                            .init(color: RuyiStaffCanvasRenderer.champagneGold.opacity(0.54), location: 0.50),
                            .init(color: RuyiStaffCanvasRenderer.burnishedGold.opacity(0.08), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: sx0, y: cy),
                        endPoint: CGPoint(x: sx1, y: cy)
                    ),
                    style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
                )
                // Main Ruyi metallic cinnabar-gold acoustic string
                ctx.stroke(
                    primaryWave,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: RuyiStaffCanvasRenderer.burnishedGold, location: 0.0),
                            .init(color: RuyiStaffCanvasRenderer.cinnabarLacquer, location: 0.16),
                            .init(color: RuyiStaffCanvasRenderer.emberSheen, location: 0.50),
                            .init(color: RuyiStaffCanvasRenderer.cinnabarLacquer, location: 0.84),
                            .init(color: RuyiStaffCanvasRenderer.burnishedGold, location: 1.0)
                        ]),
                        startPoint: CGPoint(x: sx0, y: cy),
                        endPoint: CGPoint(x: sx1, y: cy)
                    ),
                    style: StrokeStyle(lineWidth: isDormant ? 2.3 : 2.7, lineCap: .round, lineJoin: .round)
                )
                // Luminous champagne dorsal specular sheen
                ctx.stroke(
                    primaryWave.offsetBy(dx: 0, dy: -0.6),
                    with: .color(RuyiStaffCanvasRenderer.champagneGold.opacity(0.94)),
                    style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round)
                )
                // Symmetrical sculpted golden end-hoops anchoring the vibrating string
                RuyiStaffCanvasRenderer.drawSculptedGoldenEndHoop(
                    in: &ctx,
                    center: CGPoint(x: x0 + 4, y: cy),
                    tangentRadians: 0,
                    pointsLeftOutward: true,
                    length: ferruleLength,
                    radius: ferruleRadius,
                    opacity: 0.98
                )
                RuyiStaffCanvasRenderer.drawSculptedGoldenEndHoop(
                    in: &ctx,
                    center: CGPoint(x: x1 - 4, y: cy),
                    tangentRadians: 0,
                    pointsLeftOutward: false,
                    length: ferruleLength,
                    radius: ferruleRadius,
                    opacity: 0.98
                )
            }
            .frame(width: localWidth, height: canvasHeight)
            .position(x: rect.midX, y: yPos)
            .allowsHitTesting(false)
        }
    }

    private func horizontalRuyiLipView(
        midX: CGFloat,
        y: CGFloat,
        span: CGFloat,
        shaftThickness: CGFloat,
        ferruleLength: CGFloat,
        ferruleRadius: CGFloat,
        opacity: Double
    ) -> some View {
        let rodSpan = max(24, span)
        let padX: CGFloat = 10
        let localHeight = max(14, ferruleRadius * 2.8 + 4)
        return Canvas(rendersAsynchronously: false) { ctx, size in
            let cy = size.height * 0.5
            RuyiStaffCanvasRenderer.drawStraightStaff(
                in: &ctx,
                from: CGPoint(x: padX, y: cy),
                to: CGPoint(x: size.width - padX, y: cy),
                shaftThickness: shaftThickness,
                ferruleLength: ferruleLength,
                ferruleRadius: ferruleRadius,
                opacity: opacity
            )
        }
        .frame(width: rodSpan + padX * 2, height: localHeight)
        .position(x: midX, y: y)
        .allowsHitTesting(false)
    }

    private func drawRuyiSpine(in ctx: inout GraphicsContext, form: RuyiPropForm, rect: CGRect) {
        switch form {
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
                RuyiStaffCanvasRenderer.drawStraightStaff(
                    in: &layer,
                    from: CGPoint(x: 0, y: -halfH + 6),
                    to: CGPoint(x: 0, y: halfH),
                    shaftThickness: 2.6,
                    ferruleLength: 10.0,
                    ferruleRadius: 2.8,
                    opacity: 0.95,
                    showCloudScroll: false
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

        case .pillarBang:
            let px = rect.maxX - 18
            let topY = rect.minY + (layout.mode == .notchFused ? max(28, layout.safeAreaTop) + 8 : 10)
            let stemBottom = min(rect.maxY - 18, topY + 26)
            guard stemBottom > topY + 8 else { return }
            RuyiStaffCanvasRenderer.drawStraightStaff(
                in: &ctx,
                from: CGPoint(x: px, y: topY),
                to: CGPoint(x: px, y: stemBottom),
                shaftThickness: 3.0,
                ferruleLength: 9.0,
                ferruleRadius: 3.0,
                opacity: 0.96,
                showCloudScroll: false
            )
            let dotRect = CGRect(x: px - 2.3, y: stemBottom + 4.4, width: 4.6, height: 4.6)
            ctx.fill(Path(ellipseIn: dotRect), with: .color(Self.cinnabarWarn))

        default:
            return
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
        if let basePillRect = layout.wukongCollarPillRect(hasDormantCollar: showDormantCollar) {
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
                    .frame(width: layout.panelFrame.width, height: min(82, layout.panelFrame.height))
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

/// Conserved Ruyi Jingu Bang animatable morph bridging the `92 pt` resting bottom needle
/// and the full-width below-notch progress bar framed by twin sculpted golden cloud-scroll end-hoops (`金箍变尺`).
private struct RuyiDormantStaffMorphView: View, Animatable {
    var morphProgress: Double
    var fillProgress: Double
    var targetSpan: CGFloat
    var targetAnchorY: CGFloat
    let maxSpan: CGFloat
    let midX: CGFloat
    let tone: JadeDeclarativeTone

    nonisolated var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(morphProgress, fillProgress),
                AnimatablePair(targetSpan, targetAnchorY)
            )
        }
        set {
            morphProgress = newValue.first.first
            fillProgress = newValue.first.second
            targetSpan = newValue.second.first
            targetAnchorY = newValue.second.second
        }
    }

    private static let skyLead = Color(red: 0.28, green: 0.58, blue: 0.80)
    private static let skyGlow = Color(red: 0.46, green: 0.80, blue: 0.96)
    private static let emeraldLead = Color(red: 0.20, green: 0.56, blue: 0.42)
    private static let emeraldGlow = Color(red: 0.38, green: 0.84, blue: 0.64)
    private static let warnGlow = Color(red: 0.90, green: 0.38, blue: 0.30)
    private static let warnHot = Color(red: 1.0, green: 0.68, blue: 0.42)

    private var fillColors: [Color] {
        switch tone {
        case .blue:
            [Self.skyLead, Self.skyGlow, RuyiStaffCanvasRenderer.champagneGold]
        case .emerald:
            [Self.emeraldLead, Self.emeraldGlow, RuyiStaffCanvasRenderer.champagneGold]
        case .destructive:
            [RuyiStaffCanvasRenderer.cinnabarLacquer, Self.warnGlow, Self.warnHot]
        case .amber, .jade, .muted:
            [RuyiStaffCanvasRenderer.antiqueBronze, RuyiStaffCanvasRenderer.burnishedGold, RuyiStaffCanvasRenderer.champagneGold]
        }
    }

    var body: some View {
        let m = CGFloat(min(1.0, max(0.0, morphProgress)))
        let span = max(48, targetSpan)
        let canvasWidth = max(maxSpan, span) + 28
        let shaftThickness = 2.5 + (5.4 - 2.5) * m
        let ferruleLength = 14.0 + (17.5 - 14.0) * m
        let ferruleRadius = 2.8 + (4.1 - 2.8) * m
        let opacity = 0.90 + 0.09 * Double(m)

        Canvas(rendersAsynchronously: false) { ctx, size in
            let cy = size.height * 0.5
            let cx = size.width * 0.5
            RuyiStaffCanvasRenderer.drawProgressStaff(
                in: &ctx,
                from: CGPoint(x: cx - span * 0.5, y: cy),
                to: CGPoint(x: cx + span * 0.5, y: cy),
                morphProgress: m,
                fillProgress: CGFloat(fillProgress),
                fillColors: fillColors,
                isMuted: tone == .muted,
                shaftThickness: shaftThickness,
                ferruleLength: ferruleLength,
                ferruleRadius: ferruleRadius,
                opacity: opacity
            )
        }
        .frame(width: canvasWidth, height: 24)
        .position(x: midX, y: targetAnchorY)
        .allowsHitTesting(false)
    }
}
