import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Menu Bar Control Center Song Celadon Audio Instruments (`ADR-039` · `Image 3`)

/// Lossless translation of the Qingyin horological audio instruments into Song Celadon + Liquid Glass +
/// Warm Champagne Gold for the Menu Bar Control Center (`ADR-039`), with automatic Light (`宋瓷青玉`)
/// and Dark (`玄墨青玉`) adaptation across all four supported tile footprints:
/// - `2×2` (`card2x2`, `158×140 pt`): Frosted celadon jade vinyl disc + warm champagne-gold tonearm with soft shadow.
/// - `4×1` (`bar4x1`, `328×64 pt`): Horizontal celadon audio bar with recessed channel + braided gold tension string & bead.
/// - `2×1` (`pill2x1`, `158×64 pt`): Compact capsule pill with miniature celadon disc + lifted/engaged gold tonearm.
/// - `4×2` (`wide4x2`, `328×140 pt`): Expanded celadon stage combining large jade vinyl disc, braided gold string, & lyrics.
struct QingyinControlCenterDeckView: View {
    let tileSize: ControlCenterTileSize
    let model: JadeMediaDeckModel
    let style: QingyinInstrumentStyle
    let isPlaying: Bool
    let isIdle: Bool
    let shouldSpinVinyl: Bool
    let isScrubbing: Bool
    let liveElapsed: Double
    let effectiveDuration: Double
    let liveProgressFraction: Double
    let reduceMotion: Bool
    let resolveText: (String) -> String
    let liveLyricLines: (Int, Int) -> [JadeObsidianMediaDeckView.ResolvedLyricLine]
    let onTogglePlayPause: () -> Void
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onOpenPlayer: () -> Void
    let onScrubChanged: (Double) -> Void
    let onScrubEnded: (Double) -> Void

    @State private var isHovered = false
    @State private var isTonearmHovered = false

    private var isCapsuleTile: Bool {
        tileSize == .bar4x1 || tileSize == .pill2x1
    }

    private var tileCornerRadius: CGFloat {
        isCapsuleTile ? 32 : 20
    }

