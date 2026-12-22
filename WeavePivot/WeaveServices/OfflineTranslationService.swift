import AppKit
import Foundation
import NaturalLanguage
import Translation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Protocolized On-Device Translation Contract (`ADR-006`, `CAP-P2-05`)

/// Protocolized 100% strictly offline translation boundary so Flow, Capture, Clipboard, Desk, and Toolbox
/// can share a single on-device engine while unit tests inject deterministic mocks without requiring downloaded packs.
public protocol OfflineTranslationProviding: Sendable {
    func supportedLanguageCodes() async -> [String]

    func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String)

    func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome

    func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome]

    func translateWithEngine(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode,
        engineOverride: TranslationEngineID?
    ) async -> OfflineTranslationOutcome

    func translateBatchWithEngine(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?,
        engineOverride: TranslationEngineID?
    ) async -> [OfflineTranslationOutcome]
}

public extension OfflineTranslationProviding {
    func translateWithEngine(
        _ text: String,
        sourceCode: String? = nil,
        targetCode: String? = nil,
        outputMode: OfflineTranslationOutputMode = .translatedOnly,
        engineOverride: TranslationEngineID? = nil
    ) async -> OfflineTranslationOutcome {
        await translateStrictlyOffline(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode
        )
    }

    func translateBatchWithEngine(
        _ texts: [String],
        sourceCode: String? = nil,
        targetCode: String? = nil,
        engineOverride: TranslationEngineID? = nil
    ) async -> [OfflineTranslationOutcome] {
        await translateBatchStrictlyOffline(
            texts,
            sourceCode: sourceCode,
            targetCode: targetCode
        )
    }

    func inferLanguagePair(
        for text: String,
        preferredTargetCode: String? = nil
    ) -> (sourceCode: String, targetCode: String) {
        inferLanguagePair(
            for: text,
            preferredTargetCode: preferredTargetCode,
            systemPreferredLanguages: Locale.preferredLanguages
        )
    }

    func translateStrictlyOffline(
        _ text: String,
        sourceCode: String? = nil,
        targetCode: String? = nil,
        outputMode: OfflineTranslationOutputMode = .translatedOnly
    ) async -> OfflineTranslationOutcome {
        await translateStrictlyOffline(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode
        )
    }

    func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String? = nil,
        targetCode: String? = nil
    ) async -> [OfflineTranslationOutcome] {
        await translateBatchStrictlyOffline(texts, sourceCode: sourceCode, targetCode: targetCode)
    }
}

// MARK: - Lightweight Remembered Target Preference

/// Persists the user's last manually chosen target language code locally so dialogs stay consistent across surfaces.
public enum OfflineTranslationPreferences {
    private static let targetKey = "weavepivot.offlineTranslation.preferredTargetCode"
    private static let outputModeKey = "weavepivot.offlineTranslation.preferredOutputMode"

    public static var preferredTargetCode: String? {
        get {
            guard let raw = UserDefaults.standard.string(forKey: targetKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  raw.lowercased() != "auto" else {
                return nil
            }
            return raw
        }
        set {
            let cleaned = newValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let cleaned, !cleaned.isEmpty, cleaned.lowercased() != "auto" {
                UserDefaults.standard.set(cleaned, forKey: targetKey)
            } else {
                UserDefaults.standard.removeObject(forKey: targetKey)
            }
        }
    }

    public static var preferredOutputMode: OfflineTranslationOutputMode {
        get {
            guard let raw = UserDefaults.standard.string(forKey: outputModeKey),
                  let mode = OfflineTranslationOutputMode(rawValue: raw) else {
                return .translatedOnly
            }
            return mode
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: outputModeKey)
        }
    }
}

/// Typed error thrown by plugin asset transforms when strictly offline translation cannot proceed (`ADR-006`).
public enum OfflineTranslationTransformError: Error, LocalizedError, Equatable, Sendable {
    case emptyInput
    case languagePackNotInstalled(sourceCode: String, targetCode: String)
    case unsupportedLanguagePair(sourceCode: String, targetCode: String)
    case failed(String)

