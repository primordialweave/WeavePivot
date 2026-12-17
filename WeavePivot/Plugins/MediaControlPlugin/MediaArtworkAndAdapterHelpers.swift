import AppKit
import ApplicationServices
import AVFoundation
import Foundation
import os
import SQLite3
import WeavePluginKit

/// Local offline artwork thumbnail encoder & warm ambient-hex extractor (zero network).
public enum MediaArtworkProcessor {
    public struct ProcessedArtwork: Sendable, Equatable {
        public let base64JPEG: String
        public let ambientHex: String?
    }

    public static func process(rawData: Data, maxDimension: CGFloat = 160) -> ProcessedArtwork? {
        guard !rawData.isEmpty,
              let image = NSImage(data: rawData),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        let srcW = CGFloat(cgImage.width)
        let srcH = CGFloat(cgImage.height)
        guard srcW > 0, srcH > 0 else { return nil }

        let scale = min(1.0, maxDimension / max(srcW, srcH))
        let dstW = max(1, Int((srcW * scale).rounded()))
        let dstH = max(1, Int((srcH * scale).rounded()))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: dstW,
            pixelsHigh: dstH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            NSGraphicsContext.current?.cgContext.draw(cgImage, in: CGRect(x: 0, y: 0, width: dstW, height: dstH))
        }
        NSGraphicsContext.restoreGraphicsState()

        guard let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.78]) else {
            return nil
        }
        let hex = extractAmbientHex(from: rep)
        return ProcessedArtwork(base64JPEG: jpegData.base64EncodedString(), ambientHex: hex)
    }

    /// Samples a sparse 8×8 grid of pixels and derives a pleasant ambient aura hex harmonized with dark obsidian.
    private static func extractAmbientHex(from rep: NSBitmapImageRep) -> String? {
        let w = rep.pixelsWide
        let h = rep.pixelsHigh
        guard w >= 4, h >= 4 else { return nil }

        var sumR: Double = 0
        var sumG: Double = 0
        var sumB: Double = 0
        var weightSum: Double = 0

        for gx in 1...6 {
            for gy in 1...6 {
                let x = min(w - 1, (w * gx) / 7)
                let y = min(h - 1, (h * gy) / 7)
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let r = Double(color.redComponent)
                let g = Double(color.greenComponent)
                let b = Double(color.blueComponent)
                let maxC = max(r, max(g, b))
                let minC = min(r, min(g, b))
                let sat = maxC > 0 ? (maxC - minC) / maxC : 0
                let weight = 0.25 + sat * 1.4
                sumR += r * weight
                sumG += g * weight
                sumB += b * weight
                weightSum += weight
            }
        }

        guard weightSum > 0 else { return nil }
        var r = sumR / weightSum
        var g = sumG / weightSum
        var b = sumB / weightSum

        // Lift overly dark covers slightly so the ambient aura remains luminous on obsidian surfaces.
        let luma = 0.299 * r + 0.587 * g + 0.114 * b
        if luma < 0.28 {
            let boost = 0.28 / max(0.06, luma)
            r = min(0.92, r * boost)
            g = min(0.92, g * boost)
            b = min(0.92, b * boost)
        }

        let ri = max(0, min(255, Int((r * 255).rounded())))
        let gi = max(0, min(255, Int((g * 255).rounded())))
        let bi = max(0, min(255, Int((b * 255).rounded())))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}

/// Pure track-title cleaner for browser tabs and player window titles (YouTube, Bilibili, Spotify Web, NetEase, QQ).
public enum BrowserAudioTitleParser {
    private static let platformSuffixes: [(suffix: String, platform: String)] = [
        (" - YouTube Music", "YouTube Music"),
        (" - YouTube", "YouTube"),
        ("_哔哩哔哩_bilibili", "Bilibili"),
        (" - 哔哩哔哩", "Bilibili"),
        ("_bilibili", "Bilibili"),
        (" - 网易云音乐", "网易云音乐"),
        (" - QQ音乐", "QQ音乐"),
        (" - Apple Music", "Apple Music"),
        (" • Spotify", "Spotify Web"),
        (" - Spotify", "Spotify Web"),
        (" | Spotify", "Spotify Web"),
        (" - SoundCloud", "SoundCloud"),
        (" | 喜马拉雅", "喜马拉雅"),
        (" - 小宇宙", "小宇宙"),
        (" - Twitch", "Twitch")
    ]

    public static func parse(rawTitle: String, fallbackSourceName: String) -> (title: String, subtitle: String) {
        var cleaned = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading unread/notification counters like "(3) Song Name - YouTube"
        if cleaned.hasPrefix("("), let closeIdx = cleaned.firstIndex(of: ")") {
            let inside = cleaned[cleaned.index(after: cleaned.startIndex)..<closeIdx]
            if !inside.isEmpty, inside.allSatisfy({ $0.isNumber || $0 == "+" }) {
                cleaned = String(cleaned[cleaned.index(after: closeIdx)...]).trimmingCharacters(in: .whitespaces)
            }
        }

        for item in platformSuffixes where cleaned.hasSuffix(item.suffix) {
            let stripped = String(cleaned.dropLast(item.suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !stripped.isEmpty {
                return (stripped, item.platform)
            }
        }

        return (cleaned.isEmpty ? fallbackSourceName : cleaned, fallbackSourceName)
    }

    private static let axIPCQueue = DispatchQueue(
        label: "com.willxue.pw.weavepivot.media.axtitle",
        qos: .utility
    )
    private static let axMessagingTimeoutSeconds: Float = 0.2

    /// Offloads passive Accessibility window-title IPC off the Swift cooperative thread pool onto a
    /// dedicated utility queue with bounded Mach messaging timeout.
    public static func passiveWindowTitleAsync(for pid: pid_t) async -> String? {
        guard pid > 0, AXIsProcessTrusted() else { return nil }
        return await withCheckedContinuation { continuation in
            axIPCQueue.async {
                continuation.resume(returning: passiveWindowTitle(for: pid))
            }
        }
    }

    /// Reads the focused or first window title of a process ONLY if Accessibility is already granted (zero prompts).
    public static func passiveWindowTitle(for pid: pid_t) -> String? {
        guard pid > 0, AXIsProcessTrusted() else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeoutSeconds)

        var focusedWindow: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindow) == .success,
           let winRef = focusedWindow,
           CFGetTypeID(winRef) == AXUIElementGetTypeID() {
            let windowElement = unsafeDowncast(winRef, to: AXUIElement.self)
            AXUIElementSetMessagingTimeout(windowElement, axMessagingTimeoutSeconds)
            if let title = axTitle(of: windowElement) {
                return title
            }
        }

        var windowsValue: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
           let windows = windowsValue as? [AXUIElement] {
            for win in windows {
                AXUIElementSetMessagingTimeout(win, axMessagingTimeoutSeconds)
                if let title = axTitle(of: win) {
                    return title
                }
            }
        }
        return nil
    }

