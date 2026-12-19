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
    var prefersHighFrameRate = true {
        didSet {
            if prefersHighFrameRate != oldValue {
                syncDisplayLinkFrameRate()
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
            created.preferredFrameRateRange = preferredFrameRateRange
            created.add(to: .main, forMode: .common)
            proxy = targetProxy
            link = created
            lastTimestamp = nil
        } else {
            syncDisplayLinkFrameRate()
        }
    }

    private var preferredFrameRateRange: CAFrameRateRange {
        prefersHighFrameRate
            ? CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            : CAFrameRateRange(minimum: 20, maximum: 30, preferred: 24)
    }

    private func syncDisplayLinkFrameRate() {
        link?.preferredFrameRateRange = preferredFrameRateRange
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
    let prefersHighFrameRate: Bool
    let onTick: (TimeInterval) -> Void

    func makeNSView(context: Context) -> WukongDisplayLinkHostView {
        let view = WukongDisplayLinkHostView(frame: .zero)
        view.onTick = onTick
        view.prefersHighFrameRate = prefersHighFrameRate
        view.isRunning = isRunning
        return view
    }

    func updateNSView(_ nsView: WukongDisplayLinkHostView, context: Context) {
        nsView.onTick = onTick
        nsView.prefersHighFrameRate = prefersHighFrameRate
        nsView.isRunning = isRunning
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

    @State private var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        let proj = projection
        let canAnimateContinuously = !reduceMotion
            && host.liveMonitoringEnabled
            && !host.isScreenAsleep
            && !host.isSessionInactive
            && !host.isPanelOccluded
            && !isLowPowerMode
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
        let prefersHighFrameRate = motion.needsWukongVSyncTick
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
            WukongVSyncDriver(isRunning: shouldTick, prefersHighFrameRate: prefersHighFrameRate) { dt in
                motion.stepWukongPhysics(
                    dt: dt,
                    isAudioWaveActive: audioActive,
                    isLiveExpressionActive: liveExpressionActive
                )
            }
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .onReceive(
                NotificationCenter.default
                    .publisher(for: .NSProcessInfoPowerStateDidChange)
                    .receive(on: DispatchQueue.main)
            ) { _ in
                let next = ProcessInfo.processInfo.isLowPowerModeEnabled
                if isLowPowerMode != next {
                    isLowPowerMode = next
                }
            }

            if proj.showsSomersaultCloud {
                let cloudSpan = min(124, max(60, liveIslandRect.width * 0.42))
                let fillOpacity = reduceTransparency ? 0.72 : 0.24
                IslandAnimatableSomersaultCloudView(
                    midX: liveIslandRect.midX,
                    anchorY: liveIslandRect.maxY - 1.5,
                    span: cloudSpan,
                    brightColor: Self.brightGold.opacity(fillOpacity),
                    warmColor: Self.warmGold.opacity(fillOpacity * 0.65)
                )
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
    ///
    /// Keeps a single persistent `RuyiUnifiedHorizontalStaffView` identity across `.dormant` (needle / progress morph),
    /// `.awake` / `.result` (awake shimmer), and `.compact` / `.expanded` (expanded frame / search ring) so the
    /// conserved Jingu Bang interpolates `(midX, anchorY, span, shaftThickness, ferruleLength, ferruleRadius, morphProgress)`
    /// in 120 Hz lockstep with `NotchIslandShape` and never detaches or teleports across `if/else` branch swaps.
    @ViewBuilder
    private func ruyiSpineOverlay(
        form: RuyiPropForm,
        rect: CGRect,
        belowNotchProgress: IslandWingStatusView.Indicator?
    ) -> some View {
        let showDormantProgressMorph = state == .dormant
            && !host.isWeftVisible
            && (form == .dormantNeedle || belowNotchProgress != nil)
        let isProgressMode = showDormantProgressMorph && (belowNotchProgress?.progress != nil)
        let clampedFill = isProgressMode
            ? min(1.0, max(0.0, belowNotchProgress?.progress ?? lastRuyiProgressValue))
            : lastRuyiProgressValue
        let activeTone = belowNotchProgress?.tone ?? lastRuyiProgressTone

        if showDormantProgressMorph
            || form == .dormantNeedle
            || form == .awakeShimmer
            || form == .expandedFrame
            || form == .searchRing {
            let spec: (y: CGFloat, span: CGFloat, thickness: CGFloat, ferruleLen: CGFloat, ferruleRad: CGFloat, opacity: Double) = {
                if isProgressMode {
                    return (
                        y: rect.maxY - 9.0,
                        span: max(84, rect.width - 28),
                        thickness: 5.4,
                        ferruleLen: 17.5,
                        ferruleRad: 4.1,
                        opacity: 0.99
                    )
                }
                if showDormantProgressMorph || form == .dormantNeedle {
                    return (
                        y: rect.maxY - 0.3,
                        span: min(92, rect.width * 0.60),
                        thickness: 2.5,
                        ferruleLen: 14.0,
                        ferruleRad: 2.8,
                        opacity: 0.90
                    )
                }
                if form == .awakeShimmer {
                    let inset: CGFloat = min(22, rect.width * 0.10)
                    return (
                        y: rect.maxY,
                        span: max(56, rect.width - inset * 2),
                        thickness: 3.4,
                        ferruleLen: 21.0,
                        ferruleRad: 3.9,
                        opacity: 0.98
                    )
                }
                return (
                    y: rect.maxY,
                    span: min(260, max(152, rect.width * 0.56)),
                    thickness: 2.4,
                    ferruleLen: 18.0,
                    ferruleRad: 3.0,
                    opacity: 0.94
                )
            }()

            RuyiUnifiedHorizontalStaffView(
                midX: rect.midX,
                anchorY: spec.y,
                span: spec.span,
                shaftThickness: spec.thickness,
                ferruleLength: spec.ferruleLen,
                ferruleRadius: spec.ferruleRad,
                opacity: spec.opacity,
                morphProgress: isProgressMode ? 1.0 : 0.0,
                fillProgress: clampedFill,
                maxCanvasWidth: layout.panelFrame.width,
                tone: activeTone
            )
            .accessibilityHidden(true)
            .accessibilityIdentifier(
                showDormantProgressMorph
                    ? (isProgressMode ? "island.dormant.belowNotchProgress" : "island.dormant.ruyiNeedle")
                    : "island.ruyiStaff"
            )
        } else {
            switch form {
            case .nineToothedRake, .goldenWeftBeam:
                EmptyView()

            case .audioWaveString:
                audioWaveStringLipView(rect: rect)

            case .fulcrumRake, .pillarBang:
                IslandAnimatableRuyiVerticalSpineView(
                    midX: rect.midX,
                    minY: rect.minY,
                    width: rect.width,
                    height: rect.height,
                    form: form,
                    mode: layout.mode,
                    safeAreaTop: layout.safeAreaTop,
                    hoveredDropZone: host.context.hoveredDropZone,
                    canvasSize: layout.panelFrame.size,
                    warmGold: Self.warmGold,
                    brightGold: Self.brightGold,
                    cinnabarWarn: Self.cinnabarWarn
                )

            case .dormantNeedle, .awakeShimmer, .expandedFrame, .searchRing:
                EmptyView()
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
            IslandAnimatableAudioWaveStringView(
                midX: rect.midX,
                anchorY: yPos,
                span: span,
                ferruleLength: ferruleLength,
                ferruleRadius: ferruleRadius,
                maxAmp: maxAmp,
                canvasHeight: canvasHeight,
                maxCanvasWidth: layout.panelFrame.width,
                isDormant: isDormant,
                reduceMotion: reduceMotion,
                phase: motion.wukongAudioPhase
            )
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
/// - Anchors Wukong's `(x, y)` center through a nonisolated `Animatable` `GeometryEffect` (`IslandAnimatablePointPositionEffect`)
///   so Wukong stays locked to the Island's animated left collar edge across all 120 Hz spring transitions (`SE-0470`).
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

    var body: some View {
        let basePillRect = layout.wukongCollarPillRect(hasDormantCollar: showDormantCollar)
        let isVisible = basePillRect != nil
        if isVisible || host.isWukongVisorEnabled {
            let isExternal = layout.externalCompanionRect != nil
            let stretchShiftX = isExternal ? 0 : (liveIslandRect.minX - layout.islandRect.minX)
            let stretchShiftY = isExternal ? 0 : (liveIslandRect.minY - layout.islandRect.minY)
            let fallbackAnchor = CGPoint(
                x: liveIslandRect.minX + IslandLayout.wukongCollarPillSize.width * 0.5 + 8,
                y: layout.mode == .notchFused
                    ? max(16, layout.safeAreaTop * 0.5)
                    : liveIslandRect.midY
            )
            let center = basePillRect.map {
                CGPoint(x: $0.midX + stretchShiftX, y: $0.midY + stretchShiftY)
            } ?? fallbackAnchor
            let fixedMidX = layout.islandRect.midX
            let offsetXFromMid = center.x - fixedMidX
            let effectiveVaultProgress = (reduceMotion || motion.wukongWingVaultDirection == 0) ? 1.0 : vaultProgress

            ZStack(alignment: .topLeading) {
                if !reduceMotion && isVisible && motion.wukongWingVaultDirection > 0 && effectiveVaultProgress < 0.97 {
                    WukongSomersaultRibbonArcCanvas(
                        progress: effectiveVaultProgress,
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
                        progress: effectiveVaultProgress,
                        direction: motion.wukongWingVaultDirection
                    )
                )
                .modifier(
                    IslandAnimatableRelativeCenterPinEffect(
                        fixedMidX: fixedMidX,
                        offsetXFromMid: offsetXFromMid,
                        y: center.y
                    )
                )
                .opacity(isVisible ? 1 : 0)
                .allowsHitTesting(isVisible)
            }
            .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .topLeading)
            .onChange(of: motion.wukongWingVaultDirection) { _, newDirection in
                if newDirection == 0 && vaultProgress < 1.0 {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        vaultProgress = 1.0
                    }
                }
            }
            .onChange(of: motion.wukongWingVaultToken) { _, _ in
                guard !reduceMotion, motion.wukongWingVaultDirection != 0 else { return }
                let entering = motion.wukongWingVaultDirection > 0
                vaultOrigin = CGPoint(
                    x: entering ? (center.x - 28) : (center.x + 28),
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

/// Pure-GPU nonisolated `Animatable` `GeometryEffect` (`SE-0470`) translating a top-leading child
/// vertically so its geometric center sits at `(fixedMidX, y)` inside the fixed-width canvas.
/// Keeps `fixedMidX` out of `animatableData` (matching `IslandMidXPinEffect` / `DormantGoldRimAnimatableView`)
/// so synchronous `IslandPanel.setFrame` horizontal shifts on detached displays never drift horizontally.
struct IslandAnimatableVerticalPinEffect: GeometryEffect {
    let fixedMidX: CGFloat
    var y: CGFloat

    nonisolated var animatableData: CGFloat {
        get { y }
        set { y = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(
                translationX: fixedMidX - size.width * 0.5,
                y: y - size.height * 0.5
            )
        )
    }
}

/// Pure-GPU nonisolated `Animatable` `GeometryEffect` (`SE-0470`) positioning Wukong's collar pill
/// at `(fixedMidX + offsetXFromMid, y)` so Wukong springs horizontally in lockstep with the Island's
/// left wing (`-width / 2 + leading`) while staying immune to synchronous `panel.setFrame` canvas shifts.
struct IslandAnimatableRelativeCenterPinEffect: GeometryEffect {
    let fixedMidX: CGFloat
    var offsetXFromMid: CGFloat
    var y: CGFloat

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(offsetXFromMid, y) }
        set {
            offsetXFromMid = newValue.first
            y = newValue.second
        }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(
            CGAffineTransform(
                translationX: fixedMidX + offsetXFromMid - size.width * 0.5,
                y: y - size.height * 0.5
            )
        )
    }
}

/// Nonisolated `Animatable` somersault cloud lip (`筋斗云`) anchored to the Island bottom edge at 120 Hz.
struct IslandAnimatableSomersaultCloudView: View, Animatable {
    let midX: CGFloat
    var anchorY: CGFloat
    var span: CGFloat
    let brightColor: Color
    let warmColor: Color

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(anchorY, span) }
        set {
            anchorY = newValue.first
            span = newValue.second
        }
    }

    var body: some View {
        let clampedSpan = max(16, span)
        Capsule(style: .continuous)
            .fill(
                LinearGradient(
                    colors: [brightColor, warmColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: clampedSpan, height: 8)
            .transaction { $0.animation = nil }
            .modifier(IslandAnimatableVerticalPinEffect(fixedMidX: midX, y: anchorY))
            .allowsHitTesting(false)
    }
}

/// Single conserved nonisolated `Animatable` horizontal Ruyi Jingu Bang (`如意金箍棒 · 单棒守恒`) bridging:
/// - Dormant resting bottom needle (`92 pt`),
/// - Dormant below-notch live progress ruler (`金箍变尺`),
/// - Awake / Result horizontal lip (`awakeShimmer`),
/// - Compact / Expanded bottom golden lip (`expandedFrame` / `searchRing`).
/// Keeps a constant canvas width (`maxCanvasWidth`) and positions vertically/horizontally via
/// `IslandAnimatableVerticalPinEffect` so zero SwiftUI `Canvas` `.frame()` layout invalidation occurs
/// during 120 Hz Island spring morphs, and the staff never detaches from the Island's bottom rim.
struct RuyiUnifiedHorizontalStaffView: View, Animatable {
    let midX: CGFloat
    var anchorY: CGFloat
    var span: CGFloat
    var shaftThickness: CGFloat
    var ferruleLength: CGFloat
    var ferruleRadius: CGFloat
    var opacity: Double
    var morphProgress: Double
    var fillProgress: Double
    let maxCanvasWidth: CGFloat
    let tone: JadeDeclarativeTone

    nonisolated var animatableData: AnimatablePair<
        AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>,
        AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<Double, AnimatablePair<Double, Double>>>
    > {
        get {
            AnimatablePair(
                AnimatablePair(anchorY, AnimatablePair(span, shaftThickness)),
                AnimatablePair(
                    AnimatablePair(ferruleLength, ferruleRadius),
                    AnimatablePair(opacity, AnimatablePair(morphProgress, fillProgress))
                )
            )
        }
        set {
            anchorY = newValue.first.first
            span = newValue.first.second.first
            shaftThickness = newValue.first.second.second
            ferruleLength = newValue.second.first.first
            ferruleRadius = newValue.second.first.second
            opacity = newValue.second.second.first
            morphProgress = newValue.second.second.second.first
            fillProgress = newValue.second.second.second.second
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
        let clampedMorph = CGFloat(min(1.0, max(0.0, morphProgress)))
        let rodSpan = max(24, span)
        let clampedOpacity = min(1.0, max(0.0, opacity))

        if clampedMorph <= 0.004 {
            RuyiStraightStaffGPURepresentable(
                midX: midX,
                anchorY: anchorY,
                span: rodSpan,
                shaftThickness: max(1.5, shaftThickness),
                ferruleLength: max(8.0, ferruleLength),
                ferruleRadius: max(2.0, ferruleRadius),
                opacity: clampedOpacity
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transaction { $0.animation = nil }
            .allowsHitTesting(false)
        } else {
            let canvasWidth = max(340, min(maxCanvasWidth, max(340, rodSpan + 36)))
            Canvas(rendersAsynchronously: false) { ctx, size in
                let cy = size.height * 0.5
                let cx = size.width * 0.5
                let from = CGPoint(x: cx - rodSpan * 0.5, y: cy)
                let to = CGPoint(x: cx + rodSpan * 0.5, y: cy)
                RuyiStaffCanvasRenderer.drawProgressStaff(
                    in: &ctx,
                    from: from,
                    to: to,
                    morphProgress: clampedMorph,
                    fillProgress: CGFloat(min(1.0, max(0.0, fillProgress))),
                    fillColors: fillColors,
                    isMuted: tone == .muted,
                    shaftThickness: max(1.5, shaftThickness),
                    ferruleLength: max(8.0, ferruleLength),
                    ferruleRadius: max(2.0, ferruleRadius),
                    opacity: clampedOpacity
                )
            }
            .frame(width: canvasWidth, height: 26)
            .transaction { $0.animation = nil }
            .modifier(IslandAnimatableVerticalPinEffect(fixedMidX: midX, y: anchorY))
            .allowsHitTesting(false)
        }
    }
}

/// Pure-GPU CoreAnimation host for the horizontal resting Ruyi Jingu Bang (`morphProgress == 0`).
/// Keeps zero `Canvas` / `RBLayer` IOSurface allocations during 120 Hz Island spring morphs by updating
/// `CALayer` / `CAGradientLayer` frames directly via `CATransaction.setDisableActions(true)`, while
/// caching the sculpted cloud-scroll golden end-hoop sprite once per quantized `(length, radius)`.
private struct RuyiStraightStaffGPURepresentable: NSViewRepresentable {
    let midX: CGFloat
    let anchorY: CGFloat
    let span: CGFloat
    let shaftThickness: CGFloat
    let ferruleLength: CGFloat
    let ferruleRadius: CGFloat
    let opacity: Double

    func makeNSView(context: Context) -> RuyiStraightStaffGPUNSView {
        let view = RuyiStraightStaffGPUNSView()
        view.update(
            midX: midX,
            anchorY: anchorY,
            span: span,
            shaftThickness: shaftThickness,
            ferruleLength: ferruleLength,
            ferruleRadius: ferruleRadius,
            opacity: opacity
        )
        return view
    }

    func updateNSView(_ nsView: RuyiStraightStaffGPUNSView, context: Context) {
        nsView.update(
            midX: midX,
            anchorY: anchorY,
            span: span,
            shaftThickness: shaftThickness,
            ferruleLength: ferruleLength,
            ferruleRadius: ferruleRadius,
            opacity: opacity
        )
    }
}

@MainActor
private final class RuyiStraightStaffGPUNSView: NSView {
    private struct HoopCacheKey: Hashable {
        let lengthHalfPt: Int
        let radiusHalfPt: Int
    }

    private struct CachedHoopSprite {
        let image: CGImage
        let size: CGSize
    }

    private static var hoopCache: [HoopCacheKey: CachedHoopSprite] = [:]

    private let containerLayer = CALayer()
    private let shadowLayer = CALayer()
    private let shaftLayer = CAGradientLayer()
    private let ridgeLayer = CAGradientLayer()
    private let leftNodeLayer = CAGradientLayer()
    private let rightNodeLayer = CAGradientLayer()
    private let leftHoopLayer = CALayer()
    private let rightHoopLayer = CALayer()

    private var lastKey: HoopCacheKey?
    private var lastState: (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, Double)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false

        shadowLayer.backgroundColor = NSColor.black.withAlphaComponent(0.42).cgColor

        shaftLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        shaftLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        shaftLayer.locations = [0.0, 0.34, 0.78, 1.0]
        shaftLayer.colors = [
            NSColor(red: 204.0 / 255.0, green: 98.0 / 255.0, blue: 62.0 / 255.0, alpha: 0.95).cgColor,
            NSColor(red: 126.0 / 255.0, green: 42.0 / 255.0, blue: 33.0 / 255.0, alpha: 1.0).cgColor,
            NSColor(red: 26.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0, alpha: 1.0).cgColor,
            NSColor(red: 146.0 / 255.0, green: 108.0 / 255.0, blue: 46.0 / 255.0, alpha: 0.65).cgColor,
        ]

        ridgeLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        ridgeLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        ridgeLayer.locations = [0.0, 0.5, 1.0]
        ridgeLayer.colors = [
            NSColor(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0, alpha: 0.55).cgColor,
            NSColor(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0, alpha: 0.92).cgColor,
            NSColor(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0, alpha: 0.55).cgColor,
        ]

        let nodeColors: [CGColor] = [
            NSColor(red: 246.0 / 255.0, green: 223.0 / 255.0, blue: 170.0 / 255.0, alpha: 1.0).cgColor,
            NSColor(red: 223.0 / 255.0, green: 184.0 / 255.0, blue: 108.0 / 255.0, alpha: 1.0).cgColor,
            NSColor(red: 146.0 / 255.0, green: 108.0 / 255.0, blue: 46.0 / 255.0, alpha: 1.0).cgColor,
        ]
        for node in [leftNodeLayer, rightNodeLayer] {
            node.startPoint = CGPoint(x: 0.5, y: 0.0)
            node.endPoint = CGPoint(x: 0.5, y: 1.0)
            node.colors = nodeColors
            node.cornerRadius = 0.9
        }

        leftHoopLayer.contentsGravity = .resize
        leftHoopLayer.contentsScale = 2.0
        rightHoopLayer.contentsGravity = .resize
        rightHoopLayer.contentsScale = 2.0
        rightHoopLayer.transform = CATransform3DMakeScale(-1.0, 1.0, 1.0)

        containerLayer.addSublayer(shadowLayer)
        containerLayer.addSublayer(shaftLayer)
        containerLayer.addSublayer(ridgeLayer)
        containerLayer.addSublayer(leftNodeLayer)
        containerLayer.addSublayer(rightNodeLayer)
        containerLayer.addSublayer(leftHoopLayer)
        containerLayer.addSublayer(rightHoopLayer)
        layer?.addSublayer(containerLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private static func cachedHoopSprite(length: CGFloat, radius: CGFloat) -> (HoopCacheKey, CachedHoopSprite?) {
        let lenQ = max(12, Int((length * 2.0).rounded()))
        let radQ = max(4, Int((radius * 2.0).rounded()))
        let key = HoopCacheKey(lengthHalfPt: lenQ, radiusHalfPt: radQ)
        if let cached = hoopCache[key] {
            return (key, cached)
        }
        let qLen = CGFloat(lenQ) * 0.5
        let qRad = CGFloat(radQ) * 0.5
        let spriteW = ceil(qLen * 1.45 + 6.0)
        let spriteH = ceil(qRad * 3.4 + 6.0)
        let canvas = Canvas(rendersAsynchronously: false) { ctx, size in
            RuyiStaffCanvasRenderer.drawSculptedGoldenEndHoop(
                in: &ctx,
                center: CGPoint(x: size.width * 0.5, y: size.height * 0.5),
                tangentRadians: 0,
                pointsLeftOutward: true,
                length: qLen,
                radius: qRad,
                opacity: 1.0,
                showCloudScroll: true
            )
        }
        .frame(width: spriteW, height: spriteH)
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else {
            return (key, nil)
        }
        let sprite = CachedHoopSprite(image: cgImage, size: CGSize(width: spriteW, height: spriteH))
        if hoopCache.count > 24 {
            hoopCache.removeAll(keepingCapacity: true)
        }
        hoopCache[key] = sprite
        return (key, sprite)
    }

    func update(
        midX: CGFloat,
        anchorY: CGFloat,
        span: CGFloat,
        shaftThickness: CGFloat,
        ferruleLength: CGFloat,
        ferruleRadius: CGFloat,
        opacity: Double
    ) {
        if let prev = lastState,
           abs(prev.0 - midX) < 0.05,
           abs(prev.1 - anchorY) < 0.05,
           abs(prev.2 - span) < 0.05,
           abs(prev.3 - shaftThickness) < 0.02,
           abs(prev.4 - ferruleLength) < 0.05,
           abs(prev.5 - ferruleRadius) < 0.02,
           abs(prev.6 - opacity) < 0.005 {
            return
        }
        lastState = (midX, anchorY, span, shaftThickness, ferruleLength, ferruleRadius, opacity)

        let length = max(4.0, span)
        let clampedFerruleLen = min(ferruleLength, length * 0.34)
        let halfShaft = max(2.0, length * 0.5 - clampedFerruleLen * 0.35)
        let halfThick = shaftThickness * 0.5
        let endAnchorX = length * 0.5 - clampedFerruleLen * 0.48
        let (hoopKey, sprite) = Self.cachedHoopSprite(length: clampedFerruleLen, radius: ferruleRadius)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        containerLayer.opacity = Float(min(1.0, max(0.0, opacity)))

        shadowLayer.frame = CGRect(
            x: midX - length * 0.5 - 1.0,
            y: anchorY - halfThick + 1.1,
            width: length + 2.0,
            height: shaftThickness + 1.8
        )
        shadowLayer.cornerRadius = (shaftThickness + 1.8) * 0.5

        shaftLayer.frame = CGRect(
            x: midX - halfShaft,
            y: anchorY - halfThick,
            width: halfShaft * 2.0,
            height: shaftThickness
        )
        shaftLayer.cornerRadius = halfThick

        let ridgeH = max(0.65, shaftThickness * 0.24)
        let ridgeW = max(0, (halfShaft - 2.0) * 2.0)
        ridgeLayer.frame = CGRect(
            x: midX - ridgeW * 0.5,
            y: anchorY - halfThick * 0.42 - ridgeH * 0.5,
            width: ridgeW,
            height: ridgeH
        )
        ridgeLayer.cornerRadius = ridgeH * 0.5

        let showNodes = length >= 72.0
        leftNodeLayer.isHidden = !showNodes
        rightNodeLayer.isHidden = !showNodes
        if showNodes {
            let nodeOffset = min(14.0, halfShaft * 0.22)
            let nodeY = anchorY - halfThick - 0.35
            let nodeH = shaftThickness + 0.7
            leftNodeLayer.frame = CGRect(x: midX - nodeOffset - 0.9, y: nodeY, width: 1.8, height: nodeH)
            rightNodeLayer.frame = CGRect(x: midX + nodeOffset - 0.9, y: nodeY, width: 1.8, height: nodeH)
        }

        if let sprite {
            if lastKey != hoopKey {
                lastKey = hoopKey
                leftHoopLayer.contents = sprite.image
                rightHoopLayer.contents = sprite.image
                leftHoopLayer.bounds = CGRect(origin: .zero, size: sprite.size)
                rightHoopLayer.bounds = CGRect(origin: .zero, size: sprite.size)
            }
            leftHoopLayer.isHidden = false
            rightHoopLayer.isHidden = false
            leftHoopLayer.position = CGPoint(x: midX - endAnchorX, y: anchorY)
            rightHoopLayer.position = CGPoint(x: midX + endAnchorX, y: anchorY)
        } else {
            leftHoopLayer.isHidden = true
            rightHoopLayer.isHidden = true
        }

        CATransaction.commit()
    }
}

/// Nonisolated `Animatable` acoustic wave string lip (`琴弦金箍棒`) interpolating `(anchorY, span)` in lockstep with `NotchIslandShape`.
struct IslandAnimatableAudioWaveStringView: View, Animatable {
    let midX: CGFloat
    var anchorY: CGFloat
    var span: CGFloat
    var ferruleLength: CGFloat
    var ferruleRadius: CGFloat
    var maxAmp: CGFloat
    let canvasHeight: CGFloat
    let maxCanvasWidth: CGFloat
    let isDormant: Bool
    let reduceMotion: Bool
    let phase: CGFloat

    nonisolated var animatableData: AnimatablePair<
        CGFloat,
        AnimatablePair<CGFloat, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>>
    > {
        get {
            AnimatablePair(
                anchorY,
                AnimatablePair(span, AnimatablePair(ferruleLength, AnimatablePair(ferruleRadius, maxAmp)))
            )
        }
        set {
            anchorY = newValue.first
            span = newValue.second.first
            ferruleLength = newValue.second.second.first
            ferruleRadius = newValue.second.second.second.first
            maxAmp = newValue.second.second.second.second
        }
    }

    var body: some View {
        let clampedSpan = max(32, span)
        let canvasWidth = max(340, min(maxCanvasWidth, clampedSpan + 36))
        Canvas(rendersAsynchronously: false) { ctx, size in
            let cy = size.height * 0.5
            let cx = size.width * 0.5
            let x0 = cx - clampedSpan * 0.5
            let x1 = cx + clampedSpan * 0.5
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

            ctx.stroke(
                primaryWave.offsetBy(dx: 0, dy: 1.15),
                with: .color(Color.black.opacity(0.42)),
                style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round)
            )
            ctx.stroke(
                primaryWave,
                with: .color(RuyiStaffCanvasRenderer.burnishedGold.opacity(0.30)),
                style: StrokeStyle(lineWidth: 5.2, lineCap: .round, lineJoin: .round)
            )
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
            ctx.stroke(
                primaryWave.offsetBy(dx: 0, dy: -0.6),
                with: .color(RuyiStaffCanvasRenderer.champagneGold.opacity(0.94)),
                style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round)
            )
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
        .frame(width: canvasWidth, height: 24)
        .transaction { $0.animation = nil }
        .modifier(IslandAnimatableVerticalPinEffect(fixedMidX: midX, y: anchorY))
        .allowsHitTesting(false)
    }
}

/// Nonisolated `Animatable` vertical Ruyi spine (`fulcrumRake` in Drop Dock / `pillarBang` in Error state).
struct IslandAnimatableRuyiVerticalSpineView: View, Animatable {
    let midX: CGFloat
    var minY: CGFloat
    var width: CGFloat
    var height: CGFloat
    let form: RuyiPropForm
    let mode: IslandFusionMode
    let safeAreaTop: CGFloat
    let hoveredDropZone: IslandDropZone?
    let canvasSize: CGSize
    let warmGold: Color
    let brightGold: Color
    let cinnabarWarn: Color

    nonisolated var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(minY, AnimatablePair(width, height))
        }
        set {
            minY = newValue.first
            width = newValue.second.first
            height = newValue.second.second
        }
    }

    var body: some View {
        let rect = CGRect(x: midX - width * 0.5, y: minY, width: max(0, width), height: max(0, height))
        Canvas(rendersAsynchronously: false) { ctx, _ in
            switch form {
            case .fulcrumRake:
                let splitX = rect.minX + 14 + max(120, rect.width - 36) * 0.60 + 4
                let topY = rect.minY + (mode == .notchFused ? max(28, safeAreaTop) + 8 : 12)
                let bottomY = min(rect.maxY - 14, topY + 54)
                guard bottomY > topY + 6 else { return }
                let tilt: CGFloat = switch hoveredDropZone {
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
                    layer.stroke(beam, with: .color(brightGold), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                    for idx in 0..<9 {
                        let tx = -9.2 + CGFloat(idx) * 2.3
                        var tine = Path()
                        tine.move(to: CGPoint(x: tx, y: -halfH + 5.4))
                        tine.addLine(to: CGPoint(x: tx, y: -halfH + 0.6))
                        layer.stroke(tine, with: .color(warmGold), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
                    }
                }

            case .pillarBang:
                let px = rect.maxX - 18
                let topY = rect.minY + (mode == .notchFused ? max(28, safeAreaTop) + 8 : 10)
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
                ctx.fill(Path(ellipseIn: dotRect), with: .color(cinnabarWarn))

            default:
                return
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
    }
}
