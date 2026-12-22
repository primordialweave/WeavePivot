import Foundation

// MARK: - Multi-Engine Translation Contracts (`ADR-006`, `ADR-026`, `ADR-040`)

/// Canonical translation backend identifiers shared across Layer 0..4 (`WeavePluginKit` -> `WeaveServices` -> `App` / `Plugins`).
public enum TranslationEngineID: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    /// macOS 26+ on-device `Translation.framework` (default, 100% offline, zero upload).
    case appleOffline = "apple_offline"
    /// Google Translate (Official Cloud Translation v2 API Key or optional community keyless GTX channel).
    case google = "google"
    /// Microsoft Translator (Official Azure Translator v3 API Key + Region or optional Edge keyless channel).
    case microsoft = "microsoft"
    /// OpenAI-compatible chat completions API (OpenAI / DeepSeek / Gemini / OpenRouter / local Ollama & LM Studio).
    case openAICompatible = "openai_compatible"
    /// User-defined HTTP template + JSONPath extractor (DeepLX / LibreTranslate / corporate gateways).
    case customHTTP = "custom_http"

    public var id: String { rawValue }

    /// Whether executing this engine requires outbound network / localhost access through `PluginNetworkGateway`.
    public var requiresNetwork: Bool {
        self != .appleOffline
    }

    public var displayNameKey: String {
        switch self {
        case .appleOffline: "settings.translate.engine.appleOffline"
        case .google: "settings.translate.engine.google"
        case .microsoft: "settings.translate.engine.microsoft"
        case .openAICompatible: "settings.translate.engine.openAI"
        case .customHTTP: "settings.translate.engine.customHTTP"
        }
    }

    /// Semantic `JadeIconName` rawValue (`JUI-15` unique bespoke dynamic jade icon per engine).
    public var iconName: String {
        switch self {
        case .appleOffline: "engineAppleLocal"
        case .google: "engineGoogle"
        case .microsoft: "engineMicrosoft"
        case .openAICompatible: "engineOpenAI"
        case .customHTTP: "engineCustomHTTP"
        }
    }
}

/// Transport channel selection for Google Translate.
public enum GoogleTranslationChannel: String, CaseIterable, Codable, Sendable, Identifiable, Equatable {
    /// Official Google Cloud Translation v2 (`translation.googleapis.com` + `X-Goog-Api-Key`).
    case officialAPIKey = "official_api_key"
    /// Unofficial community keyless GTX endpoint (`translate.googleapis.com`; may rate-limit with HTTP 429).
    case keylessWeb = "keyless_web"

    public var id: String { rawValue }
}

/// Transport channel selection for Microsoft Translator.
public enum MicrosoftTranslationChannel: String, CaseIterable, Codable, Sendable, Identifiable, Equatable {
    /// Official Azure Translator Text API v3 (`api.cognitive.microsofttranslator.com` + `Ocp-Apim-Subscription-Key`).
    case azureOfficial = "azure_official"
    /// Unofficial community Edge keyless endpoint (`edge.microsoft.com` + `api-edge.cognitive.microsofttranslator.com`).
    case edgeKeyless = "edge_keyless"

    public var id: String { rawValue }
}

/// Keychain secret keys managed exclusively by `PluginSecretStore` under `BuiltInPluginID.translate` (`ADR-026`).
/// Never stored in `UserSettings` or plugin JSON files; injected via `{{secret:<key>}}` inside `PluginNetworkGateway`.
public enum TranslationSecretKey {
    public static let googleAPIKey = "google_api_key"
    public static let microsoftAPIKey = "microsoft_api_key"
    public static let openAIAPIKey = "openai_api_key"
    public static let customAPIKey = "custom_api_key"

    public static func secretKey(for engine: TranslationEngineID) -> String? {
        switch engine {
        case .appleOffline: nil
        case .google: googleAPIKey
        case .microsoft: microsoftAPIKey
        case .openAICompatible: openAIAPIKey
        case .customHTTP: customAPIKey
        }
    }
}

/// Persisted non-secret configuration for WeavePivot's multi-engine `TranslationRouter` (`ADR-040`).
/// Defaults to 100% Apple on-device offline translation (`ADR-006`).
public struct TranslationEngineConfiguration: Codable, Sendable, Equatable {
    public var primaryEngine: TranslationEngineID
    public var fallbackToAppleOffline: Bool
    public var blockSensitiveContentFromCloud: Bool

    public var googleChannel: GoogleTranslationChannel
    public var microsoftChannel: MicrosoftTranslationChannel
    public var microsoftRegion: String

    public var openAIBaseURL: String
    public var openAIModel: String
    public var openAISystemPrompt: String

