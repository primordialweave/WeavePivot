import Foundation
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices

private actor MockTranslationNetworkBroker: PluginNetworkBroker {
    private(set) var requests: [PluginHTTPRequest] = []
    private var handler: @Sendable (PluginHTTPRequest) async throws -> PluginHTTPResponse

    init(handler: @escaping @Sendable (PluginHTTPRequest) async throws -> PluginHTTPResponse) {
        self.handler = handler
    }

    func setHandler(_ next: @escaping @Sendable (PluginHTTPRequest) async throws -> PluginHTTPResponse) {
        self.handler = next
    }

    func send(_ request: PluginHTTPRequest) async throws -> PluginHTTPResponse {
        requests.append(request)
        return try await handler(request)
    }

    func isNetworkEnabled() async -> Bool { true }
    func approvedHosts() async -> Set<String> { [] }
}

private struct StubAppleLocalService: OfflineTranslationProviding {
    let prefix: String

    init(prefix: String = "[Apple] ") {
        self.prefix = prefix
    }

    func supportedLanguageCodes() async -> [String] { ["zh-Hans", "en", "ja"] }

    func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String) {
        ("en", preferredTargetCode ?? "zh-Hans")
    }

    func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        let translated = "\(prefix)\(text)"
        let formatted = OfflineTranslationFormatter.format(source: text, translated: translated, mode: outputMode)
        return .translated(text: formatted, sourceCode: sourceCode ?? "en", targetCode: targetCode ?? "zh-Hans")
    }

    func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        texts.map { .translated(text: "\(prefix)\($0)", sourceCode: sourceCode ?? "en", targetCode: targetCode ?? "zh-Hans") }
    }
}

final class TranslationRouterTests: XCTestCase {
    func testGoogleOfficialCloudV2AndKeylessGTXAdapters() async throws {
        // 1. Official Google Cloud v2 batch translation + Keychain header template injection
        let broker = MockTranslationNetworkBroker { req in
            XCTAssertEqual(req.url.host, TranslateOnlineNetworkPolicy.googleOfficialHost)
            XCTAssertEqual(req.headers["X-Goog-Api-Key"], "{{secret:\(TranslationSecretKey.googleAPIKey)}}")
            let json = #"{"data":{"translations":[{"translatedText":"你好","detectedSourceLanguage":"en"},{"translatedText":"世界","detectedSourceLanguage":"en"}]}}"#
            return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: TranslateOnlineNetworkPolicy.googleOfficialHost)
        }
        var cfg = TranslationEngineConfiguration(
            primaryEngine: .google,
            fallbackToAppleOffline: false,
            googleChannel: .officialAPIKey
        )
        let router = TranslationRouter(
            configuration: cfg,
            appleService: StubAppleLocalService(),
            networkProvider: { broker },
            hasSecretProvider: { $0 == TranslationSecretKey.googleAPIKey }
        )

        let batch = await router.translateBatch(["Hello", "World"], sourceCode: nil, targetCode: "zh-Hans")
        XCTAssertEqual(batch, [
            .translated(text: "你好", sourceCode: "en", targetCode: "zh-Hans"),
            .translated(text: "世界", sourceCode: "en", targetCode: "zh-Hans")
        ])
        let recorded = await broker.requests
        XCTAssertEqual(recorded.count, 1, "Google Cloud v2 must batch multiple blocks into a single HTTP request")