    private static func axTitle(of element: AXUIElement) -> String? {
        var titleValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleValue) == .success,
              let title = titleValue as? String else {
            return nil
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Best-effort, 100% read-only local SQLite adapter for NetEase Cloud Music macOS (`com.netease.163music`).
/// Gracefully returns `nil` when NetEase is not installed or its container is unreadable.
public enum NetEaseLocalAdapter {
    public struct TrackMetadata: Sendable, Equatable {
        public let title: String
        public let artist: String?
        public let album: String?
        public let duration: Double?
    }

    public static func latestHistoryTrack() -> TrackMetadata? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent("Library/Containers/com.netease.163music/Data/Documents/storage/sqlite_storage.sqlite3"),
            home.appendingPathComponent("Library/Containers/com.netease.163music/Data/Documents/storage/webdb.dat")
        ]

        for dbURL in candidates where FileManager.default.isReadableFile(atPath: dbURL.path) {
            if let track = queryLatestTrack(from: dbURL.path) {
                return track
            }
        }
        return nil
    }

    private static func queryLatestTrack(from dbPath: String) -> TrackMetadata? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }

        let sql = "SELECT jsonStr FROM historyTracks ORDER BY playTime DESC LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW,
              let cString = sqlite3_column_text(stmt, 0) else {
            return nil
        }
        let jsonString = String(cString: cString)
        return parseHistoryTrackJSON(jsonString)
    }

    /// Pure testable parser for NetEase `historyTracks.jsonStr`.
    public static func parseHistoryTrackJSON(_ jsonString: String) -> TrackMetadata? {
        guard let data = jsonString.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let title = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return nil }

        let artists: [String] = (object["artists"] as? [[String: Any]] ?? [])
            .compactMap { ($0["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let artistString = artists.isEmpty ? nil : artists.joined(separator: " / ")

        let album = ((object["album"] as? [String: Any])?["name"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let rawDuration = (object["duration"] as? Double)
            ?? (object["duration"] as? Int).map(Double.init)
        let durationSeconds: Double? = rawDuration.map { $0 > 1000 ? $0 / 1000.0 : $0 }

        return TrackMetadata(
            title: title,
            artist: artistString,
            album: album?.isEmpty == true ? nil : album,
            duration: durationSeconds
        )
    }
}

/// Deterministic organic acoustic waveform generator seeded by track identity so every song shows
/// a cohesive, stable waveform contour without random jitter between renders.
public enum MediaWaveformGenerator {
    public static func seeds(for key: String, count: Int = 28) -> [Double] {
        guard count > 0 else { return [] }
        var state: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 {
            state ^= UInt64(byte)
            state &*= 0x100000001b3
        }
        if state == 0 { state = 0x9e3779b97f4a7c15 }

        return (0..<count).map { index in
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            let raw = Double(state % 1000) / 1000.0
            // Apply a natural musical arch envelope (taller in center, tapered edges).
            let normX = Double(index) / Double(max(1, count - 1))
            let arch = 0.62 + 0.38 * sin(normX * .pi)
            return max(0.24, min(0.98, (0.28 + raw * 0.70) * arch))
        }
    }
}

/// 100% offline public-API (`AVFoundation`) embedded cover artwork & lyrics extractor for local audio files
/// (direct `localTrackPath` or shallow-matched downloaded files under `~/Music/`). Zero network calls (`BKD-04`).
public enum LocalAudioMetadataExtractor {
    public struct ExtractedMetadata: Sendable, Equatable {
        public let artwork: MediaArtworkProcessor.ProcessedArtwork?
        public let embeddedLyrics: String?
    }

    private static let supportedAudioExtensions: Set<String> = [
        "mp3", "m4a", "flac", "alac", "aac", "wav", "aiff", "aif", "ogg"
    ]

    public static func extract(
        localTrackPath: String?,
        trackTitle: String,
        artist: String?,
        searchDirectories: [URL]? = nil
    ) async -> ExtractedMetadata? {
        let resolvedURL: URL?
        if let localTrackPath, !localTrackPath.isEmpty,
           FileManager.default.isReadableFile(atPath: localTrackPath) {
            resolvedURL = URL(fileURLWithPath: localTrackPath)
        } else {
            let dirs = searchDirectories ?? defaultLocalAudioDirectories()
            resolvedURL = findLocalAudioFile(trackTitle: trackTitle, artist: artist, in: dirs)
        }

        guard let audioURL = resolvedURL else { return nil }
        return await extractMetadata(from: audioURL)
    }

    public static func findLocalAudioFile(
        trackTitle: String,
        artist: String?,
        in directories: [URL],
        maxEntries: Int = 160
    ) -> URL? {
        let normalizedTitle = normalizeMatchToken(trackTitle)
        guard normalizedTitle.count >= 2 else { return nil }
        let normalizedArtist = artist.map(normalizeMatchToken) ?? ""

        let fm = FileManager.default
        var inspected = 0
        var partialFallback: URL?

        for root in directories {
            guard inspected < maxEntries else { break }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else { continue }

            // Bounded shallow scan (root + 1 level of subdirectories) so lookup stays instant.
            let topItems = (try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )) ?? []

            var candidates: [URL] = []
            for item in topItems {
                guard inspected < maxEntries else { break }
                let isSubdir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isSubdir {
                    let subItems = (try? fm.contentsOfDirectory(
                        at: item,
                        includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles]
                    )) ?? []
                    for sub in subItems {
                        guard inspected < maxEntries else { break }
                        inspected += 1
                        if supportedAudioExtensions.contains(sub.pathExtension.lowercased()) {
                            candidates.append(sub)
                        }
                    }
                } else {
                    inspected += 1
                    if supportedAudioExtensions.contains(item.pathExtension.lowercased()) {
                        candidates.append(item)
                    }
                }
            }

            for fileURL in candidates {
                let stem = normalizeMatchToken(fileURL.deletingPathExtension().lastPathComponent)
                guard !stem.isEmpty else { continue }
                if stem == normalizedTitle {
                    return fileURL
                }
                if !normalizedArtist.isEmpty,
                   stem.contains(normalizedTitle),
                   stem.contains(normalizedArtist) {
                    return fileURL
                }
                if partialFallback == nil, stem.contains(normalizedTitle) {
                    partialFallback = fileURL
                }
            }
        }

        return partialFallback
    }

    private static func extractMetadata(from url: URL) async -> ExtractedMetadata? {
        let asset = AVURLAsset(url: url)

        var processedArtwork: MediaArtworkProcessor.ProcessedArtwork?
        if let commonItems = try? await asset.load(.commonMetadata) {
            for item in commonItems where item.commonKey == .commonKeyArtwork {
                if let data = try? await item.load(.dataValue),
                   let processed = MediaArtworkProcessor.process(rawData: data) {
                    processedArtwork = processed
                    break
                }
            }
        }

        var embeddedLyrics: String?
        if let allItems = try? await asset.load(.metadata) {
            for item in allItems {
                let isLyricTag: Bool = {
                    if item.keySpace == .id3,
                       let key = item.key as? String,
                       key.uppercased() == "USLT" || key.uppercased() == "SYLT" {
                        return true
                    }
                    if item.identifier == .id3MetadataUnsynchronizedLyric ||
                        item.identifier == .iTunesMetadataLyrics {
                        return true
                    }
                    if let key = item.key as? String {
                        let lower = key.lowercased()
                        return lower == "lyrics" || lower == "unsyncedlyrics" || lower == "©lyr"
                    }
                    return false
                }()
                if isLyricTag,
                   let value = try? await item.load(.stringValue) {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        embeddedLyrics = trimmed
                        break
                    }
                }
            }
        }

        guard processedArtwork != nil || embeddedLyrics != nil else { return nil }
        return ExtractedMetadata(artwork: processedArtwork, embeddedLyrics: embeddedLyrics)
    }

    private static func defaultLocalAudioDirectories() -> [URL] {
        let music = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        return [
            music.appendingPathComponent("网易云音乐"),
            music.appendingPathComponent("QQ音乐"),
            music.appendingPathComponent("Music/Media.localized/Music"),
            music
        ]
    }

    private static func normalizeMatchToken(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

/// Pure, passive public-API (`AXUIElement` + `CGWindowListCopyWindowInfo`) player-bar metadata reader
/// for non-AppleScript desktop players such as NetEase Cloud Music (`com.netease.163music`),
/// QQ Music (`com.tencent.QQMusicMac`), Electron/CEF music apps, and web players.
/// Zero private frameworks, zero permission prompts (`AXIsProcessTrusted()` checked passively).
public enum PlayerAccessibilityMetadataReader {
    public struct ElementSample: Sendable, Equatable {
        public let role: String
        public let text: String
        public let x: Double
        public let y: Double
        public let sliderValue: Double?
        public let sliderMin: Double?
        public let sliderMax: Double?

        public init(
            role: String,
            text: String,
            x: Double = 0,
            y: Double = 0,
            sliderValue: Double? = nil,
            sliderMin: Double? = nil,
            sliderMax: Double? = nil
        ) {
            self.role = role
            self.text = text
            self.x = x
            self.y = y
            self.sliderValue = sliderValue
            self.sliderMin = sliderMin
            self.sliderMax = sliderMax
        }
    }

    public struct ParsedMetadata: Sendable, Equatable {
        public let title: String?
        public let artist: String?
        public let elapsedSeconds: Double?
        public let durationSeconds: Double?

        public init(
            title: String?,
            artist: String?,
            elapsedSeconds: Double? = nil,
            durationSeconds: Double? = nil
        ) {
            self.title = title
            self.artist = artist
            self.elapsedSeconds = elapsedSeconds
            self.durationSeconds = durationSeconds
        }

        public var hasTrackIdentity: Bool {
            guard let title else { return false }
            return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private static let chromiumBundleIDs: Set<String> = [
        "com.netease.163music",
        "com.google.Chrome",
        "com.citrolabs.ego.lite",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi"
    ]

    private static let ignoredChromeTokens: Set<String> = [
        "播放", "暂停", "上一首", "下一首", "上一曲", "下一曲", "停止",
        "喜欢", "取消喜欢", "收藏", "评论", "分享", "下载", "更多",
        "歌词", "词", "桌面歌词", "关闭", "最小化", "全屏", "展开", "收起",
        "标准", "极高", "无损", "sq", "hq", "hi-res", "vip", "svip", "mv",
        "音效", "鲸云音效", "银河音效", "超清母带", "沉浸环绕声", "杜比全景声",
        "一起听", "播放列表", "列表循环", "单曲循环", "随机播放", "顺序播放", "心动模式",
        "音量", "静音", "倍速", "1.0x", "1x", "搜索", "设置", "登录", "消息",
        "play", "pause", "previous", "next", "stop", "like", "unlike",
        "lyrics", "lyric", "queue", "playlist", "volume", "mute", "unmute",
        "shuffle", "repeat", "loop", "quality", "lossless", "audio", "video",
        "网易云音乐", "qq音乐", "neteasemusic", "qqmusic", "spotify", "apple music",
        "ego lite", "google chrome", "safari", "arc", "youtube", "bilibili", "哔哩哔哩"
    ]

    /// Parses a single `MM:SS` or `HH:MM:SS` clock string into seconds.
    public static func parseClockSeconds(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 9 else { return nil }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        var values: [Int] = []
        values.reserveCapacity(parts.count)
        for (idx, part) in parts.enumerated() {
            guard !part.isEmpty, part.count <= 2, part.allSatisfy(\.isNumber), let n = Int(part) else {
                return nil
            }
            if idx > 0 && (part.count != 2 || n >= 60) {
                return nil
            }
            values.append(n)
        }
        if values.count == 2 {
            return Double(values[0] * 60 + values[1])
        }
        return Double(values[0] * 3600 + values[1] * 60 + values[2])
    }

    /// Parses combined `"01:24 / 04:12"` or `"01:24/04:12"` clock pairs into `(elapsed, duration)`.
    public static func parseClockPair(_ raw: String) -> (elapsed: Double, duration: Double)? {
        let parts = raw.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2,
              let left = parseClockSeconds(String(parts[0])),
              let right = parseClockSeconds(String(parts[1])),
              right > 0 else {
            return nil
        }
        return (min(left, right), right)
    }

    /// Pure, unit-testable extractor that derives song title, artist, elapsed time, and duration
    /// from bottom-bar accessibility elements.
    public static func parseElements(
        _ elements: [ElementSample],
        appName: String
    ) -> ParsedMetadata? {
        guard !elements.isEmpty else { return nil }

        let normalizedAppName = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var elapsed: Double?
        var duration: Double?
        var standaloneClocks: [(seconds: Double, x: Double)] = []
        var sliderCandidate: (value: Double, min: Double, max: Double)?
        var textCandidates: [(text: String, role: String, x: Double, y: Double)] = []
        var seenTexts: Set<String> = []

        for item in elements {
            if item.role == "AXSlider",
               let val = item.sliderValue,
               let minV = item.sliderMin,
               let maxV = item.sliderMax,
               maxV > minV {
                // Prefer progress slider over 0..100 volume slider when a larger-range track slider exists,
                // or retain the widest slider if no duration clock overrides it.
                let span = maxV - minV
                if let existing = sliderCandidate {
                    let existingSpan = existing.max - existing.min
                    if span > existingSpan || (existingSpan <= 100 && span > 100) {
                        sliderCandidate = (val, minV, maxV)
                    }
                } else {
                    sliderCandidate = (val, minV, maxV)
                }
            }

            let cleaned = collapseSingleLine(item.text)
            guard !cleaned.isEmpty else { continue }

            if let pair = parseClockPair(cleaned) {
                elapsed = pair.elapsed
                duration = pair.duration
                continue
            }
            if let seconds = parseClockSeconds(cleaned) {
                standaloneClocks.append((seconds, item.x))
                continue
            }

            if isIgnorableChromeText(cleaned, normalizedAppName: normalizedAppName) {
                continue
            }

            let dedupe = cleaned.lowercased()
            guard seenTexts.insert(dedupe).inserted else { continue }
            textCandidates.append((cleaned, item.role, item.x, item.y))
        }

        // Resolve standalone clock pair (leftmost = elapsed, rightmost = duration; or smaller/larger when equal X).
        if duration == nil, standaloneClocks.count >= 2 {
            let sortedByX = standaloneClocks.sorted { $0.x < $1.x }
            let first = sortedByX.first!.seconds
            let last = sortedByX.last!.seconds
            if last >= first && last > 0 {
                elapsed = first
                duration = last
            } else if first > 0 {
                elapsed = min(first, last)
                duration = max(first, last)
            }
        }

        // Fallback to slider when clock labels were absent or only duration was found.
        if let slider = sliderCandidate {
            let span = slider.max - slider.min
            if duration == nil, span >= 30, span <= 7200 {
                duration = span
                elapsed = max(0, min(span, slider.value - slider.min))
            } else if elapsed == nil, let dur = duration, dur > 0, span > 0 {
                let frac = max(0, min(1, (slider.value - slider.min) / span))
                elapsed = dur * frac
            }
        }

        // Order text candidates left-to-right, top-to-bottom within the left/center player metadata region
        // (title appears first / top-left; artist appears directly below or to the right).
        let sortedText = textCandidates.sorted { lhs, rhs in
            if abs(lhs.x - rhs.x) <= 90 {
                if abs(lhs.y - rhs.y) > 4 {
                    return lhs.y < rhs.y
                }
            }
            return lhs.x < rhs.x
        }

        var title: String?
        var artist: String?

        if let first = sortedText.first {
            if let split = splitTitleAndArtist(first.text, normalizedAppName: normalizedAppName) {
                title = split.title
                artist = split.artist
            } else {
                title = first.text
            }
        }

        if artist == nil, sortedText.count >= 2 {
            for candidate in sortedText.dropFirst() {
                if candidate.text.lowercased() == title?.lowercased() { continue }
                // Keep artist physically close to the title cluster (avoid picking right-edge tooltips/badges).
                if let first = sortedText.first, abs(candidate.x - first.x) <= 280 {
                    artist = candidate.text
                    break
                }
            }
        }

        guard title != nil || elapsed != nil || duration != nil else { return nil }
        return ParsedMetadata(
            title: title,
            artist: artist,
            elapsedSeconds: elapsed,
            durationSeconds: duration
        )
    }

    private static let axIPCQueue = DispatchQueue(
        label: "com.willxue.pw.weavepivot.media.axmetadata",
        qos: .utility
    )
    private static let axMessagingTimeoutSeconds: Float = 0.2

    /// Offloads blocking `AXUIElement` player metadata traversal off Swift's cooperative thread pool
    /// onto a dedicated utility `DispatchQueue` with bounded Mach IPC timeouts.
    public static func readMetadataAsync(
        pid: pid_t,
        bundleID: String,
        fallbackAppName: String
    ) async -> ParsedMetadata? {
        guard pid > 0 else { return nil }
        return await withCheckedContinuation { continuation in
            axIPCQueue.async {
                let result = readMetadata(
                    pid: pid,
                    bundleID: bundleID,
                    fallbackAppName: fallbackAppName
                )
                continuation.resume(returning: result)
            }
        }
    }

    /// Reads real track title, artist, elapsed time, and total duration from a running desktop player
    /// using 100% public macOS APIs (`AXUIElement` when already trusted + `CGWindowListCopyWindowInfo` fallback).
    public static func readMetadata(
        pid: pid_t,
        bundleID: String,
        fallbackAppName: String
    ) -> ParsedMetadata? {
        guard pid > 0 else { return nil }
        let normalizedAppName = fallbackAppName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if AXIsProcessTrusted() {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, axMessagingTimeoutSeconds)

            // Chromium/CEF players (NetEase Cloud Music 3.x, Chrome, ego lite, Arc) lazily populate
            // their AXWebArea only once the public `AXManualAccessibility` flag is enabled.
            if chromiumBundleIDs.contains(bundleID) {
                AXUIElementSetAttributeValue(
                    appElement,
                    "AXManualAccessibility" as CFString,
                    kCFBooleanTrue
                )
            }

            // 1. Inspect bottom player bar / mini-player window AX elements (gives title + artist + real time!).
            let windows = axWindows(of: appElement)
            var bestBottomBar: ParsedMetadata?
            for window in windows {
                AXUIElementSetMessagingTimeout(window, axMessagingTimeoutSeconds)
                guard let frame = axFrame(of: window), frame.width >= 160, frame.height >= 40 else {
                    continue
                }
                let isMiniWindow = frame.height <= 240
                let bottomMinY = isMiniWindow ? frame.minY : (frame.maxY - 148)
                let samples = collectBottomBarElements(
                    from: window,
                    windowFrame: frame,
                    bottomMinY: bottomMinY,
                    isMiniWindow: isMiniWindow,
                    maxNodes: 340,
                    maxDepth: 14
                )
                if let parsed = parseElements(samples, appName: fallbackAppName) {
                    if parsed.hasTrackIdentity && parsed.durationSeconds != nil {
                        return parsed
                    }
                    if bestBottomBar == nil || (parsed.hasTrackIdentity && !(bestBottomBar?.hasTrackIdentity ?? false)) {
                        bestBottomBar = parsed
                    }
                }
            }

            // 2. Check non-generic AX window titles across all windows (catches mini-player / browser tabs).
            var windowTitleMatch: (title: String, artist: String?)?
            for window in windows {
                if let rawTitle = axStringAttribute(window, attribute: kAXTitleAttribute as CFString) {
                    if let parsed = parseNonGenericWindowTitle(rawTitle, fallbackAppName: fallbackAppName, normalizedAppName: normalizedAppName) {
                        windowTitleMatch = parsed
                        break
                    }
                }
            }

            // 3. Check app's menu bar status item (`AXExtrasMenuBar`) if present (NetEase / QQ status bar display).
            if windowTitleMatch == nil,
               let extrasTitle = readExtrasMenuBarTitle(of: appElement, fallbackAppName: fallbackAppName, normalizedAppName: normalizedAppName) {
                windowTitleMatch = extrasTitle
            }

            if let bestBottomBar {
                if bestBottomBar.hasTrackIdentity {
                    return bestBottomBar
                }
                if let win = windowTitleMatch {
                    return ParsedMetadata(
                        title: win.title,
                        artist: win.artist ?? bestBottomBar.artist,
                        elapsedSeconds: bestBottomBar.elapsedSeconds,
                        durationSeconds: bestBottomBar.durationSeconds
                    )
                }
                return bestBottomBar
            }

            if let win = windowTitleMatch {
                return ParsedMetadata(title: win.title, artist: win.artist)
            }
        }

        // 4. Public CoreGraphics fallback (works when Screen Recording is granted even without Accessibility).
        if let cgTitle = passiveCGWindowTitle(for: pid, fallbackAppName: fallbackAppName, normalizedAppName: normalizedAppName) {
            return ParsedMetadata(title: cgTitle.title, artist: cgTitle.artist)
        }

        return nil
    }

    // MARK: - Pure Text Helpers

    private static func parseNonGenericWindowTitle(
        _ rawTitle: String,
        fallbackAppName: String,
        normalizedAppName: String
    ) -> (title: String, artist: String?)? {
        let cleaned = BrowserAudioTitleParser.parse(rawTitle: rawTitle, fallbackSourceName: fallbackAppName)
        let title = collapseSingleLine(cleaned.title)
        guard !title.isEmpty,
              !isIgnorableChromeText(title, normalizedAppName: normalizedAppName) else {
            return nil
        }
        if let split = splitTitleAndArtist(title, normalizedAppName: normalizedAppName) {
            return (split.title, split.artist)
        }
        let subtitle = cleaned.subtitle != fallbackAppName ? cleaned.subtitle : nil
        return (title, subtitle)
    }

    private static func splitTitleAndArtist(
        _ raw: String,
        normalizedAppName: String
    ) -> (title: String, artist: String)? {
        for separator in [" - ", " — ", " – "] {
            if let range = raw.range(of: separator) {
                let left = collapseSingleLine(String(raw[..<range.lowerBound]))
                let right = collapseSingleLine(String(raw[range.upperBound...]))
                if left.count >= 1, right.count >= 1,
                   !isIgnorableChromeText(left, normalizedAppName: normalizedAppName),
                   !isIgnorableChromeText(right, normalizedAppName: normalizedAppName) {
                    return (left, right)
                }
            }
        }
        return nil
    }

    private static func isIgnorableChromeText(_ text: String, normalizedAppName: String) -> Bool {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty { return true }
        if lower == normalizedAppName { return true }
        if ignoredChromeTokens.contains(lower) { return true }
        // Ignore pure punctuation, counters ("999+", "10w+"), percentages ("80%"), or single symbols.
        if lower.hasSuffix("%") && lower.dropLast().allSatisfy({ $0.isNumber || $0 == "." }) {
            return true
        }
        if lower.allSatisfy({ $0.isNumber || $0 == "+" || $0 == "." || $0 == "w" || $0 == "k" || $0 == "万" || $0 == "-" || $0 == "/" }) {
            return true
        }
        if lower.count == 1 && !lower.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }) {
            return true
        }
        return false
    }

    private static func collapseSingleLine(_ raw: String) -> String {
        let replaced = raw.unicodeScalars.map { scalar -> String in
            CharacterSet.newlines.contains(scalar) ? " " : String(scalar)
        }.joined()
        return replaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Bounded Public AX Traversal

    private static func axWindows(of appElement: AXUIElement) -> [AXUIElement] {
        var result: [AXUIElement] = []
        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
           let winRef = focusedRef,
           CFGetTypeID(winRef) == AXUIElementGetTypeID() {
            let win = unsafeDowncast(winRef, to: AXUIElement.self)
            AXUIElementSetMessagingTimeout(win, axMessagingTimeoutSeconds)
            result.append(win)
        }
        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let all = windowsRef as? [AXUIElement] {
            for win in all where !result.contains(where: { CFEqual($0, win) }) {
                AXUIElementSetMessagingTimeout(win, axMessagingTimeoutSeconds)
                result.append(win)
            }
        }
        return Array(result.prefix(6))
    }

    private static func collectBottomBarElements(
        from root: AXUIElement,
        windowFrame: CGRect,
        bottomMinY: CGFloat,
        isMiniWindow: Bool,
        maxNodes: Int,
        maxDepth: Int
    ) -> [ElementSample] {
        var queue: [(element: AXUIElement, depth: Int)] = [(root, 0)]
        var head = 0
        var visited = 0
        var samples: [ElementSample] = []

        while head < queue.count && visited < maxNodes {
            let (element, depth) = queue[head]
            head += 1
            visited += 1
            AXUIElementSetMessagingTimeout(element, axMessagingTimeoutSeconds)

            let role = axStringAttribute(element, attribute: kAXRoleAttribute as CFString) ?? ""
            let frame = axFrame(of: element)

            // Prune entire subtrees positioned completely above the bottom player bar strip.
            if !isMiniWindow, depth >= 2, let frame, frame.height > 0, frame.maxY < bottomMinY - 12 {
                continue
            }

            let inPlayerZone: Bool = {
                guard let frame else { return isMiniWindow }
                if isMiniWindow { return true }
                return frame.minY >= bottomMinY - 8 && frame.maxY <= windowFrame.maxY + 24 && frame.height <= 120
            }()

            if inPlayerZone {
                if role == "AXSlider" {
                    let val = axDoubleAttribute(element, attribute: kAXValueAttribute as CFString)
                    let minV = axDoubleAttribute(element, attribute: kAXMinValueAttribute as CFString)
                    let maxV = axDoubleAttribute(element, attribute: kAXMaxValueAttribute as CFString)
                    let label = axBestText(of: element) ?? ""
                    samples.append(ElementSample(
                        role: role,
                        text: label,
                        x: Double(frame?.minX ?? 0),
                        y: Double(frame?.minY ?? 0),
                        sliderValue: val,
                        sliderMin: minV,
                        sliderMax: maxV
                    ))
                } else if role == "AXStaticText" || role == "AXLink" || role == "AXButton" || role == "AXHeading" {
                    if let text = axBestText(of: element), !text.isEmpty {
                        samples.append(ElementSample(
                            role: role,
                            text: text,
                            x: Double(frame?.minX ?? 0),
                            y: Double(frame?.minY ?? 0)
                        ))
                    }
                }
            }

            guard depth < maxDepth else { continue }
            var childrenRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
               let children = childrenRef as? [AXUIElement] {
                // Reverse-prioritize children at root/container level so bottom-docked player bars
                // (usually the last sibling in CEF/AppKit view trees!) are visited before large scroll tables.
                let ordered = (depth <= 4 && children.count > 4) ? Array(children.reversed()) : children
                for child in ordered.prefix(48) {
                    queue.append((child, depth + 1))
                }
            }
        }

        return samples
    }

    private static func readExtrasMenuBarTitle(
        of appElement: AXUIElement,
        fallbackAppName: String,
        normalizedAppName: String
    ) -> (title: String, artist: String?)? {
        var extrasRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef) == .success,
              let barRef = extrasRef,
              CFGetTypeID(barRef) == AXUIElementGetTypeID() else {
            return nil
        }
        let bar = unsafeDowncast(barRef, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(bar, axMessagingTimeoutSeconds)
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(bar, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let items = childrenRef as? [AXUIElement] else {
            return nil
        }
        for item in items.prefix(8) {
            AXUIElementSetMessagingTimeout(item, axMessagingTimeoutSeconds)
            if let text = axBestText(of: item),
               let parsed = parseNonGenericWindowTitle(text, fallbackAppName: fallbackAppName, normalizedAppName: normalizedAppName) {
                return parsed
            }
        }
        return nil
    }

    private static func passiveCGWindowTitle(
        for pid: pid_t,
        fallbackAppName: String,
        normalizedAppName: String
    ) -> (title: String, artist: String?)? {
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for entry in list {
            guard let ownerPID = entry[kCGWindowOwnerPID as String] as? Int32, ownerPID == pid else { continue }
            guard let name = entry[kCGWindowName as String] as? String, !name.isEmpty else { continue }
            if let parsed = parseNonGenericWindowTitle(name, fallbackAppName: fallbackAppName, normalizedAppName: normalizedAppName) {
                return parsed
            }
        }
        return nil
    }

    private static func axStringAttribute(_ element: AXUIElement, attribute: CFString) -> String? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &ref) == .success,
              let value = ref as? String else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func axDoubleAttribute(_ element: AXUIElement, attribute: CFString) -> Double? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &ref) == .success else { return nil }
        if let num = ref as? NSNumber {
            return num.doubleValue
        }
        if let str = ref as? String, let parsed = Double(str) {
            return parsed
        }
        return nil
    }

    private static func axBestText(of element: AXUIElement) -> String? {
        for attr in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            if let value = axStringAttribute(element, attribute: attr as CFString) {
                return value
            }
        }
        return nil
    }

    private static func axFrame(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(unsafeDowncast(posVal, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeDowncast(sizeVal, to: AXValue.self), .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: point, size: size)
    }
}

