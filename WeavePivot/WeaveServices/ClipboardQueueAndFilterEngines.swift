import AppKit
import CryptoKit
import Darwin
import Foundation
import ImageIO
import os
import SwiftUI
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Sequential Paste Queue (`CLP-18`)

/// Ordering strategy for the sequential Paste Stack / Queue (`CLP-18`).
public enum PasteQueueMode: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    case fifo
    case lifo

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .fifo: "clipboard.queue.mode.fifo"
        case .lifo: "clipboard.queue.mode.lifo"
        }
    }
}

/// Pure, zero-UI state machine driving WeavePivot's Sequential Paste Queue (`CLP-18`).
/// Coordinates cleanly with `ClipboardStore`, `WeaveWeftHost` (numbered pearl beads), and `IslandStageHost` (wing badge).
public struct ClipboardPasteQueue: Sendable, Equatable {
    public private(set) var isActive: Bool = false
    public var mode: PasteQueueMode = .fifo
    public var afterPasteKey: PasteQueueAfterKey = .none
    public private(set) var queuedAssetIDs: [UUID] = []

    public init(
        isActive: Bool = false,
        mode: PasteQueueMode = .fifo,
        queuedAssetIDs: [UUID] = [],
        afterPasteKey: PasteQueueAfterKey = .none
    ) {
        self.isActive = isActive
        self.mode = mode
        self.queuedAssetIDs = queuedAssetIDs
        self.afterPasteKey = afterPasteKey
    }

    public var count: Int { queuedAssetIDs.count }
    public var isEmpty: Bool { queuedAssetIDs.isEmpty }

    public mutating func setActive(_ active: Bool) {
        isActive = active
    }

    public mutating func toggleActive() {
        isActive.toggle()
    }

    public mutating func toggleMode() {
        mode = (mode == .fifo) ? .lifo : .fifo
    }

    /// Records a newly copied asset into the queue while active (moving duplicates to the back so order stays fresh).
    public mutating func recordCapturedIfActive(_ assetID: UUID) {
        guard isActive else { return }
        enqueue(assetID)
    }

    public mutating func enqueue(_ assetID: UUID) {
        queuedAssetIDs.removeAll { $0 == assetID }
        queuedAssetIDs.append(assetID)
    }

    public mutating func enqueueBatch(_ assetIDs: [UUID]) {
        for id in assetIDs {
            enqueue(id)
        }
    }

    /// Next item ID to paste according to `.fifo` (oldest queued) or `.lifo` (most recently queued).
    public var peekNext: UUID? {
        switch mode {
        case .fifo: queuedAssetIDs.first
        case .lifo: queuedAssetIDs.last
        }
    }

    /// Removes and returns the next item to emit (`⌃⇧V`).
    @discardableResult
    public mutating func popNext() -> UUID? {
        guard !queuedAssetIDs.isEmpty else { return nil }
        switch mode {
        case .fifo:
            return queuedAssetIDs.removeFirst()
        case .lifo:
            return queuedAssetIDs.removeLast()
        }
    }

    /// Skips the current head item by rotating it to the opposite end (or dropping when only 1 item remains).
    @discardableResult
    public mutating func skipNext() -> UUID? {
        guard queuedAssetIDs.count > 1 else { return popNext() }
        switch mode {
        case .fifo:
            let skipped = queuedAssetIDs.removeFirst()
            queuedAssetIDs.append(skipped)
            return skipped
        case .lifo:
            let skipped = queuedAssetIDs.removeLast()
            queuedAssetIDs.insert(skipped, at: 0)
            return skipped
        }
    }

    public mutating func remove(_ assetID: UUID) {
        queuedAssetIDs.removeAll { $0 == assetID }
    }

    public mutating func move(from sourceIndex: Int, to destinationIndex: Int) {
        guard queuedAssetIDs.indices.contains(sourceIndex),
              queuedAssetIDs.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return
        }
        let item = queuedAssetIDs.remove(at: sourceIndex)
        queuedAssetIDs.insert(item, at: destinationIndex)
    }

    public mutating func clear() {
        queuedAssetIDs.removeAll()
    }

    /// Returns the 1-based paste order (`1` = next item to paste) for each queued asset ID.
    public var ordinalByAssetID: [UUID: Int] {
        let ordered: [UUID] = (mode == .fifo) ? queuedAssetIDs : Array(queuedAssetIDs.reversed())
        var result: [UUID: Int] = [:]
        result.reserveCapacity(ordered.count)
        for (idx, id) in ordered.enumerated() {
            result[id] = idx + 1
        }
        return result
    }

    /// Circled numeral badge (`①`..`⑳`) for compact display on Golden Weft cards & rows.
    public static func circledBadge(for ordinal: Int) -> String {
        guard ordinal >= 1 else { return "" }
        if ordinal <= 20, let scalar = UnicodeScalar(0x2460 + ordinal - 1) {
            return String(scalar)
        }
        return "#\(ordinal)"
    }
}

/// Pure, bounded splitter that turns multi-line, TSV, CSV, or custom-delimited clipboard text
/// into sequential Paste Queue segments (`CLP-P1-05`).
public enum ClipboardTextSplitter {
    public static let maxSplitSegments = 128

    public static func split(
        _ text: String,
        delimiter: SplitCopyDelimiter,
        customDelimiter: String? = nil,
        trimSegments: Bool = true,
        limit: Int = maxSplitSegments
    ) -> [String] {
        guard !text.isEmpty, limit > 0 else { return [] }
        let effectiveLimit = min(max(limit, 1), maxSplitSegments)

        let rawParts: [String]
        if let custom = customDelimiter, !custom.isEmpty {
            rawParts = text.components(separatedBy: custom)
        } else {
            switch delimiter {
            case .newline:
                let normalized = text
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                rawParts = normalized.components(separatedBy: "\n")
            case .tab:
                rawParts = text.components(separatedBy: "\t")
            case .comma:
                rawParts = text
                    .replacingOccurrences(of: "，", with: ",")
                    .components(separatedBy: ",")
            }
        }

        var result: [String] = []
        result.reserveCapacity(min(rawParts.count, effectiveLimit))
        for raw in rawParts {
            let segment = trimSegments ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : raw
            guard !segment.isEmpty else { continue }
            result.append(segment)
            if result.count >= effectiveLimit {
                break
            }
        }
        return result
    }
}

