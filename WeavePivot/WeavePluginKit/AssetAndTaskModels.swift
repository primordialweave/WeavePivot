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
    /// Scopes in which this asset is explicitly pinned (e.g. `.clipboardHistory` vs `.deskResident`).
    /// Decoupling pin state per scope ensures pinning on Weave Desk does not lock clipboard retention
    /// or occupy clipboard hotkeys, and vice versa.
    public var pinnedScopes: Set<RetentionScope>
    public var isPinned: Bool {
        get { !pinnedScopes.isEmpty }
        set {
            pinnedScopes = newValue ? (scopes.isEmpty ? Set(RetentionScope.allCases) : scopes) : []
        }
    }

    public func isPinned(in scope: RetentionScope) -> Bool {
        pinnedScopes.contains(scope)
    }

    public var isPinnedInClipboard: Bool {
        pinnedScopes.contains(.clipboardHistory)
    }

    public var isPinnedInDesk: Bool {
        pinnedScopes.contains(.deskResident)
    }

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
        case sourceBundleID, isPinned, pinnedScopes, sourceAvailability, byteCount, createdAt, updatedAt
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
        pinnedScopes: Set<RetentionScope>? = nil,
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
        if let explicitPinnedScopes = pinnedScopes {
            self.pinnedScopes = scopes.isEmpty ? explicitPinnedScopes : explicitPinnedScopes.intersection(scopes)
        } else {
            self.pinnedScopes = isPinned ? (scopes.isEmpty ? Set(RetentionScope.allCases) : scopes) : []
        }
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
        if let decodedPinnedScopes = try c.decodeIfPresent(Set<RetentionScope>.self, forKey: .pinnedScopes) {
            self.pinnedScopes = self.scopes.isEmpty ? decodedPinnedScopes : decodedPinnedScopes.intersection(self.scopes)
        } else {
            let legacyPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
            self.pinnedScopes = legacyPinned ? (self.scopes.isEmpty ? Set(RetentionScope.allCases) : self.scopes) : []
        }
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

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(scopes, forKey: .scopes)
        try c.encode(payloadLocation, forKey: .payloadLocation)
        try c.encodeIfPresent(plainText, forKey: .plainText)
        try c.encode(contentFingerprint, forKey: .contentFingerprint)
        try c.encodeIfPresent(sourceBundleID, forKey: .sourceBundleID)
        try c.encode(isPinned, forKey: .isPinned)
        try c.encode(pinnedScopes, forKey: .pinnedScopes)
        try c.encode(sourceAvailability, forKey: .sourceAvailability)
        try c.encode(byteCount, forKey: .byteCount)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(customAlias, forKey: .customAlias)
        try c.encode(tags, forKey: .tags)
        try c.encode(bundledFilePaths, forKey: .bundledFilePaths)
        try c.encode(detectedQRPayloads, forKey: .detectedQRPayloads)
        try c.encode(boardIDs, forKey: .boardIDs)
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

/// Aggregated custom tag frequency entry for tag-cloud filtering (`CLP-20`).
public struct AssetTagCount: Sendable, Equatable, Hashable, Identifiable {
    public let tag: String
    public let count: Int

    public var id: String { tag.lowercased() }

    public init(tag: String, count: Int) {
        self.tag = tag
        self.count = max(0, count)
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
    /// Exact case-insensitive single custom tag filter pushed down to SQLite (`CLP-P0-02`).
    public var tag: String?
    /// Case-insensitive multi-tag intersection (AND) filter pushed down to SQLite (`CLP-20`).
    public var tags: [String]
    /// Custom Pinboard UUID filter pushed down to SQLite `json_each(board_ids_json)` (`CLP-P1-01`).
    public var boardID: UUID?

    /// Normalized union of `tag` and `tags` evaluated with case-insensitive AND semantics.
    public var effectiveTags: [String] {
        var combined: [String] = []
        if let tag {
            combined.append(tag)
        }
        combined.append(contentsOf: tags)
        return WeaveAsset.normalizedTags(combined)
    }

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
        tags: [String] = [],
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
        self.tags = WeaveAsset.normalizedTags(tags)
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

    /// Clean payload preview text without prepended alias/tag search tokens (`CLP-20`).
    /// Keeps `defaultSearchableText` intact for FTS5 indexing while giving preview surfaces pure content.
    public var previewBodyText: String {
        switch payloadLocation {
        case .inlineText(let text):
            return String(text.prefix(65_536))
        case .managedBlob(_, let fileExtension):
            if let plainText, !plainText.isEmpty {
                return String(plainText.prefix(65_536))
            }
            return "\(kind.rawValue.uppercased()) (\(fileExtension))"
        case .externalReference(_, let lastKnownPath):
            if isMultiFileBundle {
                return String(bundledFilePaths.joined(separator: "\n").prefix(65_536))
            }
            return lastKnownPath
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

