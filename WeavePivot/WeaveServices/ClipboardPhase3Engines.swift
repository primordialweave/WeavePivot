import AppKit
import CryptoKit
import Foundation
import SwiftUI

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
    public private(set) var queuedAssetIDs: [UUID] = []

    public init(isActive: Bool = false, mode: PasteQueueMode = .fifo, queuedAssetIDs: [UUID] = []) {
        self.isActive = isActive
        self.mode = mode
        self.queuedAssetIDs = queuedAssetIDs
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

    var jadeIcon: JadeIconName {
        switch self {
        case .today: .clock
        case .code: .code
        case .color: .palette
        case .link: .link
        case .email: .bookmark
        }
    }
}

public enum ClipboardSmartGroupClassifier {
    private static let emailRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#
    )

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
            guard let text = asset.readableText else { return false }
            if case .hexColor = AssetContextDetector.detect(in: text) { return true }
            return false
        case .link:
            if asset.kind == .link { return true }
            guard let text = asset.readableText else { return false }
            if case .webURL = AssetContextDetector.detect(in: text) { return true }
            return false
        case .email:
            guard let text = asset.readableText, let regex = emailRegex else { return false }
            let ns = text as NSString
            return regex.firstMatch(in: text, range: NSRange(location: 0, length: min(ns.length, 4096))) != nil
        case .code:
            guard asset.kind == .text, let text = asset.readableText else { return false }
            return looksLikeCode(text)
        }
    }

    public static func looksLikeCode(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return false }
        if case .prettyJSON = AssetContextDetector.detect(in: trimmed) { return true }
        let codeSignals = [
            "func ", "struct ", "class ", "enum ", "protocol ", "import ",
            "const ", "let ", "var ", "return ", "def ", "async ", "await ",
            "SELECT ", "INSERT ", "UPDATE ", "CREATE TABLE", "=>", "->",
            "#!/", "```", "public ", "private ", "interface ", "package "
        ]
        var hits = 0
        for signal in codeSignals where trimmed.contains(signal) {
            hits += 1
            if hits >= 2 { return true }
        }
        let hasBraces = trimmed.contains("{") && trimmed.contains("}")
        let hasParensAndSemi = trimmed.contains("(") && trimmed.contains(")") && (trimmed.contains(";") || trimmed.contains(":"))
        if hits >= 1 && (hasBraces || hasParensAndSemi || trimmed.contains("\n")) {
            return true
        }
        return false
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
        calendar: Calendar = .current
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
            if item.isPinned {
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

        let ordered: [(ClipboardTimelineSection, [WeaveAsset])] = [
            (.pinned, pinned),
            (.today, today),
            (.yesterday, yesterday),
            (.thisWeek, thisWeek),
            (.earlier, earlier)
        ]
        return ordered.compactMap { section, list in
            list.isEmpty ? nil : ClipboardTimelineBucket(section: section, items: list)
        }
    }
}

public enum ClipboardSearchMode: String, CaseIterable, Sendable, Equatable, Identifiable {
    case standard
    case regex

    public var id: String { rawValue }
}

/// Pure Foundation Chinese Pinyin conversion & initial extraction backed by `NSCache` (`CLP-21`).
public enum ClipboardPinyinHelper {
    private final class PinyinEntry: NSObject {
        let full: String
        let initials: String
        init(full: String, initials: String) {
            self.full = full
            self.initials = initials
        }
    }

    nonisolated(unsafe) private static let cache: NSCache<NSString, PinyinEntry> = {
        let c = NSCache<NSString, PinyinEntry>()
        c.countLimit = 1024
        return c
    }()

    public static func keys(for text: String) -> (full: String, initials: String) {
        let sample = String(text.prefix(192))
        let nsKey = sample as NSString
        if let hit = cache.object(forKey: nsKey) {
            return (hit.full, hit.initials)
        }
        guard containsCJK(sample) else {
            let lower = sample.lowercased()
            let entry = PinyinEntry(full: lower, initials: lower)
            cache.setObject(entry, forKey: nsKey)
            return (lower, lower)
        }
        let mutable = NSMutableString(string: sample)
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let latin = (mutable as String).lowercased()
        let syllables = latin
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let full = syllables.joined()
        let initials = String(syllables.compactMap(\.first))
        let entry = PinyinEntry(full: full, initials: initials)
        cache.setObject(entry, forKey: nsKey)
        return (full, initials)
    }

