import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Unified Translation Engine Provider Protocol (`ADR-040`)

/// Protocol implemented by all 5 built-in translation backends (Apple Local, Google, Microsoft,
/// OpenAI-Compatible, and Custom HTTP). All online traffic MUST flow exclusively through
/// `PluginNetworkBroker` (`ADR-026`, `BKD-04`); raw `URLSession` is strictly forbidden.
public protocol TranslationEngineProviding: Sendable {
    var engineID: TranslationEngineID { get }

    func translateBatch(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String,
        configuration: TranslationEngineConfiguration,
        network: (any PluginNetworkBroker)?,
        hasSecret: @escaping @Sendable (String) async -> Bool
    ) async -> [OfflineTranslationOutcome]
}

// MARK: - Pure JSONPath & Template Helpers

public enum TranslationTemplateHelper {
    /// Escapes a string so it can safely be embedded inside a JSON string literal (`"..."`).
    public static func jsonStringContentEscaped(_ raw: String) -> String {
        guard let data = try? JSONEncoder().encode(raw),
              let encoded = String(data: data, encoding: .utf8),
              encoded.count >= 2,
              encoded.first == "\"",
              encoded.last == "\"" else {
            return raw
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\t", with: "\\t")
        }
        return String(encoded.dropFirst().dropLast())
    }

    /// Lightweight dot/index JSONPath extractor (supports e.g. `data`, `translations[0].text`, `choices[0].message.content`, `[0][0][0]`).
    public static func extractString(from jsonData: Data, path: String) -> String? {
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPath.isEmpty else {
            return String(data: jsonData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let root = try? JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed]) else {
            return nil
        }
        var current: Any = root
        let tokens = parsePathTokens(trimmedPath)
        guard !tokens.isEmpty else { return nil }
        for token in tokens {
            switch token {
            case .key(let key):
                guard let dict = current as? [String: Any], let next = dict[key] else {
                    return nil
                }
                current = next
            case .index(let idx):
                guard let array = current as? [Any], idx >= 0, idx < array.count else {
                    return nil
                }
                current = array[idx]
            }
        }
        if let str = current as? String {
            return str
        }
        if let num = current as? NSNumber {
            return num.stringValue
        }
        return nil
    }

    private enum PathToken {
        case key(String)
        case index(Int)
    }

    private static func parsePathTokens(_ rawPath: String) -> [PathToken] {
        var path = rawPath
        if path.hasPrefix("$.") {
            path = String(path.dropFirst(2))
        } else if path.hasPrefix("$") {
            path = String(path.dropFirst(1))
        }
        var tokens: [PathToken] = []
        var buffer = ""
        let chars = Array(path)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "." {
                if !buffer.isEmpty {
                    tokens.append(.key(buffer))
                    buffer = ""
                }
                i += 1
            } else if ch == "[" {
                if !buffer.isEmpty {
                    tokens.append(.key(buffer))
                    buffer = ""
                }
                var j = i + 1
                var indexStr = ""
                while j < chars.count && chars[j] != "]" {
                    indexStr.append(chars[j])
                    j += 1
                }
                if let idx = Int(indexStr.trimmingCharacters(in: .whitespaces)) {
                    tokens.append(.index(idx))
                } else {
                    return []
                }
                i = min(chars.count, j + 1)
            } else {
                buffer.append(ch)
                i += 1
            }
        }
        if !buffer.isEmpty {
            if let idx = Int(buffer), !tokens.isEmpty {
                tokens.append(.index(idx))
            } else {
                tokens.append(.key(buffer))
            }
        }
        return tokens
    }

    /// Maps canonical BCP-47 codes to Google Translate codes (`zh-CN` / `zh-TW` / ISO-639-1).
    public static func googleLanguageCode(_ code: String?) -> String? {
        guard let normalized = OfflineTranslationFormatter.normalizedCode(code) else { return nil }
        switch normalized {
        case "zh-Hans": return "zh-CN"
        case "zh-Hant": return "zh-TW"
        default: return normalized
        }
    }

    /// Maps canonical BCP-47 codes to Microsoft Translator v3 codes (`zh-Hans` / `zh-Hant` / ISO-639-1).
    public static func microsoftLanguageCode(_ code: String?) -> String? {
        OfflineTranslationFormatter.normalizedCode(code)
    }

    /// Returns true if the URL points to localhost / loopback (`127.0.0.1`, `::1`, `localhost`).
    public static func isLoopbackURL(_ rawURL: String) -> Bool {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }

    /// Formats a `PluginNetworkError` or HTTP status failure into a clean, redacted error string.
    static func redactedError(_ error: Error) -> String {
        if let netError = error as? PluginNetworkError {
            return netError.errorDescription ?? String(describing: netError)
        }
        return LogRedactor.redact(error.localizedDescription)
    }
}

