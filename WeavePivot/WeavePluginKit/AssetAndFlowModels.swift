import Foundation
import UniformTypeIdentifiers

/// Core asset categories shared across Clipboard, Capture, Desk, and Flow (ADR-002, ARCHITECTURE.md section 3.1).
public enum AssetKind: String, Codable, Sendable, CaseIterable {
    case text
    case image
    case file
    case link

    public var primaryUTType: UTType {
        switch self {
        case .text: .utf8PlainText
        case .image: .png
        case .file: .fileURL
        case .link: .url
        }
    }
}

/// Lifecycle retention ownership scopes for an asset (ADR-009).
public enum RetentionScope: String, Codable, Sendable, Hashable, CaseIterable {
    /// Subject to rolling retention limits (default 30 days / 500 items) or memory-only mode.
    case clipboardHistory
    /// Resident on Weave Desk until explicitly removed by the user.
    case deskResident
    /// Retained in Recent Captures history without automatically entering Weave Desk.
    case captureHistory
}

/// Strictly separates WeavePivot-owned managed cache blobs from external user files (ADR-006, ADR-009).
public enum PayloadStorageLocation: Codable, Sendable, Equatable {
    case inlineText(String)
    case managedBlob(blobID: UUID, fileExtension: String)
    case externalReference(bookmarkData: Data, lastKnownPath: String)

    /// True exclusively for external user files; deletion paths must never remove or mutate these.
    public var isExternalUserFile: Bool {
        if case .externalReference = self { return true }
        return false
    }

    /// Returns the managed UUID blob identifier only when WeavePivot owns the cached file.
    public var ownedBlobID: UUID? {
        if case .managedBlob(let blobID, _) = self { return blobID }
        return nil
    }
}

public enum SourceAvailability: String, Codable, Sendable, Equatable {
    case available
    case missingExternalFile
}

/// Unified domain asset circulating between plugins via the kernel (ADR-002, ADR-016).
public struct WeaveAsset: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let kind: AssetKind
    public var scopes: Set<RetentionScope>
    public var payloadLocation: PayloadStorageLocation
    /// Companion plain-text body for rich-text managed blobs (RTF/HTML), enabling search, preview, and plain-text copy (`CLP-02`).
    public var plainText: String?
    public let contentFingerprint: String
    public var sourceBundleID: String?
    public var isPinned: Bool
    public var sourceAvailability: SourceAvailability
    public let byteCount: Int64
    public let createdAt: Date
    public var updatedAt: Date
    /// Optional human-readable alias note assigned by the user (`CLP-20`).
    public var customAlias: String?
    /// Optional custom tags displayed as `JadeTagPill` badges and indexed in FTS5 (`CLP-20`).
    public var tags: [String]
    /// Ordered external file paths when a single Finder copy captured multiple files atomically (`CLP-P0-01`).
    public var bundledFilePaths: [String]
    /// Offline Vision-decoded QR codes and barcodes detected inside copied image assets (`CLP-P0-04`).
    public var detectedQRPayloads: [String]
    /// User-assigned custom Pinboard IDs (`CLP-P1-01`). Boarded items are protected from rolling retention eviction.
    public var boardIDs: [UUID]

    enum CodingKeys: String, CodingKey {
        case id, kind, scopes, payloadLocation, plainText, contentFingerprint
        case sourceBundleID, isPinned, sourceAvailability, byteCount, createdAt, updatedAt
        case customAlias, tags, bundledFilePaths, detectedQRPayloads, boardIDs
    }

    public init(
        id: UUID = UUID(),
        kind: AssetKind,
        scopes: Set<RetentionScope>,
        payloadLocation: PayloadStorageLocation,
        plainText: String? = nil,
        contentFingerprint: String,
        sourceBundleID: String? = nil,
        isPinned: Bool = false,
        sourceAvailability: SourceAvailability = .available,
        byteCount: Int64 = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        customAlias: String? = nil,
        tags: [String] = [],
        bundledFilePaths: [String] = [],
        detectedQRPayloads: [String] = [],
        boardIDs: [UUID] = []
    ) {
        self.id = id
        self.kind = kind
        self.scopes = scopes
        self.payloadLocation = payloadLocation
        self.plainText = plainText
        self.contentFingerprint = contentFingerprint
        self.sourceBundleID = sourceBundleID
        self.isPinned = isPinned
        self.sourceAvailability = sourceAvailability
        self.byteCount = max(0, byteCount)
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        let trimmedAlias = customAlias?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customAlias = (trimmedAlias?.isEmpty == false) ? trimmedAlias : nil
        self.tags = Self.normalizedTags(tags)
        self.bundledFilePaths = Self.normalizedOrderedPaths(bundledFilePaths)
        self.detectedQRPayloads = Self.normalizedQRPayloads(detectedQRPayloads)
        self.boardIDs = Self.normalizedBoardIDs(boardIDs)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.kind = try c.decode(AssetKind.self, forKey: .kind)
        self.scopes = try c.decode(Set<RetentionScope>.self, forKey: .scopes)
        self.payloadLocation = try c.decode(PayloadStorageLocation.self, forKey: .payloadLocation)
        self.plainText = try c.decodeIfPresent(String.self, forKey: .plainText)
        self.contentFingerprint = try c.decode(String.self, forKey: .contentFingerprint)
        self.sourceBundleID = try c.decodeIfPresent(String.self, forKey: .sourceBundleID)
        self.isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        self.sourceAvailability = try c.decodeIfPresent(SourceAvailability.self, forKey: .sourceAvailability) ?? .available
        self.byteCount = max(0, try c.decodeIfPresent(Int64.self, forKey: .byteCount) ?? 0)
        self.createdAt = try c.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        let trimmedAlias = try c.decodeIfPresent(String.self, forKey: .customAlias)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.customAlias = (trimmedAlias?.isEmpty == false) ? trimmedAlias : nil
        self.tags = Self.normalizedTags(try c.decodeIfPresent([String].self, forKey: .tags) ?? [])
        self.bundledFilePaths = Self.normalizedOrderedPaths(try c.decodeIfPresent([String].self, forKey: .bundledFilePaths) ?? [])
        self.detectedQRPayloads = Self.normalizedQRPayloads(try c.decodeIfPresent([String].self, forKey: .detectedQRPayloads) ?? [])
        self.boardIDs = Self.normalizedBoardIDs(try c.decodeIfPresent([UUID].self, forKey: .boardIDs) ?? [])
    }

    public static func normalizedBoardIDs(_ raw: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        var result: [UUID] = []
        for id in raw where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }

    public static func normalizedOrderedPaths(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in raw {
            let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.hasPrefix("/"), seen.insert(trimmed).inserted else { continue }
            result.append(trimmed)
        }
        return result
    }

    public static func normalizedQRPayloads(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in raw {
            let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            result.append(String(trimmed.prefix(4_096)))
        }
        return result
    }

    public static func normalizedTags(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in raw {
            let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(String(trimmed.prefix(32)))
            }
        }
        return result
    }

    /// Readable plain-text payload for inline text/links and dual-track rich-text blobs (RTF/HTML).
    public var readableText: String? {
        switch payloadLocation {
        case .inlineText(let text):
            return text
        case .managedBlob:
            guard kind == .text, let plainText, !plainText.isEmpty else { return nil }
            return plainText
        case .externalReference:
            return nil
        }
    }

    /// The format preference affects text and links. A caller may expressly copy a file's path.
    public func usesPlainTextForClipboardCopy(defaultPreference: Bool, override: Bool?) -> Bool {
        if case .externalReference = payloadLocation { return override == true }
        return (kind == .text || kind == .link) && (override ?? defaultPreference)
    }

    /// Locally recognized Vision OCR text indexed for image assets (`CLP-06`).
    public var ocrText: String? {
        guard kind == .image, let plainText, !plainText.isEmpty else { return nil }
        return plainText
    }

    /// All external file paths represented by this asset (1 path for single-file reference, >= 2 for Finder multi-file bundles).
    public var allExternalFilePaths: [String] {
        if bundledFilePaths.count > 1 {
            return bundledFilePaths
        }
        if case .externalReference(_, let lastKnownPath) = payloadLocation, !lastKnownPath.isEmpty {
            return [lastKnownPath]
        }
        return bundledFilePaths
    }

    /// True when this asset represents multiple Finder files captured atomically in one copy operation (`CLP-P0-01`).
    public var isMultiFileBundle: Bool {
        kind == .file && bundledFilePaths.count > 1
    }

    /// True when offline Vision decoded one or more QR codes or barcodes from this image asset (`CLP-P0-04`).
    public var hasDetectedQRCodes: Bool {
        !detectedQRPayloads.isEmpty
    }

    /// True when this asset stores styled rich text (RTF/HTML) as a managed blob.
    public var isRichText: Bool {
        guard kind == .text, case .managedBlob(_, let ext) = payloadLocation else { return false }
        let lower = ext.lowercased()
        return lower == "rtf" || lower == "html"
    }

    /// Concise rich-text format tag (`RTF` / `HTML`) for UI indicators.
    public var richTextFormatLabel: String? {
        guard isRichText, case .managedBlob(_, let ext) = payloadLocation else { return nil }
        return ext.uppercased()
    }

    /// Whether removing this asset from clipboard history should delete its owned blob.
    /// Assets also retained in Weave Desk or Recent Captures keep their managed blob until removed there as well.
    public var canDeleteOwnedBlobWhenClearingClipboard: Bool {
        payloadLocation.ownedBlobID != nil
            && !scopes.contains(.deskResident)
            && !scopes.contains(.captureHistory)
    }
}