// MARK: - Multi-Select Batch Merge (`CLP-19`)

public enum MergeSeparatorPreset: Hashable, Sendable, Identifiable {
    case newline
    case comma
    case space
    case custom(String)

    public var id: String {
        switch self {
        case .newline: "newline"
        case .comma: "comma"
        case .space: "space"
        case .custom(let s): "custom:\(s)"
        }
    }

    public var separatorString: String {
        switch self {
        case .newline: "\n"
        case .comma: ", "
        case .space: " "
        case .custom(let value): value
        }
    }

    public var localizationKey: String {
        switch self {
        case .newline: "clipboard.merge.newline"
        case .comma: "clipboard.merge.comma"
        case .space: "clipboard.merge.space"
        case .custom: "clipboard.merge.custom"
        }
    }
}

public enum ClipboardBatchMerger {
    public static func mergeText(from assets: [WeaveAsset], separator: String) -> String? {
        let fragments = assets.compactMap { asset -> String? in
            if let readable = asset.readableText, !readable.isEmpty {
                return readable
            }
            if let ocr = asset.ocrText, !ocr.isEmpty {
                return ocr
            }
            return nil
        }
        guard !fragments.isEmpty else { return nil }
        return fragments.joined(separator: separator)
    }
}

// MARK: - Smart Dynamic Groups (`CLP-20`)

public enum ClipboardSmartGroup: String, CaseIterable, Codable, Sendable, Equatable, Identifiable {
    case today
    case code
    case color
    case link
    case email

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .today: "clipboard.smart.today"
        case .code: "clipboard.smart.code"
        case .color: "clipboard.smart.color"
        case .link: "clipboard.smart.link"
        case .email: "clipboard.smart.email"
        }
    }

    /// Persisted `AssetSmartGroupMask` bit for content-derived smart groups (`nil` for time-relative `.today`).
    public var sqlBit: Int? {
        switch self {
        case .today: nil
        case .code: AssetSmartGroupMask.code
        case .color: AssetSmartGroupMask.color
        case .link: AssetSmartGroupMask.link
        case .email: AssetSmartGroupMask.email
        }
    }
}

public enum ClipboardSmartGroupClassifier {
    public static func matches(
        _ asset: WeaveAsset,
        group: ClipboardSmartGroup,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        switch group {
        case .today:
            return calendar.isDate(asset.updatedAt, inSameDayAs: now)
        case .color:
            return (AssetSmartGroupMask.compute(for: asset) & AssetSmartGroupMask.color) != 0
        case .link:
            return (AssetSmartGroupMask.compute(for: asset) & AssetSmartGroupMask.link) != 0
        case .email:
            return (AssetSmartGroupMask.compute(for: asset) & AssetSmartGroupMask.email) != 0
        case .code:
            return (AssetSmartGroupMask.compute(for: asset) & AssetSmartGroupMask.code) != 0
        }
    }

    /// Computes exact per-group counts across `assets` in a single pass with semantics identical to `matches(_:group:now:calendar:)`.
    public static func counts(
        for assets: [WeaveAsset],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ClipboardSmartGroup: Int] {
        var totals: [ClipboardSmartGroup: Int] = Dictionary(
            uniqueKeysWithValues: ClipboardSmartGroup.allCases.map { ($0, 0) }
        )
        for asset in assets {
            if calendar.isDate(asset.updatedAt, inSameDayAs: now) {
                totals[.today, default: 0] += 1
            }
            let mask = AssetSmartGroupMask.compute(for: asset)
            if (mask & AssetSmartGroupMask.code) != 0 { totals[.code, default: 0] += 1 }
            if (mask & AssetSmartGroupMask.color) != 0 { totals[.color, default: 0] += 1 }
            if (mask & AssetSmartGroupMask.link) != 0 { totals[.link, default: 0] += 1 }
            if (mask & AssetSmartGroupMask.email) != 0 { totals[.email, default: 0] += 1 }
        }
        return totals
    }

    public static func looksLikeCode(_ raw: String) -> Bool {
        AssetSmartGroupMask.looksLikeCode(raw)
    }
}

// MARK: - Timeline Sections, Pinyin & Regex Search, and Highlighting (`CLP-21`)

public enum ClipboardTimelineSection: String, CaseIterable, Sendable, Equatable, Identifiable {
    case pinned
    case today
    case yesterday
    case thisWeek
    case earlier

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .pinned: "clipboard.timeline.pinned"
        case .today: "clipboard.timeline.today"
        case .yesterday: "clipboard.timeline.yesterday"
        case .thisWeek: "clipboard.timeline.thisWeek"
        case .earlier: "clipboard.timeline.earlier"
        }
    }
}

public struct ClipboardTimelineBucket: Identifiable, Equatable, Sendable {
    public let section: ClipboardTimelineSection
    public let items: [WeaveAsset]
    public var id: String { section.id }

    public init(section: ClipboardTimelineSection, items: [WeaveAsset]) {
        self.section = section
        self.items = items
    }
}

public enum ClipboardTimelineGrouper {
    public static func group(
        _ items: [WeaveAsset],
        now: Date = Date(),
        calendar: Calendar = .current,
        oldestFirst: Bool = false
    ) -> [ClipboardTimelineBucket] {
        var pinned: [WeaveAsset] = []
        var today: [WeaveAsset] = []
        var yesterday: [WeaveAsset] = []
        var thisWeek: [WeaveAsset] = []
        var earlier: [WeaveAsset] = []

        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-86_400)
        let startOfWeek = calendar.date(byAdding: .day, value: -7, to: startOfToday) ?? startOfToday.addingTimeInterval(-7 * 86_400)

