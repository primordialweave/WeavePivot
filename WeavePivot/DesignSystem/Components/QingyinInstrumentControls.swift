import AppKit
import QuartzCore
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Tension Soundstring (`张力金弦` — 0% CPU WindowServer GPU Standing Wave + Direct Pluck Scrubber)

enum QingyinSoundstringAppearance: Equatable, Sendable {
    /// Obsidian Gold dual-filament standing acoustic wave between twin gold tuning pegs (`2×1`, `2×2`, Compartment).
    case obsidianWave(showRulerTicks: Bool, largeRightCap: Bool = false)
    /// Song Celadon recessed glass channel with smooth-to-braided champagne-gold string & tactile gold slider bead (`4×1`, `4×2`).
    case celadonBraidedChannel
}

/// Interactive horizontal acoustic tension string that unifies playback progress, standing-wave feedback,
/// and direct pointer scrubbing.
///
/// Performance contract (`MOTION_STANDARD.md`):
/// - Idle/Paused: static taut metallic wire (`0 fps`, `0.0%` CPU).
/// - Playing: WindowServer GPU `CAKeyframeAnimation` on `CAShapeLayer.path` + `CAGradientLayer` node glow (`0.0%` app CPU).
/// - Hover/Drag: real-time string pluck deflection toward the pointer with spring release on commit.
struct QingyinTensionSoundstringView: View {
    let progressFraction: Double
    let isPlaying: Bool
    let isInteractive: Bool
    let isScrubbing: Bool
    let appearance: QingyinSoundstringAppearance
    let style: QingyinInstrumentStyle
    let reduceMotion: Bool
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: (Double) -> Void

    @State private var hoverFraction: Double?
    @State private var dragPluckOffset: Double = 0

    private var clampedProgress: Double { max(0.0, min(1.0, progressFraction)) }

    var body: some View {
        switch appearance {
        case .obsidianWave(let showRulerTicks, let largeRightCap):
            obsidianWaveBody(showRulerTicks: showRulerTicks, isHeroBottomBar: largeRightCap)
        case .celadonBraidedChannel:
            celadonBraidedBody
        }
    }

    // MARK: - Obsidian Gold Standing Acoustic Wave (`2×1` / `2×2` / Independent Compartment)

