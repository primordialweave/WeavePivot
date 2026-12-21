import CryptoKit
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - In-Memory Content-Hashed LRU Cache (`ADR-006`, `ADR-040`)

private actor TranslationMemoryLRUCache {
    private struct Entry {
        let key: String
        let outcome: OfflineTranslationOutcome
    }

    private let maxEntries: Int
    private var entries: [Entry] = []

    init(maxEntries: Int = 128) {
        self.maxEntries = max(16, maxEntries)
    }

    func get(key: String) -> OfflineTranslationOutcome? {
        guard let idx = entries.firstIndex(where: { $0.key == key }) else { return nil }
        let entry = entries.remove(at: idx)
        entries.append(entry)
        return entry.outcome
    }

    func set(key: String, outcome: OfflineTranslationOutcome) {
        guard outcome.isSuccess else { return }
        if let idx = entries.firstIndex(where: { $0.key == key }) {
            entries.remove(at: idx)
        }
        entries.append(Entry(key: key, outcome: outcome))
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }
}

// MARK: - Unified Multi-Engine Translation Router (`ADR-040`)

/// Single cross-stage translation router orchestrating:
/// 1. All 5 built-in engines (Apple Local, Google, Microsoft, OpenAI-Compatible, Custom HTTP)
/// 2. Content-hashed in-memory LRU cache (purged immediately under Mist Shield)
/// 3. Pre-flight `SensitiveContentFilter` outbound guard (blocks API keys / tokens / private keys from leaving device)
/// 4. Optional automatic fallback to Apple Local offline engine on transport/authorization/rate-limit failure
public final class TranslationRouter: @unchecked Sendable, OfflineTranslationProviding {
    private let lock = NSLock()
    private var configurationStorage: TranslationEngineConfiguration

    private let appleEngine: AppleOfflineTranslationEngine
    private let googleEngine: GoogleTranslationEngine
    private let microsoftEngine: MicrosoftTranslationEngine
    private let openAIEngine: OpenAICompatibleTranslationEngine
    private let customHTTPEngine: CustomHTTPTranslationEngine
    private let cache = TranslationMemoryLRUCache(maxEntries: 128)

    private let networkProvider: @Sendable () -> (any PluginNetworkBroker)?
    private let hasSecretProvider: @Sendable (String) async -> Bool
    private let sensitiveTextChecker: @Sendable (String) -> Bool
    private let mistActiveProvider: @Sendable () -> Bool

    public init(
        configuration: TranslationEngineConfiguration = TranslationEngineConfiguration(),
        appleService: any OfflineTranslationProviding = LiveOfflineTranslationService(),
        networkProvider: @escaping @Sendable () -> (any PluginNetworkBroker)? = { nil },
        hasSecretProvider: @escaping @Sendable (String) async -> Bool = { _ in false },
        sensitiveTextChecker: @escaping @Sendable (String) -> Bool = { text in
            SensitiveContentFilter(isEnabled: true).match(in: text) != nil
        },
        mistActiveProvider: @escaping @Sendable () -> Bool = { false }
    ) {
        self.configurationStorage = configuration
        self.appleEngine = AppleOfflineTranslationEngine(service: appleService)
        self.googleEngine = GoogleTranslationEngine()
        self.microsoftEngine = MicrosoftTranslationEngine()
        self.openAIEngine = OpenAICompatibleTranslationEngine()
        self.customHTTPEngine = CustomHTTPTranslationEngine()
        self.networkProvider = networkProvider
        self.hasSecretProvider = hasSecretProvider
        self.sensitiveTextChecker = sensitiveTextChecker
        self.mistActiveProvider = mistActiveProvider
    }

    public var configuration: TranslationEngineConfiguration {
        lock.withLock { configurationStorage }
    }

    public func updateConfiguration(_ next: TranslationEngineConfiguration) {
        lock.withLock {
            configurationStorage = next
        }
    }

    public func clearCache() async {
        await cache.clear()
        await microsoftEngine.clearCachedToken()
    }

    // MARK: - OfflineTranslationProviding Conformance

    public func supportedLanguageCodes() async -> [String] {
        let base = ["zh-Hans", "zh-Hant", "en", "ja", "ko", "fr", "de", "es", "ru", "ar", "it", "pt"]
        let config = configuration
        if config.primaryEngine != .appleOffline {
            return base
        }
        let appleCodes = await LiveOfflineTranslationService().supportedLanguageCodes()
        return appleCodes.isEmpty ? base : appleCodes
    }

