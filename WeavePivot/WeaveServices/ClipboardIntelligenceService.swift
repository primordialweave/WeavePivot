import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - On-Device Clipboard Intelligence Models (`CLP-P2-02`, `CLP-P2-03`)

/// Honest runtime status of WeavePivot's 100% on-device intelligence backend.
/// Never claims Apple Intelligence ran when a Mac falls back to the deterministic local NL engine.
public enum ClipboardIntelligenceAvailability: Equatable, Sendable {
    public enum FallbackReason: String, Equatable, Sendable {
        case disabledByUser
        case deviceNotEligible
        case appleIntelligenceNotEnabled
        case modelNotReady
        case frameworkUnavailable
        case other
    }

    case appleIntelligenceReady
    case deterministicFallback(FallbackReason)

    public var usesAppleIntelligence: Bool {
        if case .appleIntelligenceReady = self { return true }
        return false
    }

    public var localizationKey: String {
        switch self {
        case .appleIntelligenceReady:
            "settings.clipboard.ai.statusReady"
        case .deterministicFallback(.disabledByUser):
            "settings.clipboard.ai.statusDisabled"
        case .deterministicFallback(.appleIntelligenceNotEnabled):
            "settings.clipboard.ai.statusNotEnabled"
        case .deterministicFallback(.modelNotReady):
            "settings.clipboard.ai.statusModelNotReady"
        case .deterministicFallback(.deviceNotEligible),
             .deterministicFallback(.frameworkUnavailable),
             .deterministicFallback(.other):
            "settings.clipboard.ai.statusLocalFallback"
        }
    }
}

public enum ClipboardSearchTimeWindow: String, Codable, CaseIterable, Equatable, Sendable {
    case today
    case yesterday
    case last3Days
    case thisWeek
    case thisMonth

    public var localizationKey: String {
        switch self {
        case .today: "clipboard.ai.time.today"
        case .yesterday: "clipboard.ai.time.yesterday"
        case .last3Days: "clipboard.ai.time.last3Days"
        case .thisWeek: "clipboard.ai.time.thisWeek"
        case .thisMonth: "clipboard.ai.time.thisMonth"
        }
    }

    public func dateBounds(now: Date = Date(), calendar: Calendar = .current) -> (since: Date, before: Date?) {
        let startOfToday = calendar.startOfDay(for: now)
        switch self {
        case .today:
            return (startOfToday, nil)
        case .yesterday:
            let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)
                ?? startOfToday.addingTimeInterval(-86_400)
            return (startOfYesterday, startOfToday)
        case .last3Days:
            let start = calendar.date(byAdding: .day, value: -3, to: startOfToday)
                ?? startOfToday.addingTimeInterval(-3 * 86_400)
            return (start, nil)
        case .thisWeek:
            let start = calendar.date(byAdding: .day, value: -7, to: startOfToday)
                ?? startOfToday.addingTimeInterval(-7 * 86_400)
            return (start, nil)
        case .thisMonth:
            let start = calendar.date(byAdding: .day, value: -30, to: startOfToday)
                ?? startOfToday.addingTimeInterval(-30 * 86_400)
            return (start, nil)
        }
    }
}

public extension ClipboardRuleSmartGroup {
    var sqlBit: Int {
        switch self {
        case .code: AssetSmartGroupMask.code
        case .color: AssetSmartGroupMask.color
        case .link: AssetSmartGroupMask.link
        case .email: AssetSmartGroupMask.email
        }
    }
}

public struct ClipboardNLSearchPlan: Equatable, Sendable {
    public var kind: AssetKind?
    public var smartGroup: ClipboardRuleSmartGroup?
    public var sourceAppHint: String?
    public var resolvedSourceBundleID: String?
    public var timeWindow: ClipboardSearchTimeWindow?
    public var keywords: [String]
    public var usedOnDeviceModel: Bool

    public init(
        kind: AssetKind? = nil,
        smartGroup: ClipboardRuleSmartGroup? = nil,
        sourceAppHint: String? = nil,
        resolvedSourceBundleID: String? = nil,
        timeWindow: ClipboardSearchTimeWindow? = nil,
        keywords: [String] = [],
        usedOnDeviceModel: Bool = false
    ) {
        self.kind = kind
        self.smartGroup = smartGroup
        self.sourceAppHint = sourceAppHint
        self.resolvedSourceBundleID = resolvedSourceBundleID
        self.timeWindow = timeWindow
        self.keywords = keywords
        self.usedOnDeviceModel = usedOnDeviceModel
    }

