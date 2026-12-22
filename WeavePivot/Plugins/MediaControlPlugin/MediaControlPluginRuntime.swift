import AppKit
import Carbon
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI


public actor MockMediaControlProvider: MediaControlProviding {
    private var tracks: [MediaPlaybackSnapshot]
    private var currentIndex: Int = 0
    private var automationState: MediaAutomationPermissionState
    private var isPlayingState: Bool
    private var changeHandler: (@Sendable (MediaPlaybackSnapshot) -> Void)?
    public private(set) var performedCommands: [MediaTransportCommand] = []
    public private(set) var openedPlayers: [MediaPlayerTarget?] = []
    public private(set) var seekedFractions: [Double] = []
    public private(set) var appliedPlaybackModes: [JadeMediaPlaybackMode] = []

    public init(
        tracks: [MediaPlaybackSnapshot] = [],
        automationState: MediaAutomationPermissionState = .authorized
    ) {
        self.tracks = tracks
        self.automationState = automationState
        self.isPlayingState = tracks.first?.state == .playing
    }

    public func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {
        changeHandler = onChange
    }

    public func stopObserving() async {
        changeHandler = nil
    }

    public func configure(tracks next: [MediaPlaybackSnapshot], automationState: MediaAutomationPermissionState = .authorized) {
        setTracks(next, automationState: automationState)
    }

    public func setTracks(_ next: [MediaPlaybackSnapshot], automationState: MediaAutomationPermissionState = .authorized) {
        tracks = next
        currentIndex = 0
        self.automationState = automationState
        isPlayingState = next.first?.state == .playing
        changeHandler?(buildCurrentSnapshot())
    }

    public func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationPermissionState {
        automationState
    }

    public func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        buildCurrentSnapshot()
    }

    public func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        performedCommands.append(command)
        guard automationState == .authorized, !tracks.isEmpty else {
            return buildCurrentSnapshot()
        }
        switch command {
        case .playPause:
            isPlayingState.toggle()
        case .nextTrack:
            currentIndex = (currentIndex + 1) % tracks.count
            isPlayingState = true
        case .previousTrack:
            currentIndex = (currentIndex - 1 + tracks.count) % tracks.count
            isPlayingState = true
        case .refresh:
            break
        }
        let snap = buildCurrentSnapshot()
        changeHandler?(snap)
        return snap
    }

    public func seek(toFraction fraction: Double, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        let clamped = max(0, min(1, fraction))
        seekedFractions.append(clamped)
        guard automationState == .authorized, tracks.indices.contains(currentIndex) else {
            return buildCurrentSnapshot()
        }
        let current = tracks[currentIndex]
        let duration = current.duration ?? 200
        let updated = MediaPlaybackSnapshot(
            player: current.player,
            state: current.state,
            trackTitle: current.trackTitle,
            artist: current.artist,
            album: current.album,
            automationState: current.automationState,
            sourceBundleID: current.sourceBundleID,
            sourceAppName: current.sourceAppName,
            sourceAppPath: current.sourceAppPath,
            duration: duration,
            position: duration * clamped,
            positionCapturedAt: Date(),
            artworkBase64: current.artworkBase64,
            artworkDominantHex: current.artworkDominantHex,
            isAppIconFallback: current.isAppIconFallback,
            lyrics: current.lyrics,
            supportsSeek: current.supportsSeek,
            supportsTransport: current.supportsTransport
        )
        tracks[currentIndex] = updated
        let snap = buildCurrentSnapshot()
        changeHandler?(snap)
        return snap
    }

    public func setPlaybackMode(_ mode: JadeMediaPlaybackMode, preferredPlayer _: MediaPlayerTarget?) async {
        appliedPlaybackModes.append(mode)
    }

    public func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {
        openedPlayers.append(preferredPlayer)
    }

    private func buildCurrentSnapshot() -> MediaPlaybackSnapshot {
        guard automationState == .authorized else {
            return MediaPlaybackSnapshot(player: tracks.first?.player ?? .appleMusic, state: .idle, automationState: automationState)
        }
        guard tracks.indices.contains(currentIndex) else {
            return MediaPlaybackSnapshot(player: .appleMusic, state: .idle, automationState: .authorized)
        }
        let track = tracks[currentIndex]
        return MediaPlaybackSnapshot(
            player: track.player,
            state: isPlayingState ? .playing : .paused,
            trackTitle: track.trackTitle,
            artist: track.artist,
            album: track.album,
            automationState: .authorized,
            sourceBundleID: track.sourceBundleID,
            sourceAppName: track.sourceAppName,
            sourceAppPath: track.sourceAppPath,
            duration: track.duration,
            position: track.position,
            positionCapturedAt: track.positionCapturedAt,
            artworkBase64: track.artworkBase64,
            artworkDominantHex: track.artworkDominantHex,
            isAppIconFallback: track.isAppIconFallback,
            lyrics: track.lyrics,
            supportsSeek: track.supportsSeek,
            supportsTransport: track.supportsTransport,
            playbackMode: track.playbackMode
        )
    }
}

