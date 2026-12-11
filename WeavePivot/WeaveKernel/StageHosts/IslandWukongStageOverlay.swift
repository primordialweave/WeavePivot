import AppKit
import QuartzCore
import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit

// MARK: - Event-Driven Hardware VSync Link (`0 fps` Hibernation When Settled, `MOT-01..05` & `BKD-12` Compliant)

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

// MARK: - Four-Layer Diegetic Wukong & Polymorphic Ruyi Stage Overlay (`ADR-029`)

struct IslandWukongStageOverlay: View {
    let host: IslandStageHost
    @Bindable var motion: IslandMotionTransientState
    let layout: IslandLayout
    let liveIslandRect: CGRect
    let state: IslandDisplayState
    let optics: IslandAccentOptics
    let reduceMotion: Bool
    let reduceTransparency: Bool

    private static let warmGold = Color(red: 238.0 / 255.0, green: 198.0 / 255.0, blue: 112.0 / 255.0)
    private static let brightGold = Color(red: 255.0 / 255.0, green: 236.0 / 255.0, blue: 178.0 / 255.0)
    private static let deepCrimson = Color(red: 146.0 / 255.0, green: 36.0 / 255.0, blue: 24.0 / 255.0)
    private static let fieryOrange = Color(red: 255.0 / 255.0, green: 132.0 / 255.0, blue: 42.0 / 255.0)
    private static let cinnabarWarn = JadeMaterial.cinnabarRed.spec.crown
    private static let monkeyMaskLight = Color(red: 236.0 / 255.0, green: 196.0 / 255.0, blue: 138.0 / 255.0)
    private static let monkeyMaskShadow = Color(red: 184.0 / 255.0, green: 134.0 / 255.0, blue: 78.0 / 255.0)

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

    /// Computes Wukong's perched center point on the left Island shoulder, strictly outside `cameraExclusionRect`.
    static func wukongHeadCenter(liveIslandRect: CGRect, layout: IslandLayout, state: IslandDisplayState) -> CGPoint {
        let exclusionLeft = layout.cameraExclusionRect?.minX ?? liveIslandRect.midX
        let baseLeftX: CGFloat
        if state == .dormant {
            baseLeftX = min(liveIslandRect.minX + 12, exclusionLeft - 14)
        } else {
            baseLeftX = liveIslandRect.minX + 2
        }
        let baseY: CGFloat
        if layout.mode == .notchFused {
            baseY = state == .dormant
                ? max(14, liveIslandRect.maxY - 9)
                : min(liveIslandRect.minY + max(20, layout.safeAreaTop * 0.72), liveIslandRect.maxY - 14)
        } else {
            baseY = liveIslandRect.minY + min(18, liveIslandRect.height * 0.5)
        }
        return CGPoint(x: max(22, baseLeftX), y: baseY)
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
            let headOrigin = Self.wukongHeadCenter(liveIslandRect: liveIslandRect, layout: layout, state: state)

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

                    if proj.hairCloneCount > 0 {
                        drawHairClones(in: &ctx, count: proj.hairCloneCount, rect: liveIslandRect)
                    }

                    if proj.companionMode.showsWukongCharacter {
                        if proj.showsFieryScanCone {
                            drawFieryScanCone(in: &ctx, headCenter: headOrigin, rect: liveIslandRect)
                        }
                        drawWukongCharacter(
                            in: &ctx,
                            center: headOrigin,
                            temperament: proj.temperament,
                            isDormant: state == .dormant && motion.wukongRakeLockTargetInPanel == nil
                        )
                    }
                }
                .frame(width: layout.panelFrame.width, height: layout.panelFrame.height)
                .allowsHitTesting(false)