/// Public-API (`AXUIElement` / `AXMenuBar`) silent background playback-mode controller & reader
/// for non-AppleScript desktop players such as NetEase Cloud Music (`com.netease.163music`),
/// QQ Music (`com.tencent.QQMusicMac`), and VLC (`org.videolan.vlc`).
/// Executes `kAXPressAction` directly on the target app's native menu items without activating the app,
/// stealing focus, or moving the cursor. Strictly passive `AXIsProcessTrusted()` check (zero prompts).
public enum PlayerAccessibilityPlaybackModeController {
    public enum MenuRole: Sendable, Equatable {
        case shuffleDirect
        case shuffleOn
        case shuffleOff
        case sequential
        case repeatAll
        case repeatOne
    }

    public struct MenuEntry: Sendable, Equatable {
        public let title: String
        public let parentTitle: String?
        public let isChecked: Bool

        public init(title: String, parentTitle: String? = nil, isChecked: Bool = false) {
            self.title = title
            self.parentTitle = parentTitle
            self.isChecked = isChecked
        }
    }

    private struct ResolvedMenuItem {
        let role: MenuRole
        let element: AXUIElement
        let isChecked: Bool
    }

    private static let logger = Logger(subsystem: "com.willxue.pw.weavepivot", category: "MediaMode")