// MARK: - 1. Apple Local Offline Engine (`Translation.framework`)

public struct AppleOfflineTranslationEngine: TranslationEngineProviding, Sendable {
    public let engineID: TranslationEngineID = .appleOffline
    private let service: any OfflineTranslationProviding

    public init(service: any OfflineTranslationProviding = LiveOfflineTranslationService()) {
        self.service = service
    }

    public func translateBatch(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String,
        configuration: TranslationEngineConfiguration,
        network: (any PluginNetworkBroker)?,
        hasSecret: @escaping @Sendable (String) async -> Bool
    ) async -> [OfflineTranslationOutcome] {
        await service.translateBatchStrictlyOffline(texts, sourceCode: sourceCode, targetCode: targetCode)
    }
}

// MARK: - 2. Google Translate Engine (Official Cloud v2 + Optional Keyless GTX)

public struct GoogleTranslationEngine: TranslationEngineProviding, Sendable {
    public let engineID: TranslationEngineID = .google

    public init() {}

    public func translateBatch(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String,
        configuration: TranslationEngineConfiguration,
        network: (any PluginNetworkBroker)?,
        hasSecret: @escaping @Sendable (String) async -> Bool
    ) async -> [OfflineTranslationOutcome] {
        guard !texts.isEmpty else { return [] }
        guard let network else {
            return texts.map { _ in .failed("Network access is disabled for Translate.") }
        }
        let googleTarget = TranslationTemplateHelper.googleLanguageCode(targetCode) ?? targetCode
        let googleSource = TranslationTemplateHelper.googleLanguageCode(sourceCode)

        switch configuration.googleChannel {
        case .officialAPIKey:
            return await translateViaOfficialCloudV2(
                texts,
                sourceCode: googleSource,
                targetCode: googleTarget,
                canonicalTarget: targetCode,
                network: network,
                hasSecret: hasSecret
            )
        case .keylessWeb:
            return await translateViaKeylessGTX(
                texts,
                sourceCode: googleSource,
                targetCode: googleTarget,
                canonicalTarget: targetCode,
                network: network
            )
        }
    }

