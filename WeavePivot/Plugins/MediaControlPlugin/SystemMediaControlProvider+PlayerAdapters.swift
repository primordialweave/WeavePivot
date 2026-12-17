import AppKit
import Carbon
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI

extension SystemMediaControlProvider {
    // MARK: - Multi-Player & Universal Audio Adapters

    func querySpecificPlayer(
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

    func buildSnapshot(forCoreAudioSource source: CoreAudioActiveSource) async -> MediaPlaybackSnapshot? {
        guard !CoreAudioProcessResolver.shouldIgnore(bundleID: source.bundleID),
              !CoreAudioProcessResolver.shouldFilterAsCommunicationCall(source) else {
            return nil
        }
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

            if let axMeta = await PlayerAccessibilityMetadataReader.readMetadataAsync(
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
               let rawWin = await BrowserAudioTitleParser.passiveWindowTitleAsync(for: source.pid),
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
                    playbackMode: await PlayerAccessibilityPlaybackModeController.readPlaybackModeAsync(pid: source.pid)
                )
            }
        }

        // 3. QQ Music (`com.tencent.QQMusicMac`): passive AX player bar -> AX window title -> local audio/lrc.
        if source.bundleID == MediaPlayerTarget.qqMusic.bundleIdentifier {
            var title = source.appName
            var artist = ""
            var resolvedDuration: Double?
            var resolvedElapsed: Double?

            if let axMeta = await PlayerAccessibilityMetadataReader.readMetadataAsync(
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
               let rawWin = await BrowserAudioTitleParser.passiveWindowTitleAsync(for: source.pid),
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
                playbackMode: await PlayerAccessibilityPlaybackModeController.readPlaybackModeAsync(pid: source.pid)
            )
        }

        // 4. Audio-playing Web Browsers (ego lite, Safari, Chrome, Arc, Edge, Brave, etc.):
        // Extract active tab title ONLY when Automation is already authorized (never triggers prompts!),
        // falling back to passive AX window/player metadata.
        if Self.knownBrowserBundleIDs.contains(source.bundleID) {
            let tabTitle = await passiveBrowserTabTitle(bundleID: source.bundleID, pid: source.pid)
            let axMeta: PlayerAccessibilityMetadataReader.ParsedMetadata? = if tabTitle == nil || tabTitle == source.appName {
                await PlayerAccessibilityMetadataReader.readMetadataAsync(
                    pid: source.pid,
                    bundleID: source.bundleID,
                    fallbackAppName: source.appName
                )
            } else {
                nil
            }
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
        let axMeta = await PlayerAccessibilityMetadataReader.readMetadataAsync(
            pid: source.pid,
            bundleID: source.bundleID,
            fallbackAppName: source.appName
        )
        let windowTitle: String? = if let axTitle = axMeta?.title {
            axTitle
        } else {
            await BrowserAudioTitleParser.passiveWindowTitleAsync(for: source.pid)
        }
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

    func passiveBrowserTabTitle(bundleID: String, pid: pid_t) async -> String? {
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
        return await BrowserAudioTitleParser.passiveWindowTitleAsync(for: pid)
    }

    // MARK: - Rich Scriptable Player Queries (Metadata + Progress + Artwork + Lyrics)

    func queryScriptablePlayer(_ target: MediaPlayerTarget) async -> MediaPlaybackSnapshot? {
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

    func cachedOrLoadedLyrics(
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

    func cachedOrExtractedLocalMetadata(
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

    func fetchAppleMusicArtworkData() async -> Data? {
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

    static func parseNotification(_ notification: Notification, target: MediaPlayerTarget) -> MediaPlaybackSnapshot {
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

    static func queryScript(for target: MediaPlayerTarget) -> String {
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

    static func transportScript(for target: MediaPlayerTarget, command: MediaTransportCommand) -> String {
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

    static func seekScript(for target: MediaPlayerTarget, seconds: Double) -> String {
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

    func runAppleScript(_ source: String) async -> String? {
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
