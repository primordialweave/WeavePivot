import AppKit
import ApplicationServices
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI

/// Decoupled host hooks for `MediaControlPlugin` so it stays zero-sibling-coupling (`BKD-03`, `ADR-025`).
public struct MediaControlPluginHostActions: Sendable {
    public var isMistEnabled: @Sendable () -> Bool
    public var localize: @Sendable (String) -> String
    public var onPlaybackStateChanged: @Sendable () -> Void

    public init(
        isMistEnabled: @escaping @Sendable () -> Bool = { false },
        localize: @escaping @Sendable (String) -> String = { $0 },
        onPlaybackStateChanged: @escaping @Sendable () -> Void = {}
    ) {
        self.isMistEnabled = isMistEnabled
        self.localize = localize
        self.onPlaybackStateChanged = onPlaybackStateChanged
    }
}

/// Supported local desktop media players controlled strictly via public Apple Events (`AGENTS.md §3`).
/// Zero private `MediaRemote.framework`, zero network calls.
public enum MediaPlayerTarget: String, Codable, Sendable, CaseIterable, Equatable {
    case appleMusic = "com.apple.Music"
    case spotify = "com.spotify.client"

    public var displayName: String {
        switch self {
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        }
    }

    public var distributedNotificationName: Notification.Name {
        switch self {
        case .appleMusic: Notification.Name("com.apple.Music.playerInfo")
        case .spotify: Notification.Name("com.spotify.client.PlaybackStateChanged")
        }
    }
}

/// Passive macOS Automation TCC permission state for controlling local music players.
public enum MediaAutomationState: String, Codable, Sendable, Equatable {
    case authorized
    case notDetermined
    case denied
    case playerNotRunning
}

/// Playback transport state parsed from public distributed notifications or on-demand Apple Events.
public enum MediaPlaybackState: String, Codable, Sendable, Equatable {
    case playing
    case paused
    case stopped
}

/// Immutable value snapshot of currently playing local track metadata.
public struct MediaPlaybackSnapshot: Codable, Sendable, Equatable {
    public let player: MediaPlayerTarget?
    public let state: MediaPlaybackState
    public let trackTitle: String
    public let artist: String
    public let album: String
    public let automationState: MediaAutomationState

    public var isPlaying: Bool { state == .playing && !trackTitle.isEmpty }
    public var hasTrack: Bool { !trackTitle.isEmpty }

    public init(
        player: MediaPlayerTarget? = nil,
        state: MediaPlaybackState = .stopped,
        trackTitle: String = "",
        artist: String = "",
        album: String = "",
        automationState: MediaAutomationState = .notDetermined
    ) {
        self.player = player
        self.state = state
        self.trackTitle = trackTitle
        self.artist = artist
        self.album = album
        self.automationState = automationState
    }

    public static let idle = MediaPlaybackSnapshot()
}

/// Explicit user-initiated transport actions dispatched to the active local media player.
public enum MediaTransportCommand: String, Codable, Sendable, Equatable {
    case playPause
    case nextTrack
    case previousTrack
    case refresh
}

/// Protocol isolating Apple Events & `DistributedNotificationCenter` for 100% offline tests & `--smoke` (`TST-01`).
public protocol MediaControlProviding: Sendable {
    func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async
    func stopObserving() async
    func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationState
    func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot
    /// Must ONLY be called from explicit user-initiated UI actions (never on launch or render).
    func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot
    func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async
}

/// Production on-device public-API media controller for Apple Music & Spotify (`ADR-025` Step 3).
/// - Uses public `DistributedNotificationCenter` for zero-polling, zero-permission live track updates (`0%` idle CPU).
/// - Uses public `AEDeterminePermissionToAutomateTarget(..., askUserIfNeeded: false)` for passive TCC status checks.
/// - Executes hardcoded literal `NSAppleScript` commands ONLY on explicit user button taps, and NEVER auto-launches closed players.
public final class LiveAppleEventsMediaProvider: @unchecked Sendable, MediaControlProviding {
    private let lock = NSLock()
    private var observers: [NSObjectProtocol] = []
    private var cachedSnapshot: MediaPlaybackSnapshot = .idle
    private var changeHandler: (@Sendable (MediaPlaybackSnapshot) -> Void)?
    private let scriptQueue = DispatchQueue(label: "com.weavepivot.media.applescript", qos: .userInitiated)
    private let scriptTimeoutSeconds: TimeInterval