    private func translateViaOfficialCloudV2(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String,
        canonicalTarget: String,
        network: any PluginNetworkBroker,
        hasSecret: @Sendable (String) async -> Bool
    ) async -> [OfflineTranslationOutcome] {
        guard await hasSecret(TranslationSecretKey.googleAPIKey) else {
            return texts.map { _ in .failed("Google Cloud Translation API key is not configured.") }
        }
        guard let url = URL(string: "https://\(TranslateOnlineNetworkPolicy.googleOfficialHost)/language/translate/v2") else {
            return texts.map { _ in .failed("Invalid Google Translation URL.") }
        }
        var payload: [String: Any] = [
            "q": texts,
            "target": targetCode,
            "format": "text"
        ]
        if let sourceCode {
            payload["source"] = sourceCode
        }
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return texts.map { _ in .failed("Failed to encode Google Translation payload.") }
        }
        let request = PluginHTTPRequest(
            url: url,
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "X-Goog-Api-Key": "{{secret:\(TranslationSecretKey.googleAPIKey)}}"
            ],
            body: body,
            timeoutSeconds: 15,
            isUserInitiated: true
        )
        do {
            let response = try await network.send(request)
            guard (200..<300).contains(response.statusCode) else {
                return texts.map { _ in .failed("Google API HTTP \(response.statusCode)") }
            }
            guard let json = try? JSONSerialization.jsonObject(with: response.body) as? [String: Any],
                  let dataObj = json["data"] as? [String: Any],
                  let translations = dataObj["translations"] as? [[String: Any]],
                  translations.count == texts.count else {
                return texts.map { _ in .failed("Invalid Google Cloud v2 response payload.") }
            }
            return translations.enumerated().map { idx, item in
                guard let translated = item["translatedText"] as? String else {
                    return .failed("Missing translatedText at index \(idx).")
                }
                let detectedRaw = (item["detectedSourceLanguage"] as? String) ?? sourceCode ?? "en"
                let canonicalSrc = OfflineTranslationFormatter.normalizedCode(detectedRaw) ?? detectedRaw
                return .translated(text: translated, sourceCode: canonicalSrc, targetCode: canonicalTarget)
            }
        } catch {
            let msg = TranslationTemplateHelper.redactedError(error)
            return texts.map { _ in .failed(msg) }
        }
    }

    private func translateViaKeylessGTX(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String,
        canonicalTarget: String,
        network: any PluginNetworkBroker
    ) async -> [OfflineTranslationOutcome] {
        var outcomes: [OfflineTranslationOutcome] = []
        outcomes.reserveCapacity(texts.count)
        for text in texts {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                outcomes.append(.failed("Empty text"))
                continue
            }
            var components = URLComponents()
            components.scheme = "https"
            components.host = TranslateOnlineNetworkPolicy.googleKeylessHost
            components.path = "/translate_a/single"
            components.queryItems = [
                URLQueryItem(name: "client", value: "gtx"),
                URLQueryItem(name: "sl", value: sourceCode ?? "auto"),
                URLQueryItem(name: "tl", value: targetCode),
                URLQueryItem(name: "dt", value: "t"),
                URLQueryItem(name: "q", value: trimmed)
            ]
            guard let url = components.url else {
                outcomes.append(.failed("Invalid Google Translate request URL."))
                continue
            }
            let request = PluginHTTPRequest(
                url: url,
                method: .get,
                headers: ["Accept": "application/json"],
                timeoutSeconds: 12,
                isUserInitiated: true
            )
            do {
                let response = try await network.send(request)
                if response.statusCode == 429 {
                    outcomes.append(.failed("Google keyless rate-limited (HTTP 429); use Official API Key or switch engine."))
                    continue
                }
                guard (200..<300).contains(response.statusCode) else {
                    outcomes.append(.failed("Google Translate HTTP \(response.statusCode)"))
                    continue
                }
                guard let root = try? JSONSerialization.jsonObject(with: response.body) as? [Any],
                      let sentences = root.first as? [Any] else {
                    outcomes.append(.failed("Unexpected Google Translate response."))
                    continue
                }
                let parts = sentences.compactMap { seg -> String? in
                    guard let arr = seg as? [Any], let translatedPart = arr.first as? String else { return nil }
                    return translatedPart
                }
                let combined = parts.joined()
                guard !combined.isEmpty else {
                    outcomes.append(.failed("Empty Google Translate output."))
                    continue
                }
                let detectedRaw = (root.count > 2 ? root[2] as? String : nil) ?? sourceCode ?? "en"
                let canonicalSrc = OfflineTranslationFormatter.normalizedCode(detectedRaw) ?? detectedRaw
                outcomes.append(.translated(text: combined, sourceCode: canonicalSrc, targetCode: canonicalTarget))
            } catch PluginNetworkError.redirectToUnauthorizedHost(let host) {
                outcomes.append(.failed("Google keyless rate-limited / anti-bot check (redirect to \(host)); use Official API Key or switch engine."))
            } catch {
                outcomes.append(.failed(TranslationTemplateHelper.redactedError(error)))
            }
        }
        return outcomes
    }
}