public struct AssetQuery: Sendable, Equatable {
    public var scope: RetentionScope?
    public var kind: AssetKind?
    public var searchText: String?
    public var sourceBundleID: String?
    public var pinnedOnly: Bool
    public var limit: Int?
    public var contentFingerprintPrefix: String?
    /// Bitmask value matching `AssetSmartGroupMask` for SQLite-pushed smart-group filtering (`CLP-P0-02`).
    public var smartGroupBit: Int?
    /// Inclusive lower bound on `updated_at` for SQLite-pushed time filters such as Today (`CLP-P0-02`).
    public var updatedSince: Date?
    /// Exact case-insensitive custom tag filter pushed down to SQLite (`CLP-P0-02`).
    public var tag: String?
    /// Custom Pinboard UUID filter pushed down to SQLite `json_each(board_ids_json)` (`CLP-P1-01`).
    public var boardID: UUID?

    public init(
        scope: RetentionScope? = nil,
        kind: AssetKind? = nil,
        searchText: String? = nil,
        sourceBundleID: String? = nil,
        pinnedOnly: Bool = false,
        limit: Int? = nil,
        contentFingerprintPrefix: String? = nil,
        smartGroupBit: Int? = nil,
        updatedSince: Date? = nil,
        tag: String? = nil,
        boardID: UUID? = nil
    ) {
        self.scope = scope
        self.kind = kind
        self.searchText = searchText
        self.sourceBundleID = sourceBundleID
        self.pinnedOnly = pinnedOnly
        self.limit = limit
        self.contentFingerprintPrefix = contentFingerprintPrefix
        self.smartGroupBit = smartGroupBit
        self.updatedSince = updatedSince
        self.tag = tag
        self.boardID = boardID
    }
}

extension WeaveAsset {
    /// Returns the user-assigned alias when present, falling back to `defaultDisplayTitle` (`CLP-20`).
    public var preferredDisplayTitle: String {
        if let customAlias, !customAlias.isEmpty {
            return customAlias
        }
        return defaultDisplayTitle
    }

    /// Concise single-line display summary derived from `payloadLocation` and companion `plainText`.
    public var defaultDisplayTitle: String {
        switch payloadLocation {
        case .inlineText(let text):
            return Self.conciseDisplayTitle(from: text, fallback: kind.rawValue)
        case .managedBlob(_, let fileExtension):
            if kind == .text, let plainText, !plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return Self.conciseDisplayTitle(from: plainText, fallback: "\(kind.rawValue.uppercased()) (\(fileExtension))")
            }
            return "\(kind.rawValue.uppercased()) (\(fileExtension))"
        case .externalReference(_, let lastKnownPath):
            if isMultiFileBundle {
                let firstPath = bundledFilePaths[0]
                let firstName = URL(fileURLWithPath: firstPath).lastPathComponent
                let lead = firstName.isEmpty ? firstPath : firstName
                return "\(lead) (+\(bundledFilePaths.count - 1))"
            }
            let name = URL(fileURLWithPath: lastKnownPath).lastPathComponent
            return name.isEmpty ? lastKnownPath : name
        }
    }

    public var defaultSearchableText: String {
        let base: String = {
            switch payloadLocation {
            case .inlineText(let text):
                return String(text.prefix(65_536))
            case .managedBlob(let blobID, let fileExtension):
                if let plainText, !plainText.isEmpty {
                    if kind == .image {
                        return "\(kind.rawValue) \(fileExtension) \(String(plainText.prefix(65_536)))"
                    }
                    return String(plainText.prefix(65_536))
                }
                return "\(kind.rawValue) \(fileExtension) \(blobID.uuidString)"
            case .externalReference(_, let lastKnownPath):
                if isMultiFileBundle {
                    return String(bundledFilePaths.joined(separator: "\n").prefix(65_536))
                }
                return lastKnownPath
            }
        }()
        let meta = ([customAlias].compactMap { $0 } + tags).joined(separator: " ")
        let qr = detectedQRPayloads.joined(separator: "\n")
        return [meta, base, qr].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func conciseDisplayTitle(from text: String, fallback: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return fallback }
        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        if firstLine.count <= 96 { return firstLine }
        return String(firstLine.prefix(96))
    }
}

/// Asynchronous task lifecycle decoupled from Weave Island display states (ADR-012, TASK-01).
public enum TaskState: String, Codable, Sendable, Equatable {
    case queued
    case running
    case succeeded
    case failed
    case cancelled

    public var isTerminal: Bool {
        switch self {
        case .succeeded, .failed, .cancelled: true
        case .queued, .running: false
        }
    }
}

/// Completion feedback strategy declared by a plugin when submitting a task (`TaskEngine` plugin integration).
public enum PluginTaskFeedbackPolicy: String, Codable, Sendable, Equatable {
    case none
    case toast
    case islandCollect
    case haptic
}