        for item in items {
            if item.isPinnedInClipboard {
                pinned.append(item)
            } else if item.updatedAt >= startOfToday {
                today.append(item)
            } else if item.updatedAt >= startOfYesterday {
                yesterday.append(item)
            } else if item.updatedAt >= startOfWeek {
                thisWeek.append(item)
            } else {
                earlier.append(item)
            }
        }

        let timed: [(ClipboardTimelineSection, [WeaveAsset])] = oldestFirst
            ? [(.earlier, earlier), (.thisWeek, thisWeek), (.yesterday, yesterday), (.today, today)]
            : [(.today, today), (.yesterday, yesterday), (.thisWeek, thisWeek), (.earlier, earlier)]
        let ordered: [(ClipboardTimelineSection, [WeaveAsset])] = [(.pinned, pinned)] + timed
        return ordered.compactMap { section, list in
            list.isEmpty ? nil : ClipboardTimelineBucket(section: section, items: list)
        }
    }
}

public enum ClipboardSearchMode: String, CaseIterable, Sendable, Equatable, Identifiable {
    case standard
    case regex
    case naturalLanguage

    public var id: String { rawValue }
}

/// Pure Foundation Chinese Pinyin conversion & initial extraction backed by `NSCache` (`CLP-21`).
public enum ClipboardPinyinHelper {
    private struct Token {
        let range: Range<String.Index>
        let syllable: String
        let initial: Character
    }

    private final class PinyinEntry: NSObject {
        let full: String
        let initials: String
        let tokens: [Token]
        init(full: String, initials: String, tokens: [Token]) {
            self.full = full
            self.initials = initials
            self.tokens = tokens
        }
    }

    nonisolated(unsafe) private static let cache: NSCache<NSString, PinyinEntry> = {
        let c = NSCache<NSString, PinyinEntry>()
        c.countLimit = 1024
        return c
    }()

    public static func keys(for text: String) -> (full: String, initials: String) {
        let entry = cachedEntry(for: text)
        return (entry.full, entry.initials)
    }

    public static func matchesPinyin(query: String, in text: String) -> Bool {
        let cleaned = normalizedASCIIQuery(query)
        guard !cleaned.isEmpty, containsCJK(text) else {
            return false
        }
        let pair = keys(for: text)
        return pair.initials.contains(cleaned) || pair.full.contains(cleaned)
    }

    /// Maps a Pinyin initials (`zs`) or full-Pinyin (`zhishu`) query back to matching character ranges in `text` (`CLP-21`).
    public static func matchedRanges(for query: String, in text: String) -> [Range<String.Index>] {
        let cleaned = normalizedASCIIQuery(query)
        guard !cleaned.isEmpty, containsCJK(text) else { return [] }

        let sampleEnd = text.index(text.startIndex, offsetBy: min(text.count, 192))
        let sample = String(text[..<sampleEnd])
        let entry = cachedEntry(for: sample)
        let tokens = entry.tokens
        guard !tokens.isEmpty else { return [] }

        func mapSampleRange(_ range: Range<String.Index>) -> Range<String.Index>? {
            let lowerOffset = sample.distance(from: sample.startIndex, to: range.lowerBound)
            let upperOffset = sample.distance(from: sample.startIndex, to: range.upperBound)
            guard lowerOffset >= 0, upperOffset <= text.count, lowerOffset < upperOffset else { return nil }
            let start = text.index(text.startIndex, offsetBy: lowerOffset)
            let end = text.index(text.startIndex, offsetBy: upperOffset)
            return start..<end
        }

        // 1. Prefer full-Pinyin / prefix-of-syllable matches anchored on a syllable start (`zhishu` -> `织枢`).
        var fullChars: [Character] = []
        var fullTokenIndices: [Int] = []
        var syllableStartOffsets = Set<Int>()
        for (tokenIdx, token) in tokens.enumerated() {
            syllableStartOffsets.insert(fullChars.count)
            for ch in token.syllable {
                fullChars.append(ch)
                fullTokenIndices.append(tokenIdx)
            }
        }
        let queryChars = Array(cleaned)
        if !fullChars.isEmpty && queryChars.count <= fullChars.count {
            var fullRanges: [Range<String.Index>] = []
            var pos = 0
            while pos <= fullChars.count - queryChars.count {
                if syllableStartOffsets.contains(pos),
                   Array(fullChars[pos..<(pos + queryChars.count)]) == queryChars {
                    let firstToken = fullTokenIndices[pos]
                    let lastToken = fullTokenIndices[pos + queryChars.count - 1]
                    let rawRange = tokens[firstToken].range.lowerBound..<tokens[lastToken].range.upperBound
                    if let mapped = mapSampleRange(rawRange) {
                        fullRanges.append(mapped)
                    }
                    pos += queryChars.count
                } else {
                    pos += 1
                }
            }
            if !fullRanges.isEmpty {
                return fullRanges
            }
        }

        // 2. Match Pinyin initials (`zs` -> `织枢`, `jtb` -> `剪贴板`).
        let initialChars = tokens.map(\.initial)
        if queryChars.count <= initialChars.count {
            var initialRanges: [Range<String.Index>] = []
            var pos = 0
            while pos <= initialChars.count - queryChars.count {
                if Array(initialChars[pos..<(pos + queryChars.count)]) == queryChars {
                    let rawRange = tokens[pos].range.lowerBound..<tokens[pos + queryChars.count - 1].range.upperBound
                    if let mapped = mapSampleRange(rawRange) {
                        initialRanges.append(mapped)
                    }
                    pos += queryChars.count
                } else {
                    pos += 1
                }
            }
            if !initialRanges.isEmpty {
                return initialRanges
            }
        }

        // 3. Fallback: unanchored substring in concatenated full Pinyin so any `matchesPinyin == true` hit highlights.
        if !fullChars.isEmpty && queryChars.count <= fullChars.count {
            var pos = 0
            while pos <= fullChars.count - queryChars.count {
                if Array(fullChars[pos..<(pos + queryChars.count)]) == queryChars {
                    let firstToken = fullTokenIndices[pos]
                    let lastToken = fullTokenIndices[pos + queryChars.count - 1]
                    let rawRange = tokens[firstToken].range.lowerBound..<tokens[lastToken].range.upperBound
                    if let mapped = mapSampleRange(rawRange) {
                        return [mapped]
                    }
                    break
                }
                pos += 1
            }
        }

        return []
    }