    private func obsidianWaveBody(showRulerTicks: Bool, isHeroBottomBar: Bool) -> some View {
        VStack(spacing: showRulerTicks ? 3 : 0) {
            GeometryReader { proxy in
                let width = max(24, proxy.size.width)
                let height = max(18, proxy.size.height)
                let pinInset: CGFloat = 6
                let activeSpan = max(12, width - pinInset * 2)

                ZStack {
                    // Pure GPU WindowServer standing-wave & harmonic overtone filaments
                    ObsidianSoundstringLayerRepresentable(
                        progress: clampedProgress,
                        isPlaying: isPlaying && !reduceMotion,
                        pluckX: isScrubbing ? clampedProgress : hoverFraction,
                        pluckStrength: isScrubbing ? dragPluckOffset : (hoverFraction != nil ? 0.14 : 0),
                        goldLight: NSColor(style.goldLight),
                        goldMid: NSColor(style.goldMid),
                        goldDeep: NSColor(style.goldDeep),
                        amberGlow: NSColor(style.goldAmberGlow),
                        unplayedWire: NSColor(style.wireUnplayed)
                    )
                    .allowsHitTesting(false)

                    // Left & right machined champagne-gold tuning pegs (`金轸`)
                    HStack {
                        machinedGoldPin(diameter: showRulerTicks ? 6.0 : 5.2)
                        Spacer(minLength: 0)
                        machinedGoldPin(diameter: showRulerTicks ? 6.0 : (isHeroBottomBar ? 9.6 : 5.2))
                    }
                    .padding(.horizontal, 1.5)
                    .allowsHitTesting(false)
                }
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                .jadeCursor(.grabbing, isActive: isInteractive && isScrubbing)
                .jadeCursor(.pointer, isActive: isInteractive && hoverFraction != nil && !isScrubbing)
                .onContinuousHover { phase in
                    guard isInteractive else {
                        hoverFraction = nil
                        return
                    }
                    switch phase {
                    case .active(let location):
                        hoverFraction = max(0, min(1, Double((location.x - pinInset) / activeSpan)))
                    case .ended:
                        hoverFraction = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard isInteractive else { return }
                            let rawX = (value.location.x - pinInset) / activeSpan
                            let fraction = max(0.0, min(1.0, Double(rawX)))
                            let halfHeight = max(CGFloat(8), height * 0.5)
                            let rawY = (value.location.y - height * 0.5) / halfHeight
                            let verticalNorm = Double(rawY)
                            dragPluckOffset = max(-0.85, min(0.85, verticalNorm))
                            onScrubChanged(fraction)
                        }
                        .onEnded { value in
                            guard isInteractive else { return }
                            let rawX = (value.location.x - pinInset) / activeSpan
                            let fraction = max(0.0, min(1.0, Double(rawX)))
                            dragPluckOffset = 0
                            onScrubEnded(fraction)
                        }
                )
            }
            .frame(height: showRulerTicks ? 28 : 22)

            if showRulerTicks {
                QingyinSoundstringRuler(style: style)
                    .frame(height: 8)
                    .padding(.horizontal, 12)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Song Celadon Recessed Channel + Smooth-to-Braided Champagne Gold String + Tactile Bead (`4×1` / `4×2`)

    private var celadonBraidedBody: some View {
        GeometryReader { proxy in
            let width = max(48, proxy.size.width)
            let channelHeight: CGFloat = 18
            let endInset: CGFloat = 11
            let usableSpan = max(12, width - endInset * 2)
            let beadX = endInset + usableSpan * CGFloat(clampedProgress)

            ZStack(alignment: .leading) {
                // Deeply carved Song celadon porcelain channel (clipped top inner shadow + luminous lower chamfer, zero `.shadow(.inner)`)
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: style.channelTop.opacity(0.92), location: 0.0),
                                .init(color: style.channelTop.opacity(0.62), location: 0.28),
                                .init(color: style.channelBottom.opacity(0.76), location: 0.78),
                                .init(color: style.channelBottom.opacity(0.92), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [style.channelRimDark.opacity(0.72), style.channelRimDark.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(height: 5.5)
                    }
                    .clipShape(Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [style.channelRimDark, style.channelRimDark.opacity(0.28), style.channelRimLight],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.0
                            )
                    )
                    .frame(height: channelHeight)

                // Smooth polished gold rod (left of gold bead) + tightly twisted braided gold wire (right of gold bead)
                Canvas { context, size in
                    let midY = size.height * 0.5
                    let startX = endInset
                    let endX = size.width - endInset
                    let splitX = max(startX, min(endX, beadX))

                    // Soft cast shadow falling onto porcelain channel floor
                    var shadowPath = Path()
                    shadowPath.move(to: CGPoint(x: startX, y: midY + 1.85))
                    shadowPath.addLine(to: CGPoint(x: endX, y: midY + 1.85))
                    context.stroke(shadowPath, with: .color(style.tonearmShadow.opacity(0.62)), lineWidth: 2.35)

                    // Left played taut cylindrical champagne-gold rod (bronze base -> bright specular top filament)
                    var playedPath = Path()
                    playedPath.move(to: CGPoint(x: startX, y: midY))
                    playedPath.addLine(to: CGPoint(x: splitX, y: midY))
                    context.stroke(
                        playedPath,
                        with: .linearGradient(
                            Gradient(colors: [style.goldDeep, style.goldLight, style.goldMid, style.goldDeep]),
                            startPoint: CGPoint(x: startX, y: midY - 1.3),
                            endPoint: CGPoint(x: startX, y: midY + 1.3)
                        ),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    var playedHi = Path()
                    playedHi.move(to: CGPoint(x: startX, y: midY - 0.55))
                    playedHi.addLine(to: CGPoint(x: splitX, y: midY - 0.55))
                    context.stroke(
                        playedHi,
                        with: .color(Color.white.opacity(0.62)),
                        style: StrokeStyle(lineWidth: 0.62, lineCap: .round)
                    )

                    // Right unplayed tightly spun braided gold acoustic wire
                    if endX - splitX > 2 {
                        var coreWire = Path()
                        coreWire.move(to: CGPoint(x: splitX, y: midY))
                        coreWire.addLine(to: CGPoint(x: endX, y: midY))
                        context.stroke(coreWire, with: .color(style.goldDeep.opacity(0.52)), lineWidth: 2.2)

                        var braidHighlight = Path()
                        var braidCrevice = Path()
                        let step: CGFloat = 2.65
                        var x = splitX
                        while x < endX - 1.2 {
                            let x2 = min(endX, x + step)
                            braidHighlight.move(to: CGPoint(x: x, y: midY - 1.05))
                            braidHighlight.addLine(to: CGPoint(x: x2, y: midY + 1.05))
                            braidCrevice.move(to: CGPoint(x: x + step * 0.48, y: midY - 1.05))
                            braidCrevice.addLine(to: CGPoint(x: min(endX, x2 + step * 0.48), y: midY + 1.05))
                            x += step
                        }
                        context.stroke(braidCrevice, with: .color(style.goldDeep.opacity(0.68)), lineWidth: 0.78)
                        context.stroke(braidHighlight, with: .color(style.goldLight.opacity(0.92)), lineWidth: 0.88)
                    }
                }
                .frame(height: channelHeight)
                .allowsHitTesting(false)

                // Twin end gold pegs (`金轸` — refined delicate pegs matching Image 3)
                HStack {
                    machinedGoldPin(diameter: 5.4)
                    Spacer(minLength: 0)
                    machinedGoldPin(diameter: 5.4)
                }
                .padding(.horizontal, endInset - 2.7)
                .allowsHitTesting(false)

                // Sculpted 3D satin champagne-gold tactile slider bead (`金珠`)
                let beadSize: CGFloat = isScrubbing ? 12.8 : 11.4
                machinedGoldPin(diameter: beadSize)
                    .shadow(color: style.tonearmShadow.opacity(0.82), radius: 2.8, x: 0.9, y: 1.9)
                    .offset(x: beadX - beadSize * 0.5)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .jadeCursor(.grabbing, isActive: isInteractive && isScrubbing)
            .jadeCursor(.pointer, isActive: isInteractive && !isScrubbing)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard isInteractive else { return }
                        let fraction = max(0, min(1, Double((value.location.x - endInset) / usableSpan)))
                        onScrubChanged(fraction)
                    }
                    .onEnded { value in
                        guard isInteractive else { return }
                        let fraction = max(0, min(1, Double((value.location.x - endInset) / usableSpan)))
                        onScrubEnded(fraction)
                    }
            )
        }
        .frame(height: 22)
    }

    private func machinedGoldPin(diameter: CGFloat) -> some View {
        ZStack {
            // Recessed seating socket shadow
            Circle()
                .fill(style.isCeladon ? style.tonearmShadow.opacity(0.40) : Color.black.opacity(0.78))
                .frame(width: diameter + 1.5, height: diameter + 1.5)
                .offset(x: 0.4, y: 0.7)

            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: style.goldLight, location: 0.0),
                            .init(color: style.goldMid, location: 0.52),
                            .init(color: style.goldDeep, location: 0.96)
                        ],
                        center: UnitPoint(x: 0.32, y: 0.30),
                        startRadius: 0.2,
                        endRadius: diameter * 0.76
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay(
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [style.goldLight.opacity(0.65), style.goldDeep.opacity(0.72)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.6
                        )
                )
        }
        .frame(width: diameter, height: diameter)
    }
}