                // Non-activating playful poke zone strictly while Island is awake/open (never blocks dormant menu bar).
                if proj.companionMode.showsWukongCharacter && state != .dormant && !host.context.isDragMagnetActive {
                    Color.clear
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                        .position(headOrigin)
                        .onTapGesture {
                            host.handleWukongPoke()
                        }
                        .accessibilityLabel(host.text("settings.island.companion.wukong"))
                }
            }
        }
    }

    // MARK: - Layer A: Somersault Cloud (`筋斗云` on Notchless `detachedCapsule`)

    private func drawSomersaultCloud(in ctx: inout GraphicsContext, rect: CGRect) {
        let baseY = rect.maxY - 1.5
        let midX = rect.midX
        let span = min(132, max(64, rect.width * 0.46))

        var cloud = Path()
        cloud.addEllipse(in: CGRect(x: midX - span * 0.5, y: baseY - 5, width: span * 0.36, height: 9))
        cloud.addEllipse(in: CGRect(x: midX - span * 0.24, y: baseY - 6.5, width: span * 0.48, height: 11.5))
        cloud.addEllipse(in: CGRect(x: midX + span * 0.14, y: baseY - 5, width: span * 0.36, height: 9))

        let fillOpacity = reduceTransparency ? 0.88 : 0.36
        ctx.fill(
            cloud,
            with: .linearGradient(
                Gradient(colors: [Self.brightGold.opacity(fillOpacity), optics.crown.opacity(fillOpacity * 0.72)]),
                startPoint: CGPoint(x: midX, y: baseY - 6),
                endPoint: CGPoint(x: midX, y: baseY + 6)
            )
        )
        ctx.stroke(
            cloud,
            with: .color(Self.warmGold.opacity(0.62)),
            style: StrokeStyle(lineWidth: 0.9, lineCap: .round)
        )
    }

    // MARK: - Layer B: Conserved Polymorphic Ruyi Staff (`如意金箍棒 · 单棒守恒`)

    private func drawRuyiSpine(in ctx: inout GraphicsContext, form: RuyiPropForm, rect: CGRect) {
        switch form {
        case .nineToothedRake, .goldenWeftBeam:
            // Single-Staff Conservation Law: the staff has physically left the Island rim
            // to form the cross-screen Nine-Toothed Rake or the full-width Golden Weft beam.
            return

        case .dormantNeedle:
            let y = rect.maxY - 1.2
            let halfSpan = min(28, rect.width * 0.22)
            drawRuyiRod(
                in: &ctx,
                from: CGPoint(x: rect.midX - halfSpan, y: y),
                to: CGPoint(x: rect.midX + halfSpan, y: y),
                thickness: 1.2,
                ferruleSize: 2.2,
                opacity: 0.58
            )

        case .awakeShimmer:
            let y = rect.maxY - 1.5
            let inset: CGFloat = min(22, rect.width * 0.12)
            drawRuyiRod(
                in: &ctx,
                from: CGPoint(x: rect.minX + inset, y: y),
                to: CGPoint(x: rect.maxX - inset, y: y),
                thickness: 2.0,
                ferruleSize: 3.6,
                opacity: 0.92
            )

        case .searchRing:
            let topInset: CGFloat = layout.mode == .notchFused ? max(28, layout.safeAreaTop) + 6 : 8
            let ringRect = CGRect(
                x: rect.minX + 13,
                y: rect.minY + topInset - 0.5,
                width: max(60, rect.width - (state == .compact ? 124 : 26)),
                height: 27
            )
            let capsule = Path(roundedRect: ringRect, cornerRadius: 13.5)
            ctx.stroke(
                capsule,
                with: .linearGradient(
                    Gradient(colors: [Self.brightGold.opacity(0.75), Self.warmGold.opacity(0.42), Self.deepCrimson.opacity(0.52)]),
                    startPoint: CGPoint(x: ringRect.minX, y: ringRect.minY),
                    endPoint: CGPoint(x: ringRect.maxX, y: ringRect.maxY)
                ),
                style: StrokeStyle(lineWidth: 1.25)
            )
            drawFerruleBead(in: &ctx, at: CGPoint(x: ringRect.minX + 1.5, y: ringRect.midY), radius: 2.5, vertical: true)
            drawFerruleBead(in: &ctx, at: CGPoint(x: ringRect.maxX - 1.5, y: ringRect.midY), radius: 2.5, vertical: true)

        case .expandedFrame:
            let headerBottom = rect.minY + (layout.mode == .notchFused ? max(28, layout.safeAreaTop) + 38 : 42)
            guard headerBottom < rect.maxY - 16 else { return }
            drawRuyiRod(
                in: &ctx,
                from: CGPoint(x: rect.minX + 16, y: headerBottom),
                to: CGPoint(x: rect.maxX - 16, y: headerBottom),
                thickness: 1.5,
                ferruleSize: 3.0,
                opacity: 0.72
            )

        case .fulcrumRake:
            // Dual-Zone Drop Dock (`SIG-05`): welcoming mini Nine-Toothed Rake divider between 60% Desk and 40% Weft pools.
            let splitX = rect.minX + 14 + max(120, rect.width - 36) * 0.60 + 4
            let topY = rect.minY + (layout.mode == .notchFused ? max(28, layout.safeAreaTop) + 8 : 12)
            let bottomY = min(rect.maxY - 14, topY + 56)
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
                    thickness: 2.2,
                    ferruleSize: 3.0,
                    opacity: 0.94
                )
                // Mini 9-tine golden rake crown at top of fulcrum
                var beam = Path()
                beam.move(to: CGPoint(x: -11, y: -halfH + 6))
                beam.addQuadCurve(to: CGPoint(x: 11, y: -halfH + 6), control: CGPoint(x: 0, y: -halfH + 3))
                layer.stroke(beam, with: .color(Self.brightGold), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                for idx in 0..<9 {
                    let tx = -9.6 + CGFloat(idx) * 2.4
                    var tine = Path()
                    tine.move(to: CGPoint(x: tx, y: -halfH + 5.5))
                    tine.addLine(to: CGPoint(x: tx, y: -halfH + 0.5))
                    layer.stroke(tine, with: .color(Self.warmGold), style: StrokeStyle(lineWidth: 1.05, lineCap: .round))
                }
            }

        case .audioWaveString:
            let y = rect.maxY - 1.6
            let x0 = rect.minX + 18
            let x1 = rect.maxX - 18
            guard x1 > x0 + 16 else { return }
            var wave = Path()
            let steps = 24
            for i in 0...steps {
                let f = CGFloat(i) / CGFloat(steps)
                let x = x0 + (x1 - x0) * f
                let env = sin(.pi * f)
                let amp: CGFloat = reduceMotion ? 1.4 : (2.6 * sin(f * .pi * 4.0 + motion.wukongAudioPhase))
                let py = y + amp * env
                if i == 0 {
                    wave.move(to: CGPoint(x: x, y: py))
                } else {
                    wave.addLine(to: CGPoint(x: x, y: py))
                }
            }
            ctx.stroke(
                wave,
                with: .linearGradient(
                    Gradient(colors: [Self.warmGold, Self.brightGold, optics.crown, Self.warmGold]),
                    startPoint: CGPoint(x: x0, y: y),
                    endPoint: CGPoint(x: x1, y: y)
                ),
                style: StrokeStyle(lineWidth: 1.7, lineCap: .round)
            )
            drawFerruleBead(in: &ctx, at: CGPoint(x: x0, y: y), radius: 2.6, vertical: false)
            drawFerruleBead(in: &ctx, at: CGPoint(x: x1, y: y), radius: 2.6, vertical: false)

        case .pillarBang:
            let px = rect.maxX - 18
            let topY = rect.minY + (layout.mode == .notchFused ? max(28, layout.safeAreaTop) + 8 : 10)
            let stemBottom = min(rect.maxY - 18, topY + 26)
            guard stemBottom > topY + 8 else { return }
            drawRuyiRod(
                in: &ctx,
                from: CGPoint(x: px, y: topY),
                to: CGPoint(x: px, y: stemBottom),
                thickness: 2.8,
                ferruleSize: 3.4,
                opacity: 0.96
            )
            let dotRect = CGRect(x: px - 2.3, y: stemBottom + 4.5, width: 4.6, height: 4.6)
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
                    Self.warmGold.opacity(opacity),
                    Self.deepCrimson.opacity(opacity * 0.92),
                    Self.brightGold.opacity(opacity),
                    Self.deepCrimson.opacity(opacity * 0.92),
                    Self.warmGold.opacity(opacity)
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
        let w = vertical ? radius * 1.15 : radius * 2.1
        let h = vertical ? radius * 2.1 : radius * 1.15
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

    // MARK: - Layer C: Sculpted Procedural Wukong Companion (`灵枢悟空`)

    private func drawFieryScanCone(in ctx: inout GraphicsContext, headCenter: CGPoint, rect: CGRect) {
        guard !reduceTransparency else { return }
        let aim: CGPoint = motion.wukongRakeLockTargetInPanel
            ?? CGPoint(x: rect.midX + motion.wukongEyeX * 140, y: rect.maxY + 46)
        let angle = atan2(aim.y - headCenter.y, aim.x - headCenter.x)
        let length: CGFloat = min(135, max(54, hypot(aim.x - headCenter.x, aim.y - headCenter.y) * 0.65))
        let spread: CGFloat = 0.24

        var cone = Path()
        cone.move(to: headCenter)
        cone.addLine(to: CGPoint(x: headCenter.x + cos(angle - spread) * length, y: headCenter.y + sin(angle - spread) * length))
        cone.addLine(to: CGPoint(x: headCenter.x + cos(angle + spread) * length, y: headCenter.y + sin(angle + spread) * length))
        cone.closeSubpath()

        ctx.fill(
            cone,
            with: .linearGradient(
                Gradient(colors: [Self.fieryOrange.opacity(0.30), Self.brightGold.opacity(0.12), .clear]),
                startPoint: headCenter,
                endPoint: CGPoint(x: headCenter.x + cos(angle) * length, y: headCenter.y + sin(angle) * length)
            )
        )
    }

    private func drawWukongCharacter(
        in ctx: inout GraphicsContext,
        center: CGPoint,
        temperament: WukongTemperament,
        isDormant: Bool
    ) {
        let scale: CGFloat = isDormant ? 0.78 : 1.0
        let r: CGFloat = 11.5 * scale
        let jelly = isDormant ? 0 : min(2.6, max(-2.6, motion.wukongJellyOffset))

        ctx.drawLayer { layer in
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: .radians(Double(motion.wukongHeadTilt + motion.wukongBackflipAngle)))

            // 1. Expressive S-curved monkey tail (`灵尾`)
            if !isDormant {
                let sway = motion.wukongTailSway * 3.2
                var tail = Path()
                tail.move(to: CGPoint(x: -r * 0.55, y: r * 0.65))
                tail.addCurve(
                    to: CGPoint(x: -r * 1.45, y: -r * 0.15 + sway),
                    control1: CGPoint(x: -r * 1.35, y: r * 0.95),
                    control2: CGPoint(x: -r * 1.05, y: -r * 0.45 + sway * 0.6)
                )
                layer.stroke(
                    tail,
                    with: .linearGradient(
                        Gradient(colors: [Color(red: 0.14, green: 0.11, blue: 0.08), Self.warmGold.opacity(0.85)]),
                        startPoint: CGPoint(x: -r * 0.5, y: r * 0.6),
                        endPoint: CGPoint(x: -r * 1.5, y: -r * 0.2)
                    ),
                    style: StrokeStyle(lineWidth: 2.1 * scale, lineCap: .round)
                )
            }

            // 2. Independent inner-glow monkey ears (`灵耳`)
            let earY = -r * 0.12 + motion.wukongEarBounce * 1.8
            for side in [-1.0 as CGFloat, 1.0 as CGFloat] {
                let earCenter = CGPoint(x: side * (r + 1.8 * scale + jelly * 0.25), y: earY)
                let outerEar = CGRect(
                    x: earCenter.x - 3.6 * scale,
                    y: earCenter.y - 4.2 * scale,
                    width: 7.2 * scale,
                    height: 8.4 * scale
                )
                layer.fill(Path(ellipseIn: outerEar), with: .color(Color(red: 0.07, green: 0.10, blue: 0.10)))
                layer.stroke(Path(ellipseIn: outerEar), with: .color(Self.warmGold.opacity(0.45)), style: StrokeStyle(lineWidth: 0.7))
                let innerEar = outerEar.insetBy(dx: 1.7 * scale, dy: 2.0 * scale)
                layer.fill(Path(ellipseIn: innerEar), with: .color(Self.monkeyMaskShadow.opacity(0.88)))
            }

            // 3. Smoked celadon-obsidian head sphere with quadrupole jelly deformation
            let headW = (r * 2.0) + jelly
            let headH = (r * 1.92) - jelly * 0.78
            let headRect = CGRect(x: -headW * 0.5, y: -headH * 0.5, width: headW, height: headH)
            let headPath = Path(roundedRect: headRect, cornerRadius: min(headW, headH) * 0.46)
            layer.fill(
                headPath,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 0.11, green: 0.16, blue: 0.15),
                        Color(red: 0.03, green: 0.05, blue: 0.05)
                    ]),
                    startPoint: CGPoint(x: 0, y: -r),
                    endPoint: CGPoint(x: 0, y: r)
                )
            )
            layer.stroke(
                headPath,
                with: .linearGradient(
                    Gradient(colors: [optics.crown.opacity(0.62), Self.warmGold.opacity(0.45)]),
                    startPoint: CGPoint(x: -r, y: -r),
                    endPoint: CGPoint(x: r, y: r)
                ),
                style: StrokeStyle(lineWidth: 0.9)
            )

            // 4. Sculpted 3D heart-shaped monkey face mask (`心形猴脸面具`, shifted by 64% delayed head-follow)
            let hx = motion.wukongHeadX * 2.8 * scale
            let hy = motion.wukongHeadY * 2.2 * scale
            var mask = Path()
            let mTop = -r * 0.30 + hy
            let mBot = r * 0.68 + hy
            mask.move(to: CGPoint(x: hx, y: mTop + 1.8 * scale))
            mask.addCurve(
                to: CGPoint(x: hx - r * 0.68, y: hy + r * 0.08),
                control1: CGPoint(x: hx - r * 0.28, y: mTop - 2.2 * scale),
                control2: CGPoint(x: hx - r * 0.74, y: mTop + 0.6 * scale)
            )
            mask.addCurve(
                to: CGPoint(x: hx, y: mBot),
                control1: CGPoint(x: hx - r * 0.64, y: hy + r * 0.48),
                control2: CGPoint(x: hx - r * 0.34, y: mBot)
            )
            mask.addCurve(
                to: CGPoint(x: hx + r * 0.68, y: hy + r * 0.08),
                control1: CGPoint(x: hx + r * 0.34, y: mBot),
                control2: CGPoint(x: hx + r * 0.64, y: hy + r * 0.48)
            )
            mask.addCurve(
                to: CGPoint(x: hx, y: mTop + 1.8 * scale),
                control1: CGPoint(x: hx + r * 0.74, y: mTop + 0.6 * scale),
                control2: CGPoint(x: hx + r * 0.28, y: mTop - 2.2 * scale)
            )
            mask.closeSubpath()

            layer.fill(
                mask,
                with: .linearGradient(
                    Gradient(colors: [Self.monkeyMaskLight, Self.monkeyMaskShadow]),
                    startPoint: CGPoint(x: hx, y: mTop),
                    endPoint: CGPoint(x: hx, y: mBot)
                )
            )

            // 5. Spherical Rodrigues-projected eyes (`火眼金睛` & 10 temperaments)
            drawWukongEyes(
                in: &layer,
                temperament: temperament,
                scale: scale,
                headOffset: CGPoint(x: hx, y: hy)
            )

            // 6. Double-scroll Ruyi cloud-crest Golden Fillet (`紧箍咒如意金箍`)
            let filletY = -r * 0.46 + hy * 0.35
            let isErrorFillet = temperament == .cinnabarWarn
            let isFieryFillet = temperament == .fieryGolden
            let bandPrimary = isErrorFillet ? Self.cinnabarWarn : (isFieryFillet ? Self.brightGold : Self.warmGold)
            let bandSecondary = isErrorFillet ? Self.deepCrimson : Self.brightGold

            var band = Path()
            band.move(to: CGPoint(x: -r * 0.90, y: filletY + 1.2 * scale))
            band.addQuadCurve(
                to: CGPoint(x: r * 0.90, y: filletY + 1.2 * scale),
                control: CGPoint(x: hx * 0.35, y: filletY - 1.6 * scale)
            )
            layer.stroke(
                band,
                with: .linearGradient(
                    Gradient(colors: [bandPrimary, bandSecondary, bandPrimary]),
                    startPoint: CGPoint(x: -r, y: filletY),
                    endPoint: CGPoint(x: r, y: filletY)
                ),
                style: StrokeStyle(lineWidth: 2.2 * scale, lineCap: .round)
            )

            // Double inward curls (`双卷云纹金箍冠`) at center brow
            let crestX = hx * 0.42
            for dir in [-1.0 as CGFloat, 1.0 as CGFloat] {
                var curl = Path()
                curl.move(to: CGPoint(x: crestX, y: filletY - 0.3 * scale))
                curl.addCurve(
                    to: CGPoint(x: crestX + dir * 3.8 * scale, y: filletY - 2.6 * scale),
                    control1: CGPoint(x: crestX + dir * 1.2 * scale, y: filletY - 4.2 * scale),
                    control2: CGPoint(x: crestX + dir * 4.8 * scale, y: filletY - 4.0 * scale)
                )
                layer.stroke(
                    curl,
                    with: .color(bandSecondary),
                    style: StrokeStyle(lineWidth: 1.35 * scale, lineCap: .round)
                )
            }
        }
    }

    private func drawWukongEyes(
        in layer: inout GraphicsContext,
        temperament: WukongTemperament,
        scale: CGFloat,
        headOffset: CGPoint
    ) {
        let exShift = motion.wukongEyeX * 3.4 * scale
        let eyShift = motion.wukongEyeY * 2.5 * scale
        let baseY = headOffset.y + 0.6 * scale + eyShift
        let spacing = 3.6 * scale
        let foreshorten = motion.wukongEyeForeshortening

        for (idx, side) in [-1.0 as CGFloat, 1.0 as CGFloat].enumerated() {
            // Apply spherical foreshortening to the far-side eye when turning horizontally
            let isFarEye = (side * motion.wukongEyeX) > 0.08
            let xScale = isFarEye ? foreshorten : 1.0
            let cx = headOffset.x * 0.45 + exShift + side * spacing * (isFarEye ? (0.85 + 0.15 * foreshorten) : 1.0)
            let cy = baseY

            switch temperament {
            case .zenClosed, .yawnStretch:
                var lid = Path()
                let droop: CGFloat = temperament == .yawnStretch ? 0.6 : 1.5
                lid.move(to: CGPoint(x: cx - 2.2 * scale * xScale, y: cy - 0.3 * scale))
                lid.addQuadCurve(
                    to: CGPoint(x: cx + 2.2 * scale * xScale, y: cy - 0.3 * scale),
                    control: CGPoint(x: cx, y: cy + droop * scale)
                )
                layer.stroke(lid, with: .color(Color(red: 0.16, green: 0.10, blue: 0.06)), style: StrokeStyle(lineWidth: 1.25 * scale, lineCap: .round))

            case .joyCrescent:
                var arc = Path()
                arc.move(to: CGPoint(x: cx - 2.3 * scale * xScale, y: cy + 0.8 * scale))
                arc.addQuadCurve(
                    to: CGPoint(x: cx + 2.3 * scale * xScale, y: cy + 0.8 * scale),
                    control: CGPoint(x: cx, y: cy - 2.1 * scale)
                )
                layer.stroke(arc, with: .color(Color(red: 0.16, green: 0.09, blue: 0.05)), style: StrokeStyle(lineWidth: 1.35 * scale, lineCap: .round))

            case .playfulSquint:
                var chevron = Path()
                let inward = -side
                chevron.move(to: CGPoint(x: cx - inward * 1.8 * scale, y: cy - 1.5 * scale))
                chevron.addLine(to: CGPoint(x: cx + inward * 1.4 * scale, y: cy))
                chevron.addLine(to: CGPoint(x: cx - inward * 1.8 * scale, y: cy + 1.5 * scale))
                layer.stroke(chevron, with: .color(Color(red: 0.16, green: 0.09, blue: 0.05)), style: StrokeStyle(lineWidth: 1.3 * scale, lineCap: .round, lineJoin: .round))

            case .cheekyWink where idx == 0:
                var wink = Path()
                wink.move(to: CGPoint(x: cx - 2.2 * scale, y: cy + 0.4 * scale))
                wink.addQuadCurve(to: CGPoint(x: cx + 2.2 * scale, y: cy + 0.4 * scale), control: CGPoint(x: cx, y: cy - 1.8 * scale))
                layer.stroke(wink, with: .color(Color(red: 0.16, green: 0.09, blue: 0.05)), style: StrokeStyle(lineWidth: 1.35 * scale, lineCap: .round))

            case .dizzySwirl:
                var swirl = Path()
                let spinDir: CGFloat = idx == 0 ? 1.0 : -1.0
                let basePhase = motion.wukongDizzyPhase * spinDir
                for step in 0...14 {
                    let t = CGFloat(step) / 14.0
                    let rad = (0.4 + 2.0 * t) * scale
                    let theta = basePhase + t * .pi * 2.8 * spinDir
                    let pt = CGPoint(x: cx + cos(theta) * rad * xScale, y: cy + sin(theta) * rad)
                    if step == 0 { swirl.move(to: pt) } else { swirl.addLine(to: pt) }
                }
                layer.stroke(swirl, with: .color(Self.deepCrimson), style: StrokeStyle(lineWidth: 1.05 * scale, lineCap: .round))

            case .fieryGolden:
                let ew = 4.2 * scale * xScale
                let eh = 4.6 * scale
                let eyeRect = CGRect(x: cx - ew * 0.5, y: cy - eh * 0.5, width: ew, height: eh)
                layer.fill(Path(ellipseIn: eyeRect.insetBy(dx: -0.9, dy: -0.9)), with: .color(Self.fieryOrange.opacity(0.45)))
                layer.fill(Path(ellipseIn: eyeRect), with: .color(Self.brightGold))
                // Vertical dragon-slit crimson pupil
                let slitRect = CGRect(x: cx - 0.65 * scale * xScale, y: cy - 1.7 * scale, width: 1.3 * scale * xScale, height: 3.4 * scale)
                layer.fill(Path(ellipseIn: slitRect), with: .color(Self.deepCrimson))

            case .cinnabarWarn:
                let ew = 3.8 * scale * xScale
                let eh = 3.8 * scale
                let eyeRect = CGRect(x: cx - ew * 0.5, y: cy - eh * 0.5, width: ew, height: eh)
                layer.fill(Path(ellipseIn: eyeRect), with: .color(Self.cinnabarWarn))
                var brow = Path()
                brow.move(to: CGPoint(x: cx - side * 2.4 * scale, y: cy - 1.2 * scale))
                brow.addLine(to: CGPoint(x: cx + side * 2.2 * scale, y: cy - 2.6 * scale))
                layer.stroke(brow, with: .color(Color(red: 0.16, green: 0.05, blue: 0.04)), style: StrokeStyle(lineWidth: 1.25 * scale, lineCap: .round))

            case .calmAlert, .curiousBlink, .cheekyWink:
                let blinkScaleY: CGFloat = temperament == .curiousBlink ? 0.35 : 1.0
                let ew = 3.8 * scale * xScale
                let eh = 4.2 * scale * blinkScaleY
                let eyeRect = CGRect(x: cx - ew * 0.5, y: cy - eh * 0.5, width: ew, height: eh)
                layer.fill(Path(ellipseIn: eyeRect), with: .color(Color(red: 0.12, green: 0.09, blue: 0.06)))
                if blinkScaleY > 0.5 {
                    let irisRect = eyeRect.insetBy(dx: 0.85 * scale * xScale, dy: 0.9 * scale)
                    layer.fill(Path(ellipseIn: irisRect), with: .color(Self.warmGold))
                    let catchlight = CGRect(x: cx - 0.9 * scale * xScale, y: cy - 1.2 * scale, width: 1.15 * scale * xScale, height: 1.15 * scale)
                    layer.fill(Path(ellipseIn: catchlight), with: .color(.white.opacity(0.92)))
                }
            }
        }
    }

    // MARK: - Layer D: Hair Clones (`毫毛分身` Mirroring Active Background Tasks)

    private func drawHairClones(in ctx: inout GraphicsContext, count: Int, rect: CGRect) {
        let baseRightX = rect.maxX + 8
        let baseY: CGFloat = layout.mode == .notchFused
            ? min(rect.minY + max(18, layout.safeAreaTop * 0.65), rect.maxY - 10)
            : rect.minY + min(16, rect.height * 0.5)

        for idx in 0..<count {
            let cx = baseRightX + CGFloat(idx) * 11.5
            let cy = baseY + CGFloat(idx % 2) * 1.5
            let r: CGFloat = 4.4
            let bodyRect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 1.9)
            // Mini ears
            ctx.fill(Path(ellipseIn: CGRect(x: cx - r - 1.6, y: cy - 1.8, width: 2.8, height: 3.4)), with: .color(Self.warmGold.opacity(0.75)))
            ctx.fill(Path(ellipseIn: CGRect(x: cx + r - 1.2, y: cy - 1.8, width: 2.8, height: 3.4)), with: .color(Self.warmGold.opacity(0.75)))
            // Mini obsidian head + golden fillet
            ctx.fill(Path(ellipseIn: bodyRect), with: .color(Color(red: 0.08, green: 0.13, blue: 0.12)))
            ctx.stroke(Path(ellipseIn: bodyRect), with: .color(Self.brightGold.opacity(0.82)), style: StrokeStyle(lineWidth: 0.85))
            var miniFillet = Path()
            miniFillet.move(to: CGPoint(x: cx - r * 0.82, y: cy - r * 0.35))
            miniFillet.addLine(to: CGPoint(x: cx + r * 0.82, y: cy - r * 0.35))
            ctx.stroke(miniFillet, with: .color(Self.brightGold), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
    }
}
