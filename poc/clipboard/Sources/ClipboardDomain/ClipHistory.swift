import CryptoKit
import Foundation

public enum ClipKind: String, Codable, Equatable, Sendable {
    case text, image, url, fileReference, richText, html
}

/// This is caller-supplied provenance, not source attribution from NSPasteboard.
/// The platform adapter must use `unknown` unless it has independently verified evidence.
public enum ClipProvenance: Codable, Equatable, Sendable {
    case unknown
    case verifiedApplication(String)
}

public struct ClipPayload: Codable, Equatable, Sendable {
    public let kind: ClipKind
    public let data: Data
    public let contentType: String
    public let provenance: ClipProvenance
    public let sensitive: Bool

    public init(kind: ClipKind, data: Data, contentType: String,
                provenance: ClipProvenance = .unknown, sensitive: Bool = false) {
        self.kind = kind
        self.data = data
        self.contentType = contentType
        self.provenance = provenance
        self.sensitive = sensitive
    }
}

public struct ClipRecord: Codable, Equatable, Sendable {
    public let id: UUID
    public let payload: ClipPayload
    public let createdAt: Date
    public let fingerprint: String

    public init(id: UUID, payload: ClipPayload, createdAt: Date, fingerprint: String) {
        self.id = id
        self.payload = payload
        self.createdAt = createdAt
        self.fingerprint = fingerprint
    }
}

public enum ClipDedupPolicy: Equatable, Sendable {
    case keepAll, moveExistingToFront
}

public enum UnknownSourcePolicy: Equatable, Sendable {
    case allowWithLimitations, reject
}

public enum ClipRejection: String, Equatable, Sendable {
    case paused, empty, tooLarge, sensitiveMarked, excludedApplication, unknownSource
}

public enum ClipInsertResult: Equatable, Sendable {
    case inserted(UUID)
    case deduplicated(UUID)
    case rejected(ClipRejection)
}

public enum ClipRestoreError: Error, Equatable, Sendable {
    case duplicateID
    case invalidFingerprint
    case invalidPayload(ClipRejection)
    case budgetExceeded
}

/// An in-memory experiment with explicit budgets. These values are not product
/// retention defaults; ADR-009 remains unresolved. This model performs no I/O.
public struct ClipHistory: Sendable {
    public private(set) var entries: [ClipRecord] = []
    public private(set) var paused = false
    public private(set) var totalBytes = 0
    public var excludedApplications: Set<String> = []

    public let maxCount: Int
    public let maxPayloadBytes: Int
    public let maxHistoryBytes: Int
    public let dedup: ClipDedupPolicy
    public let unknownSourcePolicy: UnknownSourcePolicy

    public init(maxCount: Int, maxPayloadBytes: Int, maxHistoryBytes: Int,
                dedup: ClipDedupPolicy, unknownSourcePolicy: UnknownSourcePolicy) {
        precondition(maxCount > 0 && maxPayloadBytes > 0 && maxHistoryBytes > 0,
                     "PoC history budgets must be positive")
        self.maxCount = maxCount
        self.maxPayloadBytes = maxPayloadBytes
        self.maxHistoryBytes = maxHistoryBytes
        self.dedup = dedup
        self.unknownSourcePolicy = unknownSourcePolicy
    }

    public mutating func setPaused(_ paused: Bool) { self.paused = paused }

    public mutating func clear() {
        entries.removeAll()
        totalBytes = 0
    }

    @discardableResult
    public mutating func insert(_ payload: ClipPayload, at date: Date = Date()) -> ClipInsertResult {
        if paused { return .rejected(.paused) }
        if let rejection = rejection(for: payload) { return .rejected(rejection) }

        let fingerprint = Self.fingerprint(for: payload)
        if dedup == .moveExistingToFront,
           let index = entries.firstIndex(where: {
               $0.fingerprint == fingerprint
                   && $0.payload.kind == payload.kind
                   && $0.payload.contentType == payload.contentType
                   && $0.payload.data == payload.data
           }) {
            let existing = entries.remove(at: index)
            entries.insert(ClipRecord(id: existing.id, payload: payload,
                                      createdAt: date, fingerprint: fingerprint), at: 0)
            return .deduplicated(existing.id)
        }

        // Evict before adding, so even Int.max configuration cannot overflow a sum.
        while entries.count >= maxCount || totalBytes > maxHistoryBytes - payload.data.count {
            let removed = entries.removeLast()
            totalBytes -= removed.payload.data.count
        }
        let id = UUID()
        entries.insert(ClipRecord(id: id, payload: payload, createdAt: date,
                                  fingerprint: fingerprint), at: 0)
        totalBytes += payload.data.count
        return .inserted(id)
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bool {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return false }
        totalBytes -= entries[index].payload.data.count
        entries.remove(at: index)
        return true
    }

    /// Search only UTF-8 textual/reference payloads. Rich/HTML data is not rendered.
    public func search(_ query: String) -> [ClipRecord] {
        guard !query.isEmpty else { return entries }
        return entries.filter {
            guard [.text, .url, .fileReference].contains($0.payload.kind),
                  let text = String(data: $0.payload.data, encoding: .utf8) else { return false }
            return text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// Atomically restores a validated snapshot. Pausing collection does not hide
    /// prior history; source/privacy policy and byte budgets still apply on restore.
    public mutating func restoreEntries(_ records: [ClipRecord]) throws {
        guard records.count <= maxCount else { throw ClipRestoreError.budgetExceeded }
        var ids: Set<UUID> = []
        var restoredBytes = 0
        for record in records {
            guard ids.insert(record.id).inserted else { throw ClipRestoreError.duplicateID }
            if let rejection = rejection(for: record.payload) {
                throw ClipRestoreError.invalidPayload(rejection)
            }
            guard record.fingerprint == Self.fingerprint(for: record.payload) else {
                throw ClipRestoreError.invalidFingerprint
            }
            guard restoredBytes <= maxHistoryBytes - record.payload.data.count else {
                throw ClipRestoreError.budgetExceeded
            }
            restoredBytes += record.payload.data.count
        }
        entries = records
        totalBytes = restoredBytes
    }

    public static func fingerprint(for payload: ClipPayload) -> String {
        var hasher = SHA256()
        for field in [Data(payload.kind.rawValue.utf8), Data(payload.contentType.utf8), payload.data] {
            var length = UInt64(field.count).bigEndian
            hasher.update(data: withUnsafeBytes(of: &length) { Data($0) })
            hasher.update(data: field)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func rejection(for payload: ClipPayload) -> ClipRejection? {
        if payload.sensitive { return .sensitiveMarked }
        switch payload.provenance {
        case .unknown where unknownSourcePolicy == .reject: return .unknownSource
        case .verifiedApplication(let application) where excludedApplications.contains(application):
            return .excludedApplication
        default: break
        }
        if payload.data.isEmpty { return .empty }
        if payload.data.count > maxPayloadBytes || payload.data.count > maxHistoryBytes { return .tooLarge }
        return nil
    }
}