/// Delicate vignetted horological brass graduation ruler under the `2×1` Tension Soundstring (`Image 2 · 2×1`).
private struct QingyinSoundstringRuler: View {
    let style: QingyinInstrumentStyle

    var body: some View {
        Canvas { context, size in
            let tickCount = 29
            for idx in 0..<tickCount {
                let t = CGFloat(idx) / CGFloat(tickCount - 1)
                let x = t * size.width
                let isMajor = idx == 0 || idx == tickCount - 1 || idx % 7 == 0
                let h: CGFloat = isMajor ? size.height : size.height * 0.52
                let topY = (size.height - h) * 0.5
                let edgeFade = 1.0 - pow(abs(Double(t) - 0.5) * 2.0, 1.8) * 0.45
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: topY))
                tick.addLine(to: CGPoint(x: x, y: topY + h))
                let baseAlpha = isMajor ? 0.68 : 0.30
                context.stroke(
                    tick,
                    with: .color((isMajor ? style.goldLight : style.goldMid).opacity(baseAlpha * edgeFade)),
                    lineWidth: isMajor ? 0.9 : 0.6
                )
            }
        }
    }
}

// MARK: - WindowServer GPU Standing-Wave Layer (`0.0%` App CPU)

private struct ObsidianSoundstringLayerRepresentable: NSViewRepresentable {
    let progress: Double
    let isPlaying: Bool
    let pluckX: Double?
    let pluckStrength: Double
    let goldLight: NSColor
    let goldMid: NSColor
    let goldDeep: NSColor
    let amberGlow: NSColor
    let unplayedWire: NSColor

    func makeNSView(context: Context) -> ObsidianSoundstringNSView {
        let view = ObsidianSoundstringNSView(frame: .zero)
        view.configure(
            progress: progress,
            isPlaying: isPlaying,
            pluckX: pluckX,
            pluckStrength: pluckStrength,
            goldLight: goldLight,
            goldMid: goldMid,
            goldDeep: goldDeep,
            amberGlow: amberGlow,
            unplayedWire: unplayedWire
        )
        return view
    }

    func updateNSView(_ nsView: ObsidianSoundstringNSView, context: Context) {
        nsView.configure(
            progress: progress,
            isPlaying: isPlaying,
            pluckX: pluckX,
            pluckStrength: pluckStrength,
            goldLight: goldLight,
            goldMid: goldMid,
            goldDeep: goldDeep,
            amberGlow: amberGlow,
            unplayedWire: unplayedWire
        )
    }

    static func dismantleNSView(_ nsView: ObsidianSoundstringNSView, coordinator: ()) {
        nsView.stopAnimations()
    }
}

@MainActor
private final class ObsidianSoundstringNSView: NSView {
    private static let primaryWaveKey = "weave.qingyin.stringWavePrimary"
    private static let secondaryWaveKey = "weave.qingyin.stringWaveSecondary"
    private static let glowPulseKey = "weave.qingyin.stringGlowPulse"

    private let baseRailLayer = CAShapeLayer()
    private let harmonicLayer = CAShapeLayer()
    private let primaryWaveLayer = CAShapeLayer()
    private let glowOrbLayer = CAGradientLayer()
    private let axialFlareLayer = CAGradientLayer()

    private var progress: Double = 0.35
    private var isPlaying = false
    private var pluckX: Double?
    private var pluckStrength: Double = 0
    private var goldLightColor: NSColor = .systemYellow
    private var goldMidColor: NSColor = .systemYellow
    private var amberGlowColor: NSColor = .systemOrange
    private var unplayedColor: NSColor = .gray
    private var lastLayoutSize: CGSize = .zero
    private var lastVisualSignature: Int = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.backgroundColor = NSColor.clear.cgColor

        baseRailLayer.fillColor = nil
        baseRailLayer.lineCap = .round
        baseRailLayer.lineWidth = 0.75

        harmonicLayer.fillColor = nil
        harmonicLayer.lineCap = .round
        harmonicLayer.lineWidth = 0.72

        primaryWaveLayer.fillColor = nil
        primaryWaveLayer.lineCap = .round
        primaryWaveLayer.lineWidth = 1.35
        primaryWaveLayer.shadowOpacity = 0.72
        primaryWaveLayer.shadowRadius = 4.2
        primaryWaveLayer.shadowOffset = .zero

        glowOrbLayer.type = .radial
        glowOrbLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowOrbLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        glowOrbLayer.locations = [0.0, 0.30, 1.0]

        axialFlareLayer.type = .radial
        axialFlareLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        axialFlareLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        axialFlareLayer.locations = [0.0, 0.38, 1.0]

        layer?.addSublayer(baseRailLayer)
        layer?.addSublayer(harmonicLayer)
        layer?.addSublayer(primaryWaveLayer)
        layer?.addSublayer(glowOrbLayer)
        layer?.addSublayer(axialFlareLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard bounds.size != lastLayoutSize else { return }
        lastLayoutSize = bounds.size
        rebuildGeometryAndAnimations(force: true)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        rebuildGeometryAndAnimations(force: true)
    }

    func configure(
        progress: Double,
        isPlaying: Bool,
        pluckX: Double?,
        pluckStrength: Double,
        goldLight: NSColor,
        goldMid: NSColor,
        goldDeep: NSColor,
        amberGlow: NSColor,
        unplayedWire: NSColor
    ) {
        self.progress = max(0, min(1, progress))
        self.isPlaying = isPlaying
        self.pluckX = pluckX
        self.pluckStrength = pluckStrength
        self.goldLightColor = goldLight
        self.goldMidColor = goldMid
        self.amberGlowColor = amberGlow
        self.unplayedColor = unplayedWire
        _ = goldDeep

        var hasher = Hasher()
        hasher.combine(Int((self.progress * 140).rounded()))
        hasher.combine(isPlaying)
        hasher.combine(pluckX.map { Int(($0 * 80).rounded()) })
        hasher.combine(Int((pluckStrength * 40).rounded()))
        let sig = hasher.finalize()
        if sig != lastVisualSignature {
            lastVisualSignature = sig
            rebuildGeometryAndAnimations(force: false)
        }
    }

