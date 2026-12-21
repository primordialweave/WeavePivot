import Foundation
import WeavePluginKit

/// Pure offline LRC & plain-text lyrics parser plus local lyrics file lookup (`~/Music/Lyrics/`, sidecar `.lrc`,
/// and local read-only player caches). Zero network calls (`BKD-04`, `AGENTS.md §3`).
public enum MediaLyricsEngine {
    /// Multi-line lyric window centered on the currently active line.
    public struct LyricWindow: Sendable, Equatable {
        public let previousLines: [String]
        public let currentLine: String?
        public let nextLines: [String]
        public let activeIndex: Int?
        public let isTimed: Bool

        public init(
            previousLines: [String],
            currentLine: String?,
            nextLines: [String],
            activeIndex: Int?,
            isTimed: Bool
        ) {
            self.previousLines = previousLines
            self.currentLine = currentLine
            self.nextLines = nextLines
            self.activeIndex = activeIndex
            self.isTimed = isTimed
        }
    }

    /// Parses standard `[mm:ss.xx]` / `[mm:ss.xxx]` LRC documents (including multi-timestamp lines and `[offset:ms]`)
    /// or falls back to clean plain multi-line lyrics when no timestamps exist.
    public static func parse(_ rawText: String) -> [JadeMediaDeckLyricEntry] {
        let lines = rawText.components(separatedBy: .newlines)
        var offsetSeconds: Double = 0
        var timedEntries: [(Double, String)] = []
        var plainEntries: [String] = []

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if let parsedOffset = parseOffsetTag(trimmed) {
                offsetSeconds = parsedOffset
                continue
            }
            if isMetadataOnlyTag(trimmed) {
                continue
            }

            let (timestamps, lyricBody) = extractTimestamps(from: trimmed)
            if !timestamps.isEmpty {
                let cleanBody = lyricBody.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanBody.isEmpty else { continue }
                for ts in timestamps {
                    // Per LRC specification, positive `[offset:ms]` shifts lyrics earlier (`ts - offset`).
                    timedEntries.append((max(0, ts - offsetSeconds), cleanBody))
                }
            } else {
                plainEntries.append(trimmed)
            }
        }

        if !timedEntries.isEmpty {
            timedEntries.sort { $0.0 < $1.0 }
            return timedEntries.map { JadeMediaDeckLyricEntry(time: $0.0, text: $0.1) }
        }