public struct TaskRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let kind: String
    public let pluginID: String?
    public let titleKey: String?
    public let titleFallback: String?
    public let feedbackPolicy: PluginTaskFeedbackPolicy
    public let inputAssetIDs: [UUID]
    public var state: TaskState
    public var progress: Double?
    public let isCancellable: Bool
    public var outputAssetIDs: [UUID]
    public var errorSummary: String?
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        kind: String,
        pluginID: String? = nil,
        titleKey: String? = nil,
        titleFallback: String? = nil,
        feedbackPolicy: PluginTaskFeedbackPolicy = .none,
        inputAssetIDs: [UUID] = [],
        state: TaskState = .queued,
        progress: Double? = nil,
        isCancellable: Bool = true,
        outputAssetIDs: [UUID] = [],
        errorSummary: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.pluginID = pluginID
        self.titleKey = titleKey
        self.titleFallback = titleFallback
        self.feedbackPolicy = feedbackPolicy
        self.inputAssetIDs = inputAssetIDs
        self.state = state
        self.progress = progress
        self.isCancellable = isCancellable
        self.outputAssetIDs = outputAssetIDs
        self.errorSummary = errorSummary
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, pluginID, titleKey, titleFallback, feedbackPolicy
        case inputAssetIDs, state, progress, isCancellable, outputAssetIDs, errorSummary, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.kind = try c.decode(String.self, forKey: .kind)
        self.pluginID = try c.decodeIfPresent(String.self, forKey: .pluginID)
        self.titleKey = try c.decodeIfPresent(String.self, forKey: .titleKey)
        self.titleFallback = try c.decodeIfPresent(String.self, forKey: .titleFallback)
        self.feedbackPolicy = try c.decodeIfPresent(PluginTaskFeedbackPolicy.self, forKey: .feedbackPolicy) ?? .none
        self.inputAssetIDs = try c.decodeIfPresent([UUID].self, forKey: .inputAssetIDs) ?? []
        self.state = try c.decode(TaskState.self, forKey: .state)
        self.progress = try c.decodeIfPresent(Double.self, forKey: .progress)
        self.isCancellable = try c.decodeIfPresent(Bool.self, forKey: .isCancellable) ?? true
        self.outputAssetIDs = try c.decodeIfPresent([UUID].self, forKey: .outputAssetIDs) ?? []
        self.errorSummary = try c.decodeIfPresent(String.self, forKey: .errorSummary)
        self.createdAt = try c.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try c.decode(Date.self, forKey: .updatedAt)
    }
}

public struct TaskSubmission: Sendable, Equatable {
    public let kind: String
    public let pluginID: String?
    public let titleKey: String?
    public let titleFallback: String?
    public let feedbackPolicy: PluginTaskFeedbackPolicy
    public let inputAssetIDs: [UUID]
    public let isCancellable: Bool

    public init(
        kind: String,
        pluginID: String? = nil,
        titleKey: String? = nil,
        titleFallback: String? = nil,
        feedbackPolicy: PluginTaskFeedbackPolicy = .none,
        inputAssetIDs: [UUID] = [],
        isCancellable: Bool = true
    ) {
        self.kind = kind
        self.pluginID = pluginID
        self.titleKey = titleKey
        self.titleFallback = titleFallback
        self.feedbackPolicy = feedbackPolicy
        self.inputAssetIDs = inputAssetIDs
        self.isCancellable = isCancellable
    }
}

/// User-defined workspace profile pairing a custom plugin disable set, Mist Shield preference,
/// and optional Weave Island 2.0 scenario / capture-stealth linkage (`ADR-024` Phase 3).
public struct CustomWorkspaceProfile: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var disabledPluginIDs: Set<String>
    public var enablesMistShield: Bool
    public var recommendedCategories: Set<PluginCategory>
    public var islandScenario: IslandScenarioPreset?
    public var hidesIslandInScreenCapture: Bool?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case disabledPluginIDs
        case enablesMistShield
        case recommendedCategories
        case islandScenario
        case hidesIslandInScreenCapture
    }

    public init(
        id: UUID = UUID(),
        name: String,
        disabledPluginIDs: Set<String> = [],
        enablesMistShield: Bool = false,
        recommendedCategories: Set<PluginCategory> = [],
        islandScenario: IslandScenarioPreset? = nil,
        hidesIslandInScreenCapture: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.disabledPluginIDs = disabledPluginIDs
        self.enablesMistShield = enablesMistShield
        self.recommendedCategories = recommendedCategories
        self.islandScenario = islandScenario
        self.hidesIslandInScreenCapture = hidesIslandInScreenCapture
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.disabledPluginIDs = try container.decodeIfPresent(Set<String>.self, forKey: .disabledPluginIDs) ?? []
        self.enablesMistShield = try container.decodeIfPresent(Bool.self, forKey: .enablesMistShield) ?? false
        self.recommendedCategories = try container.decodeIfPresent(Set<PluginCategory>.self, forKey: .recommendedCategories) ?? []
        self.islandScenario = try container.decodeIfPresent(IslandScenarioPreset.self, forKey: .islandScenario)
        self.hidesIslandInScreenCapture = try container.decodeIfPresent(Bool.self, forKey: .hidesIslandInScreenCapture)
    }
}

public enum PermissionState: String, Codable, Sendable, Equatable {
    case notDetermined
    case granted
    case denied
    case revoked
}

/// Dormant island border golden thread cadence (`ADR-021`, `CLP-12`).
public enum DormantGoldRimStyle: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Default: calm static warm-gold hairline + 1.2s shimmer sweep on new clip/capture or top-edge approach (0% idle CPU).
    case pulseOnEvent
    /// Optional toggle: gentle low-frequency ambient shimmer (<=20fps), automatically frozen in full-screen / Low Power / Reduce Motion.
    case ambientFlow
    /// Pure optical-black dormant mode (original ADR-015 zero-glow fallback).
    case hidden

    public var id: String { rawValue }
}

/// Hanging card scale preset for the Golden Weft (`金纬`) top-edge suspension line (`CLP-13`).
public enum WeaveWeftSize: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var scale: CGFloat {
        switch self {
        case .small: 0.82
        case .medium: 1.0
        case .large: 1.28
        }
    }
}

/// Per-type passive clipboard capture switches (`CLP-23`).
public struct ClipboardCapturePolicy: Codable, Sendable, Equatable {
    public var captureText: Bool
    public var captureImages: Bool
    public var captureLinks: Bool
    public var captureFiles: Bool
    public var captureUniversalClipboard: Bool

    public init(
        captureText: Bool = true,
        captureImages: Bool = true,
        captureLinks: Bool = true,
        captureFiles: Bool = true,
        captureUniversalClipboard: Bool = true
    ) {
        self.captureText = captureText
        self.captureImages = captureImages
        self.captureLinks = captureLinks
        self.captureFiles = captureFiles
        self.captureUniversalClipboard = captureUniversalClipboard
    }

    public func allows(kind: AssetKind) -> Bool {
        switch kind {
        case .text: captureText
        case .image: captureImages
        case .link: captureLinks
        case .file: captureFiles
        }
    }

    public static let allowAll = ClipboardCapturePolicy()
}

// MARK: - Appearance & Personalization Preferences (`ADR-015`, `ADR-022`)

public enum AppearanceThemeMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case celadonLight
    case obsidianDark
    case system

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .celadonLight: "settings.appearance.theme.celadon"
        case .obsidianDark: "settings.appearance.theme.obsidian"
        case .system: "settings.appearance.theme.system"
        }
    }

    public var subtitleKey: String {
        switch self {
        case .celadonLight: "settings.appearance.theme.celadonSubtitle"
        case .obsidianDark: "settings.appearance.theme.obsidianSubtitle"
        case .system: "settings.appearance.theme.systemSubtitle"
        }
    }
}

public enum WindowBackdropStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case landscape
    case bamboo
    case celadonGlaze
    case pureGradient

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .landscape: "settings.appearance.backdrop.landscape"
        case .bamboo: "settings.appearance.backdrop.bamboo"
        case .celadonGlaze: "settings.appearance.backdrop.celadonGlaze"
        case .pureGradient: "settings.appearance.backdrop.pureGradient"
        }
    }

    public func assetName(isDark: Bool) -> String? {
        switch self {
        case .landscape:
            isDark ? "bg-celadon-landscape-window-dark" : "bg-celadon-landscape-window-light"
        case .bamboo:
            isDark ? "bg-bamboo-window-dark" : "bg-bamboo-window-light"
        case .celadonGlaze:
            isDark ? "bg-celadon-glaze-window-dark" : "bg-celadon-glaze-window-light"
        case .pureGradient:
            nil
        }
    }
}

