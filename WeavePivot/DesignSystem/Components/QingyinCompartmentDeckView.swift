import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Independent Compartment (`独立清音舱` · State 01 播控仪态 ↔ State 02 歌词景深窗机械吞吐形变)

/// Self-framed Obsidian Gold stadium capsule for the dedicated Qingyin Island compartment (`Image 1`).
///
/// Mechanical Morph Contract (`MOTION_STANDARD.md` — zero `matchedGeometryEffect`, zero GPU layer teardown):
/// - **State 01 (Active Playback)**: Left full obsidian vinyl platter + articulated S-curved gold tonearm;
///   Right track title, brushed gold riveted source badge, recessed horizontal hairline, Tension Soundstring,
///   and right-hand knurled champagne-gold fine-scrub crown.
/// - **State 02 (Morphed Lyrics Aperture)**: Same capsule height (zero vertical jump). The left half of the
///   persistent GPU vinyl disc mechanically tucks beneath a sliding obsidian watch-bridge clamp with twin curved
///   gold pull handles while the right side morphs into a recessed smoked-glass stadium aperture floating 3
///   depth-layered synced lyric lines. Clicking the shutter handles pulls the bridge open back to State 01.
struct QingyinCompartmentDeckView: View {
    let model: JadeMediaDeckModel
    let style: QingyinInstrumentStyle
    let appIcon: NSImage?
    let isPlaying: Bool
    let isIdle: Bool
    let hasLyrics: Bool
    let shouldSpinVinyl: Bool
    let isAcousticWaveActive: Bool
    let isScrubbing: Bool
    let liveElapsed: Double
    let effectiveDuration: Double
    let liveProgressFraction: Double
    let trackSwapOffset: CGFloat
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let liveLyricLines: (Int, Int) -> [JadeObsidianMediaDeckView.ResolvedLyricLine]
    let onTogglePlayPause: () -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onToggleLyrics: () -> Void
    let onOpenPlayer: () -> Void
    let onCyclePlaybackMode: () -> Void
    let onOpenNetworkSettings: () -> Void
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: (Double) -> Void

    @State private var isHovered = false
    @State private var isShutterHovered = false
    @State private var isTonearmHovered = false

    /// Active State 02 mechanical lyrics aperture (never enters lyrics morph when idle).
    private var isLyricsAperture: Bool {
        !isIdle && model.showsLyricsMode
    }

    /// Idle stays noticeably slimmer than active (`idle < active`), while State 01 & State 02 keep identical
    /// height (`140 pt`, exact ~4:1 sleek stadium proportion of Image 1) so the mechanical shutter morph has zero jump.
    private var capsuleHeight: CGFloat {
        isIdle ? 120 : 140
    }

    private var platterStageSize: CGFloat {
        isIdle ? 98 : 114
    }