    private static func cachedEntry(for text: String) -> PinyinEntry {
        let sample = String(text.prefix(192))
        let nsKey = sample as NSString
        if let hit = cache.object(forKey: nsKey) {
            return hit
        }
        guard containsCJK(sample) else {
            let lower = sample.lowercased()
            let entry = PinyinEntry(full: lower, initials: lower, tokens: [])
            cache.setObject(entry, forKey: nsKey)
            return entry
        }

        var tokens: [Token] = []
        var idx = sample.startIndex
        while idx < sample.endIndex {
            let ch = sample[idx]
            let nextIdx = sample.index(after: idx)
            if isCJKCharacter(ch) {
                let syllable = latinSyllable(for: String(ch))
                if let first = syllable.first {
                    tokens.append(Token(range: idx..<nextIdx, syllable: syllable, initial: first))
                }
                idx = nextIdx
            } else if isASCIIAlphanumeric(ch) {
                var endIdx = nextIdx
                while endIdx < sample.endIndex && isASCIIAlphanumeric(sample[endIdx]) {
                    endIdx = sample.index(after: endIdx)
                }
                let word = String(sample[idx..<endIdx]).lowercased()
                if let first = word.first {
                    tokens.append(Token(range: idx..<endIdx, syllable: word, initial: first))
                }
                idx = endIdx
            } else {
                idx = nextIdx
            }
        }

        let full = tokens.map(\.syllable).joined()
        let initials = String(tokens.map(\.initial))
        let entry = PinyinEntry(full: full, initials: initials, tokens: tokens)
        cache.setObject(entry, forKey: nsKey)
        return entry
    }

    private static func latinSyllable(for singleHanzi: String) -> String {
        let mutable = NSMutableString(string: singleHanzi)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        return (mutable as String)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
    }

    private static func normalizedASCIIQuery(_ query: String) -> String {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty,
              cleaned.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.alphanumerics.contains($0) }) else {
            return ""
        }
        return cleaned
    }

    private static func isASCIIAlphanumeric(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
    }

    private static func isCJKCharacter(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }
}

public enum ClipboardAdvancedMatcher {
    private static let regexCache = OSAllocatedUnfairLock(initialState: [String: NSRegularExpression]())
    private static let maxCachedRegexCount = 32
    private static let maxRegexPatternLength = 512
    private static let maxRegexCandidateLength = 16_384
    private static let maxRegexHighlightLength = 4_096

    public static func isValidRegex(_ pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return compiledRegex(for: trimmed) != nil
    }

    public static func compiledRegex(for rawPattern: String) -> NSRegularExpression? {
        let trimmed = rawPattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf16.count <= maxRegexPatternLength else { return nil }
        guard !hasCatastrophicBacktrackingRisk(trimmed) else { return nil }

        if let cached = regexCache.withLock({ $0[trimmed] }) {
            return cached
        }
        guard let compiled = try? NSRegularExpression(pattern: trimmed, options: [.caseInsensitive]) else {
            return nil
        }
        regexCache.withLock { cache in
            if cache.count >= maxCachedRegexCount {
                cache.removeAll(keepingCapacity: true)
            }
            cache[trimmed] = compiled
        }
        return compiled
    }