    public var hasStructuredFilter: Bool {
        kind != nil || smartGroup != nil || resolvedSourceBundleID != nil || sourceAppHint != nil || timeWindow != nil
    }

    public var joinedKeywords: String {
        keywords.joined(separator: " ")
    }
}

public struct ClipboardSmartSuggestion: Equatable, Sendable {
    public var suggestedTags: [String]
    public var suggestedBoardID: UUID?
    public var suggestedBoardName: String?
    public var suggestedAlias: String?
    public var usedOnDeviceModel: Bool

    public init(
        suggestedTags: [String] = [],
        suggestedBoardID: UUID? = nil,
        suggestedBoardName: String? = nil,
        suggestedAlias: String? = nil,
        usedOnDeviceModel: Bool = false
    ) {
        self.suggestedTags = suggestedTags
        self.suggestedBoardID = suggestedBoardID
        self.suggestedBoardName = suggestedBoardName
        self.suggestedAlias = suggestedAlias
        self.usedOnDeviceModel = usedOnDeviceModel
    }

    public var isEmpty: Bool {
        suggestedTags.isEmpty && suggestedBoardID == nil && (suggestedAlias?.isEmpty ?? true)
    }
}

public struct ClipboardSourceAppCandidate: Equatable, Sendable {
    public let bundleID: String
    public let displayName: String

    public init(bundleID: String, displayName: String) {
        self.bundleID = bundleID
        self.displayName = displayName
    }
}

/// Protocolized 100% on-device intelligence boundary so unit tests can verify both
/// Apple Intelligence `@Generable` paths and deterministic local NL fallbacks deterministically.
public protocol ClipboardIntelligenceProviding: Sendable {
    func currentAvailability(userEnabled: Bool) -> ClipboardIntelligenceAvailability

    func parseNaturalLanguageQuery(
        _ query: String,
        availableSources: [ClipboardSourceAppCandidate],
        userEnabled: Bool,
        mistEnabled: Bool
    ) async -> ClipboardNLSearchPlan

    func suggestMetadata(
        for asset: WeaveAsset,
        pinboards: [ClipboardPinboard],
        sensitiveFilter: SensitiveContentFilter,
        userEnabled: Bool,
        mistEnabled: Bool
    ) async -> ClipboardSmartSuggestion?
}

// MARK: - Tier 2: Pure Offline Deterministic Natural Language Parser & Classifier (Works on 100% of Macs)

public enum ClipboardNaturalLanguageQueryParser {
    private static let knownAppAliases: [(alias: String, bundleFragment: String, canonical: String)] = [
        ("safari", "com.apple.Safari", "Safari"),
        ("xcode", "com.apple.dt.Xcode", "Xcode"),
        ("terminal", "com.apple.Terminal", "Terminal"),
        ("终端", "com.apple.Terminal", "Terminal"),
        ("finder", "com.apple.finder", "Finder"),
        ("访达", "com.apple.finder", "Finder"),
        ("notes", "com.apple.Notes", "Notes"),
        ("备忘录", "com.apple.Notes", "Notes"),
        ("chrome", "com.google.Chrome", "Chrome"),
        ("vscode", "com.microsoft.VSCode", "VS Code"),
        ("vs code", "com.microsoft.VSCode", "VS Code"),
        ("cursor", "com.todesktop.230313mzl4w4u92", "Cursor"),
        ("slack", "com.tinyspeck.slackmacgap", "Slack"),
        ("wechat", "com.tencent.xinWeChat", "WeChat"),
        ("微信", "com.tencent.xinWeChat", "WeChat"),
        ("mail", "com.apple.mail", "Mail"),
        ("邮件", "com.apple.mail", "Mail"),
        ("figma", "com.figma.Desktop", "Figma"),
        ("arc", "company.thebrowser.Browser", "Arc")
    ]

    private static let stopWords: Set<String> = [
        "the", "a", "an", "of", "in", "on", "at", "from", "for", "to", "with", "that", "this", "my",
        "copied", "copy", "clipboard", "item", "items", "history", "recent", "find", "show", "get", "me",
        "的", "在", "里", "中", "从", "里边", "复制", "拷贝", "剪贴板", "那条", "那段", "那个", "这条", "一段", "一条", "关于", "找", "查", "搜索", "最近"
    ]