    public var localizationKey: String {
        switch self {
        case .emptyInput: "capture.vision.empty"
        case .languagePackNotInstalled: "capture.vision.translation.packMissing"
        case .unsupportedLanguagePair: "capture.vision.translation.unsupported"
        case .failed: "capture.vision.translation.failed"
        }
    }

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "No text available to translate."
        case .languagePackNotInstalled(let src, let dst):
            return "Offline translation language pack not installed (\(src) -> \(dst))."
        case .unsupportedLanguagePair(let src, let dst):
            return "Unsupported translation language pair (\(src) -> \(dst))."
        case .failed(let message):
            return message
        }
    }
}

// MARK: - Formatting & Language Inference Helpers

public enum OfflineTranslationFormatter {
    public static func format(
        source: String,
        translated: String,
        mode: OfflineTranslationOutputMode
    ) -> String {
        switch mode {
        case .translatedOnly:
            return translated
        case .bilingual:
            let cleanSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanTarget = translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanSource.isEmpty else { return cleanTarget }
            guard !cleanTarget.isEmpty else { return cleanSource }
            return "\(cleanSource)\n\n\(cleanTarget)"
        }
    }

    /// Normalizes a BCP-47 / NLLanguage code into the minimal form accepted by `Translation.framework`.
    public static func normalizedCode(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.lowercased() != "auto" else {
            return nil
        }
        let lower = trimmed.lowercased()
        if lower == "zh" || lower == "zh-cn" || lower == "zh-sg" || lower.hasPrefix("zh-hans") {
            return "zh-Hans"
        }
        if lower == "zh-tw" || lower == "zh-hk" || lower == "zh-mo" || lower.hasPrefix("zh-hant") {
            return "zh-Hant"
        }
        if lower.hasPrefix("en-") || lower == "en" {
            return "en"
        }
        if lower.hasPrefix("ja-") || lower == "ja" {
            return "ja"
        }
        if lower.hasPrefix("ko-") || lower == "ko" {
            return "ko"
        }
        if lower.hasPrefix("fr-") || lower == "fr" {
            return "fr"
        }
        if lower.hasPrefix("de-") || lower == "de" {
            return "de"
        }
        if lower.hasPrefix("es-") || lower == "es" {
            return "es"
        }
        if lower.hasPrefix("it-") || lower == "it" {
            return "it"
        }
        if lower.hasPrefix("pt-") || lower == "pt" {
            return "pt"
        }
        if lower.hasPrefix("ru-") || lower == "ru" {
            return "ru"
        }
        if lower.hasPrefix("ar-") || lower == "ar" {
            return "ar"
        }
        return Locale.Language(identifier: trimmed).minimalIdentifier
    }

    public static func displayName(for code: String, autoLabel: String? = nil, locale: Locale = .current) -> String {
        if code.lowercased() == "auto" {
            return autoLabel ?? "Auto"
        }
        return locale.localizedString(forIdentifier: code) ?? code
    }

    /// Infers whether the active UI localization table is Chinese (handles in-app language overrides cleanly).
    public static func prefersChineseUI(localize: ((String) -> String)? = nil) -> Bool {
        if let localize {
            let probe = localize("capture.action.copy")
            if probe != "capture.action.copy" {
                return probe.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
            }
            let altProbe = localize("plugin.translate.title")
            if altProbe != "plugin.translate.title" {
                return altProbe.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
            }
        }
        return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") == true
    }