    /// Rejects nested-quantifier, overlapping-alternation, adjacent unbounded-wildcard/token, and
    /// backreference catastrophic backtracking patterns such as `(a+)+`, `(a|a)+`, `(.*a){20}`,
    /// `(.*)(.*)(.*)x`, `\w+\w+\w+\w+!`, and `([a-z]+)\1+` before ICU regex execution can stall a thread.
    public static func hasCatastrophicBacktrackingRisk(_ pattern: String) -> Bool {
        guard pattern.utf16.count <= maxRegexPatternLength else { return true }
        let chars = Array(pattern)
        struct GroupState {
            var hasQuantifier = false
            var hasAlternation = false
            var hasWildcard = false
        }
        var groups: [GroupState] = []
        var inCharClass = false
        var escaped = false
        var lastAtomWasEscapedClass = false
        var consecutiveUnboundedRuns = 0
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if escaped {
                // Backreferences (\1..\9) with quantifiers or inside quantified groups can backtrack exponentially.
                if c >= "1" && c <= "9" {
                    let nextIdx = i + 1
                    if !groups.isEmpty {
                        groups[groups.count - 1].hasQuantifier = true
                    }
                    if nextIdx < chars.count {
                        let next = chars[nextIdx]
                        if next == "+" || next == "*" || (next == "{" && isUnboundedOrLargeBraceQuantifier(chars, start: nextIdx)) {
                            return true
                        }
                    }
                    lastAtomWasEscapedClass = false
                } else if c == "w" || c == "W" || c == "d" || c == "D" || c == "s" || c == "S" {
                    lastAtomWasEscapedClass = true
                } else {
                    lastAtomWasEscapedClass = false
                    // Escaped literal delimiter (e.g. `\.`, `\/`, `\-`) separates adjacent quantified runs.
                    if !inCharClass {
                        let nextIdx = i + 1
                        let followedByQuantifier = nextIdx < chars.count && (chars[nextIdx] == "+" || chars[nextIdx] == "*" || chars[nextIdx] == "{" || chars[nextIdx] == "?")
                        if !followedByQuantifier {
                            consecutiveUnboundedRuns = 0
                        }
                    }
                }
                escaped = false
                i += 1
                continue
            }
            if c == "\\" {
                escaped = true
                i += 1
                continue
            }
            if inCharClass {
                if c == "]" { inCharClass = false }
                i += 1
                continue
            }
            if c == "[" {
                inCharClass = true
                lastAtomWasEscapedClass = false
                i += 1
                continue
            }
            if c == "(" {
                groups.append(GroupState())
                lastAtomWasEscapedClass = false
                i += 1
                continue
            }
            if c == "|" {
                if !groups.isEmpty {
                    groups[groups.count - 1].hasAlternation = true
                }
                consecutiveUnboundedRuns = 0
                lastAtomWasEscapedClass = false
                i += 1
                continue
            }
            if c == ")" {
                let closed = groups.popLast() ?? GroupState()
                let nextIdx = i + 1
                var hasOuterQuantifier = false
                if nextIdx < chars.count {
                    let next = chars[nextIdx]
                    if next == "+" || next == "*" {
                        hasOuterQuantifier = true
                    } else if next == "{" {
                        hasOuterQuantifier = isUnboundedOrLargeBraceQuantifier(chars, start: nextIdx)
                    }
                }
                if hasOuterQuantifier && (closed.hasQuantifier || closed.hasAlternation || closed.hasWildcard) {
                    return true
                }
                if (closed.hasQuantifier || hasOuterQuantifier), !groups.isEmpty {
                    groups[groups.count - 1].hasQuantifier = true
                }
                if closed.hasWildcard, !groups.isEmpty {
                    groups[groups.count - 1].hasWildcard = true
                }
                lastAtomWasEscapedClass = false
                i += 1
                continue
            }
            if c == "." {
                if !groups.isEmpty {
                    groups[groups.count - 1].hasWildcard = true
                }
                lastAtomWasEscapedClass = false
                i += 1
                continue
            }
            let isRepeat = (c == "+" || c == "*") || (c == "{" && isUnboundedOrLargeBraceQuantifier(chars, start: i))
            if isRepeat {
                if !groups.isEmpty {
                    groups[groups.count - 1].hasQuantifier = true
                }
                let prev = i > 0 ? chars[i - 1] : "\0"
                let isUnbounded = c == "+" || c == "*" || (c == "{" && isUnboundedBraceQuantifier(chars, start: i))
                if isUnbounded && (prev == "." || prev == "]" || prev == ")" || lastAtomWasEscapedClass) {
                    consecutiveUnboundedRuns += 1
                    if consecutiveUnboundedRuns >= 3 {
                        return true
                    }
                }
                lastAtomWasEscapedClass = false
                if c == "{" {
                    while i < chars.count && chars[i] != "}" { i += 1 }
                }
                // Skip optional lazy `?` or possessive `+` modifier after quantifier.
                if i + 1 < chars.count && (chars[i + 1] == "?" || chars[i + 1] == "+") {
                    i += 1
                }
                i += 1
                continue
            }
            if c == "?" {
                lastAtomWasEscapedClass = false
                i += 1
                continue
            }
            // Non-quantified literal token separates runs and prevents direct adjacency overlap.
            let nextIdx = i + 1
            let followedByQuantifier = nextIdx < chars.count && (chars[nextIdx] == "+" || chars[nextIdx] == "*" || chars[nextIdx] == "{" || chars[nextIdx] == "?")
            if !followedByQuantifier {
                consecutiveUnboundedRuns = 0
            }
            lastAtomWasEscapedClass = false
            i += 1
        }
        return false
    }

    private static func isUnboundedBraceQuantifier(_ chars: [Character], start: Int) -> Bool {
        var idx = start + 1
        while idx < chars.count, chars[idx].isNumber { idx += 1 }
        guard idx + 1 < chars.count, chars[idx] == "," else { return false }
        return chars[idx + 1] == "}"
    }

    private static func isUnboundedOrLargeBraceQuantifier(_ chars: [Character], start: Int) -> Bool {
        var idx = start + 1
        var firstDigits = ""
        while idx < chars.count, chars[idx].isNumber {
            firstDigits.append(chars[idx])
            idx += 1
        }
        guard !firstDigits.isEmpty, idx < chars.count else { return false }
        let minRepeat = Int(firstDigits) ?? 0
        if chars[idx] == "}" {
            return minRepeat >= 2
        }
        if chars[idx] == "," {
            idx += 1
            var secondDigits = ""
            while idx < chars.count, chars[idx].isNumber {
                secondDigits.append(chars[idx])
                idx += 1
            }
            guard idx < chars.count, chars[idx] == "}" else { return false }
            if secondDigits.isEmpty { return true }
            return (Int(secondDigits) ?? 0) >= 2
        }
        return false
    }

    public static func matches(
        asset: WeaveAsset,
        query: String,
        mode: ClipboardSearchMode,
        mistEnabled: Bool
    ) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        if mode == .regex {
            guard let regex = compiledRegex(for: trimmed) else { return false }
            return matches(asset: asset, query: trimmed, mode: .regex, mistEnabled: mistEnabled, precompiledRegex: regex)
        }
        return matches(asset: asset, query: trimmed, mode: mode, mistEnabled: mistEnabled, precompiledRegex: nil)
    }

    public static func matches(
        asset: WeaveAsset,
        query: String,
        mode: ClipboardSearchMode,
        mistEnabled: Bool,
        precompiledRegex: NSRegularExpression?
    ) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        if mistEnabled {
            return asset.kind.rawValue.localizedCaseInsensitiveContains(trimmed)
        }

        let candidates: [String] = [
            asset.customAlias ?? "",
            asset.tags.joined(separator: " "),
            asset.defaultDisplayTitle,
            asset.readableText ?? "",
            asset.ocrText ?? "",
            asset.detectedQRPayloads.joined(separator: "\n"),
            asset.sourceBundleID ?? "",
            asset.defaultSearchableText
        ].filter { !$0.isEmpty }

        switch mode {
        case .standard, .naturalLanguage:
            let lower = trimmed.lowercased()
            for field in candidates {
                if field.lowercased().contains(lower) {
                    return true
                }
                if ClipboardPinyinHelper.matchesPinyin(query: lower, in: field) {
                    return true
                }
            }
            return false

        case .regex:
            guard let regex = precompiledRegex ?? compiledRegex(for: trimmed) else {
                return false
            }
            for field in candidates {
                let ns = field as NSString
                let range = NSRange(location: 0, length: min(ns.length, maxRegexCandidateLength))
                if regex.firstMatch(in: field, range: range) != nil {
                    return true
                }
            }
            return false
        }
    }
}