    public static func parse(
        _ rawQuery: String,
        availableSources: [ClipboardSourceAppCandidate]
    ) -> ClipboardNLSearchPlan {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ClipboardNLSearchPlan() }

        var remaining = trimmed
        var timeWindow: ClipboardSearchTimeWindow?
        var kind: AssetKind?
        var smartGroup: ClipboardRuleSmartGroup?
        var sourceHint: String?
        var resolvedBundle: String?

        // 1. Time window extraction (most specific phrases first).
        let timeRules: [(patterns: [String], window: ClipboardSearchTimeWindow)] = [
            (["最近三天", "近三天", "前天", "last 3 days", "past 3 days", "3 days ago"], .last3Days),
            (["昨天", "昨日", "yesterday"], .yesterday),
            (["今天", "今日", "today"], .today),
            (["本周", "这周", "上周", "最近一周", "近一周", "this week", "last week", "past week"], .thisWeek),
            (["本月", "这个月", "最近一月", "近一个月", "this month", "last month"], .thisMonth)
        ]
        for rule in timeRules {
            if let hit = stripFirstMatch(ofAny: rule.patterns, in: &remaining) {
                _ = hit
                timeWindow = rule.window
                break
            }
        }

        // 2. Source app extraction (match live available sources first, then well-known aliases).
        for source in availableSources.sorted(by: { $0.displayName.count > $1.displayName.count }) {
            let candidates = [source.displayName, source.bundleID].filter { !$0.isEmpty }
            if stripFirstMatch(ofAny: candidates, in: &remaining) != nil {
                sourceHint = source.displayName
                resolvedBundle = source.bundleID
                break
            }
        }
        if resolvedBundle == nil {
            for entry in knownAppAliases {
                if stripFirstMatch(ofAny: [entry.alias], in: &remaining) != nil {
                    sourceHint = entry.canonical
                    if let liveMatch = availableSources.first(where: {
                        $0.bundleID.localizedCaseInsensitiveContains(entry.bundleFragment)
                            || $0.displayName.localizedCaseInsensitiveContains(entry.canonical)
                            || $0.displayName.localizedCaseInsensitiveContains(entry.alias)
                    }) {
                        resolvedBundle = liveMatch.bundleID
                    } else {
                        resolvedBundle = entry.bundleFragment
                    }
                    break
                }
            }
        }

        // 3. Smart group extraction (keep specific domain keywords like "error"/"报错" as keywords too).
        let smartRules: [(patterns: [String], group: ClipboardRuleSmartGroup, strip: Bool)] = [
            (["颜色", "色值", "配色", "color", "colour"], .color, true),
            (["邮箱", "email address", "emails", "email"], .email, true),
            (["代码", "源码", "code snippet", "code"], .code, true)
        ]
        for rule in smartRules {
            if rule.strip {
                if stripFirstMatch(ofAny: rule.patterns, in: &remaining) != nil {
                    smartGroup = rule.group
                    break
                }
            }
        }

        // 4. Content kind extraction.
        let kindRules: [(patterns: [String], kind: AssetKind)] = [
            (["图片", "截图", "照片", "截屏", "screenshot", "screenshots", "image", "images", "photo"], .image),
            (["链接", "网址", "网页", "links", "link", "urls", "url"], .link),
            (["文件", "附件", "文档", "files", "file"], .file),
            (["文本", "文字", "片段", "text", "texts", "snippet"], .text)
        ]
        for rule in kindRules {
            if stripFirstMatch(ofAny: rule.patterns, in: &remaining) != nil {
                kind = rule.kind
                break
            }
        }

        // 5. Extract remaining clean semantic keywords using Apple's NaturalLanguage tokenizer.
        let keywords = extractKeywords(from: remaining)