    public static func matchesPinyin(query: String, in text: String) -> Bool {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleaned.isEmpty,
              cleaned.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.alphanumerics.contains($0) }),
              containsCJK(text) else {
            return false
        }
        let pair = keys(for: text)
        return pair.initials.contains(cleaned) || pair.full.contains(cleaned)
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }
}

public enum ClipboardAdvancedMatcher {
    public static func isValidRegex(_ pattern: String) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return (try? NSRegularExpression(pattern: trimmed, options: [.caseInsensitive])) != nil
    }

    public static func matches(
        asset: WeaveAsset,
        query: String,
        mode: ClipboardSearchMode,
        mistEnabled: Bool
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
            asset.sourceBundleID ?? "",
            asset.defaultSearchableText
        ].filter { !$0.isEmpty }

        switch mode {
        case .standard:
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
            guard let regex = try? NSRegularExpression(pattern: trimmed, options: [.caseInsensitive]) else {
                return false
            }
            for field in candidates {
                let ns = field as NSString
                let range = NSRange(location: 0, length: min(ns.length, 16_384))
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
        mistEnabled: Bool
    ) -> AttributedString {
        var result = AttributedString(source)
        guard !mistEnabled else { return result }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return result }

        let highlightBG = WeaveColorToken.jadePrimary.color.opacity(0.26)
        let highlightFG = JadePalette.deep

        switch mode {
        case .standard:
            var searchStart = source.startIndex
            while searchStart < source.endIndex,
                  let found = source.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive], range: searchStart..<source.endIndex) {
                if let attrStart = AttributedString.Index(found.lowerBound, within: result),
                   let attrEnd = AttributedString.Index(found.upperBound, within: result) {
                    result[attrStart..<attrEnd].backgroundColor = highlightBG
                    result[attrStart..<attrEnd].foregroundColor = highlightFG
                }
                searchStart = found.upperBound
            }
        case .regex:
            guard let regex = try? NSRegularExpression(pattern: trimmed, options: [.caseInsensitive]) else {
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
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: []) else {
                return nil
            }
            return (rule, regex)
        }
    }

    public func match(in text: String) -> SensitiveContentMatch? {
        guard isEnabled, !text.isEmpty else { return nil }
        let sample = String(text.prefix(32_768))
        let range = NSRange(location: 0, length: (sample as NSString).length)
        for entry in compiledRules {
            if entry.regex.firstMatch(in: sample, range: range) != nil {
                return SensitiveContentMatch(
                    ruleID: entry.rule.id,
                    ruleName: entry.rule.name,
                    pattern: entry.rule.pattern
                )
            }
        }
        return nil
    }

    public func shouldIgnore(_ text: String) -> Bool {
        match(in: text) != nil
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
        var byBundleID: [String: DiscoverableApp] = [:]
        let selfBundleID = Bundle.main.bundleIdentifier

        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bid = app.bundleIdentifier, !bid.isEmpty, bid != selfBundleID else { continue }
            let name = app.localizedName ?? bid
            byBundleID[bid] = DiscoverableApp(
                bundleID: bid,
                displayName: name,
                isRunning: true,
                bundlePath: app.bundleURL?.path
            )
        }

        if includeApplicationsFolder {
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
                          byBundleID[bid] == nil else {
                        continue
                    }
                    let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                        ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                        ?? url.deletingPathExtension().lastPathComponent
                    byBundleID[bid] = DiscoverableApp(
                        bundleID: bid,
                        displayName: name,
                        isRunning: false,
                        bundlePath: url.path
                    )
                }
            }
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

    @discardableResult
    public func start(
        directory: URL? = nil,
        onDetected: @escaping @MainActor (URL) -> Void
    ) -> Bool {
        stop()
        let targetDir = directory ?? Self.resolveSystemScreenshotDirectory()
        let fd = open(targetDir.path, O_EVTONLY)
        guard fd >= 0 else { return false }

        self.fileDescriptor = fd
        self.watchedDirectoryURL = targetDir
        self.onScreenshotDetected = onDetected
        self.knownFilenames = Self.snapshotFilenames(in: targetDir)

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
        guard let dir = watchedDirectoryURL else { return [] }
        let current = Self.snapshotFilenames(in: dir)
        let added = current.subtracting(knownFilenames).sorted()
        knownFilenames = current

        var detected: [URL] = []
        for name in added where Self.isLikelyScreenshotFilename(name) {
            let fileURL = dir.appendingPathComponent(name)
            guard FileManager.default.isReadableFile(atPath: fileURL.path) else { continue }
            detected.append(fileURL)
            onScreenshotDetected?(fileURL)
        }
        return detected
    }

    private static func snapshotFilenames(in directory: URL) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(names)
    }
}