// MARK: - 3. Microsoft Translator Engine (Azure Official v3 + Optional Edge Keyless)

public struct MicrosoftTranslationEngine: TranslationEngineProviding, Sendable {
    public let engineID: TranslationEngineID = .microsoft

    public init() {}

    public func clearCachedToken() async {}

    public func translateBatch(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String,
        configuration: TranslationEngineConfiguration,
        network: (any PluginNetworkBroker)?,
        hasSecret: @escaping @Sendable (String) async -> Bool
    ) async -> [OfflineTranslationOutcome] {
        guard !texts.isEmpty else { return [] }
        guard let network else {
            return texts.map { _ in .failed("Network access is disabled for Translate.") }
        }
        let msTarget = TranslationTemplateHelper.microsoftLanguageCode(targetCode) ?? targetCode
        let msSource = TranslationTemplateHelper.microsoftLanguageCode(sourceCode)

        switch configuration.microsoftChannel {
        case .azureOfficial:
            guard await hasSecret(TranslationSecretKey.microsoftAPIKey) else {
                return texts.map { _ in .failed("Microsoft Azure Translator API key is not configured.") }
            }
            var headers: [String: String] = [
                "Content-Type": "application/json",
                "Ocp-Apim-Subscription-Key": "{{secret:\(TranslationSecretKey.microsoftAPIKey)}}"
            ]
            let region = configuration.microsoftRegion.trimmingCharacters(in: .whitespacesAndNewlines)
            if !region.isEmpty && region.lowercased() != "global" {
                headers["Ocp-Apim-Subscription-Region"] = region
            }
            return await postTranslatorV3(
                host: TranslateOnlineNetworkPolicy.microsoftOfficialHost,
                texts: texts,
                sourceCode: msSource,
                targetCode: msTarget,
                canonicalTarget: targetCode,
                headers: headers,
                network: network
            )

        case .edgeKeyless:
            // Microsoft retired legacy `edge.microsoft.com/translate/auth` (HTTP 404);
            // the current Edge keyless endpoint is `POST https://edge.microsoft.com/translate/translatetext`
            // accepting a JSON string array and returning standard Translator v3 JSON.
            return await postEdgeTranslateText(
                texts: texts,
                sourceCode: msSource,
                targetCode: msTarget,
                canonicalTarget: targetCode,
                network: network
            )
        }
    }