        return ClipboardNLSearchPlan(
            kind: kind,
            smartGroup: smartGroup,
            sourceAppHint: sourceHint,
            resolvedSourceBundleID: resolvedBundle,
            timeWindow: timeWindow,
            keywords: keywords,
            usedOnDeviceModel: false
        )
    }

    public static func resolveSourceBundleID(
        hint: String?,
        availableSources: [ClipboardSourceAppCandidate]
    ) -> String? {
        guard let raw = hint?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let exact = availableSources.first(where: {
            $0.bundleID.caseInsensitiveCompare(raw) == .orderedSame
                || $0.displayName.caseInsensitiveCompare(raw) == .orderedSame
        }) {
            return exact.bundleID
        }
        if let partial = availableSources.first(where: {
            $0.displayName.localizedCaseInsensitiveContains(raw)
                || $0.bundleID.localizedCaseInsensitiveContains(raw)
        }) {
            return partial.bundleID
        }
        for entry in knownAppAliases where entry.alias.caseInsensitiveCompare(raw) == .orderedSame
            || entry.canonical.caseInsensitiveCompare(raw) == .orderedSame {
            return entry.bundleFragment
        }
        return nil
    }

    private static func stripFirstMatch(ofAny patterns: [String], in text: inout String) -> String? {
        for pattern in patterns where !pattern.isEmpty {
            let isASCIIWord = pattern.unicodeScalars.allSatisfy { $0.isASCII }
            if isASCIIWord {
                let escaped = NSRegularExpression.escapedPattern(for: pattern)
                let regexPattern = "(?i)(?<![A-Za-z0-9])\(escaped)(?![A-Za-z0-9])"
                if let rx = try? NSRegularExpression(pattern: regexPattern),
                   let match = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                   let swiftRange = Range(match.range, in: text) {
                    let matched = String(text[swiftRange])
                    text.replaceSubrange(swiftRange, with: " ")
                    return matched
                }
            } else if let range = text.range(of: pattern, options: [.caseInsensitive]) {
                let matched = String(text[range])
                text.replaceSubrange(range, with: " ")
                return matched
            }
        }
        return nil
    }

    private static func extractKeywords(from raw: String) -> [String] {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }

        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = cleaned
        var seen = Set<String>()
        var result: [String] = []
        tokenizer.enumerateTokens(in: cleaned.startIndex..<cleaned.endIndex) { range, _ in
            let token = String(cleaned[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else { return true }
            let lower = token.lowercased()
            guard !stopWords.contains(lower) else { return true }
            // Skip single ASCII punctuation/letters unless CJK.
            let isSingleASCII = token.count == 1 && token.unicodeScalars.allSatisfy { $0.isASCII }
            guard !isSingleASCII else { return true }
            if seen.insert(lower).inserted {
                result.append(token)
            }
            return result.count < 4
        }
        return result
    }
}