        // 2. Community keyless GTX channel
        await broker.setHandler { req in
            XCTAssertEqual(req.url.host, TranslateOnlineNetworkPolicy.googleKeylessHost)
            let gtx = #"[[["温润青玉","Liquid Jade",null,null,1]],null,"en"]"#
            return PluginHTTPResponse(statusCode: 200, body: Data(gtx.utf8), finalHost: TranslateOnlineNetworkPolicy.googleKeylessHost)
        }
        cfg.googleChannel = .keylessWeb
        router.updateConfiguration(cfg)
        let keyless = await router.translate("Liquid Jade", sourceCode: nil, targetCode: "zh-Hans", allowFallback: false)
        XCTAssertEqual(keyless, .translated(text: "温润青玉", sourceCode: "en", targetCode: "zh-Hans"))
    }

    func testMicrosoftAzureV3AndEdgeKeylessTokenCaching() async throws {
        // 1. Official Azure Translator v3 with Region header & multi-item batching
        let broker = MockTranslationNetworkBroker { req in
            XCTAssertEqual(req.url.host, TranslateOnlineNetworkPolicy.microsoftOfficialHost)
            XCTAssertEqual(req.headers["Ocp-Apim-Subscription-Key"], "{{secret:\(TranslationSecretKey.microsoftAPIKey)}}")
            XCTAssertEqual(req.headers["Ocp-Apim-Subscription-Region"], "eastasia")
            let body = #"[{"detectedLanguage":{"language":"en"},"translations":[{"text":"织枢"}]},{"detectedLanguage":{"language":"en"},"translations":[{"text":"织岛"}]}]"#
            return PluginHTTPResponse(statusCode: 200, body: Data(body.utf8), finalHost: TranslateOnlineNetworkPolicy.microsoftOfficialHost)
        }
        var cfg = TranslationEngineConfiguration(
            primaryEngine: .microsoft,
            fallbackToAppleOffline: false,
            microsoftChannel: .azureOfficial,
            microsoftRegion: "eastasia"
        )
        let router = TranslationRouter(
            configuration: cfg,
            appleService: StubAppleLocalService(),
            networkProvider: { broker },
            hasSecretProvider: { $0 == TranslationSecretKey.microsoftAPIKey }
        )
        let azureBatch = await router.translateBatch(["WeavePivot", "WeaveIsland"], targetCode: "zh-Hans")
        XCTAssertEqual(azureBatch, [
            .translated(text: "织枢", sourceCode: "en", targetCode: "zh-Hans"),
            .translated(text: "织岛", sourceCode: "en", targetCode: "zh-Hans")
        ])

        // 2. Edge keyless channel posts directly to `edge.microsoft.com/translate/translatetext` (no legacy `/translate/auth` 404)
        let edgeBroker = MockTranslationNetworkBroker { req in
            XCTAssertEqual(req.url.host, TranslateOnlineNetworkPolicy.microsoftEdgeAuthHost)
            XCTAssertEqual(req.url.path, "/translate/translatetext")
            XCTAssertEqual(req.method, .post)
            let parsedStrings = (try? JSONSerialization.jsonObject(with: req.body ?? Data())) as? [String]
            XCTAssertNotNil(parsedStrings)
            let body = #"[{"detectedLanguage":{"language":"en"},"translations":[{"text":"边缘译文"}]}]"#
            return PluginHTTPResponse(statusCode: 200, body: Data(body.utf8), finalHost: TranslateOnlineNetworkPolicy.microsoftEdgeAuthHost)
        }
        cfg.microsoftChannel = .edgeKeyless
        let edgeRouter = TranslationRouter(
            configuration: cfg,
            appleService: StubAppleLocalService(),
            networkProvider: { edgeBroker },
            hasSecretProvider: { _ in false }
        )
        let first = await edgeRouter.translate("Alpha", targetCode: "zh-Hans", allowFallback: false)
        let second = await edgeRouter.translate("Beta", targetCode: "zh-Hans", allowFallback: false)
        XCTAssertEqual(first.translatedText, "边缘译文")
        XCTAssertEqual(second.translatedText, "边缘译文")
        let edgeRequests = await edgeBroker.requests
        XCTAssertEqual(edgeRequests.count, 2)
        XCTAssertTrue(edgeRequests.allSatisfy { $0.url.path == "/translate/translatetext" })
    }

    func testAppleColdStartAvailabilityRetryAndGoogleRedirectDiagnostics() async throws {
        // 1. Simulated `translationd` cold-boot: call 1 returns transient `.supported` (1.00🟡), call 2 flips `.installed` (🟢)
        enum MockStatus: Equatable { case supported, installed }
        actor SequenceCounter {
            var calls = 0
            func next() -> MockStatus {
                calls += 1
                return calls == 1 ? .supported : .installed
            }
        }
        let seq = SequenceCounter()
        let settled = await LiveOfflineTranslationService.resolveAvailabilityWithColdStartRetry(
            retryDelaysNanoseconds: [1_000_000, 1_000_000],
            isTransientPending: { $0 == .supported },
            check: { await seq.next() }
        )
        XCTAssertEqual(settled, .installed)
        let totalChecks = await seq.calls
        XCTAssertEqual(totalChecks, 2)

        // Genuinely uninstalled pair stays `.supported` cleanly after bounded retries
        let missing = await LiveOfflineTranslationService.resolveAvailabilityWithColdStartRetry(
            retryDelaysNanoseconds: [1_000_000, 1_000_000],
            isTransientPending: { $0 == .supported },
            check: { MockStatus.supported }
        )
        XCTAssertEqual(missing, .supported)

        // 2. Google keyless redirect to www.google.com/sorry surfaces clear rate-limit / anti-bot guidance
        var googleCfg = TranslationEngineConfiguration(primaryEngine: .google, googleChannel: .keylessWeb)
        googleCfg.fallbackToAppleOffline = false
        let redirectBroker = MockTranslationNetworkBroker { _ in
            throw PluginNetworkError.redirectToUnauthorizedHost("www.google.com")
        }
        let redirectRouter = TranslationRouter(
            configuration: googleCfg,
            appleService: StubAppleLocalService(),
            networkProvider: { redirectBroker },
            hasSecretProvider: { _ in false }
        )
        let probe = await redirectRouter.testConnection(for: .google)
        XCTAssertFalse(probe.succeeded)
        XCTAssertTrue(probe.errorMessage?.contains("rate-limited") == true)
        XCTAssertTrue(probe.errorMessage?.contains("Official API Key") == true)
    }

    func testOpenAICompatibleBatchAndLocalOllamaWithoutKey() async throws {
        // 1. Structured JSON batch translation with code fence stripping
        let broker = MockTranslationNetworkBroker { req in
            XCTAssertEqual(req.url.absoluteString, "https://api.deepseek.com/v1/chat/completions")
            XCTAssertEqual(req.headers["Authorization"], "Bearer {{secret:\(TranslationSecretKey.openAIAPIKey)}}")
            let content = "```json\n[\"第一行\", \"第二行\"]\n```"
            let escaped = TranslationTemplateHelper.jsonStringContentEscaped(content)
            let json = #"{"choices":[{"message":{"content":"\#(escaped)"}}]}"#
            return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: "api.deepseek.com")
        }
        let cfg = TranslationEngineConfiguration(
            primaryEngine: .openAICompatible,
            fallbackToAppleOffline: false,
            openAIBaseURL: "https://api.deepseek.com/v1/",
            openAIModel: "deepseek-chat"
        )
        let router = TranslationRouter(
            configuration: cfg,
            appleService: StubAppleLocalService(),
            networkProvider: { broker },
            hasSecretProvider: { $0 == TranslationSecretKey.openAIAPIKey }
        )
        let batch = await router.translateBatch(["Line 1", "Line 2"], targetCode: "zh-Hans")
        XCTAssertEqual(batch.compactMap(\.translatedText), ["第一行", "第二行"])
        let reqs = await broker.requests
        XCTAssertEqual(reqs.count, 1)

        // 2. Local Ollama (127.0.0.1) works without an API key AND is treated as local (not blocked by cloud sensitive filter)
        let ollamaBroker = MockTranslationNetworkBroker { req in
            XCTAssertEqual(req.url.absoluteString, "http://127.0.0.1:11434/v1/chat/completions")
            XCTAssertNil(req.headers["Authorization"], "Local Ollama without stored key must not emit Authorization header")
            let json = #"{"choices":[{"message":{"content":"本地大模型译文"}}]}"#
            return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: "127.0.0.1")
        }
        let ollamaCfg = TranslationEngineConfiguration(
            primaryEngine: .openAICompatible,
            fallbackToAppleOffline: false,
            blockSensitiveContentFromCloud: true,
            openAIBaseURL: "http://127.0.0.1:11434/v1",
            openAIModel: "qwen2.5:7b"
        )
        let ollamaRouter = TranslationRouter(
            configuration: ollamaCfg,
            appleService: StubAppleLocalService(),
            networkProvider: { ollamaBroker },
            hasSecretProvider: { _ in false },
            sensitiveTextChecker: { _ in true }
        )
        let localOutcome = await ollamaRouter.translate("Secret local doc", targetCode: "zh-Hans", allowFallback: false)
        XCTAssertEqual(localOutcome.translatedText, "本地大模型译文")
    }

    func testCustomHTTPTemplateSubstitutionJSONPathAndAutoSecret() async throws {
        // Verify JSONPathLite extraction across nested objects & arrays
        let sampleJSON = Data(#"{"data":{"translations":[{"text":"青玉译文"}]}}"#.utf8)
        XCTAssertEqual(
            TranslationTemplateHelper.extractString(from: sampleJSON, path: "data.translations[0].text"),
            "青玉译文"
        )

        let broker = MockTranslationNetworkBroker { req in
            XCTAssertEqual(req.url.absoluteString, "https://translate.example.com/v1/translate")
            XCTAssertEqual(req.headers["Authorization"], "Bearer {{secret:\(TranslationSecretKey.customAPIKey)}}")
            XCTAssertEqual(req.headers["X-Workspace"], "weavepivot")
            let bodyString = String(data: req.body ?? Data(), encoding: .utf8) ?? ""
            XCTAssertTrue(bodyString.contains("Hello \\\"Quote\\\""))
            XCTAssertTrue(bodyString.contains("\"target_lang\":\"zh-Hans\""))
            return PluginHTTPResponse(statusCode: 200, body: sampleJSON, finalHost: "translate.example.com")
        }
        let cfg = TranslationEngineConfiguration(
            primaryEngine: .customHTTP,
            fallbackToAppleOffline: false,
            customHTTPURL: "https://translate.example.com/v1/translate",
            customHTTPMethod: .post,
            customHTTPHeadersJSON: #"{"X-Workspace":"weavepivot"}"#,
            customHTTPBodyTemplate: TranslationEngineConfiguration.defaultCustomBodyTemplate,
            customHTTPResponsePath: "data.translations[0].text"
        )
        let router = TranslationRouter(
            configuration: cfg,
            appleService: StubAppleLocalService(),
            networkProvider: { broker },
            hasSecretProvider: { $0 == TranslationSecretKey.customAPIKey }
        )
        let outcome = await router.translate("Hello \"Quote\"", targetCode: "zh-Hans", allowFallback: false)
        XCTAssertEqual(outcome.translatedText, "青玉译文")
    }

    func testRouterLRUCacheSensitiveContentGateMistShieldAndAppleFallback() async throws {
        let broker = MockTranslationNetworkBroker { _ in
            let gtx = #"[[["缓存译文","Cache Me",null,null,1]],null,"en"]"#
            return PluginHTTPResponse(statusCode: 200, body: Data(gtx.utf8), finalHost: TranslateOnlineNetworkPolicy.googleKeylessHost)
        }
        let cfg = TranslationEngineConfiguration(
            primaryEngine: .google,
            fallbackToAppleOffline: true,
            blockSensitiveContentFromCloud: true,
            googleChannel: .keylessWeb
        )
        let router = TranslationRouter(
            configuration: cfg,
            appleService: StubAppleLocalService(prefix: "[LocalFallback] "),
            networkProvider: { broker },
            hasSecretProvider: { _ in false },
            sensitiveTextChecker: { $0.contains("SECRET_TOKEN") }
        )

        // 1. LRU cache deduplicates identical translation requests
        let r1 = await router.translate("Cache Me", targetCode: "zh-Hans")
        let r2 = await router.translate("Cache Me", targetCode: "zh-Hans")
        XCTAssertEqual(r1.translatedText, "缓存译文")
        XCTAssertEqual(r2.translatedText, "缓存译文")
        let countAfterCacheHit = await broker.requests.count
        XCTAssertEqual(countAfterCacheHit, 1)

        // 2. Sensitive text NEVER leaves the device to cloud; automatically falls back to Apple Local
        let sensitiveOutcome = await router.translate("My key is SECRET_TOKEN_123", targetCode: "zh-Hans")
        XCTAssertEqual(sensitiveOutcome.translatedText, "[LocalFallback] My key is SECRET_TOKEN_123")
        let countAfterSensitive = await broker.requests.count
        XCTAssertEqual(countAfterSensitive, 1, "Sensitive text must not hit cloud network broker")

        // 3. Network failure falls back to Apple Local during normal translation, but surfaces error in testConnection()
        await broker.setHandler { _ in throw PluginNetworkError.networkDisabledByUser }
        let fallbackOutcome = await router.translate("Offline resilience", targetCode: "zh-Hans")
        XCTAssertEqual(fallbackOutcome.translatedText, "[LocalFallback] Offline resilience")

        let probe = await router.testConnection(for: .google)
        XCTAssertFalse(probe.succeeded)
        XCTAssertNotNil(probe.errorMessage)

        // 4. clearCache() flushes cached items so subsequent calls re-evaluate
        await router.clearCache()
        let postClear = await router.translate("Cache Me", targetCode: "zh-Hans")
        XCTAssertEqual(postClear.translatedText, "[LocalFallback] Cache Me")
    }
}