    private static let repeatContainerKeywords: Set<String> = [
        "循环播放", "循环", "播放模式", "repeat", "loop", "playback mode"
    ]

    private static let playModeSubmenuKeywords: Set<String> = [
        "播放模式", "playback mode"
    ]

    private static let shuffleContainerKeywords: Set<String> = [
        "随机播放", "随机", "shuffle", "random"
    ]

    public static func classifyMenuItem(title: String, parentTitle: String?) -> MenuRole? {
        let normTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normTitle.isEmpty else { return nil }
        let normParent = parentTitle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""

        let isUnderRepeat = repeatContainerKeywords.contains(normParent)
        let isUnderPlayMode = playModeSubmenuKeywords.contains(normParent)
        let isUnderShuffle = shuffleContainerKeywords.contains(normParent)

        if isUnderShuffle {
            if normTitle == "开" || normTitle == "开启" || normTitle == "on" || normTitle == "songs" || normTitle == "歌曲" {
                return .shuffleOn
            }
            if normTitle == "关" || normTitle == "关闭" || normTitle == "off" {
                return .shuffleOff
            }
        }

        if isUnderPlayMode && normTitle == "循环播放" {
            // QQ Music (`播放控制 -> 播放模式 -> 循环播放`) uses "循环播放" for Repeat All.
            return .repeatAll
        }

        if isUnderRepeat {
            if normTitle == "关" || normTitle == "关闭" || normTitle == "off" || normTitle == "none" || normTitle == "顺序播放" || normTitle == "顺序" {
                return .sequential
            }
            if normTitle == "单曲" || normTitle == "单曲循环" || normTitle == "one" || normTitle == "repeat one" {
                return .repeatOne
            }
            if normTitle == "全部" || normTitle == "列表" || normTitle == "列表循环" || normTitle == "全部循环" || normTitle == "all" || normTitle == "repeat all" {
                return .repeatAll
            }
            if normTitle == "随机播放" || normTitle == "随机" || normTitle == "shuffle" || normTitle == "random" {
                return .shuffleDirect
            }
        }

        // Direct top-level or submenu items with unambiguous full titles
        switch normTitle {
        case "随机播放", "shuffle", "random":
            return .shuffleDirect
        case "顺序播放", "sequential", "repeat off", "不循环":
            return .sequential
        case "列表循环", "全部循环", "repeat all", "loop all":
            return .repeatAll
        case "单曲循环", "repeat one", "loop one":
            return .repeatOne
        default:
            return nil
        }
    }

