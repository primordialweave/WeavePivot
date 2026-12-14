import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Obsidian Gold (`鎏金墨玉`) & Liquid Celadon Jade renderer for `JadeDeclarativeNode.mediaDeck` (`清音`).
/// Designed across all five Island footprints (`1×1`, `2×1`, `1×2`, `2×2`, and dedicated compartment)
/// with a sculptural Obsidian Vinyl Turntable idle deck, Sleeve-and-Vinyl hero expansion when lyrics are off,
/// interactive waveform scrubbing, synced L4 `.inset` lyrics, and Mist shielding.
public struct JadeObsidianMediaDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeMediaDeckModel
    public let crownColor: Color
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var liveClockDate: Date = Date()
    @State private var localScrubFraction: Double?
    @State private var isScrubbing = false
    @State private var vinylSpinning = false

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeMediaDeckModel,
        crownColor: Color = Color(red: 0.902, green: 0.812, blue: 0.627),
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.resolveText = resolveText
        self.onAction = onAction
    }

    // MARK: - Obsidian Gold Tokens

    private var champagne: Color { Color(red: 0.902, green: 0.812, blue: 0.627) }
    private var champagneBright: Color { Color(red: 0.965, green: 0.902, blue: 0.761) }
    private var primaryInk: Color { Color(red: 0.968, green: 0.953, blue: 0.918) }
    private var secondaryInk: Color { Color(red: 0.720, green: 0.694, blue: 0.646) }
    private var obsidianGlyph: Color { Color(red: 0.055, green: 0.051, blue: 0.047) }

    private var accentColor: Color {
        if let hex = model.ambientHex, let parsed = Self.color(fromHex: hex) {
            return parsed
        }
        return crownColor
    }

    private var decodedArtworkImage: NSImage? {
        guard let base64 = model.artworkBase64, !base64.isEmpty else { return nil }
        return MediaDeckImageCache.shared.artworkImage(for: base64)
    }

    private var hasCoverArtwork: Bool {
        decodedArtworkImage != nil && !model.isAppIconFallback
    }

    private var appIconImage: NSImage? {
        guard let path = model.artworkAppPath, !path.isEmpty else { return nil }
        return MediaDeckImageCache.shared.appIcon(for: path)
    }

    private var isPlaying: Bool { model.status == .playing }
    private var hasLyrics: Bool { !model.lyrics.isEmpty || model.currentLyric != nil }
    private var isShowingLyrics: Bool { hasLyrics && model.showsLyricsMode }

    private var effectiveDuration: Double {
        max(0, model.duration ?? 0)
    }

    private var hasPlaybackClock: Bool {
        effectiveDuration > 0 || model.position != nil
    }

    private var liveElapsed: Double {
        if let localScrubFraction, effectiveDuration > 0 {
            return max(0, min(effectiveDuration, localScrubFraction * effectiveDuration))
        }
        let base = max(0, model.position ?? 0)
        guard isPlaying, let capturedEpoch = model.positionCapturedAtEpoch else {
            return effectiveDuration > 0 ? min(effectiveDuration, base) : base
        }
        let delta = max(0, liveClockDate.timeIntervalSince1970 - capturedEpoch)
        let projected = base + delta
        return effectiveDuration > 0 ? min(effectiveDuration, projected) : projected
    }

    private var liveProgressFraction: Double {
        if let localScrubFraction {
            return max(0, min(1, localScrubFraction))
        }
        guard effectiveDuration > 0 else { return 0 }
        return max(0, min(1, liveElapsed / effectiveDuration))
    }

    private var liveLyricsTriplet: (previous: String?, current: String?, next: String?) {
        let entries = model.lyrics
        guard !entries.isEmpty else {
            return (model.previousLyric, model.currentLyric, model.nextLyric)
        }
        let timed = entries.compactMap { entry -> (Double, String)? in
            guard let t = entry.time else { return nil }
            return (t, entry.text)
        }
        if timed.isEmpty {
            let plain = entries.map(\.text)
            let p0 = plain.indices.contains(0) ? plain[0] : nil
            let p1 = plain.indices.contains(1) ? plain[1] : nil
            let p2 = plain.indices.contains(2) ? plain[2] : nil
            return (nil, p0, p1 ?? p2)
        }
        let pos = liveElapsed + 0.15
        var activeIndex = 0
        for idx in timed.indices {
            if timed[idx].0 <= pos {
                activeIndex = idx
            } else {
                break
            }
        }
        let prev = activeIndex > 0 ? timed[activeIndex - 1].1 : nil
        let curr = timed[activeIndex].1
        let next = activeIndex + 1 < timed.count ? timed[activeIndex + 1].1 : nil
        return (prev, curr, next)
    }

    private var liveTickIdentity: String {
        let shouldTick = isPlaying && (hasPlaybackClock || !model.lyrics.isEmpty)
        return "\(shouldTick)|\(model.title)|\(model.positionCapturedAtEpoch ?? 0)"
    }

    public var body: some View {
        Group {
            switch model.status {
            case .playing, .paused:
                activeDeckBody
            case .idle:
                idleDeckBody
            case .permissionNeeded:
                permissionDeckBody
            case .mistRedacted:
                mistRedactedDeckBody
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            syncVinylSpin()
        }
        .onChange(of: model.status) { _, _ in
            localScrubFraction = nil
            syncVinylSpin()
        }
        .onChange(of: reduceMotion) { _, _ in
            syncVinylSpin()
        }
        .task(id: liveTickIdentity) {
            guard isPlaying && (hasPlaybackClock || !model.lyrics.isEmpty) else { return }
            liveClockDate = Date()
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { break }
                liveClockDate = Date()
            }
        }
    }

    private func syncVinylSpin() {
        let shouldSpin = isPlaying && !reduceMotion
        guard shouldSpin != vinylSpinning else { return }
        if shouldSpin {
            withAnimation(.linear(duration: 14).repeatForever(autoreverses: false)) {
                vinylSpinning = true
            }
        } else {
            withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
                vinylSpinning = false
            }
        }
    }

    // MARK: - Idle Deck Switcher (Obsidian Turntable Centerpiece — Zero Dead Void)

    @ViewBuilder
    private var idleDeckBody: some View {
        switch model.layout {
        case .compact1x1:
            idle1x1Layout
        case .wide2x1:
            idle2x1Layout
        case .tall1x2:
            idle1x2Layout
        case .canvas2x2:
            idle2x2Layout
        case .compartment:
            idleCompartmentLayout
        }
    }

    private var idle1x1Layout: some View {
        HStack(spacing: 8) {
            turntablePlatterButton(size: 46, showTonearm: true)

            VStack(alignment: .leading, spacing: 6) {
                Text(resolveText(model.title))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(primaryInk.opacity(0.92))
                    .lineLimit(1)

                idleFocalPlayButton(diameter: 24, iconSize: 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var idle2x1Layout: some View {
        HStack(spacing: 12) {
            turntablePlatterButton(size: 56, showTonearm: true)

            VStack(alignment: .leading, spacing: 4) {
                if model.sourceName != nil {
                    sourceChip(compact: true)
                }
                Text(resolveText(model.title))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                idleFocalPlayButton(diameter: 30, iconSize: 11.5)
                openAppIconButton(size: 26)
            }
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var idle1x2Layout: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)

            turntablePlatterButton(size: 86, showTonearm: true)

            Text(resolveText(model.title))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(primaryInk.opacity(0.94))
                .lineLimit(1)

            HStack(spacing: 8) {
                idleFocalPlayButton(diameter: 28, iconSize: 11)
                openAppIconButton(size: 26)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var idle2x2Layout: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)

            turntablePlatterButton(size: 102, showTonearm: true)

            Text(resolveText(model.title))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(primaryInk)
                .lineLimit(1)

            HStack(spacing: 8) {
                idlePrimaryPlayPill(compact: false)
                compactActionPill(
                    title: resolveText("media.action.openPlayer"),
                    icon: .openExternal,
                    actionID: model.openAppActionID
                )
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var idleCompartmentLayout: some View {
        HStack(alignment: .center, spacing: 20) {
            turntablePlatterButton(size: 126, showTonearm: true)

            VStack(alignment: .leading, spacing: 10) {
                sourceChip(compact: false)

                Text(resolveText(model.title))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    idlePrimaryPlayPill(compact: false)
                    compactActionPill(
                        title: resolveText("media.action.openPlayer"),
                        icon: .openExternal,
                        actionID: model.openAppActionID
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func idleFocalPlayButton(diameter: CGFloat, iconSize: CGFloat) -> some View {
        Button {
            fire(model.playPauseActionID)
        } label: {
            JadeIcon(
                name: .play,
                size: iconSize,
                style: .engraved,
                monochromeColor: obsidianGlyph
            )
            .frame(width: diameter, height: diameter)
            .background(
                LinearGradient(
                    colors: [champagneBright, champagne],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: Circle()
            )
            .shadow(color: champagne.opacity(0.28), radius: 5, y: 1.5)
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(resolveText("media.action.play"))
        .accessibilityLabel(resolveText("media.action.play"))
    }

    private func idlePrimaryPlayPill(compact: Bool) -> some View {
        Button {
            fire(model.playPauseActionID)
        } label: {
            HStack(spacing: 5) {
                JadeIcon(
                    name: .play,
                    size: compact ? 9.5 : 10.5,
                    style: .engraved,
                    monochromeColor: obsidianGlyph
                )
                Text(resolveText("media.action.play"))
                    .font(.system(size: compact ? 10 : 11, weight: .semibold))
                    .foregroundStyle(obsidianGlyph)
                    .lineLimit(1)
            }
            .padding(.horizontal, compact ? 10 : 13)
            .padding(.vertical, compact ? 4.5 : 5.5)
            .background(
                LinearGradient(
                    colors: [champagneBright, champagne],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule(style: .circular)
            )
            .shadow(color: champagne.opacity(0.24), radius: 5, y: 1.5)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focusEffectDisabled()
        .accessibilityLabel(resolveText("media.action.play"))
    }

    // MARK: - Active Deck Switcher (5 Adaptive Layouts)

    @ViewBuilder
    private var activeDeckBody: some View {
        switch model.layout {
        case .compact1x1:
            compact1x1Layout
        case .wide2x1:
            wide2x1Layout
        case .tall1x2:
            tall1x2Layout
        case .canvas2x2:
            canvas2x2Layout
        case .compartment:
            compartmentLayout
        }
    }

    // MARK: - 1×1 Layout (125 × 80 pt inner)

    private var compact1x1Layout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                artworkStage(size: 38, cornerRadius: 9, vinylPeek: 0, showLivePill: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(resolveText(model.title))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)
                    if let line = secondaryLineText {
                        Text(line)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                transportCluster(
                    focalSize: 25,
                    sideSize: 20,
                    iconSize: 10,
                    spacing: 8
                )
            }
            .frame(maxWidth: .infinity, alignment: .center)

            slimHairlineProgress
        }
    }

    // MARK: - 2×1 Layout (284 × 80 pt inner)

    private var wide2x1Layout: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                artworkStage(
                    size: 50,
                    cornerRadius: 11,
                    vinylPeek: hasCoverArtwork ? 7 : 0,
                    showLivePill: true
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(resolveText(model.title))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(1)

                    if isShowingLyrics, let lyric = liveLyricsTriplet.current, !lyric.isEmpty {
                        Text(lyric)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(champagne.opacity(0.95))
                            .lineLimit(1)
                    } else if let line = secondaryLineText {
                        Text(line)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }

                    HStack(spacing: 5) {
                        if let source = model.sourceName, !source.isEmpty {
                            Text(source)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(champagne.opacity(0.82))
                                .lineLimit(1)
                        }
                        if effectiveDuration > 0 {
                            Text("\(Self.formatTime(liveElapsed)) / \(Self.formatTime(effectiveDuration))")
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(secondaryInk.opacity(0.88))
                                .lineLimit(1)
                        } else if model.position != nil {
                            Text(Self.formatTime(liveElapsed))
                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                .foregroundStyle(secondaryInk.opacity(0.88))
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 5) {
                    if hasLyrics {
                        lyricsTogglePill(compact: true)
                    }
                    transportCluster(
                        focalSize: 26,
                        sideSize: 21,
                        iconSize: 10.5,
                        spacing: 4
                    )
                }
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)
            }

            waveformScrubber(barCount: 28, barHeight: 11, showTimestamps: false)
        }
    }

    // MARK: - 1×2 Layout (125 × 190 pt inner)

    private var tall1x2Layout: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                sourceChip(compact: true)
                Spacer(minLength: 2)
                if hasLyrics {
                    lyricsTogglePill(compact: true)
                }
            }

            if isShowingLyrics {
                syncedLyricsStage(compact: true)
                    .frame(height: 62)
            } else {
                // Hero cover / turntable fills vertical center cleanly without overflowing bottom controls
                artworkStage(
                    size: 64,
                    cornerRadius: 13,
                    vinylPeek: hasCoverArtwork ? 12 : 0,
                    showLivePill: true
                )
                .frame(height: 66)
            }

            VStack(spacing: 1.5) {
                Text(resolveText(model.title))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                if let line = secondaryLineText {
                    Text(line)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)

            waveformScrubber(barCount: 18, barHeight: 9, showTimestamps: hasPlaybackClock)

            transportCluster(
                focalSize: 26,
                sideSize: 21,
                iconSize: 10,
                spacing: 8
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    // MARK: - 2×2 Layout (284 × 190 pt inner)

    private var canvas2x2Layout: some View {
        VStack(alignment: .leading, spacing: isShowingLyrics ? 6 : 8) {
            if isShowingLyrics {
                // Lyrics-ON layout: compact top header + generous synced lyrics stage
                HStack(alignment: .center, spacing: 10) {
                    artworkStage(size: 48, cornerRadius: 11, vinylPeek: 0, showLivePill: true)

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            sourceChip(compact: true)
                            Spacer(minLength: 2)
                            lyricsTogglePill(compact: true)
                        }

                        Text(resolveText(model.title))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(primaryInk)
                            .lineLimit(1)

                        if let line = subtitleWithAlbum {
                            Text(line)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                syncedLyricsStage(compact: false)
                    .frame(maxHeight: .infinity)
            } else {
                // Lyrics-OFF / No-lyrics Hero layout: Sleeve + spinning vinyl disc fills the stage
                HStack(alignment: .center, spacing: 12) {
                    artworkStage(
                        size: 90,
                        cornerRadius: 14,
                        vinylPeek: hasCoverArtwork ? 26 : 0,
                        showLivePill: true
                    )

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            sourceChip(compact: true)
                            Spacer(minLength: 2)
                            if hasLyrics {
                                lyricsTogglePill(compact: true)
                            }
                        }

                        Text(resolveText(model.title))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(primaryInk)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)

                        if let line = subtitleWithAlbum {
                            Text(line)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity, alignment: .center)
            }

            waveformScrubber(barCount: 30, barHeight: isShowingLyrics ? 11 : 13, showTimestamps: hasPlaybackClock)

            HStack(spacing: 0) {
                playbackModeButton(size: 24)
                Spacer(minLength: 0)
                transportCluster(
                    focalSize: 29,
                    sideSize: 24,
                    iconSize: 11,
                    spacing: 14
                )
                Spacer(minLength: 0)
                openAppIconButton(size: 24)
            }
        }
    }

    // MARK: - Compartment Layout (436 × 168 pt inner)

    private var compartmentLayout: some View {
        HStack(alignment: .center, spacing: isShowingLyrics ? 16 : 18) {
            artworkStage(
                size: isShowingLyrics ? 116 : 132,
                cornerRadius: 18,
                vinylPeek: hasCoverArtwork ? (isShowingLyrics ? 20 : 34) : 0,
                showLivePill: true
            )

            VStack(alignment: .leading, spacing: isShowingLyrics ? 7 : 9) {
                HStack(spacing: 6) {
                    sourceChip(compact: false)
                    Spacer(minLength: 4)
                    if hasLyrics {
                        lyricsTogglePill(compact: false)
                    }
                    openAppIconButton(size: 24)
                }

                VStack(alignment: .leading, spacing: isShowingLyrics ? 2 : 3) {
                    Text(resolveText(model.title))
                        .font(.system(size: isShowingLyrics ? 15 : 16.5, weight: .semibold))
                        .foregroundStyle(primaryInk)
                        .lineLimit(isShowingLyrics ? 1 : 2)
                    if let line = subtitleWithAlbum {
                        Text(line)
                            .font(.system(size: isShowingLyrics ? 11.5 : 12, weight: .medium))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(1)
                    }
                }

                if isShowingLyrics {
                    syncedLyricsStage(compact: false)
                        .frame(height: 54)
                } else {
                    Spacer(minLength: 2)
                }

                waveformScrubber(barCount: 36, barHeight: isShowingLyrics ? 12 : 14, showTimestamps: hasPlaybackClock)

                HStack(spacing: 12) {
                    playbackModeButton(size: 26)
                    transportCluster(
                        focalSize: 33,
                        sideSize: 27,
                        iconSize: 12,
                        spacing: 12
                    )
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Permission / Mist States

    private var permissionDeckBody: some View {
        VStack(spacing: 7) {
            Spacer(minLength: 0)
            JadeIcon(name: .music, size: model.layout == .compact1x1 ? 18 : 22, style: .engraved, monochromeColor: champagne)
            Text(resolveText(model.title))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(primaryInk)
                .lineLimit(1)
            if model.layout != .compact1x1, let sub = model.subtitle {
                Text(resolveText(sub))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(secondaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            compactActionPill(
                title: resolveText("media.action.openSettings"),
                icon: .settings,
                actionID: model.openSettingsActionID
            )
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var mistRedactedDeckBody: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            JadeIcon(name: .mistVeil, size: model.layout == .compact1x1 ? 16 : 20, style: .engraved, monochromeColor: champagne)
            Text(resolveText(model.title))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(primaryInk.opacity(0.84))
                .lineLimit(1)
            if model.layout != .compact1x1, let sub = model.subtitle {
                Text(resolveText(sub))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(secondaryInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Turntable & Sleeve-Vinyl Subcomponents

    private func turntablePlatterButton(size: CGFloat, showTonearm: Bool) -> some View {
        Button {
            fire(model.status == .idle ? model.playPauseActionID : model.openAppActionID)
        } label: {
            ObsidianTurntablePlatter(
                size: size,
                isPlaying: isPlaying,
                vinylSpinning: vinylSpinning,
                showTonearm: showTonearm,
                appIcon: appIconImage,
                sourceIconName: model.sourceIconName,
                accentColor: accentColor,
                champagne: champagne,
                champagneBright: champagneBright
            )
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focusEffectDisabled()
        .accessibilityLabel(resolveText(model.status == .idle ? "media.action.play" : "media.action.openPlayer"))
    }

    @ViewBuilder
    private func artworkStage(
        size: CGFloat,
        cornerRadius: CGFloat,
        vinylPeek: CGFloat,
        showLivePill: Bool
    ) -> some View {
        Button {
            fire(model.openAppActionID)
        } label: {
            if let art = decodedArtworkImage, !model.isAppIconFallback {
                let activePeek = vinylPeek > 0 ? (isPlaying ? vinylPeek + 3 : vinylPeek) : 0
                ZStack(alignment: .leading) {
                    if activePeek > 0 {
                        let discSize = size * 0.88
                        ObsidianTurntablePlatter(
                            size: discSize,
                            isPlaying: isPlaying,
                            vinylSpinning: vinylSpinning,
                            showTonearm: false,
                            appIcon: nil,
                            sourceIconName: model.sourceIconName,
                            accentColor: accentColor,
                            champagne: champagne,
                            champagneBright: champagneBright
                        )
                        .offset(x: size - discSize + activePeek)
                        .animation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion), value: isPlaying)
                    }

                    ZStack(alignment: .bottomTrailing) {
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: size, height: size)
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [champagneBright.opacity(0.45), Color.white.opacity(0.08)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 0.75
                                    )
                            )
                            .shadow(color: accentColor.opacity(isPlaying ? 0.28 : 0.12), radius: size > 70 ? 10 : 5, y: 2.5)

                        if showLivePill && isPlaying {
                            miniEqualizerPill
                                .offset(x: -4, y: -4)
                        }
                    }
                }
                .frame(width: size + activePeek, height: size, alignment: .leading)
            } else {
                ZStack(alignment: .bottomTrailing) {
                    ObsidianTurntablePlatter(
                        size: size,
                        isPlaying: isPlaying,
                        vinylSpinning: vinylSpinning,
                        showTonearm: size >= 64,
                        appIcon: appIconImage,
                        sourceIconName: model.sourceIconName,
                        accentColor: accentColor,
                        champagne: champagne,
                        champagneBright: champagneBright
                    )
                    if showLivePill && isPlaying {
                        miniEqualizerPill
                            .offset(x: -2, y: -2)
                    }
                }
            }
        }
        .buttonStyle(JadePressableStyle(scale: 0.95))
        .focusEffectDisabled()
        .accessibilityLabel(resolveText("media.action.openPlayer"))
    }

    private var miniEqualizerPill: some View {
        MediaRhythmEqualizerPill(
            isPlaying: isPlaying,
            reduceMotion: reduceMotion,
            trackKey: model.title,
            champagne: champagne,
            champagneBright: champagneBright
        )
    }

    private func sourceChip(compact: Bool) -> some View {
        Button {
            fire(model.openAppActionID)
        } label: {
            HStack(spacing: 4) {
                if let appIcon = appIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: compact ? 11 : 13, height: compact ? 11 : 13)
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                } else {
                    JadeIcon(
                        name: JadeIconName.resolve(model.sourceIconName, fallback: .music),
                        size: compact ? 9.5 : 10.5,
                        style: .engraved,
                        monochromeColor: champagne
                    )
                }
                Text(model.sourceName ?? resolveText("media.plugin.title"))
                    .font(.system(size: compact ? 9 : 10, weight: .semibold))
                    .foregroundStyle(champagne.opacity(0.92))
                    .lineLimit(1)
            }
            .padding(.horizontal, compact ? 6 : 7.5)
            .padding(.vertical, compact ? 2.5 : 3)
            .jadeSurface(.inset, radius: 9)
        }
        .buttonStyle(JadePressableStyle(scale: 0.96))
        .focusEffectDisabled()
    }

    private func lyricsTogglePill(compact: Bool) -> some View {
        let active = model.showsLyricsMode
        return Button {
            fire(model.toggleLyricsActionID)
        } label: {
            Text(resolveText("media.action.lyricsShort"))
                .font(.system(size: compact ? 9 : 10, weight: .semibold))
                .foregroundStyle(active ? obsidianGlyph : champagne.opacity(0.90))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, compact ? 6 : 7.5)
                .padding(.vertical, compact ? 2.5 : 3)
                .modifier(OptionalActiveGoldPillModifier(active: active, goldFill: champagneBright))
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focusEffectDisabled()
        .fixedSize(horizontal: true, vertical: false)
        .jadeTooltip(resolveText("media.action.toggleLyrics"))
        .accessibilityLabel(resolveText("media.action.toggleLyrics"))
    }

    private func playbackModeButton(size: CGFloat) -> some View {
        let mode = model.playbackMode
        let label = resolveText(mode.titleKey)
        return Button {
            fire(model.cyclePlaybackModeActionID)
        } label: {
            JadeIcon(
                name: JadeIconName.resolve(mode.iconName, fallback: .playShuffle),
                size: size >= 26 ? 12 : 11,
                style: .engraved,
                monochromeColor: champagne.opacity(0.92)
            )
            .frame(width: size, height: size)
            .jadeSurface(.inset, radius: size * 0.5)
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(label)
        .accessibilityLabel(label)
    }

    private func openAppIconButton(size: CGFloat) -> some View {
        Button {
            fire(model.openAppActionID)
        } label: {
            JadeIcon(name: .openExternal, size: 11, style: .engraved, monochromeColor: secondaryInk)
                .frame(width: size, height: size)
                .jadeSurface(.inset, radius: size * 0.5)
                .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(resolveText("media.action.openPlayer"))
        .accessibilityLabel(resolveText("media.action.openPlayer"))
    }

    private func transportCluster(
        focalSize: CGFloat,
        sideSize: CGFloat,
        iconSize: CGFloat,
        spacing: CGFloat
    ) -> some View {
        HStack(spacing: spacing) {
            Button {
                fire(model.previousActionID)
            } label: {
                JadeIcon(
                    name: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                    size: iconSize,
                    style: .engraved,
                    monochromeColor: primaryInk.opacity(0.88)
                )
                .frame(width: sideSize, height: sideSize)
                .jadeSurface(.inset, radius: sideSize * 0.5)
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .focusEffectDisabled()
            .accessibilityLabel(resolveText(model.previousActionTitle))

            Button {
                fire(model.playPauseActionID)
            } label: {
                JadeIcon(
                    name: JadeIconName.resolve(model.playPauseActionIconName, fallback: isPlaying ? .pause : .play),
                    size: iconSize + 1.5,
                    style: .engraved,
                    monochromeColor: obsidianGlyph
                )
                .frame(width: focalSize, height: focalSize)
                .background(
                    LinearGradient(
                        colors: [champagneBright, champagne],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: Circle()
                )
                .shadow(color: champagne.opacity(0.30), radius: 6, y: 2)
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .focusEffectDisabled()
            .accessibilityLabel(resolveText(model.playPauseActionTitle))

            Button {
                fire(model.nextActionID)
            } label: {
                JadeIcon(
                    name: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                    size: iconSize,
                    style: .engraved,
                    monochromeColor: primaryInk.opacity(0.88)
                )
                .frame(width: sideSize, height: sideSize)
                .jadeSurface(.inset, radius: sideSize * 0.5)
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .focusEffectDisabled()
            .accessibilityLabel(resolveText(model.nextActionTitle))
        }
    }

    private func syncedLyricsStage(compact: Bool) -> some View {
        let triplet = liveLyricsTriplet
        return VStack(alignment: compact ? .center : .leading, spacing: 2) {
            if let prev = triplet.previous, !prev.isEmpty {
                Text(prev)
                    .font(.system(size: compact ? 8.5 : 9.5, weight: .regular))
                    .foregroundStyle(primaryInk.opacity(0.34))
                    .lineLimit(1)
            }
            if let curr = triplet.current, !curr.isEmpty {
                Text(curr)
                    .font(.system(size: compact ? 10 : 11, weight: .semibold))
                    .foregroundStyle(champagneBright)
                    .multilineTextAlignment(compact ? .center : .leading)
                    .lineLimit(1)
            }
            if let next = triplet.next, !next.isEmpty {
                Text(next)
                    .font(.system(size: compact ? 8.5 : 9.5, weight: .regular))
                    .foregroundStyle(primaryInk.opacity(0.46))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compact ? .center : .leading)
        .padding(.horizontal, compact ? 5 : 9)
        .padding(.vertical, 4)
        .clipped()
        .jadeSurface(.inset, radius: 10)
    }

    private var slimHairlineProgress: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 2.5)
                if effectiveDuration > 0 && liveProgressFraction > 0 {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [champagne, champagneBright],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(3, width * liveProgressFraction), height: 2.5)
                }
            }
        }
        .frame(height: 3)
    }

    private func waveformScrubber(barCount: Int, barHeight: CGFloat, showTimestamps: Bool) -> some View {
        let samples = resampledWaveform(count: barCount)
        let fraction = liveProgressFraction
        let hasKnownDuration = effectiveDuration > 0
        let interactive = model.supportsSeek && hasKnownDuration

        return VStack(spacing: 2) {
            GeometryReader { proxy in
                let width = max(1, proxy.size.width)
                let headIndex = hasKnownDuration
                    ? min(barCount - 1, max(0, Int((fraction * Double(barCount)).rounded(.down))))
                    : -1

                ZStack(alignment: .leading) {
                    MediaRhythmWaveformBars(
                        samples: samples,
                        barHeight: barHeight,
                        fraction: fraction,
                        headIndex: headIndex,
                        hasKnownDuration: hasKnownDuration,
                        isPlaying: isPlaying,
                        reduceMotion: reduceMotion,
                        trackKey: model.title,
                        champagne: champagne,
                        champagneBright: champagneBright
                    )

                    if hasKnownDuration {
                        Capsule()
                            .fill(champagneBright)
                            .frame(width: 2, height: barHeight + 2)
                            .offset(x: max(0, min(width - 2, width * fraction - 1)))
                            .shadow(color: champagneBright.opacity(0.45), radius: 3)
                    }
                }
                .contentShape(Rectangle())
                .jadeCursor(isScrubbing ? .grabbing : .grab, isActive: interactive)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard interactive else { return }
                            isScrubbing = true
                            localScrubFraction = max(0, min(1, value.location.x / width))
                        }
                        .onEnded { value in
                            guard interactive else { return }
                            isScrubbing = false
                            let target = max(0, min(1, value.location.x / width))
                            localScrubFraction = target
                            onAction(
                                JadeDeclarativeActionEvent(
                                    pluginID: pluginID,
                                    surfaceID: surfaceID,
                                    actionID: model.seekActionID,
                                    fieldValues: ["fraction": .double(target)]
                                )
                            )
                        }
                )
                .onDisappear {
                    isScrubbing = false
                }
            }
            .frame(height: barHeight + 2)

            if showTimestamps {
                HStack {
                    Text(Self.formatTime(liveElapsed))
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(secondaryInk.opacity(0.92))
                    Spacer(minLength: 4)
                    Text(hasKnownDuration ? Self.formatTime(effectiveDuration) : "--:--")
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(secondaryInk.opacity(0.78))
                }
            }
        }
    }

    private func compactActionPill(title: String, icon: JadeIconName, actionID: String) -> some View {
        Button {
            fire(actionID)
        } label: {
            HStack(spacing: 4) {
                JadeIcon(name: icon, size: 10, style: .engraved, monochromeColor: champagne)
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(primaryInk.opacity(0.92))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .jadeSurface(.inset, radius: 11)
        }
        .buttonStyle(JadePressableStyle(scale: 0.94))
        .focusEffectDisabled()
    }

    // MARK: - Helpers

    private var secondaryLineText: String? {
        let sub = model.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let sub, !sub.isEmpty {
            return resolveText(sub)
        }
        if let source = model.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !source.isEmpty,
           source != resolveText(model.title) {
            return source
        }
        return nil
    }

    private var subtitleWithAlbum: String? {
        let parts = [model.subtitle, model.album]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { resolveText($0) }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        if let source = model.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !source.isEmpty,
           source != resolveText(model.title) {
            return source
        }
        return nil
    }

    private func fire(_ actionID: String) {
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }

    private func resampledWaveform(count: Int) -> [Double] {
        guard count > 0 else { return [] }
        let source = model.waveformSeeds.isEmpty ? Self.fallbackSeeds : model.waveformSeeds
        return (0..<count).map { idx in
            let position = Double(idx) / Double(max(1, count - 1)) * Double(source.count - 1)
            let lo = Int(floor(position))
            let hi = min(source.count - 1, lo + 1)
            let t = position - Double(lo)
            let value = source[lo] * (1 - t) + source[hi] * t
            return max(0.20, min(1.0, value))
        }
    }

    private static let fallbackSeeds: [Double] = [
        0.34, 0.58, 0.82, 0.46, 0.74, 0.92, 0.62, 0.44,
        0.78, 0.95, 0.68, 0.52, 0.86, 0.72, 0.48, 0.84,
        0.96, 0.64, 0.54, 0.80, 0.70, 0.42, 0.66, 0.38
    ]

    private static func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    private static func color(fromHex hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

// MARK: - Obsidian Vinyl Turntable Platter & Tonearm

private struct ObsidianTurntablePlatter: View {
    let size: CGFloat
    let isPlaying: Bool
    let vinylSpinning: Bool
    let showTonearm: Bool
    let appIcon: NSImage?
    let sourceIconName: String
    let accentColor: Color
    let champagne: Color
    let champagneBright: Color

    var body: some View {
        ZStack(alignment: .topTrailing) {
            // Spinning vinyl platter
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.140, green: 0.132, blue: 0.122),
                                Color(red: 0.055, green: 0.052, blue: 0.048),
                                Color(red: 0.105, green: 0.096, blue: 0.085)
                            ],
                            center: .center,
                            startRadius: size * 0.12,
                            endRadius: size * 0.52
                        )
                    )

                // Diagonal specular vinyl sheen
                Circle()
                    .fill(
                        AngularGradient(
                            gradient: Gradient(stops: [
                                .init(color: Color.clear, location: 0.0),
                                .init(color: champagneBright.opacity(0.11), location: 0.12),
                                .init(color: Color.clear, location: 0.24),
                                .init(color: Color.clear, location: 0.50),
                                .init(color: champagne.opacity(0.09), location: 0.62),
                                .init(color: Color.clear, location: 0.74),
                                .init(color: Color.clear, location: 1.0)
                            ]),
                            center: .center
                        )
                    )

                // Concentric LP micro-grooves
                Circle()
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.55)
                    .padding(size * 0.10)
                Circle()
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.55)
                    .padding(size * 0.18)
                Circle()
                    .strokeBorder(Color.white.opacity(0.055), lineWidth: 0.55)
                    .padding(size * 0.26)

                // Burnished gold outer rim
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [champagneBright.opacity(0.55), champagne.opacity(0.16), Color.white.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )

                // Center label & spindle
                if let appIcon {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: size * 0.44, height: size * 0.44)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(champagne.opacity(0.50), lineWidth: 0.75))
                } else {
                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [accentColor.opacity(0.30), Color(red: 0.11, green: 0.10, blue: 0.085)],
                                    center: .center,
                                    startRadius: 2,
                                    endRadius: size * 0.24
                                )
                            )
                            .frame(width: size * 0.40, height: size * 0.40)
                            .overlay(
                                Circle()
                                    .strokeBorder(champagne.opacity(0.45), lineWidth: 0.7)
                            )

                        JadeIcon(
                            name: JadeIconName.resolve(sourceIconName, fallback: .music),
                            size: max(11, size * 0.20),
                            style: .engraved,
                            monochromeColor: champagneBright
                        )
                    }
                }
            }
            .frame(width: size, height: size)
            .rotationEffect(.degrees(vinylSpinning ? 360 : 0))
            .shadow(color: accentColor.opacity(isPlaying ? 0.24 : 0.08), radius: size > 70 ? 9 : 4, y: 2)

            // Minimalist pivoting champagne-gold tonearm
            if showTonearm {
                let pivotSize = max(7, size * 0.11)
                let armLength = size * 0.44
                ZStack(alignment: .top) {
                    // Arm wand + stylus head
                    VStack(spacing: 0) {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [champagneBright, champagne.opacity(0.75)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: max(1.5, size * 0.022), height: armLength)

                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(champagneBright)
                            .frame(width: max(3.5, size * 0.052), height: max(5.5, size * 0.08))
                            .rotationEffect(.degrees(16))
                            .offset(x: -1, y: -1)
                    }
                    .offset(y: pivotSize * 0.5)
                    .rotationEffect(.degrees(isPlaying ? 26 : 6), anchor: .top)

                    // Gimbal pivot cap
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [champagneBright, champagne.opacity(0.65)],
                                center: .topLeading,
                                startRadius: 1,
                                endRadius: pivotSize * 0.65
                            )
                        )
                        .frame(width: pivotSize, height: pivotSize)
                        .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 0.6))
                }
                .offset(x: size * 0.04, y: size * 0.03)
                .allowsHitTesting(false)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct OptionalActiveGoldPillModifier: ViewModifier {
    let active: Bool
    let goldFill: Color

    func body(content: Content) -> some View {
        if active {
            content
                .background(goldFill, in: Capsule(style: .circular))
                .overlay(Capsule().strokeBorder(goldFill.opacity(0.6), lineWidth: 0.55))
        } else {
            content.jadeSurface(.inset, radius: 9)
        }
    }
}

// MARK: - Stable Image Cache & Isolated Rhythm Leaf Views

/// Bounded main-actor image cache so SwiftUI `Image(nsImage:)` keeps stable object identity across
/// clock and rhythm ticks (eliminating artwork/app-icon crossfade flicker and repeated JPEG/LaunchServices decodes).
@MainActor
private final class MediaDeckImageCache {
    static let shared = MediaDeckImageCache()

    private let artworkCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 16
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    private let appIconCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 32
        return cache
    }()

    func artworkImage(for base64: String) -> NSImage? {
        let key = base64 as NSString
        if let cached = artworkCache.object(forKey: key) {
            return cached
        }
        guard let data = Data(base64Encoded: base64),
              let decoded = NSImage(data: data) else {
            return nil
        }
        artworkCache.setObject(decoded, forKey: key, cost: data.count)
        return decoded
    }

    func appIcon(for path: String) -> NSImage? {
        let key = path as NSString
        if let cached = appIconCache.object(forKey: key) {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: path)
        appIconCache.setObject(icon, forKey: key)
        return icon
    }
}

/// Self-contained 3-bar equalizer badge whose 110ms rhythm state never invalidates sibling artwork or header chips.
private struct MediaRhythmEqualizerPill: View {
    let isPlaying: Bool
    let reduceMotion: Bool
    let trackKey: String
    let champagne: Color
    let champagneBright: Color

    @State private var phase: Double = 0

    private var tickIdentity: String {
        "\(isPlaying && !reduceMotion)|\(trackKey)"
    }

    var body: some View {
        let active = isPlaying && !reduceMotion
        let h0: CGFloat = active ? CGFloat(3.5 + 6.5 * (0.5 + 0.5 * sin(phase * 1.45))) : 5
        let h1: CGFloat = active ? CGFloat(4.0 + 6.8 * (0.5 + 0.5 * sin(phase * 1.85 + 1.65))) : 8.5
        let h2: CGFloat = active ? CGFloat(3.5 + 6.2 * (0.5 + 0.5 * cos(phase * 1.60 + 0.85))) : 6.5
        HStack(alignment: .bottom, spacing: 1.5) {
            Capsule().fill(champagneBright).frame(width: 2, height: h0)
            Capsule().fill(champagneBright).frame(width: 2, height: h1)
            Capsule().fill(champagneBright).frame(width: 2, height: h2)
        }
        .frame(height: 11, alignment: .bottom)
        .padding(.horizontal, 4)
        .padding(.vertical, 2.5)
        .background(Color.black.opacity(0.68), in: Capsule(style: .circular))
        .overlay(Capsule().strokeBorder(champagne.opacity(0.32), lineWidth: 0.5))
        .task(id: tickIdentity) {
            guard isPlaying && !reduceMotion else {
                phase = 0
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.14)) {
                    phase += 0.52
                }
            }
        }
    }
}

/// Self-contained waveform bars leaf whose 110ms rhythm animation stays isolated from artwork, badges, and lyrics.
private struct MediaRhythmWaveformBars: View {
    let samples: [Double]
    let barHeight: CGFloat
    let fraction: Double
    let headIndex: Int
    let hasKnownDuration: Bool
    let isPlaying: Bool
    let reduceMotion: Bool
    let trackKey: String
    let champagne: Color
    let champagneBright: Color

    @State private var phase: Double = 0

    private var tickIdentity: String {
        "\(isPlaying && !reduceMotion)|\(trackKey)"
    }

    var body: some View {
        let barCount = samples.count
        HStack(alignment: .center, spacing: 2) {
            ForEach(0..<barCount, id: \.self) { index in
                let barProgress = (Double(index) + 0.5) / Double(max(1, barCount))
                let isPlayed = hasKnownDuration && fraction > 0 && barProgress <= fraction
                let isHead = hasKnownDuration && fraction > 0 && index == headIndex
                let amp = rhythmicBarAmplitude(
                    base: samples[index],
                    index: index,
                    isPlayed: isPlayed || (!hasKnownDuration && isPlaying),
                    distanceFromHead: hasKnownDuration ? abs(index - headIndex) : 2
                )
                let barFill: Color = {
                    if isHead { return champagneBright }
                    if isPlayed { return champagne.opacity(0.88) }
                    if !hasKnownDuration && isPlaying { return champagne.opacity(0.42) }
                    return Color.white.opacity(0.18)
                }()
                Capsule()
                    .fill(barFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: max(2.5, barHeight * amp))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: tickIdentity) {
            guard isPlaying && !reduceMotion else {
                phase = 0
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled else { break }
                withAnimation(.easeInOut(duration: 0.14)) {
                    phase += 0.52
                }
            }
        }
    }

    private func rhythmicBarAmplitude(
        base: Double,
        index: Int,
        isPlayed: Bool,
        distanceFromHead: Int
    ) -> Double {
        guard isPlaying && !reduceMotion else { return base }
        let idx = Double(index)
        let primaryBeat = sin(phase * 1.15 - idx * 0.42)
        let harmonicRipple = cos(phase * 2.05 + idx * 0.78)
        let transientShimmer = sin(phase * 3.10 - idx * 1.15)
        let wave = primaryBeat * 0.52 + harmonicRipple * 0.30 + transientShimmer * 0.18
        let headBoost: Double = distanceFromHead <= 2 ? (0.16 - Double(distanceFromHead) * 0.04) : 0
        let modulationScale: Double = isPlayed ? 0.34 : 0.18
        return max(0.16, min(1.0, base + wave * modulationScale + headBoost))
    }
}
