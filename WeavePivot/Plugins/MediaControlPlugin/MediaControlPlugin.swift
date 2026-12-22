import AppKit
import Carbon
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI

/// Decoupled host hooks for `MediaControlPlugin` (清音 · Qingyin) so it stays zero-sibling-coupled (`BKD-03`).
public struct MediaControlPluginHostActions: Sendable {
    public let isMistEnabled: @Sendable () -> Bool
    public let localize: @Sendable (String) -> String
    public let onPlaybackStateChanged: (@Sendable () -> Void)?
    public let openNetworkSettings: (@Sendable () -> Void)?

    public init(
        isMistEnabled: @escaping @Sendable () -> Bool = { false },
        localize: @escaping @Sendable (String) -> String = { $0 },
        onPlaybackStateChanged: (@Sendable () -> Void)? = nil,
        openNetworkSettings: (@Sendable () -> Void)? = nil
    ) {
        self.isMistEnabled = isMistEnabled
        self.localize = localize
        self.onPlaybackStateChanged = onPlaybackStateChanged
        self.openNetworkSettings = openNetworkSettings
    }
}

/// Supported audio & music sources (isolated direct-DMG MediaRemote bridge `ADR-032`, public Apple Events,
/// local offline caches, and macOS 14.2+/26 CoreAudio).
public enum MediaPlayerTarget: String, Codable, Sendable, CaseIterable, Equatable {
    case appleMusic
    case spotify
    case neteaseMusic
    case qqMusic
    case vlc
    case vox
    case swinsian
    case appleTV
    case systemAudio

    public var bundleIdentifier: String {
        switch self {
        case .appleMusic: return "com.apple.Music"
        case .spotify: return "com.spotify.client"
        case .neteaseMusic: return "com.netease.163music"
        case .qqMusic: return "com.tencent.QQMusicMac"
        case .vlc: return "org.videolan.vlc"
        case .vox: return "com.coppertino.Vox"
        case .swinsian: return "com.swinsian.Swinsian"
        case .appleTV: return "com.apple.TV"
        case .systemAudio: return ""
        }
    }

    public var displayName: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .spotify: return "Spotify"
        case .neteaseMusic: return "网易云音乐"
        case .qqMusic: return "QQ音乐"
        case .vlc: return "VLC"
        case .vox: return "VOX"
        case .swinsian: return "Swinsian"
        case .appleTV: return "Apple TV"
        case .systemAudio: return "System Audio"
        }
    }

    public var distributedNotificationName: Notification.Name? {
        switch self {
        case .appleMusic: return Notification.Name("com.apple.Music.playerInfo")
        case .spotify: return Notification.Name("com.spotify.client.PlaybackStateChanged")
        default: return nil
        }
    }

    public var supportsAppleScript: Bool {
        switch self {
        case .appleMusic, .spotify, .vlc, .vox, .swinsian, .appleTV:
            return true
        case .neteaseMusic, .qqMusic, .systemAudio:
            return false
        }
    }

    public var supportsAppleScriptSeek: Bool {
        switch self {
        case .appleMusic, .spotify, .vlc, .vox, .swinsian:
            return true
        case .neteaseMusic, .qqMusic, .appleTV, .systemAudio:
            return false
        }
    }

    public static func from(bundleIdentifier: String) -> MediaPlayerTarget? {
        allCases.first { !$0.bundleIdentifier.isEmpty && $0.bundleIdentifier == bundleIdentifier }
    }
}

public enum MediaPlaybackState: String, Codable, Sendable, Equatable {
    case playing
    case paused
    case stopped
    case idle
}

public enum MediaAutomationPermissionState: String, Codable, Sendable, Equatable {
    case authorized
    case notDetermined
    case denied
    case playerNotRunning
}

/// Backward-compatible alias preserved for external call sites and existing unit tests.
public typealias MediaAutomationState = MediaAutomationPermissionState

public struct MediaPlaybackSnapshot: Codable, Sendable, Equatable {
    public let player: MediaPlayerTarget?
    public let state: MediaPlaybackState
    public let trackTitle: String
    public let artist: String
    public let album: String
    public let automationState: MediaAutomationPermissionState
    public let sourceBundleID: String?
    public let sourceAppName: String?
    public let sourceAppPath: String?
    public let duration: Double?
    public let position: Double?
    public let positionCapturedAt: Date?
    public let artworkBase64: String?
    public let artworkDominantHex: String?
    public let isAppIconFallback: Bool
    public let lyrics: [JadeMediaDeckLyricEntry]
    public let supportsSeek: Bool
    public let supportsTransport: Bool
    public let playbackMode: JadeMediaPlaybackMode?

    public var isPlaying: Bool {
        state == .playing && !trackTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var effectiveSourceName: String {
        if let sourceAppName, !sourceAppName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return sourceAppName
        }
        return player?.displayName ?? ""
    }

    public init(
        player: MediaPlayerTarget? = nil,
        state: MediaPlaybackState = .idle,
        trackTitle: String = "",
        artist: String = "",
        album: String = "",
        automationState: MediaAutomationPermissionState = .playerNotRunning,
        sourceBundleID: String? = nil,
        sourceAppName: String? = nil,
        sourceAppPath: String? = nil,
        duration: Double? = nil,
        position: Double? = nil,
        positionCapturedAt: Date? = nil,
        artworkBase64: String? = nil,
        artworkDominantHex: String? = nil,
        isAppIconFallback: Bool = false,
        lyrics: [JadeMediaDeckLyricEntry] = [],
        supportsSeek: Bool = false,
        supportsTransport: Bool = true,
        playbackMode: JadeMediaPlaybackMode? = nil
    ) {
        self.player = player
        self.state = state
        self.trackTitle = trackTitle
        self.artist = artist
        self.album = album
        self.automationState = automationState
        self.sourceBundleID = sourceBundleID ?? player?.bundleIdentifier
        self.sourceAppName = sourceAppName ?? player?.displayName
        self.sourceAppPath = sourceAppPath
        self.duration = duration
        self.position = position
        self.positionCapturedAt = positionCapturedAt
        self.artworkBase64 = artworkBase64
        self.artworkDominantHex = artworkDominantHex
        self.isAppIconFallback = isAppIconFallback
        self.lyrics = lyrics
        self.supportsSeek = supportsSeek
        self.supportsTransport = supportsTransport
        self.playbackMode = playbackMode
    }

