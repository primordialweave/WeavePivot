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
    public let compactControlCenterCard: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jadeWarmTabActivity) private var warmTabActivity
    @Environment(\.jadeSurfacePalette) private var surfacePalette
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.jadeAccentMaterial) private var accentMaterial

    @State private var isSurfaceActive = true
    @State private var liveClockDate: Date = Date()
    @State private var localScrubFraction: Double?
    @State private var isScrubbing = false
    @State private var scrubResetTask: Task<Void, Never>?
    @State private var vinylSpinning = false
    @State private var cachedArtworkImage: NSImage?
    @State private var cachedAppIconImage: NSImage?

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeMediaDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        compactControlCenterCard: Bool = false,
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.compactControlCenterCard = compactControlCenterCard
        self.resolveText = resolveText
        self.onAction = onAction
        _cachedArtworkImage = State(initialValue: Self.resolveArtwork(model.artworkBase64))
        _cachedAppIconImage = State(initialValue: Self.resolveAppIcon(model.artworkAppPath))
    }

    private static func resolveArtwork(_ base64: String?) -> NSImage? {
        guard let base64, !base64.isEmpty else { return nil }
        return MediaDeckImageCache.shared.artworkImage(for: base64)
    }

    private static func resolveAppIcon(_ path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }
        return MediaDeckImageCache.shared.appIcon(for: path)
    }

    // MARK: - Dual Palette (`JadeDeckPalette`)

    private var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency
        )
    }

    private var champagne: Color { deckPalette.accent }
    private var champagneBright: Color { deckPalette.accentBright }
    private var primaryInk: Color { deckPalette.primaryInk }
    private var secondaryInk: Color { deckPalette.secondaryInk }
    private var obsidianGlyph: Color { deckPalette.onAccentGlyph }
    private var solidObsidianSurface: Color { deckPalette.tileFill }
    private var solidTrackSurface: Color { deckPalette.wellTop }

    private var accentColor: Color {
        if deckPalette.isObsidianGold, let hex = model.ambientHex, let parsed = Self.color(fromHex: hex) {
            return parsed
        }
        return deckPalette.isObsidianGold ? crownColor : deckPalette.accent
    }

    private var decodedArtworkImage: NSImage? {
        cachedArtworkImage
    }

    private var hasCoverArtwork: Bool {
        cachedArtworkImage != nil && !model.isAppIconFallback
    }

    private var appIconImage: NSImage? {
        cachedAppIconImage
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

    private var needsTimedLyricsClock: Bool {
        isShowingLyrics && model.lyrics.contains(where: { $0.time != nil })
    }

    private var shouldRunLiveTick: Bool {
        isSurfaceActive && isPlaying && (hasPlaybackClock || !model.lyrics.isEmpty)
    }

    private var liveTickIdentity: String {
        "\(shouldRunLiveTick)|\(needsTimedLyricsClock)|\(model.title)|\(model.positionCapturedAtEpoch ?? 0)"
    }

    public var body: some View {
        Group {
            if compactControlCenterCard && model.layout == .compact1x1 {
                switch model.status {
                case .playing, .paused, .idle:
                    controlCenterCard2x2Layout
                case .permissionNeeded:
                    permissionDeckBody
                case .mistRedacted:
                    mistRedactedDeckBody
                }
            } else {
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
        }
        .frame(maxWidth: .infinity, maxHeight: model.layout == .compartment ? nil : .infinity)
        .onAppear {
            isSurfaceActive = warmTabActivity.isActive
            syncVinylSpin()
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            isSurfaceActive = active
            if active {
                liveClockDate = Date()
            } else {
                isScrubbing = false
                clearLocalScrub()
            }
            syncVinylSpin()
        }
        .onChange(of: model.artworkBase64) { _, newValue in
            cachedArtworkImage = Self.resolveArtwork(newValue)
        }
        .onChange(of: model.artworkAppPath) { _, newValue in
            cachedAppIconImage = Self.resolveAppIcon(newValue)
        }
        .onChange(of: model.status) { _, _ in
            isScrubbing = false
            clearLocalScrub()
            syncVinylSpin()
        }
        .onChange(of: model.position) { _, _ in
            guard !isScrubbing else { return }
            clearLocalScrub()
        }
        .onChange(of: model.positionCapturedAtEpoch) { _, _ in
            guard !isScrubbing else { return }
            clearLocalScrub()
        }
        .onChange(of: model.title) { _, _ in
            isScrubbing = false
            clearLocalScrub()
        }
        .onChange(of: reduceMotion) { _, _ in
            syncVinylSpin()
        }
        .onDisappear {
            isScrubbing = false
            clearLocalScrub()
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                vinylSpinning = false
            }
        }
        .task(id: liveTickIdentity) {
            guard shouldRunLiveTick else { return }
            liveClockDate = Date()
            let interval: Duration = needsTimedLyricsClock ? .milliseconds(500) : .seconds(1)
            while !Task.isCancelled {
                try? await Task.sleep(for: interval, tolerance: .milliseconds(50))
                guard !Task.isCancelled else { break }
                liveClockDate = Date()
            }
        }
    }

    private func clearLocalScrub() {
        scrubResetTask?.cancel()
        scrubResetTask = nil
        if localScrubFraction != nil {
            localScrubFraction = nil
            liveClockDate = Date()
        }
    }

    private func scheduleScrubFallbackReset() {
        scrubResetTask?.cancel()
        scrubResetTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, !isScrubbing else { return }
            localScrubFraction = nil
            scrubResetTask = nil
            liveClockDate = Date()
        }
    }

    private func syncVinylSpin() {
        let shouldSpin = isSurfaceActive && isPlaying && !reduceMotion
        guard shouldSpin != vinylSpinning else { return }
        if shouldSpin {
            withAnimation(.linear(duration: 14).repeatForever(autoreverses: false)) {
                vinylSpinning = true
            }
        } else if !isSurfaceActive {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                vinylSpinning = false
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
                    actionID: model.openAppActionID,
                    compact: false
                )
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var idleCompartmentLayout: some View {
        HStack(alignment: .center, spacing: 18) {
            turntablePlatterButton(size: 118, showTonearm: true)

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
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func idleFocalPlayButton(diameter: CGFloat, iconSize: CGFloat) -> some View {
        JadeCircleButton(
            icon: .play,
            label: resolveText("media.action.play"),
            size: diameter,
            selected: true
        ) {
            fire(model.playPauseActionID)
        }
    }

    private func idlePrimaryPlayPill(compact: Bool) -> some View {
        JadePill(
            resolveText("media.action.play"),
            icon: .play,
            emphasis: .prominent,
            material: deckPalette.iconAccentMaterial,
            height: compact ? 22 : 25,
            horizontalPadding: compact ? 10 : 12,
            fontSize: compact ? 10 : 11
        ) {
            fire(model.playPauseActionID)
        }
        .accessibilityLabel(resolveText("media.action.play"))
    }

    // MARK: - Dedicated Control Center `2×2` Celadon Card (`158 × 140 pt`, `ADR-039`)

    private var controlCenterCard2x2Layout: some View {
        let isIdle = model.status == .idle
        let isDark = deckPalette.isDark
        let placeholderFill: LinearGradient = isDark
            ? LinearGradient(
                colors: [Color.white.opacity(0.11), Color.white.opacity(0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            : LinearGradient(
                colors: [JadePalette.celadonMist.opacity(0.85), JadePalette.recessedWell.opacity(0.65)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    fire(isIdle ? model.playPauseActionID : model.openAppActionID)
                } label: {
                    if let art = decodedArtworkImage, !model.isAppIconFallback {
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 46, height: 46)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(deckPalette.subtleCellStroke, lineWidth: 0.75)
                            )
                            .shadow(color: Color.black.opacity(isDark ? 0.28 : 0.12), radius: 5, y: 2)
                    } else {
                        ZStack {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(placeholderFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(deckPalette.subtleCellStroke, lineWidth: 0.75)
                                )
                            JadeIcon(
                                name: .music,
                                size: 20,
                                style: .duoJade,
                                material: deckPalette.iconAccentMaterial,
                                active: isPlaying
                            )
                        }
                        .frame(width: 46, height: 46)
                    }
                }
                .buttonStyle(JadePressableStyle(scale: 0.96))
                .accessibilityLabel(resolveText(isIdle ? "media.action.play" : "media.action.openPlayer"))

                Spacer(minLength: 4)

                if isPlaying {
                    miniEqualizerPill
                } else {
                    JadeIconButton(
                        icon: .openExternal,
                        title: resolveText("media.action.openPlayer"),
                        selected: false,
                        size: 22,
                        standAlone: false
                    ) {
                        fire(model.openAppActionID)
                    }
                    .opacity(0.82)
                }
            }

            VStack(alignment: .leading, spacing: 1.5) {
                Text(resolveText(model.title))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(primaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !isIdle, let line = secondaryLineText, !line.isEmpty {
                    Text(line)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 0)

            if !isIdle && effectiveDuration > 0 {
                slimHairlineProgress
            }

            HStack(spacing: 14) {
                JadeIconButton(
                    icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                    title: resolveText(model.previousActionTitle),
                    selected: false,
                    size: 26,
                    standAlone: false
                ) {
                    fire(model.previousActionID)
                }
                .opacity(isIdle ? 0.45 : 1.0)

                Button {
                    fire(model.playPauseActionID)
                } label: {
                    let playMaterial = deckPalette.iconAccentMaterial
                    let playSpec = playMaterial.resolvedSpec(for: colorScheme)
                    ZStack {
                        if !isIdle {
                            JadeGemSurface(shape: Circle(), material: playMaterial)
                        } else {
                            Circle()
                                .fill(isDark ? Color.white.opacity(0.11) : JadePalette.deep.opacity(0.10))
                                .overlay(
                                    Circle().strokeBorder(
                                        isDark ? Color.white.opacity(0.14) : JadePalette.deep.opacity(0.16),
                                        lineWidth: 0.75
                                    )
                                )
                        }
                        JadeIcon(
                            name: JadeIconName.resolve(model.playPauseActionIconName, fallback: isPlaying ? .pause : .play),
                            size: 15,
                            style: isIdle ? .duoJade : .engraved,
                            material: playMaterial,
                            monochromeColor: isIdle ? nil : playSpec.foreground,
                            active: !isIdle
                        )
                    }
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .jadeTooltip(resolveText(model.playPauseActionTitle))
                .accessibilityLabel(resolveText(model.playPauseActionTitle))

                JadeIconButton(
                    icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                    title: resolveText(model.nextActionTitle),
                    selected: false,
                    size: 26,
                    standAlone: false
                ) {
                    fire(model.nextActionID)
                }
                .opacity(isIdle ? 0.45 : 1.0)
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .center)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Permission / Mist States

    private var permissionDeckBody: some View {
        let isCompartment = model.layout == .compartment
        return VStack(spacing: 7) {
            if !isCompartment {
                Spacer(minLength: 0)
            }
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
            if !isCompartment {
                Spacer(minLength: 0)
            }
        }
        .padding(compactControlCenterCard ? 10 : 0)
        .padding(.vertical, isCompartment ? 12 : 0)
        .frame(
            maxWidth: .infinity,
            maxHeight: isCompartment ? nil : .infinity
        )
    }

    private var mistRedactedDeckBody: some View {
        let isCompartment = model.layout == .compartment
        return VStack(spacing: 6) {
            if !isCompartment {
                Spacer(minLength: 0)
            }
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
            if !isCompartment {
                Spacer(minLength: 0)
            }
        }
        .padding(compactControlCenterCard ? 10 : 0)
        .padding(.vertical, isCompartment ? 12 : 0)
        .frame(
            maxWidth: .infinity,
            maxHeight: isCompartment ? nil : .infinity
        )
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
            animate: model.layout == .compact1x1,
            reduceMotion: reduceMotion,
            reduceTransparency: reduceTransparency,
            trackKey: model.title,
            champagne: champagne,
            champagneBright: champagneBright,
            solidSurface: solidObsidianSurface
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
        return JadePill(
            resolveText("media.action.lyricsShort"),
            emphasis: active ? .prominent : .regular,
            material: deckPalette.isObsidianGold ? .obsidianGold : deckPalette.iconAccentMaterial,
            height: compact ? 18 : 20,
            horizontalPadding: compact ? 6 : 7.5,
            fontSize: compact ? 9 : 10
        ) {
            fire(model.toggleLyricsActionID)
        }
        .fixedSize(horizontal: true, vertical: false)
        .jadeTooltip(resolveText("media.action.toggleLyrics"))
        .accessibilityLabel(resolveText("media.action.toggleLyrics"))
    }

    private func playbackModeButton(size: CGFloat) -> some View {
        let mode = model.playbackMode
        let label = resolveText(mode.titleKey)
        return JadeCircleButton(
            icon: JadeIconName.resolve(mode.iconName, fallback: .playShuffle),
            label: label,
            size: size,
            selected: false
        ) {
            fire(model.cyclePlaybackModeActionID)
        }
    }

    private func openAppIconButton(size: CGFloat) -> some View {
        JadeCircleButton(
            icon: .openExternal,
            label: resolveText("media.action.openPlayer"),
            size: size,
            selected: false
        ) {
            fire(model.openAppActionID)
        }
    }

    private func transportCluster(
        focalSize: CGFloat,
        sideSize: CGFloat,
        iconSize: CGFloat,
        spacing: CGFloat
    ) -> some View {
        HStack(spacing: spacing) {
            JadeCircleButton(
                icon: JadeIconName.resolve(model.previousActionIconName, fallback: .skipPrevious),
                label: resolveText(model.previousActionTitle),
                size: sideSize,
                selected: false
            ) {
                fire(model.previousActionID)
            }

            JadeCircleButton(
                icon: JadeIconName.resolve(model.playPauseActionIconName, fallback: isPlaying ? .pause : .play),
                label: resolveText(model.playPauseActionTitle),
                size: focalSize,
                selected: true
            ) {
                fire(model.playPauseActionID)
            }

            JadeCircleButton(
                icon: JadeIconName.resolve(model.nextActionIconName, fallback: .skipNext),
                label: resolveText(model.nextActionTitle),
                size: sideSize,
                selected: false
            ) {
                fire(model.nextActionID)
            }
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
        .frame(
            maxWidth: .infinity,
            minHeight: compact ? nil : 52,
            maxHeight: compact ? .infinity : nil,
            alignment: compact ? .center : .leading
        )
        .padding(.horizontal, compact ? 5 : 9)
        .padding(.vertical, compact ? 4 : 5)
        .clipped()
        .jadeSurface(.inset, radius: 10)
    }

    private var slimHairlineProgress: some View {
        GeometryReader { proxy in
            let width = max(1, proxy.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(reduceTransparency ? solidTrackSurface : deckPalette.subtleCellStroke)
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
                        reduceTransparency: reduceTransparency,
                        trackKey: model.title,
                        champagne: champagne,
                        champagneBright: champagneBright,
                        solidUnplayedFill: solidTrackSurface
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
                .jadeCursor(.grabbing, isActive: interactive && isScrubbing)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard interactive else { return }
                            scrubResetTask?.cancel()
                            scrubResetTask = nil
                            isScrubbing = true
                            localScrubFraction = max(0, min(1, value.location.x / width))
                        }
                        .onEnded { value in
                            guard interactive else { return }
                            isScrubbing = false
                            let target = max(0, min(1, value.location.x / width))
                            localScrubFraction = target
                            scheduleScrubFallbackReset()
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
                    clearLocalScrub()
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

    private func compactActionPill(
        title: String,
        icon: JadeIconName,
        actionID: String,
        compact: Bool = true
    ) -> some View {
        JadePill(
            title,
            icon: icon,
            emphasis: .regular,
            material: deckPalette.isObsidianGold ? .obsidianGold : deckPalette.iconNeutralMaterial,
            height: compact ? 22 : 25,
            horizontalPadding: compact ? 9 : 11,
            fontSize: compact ? 10 : 10.5
        ) {
            fire(actionID)
        }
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