    public init(scriptTimeoutSeconds: TimeInterval = 1.5) {
        self.scriptTimeoutSeconds = max(0.05, scriptTimeoutSeconds)
    }

    deinit {
        let existing = lock.withLock {
            let copy = observers
            observers.removeAll()
            return copy
        }
        let center = DistributedNotificationCenter.default()
        for token in existing {
            center.removeObserver(token)
        }
    }

    public static func passivePermissionState(for target: MediaPlayerTarget) -> MediaAutomationState {
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: target.rawValue).isEmpty
        let descriptor = NSAppleEventDescriptor(bundleIdentifier: target.rawValue)
        guard let aeDesc = descriptor.aeDesc else {
            return running ? .notDetermined : .playerNotRunning
        }
        let status = AEDeterminePermissionToAutomateTarget(aeDesc, typeWildCard, typeWildCard, false)
        switch status {
        case OSStatus(noErr):
            return .authorized
        case OSStatus(errAEEventNotPermitted):
            return .denied
        case OSStatus(errAEEventWouldRequireUserConsent):
            return .notDetermined
        case OSStatus(procNotFound):
            return running ? .notDetermined : .playerNotRunning
        default:
            return running ? .notDetermined : .playerNotRunning
        }
    }

    /// Strictly passive host-wide Automation permission check across supported local players (zero OS prompt).
    public static func passiveOverallPermissionState() -> PermissionState {
        var sawDenied = false
        for target in MediaPlayerTarget.allCases {
            switch passivePermissionState(for: target) {
            case .authorized:
                return .granted
            case .denied:
                sawDenied = true
            case .notDetermined, .playerNotRunning:
                continue
            }
        }
        return sawDenied ? .denied : .notDetermined
    }

    public func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {
        await stopObserving()
        let center = DistributedNotificationCenter.default()
        var newTokens: [NSObjectProtocol] = []
        lock.withLock {
            changeHandler = onChange
        }
        for target in MediaPlayerTarget.allCases {
            let token = center.addObserver(
                forName: target.distributedNotificationName,
                object: nil,
                queue: nil
            ) { [weak self] notification in
                self?.handlePlayerNotification(notification, target: target)
            }
            newTokens.append(token)
        }
        lock.withLock {
            observers = newTokens
        }
    }

    public func stopObserving() async {
        let existing = lock.withLock {
            let copy = observers
            observers.removeAll()
            changeHandler = nil
            return copy
        }
        let center = DistributedNotificationCenter.default()
        for token in existing {
            center.removeObserver(token)
        }
    }

    public func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationState {
        guard let target = resolveRunningPlayer(preferred: preferredPlayer) else {
            return .playerNotRunning
        }
        return Self.passivePermissionState(for: target)
    }

    public func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        let running = resolveRunningPlayer(preferred: preferredPlayer)
        let cached = lock.withLock { cachedSnapshot }
        guard let running else {
            return MediaPlaybackSnapshot(
                player: nil,
                state: .stopped,
                trackTitle: "",
                artist: "",
                album: "",
                automationState: .playerNotRunning
            )
        }
        let auth = Self.passivePermissionState(for: running)
        if cached.player == running && cached.hasTrack {
            return MediaPlaybackSnapshot(
                player: running,
                state: cached.state,
                trackTitle: cached.trackTitle,
                artist: cached.artist,
                album: cached.album,
                automationState: auth
            )
        }
        if auth == .authorized {
            return await queryTrackMetadata(for: running)
        }
        return MediaPlaybackSnapshot(
            player: running,
            state: cached.player == running ? cached.state : .stopped,
            trackTitle: cached.player == running ? cached.trackTitle : "",
            artist: cached.player == running ? cached.artist : "",
            album: cached.player == running ? cached.album : "",
            automationState: auth
        )
    }

    public func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        guard let target = resolveRunningPlayer(preferred: preferredPlayer) else {
            let empty = MediaPlaybackSnapshot(automationState: .playerNotRunning)
            lock.withLock { cachedSnapshot = empty }
            return empty
        }
        if command != .refresh {
            let script = Self.transportScript(for: target, command: command)
            let result = await runAppleScript(script)
            if result.permissionDenied {
                let denied = MediaPlaybackSnapshot(
                    player: target,
                    state: lock.withLock { cachedSnapshot.state },
                    trackTitle: lock.withLock { cachedSnapshot.trackTitle },
                    artist: lock.withLock { cachedSnapshot.artist },
                    album: lock.withLock { cachedSnapshot.album },
                    automationState: .denied
                )
                lock.withLock { cachedSnapshot = denied }
                return denied
            }
        }
        let refreshed = await queryTrackMetadata(for: target)
        lock.withLock { cachedSnapshot = refreshed }
        return refreshed
    }

    public func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {
        let target = resolveRunningPlayer(preferred: preferredPlayer) ?? preferredPlayer ?? .appleMusic
        await MainActor.run {
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.rawValue) else {
                return
            }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: cfg) { _, _ in }
        }
    }

    private func handlePlayerNotification(_ notification: Notification, target: MediaPlayerTarget) {
        let info = notification.userInfo ?? [:]
        let rawState = (info["Player State"] as? String ?? "").lowercased()
        let playbackState: MediaPlaybackState = switch rawState {
        case "playing": .playing
        case "paused": .paused
        default: .stopped
        }
        let title = (info["Name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = (info["Artist"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let album = (info["Album"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let auth = Self.passivePermissionState(for: target)
        let updated = MediaPlaybackSnapshot(
            player: target,
            state: playbackState,
            trackTitle: playbackState == .stopped ? "" : title,
            artist: playbackState == .stopped ? "" : artist,
            album: playbackState == .stopped ? "" : album,
            automationState: auth
        )
        let callback = lock.withLock { () -> (@Sendable (MediaPlaybackSnapshot) -> Void)? in
            cachedSnapshot = updated
            return changeHandler
        }
        callback?(updated)
    }

    private func resolveRunningPlayer(preferred: MediaPlayerTarget?) -> MediaPlayerTarget? {
        let ordered: [MediaPlayerTarget] = if let preferred {
            [preferred] + MediaPlayerTarget.allCases.filter { $0 != preferred }
        } else {
            MediaPlayerTarget.allCases
        }
        for target in ordered {
            if !NSRunningApplication.runningApplications(withBundleIdentifier: target.rawValue).isEmpty {
                return target
            }
        }
        return nil
    }

    private func queryTrackMetadata(for target: MediaPlayerTarget) async -> MediaPlaybackSnapshot {
        let script = Self.metadataScript(for: target)
        let res = await runAppleScript(script)
        if res.permissionDenied {
            return MediaPlaybackSnapshot(
                player: target,
                state: .stopped,
                trackTitle: "",
                artist: "",
                album: "",
                automationState: .denied
            )
        }
        guard let output = res.output else {
            return MediaPlaybackSnapshot(
                player: target,
                state: .stopped,
                trackTitle: "",
                artist: "",
                album: "",
                automationState: Self.passivePermissionState(for: target)
            )
        }
        let parts = output.components(separatedBy: "\u{1F}")
        let rawState = (parts.indices.contains(0) ? parts[0] : "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let playbackState: MediaPlaybackState = switch rawState {
        case "playing": .playing
        case "paused": .paused
        default: .stopped
        }
        let title = (parts.indices.contains(1) ? parts[1] : "").trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = (parts.indices.contains(2) ? parts[2] : "").trimmingCharacters(in: .whitespacesAndNewlines)
        let album = (parts.indices.contains(3) ? parts[3] : "").trimmingCharacters(in: .whitespacesAndNewlines)
        return MediaPlaybackSnapshot(
            player: target,
            state: playbackState,
            trackTitle: playbackState == .stopped ? "" : title,
            artist: playbackState == .stopped ? "" : artist,
            album: playbackState == .stopped ? "" : album,
            automationState: .authorized
        )
    }

    private static func transportScript(for target: MediaPlayerTarget, command: MediaTransportCommand) -> String {
        switch (target, command) {
        case (.appleMusic, .playPause):
            return #"tell application id "com.apple.Music" to playpause"#
        case (.appleMusic, .nextTrack):
            return #"tell application id "com.apple.Music" to next track"#
        case (.appleMusic, .previousTrack):
            return #"tell application id "com.apple.Music" to back track"#
        case (.spotify, .playPause):
            return #"tell application id "com.spotify.client" to playpause"#
        case (.spotify, .nextTrack):
            return #"tell application id "com.spotify.client" to next track"#
        case (.spotify, .previousTrack):
            return #"tell application id "com.spotify.client" to previous track"#
        case (_, .refresh):
            return metadataScript(for: target)
        }
    }

    private static func metadataScript(for target: MediaPlayerTarget) -> String {
        switch target {
        case .appleMusic:
            return """
            tell application id "com.apple.Music"
                set pState to (player state as string)
                if pState is "stopped" then
                    return "stopped"
                end if
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                return pState & (ASCII character 31) & tName & (ASCII character 31) & tArtist & (ASCII character 31) & tAlbum
            end tell
            """
        case .spotify:
            return """
            tell application id "com.spotify.client"
                set pState to (player state as string)
                if pState is "stopped" then
                    return "stopped"
                end if
                set tName to name of current track
                set tArtist to artist of current track
                set tAlbum to album of current track
                return pState & (ASCII character 31) & tName & (ASCII character 31) & tArtist & (ASCII character 31) & tAlbum
            end tell
            """
        }
    }

    private final class SingleShotResumeGate: @unchecked Sendable {
        private let lock = NSLock()
        private var resumed = false

        func claim() -> Bool {
            lock.withLock {
                guard !resumed else { return false }
                resumed = true
                return true
            }
        }
    }

    /// Executes a blocking synchronous closure on a dedicated GCD queue (never Swift's cooperative pool)
    /// with a bounded wall-clock timeout and strictly single-shot continuation resumption.
    static func executeOffCooperativePool<T: Sendable>(
        on queue: DispatchQueue,
        timeoutSeconds: TimeInterval,
        fallback: T,
        work: @escaping @Sendable () -> T
    ) async -> T {
        await withCheckedContinuation { continuation in
            let gate = SingleShotResumeGate()
            let finish: @Sendable (T) -> Void = { value in
                if gate.claim() {
                    continuation.resume(returning: value)
                }
            }

            DispatchQueue.global(qos: .utility).asyncAfter(
                deadline: .now() + max(0.05, timeoutSeconds)
            ) {
                finish(fallback)
            }

            queue.async {
                let value = work()
                finish(value)
            }
        }
    }

    private func runAppleScript(_ source: String) async -> (output: String?, permissionDenied: Bool) {
        struct ScriptResult: Sendable {
            let output: String?
            let permissionDenied: Bool
        }
        let result = await Self.executeOffCooperativePool(
            on: scriptQueue,
            timeoutSeconds: scriptTimeoutSeconds,
            fallback: ScriptResult(output: nil, permissionDenied: false)
        ) {
            guard let script = NSAppleScript(source: source) else {
                return ScriptResult(output: nil, permissionDenied: false)
            }
            var errorDict: NSDictionary?
            let descriptor = script.executeAndReturnError(&errorDict)
            if let errorDict {
                let code = (errorDict[NSAppleScript.errorNumber] as? Int) ?? 0
                if code == -1743 {
                    return ScriptResult(output: nil, permissionDenied: true)
                }
                return ScriptResult(output: nil, permissionDenied: false)
            }
            return ScriptResult(output: descriptor.stringValue, permissionDenied: false)
        }
        return (result.output, result.permissionDenied)
    }
}

/// Deterministic offline mock media provider used by unit tests and `--smoke` (zero TCC / zero player launches).
public actor MockMediaControlProvider: MediaControlProviding {
    private var tracks: [MediaPlaybackSnapshot]
    private var index: Int = 0
    private var automation: MediaAutomationState
    private var onChange: (@Sendable (MediaPlaybackSnapshot) -> Void)?
    public private(set) var openPlayerCount: Int = 0
    public private(set) var performedCommands: [MediaTransportCommand] = []

    public init(
        tracks: [MediaPlaybackSnapshot] = [],
        automationState: MediaAutomationState = .authorized
    ) {
        self.tracks = tracks
        self.automation = automationState
    }

    public func configure(tracks: [MediaPlaybackSnapshot], automationState: MediaAutomationState = .authorized) {
        self.tracks = tracks
        self.index = 0
        self.automation = automationState
        if let onChange, let current = tracks.first {
            onChange(current)
        }
    }

    public func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {
        self.onChange = onChange
    }

    public func stopObserving() async {
        self.onChange = nil
    }

    public func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationState {
        automation
    }

    public func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        guard !tracks.isEmpty else {
            return MediaPlaybackSnapshot(automationState: automation)
        }
        let item = tracks[index % tracks.count]
        return MediaPlaybackSnapshot(
            player: item.player ?? preferredPlayer ?? .appleMusic,
            state: item.state,
            trackTitle: item.trackTitle,
            artist: item.artist,
            album: item.album,
            automationState: automation
        )
    }

    public func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        performedCommands.append(command)
        guard automation != .denied, !tracks.isEmpty else {
            return await currentSnapshot(preferredPlayer: preferredPlayer)
        }
        automation = .authorized
        switch command {
        case .playPause:
            let current = tracks[index % tracks.count]
            let toggled: MediaPlaybackState = current.state == .playing ? .paused : .playing
            tracks[index % tracks.count] = MediaPlaybackSnapshot(
                player: current.player ?? preferredPlayer ?? .appleMusic,
                state: toggled,
                trackTitle: current.trackTitle,
                artist: current.artist,
                album: current.album,
                automationState: .authorized
            )
        case .nextTrack:
            index = (index + 1) % tracks.count
        case .previousTrack:
            index = (index - 1 + tracks.count) % tracks.count
        case .refresh:
            break
        }
        let snap = await currentSnapshot(preferredPlayer: preferredPlayer)
        onChange?(snap)
        return snap
    }

    public func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {
        openPlayerCount += 1
    }
}