public enum SurfaceTranslucencyLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case airy
    case warm
    case solid

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .airy: "settings.appearance.translucency.airy"
        case .warm: "settings.appearance.translucency.warm"
        case .solid: "settings.appearance.translucency.solid"
        }
    }

    /// Shell surface opacity multiplier within WCAG-safe contrast bounds.
    public var shellOpacityFactor: Double {
        switch self {
        case .airy: 0.78
        case .warm: 1.00
        case .solid: 1.24
        }
    }

    /// Card surface opacity multiplier within WCAG-safe contrast bounds.
    public var cardOpacityFactor: Double {
        switch self {
        case .airy: 0.88
        case .warm: 1.00
        case .solid: 1.14
        }
    }
}

public enum InterfaceDensity: String, Codable, Sendable, CaseIterable, Identifiable {
    case comfortable
    case standard
    case compact

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .comfortable: "settings.appearance.density.comfortable"
        case .standard: "settings.appearance.density.standard"
        case .compact: "settings.appearance.density.compact"
        }
    }

    public var cardPadding: Double {
        switch self {
        case .comfortable: 16
        case .standard: 14
        case .compact: 10
        }
    }

    public var rowSpacing: Double {
        switch self {
        case .comfortable: 14
        case .standard: 12
        case .compact: 8
        }
    }

    public var sectionSpacing: Double {
        switch self {
        case .comfortable: 18
        case .standard: 16
        case .compact: 12
        }
    }

    public var rowHeightDelta: Double {
        switch self {
        case .comfortable: 4
        case .standard: 0
        case .compact: -4
        }
    }
}

public enum CornerSoftness: String, Codable, Sendable, CaseIterable, Identifiable {
    case crisp
    case warm
    case plush

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .crisp: "settings.appearance.corners.crisp"
        case .warm: "settings.appearance.corners.warm"
        case .plush: "settings.appearance.corners.plush"
        }
    }

    /// Concentric radius scale applied proportionally across `.shell` / `.card` / `.inset`.
    public var radiusMultiplier: Double {
        switch self {
        case .crisp: 0.78
        case .warm: 1.00
        case .plush: 1.15
        }
    }
}

public enum MotionRhythm: String, Codable, Sendable, CaseIterable, Identifiable {
    case spring
    case snappy
    case reduced

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .spring: "settings.appearance.motion.spring"
        case .snappy: "settings.appearance.motion.snappy"
        case .reduced: "settings.appearance.motion.reduced"
        }
    }

    public var durationScale: Double {
        switch self {
        case .spring: 1.0
        case .snappy: 0.65
        case .reduced: 0.0
        }
    }
}

public enum InterfaceFontStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case system
    case rounded
    case serif
    case monospaced

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .system: "settings.appearance.font.system"
        case .rounded: "settings.appearance.font.rounded"
        case .serif: "settings.appearance.font.serif"
        case .monospaced: "settings.appearance.font.monospaced"
        }
    }
}

public enum InterfaceFontScale: String, Codable, Sendable, CaseIterable, Identifiable {
    case small
    case standard
    case large
    case extraLarge

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .small: "settings.appearance.fontSize.small"
        case .standard: "settings.appearance.fontSize.standard"
        case .large: "settings.appearance.fontSize.large"
        case .extraLarge: "settings.appearance.fontSize.extraLarge"
        }
    }

    public var multiplier: Double {
        switch self {
        case .small: 0.90
        case .standard: 1.00
        case .large: 1.12
        case .extraLarge: 1.25
        }
    }
}

public enum CodeFontScale: String, Codable, Sendable, CaseIterable, Identifiable {
    case small
    case standard
    case large

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .small: "settings.appearance.fontSize.small"
        case .standard: "settings.appearance.fontSize.standard"
        case .large: "settings.appearance.fontSize.large"
        }
    }

    public var multiplier: Double {
        switch self {
        case .small: 0.90
        case .standard: 1.00
        case .large: 1.12
        }
    }
}

public enum AppIconStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case followTheme
    case celadon
    case obsidian
    case ivory

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .followTheme: "settings.appearance.appIcon.followTheme"
        case .celadon: "settings.appearance.appIcon.celadon"
        case .obsidian: "settings.appearance.appIcon.obsidian"
        case .ivory: "settings.appearance.appIcon.ivory"
        }
    }
}

public enum MenuBarIconStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case monochromeTemplate
    case celadonTinted

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .monochromeTemplate: "settings.appearance.menuBar.monochrome"
        case .celadonTinted: "settings.appearance.menuBar.celadon"
        }
    }
}

public enum SidebarPresentationStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case expanded
    case compactIcons

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .expanded: "settings.appearance.sidebar.expanded"
        case .compactIcons: "settings.appearance.sidebar.compact"
        }
    }
}

public enum WeftLayoutStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case catenary
    case flat

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .catenary: "settings.appearance.weftLayout.catenary"
        case .flat: "settings.appearance.weftLayout.flat"
        }
    }
}

/// Visual framing mode for hanging Golden Weft slips (`金纬玉笺样式`).
public enum WeftCardStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Traditional sculpted Eastern artifact silhouettes differentiated by material kind (default).
    case artifact
    /// Classic uniform recessed celadon glass slips.
    case classic

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .artifact: "settings.appearance.weftCardStyle.artifact"
        case .classic: "settings.appearance.weftCardStyle.classic"
        }
    }
}

public enum DetachedCapsulePosition: String, Codable, Sendable, CaseIterable, Identifiable {
    case leading
    case center
    case trailing

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .leading: "settings.appearance.capsulePosition.leading"
        case .center: "settings.appearance.capsulePosition.center"
        case .trailing: "settings.appearance.capsulePosition.trailing"
        }
    }
}

public struct AppearancePreferences: Codable, Sendable, Equatable {
    public var themeMode: AppearanceThemeMode
    public var backdropStyle: WindowBackdropStyle
    public var surfaceTranslucency: SurfaceTranslucencyLevel
    public var density: InterfaceDensity
    public var cornerSoftness: CornerSoftness
    public var showsFiligree: Bool
    public var sidebarStyle: SidebarPresentationStyle
    public var motionRhythm: MotionRhythm
    public var fontStyle: InterfaceFontStyle
    public var fontScale: InterfaceFontScale
    public var codeFontScale: CodeFontScale
    public var appIconStyle: AppIconStyle
    public var menuBarIconStyle: MenuBarIconStyle
    public var menuBarShowsStatusDot: Bool
    public var weftLayoutStyle: WeftLayoutStyle
    public var weftCardStyle: WeftCardStyle
    public var detachedCapsulePosition: DetachedCapsulePosition

    enum CodingKeys: String, CodingKey {
        case themeMode
        case backdropStyle
        case surfaceTranslucency
        case density
        case cornerSoftness
        case showsFiligree
        case sidebarStyle
        case motionRhythm
        case fontStyle
        case fontScale
        case codeFontScale
        case appIconStyle
        case menuBarIconStyle
        case menuBarShowsStatusDot
        case weftLayoutStyle
        case weftCardStyle
        case detachedCapsulePosition
    }

