import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

/// Host-injected side-effect hooks for `WeaveTranslatePlugin` (`builtin.translate`).
/// Keeps Layer 4 strictly isolated from `App/` and sibling plugins (`BKD-03`, `BKD-08`).
public struct TranslatePluginHostActions: Sendable {
    public var isMistEnabled: @Sendable () -> Bool
    public var localize: @Sendable (String) -> String
    public var readClipboardText: @Sendable () async -> String?
    public var pinTextToScreen: @Sendable (_ title: String, _ body: String) async -> Bool
    public var openCompartment: @Sendable () async -> Void
    public var openLanguagePackSettings: @Sendable () async -> Void
    public var onStateChanged: @Sendable () async -> Void
    public var onDeskAssetsMutated: @Sendable () async -> Void
    public var showIslandSummary: @Sendable (_ summary: String) async -> Void
    public var onEngineConfigurationChanged: @Sendable (TranslationEngineConfiguration) async -> Void

    public init(
        isMistEnabled: @escaping @Sendable () -> Bool = { false },
        localize: @escaping @Sendable (String) -> String = { $0 },
        readClipboardText: @escaping @Sendable () async -> String? = { nil },
        pinTextToScreen: @escaping @Sendable (_ title: String, _ body: String) async -> Bool = { _, _ in false },
        openCompartment: @escaping @Sendable () async -> Void = {},
        openLanguagePackSettings: @escaping @Sendable () async -> Void = {},
        onStateChanged: @escaping @Sendable () async -> Void = {},
        onDeskAssetsMutated: @escaping @Sendable () async -> Void = {},
        showIslandSummary: @escaping @Sendable (_ summary: String) async -> Void = { _ in },
        onEngineConfigurationChanged: @escaping @Sendable (TranslationEngineConfiguration) async -> Void = { _ in }
    ) {
        self.isMistEnabled = isMistEnabled
        self.localize = localize
        self.readClipboardText = readClipboardText
        self.pinTextToScreen = pinTextToScreen
        self.openCompartment = openCompartment
        self.openLanguagePackSettings = openLanguagePackSettings
        self.onStateChanged = onStateChanged
        self.onDeskAssetsMutated = onDeskAssetsMutated
        self.showIslandSummary = showIslandSummary
        self.onEngineConfigurationChanged = onEngineConfigurationChanged
    }
}

/// Immutable UI & diagnostic snapshot managed by `TranslatePluginStateActor`.
public struct TranslatePluginState: Sendable, Equatable {
    public var draftText: String
    public var sourceText: String
    public var translatedText: String
    public var sourceLanguageCode: String?
    public var targetLanguageCode: String
    public var resolvedTargetCode: String?
    public var outputMode: OfflineTranslationOutputMode
    public var autoCopyOnTranslate: Bool
    public var activeEngineID: TranslationEngineID
    public var engineConfiguration: TranslationEngineConfiguration
    public var statusMessageKey: String?
    public var missingPackSourceCode: String?
    public var missingPackTargetCode: String?
    public var translatedCount: Int
    public var lastOrigin: String
    public var revision: UInt64

    public init(
        draftText: String = "",
        sourceText: String = "",
        translatedText: String = "",
        sourceLanguageCode: String? = nil,
        targetLanguageCode: String = "auto",
        resolvedTargetCode: String? = nil,
        outputMode: OfflineTranslationOutputMode = .translatedOnly,
        autoCopyOnTranslate: Bool = true,
        activeEngineID: TranslationEngineID = .appleOffline,
        engineConfiguration: TranslationEngineConfiguration = TranslationEngineConfiguration(),
        statusMessageKey: String? = nil,
        missingPackSourceCode: String? = nil,
        missingPackTargetCode: String? = nil,
        translatedCount: Int = 0,
        lastOrigin: String = "input",
        revision: UInt64 = 1
    ) {
        self.draftText = draftText
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.sourceLanguageCode = sourceLanguageCode
        self.targetLanguageCode = targetLanguageCode
        self.resolvedTargetCode = resolvedTargetCode
        self.outputMode = outputMode
        self.autoCopyOnTranslate = autoCopyOnTranslate
        self.activeEngineID = activeEngineID
        self.engineConfiguration = engineConfiguration
        self.statusMessageKey = statusMessageKey
        self.missingPackSourceCode = missingPackSourceCode
        self.missingPackTargetCode = missingPackTargetCode
        self.translatedCount = translatedCount
        self.lastOrigin = lastOrigin
        self.revision = revision
    }