    public static func resolvePlaybackMode(from entries: [MenuEntry]) -> JadeMediaPlaybackMode? {
        var shuffleChecked = false
        var repeatOneChecked = false
        var repeatAllChecked = false
        var sequentialChecked = false

        for entry in entries where entry.isChecked {
            guard let role = classifyMenuItem(title: entry.title, parentTitle: entry.parentTitle) else { continue }
            switch role {
            case .shuffleDirect, .shuffleOn:
                shuffleChecked = true
            case .repeatOne:
                repeatOneChecked = true
            case .repeatAll:
                repeatAllChecked = true
            case .sequential:
                sequentialChecked = true
            case .shuffleOff:
                break
            }
        }

        if shuffleChecked { return .shuffle }
        if repeatOneChecked { return .repeatOne }
        if repeatAllChecked { return .repeatAll }
        if sequentialChecked { return .sequential }
        return nil
    }

    public static func readPlaybackMode(pid: pid_t) -> JadeMediaPlaybackMode? {
        guard pid > 0, AXIsProcessTrusted() else { return nil }
        let items = collectModeMenuItems(pid: pid)
        guard !items.isEmpty else { return nil }
        var shuffleChecked = false
        var repeatOneChecked = false
        var repeatAllChecked = false
        var sequentialChecked = false
        for item in items where item.isChecked {
            switch item.role {
            case .shuffleDirect, .shuffleOn: shuffleChecked = true
            case .repeatOne: repeatOneChecked = true
            case .repeatAll: repeatAllChecked = true
            case .sequential: sequentialChecked = true
            case .shuffleOff: break
            }
        }
        if shuffleChecked { return .shuffle }
        if repeatOneChecked { return .repeatOne }
        if repeatAllChecked { return .repeatAll }
        if sequentialChecked { return .sequential }
        return nil
    }