public enum ClipboardSearchHighlighter {
    /// Highlights matching query ranges in soft celadon jade (`CLP-21`). Never highlights when `mistEnabled == true`.
    public static func attributedText(
        _ source: String,
        query: String,
        mode: ClipboardSearchMode,
        mistEnabled: Bool,
        highlightBackground: Color = Color(red: 0.24, green: 0.61, blue: 0.51).opacity(0.26),
        highlightForeground: Color = Color(red: 0.12, green: 0.36, blue: 0.30)
    ) -> AttributedString {
        var result = AttributedString(source)
        guard !mistEnabled else { return result }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return result }

        let highlightBG = highlightBackground
        let highlightFG = highlightForeground

        switch mode {
        case .standard, .naturalLanguage:
            var highlightedAny = false
            var searchStart = source.startIndex
            while searchStart < source.endIndex,
                  let found = source.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<source.endIndex) {
                if let attrStart = AttributedString.Index(found.lowerBound, within: result),
                   let attrEnd = AttributedString.Index(found.upperBound, within: result) {
                    result[attrStart..<attrEnd].backgroundColor = highlightBG
                    result[attrStart..<attrEnd].foregroundColor = highlightFG
                    highlightedAny = true
                }
                searchStart = found.upperBound
            }
            if !highlightedAny {
                for range in ClipboardPinyinHelper.matchedRanges(for: trimmed, in: source) {
                    if let attrStart = AttributedString.Index(range.lowerBound, within: result),
                       let attrEnd = AttributedString.Index(range.upperBound, within: result) {
                        result[attrStart..<attrEnd].backgroundColor = highlightBG
                        result[attrStart..<attrEnd].foregroundColor = highlightFG
                    }
                }
            }
        case .regex:
            guard let regex = ClipboardAdvancedMatcher.compiledRegex(for: trimmed) else {
                return result
            }
            let ns = source as NSString
            let matches = regex.matches(in: source, range: NSRange(location: 0, length: min(ns.length, 4096)))
            for match in matches.prefix(24) where match.range.length > 0 {
                if let swiftRange = Range(match.range, in: source),
                   let attrStart = AttributedString.Index(swiftRange.lowerBound, within: result),
                   let attrEnd = AttributedString.Index(swiftRange.upperBound, within: result) {
                    result[attrStart..<attrEnd].backgroundColor = highlightBG
                    result[attrStart..<attrEnd].foregroundColor = highlightFG
                }
            }
        }
        return result
    }
}

// MARK: - Sensitive Content Regex Filter & Graphical App Picker (`CLP-22`)

public struct SensitiveContentRule: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let pattern: String
    public let isBuiltIn: Bool

    public init(id: String, name: String, pattern: String, isBuiltIn: Bool) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.isBuiltIn = isBuiltIn
    }

    public static let builtInRules: [SensitiveContentRule] = [
        SensitiveContentRule(
            id: "builtin.privateKey",
            name: "PEM Private Key",
            pattern: #"-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----"#,
            isBuiltIn: true
        ),
        SensitiveContentRule(
            id: "builtin.apiSecretKey",
            name: "API Secret Key (sk-/pk_)",
            pattern: #"\b(?:sk|pk)_(?:live|test|proj)_[A-Za-z0-9_-]{16,}\b|\bsk-[A-Za-z0-9_-]{20,}\b"#,
            isBuiltIn: true
        ),
        SensitiveContentRule(
            id: "builtin.cloudToken",
            name: "GitHub / AWS Access Token",
            pattern: #"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}\b|\bAKIA[0-9A-Z]{16}\b"#,
            isBuiltIn: true
        ),
        SensitiveContentRule(
            id: "builtin.jwtToken",
            name: "JWT Bearer Token",
            pattern: #"\beyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\b"#,
            isBuiltIn: true
        )
    ]
}

public struct SensitiveContentMatch: Sendable, Equatable {
    public let ruleID: String
    public let ruleName: String
    public let pattern: String
}

/// Precompiled zero-churn regex guard dropping sensitive tokens/keys before storage (`CLP-22`).
public struct SensitiveContentFilter: Sendable {
    public let isEnabled: Bool
    public let customPatterns: [String]
    private let compiledRules: [(rule: SensitiveContentRule, regex: NSRegularExpression)]

    public init(isEnabled: Bool = true, customPatterns: [String] = []) {
        self.isEnabled = isEnabled
        self.customPatterns = customPatterns
        var allRules = SensitiveContentRule.builtInRules
        for (idx, pattern) in customPatterns.enumerated() {
            let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            allRules.append(
                SensitiveContentRule(
                    id: "custom.\(idx)",
                    name: trimmed,
                    pattern: trimmed,
                    isBuiltIn: false
                )
            )
        }
        self.compiledRules = allRules.compactMap { rule in
            if !rule.isBuiltIn && ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(rule.pattern) {
                return nil
            }
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: []) else {
                return nil
            }
            return (rule, regex)
        }
    }

    public func match(in text: String) -> SensitiveContentMatch? {
        guard isEnabled, !text.isEmpty else { return nil }
        let ns = text as NSString
        let totalLength = ns.length
        let windowSize = 32_768
        let overlap = 512

        var offset = 0
        while offset < totalLength {
            let len = min(windowSize, totalLength - offset)
            let range = NSRange(location: offset, length: len)
            for entry in compiledRules {
                if entry.regex.firstMatch(in: text, range: range) != nil {
                    return SensitiveContentMatch(
                        ruleID: entry.rule.id,
                        ruleName: entry.rule.name,
                        pattern: entry.rule.pattern
                    )
                }
            }
            if offset + len >= totalLength { break }
            offset += (windowSize - overlap)
        }
        return nil
    }

    public func shouldIgnore(_ text: String) -> Bool {
        match(in: text) != nil
    }

    /// Replaces detected secret/token/key spans in `text` before passing content to any local AI model (`FLOW-P3-01`).
    public func redactMatches(in text: String, placeholder: String = "[REDACTED]") -> (text: String, redactedCount: Int) {
        guard isEnabled, !text.isEmpty else { return (text, 0) }
        var current = text
        var totalReplaced = 0
        for entry in compiledRules {
            let mutable = NSMutableString(string: current)
            let range = NSRange(location: 0, length: mutable.length)
            let count = entry.regex.replaceMatches(in: mutable, options: [], range: range, withTemplate: placeholder)
            if count > 0 {
                totalReplaced += count
                current = mutable as String
            }
        }
        return (current, totalReplaced)
    }
}