    public static let idle = MediaPlaybackSnapshot()

    /// Semantic equality that ignores fresh `positionCapturedAt` timestamps and minor continuous playback drift
    /// (< 0.35s) on an otherwise unchanged track so identical snapshots never trigger redundant Bento re-renders
    /// while any real seek, buffer stall, or player clock resync immediately snaps synced lyrics back on beat.
    public func isSemanticallyEquivalent(to other: MediaPlaybackSnapshot) -> Bool {
        guard player == other.player,
              state == other.state,
              trackTitle == other.trackTitle,
              artist == other.artist,
              album == other.album,
              automationState == other.automationState,
              sourceBundleID == other.sourceBundleID,
              sourceAppName == other.sourceAppName,
              sourceAppPath == other.sourceAppPath,
              artworkBase64 == other.artworkBase64,
              artworkDominantHex == other.artworkDominantHex,
              isAppIconFallback == other.isAppIconFallback,
              lyrics == other.lyrics,
              supportsSeek == other.supportsSeek,
              supportsTransport == other.supportsTransport,
              playbackMode == other.playbackMode else {
            return false
        }

        switch (duration, other.duration) {
        case (nil, nil):
            break
        case let (lhs?, rhs?):
            guard abs(lhs - rhs) < 0.5 else { return false }
        default:
            return false
        }

        switch (position, other.position) {
        case (nil, nil):
            return true
        case let (lhs?, rhs?):
            if state == .playing,
               let lhsAt = positionCapturedAt,
               let rhsAt = other.positionCapturedAt {
                let ref = max(lhsAt, rhsAt)
                let projectedLHS = lhs + max(0, ref.timeIntervalSince(lhsAt))
                let projectedRHS = rhs + max(0, ref.timeIntervalSince(rhsAt))
                return abs(projectedLHS - projectedRHS) < 0.35
            }
            return abs(lhs - rhs) < 0.35
        default:
            return false
        }
    }
}

public enum MediaTransportCommand: String, Codable, Sendable, Equatable {
    case playPause
    case nextTrack
    case previousTrack
    case refresh
}

/// Protocol seam enabling 100% deterministic unit tests without launching players or hitting Apple Events.
public protocol MediaControlProviding: Sendable {
    func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async
    func stopObserving() async
    func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationPermissionState
    func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot
    func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot
    func seek(toFraction fraction: Double, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot
    func setPlaybackMode(_ mode: JadeMediaPlaybackMode, preferredPlayer: MediaPlayerTarget?) async
    func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async
}

public extension MediaControlProviding {
    func seek(toFraction _: Double, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        await currentSnapshot(preferredPlayer: preferredPlayer)
    }

    func setPlaybackMode(_ mode: JadeMediaPlaybackMode, preferredPlayer: MediaPlayerTarget?) async {}
}

/// Production universal audio & media provider powered by:
/// 1. Isolated direct-distribution MediaRemote bridge (`ADR-032`, zero TCC, on-demand event-driven, 0% idle CPU/RAM)
/// 2. Public `DistributedNotificationCenter` (`Apple Music`, `Spotify`)
/// 3. Public macOS 14.2+/26 `CoreAudioProcessMonitor` (ALL audio-outputting macOS apps, zero polling)
/// 4. Public `NSAppleScript` + passive `AEDeterminePermissionToAutomateTarget(askUserIfNeeded: false)`
/// 5. Local offline lyrics (`.lrc` / embedded / caches), local artwork thumbnailing, and universal media keys.
public actor SystemMediaControlProvider: MediaControlProviding {
    static let scriptablePlayers: [MediaPlayerTarget] = [
        .appleMusic, .spotify, .vlc, .vox, .swinsian, .appleTV
    ]

    static let knownBrowserBundleIDs: Set<String> = [
        "com.citrolabs.ego.lite",
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi",
        "com.kagi.kagimacOS"
    ]

    public static func isKnownBrowserBundleID(_ bundleID: String) -> Bool {
        knownBrowserBundleIDs.contains(bundleID)
    }

    let coreAudioMonitor = CoreAudioProcessMonitor()
    let mediaRemoteBridge: any MediaRemoteBridgeServing
    let runningBundleChecker: @Sendable (String) -> Bool
    let customActiveCoreSourcesProvider: (@Sendable () -> [CoreAudioActiveSource])?
    let scriptQueue = DispatchQueue(label: "com.primordialweave.weavepivot.media.applescript", qos: .utility)
    let scriptTimeoutSeconds: TimeInterval = 2.0
    var observerTokens: [NSObjectProtocol] = []
    var workspaceObserverTokens: [NSObjectProtocol] = []
    var cachedSnapshot: MediaPlaybackSnapshot = .idle
    var lastActiveBundleID: String?
    var lastActiveAppPath: String?
    var changeHandler: (@Sendable (MediaPlaybackSnapshot) -> Void)?
    var artworkCache: [String: MediaArtworkProcessor.ProcessedArtwork] = [:]
    var lyricsCache: [String: [JadeMediaDeckLyricEntry]] = [:]
    var attemptedLocalMetadataKeys: Set<String> = []
    var axSettleTask: Task<Void, Never>?
    var silenceVerifyTask: Task<Void, Never>?
    var fallbackClockTrackKey: String?
    var fallbackClockBaseSeconds: Double = 0
    var fallbackClockAnchorDate: Date?
    var fallbackClockWasPlaying: Bool = false
    var snapshotGeneration: UInt64 = 0

    public init(
        mediaRemoteBridge: any MediaRemoteBridgeServing = MediaRemoteBridgeClient(),
        runningBundleChecker: @escaping @Sendable (String) -> Bool = { SystemMediaControlProvider.isBundleRunning($0) },
        activeCoreSourcesProvider: (@Sendable () -> [CoreAudioActiveSource])? = nil
    ) {
        self.mediaRemoteBridge = mediaRemoteBridge
        self.runningBundleChecker = runningBundleChecker
        self.customActiveCoreSourcesProvider = activeCoreSourcesProvider
    }

    func resolvedActiveCoreSources() -> [CoreAudioActiveSource] {
        if let customActiveCoreSourcesProvider {
            return customActiveCoreSourcesProvider()
        }
        if coreAudioMonitor.isMonitoring {
            return coreAudioMonitor.currentConfirmedOutputSources()
        }
        return CoreAudioProcessMonitor.activeOutputSources().filter {
            CoreAudioProcessResolver.isDedicatedMediaPlayer(bundleID: $0.bundleID)
        }
    }

    func isTargetRunning(_ target: MediaPlayerTarget) -> Bool {
        guard !target.bundleIdentifier.isEmpty else { return false }
        return runningBundleChecker(target.bundleIdentifier)
    }

    isolated deinit {
        axSettleTask?.cancel()
        silenceVerifyTask?.cancel()
        coreAudioMonitor.stop()
        let center = DistributedNotificationCenter.default()
        for token in observerTokens {
            center.removeObserver(token)
        }
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceObserverTokens {
            workspaceCenter.removeObserver(token)
        }
    }

    public static func isBundleRunning(_ bundleID: String) -> Bool {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: trimmed).isEmpty {
            return true
        }
        let normalized = CoreAudioProcessResolver.normalizedBundleID(trimmed)
        if normalized != trimmed,
           !NSRunningApplication.runningApplications(withBundleIdentifier: normalized).isEmpty {
            return true
        }
        return false
    }