    func stopAnimations() {
        primaryWaveLayer.removeAllAnimations()
        harmonicLayer.removeAllAnimations()
        glowOrbLayer.removeAllAnimations()
        axialFlareLayer.removeAllAnimations()
    }

    private func rebuildGeometryAndAnimations(force: Bool) {
        let size = bounds.size
        guard size.width > 12, size.height > 6 else { return }
        _ = force

        let inset: CGFloat = 6
        let usableW = max(8, size.width - inset * 2)
        let midY = size.height * 0.5
        let amp = min(size.height * 0.36, 9.5)
        let nodeX = inset + usableW * CGFloat(progress)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        baseRailLayer.frame = bounds
        harmonicLayer.frame = bounds
        primaryWaveLayer.frame = bounds

        baseRailLayer.strokeColor = unplayedColor.cgColor
        harmonicLayer.strokeColor = unplayedColor.withAlphaComponent(isPlaying ? 0.55 : 0.22).cgColor
        primaryWaveLayer.strokeColor = (isPlaying ? goldLightColor : goldMidColor.withAlphaComponent(0.75)).cgColor
        primaryWaveLayer.shadowColor = amberGlowColor.cgColor

        // Straight base reference wire
        let straight = CGMutablePath()
        straight.move(to: CGPoint(x: inset, y: midY))
        straight.addLine(to: CGPoint(x: size.width - inset, y: midY))
        baseRailLayer.path = straight

        // Optical focal resonance orb + horizontal anamorphic glint (zero murky resting glow when paused/idle)
        let isResonating = isPlaying || abs(pluckStrength) > 0.01
        let orbSize: CGFloat = isResonating ? 26 : 12
        glowOrbLayer.bounds = CGRect(x: 0, y: 0, width: orbSize, height: orbSize)
        glowOrbLayer.position = CGPoint(x: nodeX, y: midY)
        glowOrbLayer.colors = [
            goldLightColor.withAlphaComponent(isResonating ? 0.86 : 0.0).cgColor,
            amberGlowColor.withAlphaComponent(isResonating ? 0.36 : 0.0).cgColor,
            amberGlowColor.withAlphaComponent(0.0).cgColor
        ]
        glowOrbLayer.opacity = isResonating ? 0.92 : 0.0

        axialFlareLayer.bounds = CGRect(x: 0, y: 0, width: isResonating ? 40 : 14, height: isResonating ? 3.8 : 2.0)
        axialFlareLayer.position = CGPoint(x: nodeX, y: midY)
        axialFlareLayer.colors = [
            NSColor.white.withAlphaComponent(isResonating ? 0.84 : 0.0).cgColor,
            goldLightColor.withAlphaComponent(isResonating ? 0.54 : 0.0).cgColor,
            amberGlowColor.withAlphaComponent(0.0).cgColor
        ]
        axialFlareLayer.opacity = isResonating ? 0.88 : 0.0

        let restingPrimary = makeWavePath(
            inset: inset,
            usableW: usableW,
            midY: midY,
            amplitude: amp,
            phase: 0,
            isSecondary: false
        )
        let restingSecondary = makeWavePath(
            inset: inset,
            usableW: usableW,
            midY: midY,
            amplitude: amp * 0.68,
            phase: .pi * 0.72,
            isSecondary: true
        )
        primaryWaveLayer.path = restingPrimary
        harmonicLayer.path = restingSecondary

        CATransaction.commit()

        let shouldAnimate = isPlaying && window != nil && abs(pluckStrength) < 0.05
        if shouldAnimate {
            let phaseStops: [Double] = [0, .pi * 0.5, .pi, .pi * 1.5, .pi * 2.0]
            let primaryFrames = phaseStops.map {
                makeWavePath(inset: inset, usableW: usableW, midY: midY, amplitude: amp, phase: $0, isSecondary: false)
            }
            let secondaryFrames = phaseStops.map {
                makeWavePath(inset: inset, usableW: usableW, midY: midY, amplitude: amp * 0.68, phase: -$0 + .pi * 0.65, isSecondary: true)
            }

            let primaryAnim = CAKeyframeAnimation(keyPath: "path")
            primaryAnim.values = primaryFrames
            primaryAnim.duration = 2.6
            primaryAnim.repeatCount = .infinity
            primaryAnim.calculationMode = .cubic
            primaryAnim.isRemovedOnCompletion = false
            primaryWaveLayer.add(primaryAnim, forKey: Self.primaryWaveKey)

            let secondaryAnim = CAKeyframeAnimation(keyPath: "path")
            secondaryAnim.values = secondaryFrames
            secondaryAnim.duration = 3.2
            secondaryAnim.repeatCount = .infinity
            secondaryAnim.calculationMode = .cubic
            secondaryAnim.isRemovedOnCompletion = false
            harmonicLayer.add(secondaryAnim, forKey: Self.secondaryWaveKey)

            let glowAnim = CABasicAnimation(keyPath: "opacity")
            glowAnim.fromValue = 0.72
            glowAnim.toValue = 1.0
            glowAnim.duration = 1.35
            glowAnim.autoreverses = true
            glowAnim.repeatCount = .infinity
            glowAnim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            glowAnim.isRemovedOnCompletion = false
            glowOrbLayer.add(glowAnim, forKey: Self.glowPulseKey)
        } else {
            stopAnimations()
        }
    }