    public init(
        themeMode: AppearanceThemeMode = .celadonLight,
        backdropStyle: WindowBackdropStyle = .landscape,
        surfaceTranslucency: SurfaceTranslucencyLevel = .warm,
        density: InterfaceDensity = .standard,
        cornerSoftness: CornerSoftness = .warm,
        showsFiligree: Bool = true,
        sidebarStyle: SidebarPresentationStyle = .expanded,
        motionRhythm: MotionRhythm = .spring,
        fontStyle: InterfaceFontStyle = .system,
        fontScale: InterfaceFontScale = .standard,
        codeFontScale: CodeFontScale = .standard,
        appIconStyle: AppIconStyle = .followTheme,
        menuBarIconStyle: MenuBarIconStyle = .monochromeTemplate,
        menuBarShowsStatusDot: Bool = true,
        weftLayoutStyle: WeftLayoutStyle = .catenary,
        weftCardStyle: WeftCardStyle = .artifact,
        detachedCapsulePosition: DetachedCapsulePosition = .center
    ) {
        self.themeMode = themeMode
        self.backdropStyle = backdropStyle
        self.surfaceTranslucency = surfaceTranslucency
        self.density = density
        self.cornerSoftness = cornerSoftness
        self.showsFiligree = showsFiligree
        self.sidebarStyle = sidebarStyle
        self.motionRhythm = motionRhythm
        self.fontStyle = fontStyle
        self.fontScale = fontScale
        self.codeFontScale = codeFontScale
        self.appIconStyle = appIconStyle
        self.menuBarIconStyle = menuBarIconStyle
        self.menuBarShowsStatusDot = menuBarShowsStatusDot
        self.weftLayoutStyle = weftLayoutStyle
        self.weftCardStyle = weftCardStyle
        self.detachedCapsulePosition = detachedCapsulePosition
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.themeMode = try c.decodeIfPresent(AppearanceThemeMode.self, forKey: .themeMode) ?? .celadonLight
        self.backdropStyle = try c.decodeIfPresent(WindowBackdropStyle.self, forKey: .backdropStyle) ?? .landscape
        self.surfaceTranslucency = try c.decodeIfPresent(SurfaceTranslucencyLevel.self, forKey: .surfaceTranslucency) ?? .warm
        self.density = try c.decodeIfPresent(InterfaceDensity.self, forKey: .density) ?? .standard
        self.cornerSoftness = try c.decodeIfPresent(CornerSoftness.self, forKey: .cornerSoftness) ?? .warm
        self.showsFiligree = try c.decodeIfPresent(Bool.self, forKey: .showsFiligree) ?? true
        self.sidebarStyle = try c.decodeIfPresent(SidebarPresentationStyle.self, forKey: .sidebarStyle) ?? .expanded
        self.motionRhythm = try c.decodeIfPresent(MotionRhythm.self, forKey: .motionRhythm) ?? .spring
        self.fontStyle = try c.decodeIfPresent(InterfaceFontStyle.self, forKey: .fontStyle) ?? .system
        self.fontScale = try c.decodeIfPresent(InterfaceFontScale.self, forKey: .fontScale) ?? .standard
        self.codeFontScale = try c.decodeIfPresent(CodeFontScale.self, forKey: .codeFontScale) ?? .standard
        self.appIconStyle = try c.decodeIfPresent(AppIconStyle.self, forKey: .appIconStyle) ?? .followTheme
        self.menuBarIconStyle = try c.decodeIfPresent(MenuBarIconStyle.self, forKey: .menuBarIconStyle) ?? .monochromeTemplate
        self.menuBarShowsStatusDot = try c.decodeIfPresent(Bool.self, forKey: .menuBarShowsStatusDot) ?? true
        self.weftLayoutStyle = try c.decodeIfPresent(WeftLayoutStyle.self, forKey: .weftLayoutStyle) ?? .catenary
        self.weftCardStyle = try c.decodeIfPresent(WeftCardStyle.self, forKey: .weftCardStyle) ?? .artifact
        self.detachedCapsulePosition = try c.decodeIfPresent(DetachedCapsulePosition.self, forKey: .detachedCapsulePosition) ?? .center
    }

    public static let defaults = AppearancePreferences()
}

/// User-defined Clipboard Pinboard / Collection (`CLP-P1-01`).
/// Items filed into any Pinboard are protected from automatic rolling retention eviction.
public struct ClipboardPinboard: Identifiable, Codable, Equatable, Hashable, Sendable {
    public static let availableIconNames: [String] = [
        "bookmark", "star", "workBag", "code", "palette", "book", "flask", "link"
    ]
    public static let availableMaterialRaws: [String] = [
        "celadonJade", "imperialEmerald", "blueWater", "amberHoney", "cinnabarRed", "obsidianJade"
    ]

    public let id: UUID
    public var name: String
    public var iconName: String
    public var materialRaw: String
    public var sortOrder: Int

    public init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "bookmark",
        materialRaw: String = "celadonJade",
        sortOrder: Int = 0
    ) {
        self.id = id
        self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        self.iconName = Self.availableIconNames.contains(iconName) ? iconName : "bookmark"
        self.materialRaw = Self.availableMaterialRaws.contains(materialRaw) ? materialRaw : "celadonJade"
        self.sortOrder = sortOrder
    }
}

/// Content smart-group condition available to Clipboard Automation Rules (`CLP-P1-03`).
public enum ClipboardRuleSmartGroup: String, CaseIterable, Codable, Sendable, Equatable, Hashable, Identifiable {
    case code
    case color
    case link
    case email

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .code: "clipboard.smart.code"
        case .color: "clipboard.smart.color"
        case .link: "clipboard.smart.link"
        case .email: "clipboard.smart.email"
        }
    }
}

/// Action executed locally when an incoming clipboard item matches a `ClipboardAutomationRule` (`CLP-P1-03`).
public enum ClipboardRuleAction: Codable, Sendable, Equatable, Hashable {
    case addTag(String)
    case assignToPinboard(UUID)
    case pinItem
    case applyTextTransform(String)
    case runWorkflow(UUID)
}

/// Local, opt-in Clipboard → Tag / Pinboard / Transform / Flow automation rule (`CLP-P1-03`).
public struct ClipboardAutomationRule: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var isEnabled: Bool
    public var matchKind: AssetKind?
    public var matchSourceBundleID: String?
    public var matchSmartGroup: ClipboardRuleSmartGroup?
    public var matchRegexPattern: String?
    public var action: ClipboardRuleAction

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        matchKind: AssetKind? = nil,
        matchSourceBundleID: String? = nil,
        matchSmartGroup: ClipboardRuleSmartGroup? = nil,
        matchRegexPattern: String? = nil,
        action: ClipboardRuleAction
    ) {
        self.id = id
        self.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
        self.isEnabled = isEnabled
        self.matchKind = matchKind
        let trimmedBundle = matchSourceBundleID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.matchSourceBundleID = (trimmedBundle?.isEmpty == false) ? trimmedBundle : nil
        self.matchSmartGroup = matchSmartGroup
        let trimmedRegex = matchRegexPattern?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.matchRegexPattern = (trimmedRegex?.isEmpty == false) ? trimmedRegex : nil
        self.action = action
    }

    /// True when at least one match predicate is configured so rules never blindly fire on every copy.
    public var hasCondition: Bool {
        matchKind != nil || matchSourceBundleID != nil || matchSmartGroup != nil || matchRegexPattern != nil
    }
}

/// Optional follow-up key sent immediately after a sequential Paste Queue direct paste (`CLP-P1-05`).
public enum PasteQueueAfterKey: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    case none
    case tab
    case returnKey

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .none: "clipboard.queue.afterKey.none"
        case .tab: "clipboard.queue.afterKey.tab"
        case .returnKey: "clipboard.queue.afterKey.return"
        }
    }

    public var nextCycle: PasteQueueAfterKey {
        switch self {
        case .none: .tab
        case .tab: .returnKey
        case .returnKey: .none
        }
    }
}

