import Foundation

// MARK: - Plugin Runtime Service Brokers (`PLUGIN_ARCHITECTURE.md §6`, `ADR-016`, `ADR-022`)

/// Pure-Foundation Island wing side mirror so plugins never depend on `StageHosts` or AppKit.
public enum PluginWingSide: String, Codable, Sendable, Equatable, CaseIterable {
    case left
    case right
}

/// Pure-Foundation wing priority mirror (error > result > task > ambient).
public enum PluginWingPriority: Int, Codable, Comparable, Sendable, Equatable {
    case ambient = 1
    case task = 2
    case result = 3
    case error = 4

    public static func < (lhs: PluginWingPriority, rhs: PluginWingPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Presence claim submitted by a plugin to occupy the left or right Weave Island wing.
public struct PluginWingClaim: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let side: PluginWingSide
    public let priority: PluginWingPriority
    public let label: String
    public let symbolName: String
    public let progress: Double?
    public let durationSeconds: TimeInterval?

    public init(
        id: String,
        side: PluginWingSide,
        priority: PluginWingPriority,
        label: String,
        symbolName: String,
        progress: Double? = nil,
        durationSeconds: TimeInterval? = nil
    ) {
        self.id = id
        self.side = side
        self.priority = priority
        self.label = label
        self.symbolName = symbolName
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
        self.durationSeconds = durationSeconds
    }
}

/// Semantic toast tone exposed to plugins through `PluginFeedbackBroker`.
public enum PluginFeedbackTone: String, Codable, Sendable, Equatable {
    case info
    case success
    case warning
    case error
}

/// Haptic cue requested by a plugin (silently downgraded when Reduce Motion is enabled).
public enum PluginHapticCue: String, Codable, Sendable, Equatable {
    case alignment
    case confirmation
    case levelChange
}

/// Notification emitted when a plugin setting value changes.
public struct PluginSettingChange: Codable, Sendable, Equatable {
    public let pluginID: String
    public let key: String
    public let value: PluginSettingValue?

    public init(pluginID: String, key: String, value: PluginSettingValue?) {
        self.pluginID = pluginID
        self.key = key
        self.value = value
    }
}

/// Redacted log severity for `PluginLogger`.
public enum PluginLogLevel: String, Codable, Sendable, Equatable {
    case info
    case warning
    case error
}

// MARK: - Broker Protocols

/// Capability-gated asset bus access (requires `.assetStoreReadWrite`).
public protocol PluginAssetBroker: Sendable {
    func query(_ filter: AssetQuery) async throws -> [WeaveAsset]
    @discardableResult
    func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset
    @discardableResult
    func saveTextToDesk(
        _ text: String,
        alias: String?,
        tags: [String],
        triggerReturnFlight: Bool
    ) async throws -> WeaveAsset
    @discardableResult
    func saveManagedBlobToDesk(
        data: Data,
        fileExtension: String,
        kind: AssetKind,
        plainText: String?,
        alias: String?,
        tags: [String],
        triggerReturnFlight: Bool
    ) async throws -> WeaveAsset
    func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data
    func remove(ids: Set<UUID>) async throws
}

/// Isolated per-plugin settings read/write and live change stream (`Preferences/Plugins/<pluginID>.json`).
public protocol PluginSettingsBroker: Sendable {
    func value(forKey key: String) async -> PluginSettingValue?
    func allValues() async -> [String: PluginSettingValue]
    func setValue(_ value: PluginSettingValue?, forKey key: String) async throws
    func changes() -> AsyncStream<PluginSettingChange>
}

/// Kernel task submission and cancellation with plugin-owned metadata & feedback policy.
public protocol PluginTaskBroker: Sendable {
    @discardableResult
    func submit(
        kind: String,
        titleKey: String?,
        titleFallback: String?,
        inputAssetIDs: [UUID],
        isCancellable: Bool,
        feedbackPolicy: PluginTaskFeedbackPolicy
    ) async -> UUID
    @discardableResult
    func run(
        kind: String,
        titleKey: String?,
        titleFallback: String?,
        inputAssetIDs: [UUID],
        isCancellable: Bool,
        feedbackPolicy: PluginTaskFeedbackPolicy,
        work: @escaping @Sendable (UUID, @escaping @Sendable (Double) async -> Void) async throws -> [UUID]
    ) async -> UUID
    func cancel(id: UUID) async
    func record(id: UUID) async -> TaskRecord?
}

/// Passive OS permission check and explicit user-triggered authorization helper (zero unsolicited prompts).
public protocol PluginPermissionBroker: Sendable {
    func status(for permission: OSPermissionKind) async -> PermissionState
    /// Must only be invoked inside an explicit user action; returns whether access is now granted.
    func requestExplicitAccess(for permission: OSPermissionKind) async -> Bool
    func openSystemSettings(for permission: OSPermissionKind) async
}

/// Capability-gated pasteboard read/write (`.pasteboardObserve` / `.pasteboardWrite`), honoring Mist Shield & self-suppression.
public protocol PluginPasteboardBroker: Sendable {
    func readCurrentText() async -> String?
    func writeText(_ text: String, currentHostOnly: Bool) async -> Bool
    func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool
}

/// Non-intrusive visual, haptic, and VoiceOver feedback (honors Mist Shield and Reduce Motion).
public protocol PluginFeedbackBroker: Sendable {
    func showToast(message: String, tone: PluginFeedbackTone) async
    func announceVoiceOver(_ message: String) async
    func performHaptic(_ cue: PluginHapticCue) async
    func triggerReturnFlight(summary: String, assetID: UUID?) async
}

/// Island wing arbitration broker (`IslandWingArbitrator`).
public protocol PluginWingBroker: Sendable {
    func submitClaim(_ claim: PluginWingClaim) async
    func withdrawClaim(id: String) async
    func withdrawAllClaims() async
}

/// Capability-gated Jade Pinning broker (requires `.overlayPinWindow`).
public protocol PluginPinBroker: Sendable {
    func pinText(assetID: UUID, title: String, body: String) async
    func pinImageData(assetID: UUID, pngData: Data) async -> Bool
    func unpin(assetID: UUID) async
    func isPinned(assetID: UUID) async -> Bool
}

/// Symlink-safe (`O_NOFOLLOW`) isolated data directory scoped to the plugin (`PluginData/<pluginID>/`).
public protocol PluginDataDirectoryBroker: Sendable {
    func readFile(relativePath: String) async throws -> Data
    func writeFile(_ data: Data, relativePath: String) async throws
    func deleteFile(relativePath: String) async throws
    func listFiles() async throws -> [String]
    func removeAllData() async throws
}

/// Redacted plugin logger routed through `LogRedactor`.
public protocol PluginLogger: Sendable {
    func log(_ level: PluginLogLevel, _ message: String)
}

/// Approximate city-level location reading returned to plugins only after explicit user interaction.
public struct PluginLocationReading: Codable, Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double
    public let city: String?
    public let region: String?
    public let country: String?

