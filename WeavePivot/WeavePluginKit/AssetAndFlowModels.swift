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
        tags: [String] = []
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

    /// Locally recognized Vision OCR text indexed for image assets (`CLP-06`).
    public var ocrText: String? {
        guard kind == .image, let plainText, !plainText.isEmpty else { return nil }
        return plainText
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
    /// Assets also pinned to Weave Desk keep their managed blob until removed from Desk as well.
    public var canDeleteOwnedBlobWhenClearingClipboard: Bool {
        payloadLocation.ownedBlobID != nil && !scopes.contains(.deskResident)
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

    public init(
        scope: RetentionScope? = nil,
        kind: AssetKind? = nil,
        searchText: String? = nil,
        sourceBundleID: String? = nil,
        pinnedOnly: Bool = false,
        limit: Int? = nil,
        contentFingerprintPrefix: String? = nil
    ) {
        self.scope = scope
        self.kind = kind
        self.searchText = searchText
        self.sourceBundleID = sourceBundleID
        self.pinnedOnly = pinnedOnly
        self.limit = limit
        self.contentFingerprintPrefix = contentFingerprintPrefix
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

public struct TaskRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let kind: String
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
        self.inputAssetIDs = inputAssetIDs
        self.state = state
        self.progress = progress
        self.isCancellable = isCancellable
        self.outputAssetIDs = outputAssetIDs
        self.errorSummary = errorSummary
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct TaskSubmission: Sendable, Equatable {
    public let kind: String
    public let inputAssetIDs: [UUID]
    public let isCancellable: Bool

    public init(kind: String, inputAssetIDs: [UUID] = [], isCancellable: Bool = true) {
        self.kind = kind
        self.inputAssetIDs = inputAssetIDs
        self.isCancellable = isCancellable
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

/// Frozen ADR-009 retention and storage defaults.
public struct UserSettings: Codable, Sendable, Equatable {
    public static let allowedRetentionDays = [1, 7, 30, 90]
    public static let allowedMaxItems = [100, 200, 500, 1000]
    public static let allowedEphemeralBurnMinutes = [5, 15, 30, 60]
    public static let defaultMaxSinglePayloadBytes: Int64 = 10 * 1024 * 1024
    public static let defaultManagedBlobSoftLimitBytes: Int64 = 512 * 1024 * 1024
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
    /// Dormant Weave Island golden border style (`ADR-021`, `CLP-12`, defaults `.pulseOnEvent`).
    public var islandGoldRimStyle: DormantGoldRimStyle
    /// Whether hovering Weave Island unfurls the Golden Weft (`金纬`) top-edge suspension line (`CLP-13`).
    public var weftHoverEnabled: Bool
    /// Optional centered hover-zoom preview over hanging Golden Weft cards (`CLP-15`).
    public var weftHoverZoomEnabled: Bool
    /// Card scale on the Golden Weft (`CLP-13`, defaults `.medium`).
    public var weftSize: WeaveWeftSize
    /// Could (`AUTO-01`, V0.3): lightweight non-intrusive rule banner when newly dropped assets enter Desk.
    public var deskAutoRuleSuggestionsEnabled: Bool
    /// Per-type passive clipboard capture switches (`CLP-23`, all default `true`).
    public var captureTextEnabled: Bool
    public var captureImagesEnabled: Bool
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
        case islandGoldRimStyle
        case weftHoverEnabled
        case weftHoverZoomEnabled
        case weftSize
        case deskAutoRuleSuggestionsEnabled
        case captureTextEnabled
        case captureImagesEnabled
        case captureLinksEnabled
        case captureFilesEnabled
        case captureUniversalClipboardEnabled
        case ephemeralBurnMinutes
        case sensitiveRegexFilterEnabled
        case customSensitiveRegexPatterns
        case captureAutoHangToWeft
        case watchSystemScreenshotsEnabled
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
        islandGoldRimStyle: DormantGoldRimStyle = .pulseOnEvent,
        weftHoverEnabled: Bool = true,
        weftHoverZoomEnabled: Bool = false,
        weftSize: WeaveWeftSize = .medium,
        deskAutoRuleSuggestionsEnabled: Bool = true,
        captureTextEnabled: Bool = true,
        captureImagesEnabled: Bool = true,
        captureLinksEnabled: Bool = true,
        captureFilesEnabled: Bool = true,
        captureUniversalClipboardEnabled: Bool = true,
        ephemeralBurnMinutes: Int? = nil,
        sensitiveRegexFilterEnabled: Bool = true,
        customSensitiveRegexPatterns: [String] = [],
        captureAutoHangToWeft: Bool = false,
        watchSystemScreenshotsEnabled: Bool = false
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
        self.islandGoldRimStyle = islandGoldRimStyle
        self.weftHoverEnabled = weftHoverEnabled
        self.weftHoverZoomEnabled = weftHoverZoomEnabled
        self.weftSize = weftSize
        self.deskAutoRuleSuggestionsEnabled = deskAutoRuleSuggestionsEnabled
        self.captureTextEnabled = captureTextEnabled
        self.captureImagesEnabled = captureImagesEnabled
        self.captureLinksEnabled = captureLinksEnabled
        self.captureFilesEnabled = captureFilesEnabled
        self.captureUniversalClipboardEnabled = captureUniversalClipboardEnabled
        self.ephemeralBurnMinutes = ephemeralBurnMinutes
        self.sensitiveRegexFilterEnabled = sensitiveRegexFilterEnabled
        self.customSensitiveRegexPatterns = customSensitiveRegexPatterns
        self.captureAutoHangToWeft = captureAutoHangToWeft
        self.watchSystemScreenshotsEnabled = watchSystemScreenshotsEnabled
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
        self.islandGoldRimStyle = try container.decodeIfPresent(DormantGoldRimStyle.self, forKey: .islandGoldRimStyle) ?? .pulseOnEvent
        self.weftHoverEnabled = try container.decodeIfPresent(Bool.self, forKey: .weftHoverEnabled) ?? true
        self.weftHoverZoomEnabled = try container.decodeIfPresent(Bool.self, forKey: .weftHoverZoomEnabled) ?? false
        self.weftSize = try container.decodeIfPresent(WeaveWeftSize.self, forKey: .weftSize) ?? .medium
        self.deskAutoRuleSuggestionsEnabled = try container.decodeIfPresent(Bool.self, forKey: .deskAutoRuleSuggestionsEnabled) ?? true
        self.captureTextEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureTextEnabled) ?? true
        self.captureImagesEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureImagesEnabled) ?? true
        self.captureLinksEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureLinksEnabled) ?? true
        self.captureFilesEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureFilesEnabled) ?? true
        self.captureUniversalClipboardEnabled = try container.decodeIfPresent(Bool.self, forKey: .captureUniversalClipboardEnabled) ?? true
        self.ephemeralBurnMinutes = try container.decodeIfPresent(Int.self, forKey: .ephemeralBurnMinutes)
        self.sensitiveRegexFilterEnabled = try container.decodeIfPresent(Bool.self, forKey: .sensitiveRegexFilterEnabled) ?? true
        self.customSensitiveRegexPatterns = try container.decodeIfPresent([String].self, forKey: .customSensitiveRegexPatterns) ?? []
        self.captureAutoHangToWeft = try container.decodeIfPresent(Bool.self, forKey: .captureAutoHangToWeft) ?? false
        self.watchSystemScreenshotsEnabled = try container.decodeIfPresent(Bool.self, forKey: .watchSystemScreenshotsEnabled) ?? false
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