/// Delimiter preset for splitting a multi-value text clipboard entry into sequential Paste Queue items (`CLP-P1-05`).
public enum SplitCopyDelimiter: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    case newline
    case tab
    case comma

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .newline: "clipboard.split.newline"
        case .tab: "clipboard.split.tab"
        case .comma: "clipboard.split.comma"
        }
    }
}

/// Frozen ADR-009 retention and storage defaults (`0` = unlimited / forever for optional expanded limits).
public struct UserSettings: Codable, Sendable, Equatable {
    /// Sentinel value meaning "forever" (for `clipboardRetentionDays`) or "unlimited" (for `clipboardMaxItems`).
    public static let unlimitedRetentionSentinel = 0
    public static let allowedRetentionDays = [1, 7, 30, 90, 365, unlimitedRetentionSentinel]
    public static let allowedMaxItems = [100, 200, 500, 1000, 5000, unlimitedRetentionSentinel]
    public static let allowedEphemeralBurnMinutes = [5, 15, 30, 60]
    public static let defaultMaxSinglePayloadBytes: Int64 = 10 * 1024 * 1024
    public static let defaultManagedBlobSoftLimitBytes: Int64 = 512 * 1024 * 1024
    public static let allowedManagedBlobSoftLimitBytes: [Int64] = [
        256 * 1024 * 1024,
        512 * 1024 * 1024,
        1024 * 1024 * 1024,
        2048 * 1024 * 1024
    ]

    /// Returns `true` when switching from `previous` to `next` makes a retention limit stricter (could evict items).
    public static func isStricterRetention(next: Int, previous: Int) -> Bool {
        guard next != previous else { return false }
        if next == unlimitedRetentionSentinel { return false }
        if previous == unlimitedRetentionSentinel { return true }
        return next < previous
    }
    /// Default password managers & credential vaults excluded from passive clipboard capture (`CLP-04`, ADR-013).
    public static let defaultExcludedClipboardBundleIDs: Set<String> = [
        "com.apple.Passwords",
        "com.apple.keychainaccess",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
        "com.dashlane.Dashlane",
        "com.lastpass.LastPass",
        "com.enpass.Enpass-Desktop"
    ]

    /// True = local persistent history; false = memory-only session mode (zero disk writes).
    public var clipboardPersistenceEnabled: Bool
    public var clipboardRetentionDays: Int
    public var clipboardMaxItems: Int
    public var clipboardMaxSinglePayloadBytes: Int64
    public var clipboardManagedBlobSoftLimitBytes: Int64
    /// False by default: external dropped files are stored as non-destructive references.
    public var deskCopyExternalFilesOnImport: Bool
    public var deskUnpinnedCleanupReminderDays: Int?
    public var excludedClipboardBundleIDs: Set<String>
    /// Optional opt-in Accessibility direct paste into frontmost app (`CLP-11`, defaults strictly `false`).
    public var clipboardAutoPasteEnabled: Bool
    public var clipboardPrefersPlainText: Bool
    public var clipboardPreservesBrowserHTML: Bool
    /// Optional opt-in toggle bumping a re-pasted/re-copied history entry to the top of recency (`CLP-P0-03`).
    public var clipboardMoveToTopOnPaste: Bool
    /// Optional opt-in toggle allowing eligible clipboard write-backs to sync via Apple Universal Clipboard (`CLP-P0-03`).
    public var clipboardAllowUniversalHandoffOnCopy: Bool
    /// User-defined custom Clipboard Pinboards (`CLP-P1-01`).
    public var clipboardPinboards: [ClipboardPinboard]
    /// Master switch for local Clipboard automation rules (`CLP-P1-03`).
    public var clipboardAutomationRulesEnabled: Bool
    /// User-defined local Clipboard automation rules evaluated on external pasteboard capture (`CLP-P1-03`).
    public var clipboardAutomationRules: [ClipboardAutomationRule]
    /// Target application bundle IDs where pasting defaults to plain text regardless of global format (`CLP-P1-04`).
    public var clipboardPlainTextBundleIDs: Set<String>
    /// Optional follow-up key pressed after sequential Paste Queue direct paste (`CLP-P1-05`, defaults `.none`).
    public var clipboardPasteQueueAfterKey: PasteQueueAfterKey
    /// Master switch for 100% on-device Clipboard intelligence (`FoundationModels` + local NL fallback, `CLP-P2-02`/`03`).
    public var clipboardOnDeviceIntelligenceEnabled: Bool
    /// Dormant Weave Island golden border style (`ADR-021`, `CLP-12`, defaults `.pulseOnEvent`).
    /// Mirrored bidirectionally with `island.rimStyle` so legacy mutations and Phase 2 settings stay in strict sync.
    public var islandGoldRimStyle: DormantGoldRimStyle {
        didSet {
            if island.rimStyle != islandGoldRimStyle {
                island.rimStyle = islandGoldRimStyle
            }
        }
    }
    /// Whether hovering Weave Island unfurls the Golden Weft (`金纬`) top-edge suspension line (`CLP-13`).
    /// Mirrored bidirectionally with `island.hoverAction` (`== .revealWeft`).
    public var weftHoverEnabled: Bool {
        didSet {
            let expectedHover: IslandHoverAction = weftHoverEnabled
                ? .revealWeft
                : (island.hoverAction == .revealWeft ? .rimShimmerOnly : island.hoverAction)
            if island.hoverAction != expectedHover {
                island.hoverAction = expectedHover
            }
        }
    }
    /// Optional centered hover-zoom preview over hanging Golden Weft cards (`CLP-15`).
    public var weftHoverZoomEnabled: Bool
    /// Card scale on the Golden Weft (`CLP-13`, defaults `.medium`).
    public var weftSize: WeaveWeftSize
    /// Could (`AUTO-01`, V0.3): lightweight non-intrusive rule banner when newly dropped assets enter Desk.
    public var deskAutoRuleSuggestionsEnabled: Bool
    /// Per-type passive clipboard capture switches (`CLP-23`, all default `true`).
    public var captureTextEnabled: Bool
    public var captureImagesEnabled: Bool
    public var clipboardAutoOCRImagesEnabled: Bool
    public var captureLinksEnabled: Bool
    public var captureFilesEnabled: Bool
    public var captureUniversalClipboardEnabled: Bool
    /// Optional short-lived auto-burn in minutes for unpinned temporary clipboard entries (`CLP-23`).
    public var ephemeralBurnMinutes: Int?
    /// Built-in & custom regex filter that drops sensitive keys/tokens before storage (`CLP-22`).
    public var sensitiveRegexFilterEnabled: Bool
    public var customSensitiveRegexPatterns: [String]
    /// Optional `⇧⌘6` capture auto-hang to Golden Weft & Desk (`CLP-24`).
    public var captureAutoHangToWeft: Bool
    /// Optional non-destructive macOS screenshot folder watcher (`CLP-24`, defaults strictly `false`).
    public var watchSystemScreenshotsEnabled: Bool
    /// Personalization & Dual-Theme (`青玉浅色 × 玄墨深色`) preferences (`ADR-015`, `ADR-022`).
    /// Mirrored bidirectionally on `detachedCapsulePosition` with `island.detachedPosition`.
    public var appearance: AppearancePreferences {
        didSet {
            if island.detachedPosition != appearance.detachedCapsulePosition {
                island.detachedPosition = appearance.detachedCapsulePosition
            }
        }
    }
    /// Full Weave Island 2.0 personalization preferences (`ADR-024`, lossless migration from legacy fields).
    public var island: IslandPreferences {
        didSet {
            if islandGoldRimStyle != island.rimStyle {
                islandGoldRimStyle = island.rimStyle
            }
            let mirroredWeftHover = island.hoverAction == .revealWeft
            if weftHoverEnabled != mirroredWeftHover {
                weftHoverEnabled = mirroredWeftHover
            }
            if appearance.detachedCapsulePosition != island.detachedPosition {
                appearance.detachedCapsulePosition = island.detachedPosition
            }
        }
    }
    /// Application-wide General preferences (`ADR-027`).
    public var general: GeneralPreferences