    private func postEdgeTranslateText(
        texts: [String],
        sourceCode: String?,
        targetCode: String,
        canonicalTarget: String,
        network: any PluginNetworkBroker
    ) async -> [OfflineTranslationOutcome] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = TranslateOnlineNetworkPolicy.microsoftEdgeAuthHost
        components.path = "/translate/translatetext"
        var queryItems: [URLQueryItem] = []
        if let sourceCode {
            queryItems.append(URLQueryItem(name: "from", value: sourceCode))
        }
        queryItems.append(URLQueryItem(name: "to", value: targetCode))
        components.queryItems = queryItems
        guard let url = components.url else {
            return texts.map { _ in .failed("Invalid Microsoft Edge Translator URL.") }
        }
        guard let body = try? JSONSerialization.data(withJSONObject: texts) else {
            return texts.map { _ in .failed("Failed to encode Microsoft Edge Translator payload.") }
        }
        let request = PluginHTTPRequest(
            url: url,
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "Accept": "application/json"
            ],
            body: body,
            timeoutSeconds: 15,
            isUserInitiated: true
        )
        return await sendAndParseTranslatorV3(
            request: request,
            expectedCount: texts.count,
            sourceCode: sourceCode,
            canonicalTarget: canonicalTarget,
            network: network
        )
    }

    private func postTranslatorV3(
        host: String,
        texts: [String],
        sourceCode: String?,
        targetCode: String,
        canonicalTarget: String,
        headers: [String: String],
        network: any PluginNetworkBroker
    ) async -> [OfflineTranslationOutcome] {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/translate"
        var queryItems = [
            URLQueryItem(name: "api-version", value: "3.0"),
            URLQueryItem(name: "to", value: targetCode)
        ]
        if let sourceCode {
            queryItems.append(URLQueryItem(name: "from", value: sourceCode))
        }
        components.queryItems = queryItems
        guard let url = components.url else {
            return texts.map { _ in .failed("Invalid Microsoft Translator URL.") }
        }
        let items = texts.map { ["Text": $0] }
        guard let body = try? JSONSerialization.data(withJSONObject: items) else {
            return texts.map { _ in .failed("Failed to encode Microsoft Translator payload.") }
        }
        let request = PluginHTTPRequest(
            url: url,
            method: .post,
            headers: headers,
            body: body,
            timeoutSeconds: 15,
            isUserInitiated: true
        )
        return await sendAndParseTranslatorV3(
            request: request,
            expectedCount: texts.count,
            sourceCode: sourceCode,
            canonicalTarget: canonicalTarget,
            network: network
        )
    }

    private func sendAndParseTranslatorV3(
        request: PluginHTTPRequest,
        expectedCount: Int,
        sourceCode: String?,
        canonicalTarget: String,
        network: any PluginNetworkBroker
    ) async -> [OfflineTranslationOutcome] {
        do {
            let response = try await network.send(request)
            guard (200..<300).contains(response.statusCode) else {
                return Array(repeating: .failed("Microsoft Translator HTTP \(response.statusCode)"), count: expectedCount)
            }
            guard let array = try? JSONSerialization.jsonObject(with: response.body) as? [[String: Any]],
                  array.count == expectedCount else {
                return Array(repeating: .failed("Invalid Microsoft Translator v3 response."), count: expectedCount)
            }
            return array.enumerated().map { idx, entry in
                guard let translations = entry["translations"] as? [[String: Any]],
                      let first = translations.first,
                      let translated = first["text"] as? String else {
                    return .failed("Missing translation at index \(idx).")
                }
                let detectedObj = entry["detectedLanguage"] as? [String: Any]
                let detectedRaw = (detectedObj?["language"] as? String) ?? sourceCode ?? "en"
                let canonicalSrc = OfflineTranslationFormatter.normalizedCode(detectedRaw) ?? detectedRaw
                return .translated(text: translated, sourceCode: canonicalSrc, targetCode: canonicalTarget)
            }
        } catch {
            let msg = TranslationTemplateHelper.redactedError(error)
            return Array(repeating: .failed(msg), count: expectedCount)
        }
    }
}

// MARK: - 4. OpenAI-Compatible LLM Translation Engine (OpenAI / DeepSeek / Gemini / Local Ollama)

public struct OpenAICompatibleTranslationEngine: TranslationEngineProviding, Sendable {
    public let engineID: TranslationEngineID = .openAICompatible

    public init() {}

    public func translateBatch(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String,
        configuration: TranslationEngineConfiguration,
        network: (any PluginNetworkBroker)?,
        hasSecret: @escaping @Sendable (String) async -> Bool
    ) async -> [OfflineTranslationOutcome] {
        guard !texts.isEmpty else { return [] }
        guard let network else {
            return texts.map { _ in .failed("Network access is disabled for Translate.") }
        }
        guard let endpointURL = Self.resolveCompletionsURL(from: configuration.openAIBaseURL) else {
            return texts.map { _ in .failed("Invalid OpenAI-compatible Base URL.") }
        }
        let model = configuration.openAIModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            return texts.map { _ in .failed("Model name is empty.") }
        }