    public func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String) {
        LiveOfflineTranslationService().inferLanguagePair(
            for: text,
            preferredTargetCode: preferredTargetCode,
            systemPreferredLanguages: systemPreferredLanguages
        )
    }

    public func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        await translate(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode,
            engineOverride: .appleOffline,
            allowFallback: false
        )
    }

    public func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        await translateBatch(
            texts,
            sourceCode: sourceCode,
            targetCode: targetCode,
            engineOverride: .appleOffline,
            allowFallback: false
        )
    }

    public func translateWithEngine(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode,
        engineOverride: TranslationEngineID?
    ) async -> OfflineTranslationOutcome {
        await translate(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode,
            engineOverride: engineOverride
        )
    }

    public func translateBatchWithEngine(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?,
        engineOverride: TranslationEngineID?
    ) async -> [OfflineTranslationOutcome] {
        await translateBatch(
            texts,
            sourceCode: sourceCode,
            targetCode: targetCode,
            engineOverride: engineOverride
        )
    }

    // MARK: - Multi-Engine Routed Entry Points

    public func translate(
        _ text: String,
        sourceCode: String? = nil,
        targetCode: String? = nil,
        outputMode: OfflineTranslationOutputMode = .translatedOnly,
        engineOverride: TranslationEngineID? = nil,
        allowFallback: Bool = true
    ) async -> OfflineTranslationOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failed("Empty text") }

        let outcomes = await translateBatch(
            [trimmed],
            sourceCode: sourceCode,
            targetCode: targetCode,
            engineOverride: engineOverride,
            allowFallback: allowFallback
        )
        guard let first = outcomes.first else {
            return .failed("Translation returned empty output")
        }
        switch first {
        case .translated(let translated, let src, let dst):
            let formatted = OfflineTranslationFormatter.format(
                source: trimmed,
                translated: translated,
                mode: outputMode
            )
            return .translated(text: formatted, sourceCode: src, targetCode: dst)
        default:
            return first
        }
    }

    public func translateBatch(
        _ texts: [String],
        sourceCode: String? = nil,
        targetCode: String? = nil,
        engineOverride: TranslationEngineID? = nil,
        allowFallback: Bool = true
    ) async -> [OfflineTranslationOutcome] {
        guard !texts.isEmpty else { return [] }
        guard !mistActiveProvider() else {
            return texts.map { _ in .failed("Mist Shield active") }
        }

        let config = configuration
        let chosenEngine = engineOverride ?? config.primaryEngine
        let sample = texts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        guard !sample.isEmpty else {
            return texts.map { _ in .failed("Empty text") }
        }

        let resolvedTarget: String
        if let explicit = OfflineTranslationFormatter.normalizedCode(targetCode) {
            resolvedTarget = explicit
        } else {
            resolvedTarget = inferLanguagePair(
                for: sample,
                preferredTargetCode: nil,
                systemPreferredLanguages: Locale.preferredLanguages
            ).targetCode
        }
        let normalizedSource = OfflineTranslationFormatter.normalizedCode(sourceCode)

        // Pre-flight Sensitive Content Gate: never transmit API keys / private keys / credentials to non-localhost cloud APIs.
        let targetsCloud = isRemoteCloudEngine(chosenEngine, configuration: config)
        if targetsCloud && config.blockSensitiveContentFromCloud {
            let containsSensitive = texts.contains { sensitiveTextChecker($0) }
            if containsSensitive {
                if allowFallback && config.fallbackToAppleOffline {
                    return await appleEngine.translateBatch(
                        texts,
                        sourceCode: normalizedSource,
                        targetCode: resolvedTarget,
                        configuration: config,
                        network: nil,
                        hasSecret: hasSecretProvider
                    )
                }
                return texts.map { _ in .failed("Sensitive content blocked from cloud translation.") }
            }
        }

        // Check content-hashed LRU cache per item before dispatching any network / framework work.
        let cachePrefix = cacheNamespace(for: chosenEngine, configuration: config, source: normalizedSource, target: resolvedTarget)
        var results = Array<OfflineTranslationOutcome?>(repeating: nil, count: texts.count)
        var uncachedIndices: [Int] = []
        var uncachedTexts: [String] = []
        for (idx, item) in texts.enumerated() {
            let key = cacheKey(namespace: cachePrefix, text: item)
            if let cached = await cache.get(key: key) {
                results[idx] = cached
            } else {
                uncachedIndices.append(idx)
                uncachedTexts.append(item)
            }
        }
        if uncachedTexts.isEmpty {
            return results.compactMap { $0 }
        }

        let engine = provider(for: chosenEngine)
        let network = chosenEngine.requiresNetwork ? networkProvider() : nil
        var fresh = await engine.translateBatch(
            uncachedTexts,
            sourceCode: normalizedSource,
            targetCode: resolvedTarget,
            configuration: config,
            network: network,
            hasSecret: hasSecretProvider
        )

        // Fallback to Apple Local offline engine when an online backend fails and fallback is permitted.
        var cacheWritePrefix = cachePrefix
        let allFailedOnline = chosenEngine.requiresNetwork && fresh.allSatisfy { !$0.isSuccess }
        if allFailedOnline && allowFallback && config.fallbackToAppleOffline {
            let fallbackOutcomes = await appleEngine.translateBatch(
                uncachedTexts,
                sourceCode: normalizedSource,
                targetCode: resolvedTarget,
                configuration: config,
                network: nil,
                hasSecret: hasSecretProvider
            )
            if fallbackOutcomes.contains(where: \.isSuccess) {
                fresh = fallbackOutcomes
                // Store offline fallback results under Apple Local's namespace so they never poison
                // the primary cloud engine's cache after network recovery.
                cacheWritePrefix = cacheNamespace(
                    for: .appleOffline,
                    configuration: config,
                    source: normalizedSource,
                    target: resolvedTarget
                )
            }
        }

        for (offset, originalIdx) in uncachedIndices.enumerated() {
            let outcome = offset < fresh.count ? fresh[offset] : .failed("Translation batch mismatch")
            results[originalIdx] = outcome
            if outcome.isSuccess {
                let key = cacheKey(namespace: cacheWritePrefix, text: uncachedTexts[offset])
                await cache.set(key: key, outcome: outcome)
            }
        }

        return results.map { $0 ?? .failed("Translation failed") }
    }

    /// Probes connectivity for a specific engine without falling back to Apple Local.
    public func testConnection(
        for engineID: TranslationEngineID,
        configurationOverride: TranslationEngineConfiguration? = nil
    ) async -> TranslationConnectivityCheckResult {
        let effectiveConfig = configurationOverride ?? configuration

        let started = ProcessInfo.processInfo.systemUptime
        let engine = provider(for: engineID)
        let network = engineID.requiresNetwork ? networkProvider() : nil
        let outcomes = await engine.translateBatch(
            ["Hello"],
            sourceCode: "en",
            targetCode: "zh-Hans",
            configuration: effectiveConfig,
            network: network,
            hasSecret: hasSecretProvider
        )
        let elapsedMs = max(1, Int(((ProcessInfo.processInfo.systemUptime - started) * 1000).rounded()))
        guard let first = outcomes.first else {
            return TranslationConnectivityCheckResult(
                engineID: engineID,
                succeeded: false,
                latencyMs: elapsedMs,
                errorMessage: "Empty response"
            )
        }
        switch first {
        case .translated(let text, _, _):
            return TranslationConnectivityCheckResult(
                engineID: engineID,
                succeeded: true,
                latencyMs: elapsedMs,
                sampleOutput: text
            )
        case .languagePackNotInstalled(let src, let dst):
            return TranslationConnectivityCheckResult(
                engineID: engineID,
                succeeded: false,
                latencyMs: elapsedMs,
                errorMessage: "Offline language pack not installed (\(src) → \(dst))"
            )
        case .unsupportedLanguagePair(let src, let dst):
            return TranslationConnectivityCheckResult(
                engineID: engineID,
                succeeded: false,
                latencyMs: elapsedMs,
                errorMessage: "Unsupported language pair (\(src) → \(dst))"
            )
        case .failed(let message):
            return TranslationConnectivityCheckResult(
                engineID: engineID,
                succeeded: false,
                latencyMs: elapsedMs,
                errorMessage: message
            )
        }
    }

    // MARK: - Internal Helpers

    private func provider(for engineID: TranslationEngineID) -> any TranslationEngineProviding {
        switch engineID {
        case .appleOffline: appleEngine
        case .google: googleEngine
        case .microsoft: microsoftEngine
        case .openAICompatible: openAIEngine
        case .customHTTP: customHTTPEngine
        }
    }

    private func isRemoteCloudEngine(
        _ engineID: TranslationEngineID,
        configuration: TranslationEngineConfiguration
    ) -> Bool {
        switch engineID {
        case .appleOffline:
            return false
        case .google, .microsoft:
            return true
        case .openAICompatible:
            return !TranslationTemplateHelper.isLoopbackURL(configuration.openAIBaseURL)
        case .customHTTP:
            return !TranslationTemplateHelper.isLoopbackURL(configuration.customHTTPURL)
        }
    }

    private func cacheNamespace(
        for engineID: TranslationEngineID,
        configuration: TranslationEngineConfiguration,
        source: String?,
        target: String
    ) -> String {
        let variant: String = switch engineID {
        case .appleOffline: "local"
        case .google: configuration.googleChannel.rawValue
        case .microsoft: "\(configuration.microsoftChannel.rawValue):\(configuration.microsoftRegion)"
        case .openAICompatible: "\(configuration.openAIBaseURL)|\(configuration.openAIModel)"
        case .customHTTP: "\(configuration.customHTTPURL)|\(configuration.customHTTPResponsePath)"
        }
        return "\(engineID.rawValue)|\(variant)|\(source ?? "auto")|\(target)"
    }

    private func cacheKey(namespace: String, text: String) -> String {
        let digest = SHA256.hash(data: Data("\(namespace)\u{1F}\(text)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Process-Wide Active Translation Provider Registry (`ADR-040`)

/// Holds the active `OfflineTranslationProviding` instance installed by `ApplicationController` so every
/// UI surface (Capture Studio, Jade Pinning, Asset Windows, Clipboard, Desk, Toolbox, Flow, Island, Intents)
/// transparently shares the user's configured `TranslationRouter`, while headless tests stay cleanly isolated
/// on `LiveOfflineTranslationService()` by default.
public final class TranslationServiceRegistry: @unchecked Sendable {
    public static let shared = TranslationServiceRegistry()

    private let lock = NSLock()
    private var providerStorage: any OfflineTranslationProviding = LiveOfflineTranslationService()

    private init() {}

    public var current: any OfflineTranslationProviding {
        lock.withLock { providerStorage }
    }

    /// Returns the configured primary engine when `TranslationRouter` is installed, or `.appleOffline` otherwise.
    public var activePrimaryEngineID: TranslationEngineID {
        (current as? TranslationRouter)?.configuration.primaryEngine ?? .appleOffline
    }

    public func install(_ provider: any OfflineTranslationProviding) {
        lock.withLock {
            providerStorage = provider
        }
    }

    public func resetToDefault() {
        lock.withLock {
            providerStorage = LiveOfflineTranslationService()
        }
    }
}

/// Dynamic forwarding proxy that always dispatches to `TranslationServiceRegistry.shared.current`
/// without suffering from stored-property initialization order (`ADR-040`).
public struct RoutedTranslationService: OfflineTranslationProviding, Sendable {
    public init() {}

    public func supportedLanguageCodes() async -> [String] {
        await TranslationServiceRegistry.shared.current.supportedLanguageCodes()
    }

    public func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String) {
        TranslationServiceRegistry.shared.current.inferLanguagePair(
            for: text,
            preferredTargetCode: preferredTargetCode,
            systemPreferredLanguages: systemPreferredLanguages
        )
    }

    public func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        await TranslationServiceRegistry.shared.current.translateStrictlyOffline(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode
        )
    }

    public func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        await TranslationServiceRegistry.shared.current.translateBatchStrictlyOffline(
            texts,
            sourceCode: sourceCode,
            targetCode: targetCode
        )
    }

    public func translateWithEngine(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode,
        engineOverride: TranslationEngineID?
    ) async -> OfflineTranslationOutcome {
        await TranslationServiceRegistry.shared.current.translateWithEngine(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode,
            engineOverride: engineOverride
        )
    }

    public func translateBatchWithEngine(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?,
        engineOverride: TranslationEngineID?
    ) async -> [OfflineTranslationOutcome] {
        await TranslationServiceRegistry.shared.current.translateBatchWithEngine(
            texts,
            sourceCode: sourceCode,
            targetCode: targetCode,
            engineOverride: engineOverride
        )
    }

    public func translate(
        _ text: String,
        sourceCode: String? = nil,
        targetCode: String? = nil,
        outputMode: OfflineTranslationOutputMode = .translatedOnly,
        engineOverride: TranslationEngineID? = nil
    ) async -> OfflineTranslationOutcome {
        if let router = TranslationServiceRegistry.shared.current as? TranslationRouter {
            return await router.translate(
                text,
                sourceCode: sourceCode,
                targetCode: targetCode,
                outputMode: outputMode,
                engineOverride: engineOverride
            )
        }
        return await TranslationServiceRegistry.shared.current.translateStrictlyOffline(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode
        )
    }
}