private actor MediaPluginStateActor {
    var preferredPlayerRaw: String = "auto"
    var showLyricsByDefault: Bool = true
    var showsLyricsOverride: Bool?
    var playbackMode: JadeMediaPlaybackMode = .shuffle
    var localPlaybackModeLockUntil: Date?
    var lastSnapshot: MediaPlaybackSnapshot = .idle
    var revision: UInt64 = 1

    func nextRevision() -> UInt64 {
        revision &+= 1
        return revision
    }

    func update(snapshot: MediaPlaybackSnapshot) {
        let playerChanged = lastSnapshot.player != snapshot.player
        lastSnapshot = snapshot
        if playerChanged {
            localPlaybackModeLockUntil = nil
        }
        if let syncedMode = snapshot.playbackMode {
            if let lockUntil = localPlaybackModeLockUntil, Date() < lockUntil {
                if syncedMode == playbackMode {
                    localPlaybackModeLockUntil = nil
                }
                return
            }
            // Spotify exposes boolean `repeating` only, so preserve local `.repeatOne` when Spotify reports `.repeatAll`.
            if !(snapshot.player == .spotify && syncedMode == .repeatAll && playbackMode == .repeatOne) {
                playbackMode = syncedMode
            }
        }
    }

    func updateSettings(_ values: [String: PluginSettingValue]) {
        if let raw = values["preferredMediaPlayer"]?.stringValue, !raw.isEmpty {
            preferredPlayerRaw = raw
        }
        if let showLyrics = values["showLyricsByDefault"]?.boolValue {
            showLyricsByDefault = showLyrics
            // Explicit setting changes or defaults reset must override any prior session-local toggle.
            showsLyricsOverride = nil
        }
    }

    func resetTransientSessionState() {
        showsLyricsOverride = nil
        localPlaybackModeLockUntil = nil
        lastSnapshot = .idle
    }

    func cyclePlaybackMode() -> JadeMediaPlaybackMode {
        playbackMode = playbackMode.next
        localPlaybackModeLockUntil = Date().addingTimeInterval(1.2)
        return playbackMode
    }

    func currentPlaybackMode() -> JadeMediaPlaybackMode {
        playbackMode
    }

    func toggleLyricsMode() -> Bool {
        let next = !(showsLyricsOverride ?? showLyricsByDefault)
        showsLyricsOverride = next
        return next
    }

    func effectiveShowsLyrics() -> Bool {
        showsLyricsOverride ?? showLyricsByDefault
    }

    func preferredTarget() -> MediaPlayerTarget? {
        switch preferredPlayerRaw {
        case "appleMusic": return .appleMusic
        case "spotify": return .spotify
        case "neteaseMusic": return .neteaseMusic
        case "qqMusic": return .qqMusic
        default: return nil
        }
    }

    func diagnostics() -> (player: String, state: String, auth: String, preferred: String) {
        (
            lastSnapshot.effectiveSourceName.isEmpty ? "none" : lastSnapshot.effectiveSourceName,
            lastSnapshot.state.rawValue,
            lastSnapshot.automationState.rawValue,
            preferredPlayerRaw
        )
    }
}