    private func makeWavePath(
        inset: CGFloat,
        usableW: CGFloat,
        midY: CGFloat,
        amplitude: CGFloat,
        phase: Double,
        isSecondary: Bool
    ) -> CGPath {
        let path = CGMutablePath()
        let samples = 44
        for idx in 0...samples {
            let nx = Double(idx) / Double(samples)
            let x = inset + usableW * CGFloat(nx)
            let disp = CelestialTurntableKinematics.soundstringDisplacement(
                normalizedX: nx,
                progress: progress,
                isPlaying: isPlaying,
                phase: phase,
                pluckX: pluckX,
                pluckStrength: isSecondary ? -pluckStrength * 0.45 : pluckStrength
            )
            let y = midY + CGFloat(disp) * amplitude
            if idx == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}

// MARK: - Knurled Champagne-Gold Crown & Vertical Pitch Wheel (`滚花金表冠 / 竖轴滚花仪`)

enum QingyinKnurledCrownVariant: Equatable, Sendable {
    /// Circular top-down fluted champagne-gold horological crown dial (Independent Compartment & `2×2`).
    case rotaryDial(diameter: CGFloat, showTicks: Bool)
    /// Recessed vertical cylindrical knurled gold thumbwheel with left tick scale (`1×2`).
    case verticalThumbwheel(width: CGFloat, height: CGFloat)
}

/// Local scroll-wheel monitor for hovered horological crowns (`BKD-12`: primary `isolated deinit`).
/// Consumes only vertical scroll ticks while hovered so horizontal Island compartment swipes pass through cleanly.
@MainActor
final class QingyinCrownWheelMonitor {
    private var monitor: Any?
    private var accumulator: CGFloat = 0
    private var onStep: ((Double) -> Void)?

    func setActive(_ active: Bool, onStep: @escaping (Double) -> Void) {
        self.onStep = onStep
        if active {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self else { return event }
                if event.momentumPhase != [] { return event }
                let dy = event.scrollingDeltaY
                let dx = event.scrollingDeltaX
                guard abs(dy) >= abs(dx) * 0.9, abs(dy) > 0.25 else { return event }
                self.accumulator += dy
                let threshold: CGFloat = event.hasPreciseScrollingDeltas ? 14 : 1.0
                if abs(self.accumulator) >= threshold {
                    let steps = Double((self.accumulator / threshold).rounded(.towardZero))
                    self.accumulator -= CGFloat(steps) * threshold
                    self.onStep?(steps)
                }
                return nil
            }
        } else {
            stop()
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        accumulator = 0
        onStep = nil
    }

    isolated deinit {
        stop()
    }
}

/// Machined knurled champagne-gold mechanical dial / thumbwheel supporting both pointer drag
/// and local scroll-wheel fine-scrubbing (`±3s` per detent with macOS haptic alignment clicks).
struct QingyinKnurledCrownView: View {
    let variant: QingyinKnurledCrownVariant
    let progressFraction: Double
    let duration: Double
    let isEnabled: Bool
    let style: QingyinInstrumentStyle
    let reduceMotion: Bool
    let onStepChanged: (Double) -> Void
    let onStepEnded: (Double) -> Void

    @State private var rotationDegrees: Double = 0
    @State private var wheelPhase: CGFloat = 0
    @State private var isHovered = false
    @State private var isDragging = false
    @State private var lastDragY: CGFloat = 0
    @State private var workingFraction: Double = 0
    @State private var hapticAccumulator: Double = 0
    @State private var wheelMonitor = QingyinCrownWheelMonitor()

    var body: some View {
        Group {
            switch variant {
            case .rotaryDial(let diameter, let showTicks):
                rotaryDialBody(diameter: diameter, showTicks: showTicks)
            case .verticalThumbwheel(let width, let height):
                verticalThumbwheelBody(width: width, height: height)
            }
        }
        .opacity(isEnabled ? 1.0 : 0.45)
        .jadeCursor(.grabbing, isActive: isEnabled && isDragging)
        .jadeCursor(.grab, isActive: isEnabled && isHovered && !isDragging)
        .onHover { hovering in
            isHovered = hovering
            syncWheelMonitor()
        }
        .onChange(of: isEnabled) { _, _ in
            syncWheelMonitor()
        }
        .onChange(of: progressFraction) { _, _ in
            if isHovered {
                syncWheelMonitor()
            }
        }
        .onChange(of: duration) { _, _ in
            if isHovered {
                syncWheelMonitor()
            }
        }
        .onDisappear {
            isHovered = false
            wheelMonitor.stop()
        }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    guard isEnabled else { return }
                    if !isDragging {
                        isDragging = true
                        lastDragY = value.startLocation.y
                        workingFraction = progressFraction
                        hapticAccumulator = 0
                    }
                    let dy = lastDragY - value.location.y
                    lastDragY = value.location.y
                    let detentSteps = Double(dy / 10.0)
                    guard abs(detentSteps) > 0.001 else { return }
                    workingFraction = CelestialTurntableKinematics.crownFineScrubFraction(
                        currentFraction: workingFraction,
                        detentSteps: detentSteps,
                        duration: duration
                    )
                    rotationDegrees += detentSteps * 18
                    wheelPhase += dy * 0.55
                    hapticAccumulator += abs(detentSteps)
                    if hapticAccumulator >= 1.0 {
                        hapticAccumulator = 0
                        performDetentHaptic()
                    }
                    onStepChanged(workingFraction)
                }
                .onEnded { _ in
                    guard isEnabled, isDragging else { return }
                    isDragging = false
                    onStepEnded(workingFraction)
                }
        )
    }

    private func syncWheelMonitor() {
        let currentProgress = progressFraction
        let currentDuration = duration
        let enabled = isEnabled
        let finishHandler = onStepEnded
        wheelMonitor.setActive(isHovered && enabled) { steps in
            let target = CelestialTurntableKinematics.crownFineScrubFraction(
                currentFraction: currentProgress,
                detentSteps: steps,
                duration: currentDuration
            )
            rotationDegrees += steps * 14
            wheelPhase += CGFloat(steps) * 4.5
            performDetentHaptic()
            finishHandler(target)
        }
    }