    public var customHTTPURL: String
    public var customHTTPMethod: PluginHTTPMethod
    public var customHTTPHeadersJSON: String
    public var customHTTPBodyTemplate: String
    public var customHTTPResponsePath: String

    public static let defaultOpenAIBaseURL = "https://api.openai.com/v1"
    public static let defaultOpenAIModel = "gpt-4o-mini"
    public static let defaultCustomBodyTemplate = #"{"text":"{{text}}","source_lang":"{{source}}","target_lang":"{{target}}"}"#
    public static let defaultCustomResponsePath = "data"

    public init(
        primaryEngine: TranslationEngineID = .appleOffline,
        fallbackToAppleOffline: Bool = true,
        blockSensitiveContentFromCloud: Bool = true,
        googleChannel: GoogleTranslationChannel = .officialAPIKey,
        microsoftChannel: MicrosoftTranslationChannel = .azureOfficial,
        microsoftRegion: String = "global",
        openAIBaseURL: String = TranslationEngineConfiguration.defaultOpenAIBaseURL,
        openAIModel: String = TranslationEngineConfiguration.defaultOpenAIModel,
        openAISystemPrompt: String = "",
        customHTTPURL: String = "",
        customHTTPMethod: PluginHTTPMethod = .post,
        customHTTPHeadersJSON: String = "",
        customHTTPBodyTemplate: String = TranslationEngineConfiguration.defaultCustomBodyTemplate,
        customHTTPResponsePath: String = TranslationEngineConfiguration.defaultCustomResponsePath
    ) {
        self.primaryEngine = primaryEngine
        self.fallbackToAppleOffline = fallbackToAppleOffline
        self.blockSensitiveContentFromCloud = blockSensitiveContentFromCloud
        self.googleChannel = googleChannel
        self.microsoftChannel = microsoftChannel
        self.microsoftRegion = microsoftRegion
        self.openAIBaseURL = openAIBaseURL
        self.openAIModel = openAIModel
        self.openAISystemPrompt = openAISystemPrompt
        self.customHTTPURL = customHTTPURL
        self.customHTTPMethod = customHTTPMethod
        self.customHTTPHeadersJSON = customHTTPHeadersJSON
        self.customHTTPBodyTemplate = customHTTPBodyTemplate
        self.customHTTPResponsePath = customHTTPResponsePath
    }

    public enum StorageKey {
        public static let primaryEngine = "translate.engine.primary"
        public static let fallbackToAppleOffline = "translate.engine.fallbackOffline"
        public static let blockSensitiveContentFromCloud = "translate.engine.blockSensitiveCloud"
        public static let googleChannel = "translate.google.channel"
        public static let microsoftChannel = "translate.microsoft.channel"
        public static let microsoftRegion = "translate.microsoft.region"
        public static let openAIBaseURL = "translate.openai.baseURL"
        public static let openAIModel = "translate.openai.model"
        public static let openAISystemPrompt = "translate.openai.systemPrompt"
        public static let customHTTPURL = "translate.custom.url"
        public static let customHTTPMethod = "translate.custom.method"
        public static let customHTTPHeadersJSON = "translate.custom.headersJSON"
        public static let customHTTPBodyTemplate = "translate.custom.bodyTemplate"
        public static let customHTTPResponsePath = "translate.custom.responsePath"
    }

    public init(pluginSettings values: [String: PluginSettingValue]) {
        self.init(
            primaryEngine: values[StorageKey.primaryEngine]?.stringValue
                .flatMap(TranslationEngineID.init(rawValue:)) ?? .appleOffline,
            fallbackToAppleOffline: values[StorageKey.fallbackToAppleOffline]?.boolValue ?? true,
            blockSensitiveContentFromCloud: values[StorageKey.blockSensitiveContentFromCloud]?.boolValue ?? true,
            googleChannel: values[StorageKey.googleChannel]?.stringValue
                .flatMap(GoogleTranslationChannel.init(rawValue:)) ?? .officialAPIKey,
            microsoftChannel: values[StorageKey.microsoftChannel]?.stringValue
                .flatMap(MicrosoftTranslationChannel.init(rawValue:)) ?? .azureOfficial,
            microsoftRegion: values[StorageKey.microsoftRegion]?.stringValue ?? "global",
            openAIBaseURL: values[StorageKey.openAIBaseURL]?.stringValue ?? Self.defaultOpenAIBaseURL,
            openAIModel: values[StorageKey.openAIModel]?.stringValue ?? Self.defaultOpenAIModel,
            openAISystemPrompt: values[StorageKey.openAISystemPrompt]?.stringValue ?? "",
            customHTTPURL: values[StorageKey.customHTTPURL]?.stringValue ?? "",
            customHTTPMethod: values[StorageKey.customHTTPMethod]?.stringValue
                .flatMap(PluginHTTPMethod.init(rawValue:)) ?? .post,
            customHTTPHeadersJSON: values[StorageKey.customHTTPHeadersJSON]?.stringValue ?? "",
            customHTTPBodyTemplate: values[StorageKey.customHTTPBodyTemplate]?.stringValue ?? Self.defaultCustomBodyTemplate,
            customHTTPResponsePath: values[StorageKey.customHTTPResponsePath]?.stringValue ?? Self.defaultCustomResponsePath
        )
    }