public enum ClipboardDeterministicClassifier {
    public static func suggest(
        for asset: WeaveAsset,
        pinboards: [ClipboardPinboard],
        sensitiveFilter: SensitiveContentFilter
    ) -> ClipboardSmartSuggestion? {
        let body = [asset.readableText, asset.ocrText, asset.detectedQRPayloads.first]
            .compactMap { $0 }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if !body.isEmpty, sensitiveFilter.match(in: body) != nil {
            return nil
        }

        let existingTags = Set(asset.tags.map { $0.lowercased() })
        var candidates: [String] = []

        func addTag(_ raw: String) {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.count <= 24 else { return }
            let key = clean.lowercased()
            guard !existingTags.contains(key),
                  !candidates.contains(where: { $0.lowercased() == key }) else { return }
            candidates.append(clean)
        }

        let lower = body.lowercased()
        let detectedHint = body.isEmpty ? nil : AssetContextDetector.detect(in: body)

        // 1. Structural & format signals.
        let detectedURL: URL? = {
            if case .webURL(let url) = detectedHint { return url }
            if asset.kind == .link { return URL(string: body.trimmingCharacters(in: .whitespacesAndNewlines)) }
            return nil
        }()
        if let url = detectedURL {
            addTag("link")
            if let host = url.host?.lowercased() {
                let compactHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                let primaryLabel = compactHost.split(separator: ".").first.map(String.init) ?? compactHost
                if primaryLabel.count >= 2 && primaryLabel.count <= 18 {
                    addTag(primaryLabel)
                }
                if host.contains("github.com") || host.contains("gitlab.com") {
                    addTag("git")
                }
            }
        }
        if case .hexColor = detectedHint {
            addTag("color")
            addTag("design")
        }
        if AssetSmartGroupMask.containsEmail(in: body) {
            addTag("email")
        }
        if !body.isEmpty && ClipboardSnippetTemplateEngine.hasTemplateVariables(in: body) {
            addTag("template")
        }
        if case .prettyJSON = detectedHint {
            addTag("json")
        }
        if AssetSmartGroupMask.looksLikeCode(body) {
            addTag("code")
            if lower.contains("func ") || lower.contains("struct ") || lower.contains("swiftui") {
                addTag("swift")
            } else if lower.contains("def ") || lower.contains("import ") && lower.contains("python") {
                addTag("python")
            } else if lower.contains("select ") && lower.contains(" from ") {
                addTag("sql")
            } else if lower.contains("curl ") || lower.contains("xcodebuild ") || lower.contains("git ") {
                addTag("shell")
            }
        }
        if lower.contains("error:") || lower.contains("exception") || lower.contains("traceback")
            || lower.contains("fatal error") || body.contains("报错") || body.contains("异常") {
            addTag("error")
        }
        if asset.hasDetectedQRCodes {
            addTag("qrcode")
        }
        if asset.kind == .image {
            addTag(asset.ocrText != nil ? "ocr" : "image")
        }
        if asset.kind == .file {
            addTag(asset.isMultiFileBundle ? "files" : "file")
        }

        // 2. Named entity fallback via Apple NaturalLanguage when fewer than 2 tags found.
        if candidates.count < 2, !body.isEmpty {
            let sample = String(body.prefix(400))
            let tagger = NLTagger(tagSchemes: [.nameType])
            tagger.string = sample
            tagger.enumerateTags(
                in: sample.startIndex..<sample.endIndex,
                unit: .word,
                scheme: .nameType,
                options: [.omitWhitespace, .omitPunctuation, .joinNames]
            ) { tag, range in
                if tag == .organizationName || tag == .placeName {
                    let entity = String(sample[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if entity.count >= 2 && entity.count <= 20 {
                        addTag(entity)
                    }
                }
                return candidates.count < 3
            }
        }

        // 3. Best matching Pinboard recommendation (excluding boards already assigned).
        let assignedBoards = Set(asset.boardIDs)
        let matchCorpus = ([body, asset.defaultDisplayTitle, asset.sourceBundleID ?? ""] + candidates)
            .joined(separator: " ")
            .lowercased()
        var bestBoard: ClipboardPinboard?
        var bestScore = 0
        for board in pinboards where !assignedBoards.contains(board.id) {
            let boardTokens = board.name
                .lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count >= 2 }
            var score = 0
            if matchCorpus.contains(board.name.lowercased()) {
                score += 4
            }
            for token in boardTokens {
                if matchCorpus.contains(token) {
                    score += 2
                }
            }
            // Semantic affinity between common board names and detected content kind/tags.
            let boardLower = board.name.lowercased()
            if asset.kind != .link,
               (boardLower.contains("code") || boardLower.contains("dev") || board.name.contains("代码") || board.name.contains("开发")),
               candidates.contains(where: { ["code", "swift", "python", "json", "sql", "shell", "git", "error"].contains($0) }) {
                score += 4
            }
            if (boardLower.contains("design") || boardLower.contains("color") || board.name.contains("设计") || board.name.contains("色")),
               candidates.contains(where: { ["color", "design", "image"].contains($0) }) {
                score += 4
            }
            if (boardLower.contains("link") || boardLower.contains("read") || board.name.contains("链接") || board.name.contains("收藏")),
               asset.kind == .link {
                score += 4
            }
            if score > bestScore {
                bestScore = score
                bestBoard = board
            }
        }

        // 4. Concise alias suggestion only when asset does not already have one.
        var suggestedAlias: String?
        if asset.customAlias == nil || asset.customAlias?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            if asset.kind == .link,
               let url = URL(string: body.trimmingCharacters(in: .whitespacesAndNewlines)),
               let host = url.host {
                let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                let lastPath = url.lastPathComponent
                if !lastPath.isEmpty && lastPath != "/" {
                    suggestedAlias = String("\(cleanHost)/\(lastPath)".prefix(24))
                } else {
                    suggestedAlias = String(cleanHost.prefix(24))
                }
            } else if case .hexColor(let normalized, _) = detectedHint {
                suggestedAlias = normalized
            }
        }

        let suggestion = ClipboardSmartSuggestion(
            suggestedTags: Array(candidates.prefix(3)),
            suggestedBoardID: bestBoard?.id,
            suggestedBoardName: bestBoard?.name,
            suggestedAlias: suggestedAlias,
            usedOnDeviceModel: false
        )
        return suggestion.isEmpty ? nil : suggestion
    }
}