    public var hasTranslation: Bool {
        !translatedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var isMissingLanguagePack: Bool {
        missingPackSourceCode != nil && missingPackTargetCode != nil
    }

    public var formattedOutput: String {
        OfflineTranslationFormatter.format(
            source: sourceText,
            translated: translatedText,
            mode: outputMode
        )
    }

    public var pairBadgeLabel: String? {
        pairDisplayLabel(localize: nil)
    }

    public func pairDisplayLabel(localize: ((String) -> String)?) -> String? {
        if let src = sourceLanguageCode, let dst = resolvedTargetCode {
            return OfflineTranslationFormatter.pairDisplayLabel(source: src, target: dst, localize: localize)
        }
        if let src = missingPackSourceCode, let dst = missingPackTargetCode {
            return OfflineTranslationFormatter.pairDisplayLabel(source: src, target: dst, localize: localize)
        }
        return nil
    }
}

/// Actor guarding `WeaveTranslatePlugin` transient translation state with zero background timers (`MOT-03`).
actor TranslatePluginStateActor {
    private var state = TranslatePluginState()

    func snapshot() -> TranslatePluginState {
        state
    }

    func applySettings(
        targetLanguageCode: String?,
        outputModeRaw: String?,
        autoCopy: Bool?
    ) {
        if let targetLanguageCode {
            state.targetLanguageCode = TranslatePluginFormatting.sanitizedTargetSetting(targetLanguageCode)
        }
        if let outputModeRaw, let parsed = OfflineTranslationOutputMode(rawValue: outputModeRaw) {
            state.outputMode = parsed
        }
        if let autoCopy {
            state.autoCopyOnTranslate = autoCopy
        }
        state.revision &+= 1
    }

    func updateTargetLanguage(_ code: String) -> TranslatePluginState {
        state.targetLanguageCode = TranslatePluginFormatting.sanitizedTargetSetting(code)
        state.revision &+= 1
        return state
    }

    func cycleTargetLanguage() -> TranslatePluginState {
        let cycle = TranslatePluginFormatting.quickTargetCycle
        if let idx = cycle.firstIndex(of: state.targetLanguageCode) {
            state.targetLanguageCode = cycle[(idx + 1) % cycle.count]
        } else {
            state.targetLanguageCode = cycle[0]
        }
        state.revision &+= 1
        return state
    }

    func applyEngineConfiguration(_ config: TranslationEngineConfiguration) -> TranslatePluginState {
        state.engineConfiguration = config
        state.activeEngineID = config.primaryEngine
        state.revision &+= 1
        return state
    }

    func cycleEngine() -> TranslatePluginState {
        let all = TranslationEngineID.allCases
        if let idx = all.firstIndex(of: state.activeEngineID) {
            state.activeEngineID = all[(idx + 1) % all.count]
        } else {
            state.activeEngineID = .appleOffline
        }
        state.engineConfiguration.primaryEngine = state.activeEngineID
        state.revision &+= 1
        return state
    }

    func selectEngine(_ engine: TranslationEngineID) -> TranslatePluginState {
        state.activeEngineID = engine
        state.engineConfiguration.primaryEngine = engine
        state.revision &+= 1
        return state
    }

    func toggleOutputMode() -> TranslatePluginState {
        state.outputMode = state.outputMode == .translatedOnly ? .bilingual : .translatedOnly
        state.revision &+= 1
        return state
    }

    func setDraft(_ draft: String) -> TranslatePluginState {
        state.draftText = draft
        state.revision &+= 1
        return state
    }

    func recordTranslationSuccess(
        sourceText: String,
        translatedText: String,
        sourceCode: String,
        targetCode: String,
        origin: String
    ) -> TranslatePluginState {
        state.draftText = sourceText
        state.sourceText = sourceText
        state.translatedText = translatedText
        state.sourceLanguageCode = sourceCode
        state.resolvedTargetCode = targetCode
        state.statusMessageKey = nil
        state.missingPackSourceCode = nil
        state.missingPackTargetCode = nil
        state.translatedCount += 1
        state.lastOrigin = origin
        state.revision &+= 1
        return state
    }

    func recordMissingPack(
        sourceText: String,
        sourceCode: String,
        targetCode: String,
        origin: String
    ) -> TranslatePluginState {
        state.draftText = sourceText
        state.sourceText = sourceText
        state.translatedText = ""
        state.sourceLanguageCode = sourceCode
        state.resolvedTargetCode = targetCode
        state.statusMessageKey = "capture.vision.translation.packMissing"
        state.missingPackSourceCode = sourceCode
        state.missingPackTargetCode = targetCode
        state.lastOrigin = origin
        state.revision &+= 1
        return state
    }

    func recordFailure(
        sourceText: String?,
        statusMessageKey: String,
        origin: String
    ) -> TranslatePluginState {
        if let sourceText {
            state.draftText = sourceText
            state.sourceText = sourceText
        }
        state.translatedText = ""
        state.missingPackSourceCode = nil
        state.missingPackTargetCode = nil
        state.statusMessageKey = statusMessageKey
        state.lastOrigin = origin
        state.revision &+= 1
        return state
    }

    func clearResult() -> TranslatePluginState {
        state.draftText = ""
        state.sourceText = ""
        state.translatedText = ""
        state.sourceLanguageCode = nil
        state.resolvedTargetCode = nil
        state.statusMessageKey = nil
        state.missingPackSourceCode = nil
        state.missingPackTargetCode = nil
        state.revision &+= 1
        return state
    }
}

/// Pure language-code normalization and concise badge formatting helpers for `WeaveTranslatePlugin`.
public enum TranslatePluginFormatting {
    public static let quickTargetCycle: [String] = [
        "auto",
        "zh-Hans",
        "en",
        "ja",
        "ko"
    ]