public struct DiscoverableApp: Identifiable, Hashable, Sendable {
    public let bundleID: String
    public let displayName: String
    public let isRunning: Bool
    public let bundlePath: String?

    public var id: String { bundleID }

    public init(bundleID: String, displayName: String, isRunning: Bool, bundlePath: String?) {
        self.bundleID = bundleID
        self.displayName = displayName
        self.isRunning = isRunning
        self.bundlePath = bundlePath
    }
}

/// Scans running applications and `/Applications` locally for the graphical Excluded App Picker (`CLP-22`).
@MainActor
public enum InstalledAppScanner {
    public static func discoverApps(
        includeApplicationsFolder: Bool = true
    ) -> [DiscoverableApp] {
        let running = runningApplicationsSnapshot()
        let installed = includeApplicationsFolder ? scanApplicationBundles(excludingBundleID: Bundle.main.bundleIdentifier) : []
        return merge(running: running, installed: installed)
    }

    public static func discoverAppsAsync(
        includeApplicationsFolder: Bool = true
    ) async -> [DiscoverableApp] {
        let running = runningApplicationsSnapshot()
        let selfBundleID = Bundle.main.bundleIdentifier
        let installed: [DiscoverableApp]
        if includeApplicationsFolder {
            installed = await Task.detached(priority: .userInitiated) {
                scanApplicationBundles(excludingBundleID: selfBundleID)
            }.value
        } else {
            installed = []
        }
        return merge(running: running, installed: installed)
    }

    private static func runningApplicationsSnapshot() -> [DiscoverableApp] {
        let selfBundleID = Bundle.main.bundleIdentifier
        var seen: Set<String> = []
        var result: [DiscoverableApp] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bid = app.bundleIdentifier, !bid.isEmpty, bid != selfBundleID,
                  seen.insert(bid).inserted else { continue }
            result.append(
                DiscoverableApp(
                    bundleID: bid,
                    displayName: app.localizedName ?? bid,
                    isRunning: true,
                    bundlePath: app.bundleURL?.path
                )
            )
        }
        return result
    }

    private nonisolated static func scanApplicationBundles(excludingBundleID selfBundleID: String?) -> [DiscoverableApp] {
        var result: [DiscoverableApp] = []
        var seen: Set<String> = []
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        ]
        for root in roots {
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for url in entries where url.pathExtension.lowercased() == "app" {
                guard let bundle = Bundle(url: url),
                      let bid = bundle.bundleIdentifier,
                      !bid.isEmpty,
                      bid != selfBundleID,
                      seen.insert(bid).inserted else {
                    continue
                }
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                result.append(
                    DiscoverableApp(
                        bundleID: bid,
                        displayName: name,
                        isRunning: false,
                        bundlePath: url.path
                    )
                )
            }
        }
        return result
    }

    private static func merge(running: [DiscoverableApp], installed: [DiscoverableApp]) -> [DiscoverableApp] {
        var byBundleID: [String: DiscoverableApp] = [:]
        for app in running {
            byBundleID[app.bundleID] = app
        }
        for app in installed where byBundleID[app.bundleID] == nil {
            byBundleID[app.bundleID] = app
        }
        return byBundleID.values.sorted { lhs, rhs in
            if lhs.isRunning != rhs.isRunning { return lhs.isRunning }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }
}

// MARK: - Non-Destructive System Screenshot Folder Watcher (`CLP-24`)

/// Zero-polling `DispatchSource` watcher for newly saved macOS screenshots (`CLP-24`).
/// Never modifies user `com.apple.screencapture` preferences and never deletes or mutates original files.
@MainActor
public final class SystemScreenshotWatcher {
    public private(set) var isWatching = false
    public private(set) var watchedDirectoryURL: URL?

    private var fileDescriptor: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private var knownFilenames: Set<String> = []
    private var onScreenshotDetected: (@MainActor (URL) -> Void)?

    public init() {}

    isolated deinit {
        stop()
    }

    /// Reads the user's configured macOS screenshot directory without writing or modifying system defaults.
    public static func resolveSystemScreenshotDirectory() -> URL {
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
           !custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let expanded = (custom as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded, isDirectory: true)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return url
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    public static func isLikelyScreenshotFilename(_ filename: String) -> Bool {
        let ext = (filename as NSString).pathExtension.lowercased()
        guard ["png", "jpg", "jpeg", "heic", "tiff", "webp"].contains(ext) else { return false }
        if filename.hasPrefix(".") { return false }
        let lower = filename.lowercased()
        return lower.hasPrefix("screenshot")
            || lower.hasPrefix("screen shot")
            || filename.hasPrefix("截屏")
            || filename.hasPrefix("屏幕快照")
            || filename.hasPrefix("螢幕截圖")
            || lower.hasPrefix("weavepivot-capture")
    }

    public nonisolated static func readScreenshot(at url: URL, maximumBytes: Int64) async -> Data? {
        let worker = Task.detached(priority: .utility) { () -> Data? in
            let retryDelays: [Duration] = [.zero, .milliseconds(100), .milliseconds(200)]
            for delay in retryDelays {
                if delay > .zero {
                    try? await Task.sleep(for: delay)
                }
                guard !Task.isCancelled else { return nil }
                switch readScreenshotOnce(at: url, maximumBytes: maximumBytes) {
                case .complete(let data): return data
                case .rejected: return nil
                case .stillWriting: continue
                }
            }
            return nil
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    private enum ScreenshotRead {
        case complete(Data)
        case stillWriting
        case rejected
    }

    private nonisolated static func readScreenshotOnce(at url: URL, maximumBytes: Int64) -> ScreenshotRead {
        guard url.isFileURL,
              let expectedType = UTType(filenameExtension: url.pathExtension.lowercased()),
              expectedType.conforms(to: .image) else { return .rejected }

        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return .rejected }
        defer { close(descriptor) }

        var initial = stat()
        guard fstat(descriptor, &initial) == 0, (initial.st_mode & S_IFMT) == S_IFREG,
              initial.st_size >= 0, initial.st_size <= maximumBytes else { return .rejected }
        guard initial.st_size > 0 else { return .stillWriting }

        var data = Data(count: Int(initial.st_size))
        let readAll = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress else { return false }
            var offset = 0
            while offset < buffer.count && !Task.isCancelled {
                let count = read(descriptor, base.advanced(by: offset), min(buffer.count - offset, 256 * 1024))
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { return false }
                offset += count
            }
            return offset == buffer.count
        }
        guard !Task.isCancelled else { return .rejected }
        var final = stat()
        guard fstat(descriptor, &final) == 0 else { return .rejected }
        guard readAll, initial.st_size == final.st_size,
              initial.st_mtimespec.tv_sec == final.st_mtimespec.tv_sec,
              initial.st_mtimespec.tv_nsec == final.st_mtimespec.tv_nsec else { return .stillWriting }

        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source),
              UTType(identifier as String) == expectedType else {
            return data.count < 32 ? .stillWriting : .rejected
        }
        switch CGImageSourceGetStatusAtIndex(source, 0) {
        case .statusComplete:
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? NSNumber,
                  let height = properties[kCGImagePropertyPixelHeight] as? NSNumber,
                  (1...16_384).contains(width.intValue),
                  (1...16_384).contains(height.intValue) else { return .rejected }
            return .complete(data)
        case .statusReadingHeader, .statusIncomplete, .statusUnexpectedEOF:
            return .stillWriting
        default:
            return .rejected
        }
    }