    public func toPluginSettingsDictionary() -> [String: PluginSettingValue] {
        [
            StorageKey.primaryEngine: .string(primaryEngine.rawValue),
            StorageKey.fallbackToAppleOffline: .bool(fallbackToAppleOffline),
            StorageKey.blockSensitiveContentFromCloud: .bool(blockSensitiveContentFromCloud),
            StorageKey.googleChannel: .string(googleChannel.rawValue),
            StorageKey.microsoftChannel: .string(microsoftChannel.rawValue),
            StorageKey.microsoftRegion: .string(microsoftRegion),
            StorageKey.openAIBaseURL: .string(openAIBaseURL),
            StorageKey.openAIModel: .string(openAIModel),
            StorageKey.openAISystemPrompt: .string(openAISystemPrompt),
            StorageKey.customHTTPURL: .string(customHTTPURL),
            StorageKey.customHTTPMethod: .string(customHTTPMethod.rawValue),
            StorageKey.customHTTPHeadersJSON: .string(customHTTPHeadersJSON),
            StorageKey.customHTTPBodyTemplate: .string(customHTTPBodyTemplate),
            StorageKey.customHTTPResponsePath: .string(customHTTPResponsePath)
        ]
    }
}

/// Declarative opt-in outbound network policy for `WeaveTranslatePlugin` (`ADR-026`, `ADR-040`).
/// Defaults to strictly offline until the user manually enables network access and approves domains.
public enum TranslateOnlineNetworkPolicy {
    public static let googleOfficialHost = "translation.googleapis.com"
    public static let googleKeylessHost = "translate.googleapis.com"
    public static let microsoftOfficialHost = "api.cognitive.microsofttranslator.com"
    public static let microsoftEdgeAuthHost = "edge.microsoft.com"
    public static let microsoftEdgeTranslateHost = "api-edge.cognitive.microsofttranslator.com"
    public static let openAIHost = "api.openai.com"
    public static let deepSeekHost = "api.deepseek.com"
    public static let geminiHost = "generativelanguage.googleapis.com"

    public static let policy = PluginNetworkPolicy(
        domains: [
            PluginNetworkDomainDeclaration(
                host: googleOfficialHost,
                reasonKey: "settings.translate.domain.googleOfficial"
            ),
            PluginNetworkDomainDeclaration(
                host: googleKeylessHost,
                reasonKey: "settings.translate.domain.googleKeyless"
            ),
            PluginNetworkDomainDeclaration(
                host: microsoftOfficialHost,
                reasonKey: "settings.translate.domain.microsoftOfficial"
            ),
            PluginNetworkDomainDeclaration(
                host: microsoftEdgeAuthHost,
                reasonKey: "settings.translate.domain.microsoftEdge"
            ),
            PluginNetworkDomainDeclaration(
                host: microsoftEdgeTranslateHost,
                reasonKey: "settings.translate.domain.microsoftEdge"
            ),
            PluginNetworkDomainDeclaration(
                host: openAIHost,
                reasonKey: "settings.translate.domain.openAI"
            ),
            PluginNetworkDomainDeclaration(
                host: deepSeekHost,
                reasonKey: "settings.translate.domain.deepSeek"
            ),
            PluginNetworkDomainDeclaration(
                host: geminiHost,
                reasonKey: "settings.translate.domain.gemini"
            )
        ],
        allowLocalhost: true,
        allowUserCustomEndpoints: true
    )
}

/// Result returned by a one-click connectivity probe in `TranslatePluginSettingsView`.
public struct TranslationConnectivityCheckResult: Sendable, Equatable {
    public let engineID: TranslationEngineID
    public let succeeded: Bool
    public let latencyMs: Int
    public let sampleOutput: String?
    public let errorMessage: String?

    public init(
        engineID: TranslationEngineID,
        succeeded: Bool,
        latencyMs: Int,
        sampleOutput: String? = nil,
        errorMessage: String? = nil
    ) {
        self.engineID = engineID
        self.succeeded = succeeded
        self.latencyMs = max(0, latencyMs)
        self.sampleOutput = sampleOutput
        self.errorMessage = errorMessage
    }
}