    var body: some View {
        let shapeStyle: RoundedCornerStyle = isCapsuleTile ? .circular : .continuous
        let shape = RoundedRectangle(cornerRadius: tileCornerRadius, style: shapeStyle)

        ZStack {
            // Canonical thick-rimmed Song Celadon porcelain glaze shell (`HOROLOGY_INSTRUMENT_STANDARD`)
            JadeInstrumentCeladonShell(
                shape: shape,
                palette: style.palette,
                isHighlighted: isHovered,
                brushedGoldOutline: false,
                rimThickness: isCapsuleTile ? 4.2 : 4.6
            )

            Group {
                switch tileSize {
                case .card2x2:
                    celadonCard2x2Layout
                case .bar4x1:
                    celadonAudioBar4x1Layout
                case .pill2x1:
                    celadonCompactPill2x1Layout
                case .wide4x2:
                    celadonWide4x2Layout
                case .small1x1:
                    celadonCard2x2Layout
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onHover { isHovered = $0 }
    }

    // MARK: - 2×2 Song Celadon Turntable Card (`158 × 140 pt` · Exact Image 3 Right Top Hero Scale)

    private var celadonCard2x2Layout: some View {
        GeometryReader { proxy in
            let platterDiameter = max(74, min(proxy.size.width * 0.59, proxy.size.height * 0.66))
            let baseAngle: Double = CelestialTurntableKinematics.tonearmAngleDegrees(
                isPlaying: !isIdle && isPlaying,
                isScrubbing: isScrubbing,
                progress: isIdle ? 0 : liveProgressFraction
            )
            let tonearmAngle: Double = (!isIdle && (isPlaying || isScrubbing)) ? (baseAngle + 6.0) : baseAngle

            ZStack(alignment: .bottomTrailing) {
                // Hero frosted translucent celadon jade vinyl boldly positioned top-left (`Image 3`)
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Button(action: onTogglePlayPause) {
                            QingyinSpinningVinylPlatter(
                                platterDiameter: platterDiameter,
                                shouldSpin: !isIdle && shouldSpinVinyl,
                                isPlaying: !isIdle && isPlaying,
                                style: style,
                                showOuterGoldRim: false
                            )
                            .equatable()
                            .contentShape(Circle())
                        }
                        .buttonStyle(JadePressableStyle(scale: 0.97))
                        .focusEffectDisabled()
                        .accessibilityLabel(resolveText(isIdle ? "media.action.play" : model.playPauseActionTitle))
                        .padding(.leading, 7)
                        .padding(.top, 5)

                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }

                // Articulated warm champagne-gold S-curved tonearm pivoting cleanly from frosted celadon pedestal in top-right corner
                QingyinArticulatedTonearmView(
                    canvasSize: max(proxy.size.width, proxy.size.height),
                    pivotNormalized: CGPoint(x: 0.835, y: 0.155),
                    armLength: platterDiameter * 0.70,
                    angleDegrees: tonearmAngle,
                    isEngaged: !isIdle && isPlaying,
                    isScrubbing: isScrubbing,
                    style: style,
                    reduceMotion: reduceMotion
                )
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .allowsHitTesting(false)

                // Direct Tonearm Drag-to-Scrub Zone (taps < 4pt toggle Play/Pause; drag >= 4pt scrubs groove)
                if !isIdle && model.supportsSeek && effectiveDuration > 0 {
                    Color.clear
                        .frame(width: proxy.size.width * 0.36, height: proxy.size.height * 0.62)
                        .contentShape(Rectangle())
                        .position(x: proxy.size.width * 0.80, y: proxy.size.height * 0.34)
                        .jadeCursor(.grabbing, isActive: isScrubbing)
                        .jadeCursor(.grab, isActive: isTonearmHovered && !isScrubbing)
                        .onHover { isTonearmHovered = $0 }
                        .onTapGesture(perform: onTogglePlayPause)
                        .gesture(
                            DragGesture(minimumDistance: 4, coordinateSpace: .named("weave.media.cc2x2"))
                                .onChanged { value in
                                    let fraction = CelestialTurntableKinematics.scrubFraction(
                                        fromLocation: value.location,
                                        inDialSize: proxy.size
                                    )
                                    onScrubChanged(fraction)
                                }
                                .onEnded { value in
                                    let fraction = CelestialTurntableKinematics.scrubFraction(
                                        fromLocation: value.location,
                                        inDialSize: proxy.size
                                    )
                                    onScrubEnded(fraction)
                                }
                        )
                }

                // Bottom-right serene metadata cluster with crisp clearance below the disc curve & headshell (`Image 3`)
                VStack(alignment: .trailing, spacing: 1.5) {
                    Text(resolveText(model.title))
                        .font(.system(size: 11.0, weight: .semibold))
                        .foregroundStyle(style.primaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if !isIdle, let artist = resolvedArtistLine {
                        Text(artist)
                            .font(.system(size: 9.0, weight: .regular))
                            .foregroundStyle(style.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    if !isIdle && effectiveDuration > 0 {
                        Text(JadeObsidianMediaDeckView.formatTime(liveElapsed))
                            .font(.system(size: 8.6, weight: .regular, design: .monospaced))
                            .foregroundStyle(style.tertiaryInk)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: proxy.size.width * 0.62, alignment: .trailing)
                .padding(.trailing, 10)
                .padding(.bottom, 8)

                // Hover-only quiet skip & open-player micro controls (zero clutter at rest)
                if !isIdle {
                    VStack {
                        HStack {
                            celadonMicroButton(icon: .openExternal, label: resolveText("media.action.openPlayer"), action: onOpenPlayer)
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 4) {
                            celadonMicroButton(
                                icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                                label: resolveText(model.previousActionTitle),
                                action: onPrevious
                            )
                            celadonMicroButton(
                                icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                                label: resolveText(model.nextActionTitle),
                                action: onNext
                            )
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(9)
                    .opacity(isHovered ? 0.94 : 0.0)
                    .allowsHitTesting(isHovered)
                    .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .coordinateSpace(name: "weave.media.cc2x2")
        }
    }

    // MARK: - 4×1 Song Celadon Horizontal Audio Bar (`328 × 64 pt` · `Image 3 Top Left`)

    private var celadonAudioBar4x1Layout: some View {
        HStack(alignment: .center, spacing: 11) {
            // Left miniature frosted celadon jade vinyl disc (click = Play / Pause)
            Button(action: onTogglePlayPause) {
                QingyinSpinningVinylPlatter(
                    platterDiameter: 44,
                    shouldSpin: !isIdle && shouldSpinVinyl,
                    isPlaying: !isIdle && isPlaying,
                    style: style,
                    showOuterGoldRim: false
                )
                .equatable()
                .contentShape(Circle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.95))
            .focusEffectDisabled()
            .accessibilityLabel(resolveText(isIdle ? "media.action.play" : model.playPauseActionTitle))

            // Right recessed celadon acoustic channel + smooth-to-braided gold string + gold slider bead + single-line telemetry
            VStack(spacing: 3) {
                QingyinTensionSoundstringView(
                    progressFraction: isIdle ? 0.0 : liveProgressFraction,
                    isPlaying: !isIdle && isPlaying,
                    isInteractive: !isIdle && model.supportsSeek && effectiveDuration > 0,
                    isScrubbing: isScrubbing,
                    appearance: .celadonBraidedChannel,
                    style: style,
                    reduceMotion: reduceMotion,
                    onScrubChanged: onScrubChanged,
                    onScrubEnded: onScrubEnded
                )

                HStack(spacing: 6) {
                    if !isIdle && isHovered {
                        celadonMicroButton(
                            icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                            label: resolveText(model.previousActionTitle),
                            size: 16,
                            iconSize: 8.5,
                            action: onPrevious
                        )
                    }

                    Text(barTelemetryLine)
                        .font(.system(size: 9.8, weight: .regular).monospacedDigit())
                        .foregroundStyle(style.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .center)

                    if !isIdle && isHovered {
                        celadonMicroButton(
                            icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                            label: resolveText(model.nextActionTitle),
                            size: 16,
                            iconSize: 8.5,
                            action: onNext
                        )
                    }
                }
                .frame(height: 15)
                .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
    }

    // MARK: - 2×1 Song Celadon Compact Pill (`158 × 64 pt` · `Image 3 Bottom Left`)

    private var celadonCompactPill2x1Layout: some View {
        let tonearmAngle: Double = (!isIdle && isPlaying)
            ? CelestialTurntableKinematics.tonearmAngleDegrees(
                isPlaying: true,
                isScrubbing: isScrubbing,
                progress: liveProgressFraction
            )
            : CelestialTurntableKinematics.compactParkedTonearmDegrees

        return HStack(alignment: .center, spacing: 8) {
            // Miniature frosted celadon vinyl + articulated gold tonearm (visibly lifted when paused/idle)
            Button(action: onTogglePlayPause) {
                ZStack {
                    QingyinSpinningVinylPlatter(
                        platterDiameter: 42,
                        shouldSpin: !isIdle && shouldSpinVinyl,
                        isPlaying: !isIdle && isPlaying,
                        style: style,
                        showOuterGoldRim: false
                    )
                    .equatable()

                    QingyinArticulatedTonearmView(
                        canvasSize: 48,
                        pivotNormalized: CGPoint(x: 0.87, y: 0.16),
                        armLength: 27,
                        angleDegrees: tonearmAngle,
                        isEngaged: !isIdle && isPlaying,
                        isScrubbing: false,
                        style: style,
                        reduceMotion: reduceMotion
                    )
                    .allowsHitTesting(false)
                }
                .frame(width: 48, height: 48)
                .contentShape(Circle())
            }
            .buttonStyle(JadePressableStyle(scale: 0.95))
            .focusEffectDisabled()
            .accessibilityLabel(resolveText(isIdle ? "media.action.play" : model.playPauseActionTitle))

            // Compact track title + artist/status line (click text opens player)
            Button(action: onOpenPlayer) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(resolveText(model.title))
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(style.primaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Text(pillStatusLine)
                        .font(.system(size: 9.2, weight: .regular))
                        .foregroundStyle(style.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
    }

    // MARK: - 4×2 Expanded Song Celadon Audio Stage (`328 × 140 pt`)

    private var celadonWide4x2Layout: some View {
        HStack(alignment: .center, spacing: 14) {
            CelestialVinylTourbillonView(
                diameter: 108,
                isPlaying: !isIdle && isPlaying,
                isIdle: isIdle,
                vinylSpinning: !isIdle && shouldSpinVinyl,
                isScrubbing: isScrubbing,
                progressFraction: isIdle ? 0 : liveProgressFraction,
                hasKnownDuration: !isIdle && effectiveDuration > 0,
                supportsSeek: !isIdle && model.supportsSeek,
                reduceMotion: reduceMotion,
                style: style,
                bezelVariant: .none,
                showsTonearm: true,
                showBezelProgressArc: false,
                trackSwapOffset: 0,
                onTogglePlayPause: onTogglePlayPause,
                onScrubChanged: onScrubChanged,
                onScrubEnded: onScrubEnded
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(resolveText(model.title))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(style.primaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if !isIdle, let artist = resolvedArtistLine {
                            Text(artist)
                                .font(.system(size: 10.5, weight: .regular))
                                .foregroundStyle(style.secondaryInk)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    celadonMicroButton(icon: .openExternal, label: resolveText("media.action.openPlayer"), action: onOpenPlayer)
                }

                if !isIdle && (!model.lyrics.isEmpty || model.currentLyric != nil) {
                    QingyinAdaptiveLyricStack(
                        lines: liveLyricLines(0, 1),
                        alignment: .leading,
                        activeFontSize: 10.5,
                        neighborFontSize: 9.0,
                        lineSpacing: 2,
                        activeLineLimit: 1,
                        applyEdgeFade: false,
                        style: style,
                        reduceMotion: reduceMotion
                    )
                    .frame(maxWidth: .infinity, maxHeight: 30, alignment: .leading)
                } else {
                    Spacer(minLength: 4)
                }

                QingyinTensionSoundstringView(
                    progressFraction: isIdle ? 0.0 : liveProgressFraction,
                    isPlaying: !isIdle && isPlaying,
                    isInteractive: !isIdle && model.supportsSeek && effectiveDuration > 0,
                    isScrubbing: isScrubbing,
                    appearance: .celadonBraidedChannel,
                    style: style,
                    reduceMotion: reduceMotion,
                    onScrubChanged: onScrubChanged,
                    onScrubEnded: onScrubEnded
                )

                HStack(spacing: 6) {
                    if !isIdle && effectiveDuration > 0 {
                        Text("\(JadeObsidianMediaDeckView.formatTime(liveElapsed)) / \(JadeObsidianMediaDeckView.formatTime(effectiveDuration))")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(style.tertiaryInk)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if !isIdle {
                        HStack(spacing: 5) {
                            celadonMicroButton(
                                icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                                label: resolveText(model.previousActionTitle),
                                action: onPrevious
                            )
                            celadonMicroButton(
                                icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                                label: resolveText(model.nextActionTitle),
                                action: onNext
                            )
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
    }

    // MARK: - Helpers

    private var resolvedArtistLine: String? {
        let sub = model.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let sub, !sub.isEmpty { return resolveText(sub) }
        if let source = model.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !source.isEmpty,
           source != resolveText(model.title) {
            return source
        }
        return nil
    }

    private var barTelemetryLine: String {
        let title = resolveText(model.title)
        var head = title
        if !isIdle, let artist = resolvedArtistLine {
            head = "\(title) — \(artist)"
        }
        if !isIdle && effectiveDuration > 0 {
            let clock = "\(JadeObsidianMediaDeckView.formatTime(liveElapsed)) / \(JadeObsidianMediaDeckView.formatTime(effectiveDuration))"
            return "\(head) · \(clock)"
        }
        return head
    }

    private var pillStatusLine: String {
        if isIdle {
            return model.sourceName ?? resolveText("media.state.paused")
        }
        let artist = resolvedArtistLine
        if !isPlaying {
            let pausedWord = resolveText("media.state.paused")
            if let artist { return "\(artist) · \(pausedWord)" }
            return pausedWord
        }
        if let artist { return artist }
        if effectiveDuration > 0 {
            return JadeObsidianMediaDeckView.formatTime(liveElapsed)
        }
        return model.sourceName ?? ""
    }

    private func celadonMicroButton(
        icon: JadeIconName,
        label: String,
        size: CGFloat = 20,
        iconSize: CGFloat = 10,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            JadeIcon(
                name: icon,
                size: iconSize,
                style: .engraved,
                monochromeColor: style.secondaryInk
            )
            .frame(width: size, height: size)
            .background(style.channelTop.opacity(0.42), in: Circle())
            .overlay(Circle().strokeBorder(style.bezelStrokeOuter.opacity(0.65), lineWidth: 0.6))
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(label)
        .accessibilityLabel(label)
    }
}