    private func performDetentHaptic() {
        guard !reduceMotion else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    private func rotaryDialBody(diameter: CGFloat, showTicks: Bool) -> some View {
        let totalSize = showTicks ? diameter + 14 : diameter + 4
        return Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let radius = diameter * 0.5

            // Surrounding calibrated micro graduation halo (`Image 1` right dial)
            if showTicks {
                let tickCount = 24
                var minorTicks = Path()
                var cardinalTicks = Path()
                for idx in 0..<tickCount {
                    let angle = (Double(idx) / Double(tickCount)) * 2.0 * .pi - .pi * 0.5
                    let isCardinal = idx % 6 == 0
                    let rIn = radius + 2.5
                    let rOut = radius + (isCardinal ? 5.9 : 4.2)
                    let p0 = CGPoint(x: center.x + CGFloat(cos(angle)) * rIn, y: center.y + CGFloat(sin(angle)) * rIn)
                    let p1 = CGPoint(x: center.x + CGFloat(cos(angle)) * rOut, y: center.y + CGFloat(sin(angle)) * rOut)
                    if isCardinal {
                        cardinalTicks.move(to: p0)
                        cardinalTicks.addLine(to: p1)
                    } else {
                        minorTicks.move(to: p0)
                        minorTicks.addLine(to: p1)
                    }
                }
                context.stroke(minorTicks, with: .color(style.goldMid.opacity(isHovered || isDragging ? 0.62 : 0.34)), lineWidth: 0.72)
                context.stroke(cardinalTicks, with: .color(style.goldLight.opacity(isHovered || isDragging ? 0.88 : 0.60)), lineWidth: 1.0)
            }

            // Soft ambient drop shadow + recessed machined collar well
            let shadowR = radius + 2.2
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - shadowR + 1.0, y: center.y - shadowR + 1.6, width: shadowR * 2, height: shadowR * 2)),
                with: .color(Color.black.opacity(0.62))
            )
            let wellR = radius + 1.5
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - wellR, y: center.y - wellR, width: wellR * 2, height: wellR * 2)),
                with: .color(Color.black.opacity(0.88))
            )

            // High-relief fine fluted knurled rim (36 micro-teeth — warm satin champagne, zero harsh black slices)
            let teethCount = diameter >= 28 ? 36 : 22
            let phaseRad = rotationDegrees * .pi / 180.0
            let outerKnobRect = CGRect(x: center.x - radius, y: center.y - radius, width: diameter, height: diameter)
            context.fill(
                Path(ellipseIn: outerKnobRect),
                with: .conicGradient(
                    Gradient(stops: [
                        .init(color: style.goldMid, location: 0.0),
                        .init(color: style.goldLight, location: 0.15),
                        .init(color: style.goldDeep, location: 0.36),
                        .init(color: style.goldMid, location: 0.54),
                        .init(color: style.goldLight, location: 0.72),
                        .init(color: style.goldDeep, location: 0.90),
                        .init(color: style.goldMid, location: 1.0)
                    ]),
                    center: center
                )
            )

            var grooves = Path()
            var crests = Path()
            let toothIn = radius * 0.81
            let toothAngleStep = (2.0 * .pi) / Double(teethCount)
            for idx in 0..<teethCount {
                let a = Double(idx) * toothAngleStep + phaseRad
                grooves.move(to: CGPoint(x: center.x + CGFloat(cos(a)) * toothIn, y: center.y + CGFloat(sin(a)) * toothIn))
                grooves.addLine(to: CGPoint(x: center.x + CGFloat(cos(a)) * radius, y: center.y + CGFloat(sin(a)) * radius))
                let crestA = a + toothAngleStep * 0.45
                crests.move(to: CGPoint(x: center.x + CGFloat(cos(crestA)) * toothIn, y: center.y + CGFloat(sin(crestA)) * toothIn))
                crests.addLine(to: CGPoint(x: center.x + CGFloat(cos(crestA)) * radius, y: center.y + CGFloat(sin(crestA)) * radius))
            }
            context.stroke(grooves, with: .color(Color.black.opacity(0.46)), lineWidth: 0.72)
            context.stroke(crests, with: .color(style.goldLight.opacity(0.45)), lineWidth: 0.42)

            // Stepped chamfer groove framing a soft radially-brushed warm satin champagne top cap
            let capR = radius * 0.78
            let capRect = CGRect(x: center.x - capR, y: center.y - capR, width: capR * 2, height: capR * 2)
            context.stroke(
                Path(ellipseIn: capRect.insetBy(dx: -0.5, dy: -0.5)),
                with: .color(Color.black.opacity(0.42)),
                lineWidth: 0.85
            )
            context.fill(
                Path(ellipseIn: capRect),
                with: .conicGradient(
                    Gradient(stops: [
                        .init(color: style.goldMid, location: 0.00),
                        .init(color: style.goldLight, location: 0.16),
                        .init(color: style.goldMid, location: 0.34),
                        .init(color: style.goldDeep.opacity(0.86), location: 0.50),
                        .init(color: style.goldMid, location: 0.64),
                        .init(color: style.goldLight, location: 0.78),
                        .init(color: style.goldDeep.opacity(0.82), location: 0.92),
                        .init(color: style.goldMid, location: 1.00)
                    ]),
                    center: center
                )
            )
            context.stroke(
                Path(ellipseIn: capRect),
                with: .linearGradient(
                    Gradient(colors: [style.goldLight.opacity(0.75), style.goldDeep.opacity(0.45)]),
                    startPoint: CGPoint(x: capRect.minX, y: capRect.minY),
                    endPoint: CGPoint(x: capRect.maxX, y: capRect.maxY)
                ),
                lineWidth: 0.65
            )

            // Recessed machined concave index dimple with lower-right catchlight
            let dotR: CGFloat = max(1.1, diameter * 0.045)
            let dotOrbit = capR * 0.62
            let dotPt = CGPoint(
                x: center.x + CGFloat(cos(phaseRad - .pi * 0.5)) * dotOrbit,
                y: center.y + CGFloat(sin(phaseRad - .pi * 0.5)) * dotOrbit
            )
            context.fill(
                Path(ellipseIn: CGRect(x: dotPt.x - dotR + 0.35, y: dotPt.y - dotR + 0.35, width: dotR * 2, height: dotR * 2)),
                with: .color(Color.white.opacity(0.45))
            )
            context.fill(
                Path(ellipseIn: CGRect(x: dotPt.x - dotR, y: dotPt.y - dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(Color.black.opacity(0.70))
            )
        }
        .frame(width: totalSize, height: totalSize)
        .contentShape(Circle())
    }

    private func verticalThumbwheelBody(width: CGFloat, height: CGFloat) -> some View {
        HStack(spacing: 4) {
            // Precision vertical graduation ruler left of the pitch wheel (`Image 2 · 1×2`)
            Canvas { context, size in
                let count = 17
                var minor = Path()
                var major = Path()
                for idx in 0..<count {
                    let y = (CGFloat(idx) / CGFloat(count - 1)) * (size.height - 8) + 4
                    let isMajor = idx % 4 == 0
                    let len: CGFloat = isMajor ? size.width : size.width * 0.55
                    let x0 = size.width - len
                    if isMajor {
                        major.move(to: CGPoint(x: x0, y: y))
                        major.addLine(to: CGPoint(x: size.width, y: y))
                    } else {
                        minor.move(to: CGPoint(x: x0, y: y))
                        minor.addLine(to: CGPoint(x: size.width, y: y))
                    }
                }
                context.stroke(minor, with: .color(style.goldMid.opacity(0.32)), lineWidth: 0.65)
                context.stroke(major, with: .color(style.goldLight.opacity(0.68)), lineWidth: 0.9)
            }
            .frame(width: 9, height: height - 8)
            .allowsHitTesting(false)

            // Deep CNC-milled housing + high-contrast cylindrical knurled gold drum
            ZStack {
                RoundedRectangle(cornerRadius: 6.8, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.black.opacity(0.95), Color(red: 0.04, green: 0.042, blue: 0.048)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.8, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.95), style.goldDeep.opacity(0.32), style.goldLight.opacity(0.45)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.95
                            )
                    )

                Canvas { context, size in
                    let drumRect = CGRect(x: 2.4, y: 3.2, width: size.width - 4.8, height: size.height - 6.4)
                    let drumPath = Path(roundedRect: drumRect, cornerRadius: 4.5)
                    context.fill(
                        drumPath,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: Color(red: 0.24, green: 0.17, blue: 0.07), location: 0.00),
                                .init(color: style.goldDeep, location: 0.14),
                                .init(color: style.goldMid, location: 0.30),
                                .init(color: Color(red: 1.0, green: 0.956, blue: 0.815), location: 0.45),
                                .init(color: style.goldLight, location: 0.54),
                                .init(color: style.goldMid, location: 0.72),
                                .init(color: style.goldDeep, location: 0.88),
                                .init(color: Color(red: 0.20, green: 0.14, blue: 0.06), location: 1.00)
                            ]),
                            startPoint: CGPoint(x: drumRect.midX, y: drumRect.minY),
                            endPoint: CGPoint(x: drumRect.midX, y: drumRect.maxY)
                        )
                    )

                    // Sharp dual-bevel horizontal cylindrical knurling teeth scrolling with wheelPhase
                    let ridgeSpacing: CGFloat = 3.4
                    let offset = wheelPhase.truncatingRemainder(dividingBy: ridgeSpacing)
                    var darkRidges = Path()
                    var brightRidges = Path()
                    var y = drumRect.minY + offset
                    while y < drumRect.maxY {
                        if y > drumRect.minY + 1.2 && y < drumRect.maxY - 1.2 {
                            darkRidges.move(to: CGPoint(x: drumRect.minX + 0.5, y: y))
                            darkRidges.addLine(to: CGPoint(x: drumRect.maxX - 0.5, y: y))
                            brightRidges.move(to: CGPoint(x: drumRect.minX + 0.9, y: y + 0.95))
                            brightRidges.addLine(to: CGPoint(x: drumRect.maxX - 0.9, y: y + 0.95))
                        }
                        y += ridgeSpacing
                    }
                    context.stroke(darkRidges, with: .color(Color.black.opacity(0.62)), lineWidth: 1.05)
                    context.stroke(brightRidges, with: .color(Color.white.opacity(0.46)), lineWidth: 0.55)

                    // Cylindrical side shadow bevel + vertical edge highlight for authentic 3D machined curvature
                    context.fill(
                        drumPath,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: Color.black.opacity(0.56), location: 0.00),
                                .init(color: Color.white.opacity(0.14), location: 0.18),
                                .init(color: .clear, location: 0.36),
                                .init(color: .clear, location: 0.76),
                                .init(color: Color.black.opacity(0.44), location: 1.00)
                            ]),
                            startPoint: CGPoint(x: drumRect.minX, y: drumRect.midY),
                            endPoint: CGPoint(x: drumRect.maxX, y: drumRect.midY)
                        )
                    )
                    context.stroke(drumPath, with: .color(Color.black.opacity(0.42)), lineWidth: 0.65)
                }
            }
            .frame(width: width, height: height)
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Half-Submerged Spindle Slot (`2×1` Left Curved Recessed Well, Right Chassis Overlapping — Exact Image 2 2×1)

