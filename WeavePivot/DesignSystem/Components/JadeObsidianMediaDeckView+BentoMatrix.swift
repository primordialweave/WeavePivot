import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Island 4-Size Horological Bento Matrix (`1×1 · 2×1 · 1×2 · 2×2` · `Image 2`)

extension JadeObsidianMediaDeckView {

    /// Shared CNC-milled satin anodized obsidian faceplate backing every full-bleed Qingyin Bento card (`Image 2`).
    func bentoSatinChassisBackground(style: QingyinInstrumentStyle) -> some View {
        JadeInstrumentObsidianShell(
            palette: style.palette,
            cornerRadius: 20,
            showsCornerScrews: false,
            doubleGoldRim: false,
            grainSeed: 0x7169_6E67_7969
        )
    }

    // MARK: - 1×1 Pocket Tourbillon (`掌中陀飞轮` — Pure Horological Platter ↔ Synced Lyrics Back Face)

    var pocketTourbillon1x1Stage: some View {
        CelestialFlipDeckContainer(
            isFlipped: !isIdle && isFlippedToLyrics,
            reduceMotion: reduceMotion
        ) {
            pocketTourbillon1x1Front
        } back: {
            compactLyricsBackFace
                .padding(10)
                .background(bentoSatinChassisBackground(style: instrumentStyle))
        }
    }