    var body: some View {
        let outerShape = RoundedRectangle(cornerRadius: capsuleHeight * 0.5, style: .circular)
        let innerShape = RoundedRectangle(cornerRadius: max(1, (capsuleHeight - 10) * 0.5), style: .circular)

        ZStack {
            // Satin anodized obsidian chassis with sculpted 3D brushed champagne-gold double stadium bezel (`Image 1`)
            outerShape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.shellTop, location: 0.00),
                            .init(color: style.shellMid, location: 0.48),
                            .init(color: style.shellBottom, location: 1.00)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    // Subtle overhead satin light sweep & signature curved watch-plate seam behind the tonearm (`Image 1`)
                    Canvas { context, size in
                        if !style.reduceTransparency {
                            let fullRect = Path(CGRect(origin: .zero, size: size))
                            context.fill(
                                fullRect,
                                with: .linearGradient(
                                    Gradient(stops: [
                                        .init(color: Color.white.opacity(0.052), location: 0.00),
                                        .init(color: Color.white.opacity(0.014), location: 0.24),
                                        .init(color: Color.white.opacity(0.0), location: 0.48)
                                    ]),
                                    startPoint: CGPoint(x: size.width * 0.5, y: 0),
                                    endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                                )
                            )
                        }

                        // Curved recessed watch-plate arc seam separating circular turntable well from right console
                        let seamCenter = CGPoint(x: 16 + platterStageSize * 0.52, y: size.height * 0.50)
                        let seamRadius = platterStageSize * 0.72
                        var seamGroove = Path()
                        seamGroove.addArc(
                            center: seamCenter,
                            radius: seamRadius,
                            startAngle: .degrees(-54),
                            endAngle: .degrees(54),
                            clockwise: false
                        )
                        context.stroke(seamGroove, with: .color(Color.black.opacity(0.76)), lineWidth: 1.4)

                        var seamLip = Path()
                        seamLip.addArc(
                            center: CGPoint(x: seamCenter.x + 0.9, y: seamCenter.y),
                            radius: seamRadius,
                            startAngle: .degrees(-52),
                            endAngle: .degrees(52),
                            clockwise: false
                        )
                        context.stroke(
                            seamLip,
                            with: .linearGradient(
                                Gradient(colors: [style.goldMid.opacity(0.0), style.goldMid.opacity(0.28), style.goldLight.opacity(0.22), style.goldLight.opacity(0.0)]),
                                startPoint: CGPoint(x: 0, y: 8),
                                endPoint: CGPoint(x: 0, y: size.height - 8)
                            ),
                            lineWidth: 0.65
                        )
                    }
                    .clipShape(outerShape)
                    .allowsHitTesting(false)
                }
                .overlay(
                    // Outer sculpted conic satin-gold stadium rail (`2.15 pt` matching Image 1 & SSOT alloy)
                    outerShape
                        .strokeBorder(style.palette.conicGoldGradient, lineWidth: 2.15)
                )
                .overlay(
                    // Deep dark recessed obsidian moat between outer & inner gold rails
                    RoundedRectangle(cornerRadius: max(1, (capsuleHeight - 4.4) * 0.5), style: .circular)
                        .strokeBorder(Color.black.opacity(0.86), lineWidth: 2.2)
                        .padding(2.2)
                )
                .overlay(
                    // Inner finely-milled champagne-gold stadium hairline
                    innerShape
                        .strokeBorder(
                            LinearGradient(
                                colors: [style.goldLight.opacity(0.45), style.goldMid.opacity(0.28), style.goldDeep.opacity(0.48)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.78
                        )
                        .padding(5.0)
                )

            HStack(spacing: 14) {
                // Left Chamber: Persistent GPU vinyl platter + sliding watch-bridge shutter clamp
                leftMechanicalTurntableChamber

                // Right Chamber: In-place crossfade morph between State 01 Playback Console & State 02 Lyrics Aperture
                ZStack {
                    state01PlaybackConsole
                        .opacity(isLyricsAperture ? 0 : 1)
                        .offset(x: isLyricsAperture && !reduceMotion ? -10 : 0)
                        .allowsHitTesting(!isLyricsAperture)
                        .accessibilityHidden(isLyricsAperture)

                    state02MorphedLyricsAperture
                        .opacity(isLyricsAperture ? 1 : 0)
                        .offset(x: !isLyricsAperture && !reduceMotion ? 10 : 0)
                        .allowsHitTesting(isLyricsAperture)
                        .accessibilityHidden(!isLyricsAperture)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.leading, 13)
            .padding(.trailing, 18)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity)
        .frame(height: capsuleHeight)
        .fixedSize(horizontal: false, vertical: true)
        .animation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion), value: isLyricsAperture)
        .onHover { isHovered = $0 }
    }

    // MARK: - Left Mechanical Chamber (Persistent Spinning Disc + Sliding Watch-Bridge Shutter)

    private var leftMechanicalTurntableChamber: some View {
        let size = platterStageSize
        let discDiameter = size * 0.90
        let shutterActive = isLyricsAperture
        let tonearmAngle: Double = shutterActive
            ? -13.0
            : CelestialTurntableKinematics.tonearmAngleDegrees(
                isPlaying: !isIdle && isPlaying,
                isScrubbing: isScrubbing,
                progress: liveProgressFraction
            )

        return ZStack {
            // Single sleek champagne-gold machined circular bezel around the turntable chamber (`Image 1`)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.black.opacity(0.94), Color.black.opacity(0.62)],
                        center: .center,
                        startRadius: size * 0.36,
                        endRadius: size * 0.52
                    )
                )
                .overlay(
                    Circle()
                        .strokeBorder(
                            AngularGradient(
                                stops: [
                                    .init(color: style.goldMid.opacity(0.72), location: 0.00),
                                    .init(color: style.goldLight.opacity(0.90), location: 0.16),
                                    .init(color: style.goldDeep.opacity(0.55), location: 0.36),
                                    .init(color: style.goldMid.opacity(0.68), location: 0.56),
                                    .init(color: style.goldLight.opacity(0.84), location: 0.74),
                                    .init(color: style.goldDeep.opacity(0.52), location: 0.90),
                                    .init(color: style.goldMid.opacity(0.72), location: 1.00)
                                ],
                                center: .center
                            ),
                            lineWidth: 1.3
                        )
                )
                .frame(width: size, height: size)
                .allowsHitTesting(false)

            // Persistent GPU-composited spinning obsidian vinyl (never torn down across State 01 ↔ State 02)
            Button(action: onTogglePlayPause) {
                QingyinSpinningVinylPlatter(
                    platterDiameter: discDiameter,
                    shouldSpin: !isIdle && shouldSpinVinyl,
                    isPlaying: !isIdle && isPlaying,
                    style: style,
                    showOuterGoldRim: false
                )
                .equatable()
                .offset(x: trackSwapOffset + (shutterActive ? -5 : 0))
                .contentShape(Circle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.975))
            .focusEffectDisabled()
            .accessibilityLabel(resolveText(isIdle ? "media.action.play" : model.playPauseActionTitle))
            .clipShape(Circle())
            .frame(width: size - 4, height: size - 4)

            // Mechanical Obsidian Watch-Bridge Shutter with Twin Curved Gold Pull Handles (`玄石表桥夹板`)
            watchBridgeShutter(diameter: size - 2)
                .offset(x: shutterActive ? 0 : -(size * 0.72))
                .opacity(shutterActive ? 1.0 : 0.0)
                .allowsHitTesting(shutterActive)
                .clipShape(Circle())
                .frame(width: size - 2, height: size - 2)

            // Articulated S-curved champagne-gold tonearm (pivots cleanly from upper-right gimbal outside the disc)
            QingyinArticulatedTonearmView(
                canvasSize: size + 24,
                pivotNormalized: CGPoint(x: 0.91, y: 0.21),
                armLength: size * 0.62,
                angleDegrees: tonearmAngle,
                isEngaged: !isIdle && isPlaying && !shutterActive,
                isScrubbing: isScrubbing && !shutterActive,
                style: style,
                reduceMotion: reduceMotion
            )
            .allowsHitTesting(false)

            // Direct Tonearm Drag-to-Scrub Zone in State 01 (taps < 4pt toggle Play/Pause; drag >= 4pt scrubs groove)
            if !isIdle && !shutterActive && model.supportsSeek && effectiveDuration > 0 {
                let stageW = size + 24
                Color.clear
                    .frame(width: stageW * 0.36, height: size * 0.84)
                    .contentShape(Rectangle())
                    .position(x: stageW * 0.82, y: size * 0.50)
                    .jadeCursor(.grabbing, isActive: isScrubbing)
                    .jadeCursor(.grab, isActive: isTonearmHovered && !isScrubbing)
                    .onHover { isTonearmHovered = $0 }
                    .onTapGesture(perform: onTogglePlayPause)
                    .gesture(
                        DragGesture(minimumDistance: 4, coordinateSpace: .named("weave.media.compartmentChamber"))
                            .onChanged { value in
                                let fraction = CelestialTurntableKinematics.scrubFraction(
                                    fromLocation: value.location,
                                    inDialSize: CGSize(width: stageW, height: size)
                                )
                                onScrubChanged(fraction)
                            }
                            .onEnded { value in
                                let fraction = CelestialTurntableKinematics.scrubFraction(
                                    fromLocation: value.location,
                                    inDialSize: CGSize(width: stageW, height: size)
                                )
                                onScrubEnded(fraction)
                            }
                    )
            }
        }
        .frame(width: size + 24, height: size)
        .coordinateSpace(name: "weave.media.compartmentChamber")
    }

    private func watchBridgeShutter(diameter: CGFloat) -> some View {
        Button(action: onToggleLyrics) {
            ZStack(alignment: .leading) {
                Color.clear
                // Left semicircular machined satin-obsidian bridge cover (`Image 1 State 02`)
                Rectangle()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: style.shellTop, location: 0.0),
                                .init(color: style.shellBottom, location: 0.62),
                                .init(color: Color(red: 0.024, green: 0.026, blue: 0.032), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: diameter * 0.54, height: diameter)
                    .overlay(alignment: .trailing) {
                        // Subtle machined chamfer closing edge (dark vertical groove + whisper gold bevel, zero harsh yellow line)
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(Color.black.opacity(0.75))
                                .frame(width: 1.6)
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.08), style.goldMid.opacity(0.45), style.goldDeep.opacity(0.32)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: 0.95)
                        }
                    }
                    .overlay {
                        // Slender 3D curved champagne-gold pull bail + top/bottom guide notches + mounting lugs (`Image 1 State 02`)
                        Canvas { context, size in
                            let cx = size.width * 0.94
                            let cy = size.height * 0.5
                            let arcR = diameter * 0.40
                            var handle = Path()
                            handle.addArc(
                                center: CGPoint(x: cx, y: cy),
                                radius: arcR,
                                startAngle: .degrees(118),
                                endAngle: .degrees(242),
                                clockwise: false
                            )

                            // Recessed top & bottom guide rail notches on the bridge housing
                            for notchY in [5.5, size.height - 9.0] {
                                let notchRect = CGRect(x: size.width - 14, y: notchY, width: 12, height: 3.5)
                                context.fill(Path(roundedRect: notchRect, cornerRadius: 1.2), with: .color(Color.black.opacity(0.78)))
                                context.stroke(Path(roundedRect: notchRect, cornerRadius: 1.2), with: .color(Color.white.opacity(0.10)), lineWidth: 0.5)
                            }

                            // Soft cast shadow falling onto the satin obsidian bridge
                            context.drawLayer { shadowCtx in
                                shadowCtx.addFilter(.blur(radius: 1.4))
                                shadowCtx.translateBy(x: 1.3, y: 1.6)
                                shadowCtx.stroke(
                                    handle,
                                    with: .color(Color.black.opacity(0.74)),
                                    style: StrokeStyle(lineWidth: isShutterHovered ? 3.0 : 2.6, lineCap: .round)
                                )
                            }

                            // Outer bronze barrel -> warm satin champagne gold core -> fine upper highlight
                            context.stroke(
                                handle,
                                with: .color(style.goldDeep.opacity(0.92)),
                                style: StrokeStyle(lineWidth: isShutterHovered ? 2.7 : 2.3, lineCap: .round)
                            )
                            context.stroke(
                                handle,
                                with: .linearGradient(
                                    Gradient(colors: [style.goldDeep, style.goldLight, style.goldMid, style.goldLight, style.goldDeep]),
                                    startPoint: CGPoint(x: 0, y: 6),
                                    endPoint: CGPoint(x: 0, y: size.height - 6)
                                ),
                                style: StrokeStyle(lineWidth: isShutterHovered ? 2.0 : 1.7, lineCap: .round)
                            )

                            // Subtle center mechanical latch tab on the far-left rim
                            let latchRect = CGRect(x: 1.8, y: cy - 5.5, width: 2.6, height: 11.0)
                            context.fill(
                                Path(roundedRect: latchRect, cornerRadius: 1.2),
                                with: .linearGradient(
                                    Gradient(colors: [style.goldDeep.opacity(0.65), style.goldLight.opacity(0.65), style.goldDeep.opacity(0.55)]),
                                    startPoint: CGPoint(x: 0, y: latchRect.minY),
                                    endPoint: CGPoint(x: 0, y: latchRect.maxY)
                                )
                            )

                            // Top & bottom machined flanged handle anchor lugs
                            for deg in [118.0, 242.0] {
                                let rad = deg * .pi / 180.0
                                let px = cx + CGFloat(cos(rad)) * arcR
                                let py = cy + CGFloat(sin(rad)) * arcR
                                let socketRect = CGRect(x: px - 2.9, y: py - 2.9, width: 5.8, height: 5.8)
                                context.fill(Path(ellipseIn: socketRect), with: .color(Color.black.opacity(0.70)))
                                let postRect = CGRect(x: px - 2.25, y: py - 2.25, width: 4.5, height: 4.5)
                                context.fill(
                                    Path(ellipseIn: postRect),
                                    with: .radialGradient(
                                        Gradient(colors: [style.goldLight, style.goldMid, style.goldDeep]),
                                        center: CGPoint(x: px - 0.6, y: py - 0.6),
                                        startRadius: 0,
                                        endRadius: 2.6
                                    )
                                )
                            }
                        }
                    }
                    .shadow(color: Color.black.opacity(0.84), radius: 9, x: 5, y: 0)
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isShutterHovered = $0 }
        .jadeTooltip(resolveText("media.action.toggleLyrics"))
        .accessibilityLabel(resolveText("media.action.toggleLyrics"))
    }

    // MARK: - State 01 · Expanded Tourbillon Playback Console (`Image 1 State 01`)

    private var state01PlaybackConsole: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 2)

            // Top row: Pure hero track title (exact Image 1 State 01 airy minimalism) + Riveted champagne-gold source badge
            HStack(alignment: .center, spacing: 10) {
                Button {
                    guard !isIdle else {
                        onTogglePlayPause()
                        return
                    }
                    onToggleLyrics()
                } label: {
                    Text(resolveText(model.title))
                        .font(.system(size: isIdle ? 15.5 : 17.5, weight: .regular))
                        .foregroundStyle(style.primaryInk.opacity(isIdle ? 0.68 : 0.94))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .jadeTooltip(isIdle ? resolveText("media.action.play") : resolveText("media.action.toggleLyrics"))

                HStack(spacing: 6) {
                    if !isIdle && isHovered {
                        Button(action: onCyclePlaybackMode) {
                            JadeIcon(
                                name: JadeIconName.resolve(model.playbackMode.iconName, fallback: .playShuffle),
                                size: 11,
                                style: .engraved,
                                monochromeColor: style.secondaryInk.opacity(0.84)
                            )
                            .frame(width: 20, height: 20)
                            .contentShape(Circle())
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.92))
                        .focusEffectDisabled()
                        .jadeTooltip(resolveText(model.playbackMode.titleKey))

                        Button(action: onToggleLyrics) {
                            Text(resolveText("media.action.lyricsShort"))
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(style.goldLight)
                                .padding(.horizontal, 6)
                                .frame(height: 19)
                                .background(style.goldMid.opacity(0.14), in: Capsule(style: .continuous))
                                .overlay(Capsule().strokeBorder(style.goldMid.opacity(0.45), lineWidth: 0.65))
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.92))
                        .focusEffectDisabled()
                        .jadeTooltip(resolveText("media.action.toggleLyrics"))
                    }

                    QingyinRivetedSourceBadge(
                        title: model.sourceName ?? resolveText("media.plugin.title"),
                        appIcon: appIcon,
                        fallbackIcon: JadeIconName.resolve(model.sourceIconName, fallback: .music),
                        style: style,
                        action: onOpenPlayer
                    )
                }
                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
            }

            // Full-width precision recessed horizontal milled hairline groove (`Image 1 State 01`)
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.black.opacity(0.78))
                    .frame(height: 0.7)
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [style.goldMid.opacity(0.28), style.goldMid.opacity(0.22), style.goldDeep.opacity(0.16)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(height: 0.55)
            }
            .padding(.top, isIdle ? 10 : 11)
            .padding(.bottom, isIdle ? 8 : 10)

            // Bottom row: Tension Soundstring + Hover micro prev/next + Refined 34pt Knurled Champagne-Gold Rotary Crown
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    QingyinTensionSoundstringView(
                        progressFraction: isIdle ? 0.5 : liveProgressFraction,
                        isPlaying: isAcousticWaveActive && !isLyricsAperture,
                        isInteractive: !isIdle && model.supportsSeek && effectiveDuration > 0,
                        isScrubbing: isScrubbing,
                        appearance: .obsidianWave(showRulerTicks: false),
                        style: style,
                        reduceMotion: reduceMotion,
                        onScrubChanged: onScrubChanged,
                        onScrubEnded: onScrubEnded
                    )

                    // Quiet whisper telemetry row (artist + timecode + hover-only prev/next skip controls)
                    HStack(spacing: 6) {
                        if !isIdle {
                            if let sub = compartmentSubtitle {
                                Text(sub)
                                    .font(.system(size: 9, weight: .regular))
                                    .foregroundStyle(style.tertiaryInk.opacity(isHovered ? 0.88 : 0.54))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            if effectiveDuration > 0 {
                                if compartmentSubtitle != nil {
                                    Text("·")
                                        .font(.system(size: 9, weight: .regular))
                                        .foregroundStyle(style.tertiaryInk.opacity(0.45))
                                }
                                Text("\(JadeObsidianMediaDeckView.formatTime(liveElapsed)) / \(JadeObsidianMediaDeckView.formatTime(effectiveDuration))")
                                    .font(.system(size: 9, weight: .regular, design: .monospaced))
                                    .foregroundStyle(style.tertiaryInk.opacity(isHovered ? 0.90 : 0.56))
                                    .lineLimit(1)
                                    .layoutPriority(1)
                            }
                        }
                        Spacer(minLength: 4)
                        if !isIdle {
                            HStack(spacing: 5) {
                                compartmentMicroSkipButton(
                                    icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                                    title: resolveText(model.previousActionTitle),
                                    action: onPrevious
                                )
                                compartmentMicroSkipButton(
                                    icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                                    title: resolveText(model.nextActionTitle),
                                    action: onNext
                                )
                            }
                            .opacity(isHovered ? 0.92 : 0.0)
                            .allowsHitTesting(isHovered)
                            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
                        }
                    }
                    .frame(height: 13)
                }
                .frame(maxWidth: .infinity)

                if !isIdle {
                    QingyinKnurledCrownView(
                        variant: .rotaryDial(diameter: 34, showTicks: true),
                        progressFraction: liveProgressFraction,
                        duration: effectiveDuration,
                        isEnabled: model.supportsSeek && effectiveDuration > 0,
                        style: style,
                        reduceMotion: reduceMotion,
                        onStepChanged: onScrubChanged,
                        onStepEnded: onScrubEnded
                    )
                    .jadeTooltip(resolveText("media.action.fineScrub"))
                    .accessibilityLabel(resolveText("media.action.fineScrub"))
                }
            }

            Spacer(minLength: 2)
        }
    }

    // MARK: - State 02 · Concentric Smoked-Sapphire Lyrics Aperture (`左直右半圆同心暗琉璃三行歌词景深窗` — Exact Image 1 State 02)

    private var state02MorphedLyricsAperture: some View {
        let rightConcentricR = max(24, (capsuleHeight - 28) * 0.5)
        let apertureShape = UnevenRoundedRectangle(
            cornerRadii: RectangleCornerRadii(
                topLeading: 14,
                bottomLeading: 14,
                bottomTrailing: rightConcentricR,
                topTrailing: rightConcentricR
            ),
            style: .circular
        )

        return ZStack(alignment: .bottom) {
            // Concave smoked sapphire-glass optical window with curved reflection & recessed top bevel (zero `.shadow(.inner)`)
            apertureShape
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color(red: 0.018, green: 0.024, blue: 0.028), location: 0.00),
                            .init(color: Color(red: 0.044, green: 0.062, blue: 0.068), location: 0.50),
                            .init(color: Color(red: 0.028, green: 0.046, blue: 0.050), location: 0.85),
                            .init(color: Color(red: 0.018, green: 0.026, blue: 0.030), location: 1.00)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color.black.opacity(0.74), Color.black.opacity(0.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: 15)
                        .allowsHitTesting(false)
                }
                .overlay {
                    if !style.reduceTransparency {
                        Canvas { context, size in
                            var glare = Path()
                            glare.move(to: CGPoint(x: 0, y: 0))
                            glare.addLine(to: CGPoint(x: size.width * 0.86, y: 0))
                            glare.addQuadCurve(
                                to: CGPoint(x: 0, y: size.height * 0.56),
                                control: CGPoint(x: size.width * 0.42, y: size.height * 0.24)
                            )
                            glare.closeSubpath()
                            context.fill(
                                glare,
                                with: .linearGradient(
                                    Gradient(colors: [Color.white.opacity(0.085), Color.white.opacity(0.018), .clear]),
                                    startPoint: CGPoint(x: size.width * 0.15, y: 0),
                                    endPoint: CGPoint(x: size.width * 0.42, y: size.height * 0.50)
                                )
                            )

                            let bottomGlow = CGRect(x: size.width * 0.55, y: size.height * 0.42, width: size.width * 0.55, height: size.height * 0.65)
                            context.fill(
                                Path(ellipseIn: bottomGlow),
                                with: .radialGradient(
                                    Gradient(colors: [style.discGlazeTint.opacity(0.15), .clear]),
                                    center: CGPoint(x: bottomGlow.midX, y: bottomGlow.midY),
                                    startRadius: 2,
                                    endRadius: size.width * 0.42
                                )
                            )
                        }
                        .allowsHitTesting(false)
                    }
                }
                .clipShape(apertureShape)
                .overlay(
                    apertureShape
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.black.opacity(0.92), location: 0.00),
                                    .init(color: style.goldDeep.opacity(0.32), location: 0.48),
                                    .init(color: style.goldLight.opacity(0.32), location: 1.00)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.1
                        )
                )

            Group {
                if hasLyrics {
                    let lines = liveLyricLines(1, 1)
                    QingyinAdaptiveLyricStack(
                        lines: lines,
                        alignment: .center,
                        activeFontSize: 13.5,
                        neighborFontSize: 11.4,
                        lineSpacing: 5.5,
                        activeLineLimit: 1,
                        applyEdgeFade: false,
                        style: style,
                        reduceMotion: reduceMotion
                    )
                    .padding(.leading, 18)
                    .padding(.trailing, 28)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onToggleLyrics()
                    }
                } else {
                    VStack(spacing: 8) {
                        Spacer(minLength: 0)
                        if !model.onlineLyricsAuthorized {
                            Button(action: onOpenNetworkSettings) {
                                Text(resolveText("media.action.enableOnlineLyrics"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(style.goldLight)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5.5)
                                    .background(style.goldMid.opacity(0.16), in: Capsule(style: .continuous))
                                    .overlay(Capsule().strokeBorder(style.goldMid.opacity(0.46), lineWidth: 0.75))
                            }
                            .buttonStyle(JadePressableStyle(scale: 0.94))
                            .focusEffectDisabled()
                        } else {
                            Text(resolveText("media.lyrics.empty"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(style.secondaryInk.opacity(0.76))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            // Ultra-delicate bottom golden progress thread inside the concentric sapphire aperture
            if effectiveDuration > 0 {
                GeometryReader { proxy in
                    let w = max(1, proxy.size.width)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08)).frame(height: 1.2)
                        Capsule()
                            .fill(LinearGradient(colors: [style.goldDeep, style.goldLight], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(2, w * liveProgressFraction), height: 1.2)
                    }
                }
                .frame(height: 1.5)
                .padding(.leading, 22)
                .padding(.trailing, 42)
                .padding(.bottom, 6)
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 2)
    }

    private var compartmentSubtitle: String? {
        let parts = [model.subtitle, model.album]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { resolveText($0) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func compartmentMicroSkipButton(
        icon: JadeIconName,
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: 10,
                style: .engraved,
                monochromeColor: style.primaryInk.opacity(0.86)
            )
            .frame(width: 18, height: 18)
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.90))
        .focusEffectDisabled()
        .jadeTooltip(title)
        .accessibilityLabel(title)
    }
}