struct QingyinHalfSubmergedSpindle: View {
    let slotWidth: CGFloat
    let slotHeight: CGFloat
    let isPlaying: Bool
    let shouldSpin: Bool
    let style: QingyinInstrumentStyle
    let onTogglePlayPause: () -> Void

    var body: some View {
        let platterDiameter = max(56, min(slotHeight - 4, slotWidth * 1.62))
        let wellShape = UnevenRoundedRectangle(
            cornerRadii: RectangleCornerRadii(
                topLeading: slotHeight * 0.44,
                bottomLeading: slotHeight * 0.44,
                bottomTrailing: 4,
                topTrailing: 4
            ),
            style: .continuous
        )

        Button(action: onTogglePlayPause) {
            ZStack {
                // Deep milled curved left spindle cavity
                wellShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0.022, green: 0.024, blue: 0.028), location: 0.0),
                                .init(color: Color.black.opacity(0.94), location: 0.72),
                                .init(color: Color.black, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                // Spinning vinyl disc emerging from UNDER the right chassis wall (LEFT arc exposed, gold hub peeking at right edge!)
                QingyinSpinningVinylPlatter(
                    platterDiameter: platterDiameter,
                    shouldSpin: shouldSpin,
                    isPlaying: isPlaying,
                    style: style,
                    showOuterGoldRim: false,
                    useLargeGoldHub: true,
                    showInnerGoldRing: false
                )
                .equatable()
                .offset(x: platterDiameter * 0.36)

                // Right vertical chassis overhang shadow falling onto the submerged vinyl disc
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(
                        colors: [Color.black.opacity(0.0), Color.black.opacity(0.72)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 9)
                }
                .allowsHitTesting(false)

                // Recessed milled cavity bevel border (dark recessed upper-left -> faint right chassis step catchlight)
                wellShape
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.black.opacity(0.88), Color.white.opacity(0.10), Color.white.opacity(0.18)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 0.9
                    )
                    .allowsHitTesting(false)
            }
            .frame(width: slotWidth, height: slotHeight)
            .clipShape(wellShape)
            .contentShape(wellShape)
        }
        .buttonStyle(JadePressableStyle(scale: 0.975))
        .focusEffectDisabled()
    }
}