    public init(
        latitude: Double,
        longitude: Double,
        city: String? = nil,
        region: String? = nil,
        country: String? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.city = city
        self.region = region
        self.country = country
    }
}

/// Typed failure codes for host-mediated `PluginLocationBroker`.
public enum PluginLocationError: Error, Sendable, Equatable {
    case userInteractionRequired
    case blockedByMistShield
    case servicesDisabled
    case permissionDenied
    case timeout
    case unavailable

    public var code: String {
        switch self {
        case .userInteractionRequired: "userInteractionRequired"
        case .blockedByMistShield: "blockedByMistShield"
        case .servicesDisabled: "servicesDisabled"
        case .permissionDenied: "permissionDenied"
        case .timeout: "timeout"
        case .unavailable: "unavailable"
        }
    }
}

/// Privacy-first, strictly user-initiated city-level location broker (never polls in background).
public protocol PluginLocationBroker: Sendable {
    func requestCurrentLocation(isUserInitiated: Bool) async throws -> PluginLocationReading
}

/// Output formatting mode for strictly on-device offline translation (`ADR-006`, `CAP-P2-05`).
public enum OfflineTranslationOutputMode: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    case translatedOnly
    case bilingual

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .translatedOnly: "plugin.translation.mode.translatedOnly"
        case .bilingual: "plugin.translation.mode.bilingual"
        }
    }
}

/// Curated BCP-47 language presets used by Flow steps and quick pickers (pure Foundation).
public enum OfflineTranslationLanguagePreset: String, CaseIterable, Codable, Sendable, Identifiable, Hashable {
    case auto = "auto"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en = "en"
    case ja = "ja"
    case ko = "ko"
    case fr = "fr"
    case de = "de"
    case es = "es"

    public var id: String { rawValue }

    public var isAuto: Bool { self == .auto }

    public static var explicitTargets: [OfflineTranslationLanguagePreset] {
        allCases.filter { !$0.isAuto }
    }

    public func localizedTitle(autoLabel: String, locale: Locale = .current) -> String {
        if isAuto { return autoLabel }
        return locale.localizedString(forIdentifier: rawValue) ?? rawValue
    }
}

/// Result of a strictly on-device offline translation attempt (`ADR-006`, `CAP-P2-05`, `F-03`).
public enum OfflineTranslationOutcome: Equatable, Sendable {
    case translated(text: String, sourceCode: String, targetCode: String)
    case languagePackNotInstalled(sourceCode: String, targetCode: String)
    case unsupportedLanguagePair(sourceCode: String, targetCode: String)
    case failed(String)

