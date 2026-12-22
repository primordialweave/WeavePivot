import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Native Obsidian Gold (`玄曜黑金 #08080A / #E2C17A`) & Song Celadon Liquid Glass (`宋瓷青玉`) renderer
/// for `JadeDeclarativeNode.mediaDeck` (`清音 · Qingyin`).
///
/// Design philosophy: **"Object is Control, Deformation is State."**
/// - Island 4-size Bento Matrix (`JadeObsidianMediaDeckView+BentoMatrix.swift`): `1×1` Pocket Tourbillon,
///   `2×1` Tension Soundstring, `1×2` Vertical Spindle & Pitch Wheel, `2×2` Hero Horological Deck.
/// - Dedicated Compartment (`QingyinCompartmentDeckView.swift`): Notch-fused double-bezel obsidian capsule
///   with in-place mechanical shutter morph (`State 01 Active Playback ↔ State 02 Morphed Lyrics Aperture`).
/// - Menu Bar Control Center (`QingyinControlCenterDeckView.swift`): Song Celadon Liquid Glass translation
///   across `2×2`, `4×1`, `2×1`, `4×2` with full Light & Dark adaptation (`ADR-039`).
public struct JadeObsidianMediaDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeMediaDeckModel
    public let crownColor: Color
    public let compactControlCenterCard: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) private var envReduceMotion
    @Environment(\.jadeReduceMotionOverride) private var reduceMotionOverride
    var reduceMotion: Bool { envReduceMotion || reduceMotionOverride }
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.jadeWarmTabActivity) var warmTabActivity
    @Environment(\.jadeSurfacePalette) var surfacePalette
    @Environment(\.islandSurfaceStyle) var islandSurfaceStyle
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.jadeAccentMaterial) var accentMaterial

    @State var isSurfaceActive = true
    @State var liveClockDate: Date = Date()
    @State var localScrubFraction: Double?
    @State var isScrubbing = false
    @State var scrubResetTask: Task<Void, Never>?
    @State var isDeckHovered = false
    @State var isFlippedToLyrics = false
    @State var trackSwapOffset: CGFloat = 0
    @State var trackSwapTask: Task<Void, Never>?
    @State var cachedAppIconImage: NSImage?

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
        _cachedAppIconImage = State(initialValue: Self.resolveAppIcon(model.artworkAppPath))
    }

    private static func resolveAppIcon(_ path: String?) -> NSImage? {
        guard let path, !path.isEmpty else { return nil }
        return MediaDeckImageCache.shared.appIcon(for: path)
    }

    // MARK: - Dual Material & Derived State

    var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency,
            islandSurfaceStyle: islandSurfaceStyle
        )
    }

    var instrumentStyle: QingyinInstrumentStyle {
        QingyinInstrumentStyle.resolve(
            deckPalette: deckPalette,
            islandSurfaceStyle: islandSurfaceStyle,
            ambientHex: model.ambientHex,
            reduceTransparency: reduceTransparency
        )
    }

    var isControlCenterPresentation: Bool {
        compactControlCenterCard || model.controlCenterTileSize != nil
    }

    var resolvedControlCenterSize: ControlCenterTileSize {
        if let explicit = model.controlCenterTileSize {
            return explicit
        }
        switch model.layout {
        case .compact1x1: return .card2x2
        case .wide2x1: return .pill2x1
        case .canvas2x2: return .wide4x2
        case .tall1x2, .compartment: return .card2x2
        }
    }

    var isPlaying: Bool { model.status == .playing }
    var isIdle: Bool { model.status == .idle }
    var hasLyrics: Bool { !model.lyrics.isEmpty || model.currentLyric != nil }
    var isShowingLyrics: Bool { hasLyrics && model.showsLyricsMode }

    var effectiveDuration: Double {
        max(0, model.duration ?? 0)
    }

    var hasPlaybackClock: Bool {
        effectiveDuration > 0 || model.position != nil
    }

    var liveElapsed: Double {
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

    var liveProgressFraction: Double {
        if let localScrubFraction {
            return max(0, min(1, localScrubFraction))
        }
        guard effectiveDuration > 0 else { return 0 }
        return max(0, min(1, liveElapsed / effectiveDuration))
    }

    private var needsTimedLyricsClock: Bool {
        (isShowingLyrics || isFlippedToLyrics) && model.lyrics.contains(where: { $0.time != nil })
    }

    private var shouldRunLiveTick: Bool {
        isSurfaceActive && isPlaying && (hasPlaybackClock || !model.lyrics.isEmpty)
    }

    var shouldSpinVinyl: Bool {
        isSurfaceActive && isPlaying && !reduceMotion && !isFlippedToLyrics
    }

    var isAcousticWaveActive: Bool {
        isSurfaceActive && !isIdle && isPlaying && !reduceMotion
    }

    private var liveTickIdentity: String {
        "\(shouldRunLiveTick)|\(needsTimedLyricsClock)"
    }

    // MARK: - Adaptive Synced Lyrics Resolution (Public Testable Seam)

    /// Single resolved lyric line inside an adaptive multi-line window (`distance == 0` is the active line).
    public struct ResolvedLyricLine: Identifiable, Sendable, Equatable {
        public let id: Int
        public let text: String
        public let distance: Int

        public init(id: Int, text: String, distance: Int) {
            self.id = id
            self.text = text
            self.distance = distance
        }
    }

    /// Computes how many previous and upcoming lyric lines fit comfortably inside `availableHeight`.
    public static func recommendedLineWindowCounts(
        availableHeight: CGFloat,
        lineStride: CGFloat,
        maxBefore: Int,
        maxAfter: Int
    ) -> (before: Int, after: Int) {
        guard availableHeight.isFinite, availableHeight > 0, lineStride > 0 else {
            return (0, 0)
        }
        let safeMaxBefore = max(0, maxBefore)
        let safeMaxAfter = max(0, maxAfter)
        let totalCapacity = max(1, Int(floor(availableHeight / lineStride)))
        let extra = max(0, totalCapacity - 1)
        var after = min(safeMaxAfter, (extra + 1) / 2)
        var before = min(safeMaxBefore, extra - after)
        let leftover = extra - before - after
        if leftover > 0 {
            if after < safeMaxAfter {
                after = min(safeMaxAfter, after + leftover)
            } else if before < safeMaxBefore {
                before = min(safeMaxBefore, before + leftover)
            }
        }
        return (before, after)
    }

    /// Resolves an adaptive multi-line lyric window centered on `position`.
    public static func resolvedLyricLines(
        entries: [JadeMediaDeckLyricEntry],
        fallbackTriplet: (previous: String?, current: String?, next: String?),
        position: Double,
        duration: Double,
        beforeCount: Int,
        afterCount: Int
    ) -> [ResolvedLyricLine] {
        let safeBefore = max(0, beforeCount)
        let safeAfter = max(0, afterCount)
        let targetTotal = safeBefore + 1 + safeAfter

        guard !entries.isEmpty else {
            var fallback: [ResolvedLyricLine] = []
            if safeBefore > 0, let prev = fallbackTriplet.previous, !prev.isEmpty {
                fallback.append(ResolvedLyricLine(id: -1, text: prev, distance: -1))
            }
            if let curr = fallbackTriplet.current, !curr.isEmpty {
                fallback.append(ResolvedLyricLine(id: 0, text: curr, distance: 0))
            }
            if safeAfter > 0, let next = fallbackTriplet.next, !next.isEmpty {
                fallback.append(ResolvedLyricLine(id: 1, text: next, distance: 1))
            }
            return fallback
        }

        let timed = entries.compactMap { entry -> (Double, String)? in
            guard let t = entry.time else { return nil }
            return (t, entry.text)
        }

        let orderedTexts: [String]
        let activeIndex: Int
        if timed.isEmpty {
            orderedTexts = entries.map(\.text)
            if duration.isFinite, duration > 0, orderedTexts.count > 1 {
                let fraction = max(0, min(1, max(0, position) / duration))
                activeIndex = min(orderedTexts.count - 1, Int(fraction * Double(orderedTexts.count)))
            } else {
                activeIndex = 0
            }
        } else {
            orderedTexts = timed.map(\.1)
            let probe = max(0, position) + 0.08
            var resolved = 0
            for idx in timed.indices {
                if timed[idx].0 <= probe {
                    resolved = idx
                } else {
                    break
                }
            }
            activeIndex = resolved
        }

        var start = max(0, activeIndex - safeBefore)
        var end = min(orderedTexts.count, activeIndex + 1 + safeAfter)
        let currentCount = end - start
        if currentCount < targetTotal {
            let needed = targetTotal - currentCount
            if start == 0 {
                end = min(orderedTexts.count, end + needed)
            } else if end == orderedTexts.count {
                start = max(0, start - needed)
            }
        }

        return (start..<end).map { idx in
            ResolvedLyricLine(
                id: idx,
                text: orderedTexts[idx],
                distance: idx - activeIndex
            )
        }
    }

    func liveLyricLines(before: Int, after: Int) -> [ResolvedLyricLine] {
        Self.resolvedLyricLines(
            entries: model.lyrics,
            fallbackTriplet: (model.previousLyric, model.currentLyric, model.nextLyric),
            position: liveElapsed,
            duration: effectiveDuration,
            beforeCount: before,
            afterCount: after
        )
    }

    // MARK: - Body

    public var body: some View {
        Group {
            if isControlCenterPresentation {
                switch model.status {
                case .playing, .paused, .idle:
                    QingyinControlCenterDeckView(
                        tileSize: resolvedControlCenterSize,
                        model: model,
                        style: instrumentStyle,
                        isPlaying: isPlaying,
                        isIdle: isIdle,
                        shouldSpinVinyl: shouldSpinVinyl,
                        isScrubbing: isScrubbing,
                        liveElapsed: liveElapsed,
                        effectiveDuration: effectiveDuration,
                        liveProgressFraction: liveProgressFraction,
                        reduceMotion: reduceMotion,
                        resolveText: resolveText,
                        liveLyricLines: liveLyricLines,
                        onTogglePlayPause: { fire(model.playPauseActionID) },
                        onPrevious: { fireSkip(model.previousActionID, direction: 1) },
                        onNext: { fireSkip(model.nextActionID, direction: -1) },
                        onOpenPlayer: { fire(model.openAppActionID) },
                        onScrubChanged: handleScrubChanged,
                        onScrubEnded: handleScrubEnded
                    )
                case .permissionNeeded:
                    permissionDeckBody
                case .mistRedacted:
                    mistRedactedDeckBody
                }
            } else {
                switch model.status {
                case .playing, .paused, .idle:
                    islandDeckBody
                case .permissionNeeded:
                    permissionDeckBody
                case .mistRedacted:
                    mistRedactedDeckBody
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: model.layout == .compartment ? nil : .infinity)
        .onHover { hovering in
            isDeckHovered = hovering
        }
        .onAppear {
            isSurfaceActive = warmTabActivity.isActive
        }
        .onJadeWarmTabActiveChange(initial: true) { active in
            isSurfaceActive = active
            if active {
                liveClockDate = Date()
            } else {
                isScrubbing = false
                clearLocalScrub()
            }
        }
        .onChange(of: model.artworkAppPath) { _, newValue in
            cachedAppIconImage = Self.resolveAppIcon(newValue)
        }
        .onChange(of: model.status) { _, newStatus in
            isScrubbing = false
            clearLocalScrub()
            liveClockDate = Date()
            if newStatus == .idle {
                isFlippedToLyrics = false
            }
        }
        .onChange(of: model.position) { _, _ in
            guard !isScrubbing else { return }
            clearLocalScrub()
            liveClockDate = Date()
        }
        .onChange(of: model.positionCapturedAtEpoch) { _, _ in
            guard !isScrubbing else { return }
            clearLocalScrub()
            liveClockDate = Date()
        }
        .onChange(of: model.title) { _, _ in
            isScrubbing = false
            clearLocalScrub()
            liveClockDate = Date()
        }
        .onChange(of: model.showsLyricsMode) { _, _ in
            liveClockDate = Date()
        }
        .onDisappear {
            isScrubbing = false
            isDeckHovered = false
            isFlippedToLyrics = false
            clearLocalScrub()
            trackSwapTask?.cancel()
            trackSwapTask = nil
            trackSwapOffset = 0
        }
        .task(id: liveTickIdentity) {
            guard shouldRunLiveTick else { return }
            liveClockDate = Date()
            let interval: Duration = needsTimedLyricsClock ? .milliseconds(200) : .seconds(1)
            let tolerance: Duration = needsTimedLyricsClock ? .milliseconds(25) : .milliseconds(50)
            while !Task.isCancelled {
                try? await Task.sleep(for: interval, tolerance: tolerance)
                guard !Task.isCancelled else { break }
                liveClockDate = Date()
            }
        }
    }

    // MARK: - Island Matrix & Dedicated Compartment Router

    @ViewBuilder
    private var islandDeckBody: some View {
        switch model.layout {
        case .compact1x1:
            pocketTourbillon1x1Stage
        case .wide2x1:
            tensionSoundstring2x1Stage
        case .tall1x2:
            verticalSpindlePitchWheel1x2Stage
        case .canvas2x2:
            heroHorologicalDeck2x2Stage
        case .compartment:
            QingyinCompartmentDeckView(
                model: model,
                style: instrumentStyle,
                appIcon: cachedAppIconImage,
                isPlaying: isPlaying,
                isIdle: isIdle,
                hasLyrics: hasLyrics,
                shouldSpinVinyl: shouldSpinVinyl,
                isAcousticWaveActive: isAcousticWaveActive,
                isScrubbing: isScrubbing,
                liveElapsed: liveElapsed,
                effectiveDuration: effectiveDuration,
                liveProgressFraction: liveProgressFraction,
                trackSwapOffset: trackSwapOffset,
                reduceMotion: reduceMotion,
                resolveText: resolveText,
                liveLyricLines: liveLyricLines,
                onTogglePlayPause: { fire(model.playPauseActionID) },
                onPrevious: { fireSkip(model.previousActionID, direction: 1) },
                onNext: { fireSkip(model.nextActionID, direction: -1) },
                onToggleLyrics: {
                    liveClockDate = Date()
                    fire(model.toggleLyricsActionID)
                },
                onOpenPlayer: { fire(model.openAppActionID) },
                onCyclePlaybackMode: { fire(model.cyclePlaybackModeActionID) },
                onOpenNetworkSettings: { fire(model.openNetworkSettingsActionID) },
                onScrubChanged: handleScrubChanged,
                onScrubEnded: handleScrubEnded
            )
        }
    }

    // MARK: - Permission & Mist Shield States

    @ViewBuilder
    private func statusCardBackground(style: QingyinInstrumentStyle, isCompartment: Bool) -> some View {
        if isCompartment {
            let h: CGFloat = 118
            let outer = RoundedRectangle(cornerRadius: h * 0.5, style: .circular)
            let inner = RoundedRectangle(cornerRadius: max(1, (h - 10) * 0.5), style: .circular)
            outer
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: style.shellTop, location: 0.00),
                            .init(color: style.shellMid, location: 0.50),
                            .init(color: style.shellBottom, location: 1.00)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(outer.strokeBorder(style.palette.conicGoldGradient, lineWidth: 2.0))
                .overlay(inner.strokeBorder(style.goldMid.opacity(0.35), lineWidth: 0.75).padding(5.0))
                .allowsHitTesting(false)
        } else if isControlCenterPresentation {
            let isCapsule = resolvedControlCenterSize == .bar4x1 || resolvedControlCenterSize == .pill2x1
            let r: CGFloat = isCapsule ? 32 : 20
            let shape = RoundedRectangle(cornerRadius: r, style: isCapsule ? .circular : .continuous)
            JadeInstrumentCeladonShell(
                shape: shape,
                palette: style.palette,
                rimThickness: isCapsule ? 4.2 : 4.6
            )
        } else {
            bentoSatinChassisBackground(style: style)
        }
    }

    private var permissionDeckBody: some View {
        let isCompartment = model.layout == .compartment
        let style = instrumentStyle
        return VStack(spacing: 7) {
            if !isCompartment { Spacer(minLength: 0) }
            JadeIcon(name: .music, size: model.layout == .compact1x1 ? 18 : 22, style: .engraved, monochromeColor: style.goldMid)
            Text(resolveText(model.title))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(style.primaryInk)
                .lineLimit(1)
            if model.layout != .compact1x1, let sub = model.subtitle {
                Text(resolveText(sub))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(style.secondaryInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            JadePill(
                resolveText("media.action.openSettings"),
                icon: .settings,
                emphasis: .regular,
                material: deckPalette.isObsidianGold ? .obsidianGold : deckPalette.iconNeutralMaterial,
                height: 22,
                horizontalPadding: 9,
                fontSize: 10
            ) {
                fire(model.openSettingsActionID)
            }
            if !isCompartment { Spacer(minLength: 0) }
        }
        .padding(.horizontal, isCompartment ? 24 : 12)
        .padding(.vertical, isCompartment ? 16 : 10)
        .frame(maxWidth: .infinity, minHeight: isCompartment ? 118 : nil, maxHeight: isCompartment ? nil : .infinity)
        .background { statusCardBackground(style: style, isCompartment: isCompartment) }
    }

    private var mistRedactedDeckBody: some View {
        let isCompartment = model.layout == .compartment
        let style = instrumentStyle
        return VStack(spacing: 6) {
            if !isCompartment { Spacer(minLength: 0) }
            JadeIcon(name: .mistVeil, size: model.layout == .compact1x1 ? 16 : 20, style: .engraved, monochromeColor: style.goldMid)
            Text(resolveText(model.title))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(style.primaryInk.opacity(0.84))
                .lineLimit(1)
            if model.layout != .compact1x1, let sub = model.subtitle {
                Text(resolveText(sub))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(style.secondaryInk)
                    .lineLimit(1)
            }
            if !isCompartment { Spacer(minLength: 0) }
        }
        .padding(.horizontal, isCompartment ? 24 : 12)
        .padding(.vertical, isCompartment ? 16 : 10)
        .frame(maxWidth: .infinity, minHeight: isCompartment ? 118 : nil, maxHeight: isCompartment ? nil : .infinity)
        .background { statusCardBackground(style: style, isCompartment: isCompartment) }
    }

    // MARK: - Shared Micro Subcomponents

    func horologicalTourbillon(
        diameter: CGFloat,
        bezelVariant: QingyinBezelVariant,
        showsTonearm: Bool,
        showBezelProgressArc: Bool
    ) -> some View {
        CelestialVinylTourbillonView(
            diameter: diameter,
            isPlaying: !isIdle && isPlaying,
            isIdle: isIdle,
            vinylSpinning: !isIdle && shouldSpinVinyl,
            isScrubbing: isScrubbing,
            progressFraction: isIdle ? 0 : liveProgressFraction,
            hasKnownDuration: !isIdle && effectiveDuration > 0,
            supportsSeek: !isIdle && model.supportsSeek,
            reduceMotion: reduceMotion,
            style: instrumentStyle,
            bezelVariant: bezelVariant,
            showsTonearm: showsTonearm,
            showBezelProgressArc: showBezelProgressArc,
            trackSwapOffset: trackSwapOffset,
            onTogglePlayPause: { fire(model.playPauseActionID) },
            onScrubChanged: handleScrubChanged,
            onScrubEnded: handleScrubEnded
        )
        .accessibilityLabel(resolveText(isIdle ? "media.action.play" : model.playPauseActionTitle))
    }

    func cornerMachinedScrew(style: QingyinInstrumentStyle) -> some View {
        JadeInstrumentScrew(palette: style.palette, diameter: 5.2, slotAngle: 32)
            .allowsHitTesting(false)
    }

    func emptyLyricsPrompt(compact: Bool) -> some View {
        let style = instrumentStyle
        return VStack(spacing: compact ? 6 : 10) {
            Spacer(minLength: 0)
            if !model.onlineLyricsAuthorized {
                Button {
                    fire(model.openNetworkSettingsActionID)
                } label: {
                    Text(resolveText("media.action.enableOnlineLyrics"))
                        .font(.system(size: compact ? 9.5 : 11, weight: .semibold))
                        .foregroundStyle(style.goldLight)
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 8 : 12)
                        .padding(.vertical, compact ? 4 : 5.5)
                        .background(style.goldMid.opacity(0.16), in: Capsule(style: .continuous))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(style.goldMid.opacity(0.46), lineWidth: 0.75)
                        )
                }
                .buttonStyle(JadePressableStyle(scale: 0.94))
                .focusEffectDisabled()
            } else {
                JadeIcon(
                    name: .music,
                    size: compact ? 15 : 20,
                    style: .engraved,
                    monochromeColor: style.goldMid.opacity(0.64)
                )
                Text(resolveText("media.lyrics.empty"))
                    .font(.system(size: compact ? 9.5 : 11, weight: .medium))
                    .foregroundStyle(style.secondaryInk.opacity(0.80))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var minimalGoldHairlineBar: some View {
        let style = instrumentStyle
        return GeometryReader { proxy in
            let w = max(1, proxy.size.width)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: 2)
                Capsule()
                    .fill(LinearGradient(colors: [style.goldDeep, style.goldLight], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(2, w * liveProgressFraction), height: 2)
            }
        }
        .frame(height: 3)
    }

    func toggleFlipLyrics() {
        liveClockDate = Date()
        withAnimation(JadeMotion.resolve(JadeMotion.spatial, reduceMotion: reduceMotion)) {
            isFlippedToLyrics.toggle()
        }
    }

    func flipLyricsMicroTrigger(isFlipped: Bool, compact: Bool) -> some View {
        let style = instrumentStyle
        return Button(action: toggleFlipLyrics) {
            Group {
                if isFlipped {
                    JadeIcon(
                        name: .music,
                        size: compact ? 9.5 : 10.5,
                        style: .engraved,
                        monochromeColor: style.goldLight
                    )
                    .frame(width: compact ? 18 : 22, height: compact ? 16 : 19)
                } else {
                    Text(resolveText("media.action.lyricsShort"))
                        .font(.system(size: compact ? 8.5 : 9.5, weight: .semibold))
                        .foregroundStyle(hasLyrics ? style.goldLight : style.secondaryInk.opacity(0.82))
                        .padding(.horizontal, compact ? 4.5 : 6)
                        .frame(height: compact ? 16 : 19)
                }
            }
            .background(
                Color.black.opacity(reduceTransparency ? 0.62 : 0.42),
                in: Capsule(style: .continuous)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        (isFlipped || hasLyrics) ? style.goldMid.opacity(0.48) : Color.white.opacity(0.18),
                        lineWidth: 0.65
                    )
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(resolveText("media.action.toggleLyrics"))
        .accessibilityLabel(resolveText("media.action.toggleLyrics"))
    }

    var microLyricsTogglePill: some View {
        let style = instrumentStyle
        let active = isShowingLyrics
        let needsNetworkEnable = !hasLyrics && !model.onlineLyricsAuthorized
        return Button {
            if needsNetworkEnable {
                fire(model.openNetworkSettingsActionID)
            } else {
                liveClockDate = Date()
                fire(model.toggleLyricsActionID)
            }
        } label: {
            Text(resolveText("media.action.lyricsShort"))
                .font(.system(size: 9, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? style.goldLight : style.secondaryInk.opacity(0.84))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .overlay(
                    Capsule()
                        .strokeBorder(active ? style.goldMid.opacity(0.55) : Color.white.opacity(0.16), lineWidth: 0.65)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(resolveText(needsNetworkEnable ? "media.action.enableOnlineLyrics" : "media.action.toggleLyrics"))
        .accessibilityLabel(resolveText(needsNetworkEnable ? "media.action.enableOnlineLyrics" : "media.action.toggleLyrics"))
    }

    func microSkipButton(
        icon: JadeIconName,
        title: String,
        actionID: String,
        direction: CGFloat,
        size: CGFloat,
        iconSize: CGFloat
    ) -> some View {
        Button {
            fireSkip(actionID, direction: direction)
        } label: {
            JadeIcon(
                name: icon,
                size: iconSize,
                style: .engraved,
                monochromeColor: instrumentStyle.primaryInk.opacity(0.88)
            )
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.90))
        .focusEffectDisabled()
        .jadeTooltip(title)
        .accessibilityLabel(title)
    }

    func microOpenAppButton(size: CGFloat, iconSize: CGFloat) -> some View {
        Button {
            fire(model.openAppActionID)
        } label: {
            Group {
                if let appIcon = cachedAppIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: iconSize + 3, height: iconSize + 3)
                        .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                } else {
                    JadeIcon(
                        name: JadeIconName.resolve(model.sourceIconName, fallback: .music),
                        size: iconSize,
                        style: .engraved,
                        monochromeColor: instrumentStyle.goldMid.opacity(0.92)
                    )
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(model.sourceName ?? resolveText("media.action.openPlayer"))
        .accessibilityLabel(resolveText("media.action.openPlayer"))
    }

    var microPlaybackModeButton: some View {
        let mode = model.playbackMode
        let label = resolveText(mode.titleKey)
        return Button {
            fire(model.cyclePlaybackModeActionID)
        } label: {
            JadeIcon(
                name: JadeIconName.resolve(mode.iconName, fallback: .playShuffle),
                size: 10,
                style: .engraved,
                monochromeColor: instrumentStyle.secondaryInk.opacity(0.86)
            )
            .frame(width: 18, height: 18)
            .contentShape(Circle())
        }
        .buttonStyle(JadePressableStyle(scale: 0.92))
        .focusEffectDisabled()
        .jadeTooltip(label)
        .accessibilityLabel(label)
    }

    // MARK: - Actions & Formatting Helpers

    func handleScrubChanged(_ target: Double) {
        scrubResetTask?.cancel()
        scrubResetTask = nil
        isScrubbing = true
        localScrubFraction = max(0, min(1, target))
    }

    func handleScrubEnded(_ target: Double) {
        let clamped = max(0, min(1, target))
        isScrubbing = false
        localScrubFraction = clamped
        scheduleScrubFallbackReset()
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: model.seekActionID,
                fieldValues: ["fraction": .double(clamped)]
            )
        )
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

    func fire(_ actionID: String) {
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }

    func fireSkip(_ actionID: String, direction: CGFloat) {
        fire(actionID)
        guard !reduceMotion else { return }
        trackSwapTask?.cancel()
        withAnimation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion)) {
            trackSwapOffset = direction * 11
        }
        trackSwapTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                trackSwapOffset = 0
            }
            trackSwapTask = nil
        }
    }

    var secondaryLineText: String? {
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

    var heroTitleLine: String {
        let title = resolveText(model.title)
        guard !isIdle,
              let artist = model.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !artist.isEmpty else {
            return title
        }
        return "\(title) — \(resolveText(artist))"
    }

    var heroSubtitleLine: String? {
        let parts = [model.album, model.sourceName]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != resolveText(model.title) }
            .map { resolveText($0) }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        return nil
    }

    func formattedTimecode(separator: String) -> String? {
        if effectiveDuration > 0 {
            return "\(Self.formatTime(liveElapsed))\(separator)\(Self.formatTime(effectiveDuration))"
        }
        if model.position != nil {
            return Self.formatTime(liveElapsed)
        }
        return nil
    }

    static func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
