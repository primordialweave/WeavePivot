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

    public init(
        isMistEnabled: @escaping @Sendable () -> Bool = { false },
        localize: @escaping @Sendable (String) -> String = { $0 },
        onPlaybackStateChanged: (@Sendable () -> Void)? = nil
    ) {
        self.isMistEnabled = isMistEnabled
        self.localize = localize
        self.onPlaybackStateChanged = onPlaybackStateChanged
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
    private static let scriptablePlayers: [MediaPlayerTarget] = [
        .appleMusic, .spotify, .vlc, .vox, .swinsian, .appleTV
    ]

    private static let knownBrowserBundleIDs: Set<String> = [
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

    private let coreAudioMonitor = CoreAudioProcessMonitor()
    private let mediaRemoteBridge: any MediaRemoteBridgeServing
    private let runningBundleChecker: @Sendable (String) -> Bool
    private let activeCoreSourcesProvider: @Sendable () -> [CoreAudioActiveSource]
    private let scriptQueue = DispatchQueue(label: "com.primordialweave.weavepivot.media.applescript", qos: .utility)
    private let scriptTimeoutSeconds: TimeInterval = 2.0
    private var observerTokens: [NSObjectProtocol] = []
    private var workspaceObserverTokens: [NSObjectProtocol] = []
    private var cachedSnapshot: MediaPlaybackSnapshot = .idle
    private var lastActiveBundleID: String?
    private var lastActiveAppPath: String?
    private var changeHandler: (@Sendable (MediaPlaybackSnapshot) -> Void)?
    private var artworkCache: [String: MediaArtworkProcessor.ProcessedArtwork] = [:]
    private var lyricsCache: [String: [JadeMediaDeckLyricEntry]] = [:]
    private var attemptedLocalMetadataKeys: Set<String> = []
    private var axSettleTask: Task<Void, Never>?
    private var silenceVerifyTask: Task<Void, Never>?
    private var fallbackClockTrackKey: String?
    private var fallbackClockBaseSeconds: Double = 0
    private var fallbackClockAnchorDate: Date?
    private var fallbackClockWasPlaying: Bool = false

    public init(
        mediaRemoteBridge: any MediaRemoteBridgeServing = MediaRemoteBridgeClient(),
        runningBundleChecker: @escaping @Sendable (String) -> Bool = { SystemMediaControlProvider.isBundleRunning($0) },
        activeCoreSourcesProvider: @escaping @Sendable () -> [CoreAudioActiveSource] = { CoreAudioProcessMonitor.activeOutputSources() }
    ) {
        self.mediaRemoteBridge = mediaRemoteBridge
        self.runningBundleChecker = runningBundleChecker
        self.activeCoreSourcesProvider = activeCoreSourcesProvider
    }

    private func isTargetRunning(_ target: MediaPlayerTarget) -> Bool {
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

    private static func passivePermissionState(bundleIdentifier: String) -> MediaAutomationPermissionState {
        determinePermissionState(bundleIdentifier: bundleIdentifier, askUserIfNeeded: false)
    }

    private static func determinePermissionState(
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

        // Only wake the MediaRemote stream on startup if audio is ALREADY actively playing
        // (keeps idle memory & CPU strictly at 0 when no player is playing).
        if !CoreAudioProcessMonitor.activeOutputSources().isEmpty {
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
        if !CoreAudioProcessMonitor.activeOutputSources().isEmpty {
            return .authorized
        }
        for target in Self.scriptablePlayers where Self.isRunning(target) {
            return Self.passivePermissionState(for: target)
        }
        return .playerNotRunning
    }

    public func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot {
        let activeCoreSources = activeCoreSourcesProvider()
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
                let built = await buildSnapshot(fromMediaRemote: mr)
                return storeAndReturn(built)
            }
            if let snap = await querySpecificPlayer(preferred, activeCoreSources: activeCoreSources) {
                return storeAndReturn(snap)
            }
        }

        // 2. Primary universal NowPlaying source (`ADR-032`): zero-TCC MediaRemote bridge gives exact
        //    title, artist, album, native artwork, exact duration, live elapsed clock, and seek across
        //    NetEase Cloud Music, QQ Music, Apple Music, Spotify, browsers (`ego lite`/Chrome/Safari), IINA, etc.
        if let mr = mrSnapshot, mr.hasUsableTrackMetadata, mr.isPlaying {
            let built = await buildSnapshot(fromMediaRemote: mr)
            return storeAndReturn(built)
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

    private static func runningProcessIdentifier(forBundleID bundleID: String) -> pid_t? {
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

    private func handleNotificationSnapshot(_ base: MediaPlaybackSnapshot, target: MediaPlayerTarget) async {
        var enriched = base
        if target.supportsAppleScript && Self.passivePermissionState(for: target) == .authorized {
            if let detailed = await queryScriptablePlayer(target) {
                enriched = detailed
            }
        }
        let stored = storeAndReturn(enriched)
        changeHandler?(stored)
    }

    private func handleCoreAudioSourcesChanged(_ sources: [CoreAudioActiveSource]) async {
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
        if updated != previous || !sources.isEmpty {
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

    private func isMediaRemoteSnapshotAlive(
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
        let normalized = CoreAudioProcessResolver.normalizedBundleID(bid)
        return activeCoreSources.contains {
            $0.bundleID == bid || CoreAudioProcessResolver.normalizedBundleID($0.bundleID) == normalized
        }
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

        axSettleTask?.cancel()
        axSettleTask = nil
        silenceVerifyTask?.cancel()
        silenceVerifyTask = nil

        let previous = cachedSnapshot
        if matchesCached {
            cachedSnapshot = .idle
        }
        let refreshed = await currentSnapshot(preferredPlayer: nil)
        if !refreshed.isPlaying && activeCoreSourcesProvider().isEmpty {
            await mediaRemoteBridge.scheduleIdleTeardown(afterSeconds: 15.0)
        }
        if refreshed != previous {
            changeHandler?(refreshed)
        }
    }

    private func verifySilenceAfterCoreAudioDrop() async {
        silenceVerifyTask = nil
        guard activeCoreSourcesProvider().isEmpty else { return }
        await mediaRemoteBridge.requestSnapshotRefresh()
        try? await Task.sleep(for: .milliseconds(160))
        guard !Task.isCancelled, activeCoreSourcesProvider().isEmpty else { return }
        let previous = cachedSnapshot
        let refreshed = await currentSnapshot(preferredPlayer: nil)
        if refreshed != previous {
            changeHandler?(refreshed)
        }
    }

    private func handleMediaRemoteSnapshot(_ mrSnapshot: MediaRemoteBridgeSnapshot) async {
        let activeCoreSources = activeCoreSourcesProvider()
        if mrSnapshot.isPlaying && isMediaRemoteSnapshotAlive(mrSnapshot, activeCoreSources: activeCoreSources) {
            silenceVerifyTask?.cancel()
            silenceVerifyTask = nil
            await mediaRemoteBridge.cancelIdleTeardown()
        } else if activeCoreSources.isEmpty {
            await mediaRemoteBridge.scheduleIdleTeardown(afterSeconds: 15.0)
        }

        if mrSnapshot.hasUsableTrackMetadata && isMediaRemoteSnapshotAlive(mrSnapshot, activeCoreSources: activeCoreSources) {
            let built = await buildSnapshot(fromMediaRemote: mrSnapshot)
            let previous = cachedSnapshot
            let stored = storeAndReturn(built)
            if stored != previous {
                changeHandler?(stored)
            }
        } else {
            let previous = cachedSnapshot
            if let bid = mrSnapshot.bundleIdentifier.isEmpty ? nil : mrSnapshot.bundleIdentifier {
                await mediaRemoteBridge.invalidateCachedSnapshot(forBundleIdentifier: bid)
            }
            let refreshed = await currentSnapshot(preferredPlayer: nil)
            if refreshed != previous {
                changeHandler?(refreshed)
            }
        }
    }

    private func buildSnapshot(fromMediaRemote mr: MediaRemoteBridgeSnapshot) async -> MediaPlaybackSnapshot {
        let now = Date()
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
        let state: MediaPlaybackState = mr.isPlaying ? .playing : (mr.hasUsableTrackMetadata ? .paused : .idle)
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

        let livePosition = mr.liveElapsedSeconds(at: now)
        let timing = resolvePlaybackPosition(
            trackKey: trackKey,
            isPlaying: mr.isPlaying,
            explicitPosition: livePosition,
            duration: mr.duration
        )

        let defaultAccent: String? = switch mappedTarget {
        case .neteaseMusic: "#D4574F"
        case .qqMusic: "#31C27C"
        case .appleMusic: "#E85B6C"
        case .spotify: "#48C782"
        default: nil
        }

        let axReadPlaybackMode: JadeMediaPlaybackMode? = {
            guard !bundleID.isEmpty,
                  let target = mappedTarget,
                  target == .neteaseMusic || target == .qqMusic || target == .vlc,
                  let pid = Self.runningProcessIdentifier(forBundleID: bundleID) else {
                return nil
            }
            return PlayerAccessibilityPlaybackModeController.readPlaybackMode(pid: pid)
        }()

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

    private func performSecondaryMetadataSettle() async {
        let previous = cachedSnapshot
        let refreshed = await currentSnapshot(preferredPlayer: nil)
        if refreshed != previous {
            changeHandler?(refreshed)
        }
    }

    /// Monotonic elapsed playback clock for CoreAudio-tracked players whose UI does not expose live position.
    /// When the player exposes real elapsed time (via AX bottom bar or AppleScript), syncs directly to it.
    private func resolvePlaybackPosition(
        trackKey: String,
        isPlaying: Bool,
        explicitPosition: Double?,
        duration: Double?
    ) -> (position: Double?, capturedAt: Date?) {
        let now = Date()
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

    private func storeAndReturn(_ snapshot: MediaPlaybackSnapshot) -> MediaPlaybackSnapshot {
        cachedSnapshot = snapshot
        if let bid = snapshot.sourceBundleID, !bid.isEmpty {
            lastActiveBundleID = bid
        }
        if let path = snapshot.sourceAppPath, !path.isEmpty {
            lastActiveAppPath = path
        }
        return snapshot
    }

    // MARK: - Multi-Player & Universal Audio Adapters

    private func querySpecificPlayer(
        _ target: MediaPlayerTarget,
        activeCoreSources: [CoreAudioActiveSource]
    ) async -> MediaPlaybackSnapshot? {
        if target.supportsAppleScript {
            guard Self.isRunning(target) else { return nil }
            let perm = Self.passivePermissionState(for: target)
            guard perm == .authorized else {
                return MediaPlaybackSnapshot(
                    player: target,
                    state: .idle,
                    automationState: perm,
                    sourceBundleID: target.bundleIdentifier,
                    sourceAppName: target.displayName,
                    sourceAppPath: Self.appPath(forBundleID: target.bundleIdentifier)
                )
            }
            return await queryScriptablePlayer(target)
        }

        if let active = activeCoreSources.first(where: { $0.bundleID == target.bundleIdentifier }) {
            return await buildSnapshot(forCoreAudioSource: active)
        }

        guard Self.isRunning(target) else { return nil }
        let appPath = Self.appPath(forBundleID: target.bundleIdentifier)
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleIdentifier).first
        let synthetic = CoreAudioActiveSource(
            pid: running?.processIdentifier ?? 0,
            bundleID: target.bundleIdentifier,
            appName: running?.localizedName ?? target.displayName,
            appPath: appPath,
            isOutputRunning: false
        )
        return await buildSnapshot(forCoreAudioSource: synthetic)
    }

    private func buildSnapshot(forCoreAudioSource source: CoreAudioActiveSource) async -> MediaPlaybackSnapshot? {
        let mappedTarget = MediaPlayerTarget.from(bundleIdentifier: source.bundleID)
        let state: MediaPlaybackState = source.isOutputRunning ? .playing : .paused

        // 1. If it's a scriptable player with Automation permission, prefer its rich metadata + artwork + seek!
        if let mappedTarget, mappedTarget.supportsAppleScript,
           Self.passivePermissionState(for: mappedTarget) == .authorized,
           let rich = await queryScriptablePlayer(mappedTarget) {
            return rich
        }

        // 2. NetEase Cloud Music (`com.netease.163music`): passive AX player bar (title + artist + live time)
        //    -> local read-only SQLite -> offline local audio artwork/lyrics & `.lrc`.
        if source.bundleID == MediaPlayerTarget.neteaseMusic.bundleIdentifier {
            var resolvedTitle = ""
            var resolvedArtist = ""
            var resolvedAlbum = ""
            var resolvedDuration: Double?
            var resolvedElapsed: Double?

            if let axMeta = PlayerAccessibilityMetadataReader.readMetadata(
                pid: source.pid,
                bundleID: source.bundleID,
                fallbackAppName: source.appName
            ) {
                if let t = axMeta.title, !t.isEmpty { resolvedTitle = t }
                if let a = axMeta.artist, !a.isEmpty { resolvedArtist = a }
                resolvedElapsed = axMeta.elapsedSeconds
                resolvedDuration = axMeta.durationSeconds
            }

            if resolvedTitle.isEmpty, let track = NetEaseLocalAdapter.latestHistoryTrack() {
                resolvedTitle = track.title
                resolvedArtist = track.artist ?? ""
                resolvedAlbum = track.album ?? ""
                resolvedDuration = resolvedDuration ?? track.duration
            }

            if resolvedTitle.isEmpty,
               let rawWin = BrowserAudioTitleParser.passiveWindowTitle(for: source.pid),
               !rawWin.isEmpty,
               rawWin != "网易云音乐" && rawWin != "NeteaseMusic" {
                let parts = rawWin.components(separatedBy: " - ")
                if parts.count >= 2 {
                    resolvedTitle = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    resolvedArtist = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    resolvedTitle = rawWin
                }
            }

            let hasTrackTitle = !resolvedTitle.isEmpty
            let displayTitle = hasTrackTitle ? resolvedTitle : source.appName
            if hasTrackTitle || source.isOutputRunning {
                let trackKey = "\(source.bundleID)|\(displayTitle)|\(resolvedArtist)"
                let localExtras: LocalAudioMetadataExtractor.ExtractedMetadata? = hasTrackTitle
                    ? await cachedOrExtractedLocalMetadata(
                        cacheKey: trackKey,
                        localTrackPath: nil,
                        title: resolvedTitle,
                        artist: resolvedArtist.isEmpty ? nil : resolvedArtist
                    )
                    : nil
                let lyrics = hasTrackTitle
                    ? cachedOrLoadedLyrics(
                        embedded: localExtras?.embeddedLyrics,
                        title: resolvedTitle,
                        artist: resolvedArtist.isEmpty ? nil : resolvedArtist,
                        localTrackPath: nil,
                        bundleID: source.bundleID
                    )
                    : []
                let processedArt = localExtras?.artwork ?? (hasTrackTitle ? artworkCache[trackKey] : nil)
                let timing = resolvePlaybackPosition(
                    trackKey: trackKey,
                    isPlaying: source.isOutputRunning,
                    explicitPosition: resolvedElapsed,
                    duration: resolvedDuration
                )
                return MediaPlaybackSnapshot(
                    player: .neteaseMusic,
                    state: state,
                    trackTitle: displayTitle,
                    artist: resolvedArtist,
                    album: resolvedAlbum,
                    automationState: .authorized,
                    sourceBundleID: source.bundleID,
                    sourceAppName: source.appName,
                    sourceAppPath: source.appPath ?? Self.appPath(forBundleID: source.bundleID),
                    duration: resolvedDuration,
                    position: timing.position,
                    positionCapturedAt: timing.capturedAt,
                    artworkBase64: processedArt?.base64JPEG,
                    artworkDominantHex: processedArt?.ambientHex ?? "#D4574F",
                    isAppIconFallback: processedArt == nil,
                    lyrics: lyrics,
                    supportsSeek: false,
                    supportsTransport: true,
                    playbackMode: PlayerAccessibilityPlaybackModeController.readPlaybackMode(pid: source.pid)
                )
            }
        }

        // 3. QQ Music (`com.tencent.QQMusicMac`): passive AX player bar -> AX window title -> local audio/lrc.
        if source.bundleID == MediaPlayerTarget.qqMusic.bundleIdentifier {
            var title = source.appName
            var artist = ""
            var resolvedDuration: Double?
            var resolvedElapsed: Double?

            if let axMeta = PlayerAccessibilityMetadataReader.readMetadata(
                pid: source.pid,
                bundleID: source.bundleID,
                fallbackAppName: source.appName
            ) {
                if let t = axMeta.title, !t.isEmpty { title = t }
                if let a = axMeta.artist, !a.isEmpty { artist = a }
                resolvedElapsed = axMeta.elapsedSeconds
                resolvedDuration = axMeta.durationSeconds
            }

            if title == source.appName,
               let rawWin = BrowserAudioTitleParser.passiveWindowTitle(for: source.pid),
               !rawWin.isEmpty,
               rawWin != "QQ音乐" && rawWin != "QQMusic" {
                let parts = rawWin.components(separatedBy: " - ")
                if parts.count >= 2 {
                    title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                    artist = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    title = rawWin
                }
            }
            let hasTrackTitle = title != source.appName
            let trackKey = "\(source.bundleID)|\(title)|\(artist)"
            let localExtras: LocalAudioMetadataExtractor.ExtractedMetadata? = hasTrackTitle
                ? await cachedOrExtractedLocalMetadata(
                    cacheKey: trackKey,
                    localTrackPath: nil,
                    title: title,
                    artist: artist.isEmpty ? nil : artist
                )
                : nil
            let lyrics = hasTrackTitle
                ? cachedOrLoadedLyrics(
                    embedded: localExtras?.embeddedLyrics,
                    title: title,
                    artist: artist.isEmpty ? nil : artist,
                    localTrackPath: nil,
                    bundleID: source.bundleID
                )
                : []
            let processedArt = localExtras?.artwork ?? (hasTrackTitle ? artworkCache[trackKey] : nil)
            let timing = resolvePlaybackPosition(
                trackKey: trackKey,
                isPlaying: source.isOutputRunning,
                explicitPosition: resolvedElapsed,
                duration: resolvedDuration
            )
            return MediaPlaybackSnapshot(
                player: .qqMusic,
                state: state,
                trackTitle: title,
                artist: artist,
                album: "",
                automationState: .authorized,
                sourceBundleID: source.bundleID,
                sourceAppName: source.appName,
                sourceAppPath: source.appPath ?? Self.appPath(forBundleID: source.bundleID),
                duration: resolvedDuration,
                position: timing.position,
                positionCapturedAt: timing.capturedAt,
                artworkBase64: processedArt?.base64JPEG,
                artworkDominantHex: processedArt?.ambientHex ?? "#31C27C",
                isAppIconFallback: processedArt == nil,
                lyrics: lyrics,
                supportsSeek: false,
                supportsTransport: true,
                playbackMode: PlayerAccessibilityPlaybackModeController.readPlaybackMode(pid: source.pid)
            )
        }

        // 4. Audio-playing Web Browsers (ego lite, Safari, Chrome, Arc, Edge, Brave, etc.):
        // Extract active tab title ONLY when Automation is already authorized (never triggers prompts!),
        // falling back to passive AX window/player metadata.
        if Self.knownBrowserBundleIDs.contains(source.bundleID) {
            let tabTitle = await passiveBrowserTabTitle(bundleID: source.bundleID, pid: source.pid)
            let axMeta = (tabTitle == nil || tabTitle == source.appName)
                ? PlayerAccessibilityMetadataReader.readMetadata(
                    pid: source.pid,
                    bundleID: source.bundleID,
                    fallbackAppName: source.appName
                )
                : nil
            let parsed = BrowserAudioTitleParser.parse(
                rawTitle: tabTitle ?? axMeta?.title ?? source.appName,
                fallbackSourceName: source.appName
            )
            let resolvedArtist: String = {
                if let axArtist = axMeta?.artist, !axArtist.isEmpty { return axArtist }
                return parsed.subtitle == parsed.title ? "" : parsed.subtitle
            }()
            let trackKey = "\(source.bundleID)|\(parsed.title)|\(resolvedArtist)"
            let timing = resolvePlaybackPosition(
                trackKey: trackKey,
                isPlaying: source.isOutputRunning,
                explicitPosition: axMeta?.elapsedSeconds,
                duration: axMeta?.durationSeconds
            )
            return MediaPlaybackSnapshot(
                player: .systemAudio,
                state: state,
                trackTitle: parsed.title,
                artist: resolvedArtist,
                album: "",
                automationState: .authorized,
                sourceBundleID: source.bundleID,
                sourceAppName: source.appName,
                sourceAppPath: source.appPath ?? Self.appPath(forBundleID: source.bundleID),
                duration: axMeta?.durationSeconds,
                position: timing.position,
                positionCapturedAt: timing.capturedAt,
                isAppIconFallback: true,
                supportsSeek: false,
                supportsTransport: true
            )
        }

        // 5. Universal Fallback: ANY other audio-producing macOS app (IINA, Podcasts, Zoom, QuickTime, etc.).
        guard source.isOutputRunning else { return nil }
        let axMeta = PlayerAccessibilityMetadataReader.readMetadata(
            pid: source.pid,
            bundleID: source.bundleID,
            fallbackAppName: source.appName
        )
        let windowTitle = axMeta?.title ?? BrowserAudioTitleParser.passiveWindowTitle(for: source.pid)
        let resolvedTitle = (windowTitle?.isEmpty == false && windowTitle != source.appName)
            ? windowTitle!
            : source.appName
        let resolvedSubtitle: String = {
            if let axArtist = axMeta?.artist, !axArtist.isEmpty { return axArtist }
            return resolvedTitle == source.appName ? "" : source.appName
        }()
        let trackKey = "\(source.bundleID)|\(resolvedTitle)|\(resolvedSubtitle)"
        let timing = resolvePlaybackPosition(
            trackKey: trackKey,
            isPlaying: true,
            explicitPosition: axMeta?.elapsedSeconds,
            duration: axMeta?.durationSeconds
        )

        return MediaPlaybackSnapshot(
            player: mappedTarget ?? .systemAudio,
            state: .playing,
            trackTitle: resolvedTitle,
            artist: resolvedSubtitle,
            album: "",
            automationState: .authorized,
            sourceBundleID: source.bundleID,
            sourceAppName: source.appName,
            sourceAppPath: source.appPath ?? Self.appPath(forBundleID: source.bundleID),
            duration: axMeta?.durationSeconds,
            position: timing.position,
            positionCapturedAt: timing.capturedAt,
            isAppIconFallback: true,
            supportsSeek: false,
            supportsTransport: true
        )
    }

    private func passiveBrowserTabTitle(bundleID: String, pid: pid_t) async -> String? {
        if Self.passivePermissionState(bundleIdentifier: bundleID) == .authorized {
            let script: String?
            if bundleID == "com.apple.Safari" || bundleID == "com.apple.SafariTechnologyPreview" {
                script = """
                tell application id "\(bundleID)"
                    if (count of windows) > 0 then
                        return name of current tab of front window as text
                    end if
                end tell
                """
            } else {
                script = """
                tell application id "\(bundleID)"
                    if (count of windows) > 0 then
                        return title of active tab of front window as text
                    end if
                end tell
                """
            }
            if let script, let title = await runAppleScript(script) {
                let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty { return cleaned }
            }
        }
        return BrowserAudioTitleParser.passiveWindowTitle(for: pid)
    }

    // MARK: - Rich Scriptable Player Queries (Metadata + Progress + Artwork + Lyrics)

    private func queryScriptablePlayer(_ target: MediaPlayerTarget) async -> MediaPlaybackSnapshot? {
        guard let output = await runAppleScript(Self.queryScript(for: target)) else {
            return nil
        }
        let parts = output.components(separatedBy: "\u{1E}")
        guard parts.count >= 4 else { return nil }

        let rawState = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let title = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let album = parts[3].trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDuration = parts.count > 4 ? Double(parts[4].trimmingCharacters(in: .whitespacesAndNewlines)) : nil
        let rawPosition = parts.count > 5 ? Double(parts[5].trimmingCharacters(in: .whitespacesAndNewlines)) : nil
        let embeddedLyrics = parts.count > 6 ? parts[6].trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let localTrackPath = parts.count > 7 ? parts[7].trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let parsedPlaybackMode = parts.count > 8 ? Self.parsePlaybackModeToken(parts[8]) : nil

        // Spotify reports duration in milliseconds; normalize to seconds.
        let duration: Double? = rawDuration.flatMap { value in
            guard value > 0 else { return nil }
            if target == .spotify && value > 1000 {
                return value / 1000.0
            }
            return value
        }
        let position: Double? = rawPosition.flatMap { $0 >= 0 ? $0 : nil }

        let state: MediaPlaybackState = switch rawState {
        case "playing": .playing
        case "paused": .paused
        case "stopped": .stopped
        default: title.isEmpty ? .idle : .paused
        }

        let trackKey = "\(target.rawValue)|\(title)|\(artist)|\(album)"
        var processedArt = artworkCache[trackKey]
        if processedArt == nil && target == .appleMusic && !title.isEmpty {
            if let rawArt = await fetchAppleMusicArtworkData(),
               let processed = MediaArtworkProcessor.process(rawData: rawArt) {
                if artworkCache.count > 24 { artworkCache.removeAll() }
                artworkCache[trackKey] = processed
                processedArt = processed
            }
        }

        var resolvedEmbeddedLyrics = embeddedLyrics
        if !title.isEmpty, (processedArt == nil || (resolvedEmbeddedLyrics?.isEmpty ?? true)) {
            if let localExtras = await cachedOrExtractedLocalMetadata(
                cacheKey: trackKey,
                localTrackPath: localTrackPath,
                title: title,
                artist: artist.isEmpty ? nil : artist
            ) {
                if processedArt == nil, let art = localExtras.artwork {
                    processedArt = art
                }
                if (resolvedEmbeddedLyrics?.isEmpty ?? true), let text = localExtras.embeddedLyrics {
                    resolvedEmbeddedLyrics = text
                }
            }
        }

        let lyrics = cachedOrLoadedLyrics(
            embedded: resolvedEmbeddedLyrics,
            title: title,
            artist: artist.isEmpty ? nil : artist,
            localTrackPath: localTrackPath,
            bundleID: target.bundleIdentifier
        )

        let defaultAccent: String? = switch target {
        case .appleMusic: "#E85B6C"
        case .spotify: "#48C782"
        default: nil
        }

        return MediaPlaybackSnapshot(
            player: target,
            state: state,
            trackTitle: title,
            artist: artist,
            album: album,
            automationState: .authorized,
            sourceBundleID: target.bundleIdentifier,
            sourceAppName: target.displayName,
            sourceAppPath: Self.appPath(forBundleID: target.bundleIdentifier),
            duration: duration,
            position: position,
            positionCapturedAt: position != nil ? Date() : nil,
            artworkBase64: processedArt?.base64JPEG,
            artworkDominantHex: processedArt?.ambientHex ?? defaultAccent,
            isAppIconFallback: processedArt == nil,
            lyrics: lyrics,
            supportsSeek: target.supportsAppleScriptSeek && (duration ?? 0) > 0,
            supportsTransport: true,
            playbackMode: parsedPlaybackMode
        )
    }

    private func cachedOrLoadedLyrics(
        embedded: String?,
        title: String,
        artist: String?,
        localTrackPath: String?,
        bundleID: String?
    ) -> [JadeMediaDeckLyricEntry] {
        guard !title.isEmpty else { return [] }
        let key = "\(bundleID ?? "")|\(title)|\(artist ?? "")"
        if let cached = lyricsCache[key] {
            return cached
        }
        let loaded = MediaLyricsEngine.loadLocalLyrics(
            embeddedText: embedded,
            trackTitle: title,
            artist: artist,
            localTrackPath: localTrackPath,
            playerBundleID: bundleID
        )
        if lyricsCache.count > 24 { lyricsCache.removeAll() }
        lyricsCache[key] = loaded
        return loaded
    }

    private func cachedOrExtractedLocalMetadata(
        cacheKey: String,
        localTrackPath: String?,
        title: String,
        artist: String?
    ) async -> LocalAudioMetadataExtractor.ExtractedMetadata? {
        guard !title.isEmpty else { return nil }
        if attemptedLocalMetadataKeys.contains(cacheKey) {
            if let cachedArt = artworkCache[cacheKey] {
                return LocalAudioMetadataExtractor.ExtractedMetadata(artwork: cachedArt, embeddedLyrics: nil)
            }
            return nil
        }
        if attemptedLocalMetadataKeys.count > 48 {
            attemptedLocalMetadataKeys.removeAll()
        }
        attemptedLocalMetadataKeys.insert(cacheKey)

        let extracted = await LocalAudioMetadataExtractor.extract(
            localTrackPath: localTrackPath,
            trackTitle: title,
            artist: artist
        )
        if let art = extracted?.artwork {
            if artworkCache.count > 24 { artworkCache.removeAll() }
            artworkCache[cacheKey] = art
        }
        return extracted
    }

    private func fetchAppleMusicArtworkData() async -> Data? {
        let source = """
        tell application "Music"
            if player state is not stopped then
                if (count of artworks of current track) > 0 then
                    try
                        return raw data of artwork 1 of current track
                    on error
                        return data of artwork 1 of current track
                    end try
                end if
            end if
        end tell
        """
        return await Self.executeOffCooperativePool(
            on: scriptQueue,
            timeoutSeconds: scriptTimeoutSeconds,
            fallback: nil
        ) {
            var errorInfo: NSDictionary?
            guard let script = NSAppleScript(source: source) else { return nil }
            let result = script.executeAndReturnError(&errorInfo)
            guard errorInfo == nil else { return nil }
            let data = result.data
            return data.isEmpty ? nil : data
        }
    }

    private static func parseNotification(_ notification: Notification, target: MediaPlayerTarget) -> MediaPlaybackSnapshot {
        let info = notification.userInfo ?? [:]
        let rawState = ((info["Player State"] as? String) ?? "").lowercased()
        let state: MediaPlaybackState = switch rawState {
        case "playing": .playing
        case "paused": .paused
        case "stopped": .stopped
        default: .idle
        }
        let title = (info["Name"] as? String) ?? ""
        let artist = (info["Artist"] as? String) ?? ""
        let album = (info["Album"] as? String) ?? ""
        let rawTotal = (info["Total Time"] as? Double)
            ?? (info["Total Time"] as? Int).map(Double.init)
            ?? (info["Duration"] as? Double)
        let duration: Double? = rawTotal.flatMap { value in
            guard value > 0 else { return nil }
            return value > 1000 ? value / 1000.0 : value
        }
        let position = (info["Playback Position"] as? Double)

        return MediaPlaybackSnapshot(
            player: target,
            state: state,
            trackTitle: title,
            artist: artist,
            album: album,
            automationState: .authorized,
            sourceBundleID: target.bundleIdentifier,
            sourceAppName: target.displayName,
            sourceAppPath: appPath(forBundleID: target.bundleIdentifier),
            duration: duration,
            position: position,
            positionCapturedAt: position != nil ? Date() : nil,
            isAppIconFallback: true,
            supportsSeek: target.supportsAppleScriptSeek && (duration ?? 0) > 0,
            supportsTransport: true
        )
    }

    private static func queryScript(for target: MediaPlayerTarget) -> String {
        switch target {
        case .appleMusic:
            return """
            tell application "Music"
                set st to (player state as string)
                if st is "stopped" then
                    return "stopped" & (character id 30) & "" & (character id 30) & "" & (character id 30) & "" & (character id 30) & "0" & (character id 30) & "0" & (character id 30) & "" & (character id 30) & ""
                end if
                set tName to ""
                set tArtist to ""
                set tAlbum to ""
                set tDur to "0"
                set tPos to "0"
                set tLyrics to ""
                set tPath to ""
                try
                    set tName to (name of current track as string)
                end try
                try
                    set tArtist to (artist of current track as string)
                end try
                try
                    set tAlbum to (album of current track as string)
                end try
                try
                    set tDur to (duration of current track as string)
                end try
                try
                    set tPos to (player position as string)
                end try
                try
                    set tLyrics to (lyrics of current track as string)
                end try
                try
                    set tPath to (POSIX path of (location of current track as alias))
                end try
                set tMode to ""
                try
                    set tMode to (shuffle enabled as string) & "|" & (song repeat as string)
                end try
                return st & (character id 30) & tName & (character id 30) & tArtist & (character id 30) & tAlbum & (character id 30) & tDur & (character id 30) & tPos & (character id 30) & tLyrics & (character id 30) & tPath & (character id 30) & tMode
            end tell
            """
        case .spotify:
            return """
            tell application "Spotify"
                set st to (player state as string)
                if st is "stopped" then
                    return "stopped" & (character id 30) & "" & (character id 30) & "" & (character id 30) & "" & (character id 30) & "0" & (character id 30) & "0"
                end if
                set tName to ""
                set tArtist to ""
                set tAlbum to ""
                set tDur to "0"
                set tPos to "0"
                try
                    set tName to (name of current track as string)
                end try
                try
                    set tArtist to (artist of current track as string)
                end try
                try
                    set tAlbum to (album of current track as string)
                end try
                try
                    set tDur to (duration of current track as string)
                end try
                try
                    set tPos to (player position as string)
                end try
                set tMode to ""
                try
                    set tMode to (shuffling as string) & "|" & (repeating as string)
                end try
                return st & (character id 30) & tName & (character id 30) & tArtist & (character id 30) & tAlbum & (character id 30) & tDur & (character id 30) & tPos & (character id 30) & "" & (character id 30) & "" & (character id 30) & tMode
            end tell
            """
        case .vlc:
            return """
            tell application "VLC"
                set isPlay to playing
                set st to "paused"
                if isPlay then set st to "playing"
                set tName to ""
                set tDur to "0"
                set tPos to "0"
                try
                    set tName to (name of current item as string)
                end try
                try
                    set tDur to (duration of current item as string)
                end try
                try
                    set tPos to (current time as string)
                end try
                return st & (character id 30) & tName & (character id 30) & "" & (character id 30) & "" & (character id 30) & tDur & (character id 30) & tPos
            end tell
            """
        case .vox:
            return """
            tell application "VOX"
                set st to "paused"
                try
                    if (player state as integer) is 1 then set st to "playing"
                end try
                set tName to ""
                set tArtist to ""
                set tAlbum to ""
                set tDur to "0"
                set tPos to "0"
                try
                    set tName to (track as string)
                end try
                try
                    set tArtist to (artist as string)
                end try
                try
                    set tAlbum to (album as string)
                end try
                try
                    set tDur to (total time as string)
                end try
                try
                    set tPos to (current time as string)
                end try
                set tMode to ""
                try
                    set tMode to (shuffle as string) & "|" & (repeat state as string)
                end try
                return st & (character id 30) & tName & (character id 30) & tArtist & (character id 30) & tAlbum & (character id 30) & tDur & (character id 30) & tPos & (character id 30) & "" & (character id 30) & "" & (character id 30) & tMode
            end tell
            """
        case .swinsian:
            return """
            tell application "Swinsian"
                set st to (player state as string)
                set tName to ""
                set tArtist to ""
                set tAlbum to ""
                set tDur to "0"
                set tPos to "0"
                try
                    set tName to (name of current track as string)
                end try
                try
                    set tArtist to (artist of current track as string)
                end try
                try
                    set tAlbum to (album of current track as string)
                end try
                try
                    set tDur to (length of current track as string)
                end try
                try
                    set tPos to (player position as string)
                end try
                set tMode to ""
                try
                    set tMode to (shuffle as string) & "|" & (repeat mode as string)
                end try
                return st & (character id 30) & tName & (character id 30) & tArtist & (character id 30) & tAlbum & (character id 30) & tDur & (character id 30) & tPos & (character id 30) & "" & (character id 30) & "" & (character id 30) & tMode
            end tell
            """
        case .appleTV:
            return """
            tell application "TV"
                set st to (player state as string)
                set tName to ""
                try
                    set tName to (name of current track as string)
                end try
                return st & (character id 30) & tName & (character id 30) & "Apple TV" & (character id 30) & "" & (character id 30) & "0" & (character id 30) & "0"
            end tell
            """
        case .neteaseMusic, .qqMusic, .systemAudio:
            return ""
        }
    }

    private static func transportScript(for target: MediaPlayerTarget, command: MediaTransportCommand) -> String {
        switch target {
        case .appleMusic:
            switch command {
            case .playPause: return #"tell application "Music" to playpause"#
            case .nextTrack: return #"tell application "Music" to next track"#
            case .previousTrack: return #"tell application "Music" to back track"#
            case .refresh: return ""
            }
        case .spotify:
            switch command {
            case .playPause: return #"tell application "Spotify" to playpause"#
            case .nextTrack: return #"tell application "Spotify" to next track"#
            case .previousTrack: return #"tell application "Spotify" to previous track"#
            case .refresh: return ""
            }
        case .vlc:
            switch command {
            case .playPause: return #"tell application "VLC" to play"#
            case .nextTrack: return #"tell application "VLC" to next"#
            case .previousTrack: return #"tell application "VLC" to previous"#
            case .refresh: return ""
            }
        case .vox:
            switch command {
            case .playPause: return #"tell application "VOX" to playpause"#
            case .nextTrack: return #"tell application "VOX" to next"#
            case .previousTrack: return #"tell application "VOX" to previous"#
            case .refresh: return ""
            }
        case .swinsian:
            switch command {
            case .playPause: return #"tell application "Swinsian" to playpause"#
            case .nextTrack: return #"tell application "Swinsian" to next track"#
            case .previousTrack: return #"tell application "Swinsian" to previous track"#
            case .refresh: return ""
            }
        case .appleTV:
            switch command {
            case .playPause: return #"tell application "TV" to playpause"#
            case .nextTrack: return #"tell application "TV" to next track"#
            case .previousTrack: return #"tell application "TV" to back track"#
            case .refresh: return ""
            }
        case .neteaseMusic, .qqMusic, .systemAudio:
            return ""
        }
    }

    private static func seekScript(for target: MediaPlayerTarget, seconds: Double) -> String {
        let clamped = max(0, seconds)
        switch target {
        case .appleMusic:
            return #"tell application "Music" to set player position to \#(clamped)"#
        case .spotify:
            return #"tell application "Spotify" to set player position to \#(clamped)"#
        case .vlc:
            return #"tell application "VLC" to set current time to \#(Int(clamped.rounded()))"#
        case .vox:
            return #"tell application "VOX" to set current time to \#(clamped)"#
        case .swinsian:
            return #"tell application "Swinsian" to set player position to \#(clamped)"#
        case .neteaseMusic, .qqMusic, .appleTV, .systemAudio:
            return ""
        }
    }

    private final class SingleShotResumeGate: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false

        func claim() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if claimed { return false }
            claimed = true
            return true
        }
    }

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

    private func runAppleScript(_ source: String) async -> String? {
        guard !source.isEmpty else { return nil }
        return await Self.executeOffCooperativePool(
            on: scriptQueue,
            timeoutSeconds: scriptTimeoutSeconds,
            fallback: nil
        ) {
            var errorInfo: NSDictionary?
            guard let script = NSAppleScript(source: source) else { return nil }
            let result = script.executeAndReturnError(&errorInfo)
            guard errorInfo == nil else { return nil }
            return result.stringValue
        }
    }
}

/// Deterministic mock media provider for automated unit tests and offline visual proofs.