// MARK: - Tier 1 + Tier 2 Unified On-Device Intelligence Service (`FoundationModels` + Local Fallback)

#if canImport(FoundationModels)
@available(macOS 26.0, *)
@Generable(description: "Structured filter plan extracted from a natural language clipboard search query.")
private struct GenerableClipboardSearchPlan {
    @Guide(description: "Content kind if explicitly requested: text, image, link, file, or empty string.")
    var kind: String

    @Guide(description: "Smart category if requested: code, color, link, email, or empty string.")
    var smartGroup: String

    @Guide(description: "Source application name mentioned in the query, or empty string.")
    var sourceAppHint: String

    @Guide(description: "Time range if requested: today, yesterday, last3Days, thisWeek, thisMonth, or empty string.")
    var timeWindow: String

    @Guide(description: "Up to 4 remaining content keywords excluding time, app, and type filler words.", .count(0...4))
    var keywords: [String]
}

@available(macOS 26.0, *)
@Generable(description: "Concise metadata suggestions for a local clipboard history item.")
private struct GenerableClipboardMetadataSuggestion {
    @Guide(description: "1 to 3 concise lowercase or Chinese topic tags.", .count(1...3))
    var tags: [String]

    @Guide(description: "Exact name of the best matching pinboard from the provided list, or empty string if none matches.")
    var matchingBoardName: String

    @Guide(description: "Short memorable alias (2-18 chars) if helpful, or empty string.")
    var alias: String
}
#endif

/// 100% local, zero-network on-device intelligence coordinator (`CLP-P2-02`, `CLP-P2-03`).
/// Prefers Apple `FoundationModels` (`SystemLanguageModel.default`) when available and enabled by the user,
/// and seamlessly falls back to `ClipboardNaturalLanguageQueryParser` + `ClipboardDeterministicClassifier`.
public final class ClipboardOnDeviceIntelligenceService: ClipboardIntelligenceProviding, Sendable {
    public static let shared = ClipboardOnDeviceIntelligenceService()
    private static let maxPromptContentChars = 1_600

    public init() {}