        var headers: [String: String] = ["Content-Type": "application/json"]
        if await hasSecret(TranslationSecretKey.openAIAPIKey) {
            headers["Authorization"] = "Bearer {{secret:\(TranslationSecretKey.openAIAPIKey)}}"
        }

        let targetName = OfflineTranslationFormatter.localizedLanguageName(for: targetCode, preferChinese: false)
        let inferredSource = sourceCode ?? LiveOfflineTranslationService.detectLanguageCode(for: texts[0])

        // Multi-block batch path (e.g. P1 in-place image overlay): attempt single structured JSON array call first.
        if texts.count > 1, texts.count <= 24 {
            if let batched = await requestBatchJSON(
                texts: texts,
                targetName: targetName,
                inferredSource: inferredSource,
                canonicalTarget: targetCode,
                model: model,
                customPrompt: configuration.openAISystemPrompt,
                endpointURL: endpointURL,
                headers: headers,
                network: network
            ) {
                return batched
            }
        }

        var results: [OfflineTranslationOutcome] = []
        results.reserveCapacity(texts.count)
        for text in texts {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                results.append(.failed("Empty text"))
                continue
            }
            let src = sourceCode ?? LiveOfflineTranslationService.detectLanguageCode(for: trimmed)
            let outcome = await requestSingle(
                text: trimmed,
                targetName: targetName,
                sourceCode: src,
                canonicalTarget: targetCode,
                model: model,
                customPrompt: configuration.openAISystemPrompt,
                endpointURL: endpointURL,
                headers: headers,
                network: network
            )
            results.append(outcome)
        }
        return results
    }

    public static func resolveCompletionsURL(from rawBaseURL: String) -> URL? {
        var trimmed = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.lowercased().hasSuffix("/chat/completions") {
            return URL(string: trimmed)
        }
        return URL(string: "\(trimmed)/chat/completions")
    }

    private func requestSingle(
        text: String,
        targetName: String,
        sourceCode: String,
        canonicalTarget: String,
        model: String,
        customPrompt: String,
        endpointURL: URL,
        headers: [String: String],
        network: any PluginNetworkBroker
    ) async -> OfflineTranslationOutcome {
        let basePrompt = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let systemPrompt = basePrompt.isEmpty
            ? "You are a precise translator. Translate the user's text into \(targetName). Preserve formatting, code identifiers, and line breaks. Output ONLY the translated text with no explanations."
            : "\(basePrompt)\nTarget language: \(targetName). Output ONLY the translated text."

        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.1,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text]
            ]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return .failed("Failed to encode OpenAI payload.")
        }
        let request = PluginHTTPRequest(
            url: endpointURL,
            method: .post,
            headers: headers,
            body: body,
            timeoutSeconds: 20,
            isUserInitiated: true
        )
        do {
            let response = try await network.send(request)
            guard (200..<300).contains(response.statusCode) else {
                return .failed("OpenAI-compatible HTTP \(response.statusCode)")
            }
            guard let rawContent = TranslationTemplateHelper.extractString(
                from: response.body,
                path: "choices[0].message.content"
            ) else {
                return .failed("Missing choices[0].message.content in response.")
            }
            let cleaned = rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { return .failed("Empty model translation.") }
            return .translated(text: cleaned, sourceCode: sourceCode, targetCode: canonicalTarget)
        } catch {
            return .failed(TranslationTemplateHelper.redactedError(error))
        }
    }

    private func requestBatchJSON(
        texts: [String],
        targetName: String,
        inferredSource: String,
        canonicalTarget: String,
        model: String,
        customPrompt: String,
        endpointURL: URL,
        headers: [String: String],
        network: any PluginNetworkBroker
    ) async -> [OfflineTranslationOutcome]? {
        guard let inputJSON = try? JSONSerialization.data(withJSONObject: texts),
              let inputString = String(data: inputJSON, encoding: .utf8) else {
            return nil
        }
        let extra = customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = extra.isEmpty ? "" : "\(extra)\n"
        let systemPrompt = "\(prefix)Translate every string in the input JSON array into \(targetName). Return ONLY a valid JSON array of strings of the exact same length (\(texts.count)), preserving order."

        let payload: [String: Any] = [
            "model": model,
            "temperature": 0.1,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": inputString]
            ]
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        let request = PluginHTTPRequest(
            url: endpointURL,
            method: .post,
            headers: headers,
            body: body,
            timeoutSeconds: 25,
            isUserInitiated: true
        )
        guard let response = try? await network.send(request),
              (200..<300).contains(response.statusCode),
              let rawContent = TranslationTemplateHelper.extractString(
                  from: response.body,
                  path: "choices[0].message.content"
              ) else {
            return nil
        }
        let unwrapped = Self.stripCodeFence(rawContent)
        guard let arrayData = unwrapped.data(using: .utf8),
              let decoded = try? JSONSerialization.jsonObject(with: arrayData) as? [String],
              decoded.count == texts.count else {
            return nil
        }
        return decoded.map { translated in
            .translated(
                text: translated.trimmingCharacters(in: .whitespacesAndNewlines),
                sourceCode: inferredSource,
                targetCode: canonicalTarget
            )
        }
    }

    private static func stripCodeFence(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }
        var lines = trimmed.split(whereSeparator: \.isNewline).map(String.init)
        if !lines.isEmpty && lines[0].hasPrefix("```") {
            lines.removeFirst()
        }
        if let last = lines.last, last.trimmingCharacters(in: .whitespaces) == "```" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 5. Generic Custom HTTP Template Engine (DeepLX / LibreTranslate / Private Gateways)