    public var translatedText: String? {
        if case .translated(let text, _, _) = self { return text }
        return nil
    }

    public var isSuccess: Bool {
        if case .translated = self { return true }
        return false
    }
}

/// Capability-gated strictly on-device translation broker (`PluginCapability.localTranslation`, `ADR-006`).
/// Never triggers cloud upload or system online consent dialogs; blocks immediately while Mist Shield is active.
public protocol PluginTranslationBroker: Sendable {
    func supportedLanguageCodes() async -> [String]
    func inferLanguagePair(for text: String) -> (sourceCode: String, targetCode: String)
    func translateOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome
    func translateBatchOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome]
    func translate(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode,
        engineOverride: TranslationEngineID?
    ) async -> OfflineTranslationOutcome
    func activeEngineID() async -> TranslationEngineID
}

public extension PluginTranslationBroker {
    func translate(
        _ text: String,
        sourceCode: String? = nil,
        targetCode: String? = nil,
        outputMode: OfflineTranslationOutputMode = .translatedOnly,
        engineOverride: TranslationEngineID? = nil
    ) async -> OfflineTranslationOutcome {
        await translateOffline(text, sourceCode: sourceCode, targetCode: targetCode, outputMode: outputMode)
    }

    func activeEngineID() async -> TranslationEngineID {
        .appleOffline
    }

    func translateOffline(
        _ text: String,
        sourceCode: String? = nil,
        targetCode: String? = nil,
        outputMode: OfflineTranslationOutputMode = .translatedOnly
    ) async -> OfflineTranslationOutcome {
        await translateOffline(text, sourceCode: sourceCode, targetCode: targetCode, outputMode: outputMode)
    }

    func translateBatchOffline(
        _ texts: [String],
        sourceCode: String? = nil,
        targetCode: String? = nil
    ) async -> [OfflineTranslationOutcome] {
        await translateBatchOffline(texts, sourceCode: sourceCode, targetCode: targetCode)
    }
}

/// Typed kernel event stream subscription (`PLUGIN_ARCHITECTURE.md §9`).
public protocol PluginEventSubscribing: Sendable {
    func events() -> AsyncStream<KernelEvent>
}

// MARK: - Capability-Gated Services Container

/// Runtime service handles injected into `PluginContext` upon activation.
/// Privileged brokers (`assets`, `pasteboard`, `pinning`, `network`, `translation`) are populated ONLY when the plugin
/// declared and was granted the corresponding `PluginCapability` by `CapabilityGate`.
/// Even when `network` is injected, every request remains blocked until the user opts in via Plugin Settings (`ADR-026`).
public struct PluginContextServices: Sendable {
    public let assets: (any PluginAssetBroker)?
    public let settings: (any PluginSettingsBroker)?
    public let tasks: (any PluginTaskBroker)?
    public let permissions: (any PluginPermissionBroker)?
    public let pasteboard: (any PluginPasteboardBroker)?
    public let feedback: (any PluginFeedbackBroker)?
    public let wings: (any PluginWingBroker)?
    public let pinning: (any PluginPinBroker)?
    public let dataDirectory: (any PluginDataDirectoryBroker)?
    public let eventBus: (any PluginEventSubscribing)?
    public let logger: (any PluginLogger)?
    public let network: (any PluginNetworkBroker)?
    public let secrets: (any PluginSecretBroker)?
    public let location: (any PluginLocationBroker)?
    public let translation: (any PluginTranslationBroker)?

    public init(
        assets: (any PluginAssetBroker)? = nil,
        settings: (any PluginSettingsBroker)? = nil,
        tasks: (any PluginTaskBroker)? = nil,
        permissions: (any PluginPermissionBroker)? = nil,
        pasteboard: (any PluginPasteboardBroker)? = nil,
        feedback: (any PluginFeedbackBroker)? = nil,
        wings: (any PluginWingBroker)? = nil,
        pinning: (any PluginPinBroker)? = nil,
        dataDirectory: (any PluginDataDirectoryBroker)? = nil,
        eventBus: (any PluginEventSubscribing)? = nil,
        logger: (any PluginLogger)? = nil,
        network: (any PluginNetworkBroker)? = nil,
        secrets: (any PluginSecretBroker)? = nil,
        location: (any PluginLocationBroker)? = nil,
        translation: (any PluginTranslationBroker)? = nil
    ) {
        self.assets = assets
        self.settings = settings
        self.tasks = tasks
        self.permissions = permissions
        self.pasteboard = pasteboard
        self.feedback = feedback
        self.wings = wings
        self.pinning = pinning
        self.dataDirectory = dataDirectory
        self.eventBus = eventBus
        self.logger = logger
        self.network = network
        self.secrets = secrets
        self.location = location
        self.translation = translation
    }
}