// MARK: - Brushed Champagne-Gold Riveted Source Nameplate (`音源金徽`)

struct QingyinRivetedSourceBadge: View {
    let title: String
    let appIcon: NSImage?
    let fallbackIcon: JadeIconName
    let style: QingyinInstrumentStyle
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                rivetDot
                if let appIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 11.5, height: 11.5)
                        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                } else {
                    JadeIcon(
                        name: fallbackIcon,
                        size: 10,
                        style: .engraved,
                        monochromeColor: Color(red: 0.11, green: 0.09, blue: 0.05)
                    )
                }
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color(red: 0.10, green: 0.08, blue: 0.04))
                    .lineLimit(1)
                rivetDot
            }
            .padding(.horizontal, 8)
            .frame(height: 20.5)
            .background(
                LinearGradient(
                    stops: [
                        .init(color: style.goldLight, location: 0.00),
                        .init(color: style.goldMid, location: 0.36),
                        .init(color: style.goldLight.opacity(0.94), location: 0.56),
                        .init(color: style.goldDeep.opacity(0.96), location: 1.00)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule(style: .continuous)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.68), style.goldLight.opacity(0.45), style.goldDeep.opacity(0.85)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.85
                    )
            )
            .shadow(color: Color.black.opacity(0.56), radius: 4, y: 2.0)
        }
        .buttonStyle(JadePressableStyle(scale: 0.95))
        .focusEffectDisabled()
    }

    private var rivetDot: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.48))
                .frame(width: 2.8, height: 2.8)
                .offset(x: 0.35, y: 0.35)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(red: 0.36, green: 0.27, blue: 0.14), Color(red: 0.15, green: 0.10, blue: 0.04)],
                        center: .bottomTrailing,
                        startRadius: 0.2,
                        endRadius: 1.6
                    )
                )
                .frame(width: 2.7, height: 2.7)
        }
    }
}

// MARK: - Depth-Layered Synced Lyrics Stack (`景深歌词排字`)

struct QingyinAdaptiveLyricStack: View {
    let lines: [JadeObsidianMediaDeckView.ResolvedLyricLine]
    let alignment: HorizontalAlignment
    let activeFontSize: CGFloat
    let neighborFontSize: CGFloat
    let lineSpacing: CGFloat
    let activeLineLimit: Int
    let applyEdgeFade: Bool
    let style: QingyinInstrumentStyle
    let reduceMotion: Bool

    var body: some View {
        let textAlignment: TextAlignment = alignment == .center ? .center : .leading
        let activeID = lines.first(where: { $0.distance == 0 })?.id

        VStack(alignment: alignment, spacing: lineSpacing) {
            Spacer(minLength: 0)
            ForEach(lines) { line in
                let isActive = line.distance == 0
                let absDist = abs(line.distance)
                let fontSize: CGFloat = isActive
                    ? activeFontSize
                    : max(8.5, neighborFontSize - CGFloat(max(0, absDist - 1)) * 0.65)
                Text(line.text)
                    .font(.system(size: fontSize, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(
                        isActive
                            ? (style.isCeladon ? style.primaryInk : style.goldLight)
                            : style.primaryInk.opacity(Self.lyricOpacity(distance: line.distance, isCeladon: style.isCeladon))
                    )
                    .shadow(
                        color: isActive && !style.isCeladon ? style.goldAmberGlow.opacity(0.28) : .clear,
                        radius: isActive ? 5 : 0
                    )
                    .multilineTextAlignment(textAlignment)
                    .lineLimit(isActive ? activeLineLimit : 1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: alignment == .center ? .center : .leading)
            }
            Spacer(minLength: 0)
        }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: activeID)
        .modifier(QingyinLyricEdgeFade(enabled: applyEdgeFade))
    }

    private static func lyricOpacity(distance: Int, isCeladon: Bool) -> Double {
        let scale: Double = isCeladon ? 0.85 : 1.0
        switch distance {
        case 0: return 1.0
        case 1: return 0.56 * scale
        case -1: return 0.44 * scale
        case 2: return 0.34 * scale
        case -2: return 0.26 * scale
        default: return (distance > 0 ? 0.20 : 0.16) * scale
        }
    }
}

private struct QingyinLyricEdgeFade: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.mask(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.0), location: 0.0),
                        .init(color: .white, location: 0.14),
                        .init(color: .white, location: 0.86),
                        .init(color: Color.white.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        } else {
            content
        }
    }
}