    /// Human-readable localized language name (e.g. `"英语"` / `"简体中文"` in Chinese UI; `"English"` / `"Simplified Chinese"` in English UI).
    public static func localizedLanguageName(
        for code: String,
        preferChinese: Bool? = nil,
        autoLabel: String? = nil
    ) -> String {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return code }
        let useChinese = preferChinese ?? prefersChineseUI()
        if trimmed.lowercased() == "auto" {
            return autoLabel ?? (useChinese ? "自动识别" : "Auto")
        }
        let canonical = normalizedCode(trimmed) ?? trimmed
        if useChinese {
            switch canonical {
            case "zh-Hans": return "简体中文"
            case "zh-Hant": return "繁体中文"
            case "en": return "英语"
            case "ja": return "日语"
            case "ko": return "韩语"
            case "fr": return "法语"
            case "de": return "德语"
            case "es": return "西班牙语"
            case "ru": return "俄语"
            case "ar": return "阿拉伯语"
            case "it": return "意大利语"
            case "pt": return "葡萄牙语"
            default:
                return Locale(identifier: "zh-Hans").localizedString(forIdentifier: canonical) ?? canonical
            }
        } else {
            switch canonical {
            case "zh-Hans": return "Simplified Chinese"
            case "zh-Hant": return "Traditional Chinese"
            case "en": return "English"
            case "ja": return "Japanese"
            case "ko": return "Korean"
            case "fr": return "French"
            case "de": return "German"
            case "es": return "Spanish"
            case "ru": return "Russian"
            case "ar": return "Arabic"
            case "it": return "Italian"
            case "pt": return "Portuguese"
            default:
                return Locale(identifier: "en").localizedString(forIdentifier: canonical) ?? canonical
            }
        }
    }

    /// Formats a localized source → target pair pill (e.g. `"英语 → 简体中文"` instead of raw `"en → zh-Hans"`).
    public static func pairDisplayLabel(
        source: String,
        target: String,
        localize: ((String) -> String)? = nil
    ) -> String {
        let useChinese = prefersChineseUI(localize: localize)
        let srcName = localizedLanguageName(for: source, preferChinese: useChinese)
        let dstName = localizedLanguageName(for: target, preferChinese: useChinese)
        return "\(srcName) → \(dstName)"
    }
}

// MARK: - Live On-Device Translation Service (`Translation.framework` + `NaturalLanguage`)

/// Strictly on-device translation engine powered by macOS 26+ `LanguageAvailability` & `TranslationSession(installedSource:target:)`.
/// Guarantees zero cloud upload: if the required offline language pack is not locally installed, blocks translation instead
/// of triggering Apple's online consent dialog (`F-03`, `ADR-006`).
public struct LiveOfflineTranslationService: OfflineTranslationProviding, Sendable {
    public init() {}