    private static let axModeQueue = DispatchQueue(
        label: "com.willxue.pw.weavepivot.media.axmode",
        qos: .utility
    )

    public static func readPlaybackModeAsync(pid: pid_t) async -> JadeMediaPlaybackMode? {
        guard pid > 0, AXIsProcessTrusted() else { return nil }
        return await withCheckedContinuation { continuation in
            axModeQueue.async {
                continuation.resume(returning: readPlaybackMode(pid: pid))
            }
        }
    }

    @discardableResult
    public static func setPlaybackMode(_ mode: JadeMediaPlaybackMode, pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        let trusted = AXIsProcessTrusted()
        guard trusted else {
            logger.notice("AX playback mode skipped: AXIsProcessTrusted=false pid=\(pid, privacy: .public) mode=\(mode.rawValue, privacy: .public)")
            return false
        }
        let items = collectModeMenuItems(pid: pid)
        guard !items.isEmpty else {
            logger.notice("AX playback mode found 0 menu items for pid=\(pid, privacy: .public) mode=\(mode.rawValue, privacy: .public)")
            return false
        }

        var lastPressError: AXError = .success
        func press(_ element: AXUIElement) -> Bool {
            let err = AXUIElementPerformAction(element, kAXPressAction as CFString)
            lastPressError = err
            return err == .success
        }

        let succeeded: Bool
        switch mode {
        case .shuffle:
            if let onItem = items.first(where: { $0.role == .shuffleOn }) {
                succeeded = onItem.isChecked ? true : press(onItem.element)
            } else if let direct = items.first(where: { $0.role == .shuffleDirect }) {
                succeeded = direct.isChecked ? true : press(direct.element)
            } else {
                succeeded = false
            }

        case .sequential, .repeatAll, .repeatOne:
            let targetRole: MenuRole = switch mode {
            case .sequential: .sequential
            case .repeatAll: .repeatAll
            case .repeatOne: .repeatOne
            case .shuffle: .shuffleDirect
            }
            var acted = false
            // If shuffle has an explicit Off submenu item and is currently On, turn it off first.
            if let shuffleOff = items.first(where: { $0.role == .shuffleOff }),
               items.contains(where: { $0.role == .shuffleOn && $0.isChecked }) {
                if press(shuffleOff.element) {
                    acted = true
                }
            }
            if let target = items.first(where: { $0.role == targetRole }) {
                if target.isChecked {
                    acted = true
                } else if press(target.element) {
                    acted = true
                }
            }
            // If shuffle is an independent toggle and remained checked after selecting repeat mode, toggle it off.
            if let directShuffle = items.first(where: { $0.role == .shuffleDirect }),
               isMenuItemChecked(directShuffle.element) {
                if press(directShuffle.element) {
                    acted = true
                }
            }
            succeeded = acted
        }

        logger.notice("AX playback mode pid=\(pid, privacy: .public) mode=\(mode.rawValue, privacy: .public) items=\(items.count, privacy: .public) ok=\(succeeded, privacy: .public) axErr=\(lastPressError.rawValue, privacy: .public)")
        return succeeded
    }

