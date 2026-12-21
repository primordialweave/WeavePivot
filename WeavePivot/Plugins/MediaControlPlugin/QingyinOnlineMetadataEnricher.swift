import Foundation
import WeavePluginKit

/// Explicit, wildcard-free outbound network policy for Qingyin (`builtin.media`) opt-in online enrichment (`ADR-031`).
/// Strictly disabled by default under `ADR-026`; users enable it manually in Plugin Settings → Network Access.
public enum QingyinOnlineNetworkPolicy {
    public static let lrclibHost = "lrclib.net"
    public static let deezerSearchHost = "api.deezer.com"
    public static let deezerArtworkHost = "cdn-images.dzcdn.net"

    public static let policy = PluginNetworkPolicy(
        domains: [
            PluginNetworkDomainDeclaration(
                host: lrclibHost,
                reasonKey: "media.network.domain.lrclib"
            ),
            PluginNetworkDomainDeclaration(
                host: deezerSearchHost,
                reasonKey: "media.network.domain.deezerSearch"
            ),
            PluginNetworkDomainDeclaration(
                host: deezerArtworkHost,
                reasonKey: "media.network.domain.deezerArtwork"
            )
        ],
        allowLocalhost: false,
        allowUserCustomEndpoints: false
    )
}

/// Sanitized track query extracted from a `MediaPlaybackSnapshot`.
/// Strips noise, rejects local file paths/URLs and generic app/browser window titles (`ADR-031`).
public struct QingyinMetadataQuery: Sendable, Equatable {
    public let title: String
    public let artist: String
    public let album: String
    public let durationSeconds: Int?
    public let cacheKey: String

    private static let genericTitles: Set<String> = [
        "ego lite",
        "safari",
        "safari technology preview",
        "google chrome",
        "arc",
        "microsoft edge",
        "brave",
        "brave browser",
        "firefox",
        "opera",
        "vivaldi",
        "orion",
        "apple music",
        "music",
        "spotify",
        "spotify web",
        "netease",
        "neteasemusic",
        "网易云音乐",
        "qq音乐",
        "qqmusic",
        "vlc",
        "vox",
        "swinsian",
        "apple tv",
        "system audio",
        "youtube",
        "youtube music",
        "bilibili",
        "哔哩哔哩",
        "soundcloud",
        "twitch",
        "unknown",
        "untitled",
        "new tab",
        "新标签页",
        "loading",
        "正在加载"
    ]

    private static let audioFileExtensions: Set<String> = [
        ".mp3", ".m4a", ".flac", ".alac", ".aac", ".wav", ".aiff", ".aif", ".ogg", ".opus", ".mp4", ".mkv", ".mov"
    ]

    /// Extracts a privacy-safe query from a playback snapshot, returning `nil` if the track title
    /// is empty, generic, a URL, or a local file path.
    public static func sanitize(from snapshot: MediaPlaybackSnapshot) -> QingyinMetadataQuery? {
        guard snapshot.state == .playing || snapshot.state == .paused else { return nil }

        var title = collapseWhitespace(snapshot.trackTitle)
        var artist = collapseWhitespace(snapshot.artist)
        var album = collapseWhitespace(snapshot.album)

        guard !title.isEmpty, title.count >= 2 else { return nil }
        guard !looksLikePathOrURL(title) else { return nil }
        guard !isGenericTitle(title, sourceAppName: snapshot.sourceAppName) else { return nil }

        if looksLikePathOrURL(artist) || isGenericTitle(artist, sourceAppName: snapshot.sourceAppName) {
            artist = ""
        }
        if looksLikePathOrURL(album) || isGenericTitle(album, sourceAppName: snapshot.sourceAppName) {
            album = ""
        }

        // When browser/AX titles carry "Title - Artist" and artist is empty, split cleanly.
        if artist.isEmpty, let dashRange = title.range(of: " - ") {
            let left = collapseWhitespace(String(title[..<dashRange.lowerBound]))
            let right = collapseWhitespace(String(title[dashRange.upperBound...]))
            if left.count >= 2, right.count >= 2,
               !looksLikePathOrURL(left), !looksLikePathOrURL(right),
               !isGenericTitle(left, sourceAppName: snapshot.sourceAppName),
               !isGenericTitle(right, sourceAppName: snapshot.sourceAppName) {
                title = left
                artist = right
            }
        }

        title = stripVideoNoiseSuffixes(title)
        guard title.count >= 2, !isGenericTitle(title, sourceAppName: snapshot.sourceAppName) else {
            return nil
        }

        let durationSeconds: Int?
        if let duration = snapshot.duration, duration.isFinite, duration >= 15, duration <= 3600 {
            durationSeconds = Int(duration.rounded())
        } else {
            durationSeconds = nil
        }

        let key = "\(title.lowercased())|\(artist.lowercased())"
        return QingyinMetadataQuery(
            title: title,
            artist: artist,
            album: album,
            durationSeconds: durationSeconds,
            cacheKey: key
        )
    }