    public var capturePolicy: ClipboardCapturePolicy {
        ClipboardCapturePolicy(
            captureText: captureTextEnabled,
            captureImages: captureImagesEnabled,
            captureLinks: captureLinksEnabled,
            captureFiles: captureFilesEnabled,
            captureUniversalClipboard: captureUniversalClipboardEnabled
        )
    }

    enum CodingKeys: String, CodingKey {
        case clipboardPersistenceEnabled
        case clipboardRetentionDays
        case clipboardMaxItems
        case clipboardMaxSinglePayloadBytes
        case clipboardManagedBlobSoftLimitBytes
        case deskCopyExternalFilesOnImport
        case deskUnpinnedCleanupReminderDays
        case excludedClipboardBundleIDs
        case clipboardAutoPasteEnabled
        case clipboardPrefersPlainText
        case clipboardPreservesBrowserHTML
        case clipboardMoveToTopOnPaste
        case clipboardAllowUniversalHandoffOnCopy
        case clipboardPinboards
        case clipboardAutomationRulesEnabled
        case clipboardAutomationRules
        case clipboardPlainTextBundleIDs
        case clipboardPasteQueueAfterKey
        case clipboardOnDeviceIntelligenceEnabled
        case islandGoldRimStyle
        case weftHoverEnabled
        case weftHoverZoomEnabled
        case weftSize
        case deskAutoRuleSuggestionsEnabled
        case captureTextEnabled
        case captureImagesEnabled
        case clipboardAutoOCRImagesEnabled
        case captureLinksEnabled
        case captureFilesEnabled
        case captureUniversalClipboardEnabled
        case ephemeralBurnMinutes
        case sensitiveRegexFilterEnabled
        case customSensitiveRegexPatterns
        case captureAutoHangToWeft
        case watchSystemScreenshotsEnabled
        case appearance
        case island
        case general
    }