    public static let settingsTargetOptions: [(id: String, titleKey: String)] = [
        ("auto", "plugin.translate.lang.auto"),
        ("zh-Hans", "plugin.translate.lang.zhHans"),
        ("zh-Hant", "plugin.translate.lang.zhHant"),
        ("en", "plugin.translate.lang.en"),
        ("ja", "plugin.translate.lang.ja"),
        ("ko", "plugin.translate.lang.ko"),
        ("fr", "plugin.translate.lang.fr"),
        ("de", "plugin.translate.lang.de"),
        ("es", "plugin.translate.lang.es")
    ]

    public static func sanitizedTargetSetting(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "auto" else {
            return "auto"
        }
        return OfflineTranslationFormatter.normalizedCode(trimmed) ?? "auto"
    }

    public static func targetCodeForService(_ setting: String) -> String? {
        let sanitized = sanitizedTargetSetting(setting)
        return sanitized == "auto" ? nil : sanitized
    }

    public static func shortCode(_ code: String) -> String {
        switch code.lowercased() {
        case "auto": "Auto"
        case "zh-hans", "zh", "zh-cn": "简中"
        case "zh-hant", "zh-tw", "zh-hk": "繁中"
        case "en": "EN"
        case "ja": "日本語"
        case "ko": "한국어"
        case "fr": "FR"
        case "de": "DE"
        case "es": "ES"
        default: code.uppercased()
        }
    }

    /// Truncates a string cleanly for single-line Island collect summaries.
    public static func singleLineSummary(_ text: String, maxCharacters: Int = 56) -> String {
        let flattened = text
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard flattened.count > maxCharacters else { return flattened }
        return String(flattened.prefix(max(1, maxCharacters - 1))) + "…"
    }
}

/// Non-destructive read-only file classifier for Island Drag-to-Translate (`ADR-009`).
public enum TranslateDropPayload: Sendable {
    case text(content: String, filename: String)
    case image(cgImage: CGImage, filename: String)
}

public enum TranslateDropFileReader {
    public static let maxTextFileBytes = 256 * 1024
    public static let maxImageFileBytes = 40 * 1024 * 1024

    private static let plainTextExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "srt", "vtt", "csv", "tsv",
        "log", "yaml", "yml", "xml", "html", "htm", "css", "js", "ts",
        "swift", "py", "rb", "go", "rs", "java", "kt", "c", "h", "cpp", "sh"
    ]

    public static func readFirstSupportedPayload(from urls: [URL]) -> TranslateDropPayload? {
        for rawURL in urls {
            guard rawURL.isFileURL else { continue }
            let url = rawURL.standardizedFileURL
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentTypeKey]),
                  values.isRegularFile == true else {
                continue
            }
            let fileSize = values.fileSize ?? 0
            let ext = url.pathExtension.lowercased()
            let utType = values.contentType ?? UTType(filenameExtension: ext)

            if let utType, utType.conforms(to: .image) {
                guard fileSize > 0, fileSize <= maxImageFileBytes else { continue }
                if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                   let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                    return .image(cgImage: image, filename: url.lastPathComponent)
                }
                continue
            }

            let isTextType = utType?.conforms(to: .text) == true
                || utType?.conforms(to: .plainText) == true
                || plainTextExtensions.contains(ext)
            if isTextType {
                guard fileSize > 0, fileSize <= maxTextFileBytes else { continue }
                if let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
                   let text = String(data: data, encoding: .utf8) {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        return .text(content: trimmed, filename: url.lastPathComponent)
                    }
                }
            }
        }
        return nil
    }
}