    public func supportedLanguageCodes() async -> [String] {
        await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier)
    }

    /// Deterministic local multi-language detection (`NLLanguageRecognizer` + script-ratio fallback) with zero network calls.
    public static func detectLanguageCode(for text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "en" }

        var cjkCount = 0
        var kanaCount = 0
        var hangulCount = 0
        var cyrillicCount = 0
        var arabicCount = 0
        var latinCount = 0

        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) || (0x31F0...0x31FF).contains(v) {
                kanaCount += 1
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v) {
                hangulCount += 1
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                cjkCount += 1
            } else if (0x0400...0x04FF).contains(v) {
                cyrillicCount += 1
            } else if (0x0600...0x06FF).contains(v) {
                arabicCount += 1
            } else if (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || (0x00C0...0x024F).contains(v) {
                latinCount += 1
            }
        }

        if kanaCount >= 2 { return "ja" }
        if hangulCount >= 2 { return "ko" }
        if cyrillicCount >= 3 && cyrillicCount > latinCount { return "ru" }
        if arabicCount >= 3 && arabicCount > latinCount { return "ar" }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 2)
        if let dominant = recognizer.dominantLanguage {
            let confidence = hypotheses[dominant] ?? 0
            switch dominant {
            case .japanese where kanaCount > 0 || confidence >= 0.7:
                return "ja"
            case .korean where hangulCount > 0 || confidence >= 0.7:
                return "ko"
            case .simplifiedChinese where cjkCount > 0:
                return "zh-Hans"
            case .traditionalChinese where cjkCount > 0:
                return "zh-Hant"
            case .french where confidence >= 0.65:
                return "fr"
            case .german where confidence >= 0.65:
                return "de"
            case .spanish where confidence >= 0.65:
                return "es"
            case .italian where confidence >= 0.65:
                return "it"
            case .portuguese where confidence >= 0.65:
                return "pt"
            case .russian where confidence >= 0.65:
                return "ru"
            case .arabic where confidence >= 0.65:
                return "ar"
            case .english where cjkCount < 2:
                return "en"
            default:
                break
            }
        }

        let cjkLatinTotal = cjkCount + latinCount
        if cjkCount >= 2 && (cjkLatinTotal == 0 || Double(cjkCount) / Double(cjkLatinTotal) >= 0.25) {
            return "zh-Hans"
        }
        return "en"
    }

    /// Deterministic local language-pair inference supporting multi-language inputs and optional remembered target language.
    public func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String) {
        let source = Self.detectLanguageCode(for: text)

        if let explicitTarget = OfflineTranslationFormatter.normalizedCode(preferredTargetCode),
           explicitTarget != source {
            return (source, explicitTarget)
        }

        if source == "zh-Hans" || source == "zh-Hant" {
            return (source, "en")
        }
        if source == "en" {
            return ("en", "zh-Hans")
        }

        // Third language (e.g. ja, ko, fr, de, es): default to user's primary locale language if Chinese, else English.
        let primaryLocale = systemPreferredLanguages.first.flatMap(OfflineTranslationFormatter.normalizedCode)
        if let primaryLocale, primaryLocale != source,
           (primaryLocale == "zh-Hans" || primaryLocale == "zh-Hant" || primaryLocale == "en") {
            return (source, primaryLocale)
        }
        return (source, "zh-Hans")
    }

    /// Polls `LanguageAvailability` across a brief cold-start settle window when `translationd` first boots.
    ///
    /// On macOS 26+, a freshly spawned (or idle-restarted) `translationd` emits an initial transient
    /// `1.00🟡` snapshot (~85 ms) mapped to `.supported` before finishing local asset scan (~80–150 ms later)
    /// and flipping to `🟢 .installed`. Re-checking briefly prevents spurious first-call failures without
    /// altering true `.supported` / `.unsupported` results.
    public static func resolveAvailabilityWithColdStartRetry<Status: Equatable>(
        retryDelaysNanoseconds: [UInt64] = [180_000_000, 280_000_000],
        isTransientPending: (Status) -> Bool,
        check: () async -> Status
    ) async -> Status {
        var current = await check()
        guard isTransientPending(current) else { return current }
        for delay in retryDelaysNanoseconds {
            try? await Task.sleep(nanoseconds: delay)
            if Task.isCancelled { return current }
            current = await check()
            if !isTransientPending(current) {
                return current
            }
        }
        return current
    }

    private func resolvedAvailability(
        from source: Locale.Language,
        to target: Locale.Language
    ) async -> LanguageAvailability.Status {
        await Self.resolveAvailabilityWithColdStartRetry(
            isTransientPending: { status in
                if case .supported = status { return true }
                return false
            },
            check: {
                await LanguageAvailability().status(from: source, to: target)
            }
        )
    }

    private func translateBatchWithColdStartRetry(
        _ texts: [String],
        source: Locale.Language,
        target: Locale.Language,
        sourceCode: String,
        targetCode: String
    ) async -> [OfflineTranslationOutcome] {
        for attempt in 0..<2 {
            let session = TranslationSession(installedSource: source, target: target)
            var outcomes: [OfflineTranslationOutcome] = []
            outcomes.reserveCapacity(texts.count)
            var hitColdStartError = false

            for (idx, item) in texts.enumerated() {
                let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    outcomes.append(.failed("Empty text"))
                    continue
                }
                do {
                    let response = try await session.translate(trimmed)
                    outcomes.append(.translated(
                        text: response.targetText,
                        sourceCode: sourceCode,
                        targetCode: targetCode
                    ))
                } catch {
                    if attempt == 0 && idx == 0 && !Task.isCancelled {
                        hitColdStartError = true
                        break
                    }
                    outcomes.append(.failed(LogRedactor.redact(error.localizedDescription)))
                }
            }

            if hitColdStartError {
                try? await Task.sleep(nanoseconds: 180_000_000)
                if Task.isCancelled {
                    return texts.map { _ in .failed("Translation cancelled") }
                }
                continue
            }
            return outcomes
        }
        return texts.map { _ in .failed("Translation failed") }
    }

    public func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failed("Empty text")
        }

        let resolved = resolveLanguagePair(for: trimmed, sourceCode: sourceCode, targetCode: targetCode)
        guard resolved.sourceCode != resolved.targetCode else {
            return .unsupportedLanguagePair(sourceCode: resolved.sourceCode, targetCode: resolved.targetCode)
        }

        let source = Locale.Language(identifier: resolved.sourceCode)
        let target = Locale.Language(identifier: resolved.targetCode)
        let status = await resolvedAvailability(from: source, to: target)

        switch status {
        case .installed:
            let results = await translateBatchWithColdStartRetry(
                [trimmed],
                source: source,
                target: target,
                sourceCode: resolved.sourceCode,
                targetCode: resolved.targetCode
            )
            guard let first = results.first else {
                return .failed("Translation failed")
            }
            switch first {
            case .translated(let translated, let src, let dst):
                let finalText = OfflineTranslationFormatter.format(
                    source: trimmed,
                    translated: translated,
                    mode: outputMode
                )
                return .translated(text: finalText, sourceCode: src, targetCode: dst)
            default:
                return first
            }

        case .supported:
            return .languagePackNotInstalled(sourceCode: resolved.sourceCode, targetCode: resolved.targetCode)

        case .unsupported:
            return .unsupportedLanguagePair(sourceCode: resolved.sourceCode, targetCode: resolved.targetCode)

        @unknown default:
            return .languagePackNotInstalled(sourceCode: resolved.sourceCode, targetCode: resolved.targetCode)
        }
    }

    public func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        guard !texts.isEmpty else { return [] }
        let sample = texts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard !sample.isEmpty else {
            return texts.map { _ in .failed("Empty text") }
        }

        let resolved = resolveLanguagePair(for: sample, sourceCode: sourceCode, targetCode: targetCode)
        guard resolved.sourceCode != resolved.targetCode else {
            return texts.map { _ in
                .unsupportedLanguagePair(sourceCode: resolved.sourceCode, targetCode: resolved.targetCode)
            }
        }

        let source = Locale.Language(identifier: resolved.sourceCode)
        let target = Locale.Language(identifier: resolved.targetCode)
        let status = await resolvedAvailability(from: source, to: target)

        switch status {
        case .installed:
            return await translateBatchWithColdStartRetry(
                texts,
                source: source,
                target: target,
                sourceCode: resolved.sourceCode,
                targetCode: resolved.targetCode
            )

        case .supported:
            return texts.map { _ in
                .languagePackNotInstalled(sourceCode: resolved.sourceCode, targetCode: resolved.targetCode)
            }

        case .unsupported:
            return texts.map { _ in
                .unsupportedLanguagePair(sourceCode: resolved.sourceCode, targetCode: resolved.targetCode)
            }

        @unknown default:
            return texts.map { _ in
                .languagePackNotInstalled(sourceCode: resolved.sourceCode, targetCode: resolved.targetCode)
            }
        }
    }

    private func resolveLanguagePair(
        for text: String,
        sourceCode: String?,
        targetCode: String?
    ) -> (sourceCode: String, targetCode: String) {
        let normalizedSource = OfflineTranslationFormatter.normalizedCode(sourceCode)
        let normalizedTarget = OfflineTranslationFormatter.normalizedCode(targetCode)
        if let normalizedSource, let normalizedTarget {
            return (normalizedSource, normalizedTarget)
        }
        let inferred = inferLanguagePair(
            for: text,
            preferredTargetCode: normalizedTarget,
            systemPreferredLanguages: Locale.preferredLanguages
        )
        let finalSource = normalizedSource ?? inferred.sourceCode
        let finalTarget: String
        if let normalizedTarget {
            finalTarget = normalizedTarget
        } else if finalSource == inferred.targetCode {
            finalTarget = (finalSource == "en") ? "zh-Hans" : "en"
        } else {
            finalTarget = inferred.targetCode
        }
        return (finalSource, finalTarget)
    }

    /// Opens macOS System Settings → General → Language & Region where users can download offline translation packs.
    @MainActor
    public static func openSystemLanguageSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