    public init(
        clipboardPersistenceEnabled: Bool = true,
        clipboardRetentionDays: Int = 30,
        clipboardMaxItems: Int = 500,
        clipboardMaxSinglePayloadBytes: Int64 = UserSettings.defaultMaxSinglePayloadBytes,
        clipboardManagedBlobSoftLimitBytes: Int64 = UserSettings.defaultManagedBlobSoftLimitBytes,
        deskCopyExternalFilesOnImport: Bool = false,
        deskUnpinnedCleanupReminderDays: Int? = nil,
        excludedClipboardBundleIDs: Set<String> = UserSettings.defaultExcludedClipboardBundleIDs,
        clipboardAutoPasteEnabled: Bool = false,
        clipboardPrefersPlainText: Bool = false,
        clipboardPreservesBrowserHTML: Bool = false,
        clipboardMoveToTopOnPaste: Bool = false,
        clipboardAllowUniversalHandoffOnCopy: Bool = false,
        clipboardPinboards: [ClipboardPinboard] = [],
        clipboardAutomationRulesEnabled: Bool = true,
        clipboardAutomationRules: [ClipboardAutomationRule] = [],
        clipboardPlainTextBundleIDs: Set<String> = [],
        clipboardPasteQueueAfterKey: PasteQueueAfterKey = .none,
        clipboardOnDeviceIntelligenceEnabled: Bool = true,
        islandGoldRimStyle: DormantGoldRimStyle = .pulseOnEvent,
        weftHoverEnabled: Bool = true,
        weftHoverZoomEnabled: Bool = false,
        weftSize: WeaveWeftSize = .medium,
        deskAutoRuleSuggestionsEnabled: Bool = true,
        captureTextEnabled: Bool = true,
        captureImagesEnabled: Bool = true,
        clipboardAutoOCRImagesEnabled: Bool = true,
        captureLinksEnabled: Bool = true,
        captureFilesEnabled: Bool = true,
        captureUniversalClipboardEnabled: Bool = true,
        ephemeralBurnMinutes: Int? = nil,
        sensitiveRegexFilterEnabled: Bool = true,
        customSensitiveRegexPatterns: [String] = [],
        captureAutoHangToWeft: Bool = false,
        watchSystemScreenshotsEnabled: Bool = false,
        appearance: AppearancePreferences = .defaults,
        island: IslandPreferences? = nil,
        general: GeneralPreferences = .defaults
    ) {
        self.clipboardPersistenceEnabled = clipboardPersistenceEnabled
        self.clipboardRetentionDays = clipboardRetentionDays
        self.clipboardMaxItems = clipboardMaxItems
        self.clipboardMaxSinglePayloadBytes = clipboardMaxSinglePayloadBytes
        self.clipboardManagedBlobSoftLimitBytes = clipboardManagedBlobSoftLimitBytes
        self.deskCopyExternalFilesOnImport = deskCopyExternalFilesOnImport
        self.deskUnpinnedCleanupReminderDays = deskUnpinnedCleanupReminderDays
        self.excludedClipboardBundleIDs = excludedClipboardBundleIDs
        self.clipboardAutoPasteEnabled = clipboardAutoPasteEnabled
        self.clipboardPrefersPlainText = clipboardPrefersPlainText
        self.clipboardPreservesBrowserHTML = clipboardPreservesBrowserHTML
        self.clipboardMoveToTopOnPaste = clipboardMoveToTopOnPaste
        self.clipboardAllowUniversalHandoffOnCopy = clipboardAllowUniversalHandoffOnCopy
        self.clipboardPinboards = clipboardPinboards
        self.clipboardAutomationRulesEnabled = clipboardAutomationRulesEnabled
        self.clipboardAutomationRules = clipboardAutomationRules
        self.clipboardPlainTextBundleIDs = clipboardPlainTextBundleIDs
        self.clipboardPasteQueueAfterKey = clipboardPasteQueueAfterKey
        self.clipboardOnDeviceIntelligenceEnabled = clipboardOnDeviceIntelligenceEnabled
        let resolvedIsland = (island ?? IslandPreferences.migrated(
            goldRimStyle: islandGoldRimStyle,
            weftHoverEnabled: weftHoverEnabled,
            detachedPosition: appearance.detachedCapsulePosition
        )).sanitized()
        self.island = resolvedIsland
        self.islandGoldRimStyle = island != nil ? resolvedIsland.rimStyle : islandGoldRimStyle
        self.weftHoverEnabled = island != nil ? (resolvedIsland.hoverAction == .revealWeft) : weftHoverEnabled
        self.weftHoverZoomEnabled = weftHoverZoomEnabled
        self.weftSize = weftSize
        self.deskAutoRuleSuggestionsEnabled = deskAutoRuleSuggestionsEnabled
        self.captureTextEnabled = captureTextEnabled
        self.captureImagesEnabled = captureImagesEnabled
        self.clipboardAutoOCRImagesEnabled = clipboardAutoOCRImagesEnabled
        self.captureLinksEnabled = captureLinksEnabled
        self.captureFilesEnabled = captureFilesEnabled
        self.captureUniversalClipboardEnabled = captureUniversalClipboardEnabled
        self.ephemeralBurnMinutes = ephemeralBurnMinutes
        self.sensitiveRegexFilterEnabled = sensitiveRegexFilterEnabled
        self.customSensitiveRegexPatterns = customSensitiveRegexPatterns
        self.captureAutoHangToWeft = captureAutoHangToWeft
        self.watchSystemScreenshotsEnabled = watchSystemScreenshotsEnabled
        var syncedAppearance = appearance
        if island != nil {
            syncedAppearance.detachedCapsulePosition = resolvedIsland.detachedPosition
        }
        self.appearance = syncedAppearance
        self.general = general
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.clipboardPersistenceEnabled = try container.decodeIfPresent(Bool.self, forKey: .clipboardPersistenceEnabled) ?? true
        self.clipboardRetentionDays = try container.decodeIfPresent(Int.self, forKey: .clipboardRetentionDays) ?? 30
        self.clipboardMaxItems = try container.decodeIfPresent(Int.self, forKey: .clipboardMaxItems) ?? 500
        self.clipboardMaxSinglePayloadBytes = try container.decodeIfPresent(Int64.self, forKey: .clipboardMaxSinglePayloadBytes)
            ?? UserSettings.defaultMaxSinglePayloadBytes
        self.clipboardManagedBlobSoftLimitBytes = try container.decodeIfPresent(Int64.self, forKey: .clipboardManagedBlobSoftLimitBytes)
            ?? UserSettings.defaultManagedBlobSoftLimitBytes
        self.deskCopyExternalFilesOnImport = try container.decodeIfPresent(Bool.self, forKey: .deskCopyExternalFilesOnImport) ?? false
        self.deskUnpinnedCleanupReminderDays = try container.decodeIfPresent(Int.self, forKey: .deskUnpinnedCleanupReminderDays)
        self.excludedClipboardBundleIDs = try container.decodeIfPresent(Set<String>.self, forKey: .excludedClipboardBundleIDs)
            ?? UserSettings.defaultExcludedClipboardBundleIDs
        self.clipboardAutoPasteEnabled = try container.decodeIfPresent(Bool.self, forKey: .clipboardAutoPasteEnabled) ?? false
        self.clipboardPrefersPlainText = try container.decodeIfPresent(Bool.self, forKey: .clipboardPrefersPlainText) ?? false
        self.clipboardPreservesBrowserHTML = try container.decodeIfPresent(Bool.self, forKey: .clipboardPreservesBrowserHTML) ?? false
        self.clipboardMoveToTopOnPaste = try container.decodeIfPresent(Bool.self, forKey: .clipboardMoveToTopOnPaste) ?? false
        self.clipboardAllowUniversalHandoffOnCopy = try container.decodeIfPresent(Bool.self, forKey: .clipboardAllowUniversalHandoffOnCopy) ?? false
        self.clipboardPinboards = try container.decodeIfPresent([ClipboardPinboard].self, forKey: .clipboardPinboards) ?? []
        self.clipboardAutomationRulesEnabled = try container.decodeIfPresent(Bool.self, forKey: .clipboardAutomationRulesEnabled) ?? true
        self.clipboardAutomationRules = try container.decodeIfPresent([ClipboardAutomationRule].self, forKey: .clipboardAutomationRules) ?? []
        self.clipboardPlainTextBundleIDs = try container.decodeIfPresent(Set<String>.self, forKey: .clipboardPlainTextBundleIDs) ?? []
        self.clipboardPasteQueueAfterKey = try container.decodeIfPresent(PasteQueueAfterKey.self, forKey: .clipboardPasteQueueAfterKey) ?? .none
        self.clipboardOnDeviceIntelligenceEnabled = try container.decodeIfPresent(Bool.self, forKey: .clipboardOnDeviceIntelligenceEnabled) ?? true
        let legacyRimStyle = try container.decodeIfPresent(DormantGoldRimStyle.self, forKey: .islandGoldRimStyle) ?? .pulseOnEvent
        let legacyWeftHover = try container.decodeIfPresent(Bool.self, forKey: .weftHoverEnabled) ?? true
        self.weftHoverZoomEnabled = try container.decodeIfPresent(Bool.self, forKey: .weftHoverZoomEnabled) ?? false
        self.weftSize = try container.decodeIfPresent(WeaveWeftSize.self, forKey: .weftSize) ?? .medium
        self.deskAutoRuleSuggestionsEnabled = try container.decodeIfPresent(Bool.self, forKey: .deskAutoRuleSuggestionsEnabled) ?? true
        self.captureTextEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureTextEnabled) ?? true
        self.captureImagesEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureImagesEnabled) ?? true
        self.clipboardAutoOCRImagesEnabled = try container.decodeIfPresent(Bool.self, forKey: .clipboardAutoOCRImagesEnabled) ?? true
        self.captureLinksEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureLinksEnabled) ?? true
        self.captureFilesEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureFilesEnabled) ?? true
        self.captureUniversalClipboardEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureUniversalClipboardEnabled) ?? true
        self.ephemeralBurnMinutes = try container.decodeIfPresent(Int.self, forKey: .ephemeralBurnMinutes)
        self.sensitiveRegexFilterEnabled = try container.decodeIfPresent(Bool.self, forKey: .sensitiveRegexFilterEnabled) ?? true
        self.customSensitiveRegexPatterns = try container.decodeIfPresent([String].self, forKey: .customSensitiveRegexPatterns) ?? []
        self.captureAutoHangToWeft = try container.decodeIfPresent(Bool.self, forKey: .captureAutoHangToWeft) ?? false
        self.watchSystemScreenshotsEnabled = try container.decodeIfPresent(Bool.self, forKey: .watchSystemScreenshotsEnabled) ?? false
        var decodedAppearance = try container.decodeIfPresent(AppearancePreferences.self, forKey: .appearance) ?? .defaults
        if let decodedIsland = try container.decodeIfPresent(IslandPreferences.self, forKey: .island)?.sanitized() {
            self.island = decodedIsland
            self.islandGoldRimStyle = decodedIsland.rimStyle
            self.weftHoverEnabled = decodedIsland.hoverAction == .revealWeft
            decodedAppearance.detachedCapsulePosition = decodedIsland.detachedPosition
        } else {
            self.island = IslandPreferences.migrated(
                goldRimStyle: legacyRimStyle,
                weftHoverEnabled: legacyWeftHover,
                detachedPosition: decodedAppearance.detachedCapsulePosition
            )
            self.islandGoldRimStyle = legacyRimStyle
            self.weftHoverEnabled = legacyWeftHover
        }
        self.appearance = decodedAppearance
        self.general = try container.decodeIfPresent(GeneralPreferences.self, forKey: .general) ?? .defaults
    }

    /// Applies updated `IslandPreferences` while keeping legacy mirrored fields in strict sync.
    public mutating func applyIslandPreferences(_ next: IslandPreferences) {
        let clean = next.sanitized()
        self.island = clean
        self.islandGoldRimStyle = clean.rimStyle
        self.weftHoverEnabled = clean.hoverAction == .revealWeft
        self.appearance.detachedCapsulePosition = clean.detachedPosition
    }

    public static let defaults = UserSettings()
}

// MARK: - Core Service Protocols (ARCHITECTURE.md section 4.1)

public protocol AssetRepository: Sendable {
    func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset
    func query(_ filter: AssetQuery) async throws -> [WeaveAsset]
    /// Removes managed metadata and owned blobs only; never deletes external user files.
    func remove(ids: Set<UUID>) async throws
    /// Atomically clears clipboard-only records and their owned blobs without touching desk-resident items or external files.
    func clearClipboardHistory() async throws
    func reconcileOrphanedBlobs() async throws -> Int
}

public protocol ClipboardObserving: Sendable {
    func start() async
    func pause(duration: TimeInterval?) async
    func resume() async
    func stop() async
}

public protocol TaskExecuting: Sendable {
    func submit(_ request: TaskSubmission) async -> UUID
    func cancel(id: UUID) async
    func snapshots() -> AsyncStream<[TaskRecord]>
}