    @discardableResult
    public func start(
        directory: URL? = nil,
        onDetected: @escaping @MainActor (URL) -> Void
    ) -> Bool {
        stop()
        let targetDir = directory ?? Self.resolveSystemScreenshotDirectory()
        let fd = open(targetDir.path, O_EVTONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return false }
        guard let initialFilenames = Self.snapshotFilenames(in: targetDir) else {
            close(fd)
            return false
        }

        self.fileDescriptor = fd
        self.watchedDirectoryURL = targetDir
        self.onScreenshotDetected = onDetected
        self.knownFilenames = initialFilenames

        let dispatchSource = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename],
            queue: .main
        )
        dispatchSource.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                _ = self?.scanForNewScreenshots()
            }
        }
        dispatchSource.setCancelHandler {
            close(fd)
        }
        self.source = dispatchSource
        self.isWatching = true
        dispatchSource.resume()
        return true
    }

    public func stop() {
        isWatching = false
        onScreenshotDetected = nil
        if let source {
            source.cancel()
            self.source = nil
            self.fileDescriptor = -1
        } else if fileDescriptor >= 0 {
            close(fileDescriptor)
            fileDescriptor = -1
        }
        watchedDirectoryURL = nil
        knownFilenames.removeAll()
    }

    /// Manually scans the watched directory (exposed for deterministic unit tests).
    @discardableResult
    public func scanForNewScreenshots() -> [URL] {
        guard let dir = watchedDirectoryURL, let current = Self.snapshotFilenames(in: dir) else { return [] }
        let added = current.subtracting(knownFilenames).sorted()
        knownFilenames = current

        var detected: [URL] = []
        for name in added where Self.isLikelyScreenshotFilename(name) {
            let fileURL = dir.appendingPathComponent(name)
            detected.append(fileURL)
            onScreenshotDetected?(fileURL)
        }
        return detected
    }

    private static func snapshotFilenames(in directory: URL) -> Set<String>? {
        (try? FileManager.default.contentsOfDirectory(atPath: directory.path)).map(Set.init)
    }
}

// MARK: - Local Clipboard Automation Rule Engine (`CLP-P1-03`)

/// Pure, deterministic evaluator matching newly captured clipboard assets against user-defined
/// local automation rules (auto-tag, auto-file to Pinboard, pin, text transform, or trigger Flow).
/// Strictly disabled under Mist Shield and bounded against ReDoS (`CLP-P1-03`).
public enum ClipboardAutomationRuleEngine {
    private static let maxRegexInspectionCharacters = 32_768

    public static func matchingRules(
        for asset: WeaveAsset,
        rules: [ClipboardAutomationRule],
        mistEnabled: Bool
    ) -> [ClipboardAutomationRule] {
        guard !mistEnabled, !rules.isEmpty else { return [] }
        let smartMask = AssetSmartGroupMask.compute(for: asset)
        let haystack: String = {
            let text = asset.readableText ?? asset.ocrText ?? asset.defaultDisplayTitle
            return text.count > maxRegexInspectionCharacters
                ? String(text.prefix(maxRegexInspectionCharacters))
                : text
        }()

        var matched: [ClipboardAutomationRule] = []
        for rule in rules where rule.isEnabled && rule.hasCondition {
            if let expectedKind = rule.matchKind, asset.kind != expectedKind {
                continue
            }
            if let expectedBundle = rule.matchSourceBundleID {
                guard let actual = asset.sourceBundleID,
                      actual.caseInsensitiveCompare(expectedBundle) == .orderedSame else {
                    continue
                }
            }
            if let expectedGroup = rule.matchSmartGroup {
                let bit: Int = switch expectedGroup {
                case .code: AssetSmartGroupMask.code
                case .color: AssetSmartGroupMask.color
                case .link: AssetSmartGroupMask.link
                case .email: AssetSmartGroupMask.email
                }
                guard (smartMask & bit) != 0 else { continue }
            }
            if let pattern = rule.matchRegexPattern {
                guard let regex = ClipboardAdvancedMatcher.compiledRegex(for: pattern) else {
                    continue
                }
                let ns = haystack as NSString
                guard regex.firstMatch(in: haystack, range: NSRange(location: 0, length: ns.length)) != nil else {
                    continue
                }
            }
            matched.append(rule)
        }
        return matched
    }
}