    // MARK: - Bounded AXMenuBar Inspection

    private static let axMessagingTimeoutSeconds: Float = 0.8

    private static func collectModeMenuItems(pid: pid_t) -> [ResolvedMenuItem] {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeoutSeconds)
        var menuBarRef: CFTypeRef?
        let mbErr = AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarRef)
        guard mbErr == .success,
              let menuBarVal = menuBarRef,
              CFGetTypeID(menuBarVal) == AXUIElementGetTypeID() else {
            logger.notice("AX menuBar fetch failed pid=\(pid, privacy: .public) axErr=\(mbErr.rawValue, privacy: .public)")
            return []
        }
        let menuBar = unsafeDowncast(menuBarVal, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(menuBar, axMessagingTimeoutSeconds)
        var results: [ResolvedMenuItem] = []

        func inspectMenu(_ menu: AXUIElement, parentTitle: String?, depth: Int) {
            guard depth <= 3 else { return }
            AXUIElementSetMessagingTimeout(menu, axMessagingTimeoutSeconds)
            for item in axChildren(of: menu).prefix(48) {
                let itemTitle = axTitle(of: item)
                let submenus = axChildren(of: item)
                if submenus.isEmpty {
                    if let role = classifyMenuItem(title: itemTitle, parentTitle: parentTitle) {
                        results.append(ResolvedMenuItem(
                            role: role,
                            element: item,
                            isChecked: isMenuItemChecked(item)
                        ))
                    }
                } else {
                    for submenu in submenus.prefix(2) {
                        inspectMenu(submenu, parentTitle: itemTitle, depth: depth + 1)
                    }
                }
            }
        }

        for barItem in axChildren(of: menuBar).prefix(14) {
            let barTitle = axTitle(of: barItem)
            for menu in axChildren(of: barItem).prefix(2) {
                inspectMenu(menu, parentTitle: barTitle, depth: 0)
            }
        }
        return results
    }

    private static func axChildren(of element: AXUIElement) -> [AXUIElement] {
        AXUIElementSetMessagingTimeout(element, axMessagingTimeoutSeconds)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &ref) == .success,
              let children = ref as? [AXUIElement] else {
            return []
        }
        for child in children {
            AXUIElementSetMessagingTimeout(child, axMessagingTimeoutSeconds)
        }
        return children
    }

    private static func axTitle(of element: AXUIElement) -> String {
        var ref: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &ref) == .success,
           let title = ref as? String {
            return title
        }
        return ""
    }

    private static func isMenuItemChecked(_ element: AXUIElement) -> Bool {
        var ref: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXMenuItemMarkCharAttribute as CFString, &ref) == .success,
           let mark = ref as? String,
           !mark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }
}