public struct CustomHTTPTranslationEngine: TranslationEngineProviding, Sendable {
    public let engineID: TranslationEngineID = .customHTTP

    public init() {}

    public func translateBatch(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String,
        configuration: TranslationEngineConfiguration,
        network: (any PluginNetworkBroker)?,
        hasSecret: @escaping @Sendable (String) async -> Bool
    ) async -> [OfflineTranslationOutcome] {
        guard !texts.isEmpty else { return [] }
        guard let network else {
            return texts.map { _ in .failed("Network access is disabled for Translate.") }
        }
        let rawURLTemplate = configuration.customHTTPURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURLTemplate.isEmpty else {
            return texts.map { _ in .failed("Custom HTTP endpoint URL is not configured.") }
        }

        var baseHeaders = Self.parseHeadersJSON(configuration.customHTTPHeadersJSON)
        let usesSecretAlready = baseHeaders.values.contains { $0.contains("{{secret:") }
        if !usesSecretAlready {
            if await hasSecret(TranslationSecretKey.customAPIKey) {
                baseHeaders["Authorization"] = "Bearer {{secret:\(TranslationSecretKey.customAPIKey)}}"
            }
        }
        let hasContentType = baseHeaders.keys.contains { $0.caseInsensitiveCompare("Content-Type") == .orderedSame }
        if configuration.customHTTPMethod != .get && !hasContentType {
            baseHeaders["Content-Type"] = "application/json"
        }

        var results: [OfflineTranslationOutcome] = []
        results.reserveCapacity(texts.count)
        for text in texts {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                results.append(.failed("Empty text"))
                continue
            }
            let resolvedSource = sourceCode ?? LiveOfflineTranslationService.detectLanguageCode(for: trimmed)
            let urlEncodedText = TranslationTemplateHelper.urlQueryValueEncoded(trimmed)
            let urlEncodedSource = TranslationTemplateHelper.urlQueryValueEncoded(resolvedSource)
            let urlEncodedTarget = TranslationTemplateHelper.urlQueryValueEncoded(targetCode)
            let renderedURLString = TranslationTemplateHelper.renderTemplate(
                rawURLTemplate,
                replacements: [
                    "{{text}}": urlEncodedText,
                    "{{source}}": urlEncodedSource,
                    "{{target}}": urlEncodedTarget,
                ]
            )
            guard let url = URL(string: renderedURLString) else {
                results.append(.failed("Invalid Custom HTTP URL."))
                continue
            }

            let bodyData: Data?
            if configuration.customHTTPMethod == .get {
                bodyData = nil
            } else {
                let escapedText = TranslationTemplateHelper.jsonStringContentEscaped(trimmed)
                let escapedSource = TranslationTemplateHelper.jsonStringContentEscaped(resolvedSource)
                let escapedTarget = TranslationTemplateHelper.jsonStringContentEscaped(targetCode)
                let template = configuration.customHTTPBodyTemplate.isEmpty
                    ? TranslationEngineConfiguration.defaultCustomBodyTemplate
                    : configuration.customHTTPBodyTemplate
                let renderedBody = TranslationTemplateHelper.renderTemplate(
                    template,
                    replacements: [
                        "{{text}}": escapedText,
                        "{{source}}": escapedSource,
                        "{{target}}": escapedTarget,
                    ]
                )
                bodyData = Data(renderedBody.utf8)
            }

            let request = PluginHTTPRequest(
                url: url,
                method: configuration.customHTTPMethod,
                headers: baseHeaders,
                body: bodyData,
                timeoutSeconds: 18,
                isUserInitiated: true
            )
            do {
                let response = try await network.send(request)
                guard (200..<300).contains(response.statusCode) else {
                    results.append(.failed("Custom HTTP \(response.statusCode)"))
                    continue
                }
                guard let extracted = TranslationTemplateHelper.extractString(
                    from: response.body,
                    path: configuration.customHTTPResponsePath
                )?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !extracted.isEmpty else {
                    results.append(.failed("Response path '\(configuration.customHTTPResponsePath)' returned no text."))
                    continue
                }
                results.append(.translated(text: extracted, sourceCode: resolvedSource, targetCode: targetCode))
            } catch {
                results.append(.failed(TranslationTemplateHelper.redactedError(error)))
            }
        }
        return results
    }

    public static func parseHeadersJSON(_ raw: String) -> [String: String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        var headers: [String: String] = [:]
        for (key, value) in dict {
            let cleanKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanKey.isEmpty else { continue }
            if let str = value as? String {
                headers[cleanKey] = str
            }
        }
        return headers
    }
}