        return plainEntries.map { JadeMediaDeckLyricEntry(time: nil, text: $0) }
    }

    /// Computes a multi-line lyric window centered around `position`, supporting both timed LRC tracks
    /// and proportional progress scrolling for untimed plain lyrics when `duration` is known.
    public static func lyricWindow(
        in entries: [JadeMediaDeckLyricEntry],
        at position: Double,
        duration: Double? = nil,
        beforeCount: Int = 1,
        afterCount: Int = 1
    ) -> LyricWindow {
        guard !entries.isEmpty else {
            return LyricWindow(previousLines: [], currentLine: nil, nextLines: [], activeIndex: nil, isTimed: false)
        }
        let safeBefore = max(0, beforeCount)
        let safeAfter = max(0, afterCount)
        let timed = entries.compactMap { entry -> (Double, String)? in
            guard let t = entry.time else { return nil }
            return (t, entry.text)
        }

        let orderedTexts: [String]
        let activeIndex: Int
        let isTimed: Bool

        if timed.isEmpty {
            orderedTexts = entries.map(\.text)
            isTimed = false
            if let duration, duration.isFinite, duration > 0, orderedTexts.count > 1 {
                let fraction = max(0, min(1, max(0, position) / duration))
                activeIndex = min(orderedTexts.count - 1, Int(fraction * Double(orderedTexts.count)))
            } else {
                activeIndex = 0
            }
        } else {
            orderedTexts = timed.map(\.1)
            isTimed = true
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

        let prevStart = max(0, activeIndex - safeBefore)
        let previousLines = prevStart < activeIndex ? Array(orderedTexts[prevStart..<activeIndex]) : []
        let nextStart = activeIndex + 1
        let nextEnd = min(orderedTexts.count, nextStart + safeAfter)
        let nextLines = nextStart < nextEnd ? Array(orderedTexts[nextStart..<nextEnd]) : []

        return LyricWindow(
            previousLines: previousLines,
            currentLine: orderedTexts[activeIndex],
            nextLines: nextLines,
            activeIndex: activeIndex,
            isTimed: isTimed
        )
    }

    /// Computes the `(previous, current, next)` lyric triplet for a given playback position.
    public static func activeTriplet(
        in entries: [JadeMediaDeckLyricEntry],
        at position: Double
    ) -> (previous: String?, current: String?, next: String?) {
        let window = lyricWindow(in: entries, at: position, beforeCount: 1, afterCount: 1)
        return (window.previousLines.last, window.currentLine, window.nextLines.first)
    }

    /// Discovers local offline lyrics from embedded text, a sibling `.lrc` next to the audio file,
    /// `~/Music/Lyrics/`, or local QQ Music / NetEase caches (100% read-only, zero network).
    public static func loadLocalLyrics(
        embeddedText: String? = nil,
        trackTitle: String,
        artist: String?,
        localTrackPath: String? = nil,
        playerBundleID: String? = nil,
        searchDirectories: [URL]? = nil
    ) -> [JadeMediaDeckLyricEntry] {
        if let embeddedText {
            let parsed = parse(embeddedText)
            if !parsed.isEmpty { return parsed }
        }

        if let localTrackPath, !localTrackPath.isEmpty {
            let sidecarURL = URL(fileURLWithPath: localTrackPath)
                .deletingPathExtension()
                .appendingPathExtension("lrc")
            if let parsed = readLRCFile(at: sidecarURL), !parsed.isEmpty {
                return parsed
            }
        }

        let candidates = candidateFilenames(title: trackTitle, artist: artist)
        guard !candidates.isEmpty else { return [] }

        let directories = searchDirectories ?? defaultLocalLyricsDirectories(playerBundleID: playerBundleID)
        let fm = FileManager.default
        for directory in directories {
            for filename in candidates {
                let candidateURL = directory.appendingPathComponent(filename)
                if fm.isReadableFile(atPath: candidateURL.path),
                   let parsed = readLRCFile(at: candidateURL),
                   !parsed.isEmpty {
                    return parsed
                }
            }
        }

        return []
    }

    // MARK: - Internal Helpers

    private static func readLRCFile(at url: URL) -> [JadeMediaDeckLyricEntry]? {
        guard let data = try? Data(contentsOf: url), data.count <= 512_000 else { return nil }
        if let utf8 = String(data: data, encoding: .utf8) {
            return parse(utf8)
        }
        let gbk = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        if let decoded = String(data: data, encoding: gbk) {
            return parse(decoded)
        }
        return nil
    }

    private static func defaultLocalLyricsDirectories(playerBundleID: String?) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var dirs: [URL] = [
            home.appendingPathComponent("Music/Lyrics", isDirectory: true)
        ]

        if playerBundleID == "com.tencent.QQMusicMac" {
            let qqBase = home.appendingPathComponent(
                "Library/Containers/com.tencent.QQMusicMac/Data/Library/Application Support/QQMusicMac",
                isDirectory: true
            )
            dirs.append(qqBase.appendingPathComponent("iLyricsX", isDirectory: true))
            dirs.append(qqBase.appendingPathComponent("Lyric", isDirectory: true))
        }

        if playerBundleID == "com.netease.163music" {
            let neteaseBase = home.appendingPathComponent(
                "Library/Containers/com.netease.163music/Data/Documents/storage",
                isDirectory: true
            )
            dirs.append(neteaseBase.appendingPathComponent("Lyric", isDirectory: true))
            dirs.append(neteaseBase.appendingPathComponent("Temp", isDirectory: true))
        }

        return dirs
    }

    private static func candidateFilenames(title: String, artist: String?) -> [String] {
        let cleanTitle = sanitizeFilenameComponent(title)
        guard !cleanTitle.isEmpty else { return [] }
        let cleanArtist = artist.map(sanitizeFilenameComponent).flatMap { $0.isEmpty ? nil : $0 }

        var names: [String] = []
        if let cleanArtist {
            names.append("\(cleanArtist) - \(cleanTitle).lrc")
            names.append("\(cleanTitle) - \(cleanArtist).lrc")
            names.append("\(cleanArtist)-\(cleanTitle).lrc")
            names.append("\(cleanTitle)-\(cleanArtist).lrc")
        }
        names.append("\(cleanTitle).lrc")
        return names
    }

    private static func sanitizeFilenameComponent(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\*?\"<>|")
        return raw.components(separatedBy: forbidden).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseOffsetTag(_ line: String) -> Double? {
        guard line.lowercased().hasPrefix("[offset:"), line.hasSuffix("]") else { return nil }
        let start = line.index(line.startIndex, offsetBy: 8)
        let end = line.index(before: line.endIndex)
        let raw = line[start..<end].trimmingCharacters(in: .whitespaces)
        guard let ms = Double(raw) else { return nil }
        return ms / 1000.0
    }

    private static func isMetadataOnlyTag(_ line: String) -> Bool {
        guard line.hasPrefix("["), line.hasSuffix("]") else { return false }
        let inner = line.dropFirst().dropLast()
        let lower = inner.lowercased()
        let prefixes = ["ti:", "ar:", "al:", "by:", "re:", "ve:", "length:"]
        return prefixes.contains { lower.hasPrefix($0) }
    }

    private static func extractTimestamps(from line: String) -> ([Double], String) {
        var timestamps: [Double] = []
        var cursor = line.startIndex

        while cursor < line.endIndex, line[cursor] == "[" {
            guard let closeIdx = line[cursor...].firstIndex(of: "]") else { break }
            let tokenStart = line.index(after: cursor)
            let token = String(line[tokenStart..<closeIdx])
            if let seconds = parseTimestampToken(token) {
                timestamps.append(seconds)
                cursor = line.index(after: closeIdx)
            } else {
                break
            }
        }

        let body = String(line[cursor...])
        return (timestamps, body)
    }

    private static func parseTimestampToken(_ token: String) -> Double? {
        let parts = token.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              let minutes = Double(parts[0]) else {
            return nil
        }
        let secString = parts[1].replacingOccurrences(of: ":", with: ".")
        guard let seconds = Double(secString), minutes >= 0, seconds >= 0 else {
            return nil
        }
        return minutes * 60.0 + seconds
    }
}