    private static func collapseWhitespace(_ raw: String) -> String {
        guard !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            let filtered = raw.unicodeScalars.map { CharacterSet.newlines.contains($0) ? " " : String($0) }.joined()
            return filtered.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        return raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func looksLikePathOrURL(_ value: String) -> Bool {
        let lower = value.lowercased()
        if lower.hasPrefix("/") || lower.hasPrefix("~/") || lower.hasPrefix("\\\\") {
            return true
        }
        if lower.contains("://") || lower.contains("/users/") || lower.contains("/volumes/") || lower.contains("/var/") {
            return true
        }
        if lower.hasPrefix("file:") || lower.hasPrefix("http:") || lower.hasPrefix("https:") {
            return true
        }
        if audioFileExtensions.contains(where: { lower.hasSuffix($0) }) {
            return true
        }
        return false
    }

    private static func isGenericTitle(_ value: String, sourceAppName: String?) -> Bool {
        let lower = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty { return true }
        if genericTitles.contains(lower) { return true }
        if let app = sourceAppName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !app.isEmpty, lower == app {
            return true
        }
        return false
    }

    private static func stripVideoNoiseSuffixes(_ raw: String) -> String {
        let patterns = [
            " (Official Video)",
            " (Official Music Video)",
            " (Official Audio)",
            " [Official Video]",
            " [Official MV]",
            " (Official MV)",
            " [MV]",
            " (MV)"
        ]
        var result = raw
        for suffix in patterns {
            if let range = result.range(of: suffix, options: [.caseInsensitive, .anchored, .backwards]) {
                let trimmed = result[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.count >= 2 {
                    result = trimmed
                }
            }
        }
        return result
    }
}

/// Persisted entry inside `PluginData/builtin.media/online-metadata-cache.json`.
public struct QingyinCachedOnlineMetadata: Codable, Sendable, Equatable {
    public let cacheKey: String
    public var artworkBase64: String?
    public var artworkDominantHex: String?
    public var durationSeconds: Double?
    public var lyrics: [JadeMediaDeckLyricEntry]
    public var cachedAt: Date
    public var lastAccessedAt: Date

    public var hasArtwork: Bool {
        guard let artworkBase64 else { return false }
        return !artworkBase64.isEmpty
    }

    public var hasLyrics: Bool {
        !lyrics.isEmpty
    }

    public var hasDuration: Bool {
        guard let durationSeconds else { return false }
        return durationSeconds.isFinite && durationSeconds > 0
    }
}

/// Opt-in, offline-by-default online cover art & synced lyrics enricher (`ADR-031`).
/// Routes 100% of outbound HTTP traffic through `PluginNetworkBroker` (`ADR-026`, zero direct `URLSession`).
public actor QingyinOnlineMetadataEnricher {
    private static let cacheFileName = "online-metadata-cache.json"
    private static let maxCachedTracks = 64
    private static let maxArtworkBase64Length = 65_536
    private static let maxLyricLines = 400
    private static let negativeCooldownSeconds: TimeInterval = 15 * 60
    private static let requestTimeoutSeconds: TimeInterval = 8
    private static let userAgent = "WeavePivot/1.0 (Qingyin Opt-In Metadata)"

    private struct CacheEnvelope: Codable {
        var version: Int
        var entries: [QingyinCachedOnlineMetadata]
    }

    private struct LrcLibRecord: Decodable {
        let trackName: String?
        let artistName: String?
        let albumName: String?
        let duration: Double?
        let instrumental: Bool?
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    private struct DeezerSearchResponse: Decodable {
        struct Track: Decodable {
            struct Artist: Decodable {
                let name: String?
            }
            struct Album: Decodable {
                let cover: String?
                let cover_medium: String?
                let cover_big: String?
            }
            let title: String?
            let duration: Int?
            let artist: Artist?
            let album: Album?
        }
        let data: [Track]?
    }

    private var networkBroker: (any PluginNetworkBroker)?
    private var dataDirectory: (any PluginDataDirectoryBroker)?
    private var isMistEnabled: @Sendable () -> Bool = { false }
    private var onEnriched: (@Sendable () -> Void)?
    private var nowProvider: @Sendable () -> Date = { Date() }

    private var cacheLoaded = false
    private var cacheByKey: [String: QingyinCachedOnlineMetadata] = [:]
    private var negativeLyricsCooldown: [String: Date] = [:]
    private var negativeArtworkCooldown: [String: Date] = [:]
    private var activeTaskKey: String?
    private var activeTaskIsUserInitiated = false
    private var activeTaskToken: UInt64 = 0
    private var activeTask: Task<Void, Never>?

    public init(nowProvider: @escaping @Sendable () -> Date = { Date() }) {
        self.nowProvider = nowProvider
    }

    public func configure(
        networkBroker: (any PluginNetworkBroker)?,
        dataDirectory: (any PluginDataDirectoryBroker)?,
        isMistEnabled: @escaping @Sendable () -> Bool,
        onEnriched: (@Sendable () -> Void)?
    ) {
        self.networkBroker = networkBroker
        self.dataDirectory = dataDirectory
        self.isMistEnabled = isMistEnabled
        self.onEnriched = onEnriched
    }

    public func resetForDeactivation() {
        activeTask?.cancel()
        activeTask = nil
        activeTaskKey = nil
        activeTaskIsUserInitiated = false
        activeTaskToken &+= 1
        networkBroker = nil
        dataDirectory = nil
        onEnriched = nil
    }

    public func handleAuthorizationChanged() {
        activeTask?.cancel()
        activeTask = nil
        activeTaskKey = nil
        activeTaskIsUserInitiated = false
        activeTaskToken &+= 1
        negativeLyricsCooldown.removeAll()
        negativeArtworkCooldown.removeAll()
    }

    /// Returns whether the user has explicitly authorized `lrclib.net` online lyrics lookup (`ADR-026` / `ADR-031`).
    public func isOnlineLyricsAuthorized() async -> Bool {
        guard !isMistEnabled(), let broker = networkBroker else { return false }
        guard await broker.isNetworkEnabled() else { return false }
        let approved = await broker.approvedHosts()
        return approved.contains(QingyinOnlineNetworkPolicy.lrclibHost)
    }

    /// Merges any already-cached online cover art / synced lyrics into `snapshot` with zero network I/O.
    public func applyCachedEnrichment(to snapshot: MediaPlaybackSnapshot) async -> MediaPlaybackSnapshot {
        guard !isMistEnabled() else { return snapshot }
        guard let query = QingyinMetadataQuery.sanitize(from: snapshot) else { return snapshot }
        await loadCacheIfNeeded()

        guard var entry = cacheByKey[query.cacheKey] else { return snapshot }
        entry.lastAccessedAt = nowProvider()
        cacheByKey[query.cacheKey] = entry
        return Self.merge(snapshot: snapshot, metadata: entry)
    }

    /// Schedules a deduplicated, cancellable online lookup when `snapshot` lacks cover art or lyrics
    /// and the user has explicitly authorized Qingyin outbound networking (`ADR-026` / `ADR-031`).
    public func scheduleEnrichmentIfNeeded(
        for snapshot: MediaPlaybackSnapshot,
        isUserInitiated: Bool = true
    ) async {
        guard !isMistEnabled(),
              let broker = networkBroker,
              let query = QingyinMetadataQuery.sanitize(from: snapshot) else {
            return
        }

        let needsArtwork = Self.snapshotNeedsArtwork(snapshot)
        let needsLyrics = snapshot.lyrics.isEmpty
        guard needsArtwork || needsLyrics else { return }

        guard await broker.isNetworkEnabled() else { return }
        let approved = await broker.approvedHosts()
        let canFetchLyrics = needsLyrics && approved.contains(QingyinOnlineNetworkPolicy.lrclibHost)
        let canFetchArtwork = needsArtwork
            && approved.contains(QingyinOnlineNetworkPolicy.deezerSearchHost)
            && approved.contains(QingyinOnlineNetworkPolicy.deezerArtworkHost)
        guard canFetchLyrics || canFetchArtwork else { return }

        await loadCacheIfNeeded()
        let cached = cacheByKey[query.cacheKey]
        let now = nowProvider()

        let hasCompatibleCachedLyrics = cached.map {
            $0.hasLyrics && Self.areCachedLyricsDurationCompatible(snapshotDuration: snapshot.duration, metadata: $0)
        } ?? false
        let shouldFetchLyrics = canFetchLyrics
            && !hasCompatibleCachedLyrics
            && !isInCooldown(negativeLyricsCooldown[query.cacheKey], now: now)
        let shouldFetchArtwork = canFetchArtwork
            && !(cached?.hasArtwork ?? false)
            && !isInCooldown(negativeArtworkCooldown[query.cacheKey], now: now)
        guard shouldFetchLyrics || shouldFetchArtwork else { return }

        if activeTaskKey == query.cacheKey,
           activeTask != nil,
           (activeTaskIsUserInitiated || !isUserInitiated) {
            return
        }
        activeTask?.cancel()
        activeTaskToken &+= 1
        let taskToken = activeTaskToken
        activeTaskKey = query.cacheKey
        activeTaskIsUserInitiated = isUserInitiated

        activeTask = Task { [weak self] in
            guard let self else { return }
            let updated = await self.performFetch(
                query: query,
                broker: broker,
                fetchLyrics: shouldFetchLyrics,
                fetchArtwork: shouldFetchArtwork,
                isUserInitiated: isUserInitiated
            )
            await self.finishActiveTask(for: query.cacheKey, token: taskToken, didUpdate: updated)
        }
    }

    /// Synchronous-await helper for deterministic unit tests and immediate refresh paths.
    @discardableResult
    public func enrichNow(
        for snapshot: MediaPlaybackSnapshot,
        isUserInitiated: Bool = true
    ) async -> MediaPlaybackSnapshot {
        guard !isMistEnabled(),
              let broker = networkBroker,
              let query = QingyinMetadataQuery.sanitize(from: snapshot) else {
            return snapshot
        }

        await loadCacheIfNeeded()
        let preMerged = await applyCachedEnrichment(to: snapshot)
        let needsArtwork = Self.snapshotNeedsArtwork(preMerged)
        let needsLyrics = preMerged.lyrics.isEmpty
        guard needsArtwork || needsLyrics else { return preMerged }

        guard await broker.isNetworkEnabled() else { return preMerged }
        let approved = await broker.approvedHosts()
        let canFetchLyrics = needsLyrics && approved.contains(QingyinOnlineNetworkPolicy.lrclibHost)
        let canFetchArtwork = needsArtwork
            && approved.contains(QingyinOnlineNetworkPolicy.deezerSearchHost)
            && approved.contains(QingyinOnlineNetworkPolicy.deezerArtworkHost)
        guard canFetchLyrics || canFetchArtwork else { return preMerged }

        let now = nowProvider()
        let shouldFetchLyrics = canFetchLyrics && !isInCooldown(negativeLyricsCooldown[query.cacheKey], now: now)
        let shouldFetchArtwork = canFetchArtwork && !isInCooldown(negativeArtworkCooldown[query.cacheKey], now: now)
        guard shouldFetchLyrics || shouldFetchArtwork else { return preMerged }

        _ = await performFetch(
            query: query,
            broker: broker,
            fetchLyrics: shouldFetchLyrics,
            fetchArtwork: shouldFetchArtwork,
            isUserInitiated: isUserInitiated
        )
        return await applyCachedEnrichment(to: snapshot)
    }

    private func finishActiveTask(for key: String, token: UInt64, didUpdate: Bool) {
        guard activeTaskToken == token else { return }
        if activeTaskKey == key {
            activeTaskKey = nil
            activeTaskIsUserInitiated = false
            activeTask = nil
        }
        if didUpdate && !isMistEnabled() {
            onEnriched?()
        }
    }

    private enum FetchOutcome<Value: Sendable>: Sendable {
        case found(Value)
        case notFound
        case blockedByPolicy
    }

    private struct LyricsFetchResult: Sendable {
        let lyrics: [JadeMediaDeckLyricEntry]
        let durationSeconds: Double?
    }

    private struct ArtworkFetchResult: Sendable {
        let artwork: MediaArtworkProcessor.ProcessedArtwork
        let durationSeconds: Double?
    }

    private static func isPolicyBlock(_ error: Error) -> Bool {
        guard let networkError = error as? PluginNetworkError else { return false }
        switch networkError {
        case .backgroundRequestDisallowed,
             .blockedByMistShield,
             .networkDisabledByUser,
             .safeModeBlocked,
             .domainNotAuthorized:
            return true
        default:
            return false
        }
    }

    private func performFetch(
        query: QingyinMetadataQuery,
        broker: any PluginNetworkBroker,
        fetchLyrics: Bool,
        fetchArtwork: Bool,
        isUserInitiated: Bool
    ) async -> Bool {
        guard !Task.isCancelled, !isMistEnabled() else { return false }

        async let fetchedLyrics: FetchOutcome<LyricsFetchResult> = fetchLyrics
            ? Self.fetchLyricsFromLRCLIB(query: query, broker: broker, isUserInitiated: isUserInitiated)
            : .notFound
        async let fetchedArtwork: FetchOutcome<ArtworkFetchResult> = fetchArtwork
            ? Self.fetchArtworkFromDeezer(query: query, broker: broker, isUserInitiated: isUserInitiated)
            : .notFound

        let lyricsOutcome = await fetchedLyrics
        let artworkOutcome = await fetchedArtwork
        guard !Task.isCancelled, !isMistEnabled() else { return false }

        let now = nowProvider()
        var didChange = false
        var entry = cacheByKey[query.cacheKey] ?? QingyinCachedOnlineMetadata(
            cacheKey: query.cacheKey,
            artworkBase64: nil,
            artworkDominantHex: nil,
            durationSeconds: nil,
            lyrics: [],
            cachedAt: now,
            lastAccessedAt: now
        )

        if fetchLyrics {
            switch lyricsOutcome {
            case .found(let result) where !result.lyrics.isEmpty:
                entry.lyrics = Array(result.lyrics.prefix(Self.maxLyricLines))
                if let dur = result.durationSeconds, dur.isFinite, dur > 0 {
                    entry.durationSeconds = dur
                }
                negativeLyricsCooldown.removeValue(forKey: query.cacheKey)
                didChange = true
            case .found, .notFound:
                negativeLyricsCooldown[query.cacheKey] = now
            case .blockedByPolicy:
                // Never poison the 15-minute not-found cooldown when a background fetch was simply policy-blocked.
                break
            }
        }

        if fetchArtwork {
            switch artworkOutcome {
            case .found(let result)
                where !result.artwork.base64JPEG.isEmpty
                    && result.artwork.base64JPEG.count <= Self.maxArtworkBase64Length:
                entry.artworkBase64 = result.artwork.base64JPEG
                entry.artworkDominantHex = result.artwork.ambientHex
                if let dur = result.durationSeconds, dur.isFinite, dur > 0 {
                    entry.durationSeconds = entry.durationSeconds ?? dur
                }
                negativeArtworkCooldown.removeValue(forKey: query.cacheKey)
                didChange = true
            case .found, .notFound:
                negativeArtworkCooldown[query.cacheKey] = now
            case .blockedByPolicy:
                break
            }
        }

        if didChange {
            entry.lastAccessedAt = now
            cacheByKey[query.cacheKey] = entry
            pruneCacheIfNeeded()
            await persistCache()
        }
        return didChange
    }

    // MARK: - LRCLIB Lyrics Client (`lrclib.net`)

    private static func fetchLyricsFromLRCLIB(
        query: QingyinMetadataQuery,
        broker: any PluginNetworkBroker,
        isUserInitiated: Bool
    ) async -> FetchOutcome<LyricsFetchResult> {
        var exactFallback: (score: Int, result: LyricsFetchResult)?

        // 1. Exact lookup when artist is known.
        // Only short-circuit when the exact match provides synced lyrics within acceptable duration tolerance;
        // otherwise retain it as a fallback and query `/api/search` for a duration-matched synced version.
        if !query.artist.isEmpty, let getURL = buildLRCLIBGetURL(query: query) {
            do {
                let response = try await broker.send(
                    PluginHTTPRequest(
                        url: getURL,
                        method: .get,
                        headers: [
                            "Accept": "application/json",
                            "User-Agent": userAgent
                        ],
                        timeoutSeconds: requestTimeoutSeconds,
                        isUserInitiated: isUserInitiated
                    )
                )
                if response.statusCode == 200,
                   let record = try? JSONDecoder().decode(LrcLibRecord.self, from: response.body),
                   let parsed = parseLyrics(from: record), !parsed.isEmpty {
                    let result = LyricsFetchResult(lyrics: parsed, durationSeconds: record.duration)
                    let hasSynced = parsed.contains(where: { $0.time != nil })
                    let durationDelta = Self.durationDelta(wanted: query.durationSeconds, actual: record.duration)
                    let isDurationTight = durationDelta.map { $0 <= 10 } ?? true
                    if hasSynced && isDurationTight {
                        return .found(result)
                    }
                    if !(hasSynced && (durationDelta ?? 0) > 35) {
                        exactFallback = (Self.scoreLRCLIBCandidate(record: record, entries: parsed, query: query), result)
                    }
                }
            } catch {
                if isPolicyBlock(error) { return .blockedByPolicy }
            }
        }

        guard !Task.isCancelled else { return exactFallback.map { .found($0.result) } ?? .notFound }

        // 2. Fallback search lookup (supports artist-less browser titles, alternate spellings, and synced upgrades).
        guard let searchURL = buildLRCLIBSearchURL(query: query) else {
            return exactFallback.map { .found($0.result) } ?? .notFound
        }
        let response: PluginHTTPResponse
        do {
            response = try await broker.send(
                PluginHTTPRequest(
                    url: searchURL,
                    method: .get,
                    headers: [
                        "Accept": "application/json",
                        "User-Agent": userAgent
                    ],
                    timeoutSeconds: requestTimeoutSeconds,
                    isUserInitiated: isUserInitiated
                )
            )
        } catch {
            if let fallback = exactFallback { return .found(fallback.result) }
            return isPolicyBlock(error) ? .blockedByPolicy : .notFound
        }
        guard response.statusCode == 200,
              let records = try? JSONDecoder().decode([LrcLibRecord].self, from: response.body),
              !records.isEmpty else {
            return exactFallback.map { .found($0.result) } ?? .notFound
        }

        var ranked: [(score: Int, result: LyricsFetchResult)] = records
            .filter { $0.instrumental != true }
            .compactMap { record -> (score: Int, result: LyricsFetchResult)? in
                guard let entries = parseLyrics(from: record), !entries.isEmpty else { return nil }
                let hasSynced = entries.contains(where: { $0.time != nil })
                if hasSynced,
                   let delta = Self.durationDelta(wanted: query.durationSeconds, actual: record.duration),
                   delta > 35 {
                    // Reject wildly different cuts/live edits whose synced timestamps would drift badly.
                    return nil
                }
                let score = Self.scoreLRCLIBCandidate(record: record, entries: entries, query: query)
                return (score, LyricsFetchResult(lyrics: entries, durationSeconds: record.duration))
            }

        if let exactFallback {
            ranked.append(exactFallback)
        }
        ranked.sort { $0.score > $1.score }

        if let best = ranked.first?.result {
            return .found(best)
        }
        return .notFound
    }

    private static func durationDelta(wanted: Int?, actual: Double?) -> Double? {
        guard let wanted, wanted > 0, let actual, actual.isFinite, actual > 0 else { return nil }
        return abs(Double(wanted) - actual)
    }

    private static func scoreLRCLIBCandidate(
        record: LrcLibRecord,
        entries: [JadeMediaDeckLyricEntry],
        query: QingyinMetadataQuery
    ) -> Int {
        var score = 0
        if entries.contains(where: { $0.time != nil }) {
            score += 100
        }
        if let recTitle = record.trackName?.lowercased() {
            let target = query.title.lowercased()
            if recTitle == target { score += 50 }
            else if recTitle.contains(target) || target.contains(recTitle) { score += 25 }
        }
        if !query.artist.isEmpty, let recArtist = record.artistName?.lowercased() {
            let targetArtist = query.artist.lowercased()
            if recArtist == targetArtist { score += 40 }
            else if recArtist.contains(targetArtist) || targetArtist.contains(recArtist) { score += 20 }
        }
        if let delta = durationDelta(wanted: query.durationSeconds, actual: record.duration) {
            if delta <= 2 { score += 55 }
            else if delta <= 5 { score += 35 }
            else if delta <= 10 { score += 15 }
            else if delta <= 20 { score -= 30 }
            else { score -= 120 }
        }
        return score
    }

    private static func buildLRCLIBGetURL(query: QingyinMetadataQuery) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = QingyinOnlineNetworkPolicy.lrclibHost
        components.path = "/api/get"
        var items: [URLQueryItem] = [
            URLQueryItem(name: "track_name", value: query.title),
            URLQueryItem(name: "artist_name", value: query.artist)
        ]
        if !query.album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: query.album))
        }
        if let duration = query.durationSeconds {
            items.append(URLQueryItem(name: "duration", value: String(duration)))
        }
        components.queryItems = items
        return components.url
    }

    private static func buildLRCLIBSearchURL(query: QingyinMetadataQuery) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = QingyinOnlineNetworkPolicy.lrclibHost
        components.path = "/api/search"
        let searchTerm = query.artist.isEmpty ? query.title : "\(query.title) \(query.artist)"
        components.queryItems = [URLQueryItem(name: "q", value: searchTerm)]
        return components.url
    }

    private static func parseLyrics(from record: LrcLibRecord) -> [JadeMediaDeckLyricEntry]? {
        if let synced = record.syncedLyrics,
           !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = MediaLyricsEngine.parse(synced)
            if !parsed.isEmpty { return parsed }
        }
        if let plain = record.plainLyrics,
           !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = MediaLyricsEngine.parse(plain)
            if !parsed.isEmpty { return parsed }
        }
        return nil
    }

    // MARK: - Deezer Artwork Client (`api.deezer.com` + `cdn-images.dzcdn.net`)

    private static func fetchArtworkFromDeezer(
        query: QingyinMetadataQuery,
        broker: any PluginNetworkBroker,
        isUserInitiated: Bool
    ) async -> FetchOutcome<ArtworkFetchResult> {
        var searchTerms: [String] = []
        if !query.artist.isEmpty {
            searchTerms.append("\(query.title) \(query.artist)")
            let primaryArtist = query.artist
                .split(whereSeparator: { "/、,&".contains($0) })
                .first
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            if !primaryArtist.isEmpty && primaryArtist != query.artist {
                searchTerms.append("\(query.title) \(primaryArtist)")
            }
        }
        searchTerms.append(query.title)

        var matchedTracks: [DeezerSearchResponse.Track] = []
        for term in searchTerms {
            guard !Task.isCancelled else { return .notFound }
            guard let searchURL = buildDeezerSearchURL(searchTerm: term) else { continue }
            let searchResponse: PluginHTTPResponse
            do {
                searchResponse = try await broker.send(
                    PluginHTTPRequest(
                        url: searchURL,
                        method: .get,
                        headers: [
                            "Accept": "application/json",
                            "User-Agent": userAgent
                        ],
                        timeoutSeconds: requestTimeoutSeconds,
                        isUserInitiated: isUserInitiated
                    )
                )
            } catch {
                if isPolicyBlock(error) { return .blockedByPolicy }
                continue
            }
            guard searchResponse.statusCode == 200,
                  let payload = try? JSONDecoder().decode(DeezerSearchResponse.self, from: searchResponse.body),
                  let tracks = payload.data, !tracks.isEmpty else {
                continue
            }
            matchedTracks = tracks
            break
        }

        guard !matchedTracks.isEmpty,
              let best = pickBestMatch(from: matchedTracks, query: query) else {
            return .notFound
        }
        guard !Task.isCancelled else { return .notFound }

        let imageResponse: PluginHTTPResponse
        do {
            imageResponse = try await broker.send(
                PluginHTTPRequest(
                    url: best.url,
                    method: .get,
                    headers: [
                        "Accept": "image/jpeg,image/png,image/*",
                        "User-Agent": userAgent
                    ],
                    timeoutSeconds: requestTimeoutSeconds,
                    isUserInitiated: isUserInitiated
                )
            )
        } catch {
            return isPolicyBlock(error) ? .blockedByPolicy : .notFound
        }
        guard imageResponse.statusCode == 200, !imageResponse.body.isEmpty,
              let processed = MediaArtworkProcessor.process(rawData: imageResponse.body, maxDimension: 160) else {
            return .notFound
        }

        return .found(ArtworkFetchResult(artwork: processed, durationSeconds: best.durationSeconds))
    }

    private static func buildDeezerSearchURL(searchTerm: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = QingyinOnlineNetworkPolicy.deezerSearchHost
        components.path = "/search"
        components.queryItems = [
            URLQueryItem(name: "q", value: searchTerm),
            URLQueryItem(name: "limit", value: "5")
        ]
        return components.url
    }

    private static func pickBestMatch(
        from tracks: [DeezerSearchResponse.Track],
        query: QingyinMetadataQuery
    ) -> (url: URL, durationSeconds: Double?)? {
        let wantedTitle = query.title.lowercased()
        let wantedArtist = query.artist.lowercased()

        let ranked = tracks.compactMap { track -> (score: Int, url: URL, durationSeconds: Double?)? in
            let candidateStrings = [track.album?.cover_medium, track.album?.cover_big, track.album?.cover]
            guard let validURL = candidateStrings
                .compactMap({ $0 })
                .compactMap(validatedArtworkURL(from:))
                .first else {
                return nil
            }
            var score = 0
            if let t = track.title?.lowercased() {
                if t == wantedTitle { score += 50 }
                else if t.contains(wantedTitle) || wantedTitle.contains(t) { score += 25 }
            }
            if !wantedArtist.isEmpty, let a = track.artist?.name?.lowercased() {
                if a == wantedArtist { score += 40 }
                else if a.contains(wantedArtist) || wantedArtist.contains(a) { score += 20 }
            }
            if let wantedDuration = query.durationSeconds, let actual = track.duration {
                let delta = abs(wantedDuration - actual)
                if delta <= 5 { score += 20 }
                else if delta > 30 { score -= 15 }
            }
            let duration = track.duration.flatMap { $0 > 0 ? Double($0) : nil }
            return (score, validURL, duration)
        }
        .sorted { $0.score > $1.score }

        guard let top = ranked.first else { return nil }
        return (top.url, top.durationSeconds)
    }

    private static func validatedArtworkURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              url.host?.lowercased() == QingyinOnlineNetworkPolicy.deezerArtworkHost else {
            return nil
        }
        return url
    }

    // MARK: - Snapshot Merge & Bounded Cache Persistence

    private static func snapshotNeedsArtwork(_ snapshot: MediaPlaybackSnapshot) -> Bool {
        guard let art = snapshot.artworkBase64, !art.isEmpty else { return true }
        return snapshot.isAppIconFallback
    }

    private static func areCachedLyricsDurationCompatible(
        snapshotDuration: Double?,
        metadata: QingyinCachedOnlineMetadata
    ) -> Bool {
        guard metadata.lyrics.contains(where: { $0.time != nil }),
              let snapDur = snapshotDuration, snapDur.isFinite, snapDur > 0,
              let cachedDur = metadata.durationSeconds, cachedDur.isFinite, cachedDur > 0 else {
            return true
        }
        return abs(snapDur - cachedDur) <= 15
    }

    private static func merge(
        snapshot: MediaPlaybackSnapshot,
        metadata: QingyinCachedOnlineMetadata
    ) -> MediaPlaybackSnapshot {
        let replaceArtwork = snapshotNeedsArtwork(snapshot) && metadata.hasArtwork
        let replaceLyrics = snapshot.lyrics.isEmpty
            && metadata.hasLyrics
            && areCachedLyricsDurationCompatible(snapshotDuration: snapshot.duration, metadata: metadata)
        let replaceDuration = (snapshot.duration ?? 0) <= 0 && metadata.hasDuration
        guard replaceArtwork || replaceLyrics || replaceDuration else { return snapshot }

        return MediaPlaybackSnapshot(
            player: snapshot.player,
            state: snapshot.state,
            trackTitle: snapshot.trackTitle,
            artist: snapshot.artist,
            album: snapshot.album,
            automationState: snapshot.automationState,
            sourceBundleID: snapshot.sourceBundleID,
            sourceAppName: snapshot.sourceAppName,
            sourceAppPath: snapshot.sourceAppPath,
            duration: replaceDuration ? metadata.durationSeconds : snapshot.duration,
            position: snapshot.position,
            positionCapturedAt: snapshot.positionCapturedAt,
            artworkBase64: replaceArtwork ? metadata.artworkBase64 : snapshot.artworkBase64,
            artworkDominantHex: replaceArtwork ? (metadata.artworkDominantHex ?? snapshot.artworkDominantHex) : snapshot.artworkDominantHex,
            isAppIconFallback: replaceArtwork ? false : snapshot.isAppIconFallback,
            lyrics: replaceLyrics ? metadata.lyrics : snapshot.lyrics,
            supportsSeek: snapshot.supportsSeek,
            supportsTransport: snapshot.supportsTransport,
            playbackMode: snapshot.playbackMode
        )
    }

    private func isInCooldown(_ failedAt: Date?, now: Date) -> Bool {
        guard let failedAt else { return false }
        return now.timeIntervalSince(failedAt) < Self.negativeCooldownSeconds
    }

    private func loadCacheIfNeeded() async {
        guard !cacheLoaded else { return }
        cacheLoaded = true
        guard let dataDirectory,
              let data = try? await dataDirectory.readFile(relativePath: Self.cacheFileName),
              let envelope = try? JSONDecoder().decode(CacheEnvelope.self, from: data) else {
            return
        }
        var loaded: [String: QingyinCachedOnlineMetadata] = [:]
        for item in envelope.entries.prefix(Self.maxCachedTracks) {
            loaded[item.cacheKey] = item
        }
        cacheByKey = loaded
    }

    private func pruneCacheIfNeeded() {
        guard cacheByKey.count > Self.maxCachedTracks else { return }
        let sortedKeys = cacheByKey.values
            .sorted { $0.lastAccessedAt > $1.lastAccessedAt }
            .prefix(Self.maxCachedTracks)
            .map(\.cacheKey)
        let keep = Set(sortedKeys)
        cacheByKey = cacheByKey.filter { keep.contains($0.key) }
    }

    private func persistCache() async {
        guard let dataDirectory else { return }
        let sorted = cacheByKey.values.sorted { $0.lastAccessedAt > $1.lastAccessedAt }
        let envelope = CacheEnvelope(version: 1, entries: Array(sorted.prefix(Self.maxCachedTracks)))
        guard let data = try? JSONEncoder().encode(envelope) else { return }
        try? await dataDirectory.writeFile(data, relativePath: Self.cacheFileName)
    }
}