    private var pocketTourbillon1x1Front: some View {
        let style = instrumentStyle
        let tooltipSummary: String = {
            let title = resolveText(model.title)
            if !isIdle, let sub = secondaryLineText {
                return "\(title) · \(sub)"
            }
            return title
        }()

        return GeometryReader { proxy in
            let dialSize = max(66, min(proxy.size.width, proxy.size.height) * 0.85)
            ZStack {
                bentoSatinChassisBackground(style: style)

                horologicalTourbillon(
                    diameter: dialSize,
                    bezelVariant: .horologicalGraduated,
                    showsTonearm: true,
                    showBezelProgressArc: false
                )

                // Whisper corner hover affordances (0 clutter at rest — exact 1×1 Pocket Tourbillon parity)
                if !isIdle {
                    VStack {
                        HStack {
                            flipLyricsMicroTrigger(isFlipped: false, compact: true)
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                        HStack {
                            microSkipButton(
                                icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                                title: resolveText(model.previousActionTitle),
                                actionID: model.previousActionID,
                                direction: 1,
                                size: 17,
                                iconSize: 9.5
                            )
                            Spacer(minLength: 0)
                            microSkipButton(
                                icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                                title: resolveText(model.nextActionTitle),
                                actionID: model.nextActionID,
                                direction: -1,
                                size: 17,
                                iconSize: 9.5
                            )
                        }
                    }
                    .padding(7)
                    .opacity(isDeckHovered ? 0.94 : 0.0)
                    .allowsHitTesting(isDeckHovered)
                    .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isDeckHovered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .jadeTooltip(tooltipSummary)
        }
        .accessibilityLabel(tooltipSummary)
        .tint(style.goldMid)
    }

    private var compactLyricsBackFace: some View {
        let style = instrumentStyle
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                flipLyricsMicroTrigger(isFlipped: true, compact: true)
                Text(resolveText(model.title))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(style.secondaryInk.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Group {
                if hasLyrics {
                    Button(action: toggleFlipLyrics) {
                        GeometryReader { proxy in
                            let counts = Self.recommendedLineWindowCounts(
                                availableHeight: proxy.size.height,
                                lineStride: 19,
                                maxBefore: 1,
                                maxAfter: 2
                            )
                            let lines = liveLyricLines(before: counts.before, after: counts.after)
                            QingyinAdaptiveLyricStack(
                                lines: lines,
                                alignment: .center,
                                activeFontSize: 10.5,
                                neighborFontSize: 8.8,
                                lineSpacing: 3,
                                activeLineLimit: lines.count <= 2 ? 2 : 1,
                                applyEdgeFade: lines.count >= 4,
                                style: style,
                                reduceMotion: reduceMotion
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .accessibilityLabel(resolveText("media.action.toggleLyrics"))
                } else {
                    emptyLyricsPrompt(compact: true)
                }
            }

            if effectiveDuration > 0 {
                minimalGoldHairlineBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 2×1 Tension Soundstring (`张力金弦` — Left Half-Hidden Spindle + Right Acoustic Soundstring & Ruler)

    var tensionSoundstring2x1Stage: some View {
        let style = instrumentStyle
        return GeometryReader { proxy in
            let slotWidth = max(56, min(78, proxy.size.width * 0.27))
            let slotHeight = max(66, proxy.size.height - 22)

            ZStack {
                bentoSatinChassisBackground(style: style)

                HStack(alignment: .center, spacing: 14) {
                    QingyinHalfSubmergedSpindle(
                        slotWidth: slotWidth,
                        slotHeight: slotHeight,
                        isPlaying: !isIdle && isPlaying,
                        shouldSpin: !isIdle && shouldSpinVinyl,
                        style: style,
                        onTogglePlayPause: { fire(model.playPauseActionID) }
                    )
                    .accessibilityLabel(resolveText(isIdle ? "media.action.play" : model.playPauseActionTitle))

                    VStack(alignment: .leading, spacing: 2) {
                        // Whisper single-line track title + hover-only micro controls (keeps Tension Soundstring undisputed hero)
                        HStack(spacing: 5) {
                            Text(resolveText(model.title))
                                .font(.system(size: 10, weight: .regular))
                                .foregroundStyle(style.primaryInk.opacity(isIdle ? 0.50 : 0.68))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.leading, 2)

                            Spacer(minLength: 4)

                            if !isIdle {
                                HStack(spacing: 3) {
                                    microSkipButton(
                                        icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                                        title: resolveText(model.previousActionTitle),
                                        actionID: model.previousActionID,
                                        direction: 1,
                                        size: 16,
                                        iconSize: 9.0
                                    )
                                    microSkipButton(
                                        icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                                        title: resolveText(model.nextActionTitle),
                                        actionID: model.nextActionID,
                                        direction: -1,
                                        size: 16,
                                        iconSize: 9.0
                                    )
                                    if hasLyrics || !model.onlineLyricsAuthorized {
                                        microLyricsTogglePill
                                    }
                                }
                                .opacity(isDeckHovered || isShowingLyrics ? 0.92 : 0.0)
                                .allowsHitTesting(isDeckHovered || isShowingLyrics)
                                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isDeckHovered)
                            } else if isDeckHovered {
                                microOpenAppButton(size: 17, iconSize: 9.5)
                            }
                        }

                        Spacer(minLength: 0)

                        if !isIdle && isShowingLyrics {
                            QingyinAdaptiveLyricStack(
                                lines: liveLyricLines(before: 0, after: 1),
                                alignment: .leading,
                                activeFontSize: 10.5,
                                neighborFontSize: 8.8,
                                lineSpacing: 2.5,
                                activeLineLimit: 1,
                                applyEdgeFade: false,
                                style: style,
                                reduceMotion: reduceMotion
                            )
                            .frame(maxWidth: .infinity, maxHeight: 32, alignment: .leading)

                            QingyinTensionSoundstringView(
                                progressFraction: liveProgressFraction,
                                isPlaying: isAcousticWaveActive,
                                isInteractive: model.supportsSeek && effectiveDuration > 0,
                                isScrubbing: isScrubbing,
                                appearance: .obsidianWave(showRulerTicks: false),
                                style: style,
                                reduceMotion: reduceMotion,
                                onScrubChanged: handleScrubChanged,
                                onScrubEnded: handleScrubEnded
                            )
                        } else {
                            QingyinTensionSoundstringView(
                                progressFraction: isIdle ? 0.5 : liveProgressFraction,
                                isPlaying: isAcousticWaveActive,
                                isInteractive: !isIdle && model.supportsSeek && effectiveDuration > 0,
                                isScrubbing: isScrubbing,
                                appearance: .obsidianWave(showRulerTicks: true),
                                style: style,
                                reduceMotion: reduceMotion,
                                onScrubChanged: handleScrubChanged,
                                onScrubEnded: handleScrubEnded
                            )
                        }

                        Spacer(minLength: 2)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
                .padding(.leading, 11)
                .padding(.trailing, 15)
                .padding(.vertical, 11)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 1×2 Vertical Spindle & Pitch Wheel (`竖轴滚花仪` — Exact Image 2 1×2 Flush Right-Edge Pitch Wheel)

    var verticalSpindlePitchWheel1x2Stage: some View {
        let style = instrumentStyle
        return GeometryReader { proxy in
            let dialSize = max(68, min(proxy.size.width * 0.74, proxy.size.height * 0.38))
            let wheelHeight = max(66, min(92, proxy.size.height * 0.34))

            ZStack {
                bentoSatinChassisBackground(style: style)

                VStack(spacing: 4) {
                    // Top milled bezel-less recessed obsidian vinyl spindle + hair-thin tangential gold needle
                    ZStack {
                        // Recessed satin milled circular pocket around disc (`Image 2 · 1×2`)
                        Circle()
                            .fill(Color.black.opacity(0.68))
                            .overlay(
                                Circle()
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.92), Color.white.opacity(0.14)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.0
                                    )
                            )
                            .frame(width: dialSize + 6, height: dialSize + 6)
                            .allowsHitTesting(false)

                        Button {
                            fire(model.playPauseActionID)
                        } label: {
                            QingyinSpinningVinylPlatter(
                                platterDiameter: dialSize,
                                shouldSpin: !isIdle && shouldSpinVinyl,
                                isPlaying: !isIdle && isPlaying,
                                style: style,
                                showOuterGoldRim: false,
                                useLargeGoldHub: false,
                                showInnerGoldRing: false
                            )
                            .equatable()
                            .contentShape(Circle())
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.97))
                        .focusEffectDisabled()
                        .accessibilityLabel(resolveText(isIdle ? "media.action.play" : model.playPauseActionTitle))

                        // Hair-thin tangential golden indicator needle (`Image 2 · 1×2` — crisp brass hairline, zero white LED orb)
                        Canvas { context, size in
                            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                            let rInner = dialSize * 0.08
                            let rOuter = dialSize * 0.43
                            let angleDeg: Double = isIdle
                                ? -50
                                : (-46 + liveProgressFraction * 34)
                            let rad = angleDeg * .pi / 180.0
                            let p0 = CGPoint(x: center.x + CGFloat(cos(rad)) * rInner, y: center.y + CGFloat(sin(rad)) * rInner)
                            let p1 = CGPoint(x: center.x + CGFloat(cos(rad)) * rOuter, y: center.y + CGFloat(sin(rad)) * rOuter)
                            var shadowLine = Path()
                            shadowLine.move(to: CGPoint(x: p0.x + 0.8, y: p0.y + 1.2))
                            shadowLine.addLine(to: CGPoint(x: p1.x + 0.8, y: p1.y + 1.2))
                            context.stroke(shadowLine, with: .color(Color.black.opacity(0.65)), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))

                            var line = Path()
                            line.move(to: p0)
                            line.addLine(to: p1)
                            context.stroke(
                                line,
                                with: .linearGradient(
                                    Gradient(colors: [style.goldDeep, style.goldLight]),
                                    startPoint: p0,
                                    endPoint: p1
                                ),
                                style: StrokeStyle(lineWidth: 0.9, lineCap: .round)
                            )
                            let tipR: CGFloat = 1.35
                            context.fill(
                                Path(ellipseIn: CGRect(x: p1.x - tipR, y: p1.y - tipR, width: tipR * 2, height: tipR * 2)),
                                with: .color(style.goldLight)
                            )
                        }
                        .frame(width: dialSize, height: dialSize)
                        .allowsHitTesting(false)
                    }
                    .padding(.top, 14)

                    Spacer(minLength: 2)

                    // Middle stage: Hover micro transport on left + FLUSH RIGHT-EDGE recessed vertical knurled pitch wheel
                    HStack(alignment: .center, spacing: 6) {
                        VStack(alignment: .leading, spacing: 6) {
                            if !isIdle {
                                HStack(spacing: 4) {
                                    microSkipButton(
                                        icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                                        title: resolveText(model.previousActionTitle),
                                        actionID: model.previousActionID,
                                        direction: 1,
                                        size: 20,
                                        iconSize: 10
                                    )
                                    microSkipButton(
                                        icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                                        title: resolveText(model.nextActionTitle),
                                        actionID: model.nextActionID,
                                        direction: -1,
                                        size: 20,
                                        iconSize: 10
                                    )
                                }
                                .opacity(isDeckHovered ? 0.92 : 0.0)
                                .allowsHitTesting(isDeckHovered)
                                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isDeckHovered)
                            }
                        }
                        .padding(.leading, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)

                        QingyinKnurledCrownView(
                            variant: .verticalThumbwheel(width: 22, height: wheelHeight),
                            progressFraction: liveProgressFraction,
                            duration: effectiveDuration,
                            isEnabled: !isIdle && model.supportsSeek && effectiveDuration > 0,
                            style: style,
                            reduceMotion: reduceMotion,
                            onStepChanged: handleScrubChanged,
                            onStepEnded: handleScrubEnded
                        )
                        .jadeTooltip(resolveText("media.action.fineScrub"))
                        .accessibilityLabel(resolveText("media.action.fineScrub"))
                        .padding(.trailing, 4)
                    }

                    Spacer(minLength: 2)

                    // Refined bottom telemetry footer (`Image 2 · 1×2`)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(resolveText(model.title))
                            .font(.system(size: 10.2, weight: .medium))
                            .foregroundStyle(style.primaryInk.opacity(isIdle ? 0.62 : 0.92))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !isIdle {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                if let sub = secondaryLineText {
                                    Text(sub)
                                        .font(.system(size: 8.5, weight: .regular))
                                        .foregroundStyle(style.tertiaryInk)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                Spacer(minLength: 2)
                                if effectiveDuration > 0 {
                                    Text(JadeObsidianMediaDeckView.formatTime(liveElapsed))
                                        .font(.system(size: 8.2, weight: .regular, design: .monospaced))
                                        .foregroundStyle(style.secondaryInk.opacity(0.76))
                                        .lineLimit(1)
                                        .layoutPriority(1)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.bottom, 10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 2×2 Hero Horological Deck (`玄仪主控台` ↔ Multi-Line Synced Lyrics Back Face)

    var heroHorologicalDeck2x2Stage: some View {
        CelestialFlipDeckContainer(
            isFlipped: !isIdle && isFlippedToLyrics,
            reduceMotion: reduceMotion
        ) {
            heroHorologicalDeck2x2Front
        } back: {
            heroLyrics2x2BackFace
                .padding(11)
                .background(bentoSatinChassisBackground(style: instrumentStyle))
        }
    }

    private var heroHorologicalDeck2x2Front: some View {
        let style = instrumentStyle
        return GeometryReader { proxy in
            let dialSize = max(120, min(proxy.size.width * 0.72, proxy.size.height * 0.68))

            ZStack(alignment: .top) {
                bentoSatinChassisBackground(style: style)

                VStack(spacing: 4) {
                    Spacer(minLength: 6)

                    // Center hero horological vinyl tourbillon + right-aligned miniature knurled rotary knob (`Image 2 · 2×2`)
                    ZStack {
                        horologicalTourbillon(
                            diameter: dialSize,
                            bezelVariant: .horologicalGraduated,
                            showsTonearm: true,
                            showBezelProgressArc: false
                        )

                        // Hover-only side skip micro buttons (0 buttons at rest)
                        if !isIdle {
                            HStack {
                                microSkipButton(
                                    icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                                    title: resolveText(model.previousActionTitle),
                                    actionID: model.previousActionID,
                                    direction: 1,
                                    size: 24,
                                    iconSize: 11.5
                                )
                                Spacer(minLength: 0)
                                microSkipButton(
                                    icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                                    title: resolveText(model.nextActionTitle),
                                    actionID: model.nextActionID,
                                    direction: -1,
                                    size: 24,
                                    iconSize: 11.5
                                )
                            }
                            .padding(.horizontal, 10)
                            .opacity(isDeckHovered ? 0.92 : 0.0)
                            .allowsHitTesting(isDeckHovered)
                            .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isDeckHovered)
                        }

                        // Signature bottom-right miniature knurled gold crown aligned vertically above soundstring right cap
                        VStack {
                            Spacer(minLength: 0)
                            HStack {
                                Spacer(minLength: 0)
                                QingyinKnurledCrownView(
                                    variant: .rotaryDial(diameter: 14, showTicks: false),
                                    progressFraction: liveProgressFraction,
                                    duration: effectiveDuration,
                                    isEnabled: !isIdle && model.supportsSeek && effectiveDuration > 0,
                                    style: style,
                                    reduceMotion: reduceMotion,
                                    onStepChanged: handleScrubChanged,
                                    onStepEnded: handleScrubEnded
                                )
                                .jadeTooltip(resolveText("media.action.fineScrub"))
                                .padding(.trailing, 11)
                                .offset(y: 4)
                            }
                        }
                    }

                    // Bottom horizontal Tension Soundstring anchored between left gold pin & aligned right gold tuning cap
                    QingyinTensionSoundstringView(
                        progressFraction: isIdle ? 0.5 : liveProgressFraction,
                        isPlaying: isAcousticWaveActive && !isFlippedToLyrics,
                        isInteractive: !isIdle && model.supportsSeek && effectiveDuration > 0,
                        isScrubbing: isScrubbing,
                        appearance: .obsidianWave(showRulerTicks: false, largeRightCap: true),
                        style: style,
                        reduceMotion: reduceMotion,
                        onScrubChanged: handleScrubChanged,
                        onScrubEnded: handleScrubEnded
                    )
                    .padding(.horizontal, 13)

                    // Refined 2-line horological footer (Left: Title & Real Artist/Album/Source, Right: Monospaced 01:24 — 04:38)
                    HStack(alignment: .bottom, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(heroTitleLine)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(style.primaryInk.opacity(isIdle ? 0.62 : 0.90))
                                .lineLimit(1)
                                .truncationMode(.tail)

                            if !isIdle, let detail = heroSubtitleLine {
                                Text(detail)
                                    .font(.system(size: 8.8, weight: .regular))
                                    .foregroundStyle(style.tertiaryInk)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if !isIdle, let time = formattedTimecode(separator: " — ") {
                            Text(time)
                                .font(.system(size: 8.8, weight: .regular, design: .monospaced))
                                .foregroundStyle(style.secondaryInk.opacity(0.76))
                                .lineLimit(1)
                                .layoutPriority(1)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Top corner details: tucked countersunk brass corner screw (left) + whisper hover lyrics flip (right)
                HStack(alignment: .center, spacing: 6) {
                    if isDeckHovered {
                        microOpenAppButton(size: 18, iconSize: 10)
                            .transition(.opacity)
                    } else {
                        cornerMachinedScrew(style: style)
                    }

                    Spacer(minLength: 0)

                    if !isIdle {
                        HStack(spacing: 4) {
                            if isDeckHovered {
                                microPlaybackModeButton
                            }
                            flipLyricsMicroTrigger(isFlipped: false, compact: false)
                                .opacity(isDeckHovered ? 0.96 : 0.0)
                                .allowsHitTesting(isDeckHovered)
                        }
                        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isDeckHovered)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 9)
            }
        }
    }

    private var heroLyrics2x2BackFace: some View {
        let style = instrumentStyle
        return VStack(spacing: 8) {
            HStack(spacing: 7) {
                microOpenAppButton(size: 20, iconSize: 11)

                VStack(alignment: .leading, spacing: 1) {
                    Text(resolveText(model.title))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(style.primaryInk.opacity(0.94))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let sub = secondaryLineText {
                        Text(sub)
                            .font(.system(size: 9.5, weight: .regular))
                            .foregroundStyle(style.secondaryInk.opacity(0.76))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                flipLyricsMicroTrigger(isFlipped: true, compact: false)
            }

            Group {
                if hasLyrics {
                    Button(action: toggleFlipLyrics) {
                        GeometryReader { proxy in
                            let counts = Self.recommendedLineWindowCounts(
                                availableHeight: proxy.size.height,
                                lineStride: 23.5,
                                maxBefore: 3,
                                maxAfter: 3
                            )
                            let lines = liveLyricLines(before: counts.before, after: counts.after)
                            QingyinAdaptiveLyricStack(
                                lines: lines,
                                alignment: .center,
                                activeFontSize: 13,
                                neighborFontSize: 10.5,
                                lineSpacing: 6.5,
                                activeLineLimit: lines.count <= 4 ? 2 : 1,
                                applyEdgeFade: lines.count >= 5,
                                style: style,
                                reduceMotion: reduceMotion
                            )
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .accessibilityLabel(resolveText("media.action.toggleLyrics"))
                } else {
                    emptyLyricsPrompt(compact: false)
                }
            }

            VStack(spacing: 4) {
                if effectiveDuration > 0 {
                    QingyinTensionSoundstringView(
                        progressFraction: liveProgressFraction,
                        isPlaying: isAcousticWaveActive && isFlippedToLyrics,
                        isInteractive: model.supportsSeek,
                        isScrubbing: isScrubbing,
                        appearance: .obsidianWave(showRulerTicks: false),
                        style: style,
                        reduceMotion: reduceMotion,
                        onScrubChanged: handleScrubChanged,
                        onScrubEnded: handleScrubEnded
                    )
                }
                HStack(spacing: 6) {
                    if let time = formattedTimecode(separator: " / ") {
                        Text(time)
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(style.secondaryInk.opacity(0.82))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 6) {
                        microSkipButton(
                            icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                            title: resolveText(model.previousActionTitle),
                            actionID: model.previousActionID,
                            direction: 1,
                            size: 22,
                            iconSize: 10.5
                        )
                        Button {
                            fire(model.playPauseActionID)
                        } label: {
                            JadeIcon(
                                name: JadeIconName.resolve(model.playPauseActionIconName, fallback: isPlaying ? .pause : .play),
                                size: 11,
                                style: .engraved,
                                monochromeColor: style.goldLight
                            )
                            .frame(width: 24, height: 24)
                            .background(style.goldMid.opacity(0.16), in: Circle())
                            .overlay(Circle().strokeBorder(style.goldMid.opacity(0.42), lineWidth: 0.7))
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.92))
                        .focusEffectDisabled()
                        .accessibilityLabel(resolveText(model.playPauseActionTitle))
                        microSkipButton(
                            icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                            title: resolveText(model.nextActionTitle),
                            actionID: model.nextActionID,
                            direction: -1,
                            size: 22,
                            iconSize: 10.5
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