extension TranslationTemplateHelper {
    /// RFC 3986 unreserved characters (`ALPHA / DIGIT / "-" / "." / "_" / "~"`),
    /// ensuring query parameter delimiters (`&`, `=`, `+`, `?`, `#`, `;`) are percent-encoded.
    private static let rfc3986Unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    public static func urlQueryValueEncoded(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: rfc3986Unreserved) ?? raw
    }

    /// Single-pass placeholder substitution so replacement text containing another placeholder
    /// token (e.g., `{{source}}` or `{{target}}` inside user text) is never substituted a second time.
    public static func renderTemplate(_ template: String, replacements: [String: String]) -> String {
        guard !template.isEmpty, !replacements.isEmpty else { return template }
        let orderedKeys = replacements.keys.sorted { $0.count > $1.count }
        var output = ""
        output.reserveCapacity(template.count + 64)
        var cursor = template.startIndex
        while cursor < template.endIndex {
            var matchedKey: String?
            for key in orderedKeys where template[cursor...].hasPrefix(key) {
                matchedKey = key
                break
            }
            if let key = matchedKey, let replacement = replacements[key] {
                output.append(replacement)
                cursor = template.index(cursor, offsetBy: key.count)
            } else {
                output.append(template[cursor])
                cursor = template.index(after: cursor)
            }
        }
        return output
    }
}