private actor MediaPluginStateActor {
    var preferredPlayerRaw: String = "auto"
    var revision: UInt64 = 1
    var lastSnapshot: MediaPlaybackSnapshot = .idle

    func setPreferredPlayer(_ raw: String) {
        preferredPlayerRaw = raw
        revision &+= 1
    }

    func preferredTarget() -> MediaPlayerTarget? {
        switch preferredPlayerRaw {
        case "appleMusic": .appleMusic
        case "spotify": .spotify
        default: nil
        }
    }

    func record(_ snapshot: MediaPlaybackSnapshot) -> UInt64 {
        lastSnapshot = snapshot
        revision &+= 1
        return revision
    }

    func currentRevision() -> UInt64 { revision }

    func diagnostics() -> (player: String, state: String, auth: String, preferred: String) {
        (
            lastSnapshot.player?.displayName ?? "none",
            lastSnapshot.state.rawValue,
            lastSnapshot.automationState.rawValue,
            preferredPlayerRaw
        )
    }
}

/// 100% local offline Now Playing & playback control built-in plugin for Weave Island 3.0 (`ADR-025` Step 3).
/// Pure public APIs (`DistributedNotificationCenter` + on-demand `NSAppleScript` for Apple Music / Spotify),
/// zero private `MediaRemote.framework`, zero network, zero idle timers, full Mist Shield redaction.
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
            preferredCompartmentWidth: 468,
            preferredCompartmentHeight: 204,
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
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "auto", titleKey: "media.settings.player.auto"),
                                        PluginSettingOption(id: "appleMusic", titleKey: "media.settings.player.appleMusic"),
                                        PluginSettingOption(id: "spotify", titleKey: "media.settings.player.spotify")
                                    ],
                                    defaultOptionID: "auto"
                                )
                            ),
                            PluginSettingField(
                                id: "automationPermissionLink",
                                titleKey: "privacy.permission.automation.title",
                                control: .permissionLink(permission: .automation),
                                requiresCapability: .mediaAutomation
                            )
                        ]
                    )
                ]
            )
        )
    )

    private let provider: any MediaControlProviding
    private let hostActions: MediaControlPluginHostActions
    private let stateActor = MediaPluginStateActor()
    private let contextLock = NSLock()
    private var activeContext: PluginContext?

    public init(
        provider: any MediaControlProviding = LiveAppleEventsMediaProvider(),
        hostActions: MediaControlPluginHostActions = MediaControlPluginHostActions()
    ) {
        self.provider = provider
        self.hostActions = hostActions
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
            optionalCapabilities: [.mediaAutomation],
            activationEvents: [.onLaunch],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        contextLock.withLock {
            activeContext = context
        }
        let preferred = await context.services?.settings?.value(forKey: "preferredMediaPlayer")?.stringValue ?? "auto"
        await stateActor.setPreferredPlayer(preferred)
        let onChanged = hostActions.onPlaybackStateChanged
        await provider.startObserving { [stateActor] snapshot in
            Task {
                _ = await stateActor.record(snapshot)
                onChanged()
            }
        }
    }

    public func deactivate() async {
        await provider.stopObserving()
        contextLock.withLock {
            activeContext = nil
        }
    }

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        if key == "preferredMediaPlayer" {
            await stateActor.setPreferredPlayer(value?.stringValue ?? "auto")
            hostActions.onPlaybackStateChanged()
        }
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let preferred = await stateActor.preferredTarget()
        let snapshot = await provider.currentSnapshot(preferredPlayer: preferred)
        let rev = await stateActor.record(snapshot)
        let subtitle = snapshot.player?.displayName

        if hostActions.isMistEnabled() {
            return JadeDeclarativeViewSnapshot(
                title: "media.widget.title",
                subtitle: nil,
                iconName: "music",
                nodes: [
                    .hstack(id: "media.mist.row", spacing: 6, children: [
                        .badge(id: "media.mist.badge", title: "island.action.mist", iconName: "mistVeil", tone: .muted),
                        .badge(
                            id: "media.mist.state",
                            title: snapshot.isPlaying ? "media.state.playing" : "media.state.paused",
                            iconName: "music",
                            tone: snapshot.isPlaying ? .emerald : .muted
                        )
                    ])
                ],
                revision: rev
            )
        }

        if snapshot.automationState == .denied {
            return JadeDeclarativeViewSnapshot(
                title: "media.widget.title",
                subtitle: subtitle,
                iconName: "music",
                nodes: [
                    .hstack(id: "media.denied.row", spacing: 6, children: [
                        .badge(id: "media.denied.badge", title: "settings.privacy.status.restricted", iconName: "warning", tone: .amber),
                        .actionButton(
                            id: "media.btn.openSettings",
                            title: "clipboard.access.openSettings",
                            iconName: "settings",
                            actionID: "media.openSettings",
                            emphasis: .soft
                        )
                    ])
                ],
                revision: rev
            )
        }

        if !snapshot.hasTrack {
            let emptyKey = snapshot.automationState == .playerNotRunning
                ? "media.empty.noPlayer"
                : "media.empty.idle"
            var nodes: [JadeDeclarativeNode] = []
            if !isCompartment && (size == .small1x1 || size == .wide2x1) {
                nodes.append(.text(id: "media.empty.text", content: emptyKey, style: .caption))
                nodes.append(
                    .actionButton(
                        id: "media.btn.openOrRefresh",
                        title: snapshot.automationState == .playerNotRunning ? "media.action.openPlayer" : "media.action.refresh",
                        iconName: snapshot.automationState == .playerNotRunning ? "music" : "refresh",
                        actionID: snapshot.automationState == .playerNotRunning ? "media.openPlayer" : "media.refresh",
                        emphasis: .soft
                    )
                )
            } else {
                nodes.append(
                    .emptyState(
                        id: "media.empty.state",
                        iconName: "music",
                        title: emptyKey,
                        subtitle: nil
                    )
                )
                nodes.append(
                    .hstack(id: "media.empty.actions", spacing: 6, children: [
                        .actionButton(
                            id: "media.btn.openPlayer",
                            title: "media.action.openPlayer",
                            iconName: "music",
                            actionID: "media.openPlayer",
                            emphasis: .primary
                        ),
                        .actionButton(
                            id: "media.btn.refreshIdle",
                            title: "media.action.refresh",
                            iconName: "refresh",
                            actionID: "media.refresh",
                            emphasis: .soft
                        )
                    ])
                )
            }
            return JadeDeclarativeViewSnapshot(
                title: "media.widget.title",
                subtitle: subtitle,
                iconName: "music",
                nodes: nodes,
                revision: rev
            )
        }

        let playPauseIcon = snapshot.isPlaying ? "pause" : "play"
        let playPauseTitle = snapshot.isPlaying ? "media.action.pause" : "media.action.play"

        if !isCompartment && size == .small1x1 {
            return JadeDeclarativeViewSnapshot(
                title: "media.widget.title",
                subtitle: nil,
                iconName: "music",
                nodes: [
                    .text(id: "media.s1.title", content: snapshot.trackTitle, style: .sectionHeader),
                    .actionButton(
                        id: "media.s1.toggle",
                        title: "",
                        iconName: playPauseIcon,
                        actionID: "media.playPause",
                        emphasis: .primary
                    )
                ],
                revision: rev
            )
        }

        if !isCompartment && size == .wide2x1 {
            var trackChildren: [JadeDeclarativeNode] = [
                .text(id: "media.w2.title", content: snapshot.trackTitle, style: .sectionHeader)
            ]
            if !snapshot.artist.isEmpty {
                trackChildren.append(.text(id: "media.w2.artist", content: snapshot.artist, style: .caption))
            }
            return JadeDeclarativeViewSnapshot(
                title: "media.widget.title",
                subtitle: subtitle,
                iconName: "music",
                nodes: [
                    .hstack(id: "media.w2.meta", spacing: 6, children: trackChildren),
                    .hstack(id: "media.w2.transport", spacing: 5, children: [
                        .actionButton(
                            id: "media.w2.prev",
                            title: "",
                            iconName: "skipPrevious",
                            actionID: "media.previous",
                            emphasis: .soft
                        ),
                        .actionButton(
                            id: "media.w2.toggle",
                            title: "",
                            iconName: playPauseIcon,
                            actionID: "media.playPause",
                            emphasis: .primary
                        ),
                        .actionButton(
                            id: "media.w2.next",
                            title: "",
                            iconName: "skipNext",
                            actionID: "media.next",
                            emphasis: .soft
                        )
                    ])
                ],
                revision: rev
            )
        }

        let artistAlbum = [snapshot.artist, snapshot.album]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")

        var nodes: [JadeDeclarativeNode] = [
            .card(
                id: "media.hero",
                title: snapshot.trackTitle,
                subtitle: snapshot.isPlaying ? "media.state.playing" : "media.state.paused",
                iconName: "music",
                children: artistAlbum.isEmpty
                    ? []
                    : [.text(id: "media.hero.sub", content: artistAlbum, style: .caption)]
            ),
            .hstack(id: "media.transport", spacing: isCompartment ? 8 : 5, children: [
                .actionButton(
                    id: "media.btn.prev",
                    title: isCompartment ? "media.action.previous" : "",
                    iconName: "skipPrevious",
                    actionID: "media.previous",
                    emphasis: .soft
                ),
                .actionButton(
                    id: "media.btn.playPause",
                    title: isCompartment ? playPauseTitle : "",
                    iconName: playPauseIcon,
                    actionID: "media.playPause",
                    emphasis: .primary
                ),
                .actionButton(
                    id: "media.btn.next",
                    title: isCompartment ? "media.action.next" : "",
                    iconName: "skipNext",
                    actionID: "media.next",
                    emphasis: .soft
                )
            ])
        ]

        if isCompartment || size == .canvas2x2 {
            nodes.append(
                .hstack(id: "media.footer", spacing: isCompartment ? 8 : 5, children: [
                    .actionButton(
                        id: "media.btn.refresh",
                        title: "media.action.refresh",
                        iconName: "refresh",
                        actionID: "media.refresh",
                        emphasis: .soft
                    ),
                    .actionButton(
                        id: "media.btn.open",
                        title: "media.action.openPlayer",
                        iconName: "openExternal",
                        actionID: "media.openPlayer",
                        emphasis: .soft
                    )
                ])
            )
        }

        return JadeDeclarativeViewSnapshot(
            title: "media.widget.title",
            subtitle: subtitle,
            iconName: "music",
            nodes: nodes,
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
        case "media.refresh":
            _ = await provider.perform(.refresh, preferredPlayer: preferred)
            await context?.services?.feedback?.performHaptic(.alignment)
        case "media.openPlayer":
            await provider.openPlayer(preferred)
            return nil
        case "media.openSettings":
            await context?.services?.permissions?.openSystemSettings(for: .automation)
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
        let snap = await provider.currentSnapshot(preferredPlayer: preferred)
        guard snap.isPlaying else { return nil }
        return IslandWidgetLiveWingSnapshot(
            widgetID: Self.widgetID,
            iconName: "music",
            leftLabel: snap.trackTitle,
            rightLabel: "♪",
            badgeCount: nil,
            priority: 18
        )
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
}