/// Backward-compatible alias preserving the original provider type name.
public typealias LiveAppleEventsMediaProvider = SystemMediaControlProvider

/// First-party built-in plugin: **清音 (Qingyin · Universal Audio & Music Control)** (`ADR-025`).
/// Expands beyond Apple Music & Spotify to ALL macOS audio playback via public CoreAudio Process APIs,
/// with local offline artwork, waveform timeline scrubbing, and synced `.lrc` lyrics across all 4 Bento sizes + compartment.
public final class MediaControlPlugin: @unchecked Sendable,
    WeavePlugin,
    IslandWidgetContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.mediaControl
    public static let widgetID = "builtin.media.nowPlaying"

    public let manifest: PluginManifest
    private let provider: any MediaControlProviding
    private let hostActions: MediaControlPluginHostActions
    private let stateActor = MediaPluginStateActor()
    private let onlineEnricher: QingyinOnlineMetadataEnricher
    private let contextLock = NSLock()
    private var activeContext: PluginContext?
    private var latestObservationTask: Task<Void, Never>?
    private var observationGeneration: UInt64 = 0

    public let islandWidgets: [IslandWidgetDescriptor] = [
        IslandWidgetDescriptor(
            id: MediaControlPlugin.widgetID,
            pluginID: MediaControlPlugin.pluginID,
            displayNameKey: "media.widget.title",
            iconName: "music",
            supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            defaultSize: .wide2x1,
            placement: .both,
            supportsDormantLiveWing: true,
            preferredCompartmentWidth: 548,
            preferredCompartmentHeight: 152,
            order: 5
        )
    ]

    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: MediaControlPlugin.pluginID,
        titleKey: "media.plugin.title",
        iconName: "music",
        order: 37,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 1,
                sections: [
                    PluginSettingSection(
                        id: "media.playback",
                        titleKey: "media.settings.section",
                        fields: [
                            PluginSettingField(
                                id: "preferredMediaPlayer",
                                titleKey: "media.settings.preferredPlayer",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(id: "auto", titleKey: "media.settings.player.auto"),
                                        PluginSettingOption(id: "appleMusic", titleKey: "media.settings.player.appleMusic"),
                                        PluginSettingOption(id: "spotify", titleKey: "media.settings.player.spotify"),
                                        PluginSettingOption(id: "neteaseMusic", titleKey: "media.settings.player.neteaseMusic"),
                                        PluginSettingOption(id: "qqMusic", titleKey: "media.settings.player.qqMusic")
                                    ],
                                    defaultOptionID: "auto"
                                )
                            ),
                            PluginSettingField(
                                id: "showLyricsByDefault",
                                titleKey: "media.settings.showLyrics",
                                control: .toggle(defaultValue: true)
                            )
                        ]
                    )
                ]
            )
        )
    )

    public init(
        provider: any MediaControlProviding = SystemMediaControlProvider(),
        hostActions: MediaControlPluginHostActions = MediaControlPluginHostActions(),
        onlineEnricher: QingyinOnlineMetadataEnricher = QingyinOnlineMetadataEnricher()
    ) {
        self.provider = provider
        self.hostActions = hostActions
        self.onlineEnricher = onlineEnricher
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "media.plugin.title",
            summaryKey: "media.plugin.summary",
            iconName: "music",
            author: "Primordial Weave",
            category: .productivity,
            license: "Proprietary",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            minMacOSVersion: "26.0.0",
            tier: .builtInCore,
            trustLevel: .builtInCore,
            requiredCapabilities: [],
            optionalCapabilities: [.mediaAutomation, .networkOutbound],
            networkPolicy: QingyinOnlineNetworkPolicy.policy,
            activationEvents: [.onLaunch],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        contextLock.withLock { activeContext = context }
        let preferred = await context.services?.settings?.value(forKey: "preferredMediaPlayer")?.stringValue ?? "auto"
        let showLyrics = await context.services?.settings?.value(forKey: "showLyricsByDefault")?.boolValue ?? true
        await stateActor.updateSettings([
            "preferredMediaPlayer": .string(preferred),
            "showLyricsByDefault": .bool(showLyrics)
        ])
        await onlineEnricher.configure(
            networkBroker: context.services?.network,
            dataDirectory: context.services?.dataDirectory,
            isMistEnabled: hostActions.isMistEnabled,
            onEnriched: hostActions.onPlaybackStateChanged
        )
        await provider.startObserving { [weak self] snapshot in
            guard let self else { return }
            let generation: UInt64 = self.contextLock.withLock {
                self.latestObservationTask?.cancel()
                self.observationGeneration &+= 1
                let nextGen = self.observationGeneration
                self.latestObservationTask = Task { [weak self] in
                    guard let self, !Task.isCancelled else { return }
                    let preferred = await self.stateActor.preferredTarget()
                    let effectiveRaw: MediaPlaybackSnapshot
                    if let preferred, !Self.matchesPreferredTarget(snapshot, preferred: preferred) {
                        effectiveRaw = await self.provider.currentSnapshot(preferredPlayer: preferred)
                    } else {
                        effectiveRaw = snapshot
                    }
                    guard !Task.isCancelled, self.isCurrentObservation(generation: nextGen) else { return }
                    let enriched = await self.onlineEnricher.applyCachedEnrichment(to: effectiveRaw)
                    guard !Task.isCancelled, self.isCurrentObservation(generation: nextGen) else { return }
                    await self.stateActor.update(snapshot: enriched)
                    await self.onlineEnricher.scheduleEnrichmentIfNeeded(for: enriched, isUserInitiated: false)
                    guard !Task.isCancelled, self.isCurrentObservation(generation: nextGen) else { return }
                    self.hostActions.onPlaybackStateChanged?()
                }
                return nextGen
            }
            _ = generation
        }
        let rawInitial = await provider.currentSnapshot(preferredPlayer: await stateActor.preferredTarget())
        let initial = await onlineEnricher.applyCachedEnrichment(to: rawInitial)
        await stateActor.update(snapshot: initial)
        await onlineEnricher.scheduleEnrichmentIfNeeded(for: initial, isUserInitiated: false)
        if initial.isPlaying {
            hostActions.onPlaybackStateChanged?()
        }
    }

    private func isCurrentObservation(generation: UInt64) -> Bool {
        contextLock.withLock {
            activeContext != nil && observationGeneration == generation
        }
    }

    public func deactivate() async {
        contextLock.withLock {
            latestObservationTask?.cancel()
            latestObservationTask = nil
            observationGeneration &+= 1
            activeContext = nil
        }
        await provider.stopObserving()
        await onlineEnricher.resetForDeactivation()
        await stateActor.resetTransientSessionState()
    }

    /// Called by host settings when the user toggles Qingyin's opt-in outbound network authorization (`ADR-031`).
    public func handleNetworkAuthorizationChanged() async {
        await onlineEnricher.handleAuthorizationChanged()
        let preferred = await stateActor.preferredTarget()
        let rawSnap = await provider.currentSnapshot(preferredPlayer: preferred)
        let snap = await onlineEnricher.applyCachedEnrichment(to: rawSnap)
        await stateActor.update(snapshot: snap)
        await onlineEnricher.scheduleEnrichmentIfNeeded(for: snap, isUserInitiated: true)
        hostActions.onPlaybackStateChanged?()
    }

    /// Explicit awaitable enrichment trigger primarily for deterministic tests.
    @discardableResult
    public func enrichActiveSnapshotNow() async -> MediaPlaybackSnapshot {
        let preferred = await stateActor.preferredTarget()
        let rawSnap = await provider.currentSnapshot(preferredPlayer: preferred)
        let enriched = await onlineEnricher.enrichNow(for: rawSnap)
        await stateActor.update(snapshot: enriched)
        return enriched
    }

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        switch key {
        case "preferredMediaPlayer":
            await stateActor.updateSettings(["preferredMediaPlayer": .string(value?.stringValue ?? "auto")])
        case "showLyricsByDefault":
            await stateActor.updateSettings(["showLyricsByDefault": .bool(value?.boolValue ?? true)])
        default:
            return
        }
        let preferred = await stateActor.preferredTarget()
        let rawSnap = await provider.currentSnapshot(preferredPlayer: preferred)
        let snap = await onlineEnricher.applyCachedEnrichment(to: rawSnap)
        await stateActor.update(snapshot: snap)
        await onlineEnricher.scheduleEnrichmentIfNeeded(for: snap, isUserInitiated: true)
        hostActions.onPlaybackStateChanged?()
    }

    public func handleCommand(_ commandID: String, payload: [String: String]) async throws {
        let preferred = await stateActor.preferredTarget()
        switch commandID {
        case "media.playPause":
            let rawSnap = await provider.perform(.playPause, preferredPlayer: preferred)
            let snap = await onlineEnricher.applyCachedEnrichment(to: rawSnap)
            await stateActor.update(snapshot: snap)
            await onlineEnricher.scheduleEnrichmentIfNeeded(for: snap, isUserInitiated: true)
        case "media.next":
            let rawSnap = await provider.perform(.nextTrack, preferredPlayer: preferred)
            let snap = await onlineEnricher.applyCachedEnrichment(to: rawSnap)
            await stateActor.update(snapshot: snap)
            await onlineEnricher.scheduleEnrichmentIfNeeded(for: snap, isUserInitiated: true)
        case "media.previous":
            let rawSnap = await provider.perform(.previousTrack, preferredPlayer: preferred)
            let snap = await onlineEnricher.applyCachedEnrichment(to: rawSnap)
            await stateActor.update(snapshot: snap)
            await onlineEnricher.scheduleEnrichmentIfNeeded(for: snap, isUserInitiated: true)
        default:
            break
        }
        hostActions.onPlaybackStateChanged?()
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let rev = await stateActor.nextRevision()
        let deckLayout = Self.deckLayout(for: size, isCompartment: isCompartment)

        // Mist Shield redaction: never leak track title, artist, lyrics, or artwork.
        if hostActions.isMistEnabled() {
            let model = JadeMediaDeckModel(
                layout: deckLayout,
                status: .mistRedacted,
                title: "media.widget.title",
                subtitle: "island.action.mist"
            )
            return JadeDeclarativeViewSnapshot(
                title: model.title,
                subtitle: model.subtitle,
                iconName: "mistVeil",
                nodes: [.mediaDeck(id: "media.deck.mist", model: model)],
                revision: rev
            )
        }

        let preferred = await stateActor.preferredTarget()
        var snap = await provider.currentSnapshot(preferredPlayer: preferred)
        if mode == .live {
            snap = await onlineEnricher.applyCachedEnrichment(to: snap)
            await onlineEnricher.scheduleEnrichmentIfNeeded(for: snap, isUserInitiated: true)
        }
        await stateActor.update(snapshot: snap)

        // In below-Island widget gallery preview mode, showcase a representative classical sample
        // when nothing is playing so every size (`1×1`, `2×1`, `1×2`, `2×2`) previews authentically at 1:1 scale.
        if mode == .preview && snap.trackTitle.isEmpty {
            snap = Self.galleryPreviewSampleSnapshot()
        }

        let showsLyrics = await stateActor.effectiveShowsLyrics()
        let playbackMode = await stateActor.currentPlaybackMode()
        let onlineLyricsAuthorized = (mode == .preview) ? true : await onlineEnricher.isOnlineLyricsAuthorized()
        let deckModel = buildMediaDeckModel(
            snapshot: snap,
            layout: deckLayout,
            showsLyricsMode: showsLyrics,
            playbackMode: playbackMode,
            onlineLyricsAuthorized: onlineLyricsAuthorized
        )

        let subtitle: String? = snap.effectiveSourceName.isEmpty ? nil : snap.effectiveSourceName
        return JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            subtitle: subtitle,
            iconName: "music",
            nodes: [.mediaDeck(id: "media.deck.\(deckLayout.rawValue)", model: deckModel)],
            revision: rev
        )
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        let context = contextLock.withLock { activeContext }
        let preferred = await stateActor.preferredTarget()
        switch event.actionID {
        case "media.playPause":
            _ = await provider.perform(.playPause, preferredPlayer: preferred)
            await context?.services?.feedback?.performHaptic(.confirmation)
        case "media.next":
            _ = await provider.perform(.nextTrack, preferredPlayer: preferred)
            await context?.services?.feedback?.performHaptic(.alignment)
        case "media.previous":
            _ = await provider.perform(.previousTrack, preferredPlayer: preferred)
            await context?.services?.feedback?.performHaptic(.alignment)
        case "media.seek":
            if let fraction = event.fieldValues["fraction"]?.doubleValue {
                _ = await provider.seek(toFraction: fraction, preferredPlayer: preferred)
                await context?.services?.feedback?.performHaptic(.alignment)
            }
        case "media.toggleLyrics":
            _ = await stateActor.toggleLyricsMode()
            await context?.services?.feedback?.performHaptic(.alignment)
        case "media.cyclePlaybackMode":
            let nextMode = await stateActor.cyclePlaybackMode()
            await provider.setPlaybackMode(nextMode, preferredPlayer: preferred)
            await context?.services?.feedback?.performHaptic(.alignment)
        case "media.refresh":
            _ = await provider.perform(.refresh, preferredPlayer: preferred)
            await context?.services?.feedback?.performHaptic(.alignment)
        case "media.openPlayer":
            await provider.openPlayer(preferred)
            return nil
        case "media.openSettings":
            await context?.services?.permissions?.openSystemSettings(for: .automation)
            return nil
        case "media.openNetworkSettings":
            hostActions.openNetworkSettings?()
            return nil
        default:
            return nil
        }
        return await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            isCompartment: isCompartment,
            fieldValues: event.fieldValues
        )
    }

    public func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
        guard widgetID == Self.widgetID, !hostActions.isMistEnabled() else { return nil }
        let preferred = await stateActor.preferredTarget()
        let rawSnap = await provider.currentSnapshot(preferredPlayer: preferred)
        guard rawSnap.isPlaying else { return nil }
        let snap = await onlineEnricher.applyCachedEnrichment(to: rawSnap)
        await stateActor.update(snapshot: snap)
        await onlineEnricher.scheduleEnrichmentIfNeeded(for: snap, isUserInitiated: false)
        return IslandWidgetLiveWingSnapshot(
            widgetID: Self.widgetID,
            iconName: "music",
            leftLabel: snap.trackTitle,
            rightLabel: "♪",
            badgeCount: nil,
            priority: 18
        )
    }

    private static func matchesPreferredTarget(
        _ snapshot: MediaPlaybackSnapshot,
        preferred: MediaPlayerTarget
    ) -> Bool {
        if snapshot.player == preferred {
            return true
        }
        if !preferred.bundleIdentifier.isEmpty,
           snapshot.sourceBundleID == preferred.bundleIdentifier {
            return true
        }
        return false
    }

    public func diagnosticMetrics() async -> [String: String] {
        let diag = await stateActor.diagnostics()
        return [
            "activePlayer": diag.player,
            "playbackState": diag.state,
            "automationState": diag.auth,
            "preferredPlayer": diag.preferred
        ]
    }

    // MARK: - Declarative Media Deck Builder

    internal func renderControlCenterDeckSnapshot(
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> JadeDeclarativeViewSnapshot {
        let widgetSize: IslandWidgetSize = switch size {
        case .card2x2: .small1x1
        case .pill2x1, .bar4x1: .wide2x1
        case .wide4x2: .canvas2x2
        default: .small1x1
        }
        let deckLayout = Self.deckLayout(for: widgetSize, isCompartment: false)
        let revision = await stateActor.nextRevision()
        if mistEnabled || hostActions.isMistEnabled() {
            let model = JadeMediaDeckModel(
                layout: deckLayout,
                status: .mistRedacted,
                title: "media.widget.title",
                subtitle: "island.action.mist",
                supportsSeek: false,
                supportsTransport: false,
                controlCenterTileSize: size
            )
            return JadeDeclarativeViewSnapshot(
                title: model.title,
                subtitle: model.subtitle,
                iconName: "mistVeil",
                nodes: [.mediaDeck(id: "media.deck.mist", model: model)],
                revision: revision
            )
        }
        let preferred = await stateActor.preferredTarget()
        let rawSnap = await provider.currentSnapshot(preferredPlayer: preferred)
        let snap = await onlineEnricher.applyCachedEnrichment(to: rawSnap)
        await stateActor.update(snapshot: snap)
        await onlineEnricher.scheduleEnrichmentIfNeeded(for: snap, isUserInitiated: false)
        let showsLyrics = await stateActor.effectiveShowsLyrics()
        let playbackMode = await stateActor.currentPlaybackMode()
        let onlineLyricsAuthorized = await onlineEnricher.isOnlineLyricsAuthorized()
        let deckModel = buildMediaDeckModel(
            snapshot: snap,
            layout: deckLayout,
            showsLyricsMode: showsLyrics,
            playbackMode: playbackMode,
            onlineLyricsAuthorized: onlineLyricsAuthorized,
            controlCenterTileSize: size
        )
        return JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            subtitle: snap.effectiveSourceName.isEmpty ? nil : snap.effectiveSourceName,
            iconName: "music",
            nodes: [.mediaDeck(id: "media.deck.cc.\(size.rawValue)", model: deckModel)],
            revision: revision
        )
    }

    private func buildMediaDeckModel(
        snapshot: MediaPlaybackSnapshot,
        layout: JadeMediaDeckLayout,
        showsLyricsMode: Bool,
        playbackMode: JadeMediaPlaybackMode,
        onlineLyricsAuthorized: Bool,
        controlCenterTileSize: ControlCenterTileSize? = nil
    ) -> JadeMediaDeckModel {
        // Automation permission guidance when a scriptable music player is running without consent
        if snapshot.automationState == .denied || snapshot.automationState == .notDetermined {
            return JadeMediaDeckModel(
                layout: layout,
                status: .permissionNeeded,
                title: snapshot.automationState == .denied ? "media.access.deniedTitle" : "media.access.neededTitle",
                subtitle: "media.access.neededSubtitle",
                sourceName: snapshot.effectiveSourceName.isEmpty ? nil : snapshot.effectiveSourceName,
                artworkAppPath: snapshot.sourceAppPath,
                controlCenterTileSize: controlCenterTileSize
            )
        }

        // Idle / no active audio source — render the same Obsidian Gold player deck layout as active playback
        // (vinyl disc, source chip, calm waveform, transport controls) without redundant placeholder copy.
        if snapshot.trackTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return JadeMediaDeckModel(
                layout: layout,
                status: .idle,
                title: "media.empty.idle",
                subtitle: nil,
                sourceName: snapshot.effectiveSourceName.isEmpty ? nil : snapshot.effectiveSourceName,
                sourceIconName: "music",
                artworkAppPath: snapshot.sourceAppPath,
                supportsSeek: false,
                supportsTransport: true,
                waveformSeeds: MediaWaveformGenerator.seeds(for: "qingyin.idle.rest", count: 28),
                previousActionID: "media.previous",
                previousActionTitle: "media.action.previous",
                previousActionIconName: "skipPrevious",
                playPauseActionID: "media.playPause",
                playPauseActionTitle: "media.action.play",
                playPauseActionIconName: "play",
                nextActionID: "media.next",
                nextActionTitle: "media.action.next",
                nextActionIconName: "skipNext",
                controlCenterTileSize: controlCenterTileSize
            )
        }

        let isPlaying = snapshot.state == .playing
        let position = snapshot.position ?? 0
        let triplet = MediaLyricsEngine.activeTriplet(in: snapshot.lyrics, at: position)
        let waveformKey = "\(snapshot.trackTitle)|\(snapshot.artist)|\(snapshot.effectiveSourceName)"
        let sourceIcon = (snapshot.player == .systemAudio) ? "fileAudio" : "music"

        return JadeMediaDeckModel(
            layout: layout,
            status: isPlaying ? .playing : .paused,
            title: snapshot.trackTitle,
            subtitle: snapshot.artist.isEmpty ? nil : snapshot.artist,
            album: snapshot.album.isEmpty ? nil : snapshot.album,
            sourceName: snapshot.effectiveSourceName.isEmpty ? nil : snapshot.effectiveSourceName,
            sourceIconName: sourceIcon,
            artworkBase64: snapshot.artworkBase64,
            artworkAppPath: snapshot.sourceAppPath,
            ambientHex: snapshot.artworkDominantHex,
            isAppIconFallback: snapshot.isAppIconFallback,
            duration: snapshot.duration,
            position: snapshot.position,
            positionCapturedAtEpoch: snapshot.positionCapturedAt?.timeIntervalSince1970,
            supportsSeek: snapshot.supportsSeek,
            supportsTransport: snapshot.supportsTransport,
            lyrics: snapshot.lyrics,
            previousLyric: triplet.previous,
            currentLyric: triplet.current,
            nextLyric: triplet.next,
            showsLyricsMode: showsLyricsMode,
            waveformSeeds: MediaWaveformGenerator.seeds(for: waveformKey, count: 28),
            previousActionID: "media.previous",
            previousActionTitle: "media.action.previous",
            previousActionIconName: "skipPrevious",
            playPauseActionID: "media.playPause",
            playPauseActionTitle: isPlaying ? "media.action.pause" : "media.action.play",
            playPauseActionIconName: isPlaying ? "pause" : "play",
            nextActionID: "media.next",
            nextActionTitle: "media.action.next",
            nextActionIconName: "skipNext",
            playbackMode: playbackMode,
            onlineLyricsAuthorized: onlineLyricsAuthorized,
            controlCenterTileSize: controlCenterTileSize
        )
    }

    private static func deckLayout(for size: IslandWidgetSize, isCompartment: Bool) -> JadeMediaDeckLayout {
        if isCompartment { return .compartment }
        switch size {
        case .small1x1: return .compact1x1
        case .wide2x1: return .wide2x1
        case .tall1x2: return .tall1x2
        case .canvas2x2: return .canvas2x2
        }
    }

    private static func galleryPreviewSampleSnapshot() -> MediaPlaybackSnapshot {
        MediaPlaybackSnapshot(
            player: .appleMusic,
            state: .playing,
            trackTitle: "Celadon Rain",
            artist: "Studio Jade",
            album: "Primordial",
            automationState: .authorized,
            sourceBundleID: MediaPlayerTarget.appleMusic.bundleIdentifier,
            sourceAppName: "Apple Music",
            duration: 214,
            position: 78,
            positionCapturedAt: Date(),
            artworkDominantHex: "#6FA892",
            isAppIconFallback: true,
            lyrics: [
                JadeMediaDeckLyricEntry(time: 64, text: "檐外青烟落玉盘"),
                JadeMediaDeckLyricEntry(time: 76, text: "清音入耳万籁安"),
                JadeMediaDeckLyricEntry(time: 88, text: "琉璃光转金箍影")
            ],
            supportsSeek: true,
            supportsTransport: true
        )
    }
}