    public func currentAvailability(userEnabled: Bool) -> ClipboardIntelligenceAvailability {
        guard userEnabled else {
            return .deterministicFallback(.disabledByUser)
        }
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            return .appleIntelligenceReady
        case .unavailable(.deviceNotEligible):
            return .deterministicFallback(.deviceNotEligible)
        case .unavailable(.appleIntelligenceNotEnabled):
            return .deterministicFallback(.appleIntelligenceNotEnabled)
        case .unavailable(.modelNotReady):
            return .deterministicFallback(.modelNotReady)
        case .unavailable:
            return .deterministicFallback(.other)
        }
        #else
        return .deterministicFallback(.frameworkUnavailable)
        #endif
    }

    public func parseNaturalLanguageQuery(
        _ query: String,
        availableSources: [ClipboardSourceAppCandidate],
        userEnabled: Bool,
        mistEnabled: Bool
    ) async -> ClipboardNLSearchPlan {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !mistEnabled else {
            return ClipboardNLSearchPlan()
        }

        let deterministic = ClipboardNaturalLanguageQueryParser.parse(trimmed, availableSources: availableSources)
        guard case .appleIntelligenceReady = currentAvailability(userEnabled: userEnabled) else {
            return deterministic
        }

        #if canImport(FoundationModels)
        do {
            let appList = availableSources.prefix(12).map(\.displayName).joined(separator: ", ")
            let session = LanguageModelSession(
                instructions: """
                You convert a user's natural-language macOS clipboard search query into structured filters.
                Only fill fields explicitly implied by the query. Return empty string when unspecified.
                """
            )
            let prompt = """
            Query: \(String(trimmed.prefix(300)))
            Known source apps: \(appList.isEmpty ? "none" : appList)
            """
            let response = try await session.respond(
                to: prompt,
                generating: GenerableClipboardSearchPlan.self,
                options: GenerationOptions(temperature: 0.1)
            )
            let generated = response.content
            let parsedKind = AssetKind(rawValue: generated.kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            let parsedGroup = ClipboardRuleSmartGroup(rawValue: generated.smartGroup.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            let parsedTime = ClipboardSearchTimeWindow(rawValue: generated.timeWindow.trimmingCharacters(in: .whitespacesAndNewlines))
            let rawHint = generated.sourceAppHint.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedBundle = ClipboardNaturalLanguageQueryParser.resolveSourceBundleID(
                hint: rawHint.isEmpty ? deterministic.sourceAppHint : rawHint,
                availableSources: availableSources
            )
            let cleanKeywords = generated.keywords
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return ClipboardNLSearchPlan(
                kind: parsedKind ?? deterministic.kind,
                smartGroup: parsedGroup ?? deterministic.smartGroup,
                sourceAppHint: rawHint.isEmpty ? deterministic.sourceAppHint : rawHint,
                resolvedSourceBundleID: resolvedBundle ?? deterministic.resolvedSourceBundleID,
                timeWindow: parsedTime ?? deterministic.timeWindow,
                keywords: cleanKeywords.isEmpty ? deterministic.keywords : cleanKeywords,
                usedOnDeviceModel: true
            )
        } catch {
            return deterministic
        }
        #else
        return deterministic
        #endif
    }

    public func suggestMetadata(
        for asset: WeaveAsset,
        pinboards: [ClipboardPinboard],
        sensitiveFilter: SensitiveContentFilter,
        userEnabled: Bool,
        mistEnabled: Bool
    ) async -> ClipboardSmartSuggestion? {
        guard !mistEnabled else { return nil }

        let body = [asset.readableText, asset.ocrText, asset.detectedQRPayloads.first]
            .compactMap { $0 }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Never pass secrets/tokens even to the on-device language model.
        if !body.isEmpty, sensitiveFilter.match(in: body) != nil {
            return nil
        }

        let fallback = ClipboardDeterministicClassifier.suggest(
            for: asset,
            pinboards: pinboards,
            sensitiveFilter: sensitiveFilter
        )
        guard !body.isEmpty,
              case .appleIntelligenceReady = currentAvailability(userEnabled: userEnabled) else {
            return fallback
        }

        #if canImport(FoundationModels)
        do {
            let assignedIDs = Set(asset.boardIDs)
            let eligibleBoards = pinboards.filter { !assignedIDs.contains($0.id) }
            let boardNames = eligibleBoards.prefix(16).map(\.name).joined(separator: ", ")
            let existingTags = Set(asset.tags.map { $0.lowercased() })

            let session = LanguageModelSession(
                instructions: """
                You suggest concise metadata tags, a matching pinboard, and an optional short alias for a clipboard item.
                Keep tags brief (1-2 words). Only pick a pinboard name verbatim from the provided list when clearly relevant.
                """
            )
            let snippet = String(body.prefix(Self.maxPromptContentChars))
            let prompt = """
            Kind: \(asset.kind.rawValue)
            Available pinboards: \(boardNames.isEmpty ? "none" : boardNames)
            Content:
            \(snippet)
            """
            let response = try await session.respond(
                to: prompt,
                generating: GenerableClipboardMetadataSuggestion.self,
                options: GenerationOptions(temperature: 0.2)
            )
            let generated = response.content

            var uniqueTags: [String] = []
            var seen = existingTags
            for raw in generated.tags {
                let clean = raw
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                guard !clean.isEmpty, clean.count <= 24 else { continue }
                if seen.insert(clean.lowercased()).inserted {
                    uniqueTags.append(clean)
                }
                if uniqueTags.count >= 3 { break }
            }

            let trimmedBoard = generated.matchingBoardName.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchedBoard = eligibleBoards.first { $0.name.caseInsensitiveCompare(trimmedBoard) == .orderedSame }
                ?? fallback?.suggestedBoardID.flatMap { id in eligibleBoards.first(where: { $0.id == id }) }

            let trimmedAlias = generated.alias.trimmingCharacters(in: .whitespacesAndNewlines)
            let alias: String? = (asset.customAlias?.isEmpty ?? true) && !trimmedAlias.isEmpty
                ? String(trimmedAlias.prefix(24))
                : fallback?.suggestedAlias

            let merged = ClipboardSmartSuggestion(
                suggestedTags: uniqueTags.isEmpty ? (fallback?.suggestedTags ?? []) : uniqueTags,
                suggestedBoardID: matchedBoard?.id,
                suggestedBoardName: matchedBoard?.name,
                suggestedAlias: alias,
                usedOnDeviceModel: true
            )
            return merged.isEmpty ? fallback : merged
        } catch {
            return fallback
        }
        #else
        return fallback
        #endif
    }
}