    public static func isRunning(_ target: MediaPlayerTarget) -> Bool {
        guard !target.bundleIdentifier.isEmpty else { return false }
        return !NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleIdentifier).isEmpty
    }

    public static func appPath(forBundleID bundleID: String) -> String? {
        guard !bundleID.isEmpty else { return nil }
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let url = running.bundleURL {
            return url.path
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path
    }

    /// Result of an explicit user-triggered Automation permission request.
    public enum AutomationRequestOutcome: Equatable, Sendable {
        case granted
        case denied
        case noSupportedPlayerRunning
    }

    /// Passive Automation check (`askUserIfNeeded: false`) — never prompts on launch or passive status checks.
    public static func passivePermissionState(for target: MediaPlayerTarget) -> MediaAutomationPermissionState {
        guard target.supportsAppleScript else { return .authorized }
        guard isRunning(target) else { return .playerNotRunning }
        return determinePermissionState(bundleIdentifier: target.bundleIdentifier, askUserIfNeeded: false)
    }

    /// Passive aggregate Automation permission across AppleScript-controlled players (zero OS prompt).
    public static func passiveOverallPermissionState() -> PermissionState {
        var sawDenied = false
        for target in MediaPlayerTarget.allCases where target.supportsAppleScript {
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

    /// Explicit user-triggered Automation permission request (`askUserIfNeeded: true`).
    /// Must only be called from an explicit user action off the main thread; never call passively.
    public static func requestAutomationPermissionForRunningPlayer() -> AutomationRequestOutcome {
        let runningTargets = MediaPlayerTarget.allCases.filter { $0.supportsAppleScript && isRunning($0) }
        guard !runningTargets.isEmpty else {
            return .noSupportedPlayerRunning
        }

        var sawDenied = false
        for target in runningTargets {
            switch determinePermissionState(bundleIdentifier: target.bundleIdentifier, askUserIfNeeded: false) {
            case .authorized:
                return .granted
            case .denied:
                sawDenied = true
            case .notDetermined:
                switch determinePermissionState(bundleIdentifier: target.bundleIdentifier, askUserIfNeeded: true) {
                case .authorized:
                    return .granted
                case .denied:
                    sawDenied = true
                case .notDetermined, .playerNotRunning:
                    continue
                }
            case .playerNotRunning:
                continue
            }
        }
        return sawDenied ? .denied : .noSupportedPlayerRunning
    }

    static func passivePermissionState(bundleIdentifier: String) -> MediaAutomationPermissionState {
        determinePermissionState(bundleIdentifier: bundleIdentifier, askUserIfNeeded: false)
    }

    static func determinePermissionState(
        bundleIdentifier: String,
        askUserIfNeeded: Bool
    ) -> MediaAutomationPermissionState {
        guard !bundleIdentifier.isEmpty else { return .playerNotRunning }
        var targetDesc = AEDesc()
        guard let cString = bundleIdentifier.cString(using: .utf8) else { return .notDetermined }
        let createStatus = AECreateDesc(
            DescType(typeApplicationBundleID),
            cString,
            max(0, cString.count - 1),
            &targetDesc
        )
        guard createStatus == noErr else { return .notDetermined }
        defer { AEDisposeDesc(&targetDesc) }

        let status = AEDeterminePermissionToAutomateTarget(
            &targetDesc,
            AEEventClass(typeWildCard),
            AEEventID(typeWildCard),
            askUserIfNeeded
        )
        switch status {
        case noErr:
            return .authorized
        case OSStatus(errAEEventNotPermitted):
            return .denied
        case OSStatus(errAEEventWouldRequireUserConsent):
            return .notDetermined
        case OSStatus(procNotFound):
            return .playerNotRunning
        default:
            return .notDetermined
        }
    }

    public func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {
        changeHandler = onChange
        await mediaRemoteBridge.setSnapshotHandler { [weak self] mrSnapshot in
            Task {
                await self?.handleMediaRemoteSnapshot(mrSnapshot)
            }
        }
        guard observerTokens.isEmpty else { return }
        let center = DistributedNotificationCenter.default()

        for target in [MediaPlayerTarget.appleMusic, .spotify] {
            guard let name = target.distributedNotificationName else { continue }
            let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
                let parsed = Self.parseNotification(notification, target: target)
                Task {
                    await self?.handleNotificationSnapshot(parsed, target: target)
                }
            }
            observerTokens.append(token)
        }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let terminateToken = workspaceCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            let terminatedApp = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = terminatedApp?.bundleIdentifier ?? ""
            guard !bundleID.isEmpty else { return }
            Task {
                await self?.handleApplicationTerminated(bundleIdentifier: bundleID)
            }
        }
        workspaceObserverTokens.append(terminateToken)

        coreAudioMonitor.start { [weak self] sources in
            Task {
                await self?.handleCoreAudioSourcesChanged(sources)
            }
        }

        // Only wake the MediaRemote stream on startup if a confirmed media source is ALREADY actively playing
        // (keeps idle memory & CPU strictly at 0 when no player is playing, and ignores startup alert chimes).
        if !resolvedActiveCoreSources().isEmpty {
            _ = await mediaRemoteBridge.ensureActive()
        }
    }

    public func stopObserving() async {
        axSettleTask?.cancel()
        axSettleTask = nil
        silenceVerifyTask?.cancel()
        silenceVerifyTask = nil
        coreAudioMonitor.stop()
        await mediaRemoteBridge.setSnapshotHandler(nil)
        await mediaRemoteBridge.stop()
        let center = DistributedNotificationCenter.default()
        for token in observerTokens {
            center.removeObserver(token)
        }
        observerTokens.removeAll()
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceObserverTokens {
            workspaceCenter.removeObserver(token)
        }
        workspaceObserverTokens.removeAll()
        changeHandler = nil
    }

    public func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationPermissionState {
        if let preferredPlayer, preferredPlayer != .systemAudio {
            return Self.passivePermissionState(for: preferredPlayer)
        }
        if !resolvedActiveCoreSources().isEmpty {
            return .authorized
        }
        for target in Self.scriptablePlayers where Self.isRunning(target) {
            return Self.passivePermissionState(for: target)
        }
        return .playerNotRunning
    }

    public func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        let activeCoreSources = resolvedActiveCoreSources()
        if !activeCoreSources.isEmpty {
            await mediaRemoteBridge.cancelIdleTeardown()
        }
        let rawMR = await mediaRemoteBridge.latestSnapshot(requestIfCold: !activeCoreSources.isEmpty)
        let mrSnapshot: MediaRemoteBridgeSnapshot?
        if let rawMR, isMediaRemoteSnapshotAlive(rawMR, activeCoreSources: activeCoreSources) {
            mrSnapshot = rawMR
        } else {
            if let rawMR, !rawMR.bundleIdentifier.isEmpty {
                await mediaRemoteBridge.invalidateCachedSnapshot(forBundleIdentifier: rawMR.bundleIdentifier)
            }
            mrSnapshot = nil
        }

        // 1. Honor explicit user-pinned preferred player first when running.
        if let preferred = preferredPlayer, preferred != .systemAudio {
            if let mr = mrSnapshot,
               mr.hasUsableTrackMetadata,
               !preferred.bundleIdentifier.isEmpty,
               mr.bundleIdentifier == preferred.bundleIdentifier {
                let isCoreAudioActive = isBundleActiveInCoreAudio(mr.bundleIdentifier, activeCoreSources: activeCoreSources)
                let built = await buildSnapshot(fromMediaRemote: mr, overridePlaying: isCoreAudioActive)
                return storeAndReturn(built)
            }
            if let snap = await querySpecificPlayer(preferred, activeCoreSources: activeCoreSources) {
                return storeAndReturn(snap)
            }
        }

        // 2. Primary universal NowPlaying source (`ADR-032`): zero-TCC MediaRemote bridge gives exact
        //    title, artist, album, native artwork, exact duration, live elapsed clock, and seek across
        //    NetEase Cloud Music, QQ Music, Apple Music, Spotify, browsers (`ego lite`/Chrome/Safari), IINA, etc.
        //    When the same bundle is actively outputting audio in CoreAudio (e.g. NetEase briefly reporting
        //    `playbackRate == 0` during track transitions/buffering), keep its rich metadata as `.playing`
        //    instead of downgrading to Step 4's bare CoreAudio app-name fallback.
        if let mr = mrSnapshot, mr.hasUsableTrackMetadata {
            let isCoreAudioActive = isBundleActiveInCoreAudio(mr.bundleIdentifier, activeCoreSources: activeCoreSources)
            if mr.isPlaying || isCoreAudioActive {
                let built = await buildSnapshot(fromMediaRemote: mr, overridePlaying: isCoreAudioActive)
                return storeAndReturn(built)
            }
        }

        // 3. Public AppleScript fallback for scriptable players currently PLAYING (when bridge is unavailable/blocked).
        var firstPausedRich: MediaPlaybackSnapshot?
        for target in Self.scriptablePlayers where isTargetRunning(target) {
            let perm = Self.passivePermissionState(for: target)
            guard perm == .authorized else { continue }
            if let queried = await queryScriptablePlayer(target) {
                if queried.isPlaying {
                    return storeAndReturn(queried)
                }
                if firstPausedRich == nil && !queried.trackTitle.isEmpty {
                    firstPausedRich = queried
                }
            }
        }

        // 4. Universal CoreAudio active output sources (public fallback when bridge is unavailable or app does not publish NowPlaying).
        for source in activeCoreSources {
            if let snap = await buildSnapshot(forCoreAudioSource: source) {
                return storeAndReturn(snap)
            }
        }

        // 5. Paused MediaRemote snapshot so user still sees the track/artwork and can resume with one click.
        if let mr = mrSnapshot, mr.hasUsableTrackMetadata {
            let built = await buildSnapshot(fromMediaRemote: mr)
            return storeAndReturn(built)
        }

        // 6. Preserve last playing notification snapshot ONLY for scriptable players (Apple Music / Spotify)
        // whose state is pushed via DistributedNotificationCenter; CoreAudio-tracked apps stop playing when
        // `activeCoreSources` no longer includes them.
        if cachedSnapshot.isPlaying,
           cachedSnapshot.player?.supportsAppleScript == true,
           let bid = cachedSnapshot.sourceBundleID,
           runningBundleChecker(bid) {
            return cachedSnapshot
        }

        // 7. Fallback to a paused rich music player so user can resume with one click.
        if let paused = firstPausedRich {
            return storeAndReturn(paused)
        }

        // 8. Fallback to paused NetEase / QQ Music if running with local history.
        for localTarget in [MediaPlayerTarget.neteaseMusic, .qqMusic] where isTargetRunning(localTarget) {
            if let snap = await querySpecificPlayer(localTarget, activeCoreSources: activeCoreSources) {
                return storeAndReturn(snap)
            }
        }

        // 9. Surface passive automation prompt ONLY when Apple Music / Spotify is running and unauthorized
        // AND no universal CoreAudio / MediaRemote source is available.
        for target in [MediaPlayerTarget.appleMusic, .spotify] where isTargetRunning(target) {
            let perm = Self.passivePermissionState(for: target)
            if perm != .authorized {
                return storeAndReturn(MediaPlaybackSnapshot(
                    player: target,
                    state: .idle,
                    automationState: perm,
                    sourceBundleID: target.bundleIdentifier,
                    sourceAppName: target.displayName,
                    sourceAppPath: Self.appPath(forBundleID: target.bundleIdentifier)
                ))
            }
        }

        return storeAndReturn(.idle)
    }

    public func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        if command == .refresh {
            _ = await mediaRemoteBridge.sendTransport(.refresh)
            try? await Task.sleep(for: .milliseconds(90))
            return await currentSnapshot(preferredPlayer: preferredPlayer)
        }

        let current = await currentSnapshot(preferredPlayer: preferredPlayer)

        // Direct AppleScript transport for explicitly authorized scriptable music players (targeted per-app control).
        if let target = current.player,
           target.supportsAppleScript,
           Self.isRunning(target),
           Self.passivePermissionState(for: target) == .authorized {
            let scriptSource = Self.transportScript(for: target, command: command)
            _ = await runAppleScript(scriptSource)
            try? await Task.sleep(for: .milliseconds(90))
            return await currentSnapshot(preferredPlayer: preferredPlayer)
        }

        // Primary universal transport via isolated MediaRemote bridge (`MRMediaRemoteSendCommand`, zero TCC).
        if await mediaRemoteBridge.sendTransport(command) {
            try? await Task.sleep(for: .milliseconds(160))
            return await currentSnapshot(preferredPlayer: preferredPlayer)
        }

        // Universal public HID media key fallback when bridge is unavailable.
        let mediaKey: UniversalMediaKeyPoster.Key = switch command {
        case .playPause: .playPause
        case .nextTrack: .next
        case .previousTrack: .previous
        case .refresh: .playPause
        }
        UniversalMediaKeyPoster.post(mediaKey)
        try? await Task.sleep(for: .milliseconds(260))
        return await currentSnapshot(preferredPlayer: preferredPlayer)
    }

    public func seek(toFraction fraction: Double, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        let clamped = max(0, min(1, fraction))
        let current = await currentSnapshot(preferredPlayer: preferredPlayer)
        guard let duration = current.duration, duration > 0 else {
            return current
        }

        let targetSeconds = duration * clamped
        if let target = current.player,
           target.supportsAppleScriptSeek,
           Self.isRunning(target),
           Self.passivePermissionState(for: target) == .authorized {
            let script = Self.seekScript(for: target, seconds: targetSeconds)
            _ = await runAppleScript(script)
            try? await Task.sleep(for: .milliseconds(80))
            return await currentSnapshot(preferredPlayer: preferredPlayer)
        }

        if await mediaRemoteBridge.seek(toSeconds: targetSeconds) {
            try? await Task.sleep(for: .milliseconds(140))
            return await currentSnapshot(preferredPlayer: preferredPlayer)
        }

        return current
    }

    public func setPlaybackMode(_ mode: JadeMediaPlaybackMode, preferredPlayer: MediaPlayerTarget?) async {
        let current = await currentSnapshot(preferredPlayer: preferredPlayer)
        if let target = current.player ?? preferredPlayer,
           target.supportsAppleScript,
           isTargetRunning(target),
           Self.passivePermissionState(for: target) == .authorized,
           let script = Self.playbackModeScript(for: target, mode: mode) {
            if await runAppleScript(script) != nil {
                return
            }
        }
        // Public Accessibility (AXMenuBar) silent background menu trigger:
        // works for NetEase Cloud Music (`com.netease.163music`), QQ Music (`com.tencent.QQMusicMac`),
        // VLC, and scriptable players without Automation TCC.
        let candidateBundleID = current.sourceBundleID
            ?? (current.player ?? preferredPlayer)?.bundleIdentifier
            ?? lastActiveBundleID
        if let bundleID = candidateBundleID,
           !bundleID.isEmpty,
           let pid = Self.runningProcessIdentifier(forBundleID: bundleID) {
            let appliedViaAX = await Self.executeOffCooperativePool(
                on: scriptQueue,
                timeoutSeconds: 1.5,
                fallback: false
            ) {
                PlayerAccessibilityPlaybackModeController.setPlaybackMode(mode, pid: pid)
            }
            if appliedViaAX {
                return
            }
        }
        // Fallback for web browsers and MPRemoteCommandCenter-only players via the isolated MediaRemote bridge.
        _ = await mediaRemoteBridge.setPlaybackMode(mode)
    }

    static func runningProcessIdentifier(forBundleID bundleID: String) -> pid_t? {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: trimmed).first {
            return app.processIdentifier
        }
        let normalized = CoreAudioProcessResolver.normalizedBundleID(trimmed)
        if normalized != trimmed,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: normalized).first {
            return app.processIdentifier
        }
        return nil
    }

    static func playbackModeScript(for target: MediaPlayerTarget, mode: JadeMediaPlaybackMode) -> String? {
        let shuffleBool = mode == .shuffle ? "true" : "false"
        switch target {
        case .appleMusic:
            let repeatWord: String = switch mode {
            case .shuffle, .repeatAll: "all"
            case .sequential: "off"
            case .repeatOne: "one"
            }
            return """
            tell application id "com.apple.Music"
                set shuffle enabled to \(shuffleBool)
                set song repeat to \(repeatWord)
            end tell
            """
        case .spotify:
            let repeatBool = (mode == .repeatAll || mode == .repeatOne) ? "true" : "false"
            return """
            tell application id "com.spotify.client"
                set shuffling to \(shuffleBool)
                set repeating to \(repeatBool)
            end tell
            """
        case .swinsian:
            let repeatWord: String = switch mode {
            case .shuffle, .repeatAll: "all"
            case .sequential: "none"
            case .repeatOne: "one"
            }
            return """
            tell application id "com.swinsian.Swinsian"
                try
                    set shuffle to \(shuffleBool)
                end try
                try
                    set repeat mode to \(repeatWord)
                end try
            end tell
            """
        case .vox:
            let repeatInt: Int = switch mode {
            case .shuffle, .repeatAll: 2
            case .sequential: 0
            case .repeatOne: 1
            }
            return """
            tell application id "com.coppertino.Vox"
                try
                    set shuffle to \(shuffleBool)
                end try
                try
                    set repeat state to \(repeatInt)
                end try
            end tell
            """
        case .vlc, .appleTV, .neteaseMusic, .qqMusic, .systemAudio:
            return nil
        }
    }

    static func parsePlaybackModeToken(_ token: String?) -> JadeMediaPlaybackMode? {
        guard let token else { return nil }
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pieces = trimmed.components(separatedBy: "|")
        guard pieces.count >= 2 else { return nil }
        let shuffleRaw = pieces[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let repeatRaw = pieces[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isShuffling = (shuffleRaw == "true" || shuffleRaw == "1" || shuffleRaw == "yes")
        if isShuffling {
            return .shuffle
        }
        switch repeatRaw {
        case "one", "1":
            return .repeatOne
        case "all", "true", "2":
            return .repeatAll
        case "off", "none", "false", "0":
            return .sequential
        default:
            return nil
        }
    }

    public func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {
        let bundleID: String
        if let preferredPlayer, !preferredPlayer.bundleIdentifier.isEmpty {
            bundleID = preferredPlayer.bundleIdentifier
        } else if let activeBid = cachedSnapshot.sourceBundleID ?? lastActiveBundleID, !activeBid.isEmpty {
            bundleID = activeBid
        } else {
            bundleID = MediaPlayerTarget.appleMusic.bundleIdentifier
        }

        let capturedAppPath = cachedSnapshot.sourceAppPath ?? lastActiveAppPath
        await MainActor.run {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
            let appURL = running?.bundleURL
                ?? capturedAppPath.map { URL(fileURLWithPath: $0) }
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            if let appURL {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                config.hidesOthers = false
                NSWorkspace.shared.openApplication(at: appURL, configuration: config, completionHandler: nil)
                return
            }
            if let running {
                running.unhide()
                running.activate()
            }
        }
    }

    // MARK: - Event Handlers

    func handleNotificationSnapshot(_ base: MediaPlaybackSnapshot, target: MediaPlayerTarget) async {
        var enriched = base
        if target.supportsAppleScript && Self.passivePermissionState(for: target) == .authorized {
            if let detailed = await queryScriptablePlayer(target) {
                enriched = detailed
            }
        }
        let stored = storeAndReturn(enriched)
        changeHandler?(stored)
    }

    func handleCoreAudioSourcesChanged(_ sources: [CoreAudioActiveSource]) async {
        if !sources.isEmpty {
            silenceVerifyTask?.cancel()
            silenceVerifyTask = nil
            await mediaRemoteBridge.cancelIdleTeardown()
            _ = await mediaRemoteBridge.ensureActive()
        } else {
            await mediaRemoteBridge.scheduleIdleTeardown(afterSeconds: 15.0)
        }

        let previous = cachedSnapshot
        let updated = await currentSnapshot(preferredPlayer: nil)
        if !updated.isSemanticallyEquivalent(to: previous) {
            changeHandler?(updated)
        }

        // If CoreAudio reports zero active output processes while playback still looks `.playing`
        // (for instance when a player quits or closes a media tab without emitting a MediaRemote stop event),
        // schedule a single bounded refresh to clear stale state without causing false flickers on track switches.
        if sources.isEmpty && updated.isPlaying {
            silenceVerifyTask?.cancel()
            silenceVerifyTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                await self.verifySilenceAfterCoreAudioDrop()
            }
        }

        // Chromium/CEF players (NetEase Cloud Music 3.x, Chrome, ego lite) lazily build their AXWebArea
        // ~200-500ms after `AXManualAccessibility = true` is first enabled. Run a single bounded re-read
        // when playback just started without track metadata (public fallback path when bridge is unavailable).
        axSettleTask?.cancel()
        axSettleTask = nil
        if updated.isPlaying,
           !sources.isEmpty,
           (updated.trackTitle == updated.effectiveSourceName || updated.duration == nil) {
            axSettleTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled, let self else { return }
                await self.performSecondaryMetadataSettle()
            }
        }
    }

    func isBundleActiveInCoreAudio(
        _ bundleID: String,
        activeCoreSources: [CoreAudioActiveSource]
    ) -> Bool {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let normalized = CoreAudioProcessResolver.normalizedBundleID(trimmed)
        return activeCoreSources.contains {
            $0.bundleID == trimmed || CoreAudioProcessResolver.normalizedBundleID($0.bundleID) == normalized
        }
    }

    func isMediaRemoteSnapshotAlive(
        _ mr: MediaRemoteBridgeSnapshot,
        activeCoreSources: [CoreAudioActiveSource]
    ) -> Bool {
        let bid = mr.bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bid.isEmpty else {
            return !mr.isPlaying || !activeCoreSources.isEmpty
        }
        if runningBundleChecker(bid) {
            return true
        }
        return isBundleActiveInCoreAudio(bid, activeCoreSources: activeCoreSources)
    }

    public func handleApplicationTerminated(bundleIdentifier: String) async {
        let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let normalized = CoreAudioProcessResolver.normalizedBundleID(trimmed)
        let matchesCached = [cachedSnapshot.sourceBundleID, lastActiveBundleID, cachedSnapshot.player?.bundleIdentifier]
            .compactMap { $0 }
            .contains { candidate in
                !candidate.isEmpty && (
                    candidate == trimmed
                    || CoreAudioProcessResolver.normalizedBundleID(candidate) == normalized
                )
            }
        await mediaRemoteBridge.invalidateCachedSnapshot(forBundleIdentifier: trimmed)
        guard matchesCached || cachedSnapshot.isPlaying else { return }

        if matchesCached {
            await mediaRemoteBridge.requestSnapshotRefresh()
        }

        axSettleTask?.cancel()
        axSettleTask = nil
        silenceVerifyTask?.cancel()
        silenceVerifyTask = nil

        let previous = cachedSnapshot
        if matchesCached {
            snapshotGeneration &+= 1
            cachedSnapshot = .idle
        }
        let refreshed = await currentSnapshot(preferredPlayer: nil)
        if !refreshed.isPlaying && resolvedActiveCoreSources().isEmpty {
            await mediaRemoteBridge.scheduleIdleTeardown(afterSeconds: 15.0)
        }
        if !refreshed.isSemanticallyEquivalent(to: previous) {
            changeHandler?(refreshed)
        }
    }

    func verifySilenceAfterCoreAudioDrop() async {
        silenceVerifyTask = nil
        guard resolvedActiveCoreSources().isEmpty else { return }
        await mediaRemoteBridge.requestSnapshotRefresh()
        try? await Task.sleep(for: .milliseconds(160))
        guard !Task.isCancelled, resolvedActiveCoreSources().isEmpty else { return }
        let previous = cachedSnapshot
        let refreshed = await currentSnapshot(preferredPlayer: nil)
        if !refreshed.isSemanticallyEquivalent(to: previous) {
            changeHandler?(refreshed)
        }
    }

    func handleMediaRemoteSnapshot(_ mrSnapshot: MediaRemoteBridgeSnapshot) async {
        let activeCoreSources = resolvedActiveCoreSources()
        let isCoreAudioActive = isBundleActiveInCoreAudio(
            mrSnapshot.bundleIdentifier,
            activeCoreSources: activeCoreSources
        )
        if (mrSnapshot.isPlaying || isCoreAudioActive)
            && mrSnapshot.hasUsableTrackMetadata
            && isMediaRemoteSnapshotAlive(mrSnapshot, activeCoreSources: activeCoreSources) {
            silenceVerifyTask?.cancel()
            silenceVerifyTask = nil
            await mediaRemoteBridge.cancelIdleTeardown()
        } else if activeCoreSources.isEmpty {
            await mediaRemoteBridge.scheduleIdleTeardown(afterSeconds: 15.0)
        }

        if mrSnapshot.hasUsableTrackMetadata && isMediaRemoteSnapshotAlive(mrSnapshot, activeCoreSources: activeCoreSources) {
            let entryGeneration = snapshotGeneration
            let built = await buildSnapshot(fromMediaRemote: mrSnapshot, overridePlaying: isCoreAudioActive)
            // Discard stale snapshot if an application termination or newer state transition raced
            // while `buildSnapshot` suspended across actor hops.
            guard snapshotGeneration == entryGeneration,
                  isMediaRemoteSnapshotAlive(mrSnapshot, activeCoreSources: resolvedActiveCoreSources()) else {
                return
            }
            let previous = cachedSnapshot
            let stored = storeAndReturn(built)
            if !stored.isSemanticallyEquivalent(to: previous) {
                changeHandler?(stored)
            }
        } else {
            // Do not immediately downgrade a playing track with rich metadata into a bare CoreAudio app-name
            // fallback ("网易云音乐" / "0:00") during brief empty MediaRemote gaps while the same app still outputs audio.
            if cachedSnapshot.isPlaying,
               !cachedSnapshot.trackTitle.isEmpty,
               cachedSnapshot.trackTitle != cachedSnapshot.effectiveSourceName,
               let cachedBID = cachedSnapshot.sourceBundleID,
               isBundleActiveInCoreAudio(cachedBID, activeCoreSources: activeCoreSources) {
                return
            }

            let previous = cachedSnapshot
            if let bid = mrSnapshot.bundleIdentifier.isEmpty ? nil : mrSnapshot.bundleIdentifier {
                await mediaRemoteBridge.invalidateCachedSnapshot(forBundleIdentifier: bid)
            }
            let refreshed = await currentSnapshot(preferredPlayer: nil)
            if !refreshed.isSemanticallyEquivalent(to: previous) {
                changeHandler?(refreshed)
            }
        }
    }

    func buildSnapshot(
        fromMediaRemote mr: MediaRemoteBridgeSnapshot,
        overridePlaying: Bool = false
    ) async -> MediaPlaybackSnapshot {
        let bundleID = mr.bundleIdentifier
        let mappedTarget = MediaPlayerTarget.from(bundleIdentifier: bundleID)
        let runningApp = bundleID.isEmpty
            ? nil
            : NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        let resolvedAppName: String = {
            if !mr.appName.isEmpty { return mr.appName }
            if let mappedTarget { return mappedTarget.displayName }
            if let localized = runningApp?.localizedName, !localized.isEmpty { return localized }
            return ""
        }()
        let appPath = runningApp?.bundleURL?.path ?? Self.appPath(forBundleID: bundleID)
        let effectivePlaying = mr.isPlaying || overridePlaying
        let state: MediaPlaybackState = effectivePlaying ? .playing : (mr.hasUsableTrackMetadata ? .paused : .idle)
        let title = mr.title
        let artist = mr.artist
        let album = mr.album
        let trackKey = "\(bundleID)|\(title)|\(artist)"

        // Process & cache native MediaRemote artwork once per content hash (zero redundant JPEG decodes).
        var processedArt: MediaArtworkProcessor.ProcessedArtwork?
        if let hash = mr.artworkHash {
            let artKey = "mr|\(hash)"
            if let cached = artworkCache[artKey] {
                processedArt = cached
            } else if let b64 = mr.artworkBase64,
                      let rawData = Data(base64Encoded: b64),
                      let processed = MediaArtworkProcessor.process(rawData: rawData) {
                if artworkCache.count > 24 { artworkCache.removeAll() }
                artworkCache[artKey] = processed
                processedArt = processed
            }
        }

        // Local offline lyrics (`.lrc` / embedded tags) + local artwork fallback if MediaRemote omitted artwork.
        var localEmbeddedLyrics: String?
        if processedArt == nil && !title.isEmpty {
            if let localExtras = await cachedOrExtractedLocalMetadata(
                cacheKey: trackKey,
                localTrackPath: nil,
                title: title,
                artist: artist.isEmpty ? nil : artist
            ) {
                processedArt = localExtras.artwork
                localEmbeddedLyrics = localExtras.embeddedLyrics
            }
        }

        let lyrics = title.isEmpty
            ? []
            : cachedOrLoadedLyrics(
                embedded: localEmbeddedLyrics,
                title: title,
                artist: artist.isEmpty ? nil : artist,
                localTrackPath: nil,
                bundleID: bundleID.isEmpty ? nil : bundleID
            )

        let positionNow = Date()
        let livePosition = mr.liveElapsedSeconds(at: positionNow, assumingPlaying: overridePlaying)
        let timing = resolvePlaybackPosition(
            trackKey: trackKey,
            isPlaying: effectivePlaying,
            explicitPosition: livePosition,
            duration: mr.duration,
            now: positionNow
        )

        let defaultAccent: String? = switch mappedTarget {
        case .neteaseMusic: "#D4574F"
        case .qqMusic: "#31C27C"
        case .appleMusic: "#E85B6C"
        case .spotify: "#48C782"
        default: nil
        }

        let axReadPlaybackMode: JadeMediaPlaybackMode?
        if !bundleID.isEmpty,
           let target = mappedTarget,
           target == .neteaseMusic || target == .qqMusic || target == .vlc,
           let pid = Self.runningProcessIdentifier(forBundleID: bundleID) {
            axReadPlaybackMode = await PlayerAccessibilityPlaybackModeController.readPlaybackModeAsync(pid: pid)
        } else {
            axReadPlaybackMode = nil
        }

        return MediaPlaybackSnapshot(
            player: mappedTarget ?? .systemAudio,
            state: state,
            trackTitle: title,
            artist: artist,
            album: album,
            automationState: .authorized,
            sourceBundleID: bundleID.isEmpty ? nil : bundleID,
            sourceAppName: resolvedAppName.isEmpty ? nil : resolvedAppName,
            sourceAppPath: appPath,
            duration: mr.duration,
            position: timing.position,
            positionCapturedAt: timing.capturedAt,
            artworkBase64: processedArt?.base64JPEG,
            artworkDominantHex: processedArt?.ambientHex ?? defaultAccent,
            isAppIconFallback: processedArt == nil,
            lyrics: lyrics,
            supportsSeek: (mr.duration ?? 0) > 0,
            supportsTransport: true,
            playbackMode: axReadPlaybackMode
        )
    }

    func performSecondaryMetadataSettle() async {
        let previous = cachedSnapshot
        let refreshed = await currentSnapshot(preferredPlayer: nil)
        if !refreshed.isSemanticallyEquivalent(to: previous) {
            changeHandler?(refreshed)
        }
    }

    /// Monotonic elapsed playback clock for CoreAudio-tracked players whose UI does not expose live position.
    /// When the player exposes real elapsed time (via AX bottom bar or AppleScript), syncs directly to it.
    func resolvePlaybackPosition(
        trackKey: String,
        isPlaying: Bool,
        explicitPosition: Double?,
        duration: Double?,
        now: Date = Date()
    ) -> (position: Double?, capturedAt: Date?) {
        if let explicit = explicitPosition, explicit.isFinite, explicit >= 0 {
            let clamped = duration.map { min(explicit, $0) } ?? explicit
            fallbackClockTrackKey = trackKey
            fallbackClockBaseSeconds = clamped
            fallbackClockAnchorDate = now
            fallbackClockWasPlaying = isPlaying
            return (clamped, now)
        }

        guard !trackKey.isEmpty else {
            return (nil, nil)
        }

        if fallbackClockTrackKey != trackKey {
            fallbackClockTrackKey = trackKey
            fallbackClockBaseSeconds = 0
            fallbackClockAnchorDate = now
            fallbackClockWasPlaying = isPlaying
            return (0, now)
        }

        var currentSeconds = fallbackClockBaseSeconds
        if fallbackClockWasPlaying, let anchor = fallbackClockAnchorDate {
            currentSeconds += max(0, now.timeIntervalSince(anchor))
        }
        if let duration, duration > 0 {
            currentSeconds = min(currentSeconds, duration)
        }

        fallbackClockBaseSeconds = currentSeconds
        fallbackClockAnchorDate = now
        fallbackClockWasPlaying = isPlaying
        return (currentSeconds, now)
    }

    func storeAndReturn(_ snapshot: MediaPlaybackSnapshot) -> MediaPlaybackSnapshot {
        snapshotGeneration &+= 1
        cachedSnapshot = snapshot
        if let bid = snapshot.sourceBundleID, !bid.isEmpty {
            lastActiveBundleID = bid
        }
        if let path = snapshot.sourceAppPath, !path.isEmpty {
            lastActiveAppPath = path
        }
        return snapshot
    }
}
