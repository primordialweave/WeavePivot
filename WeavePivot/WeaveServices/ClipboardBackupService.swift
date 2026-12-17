import CommonCrypto
import CryptoKit
import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Encrypted Clipboard Backup Container (`.weaveclip`, `CLP-P1-06`)

/// Scope of clipboard items included in an encrypted `.weaveclip` backup export (`CLP-P1-06`).
public enum ClipboardBackupScope: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Exports custom Pinboards plus pinned snippets and boarded items only.
    case pinnedAndBoards
    /// Exports custom Pinboards plus all portable clipboard history entries (excluding external file references).
    case allHistory

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .pinnedAndBoards: "settings.clipboard.backup.scopePinned"
        case .allHistory: "settings.clipboard.backup.scopeAll"
        }
    }
}

public enum ClipboardBackupError: Error, Equatable, Sendable {
    case blockedByMistShield
    case weakPassword
    case invalidArchiveFormat
    case unsupportedVersion
    case authenticationFailed
    case archiveTooLarge(Int64)
    case tooManyItems(Int)
    case symlinkRejected
    case keyDerivationFailed
    case ioFailed(Int32)
}

public struct ClipboardBackupExportReport: Equatable, Sendable {
    public let exportedItemCount: Int
    public let exportedPinboardCount: Int
    public let skippedExternalFileCount: Int
    public let skippedOversizedCount: Int
    public let archiveByteSize: Int

    public init(
        exportedItemCount: Int,
        exportedPinboardCount: Int,
        skippedExternalFileCount: Int,
        skippedOversizedCount: Int,
        archiveByteSize: Int
    ) {
        self.exportedItemCount = exportedItemCount
        self.exportedPinboardCount = exportedPinboardCount
        self.skippedExternalFileCount = skippedExternalFileCount
        self.skippedOversizedCount = skippedOversizedCount
        self.archiveByteSize = archiveByteSize
    }
}

public struct ClipboardBackupImportReport: Equatable, Sendable {
    public let importedItemCount: Int
    public let skippedDuplicateCount: Int
    public let skippedSensitiveCount: Int
    public let skippedOversizedCount: Int
    public let mergedPinboardCount: Int
    public let mergedPinboards: [ClipboardPinboard]

    public init(
        importedItemCount: Int,
        skippedDuplicateCount: Int,
        skippedSensitiveCount: Int,
        skippedOversizedCount: Int,
        mergedPinboardCount: Int,
        mergedPinboards: [ClipboardPinboard]
    ) {
        self.importedItemCount = importedItemCount
        self.skippedDuplicateCount = skippedDuplicateCount
        self.skippedSensitiveCount = skippedSensitiveCount
        self.skippedOversizedCount = skippedOversizedCount
        self.mergedPinboardCount = mergedPinboardCount
        self.mergedPinboards = mergedPinboards
    }
}

public struct ClipboardBackupItem: Codable, Equatable, Sendable {
    public var id: UUID
    public var kind: AssetKind
    public var createdAt: Date
    public var updatedAt: Date
    public var isPinned: Bool
    public var inlineText: String?
    public var plainText: String?
    public var blobBase64: String?
    public var blobExtension: String?
    public var sourceBundleID: String?
    public var customAlias: String?
    public var tags: [String]
    public var boardIDs: [UUID]
    public var detectedQRPayloads: [String]
    public var contentFingerprint: String
}

public struct ClipboardBackupPayload: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var exportedAt: Date
    public var pinboards: [ClipboardPinboard]
    public var items: [ClipboardBackupItem]

    public init(
        schemaVersion: Int = Self.currentSchemaVersion,
        exportedAt: Date = Date(),
        pinboards: [ClipboardPinboard],
        items: [ClipboardBackupItem]
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.pinboards = pinboards
        self.items = items
    }
}

/// 100% offline, zero-dependency AES-256-GCM + PBKDF2-HMAC-SHA256 `.weaveclip` container engine (`CLP-P1-06`).
/// Never writes external user file paths or external file bytes into portable archives, enforces hard size/count
/// ceilings on import, rejects symlinks via `O_NOFOLLOW`, and binds header + salt + iterations as GCM AAD.
public enum ClipboardBackupService {
    public static let fileExtension = "weaveclip"
    public static let magicHeader = Data("WEAVECLIP1".utf8) // 10 bytes
    public static let saltLength = 32
    public static let defaultPBKDF2Iterations: UInt32 = 200_000
    public static let minAcceptedPBKDF2Iterations: UInt32 = 10_000
    public static let maxAcceptedPBKDF2Iterations: UInt32 = 2_000_000
    public static let minPasswordLength = 6
    public static let maxArchiveBytes: Int64 = 64 * 1024 * 1024
    public static let maxItemPayloadBytes: Int = 10 * 1024 * 1024
    public static let maxImportItems = 10_000
    public static let maxImportPinboards = 200

    private static let headerLength = magicHeader.count + MemoryLayout<UInt32>.size + saltLength // 46 bytes

    // MARK: - Crypto Seal / Open

    public static func seal(
        payload: ClipboardBackupPayload,
        password: String,
        iterations: UInt32 = defaultPBKDF2Iterations
    ) throws -> Data {
        guard password.count >= minPasswordLength else {
            throw ClipboardBackupError.weakPassword
        }
        let clampedIterations = min(max(iterations, minAcceptedPBKDF2Iterations), maxAcceptedPBKDF2Iterations)

        var salt = Data(count: saltLength)
        let randomStatus = salt.withUnsafeMutableBytes { buf -> Int32 in
            guard let base = buf.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, saltLength, base)
        }
        guard randomStatus == errSecSuccess else {
            throw ClipboardBackupError.keyDerivationFailed
        }

        let key = try deriveKey(password: password, salt: salt, iterations: clampedIterations)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let plaintext = try encoder.encode(payload)

        var header = Data()
        header.reserveCapacity(headerLength)
        header.append(magicHeader)
        var bigEndianIter = clampedIterations.bigEndian
        withUnsafeBytes(of: &bigEndianIter) { header.append(contentsOf: $0) }
        header.append(salt)

        let sealedBox = try AES.GCM.seal(plaintext, using: key, authenticating: header)
        guard let combined = sealedBox.combined else {
            throw ClipboardBackupError.invalidArchiveFormat
        }
        var archive = Data()
        archive.reserveCapacity(header.count + combined.count)
        archive.append(header)
        archive.append(combined)
        return archive
    }

    public static func open(archiveData: Data, password: String) throws -> ClipboardBackupPayload {
        guard !password.isEmpty else {
            throw ClipboardBackupError.authenticationFailed
        }
        guard Int64(archiveData.count) <= maxArchiveBytes else {
            throw ClipboardBackupError.archiveTooLarge(Int64(archiveData.count))
        }
        guard archiveData.count >= headerLength + 12 + 16 else {
            throw ClipboardBackupError.invalidArchiveFormat
        }

        let magicEnd = magicHeader.count
        guard archiveData.prefix(magicEnd) == magicHeader else {
            throw ClipboardBackupError.invalidArchiveFormat
        }

        let iterEnd = magicEnd + MemoryLayout<UInt32>.size
        var rawIter: UInt32 = 0
        _ = withUnsafeMutableBytes(of: &rawIter) { dst in
            archiveData.copyBytes(to: dst, from: magicEnd..<iterEnd)
        }
        let iterations = UInt32(bigEndian: rawIter)
        guard (minAcceptedPBKDF2Iterations...maxAcceptedPBKDF2Iterations).contains(iterations) else {
            throw ClipboardBackupError.invalidArchiveFormat
        }

        let salt = Data(archiveData[iterEnd..<headerLength])
        let headerAAD = Data(archiveData.prefix(headerLength))
        let combined = Data(archiveData.dropFirst(headerLength))

        let key = try deriveKey(password: password, salt: salt, iterations: iterations)
        let box: AES.GCM.SealedBox
        do {
            box = try AES.GCM.SealedBox(combined: combined)
        } catch {
            throw ClipboardBackupError.invalidArchiveFormat
        }

        let plaintext: Data
        do {
            plaintext = try AES.GCM.open(box, using: key, authenticating: headerAAD)
        } catch {
            throw ClipboardBackupError.authenticationFailed
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let payload: ClipboardBackupPayload
        do {
            payload = try decoder.decode(ClipboardBackupPayload.self, from: plaintext)
        } catch {
            throw ClipboardBackupError.invalidArchiveFormat
        }

        guard payload.schemaVersion == ClipboardBackupPayload.currentSchemaVersion else {
            throw ClipboardBackupError.unsupportedVersion
        }
        guard payload.items.count <= maxImportItems else {
            throw ClipboardBackupError.tooManyItems(payload.items.count)
        }
        return payload
    }

    private static func deriveKey(password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        let passwordBytes = Array(password.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status: Int32 = salt.withUnsafeBytes { saltBuf in
            guard let saltPtr = saltBuf.bindMemory(to: UInt8.self).baseAddress else {
                return Int32(kCCParamError)
            }
            return passwordBytes.withUnsafeBufferPointer { passBuf in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passBuf.baseAddress,
                    passBuf.count,
                    saltPtr,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    iterations,
                    &derived,
                    derived.count
                )
            }
        }
        defer {
            for idx in derived.indices { derived[idx] = 0 }
        }
        guard status == Int32(kCCSuccess) else {
            throw ClipboardBackupError.keyDerivationFailed
        }
        return SymmetricKey(data: derived)
    }

    // MARK: - Repository Export & Import

    public static func exportBackup(
        from repository: SQLiteAssetRepository,
        pinboards: [ClipboardPinboard],
        scope: ClipboardBackupScope,
        password: String,
        mistEnabled: Bool,
        to destinationURL: URL,
        iterations: UInt32 = defaultPBKDF2Iterations
    ) async throws -> ClipboardBackupExportReport {
        guard !mistEnabled else {
            throw ClipboardBackupError.blockedByMistShield
        }
        guard password.count >= minPasswordLength else {
            throw ClipboardBackupError.weakPassword
        }

        guard pinboards.count <= maxImportPinboards else { throw ClipboardBackupError.tooManyItems(pinboards.count) }
        let candidates = try await repository.clipboardBackupCandidates(
            pinnedOrBoardedOnly: scope == .pinnedAndBoards, limit: maxImportItems + 1
        )
        guard candidates.count <= maxImportItems else { throw ClipboardBackupError.tooManyItems(candidates.count) }

        var payloadBytes: Int64 = 0
        func reservePayload(_ bytes: Int) throws {
            payloadBytes += Int64(bytes)
            guard payloadBytes <= maxArchiveBytes else { throw ClipboardBackupError.archiveTooLarge(payloadBytes) }
        }
        var exportedItems: [ClipboardBackupItem] = []
        exportedItems.reserveCapacity(candidates.count)
        var skippedExternal = 0
        var skippedOversized = 0

        for asset in candidates {
            switch asset.payloadLocation {
            case .externalReference:
                // Never bake local machine external file paths or external files into portable backups.
                skippedExternal += 1
                continue
            case .inlineText(let text):
                guard text.utf8.count <= maxItemPayloadBytes else {
                    skippedOversized += 1
                    continue
                }
                try reservePayload(text.utf8.count)
                exportedItems.append(
                    ClipboardBackupItem(
                        id: asset.id,
                        kind: asset.kind,
                        createdAt: asset.createdAt,
                        updatedAt: asset.updatedAt,
                        isPinned: asset.isPinnedInClipboard,
                        inlineText: text,
                        plainText: asset.plainText,
                        blobBase64: nil,
                        blobExtension: nil,
                        sourceBundleID: asset.sourceBundleID,
                        customAlias: asset.customAlias,
                        tags: asset.tags,
                        boardIDs: asset.boardIDs,
                        detectedQRPayloads: asset.detectedQRPayloads,
                        contentFingerprint: asset.contentFingerprint
                    )
                )
            case .managedBlob(let blobID, let ext):
                let data = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
                guard data.count <= maxItemPayloadBytes else {
                    skippedOversized += 1
                    continue
                }
                try reservePayload(((data.count + 2) / 3) * 4)
                exportedItems.append(
                    ClipboardBackupItem(
                        id: asset.id,
                        kind: asset.kind,
                        createdAt: asset.createdAt,
                        updatedAt: asset.updatedAt,
                        isPinned: asset.isPinnedInClipboard,
                        inlineText: nil,
                        plainText: asset.plainText,
                        blobBase64: data.base64EncodedString(),
                        blobExtension: ext,
                        sourceBundleID: asset.sourceBundleID,
                        customAlias: asset.customAlias,
                        tags: asset.tags,
                        boardIDs: asset.boardIDs,
                        detectedQRPayloads: asset.detectedQRPayloads,
                        contentFingerprint: asset.contentFingerprint
                    )
                )
            }
        }

        let payload = ClipboardBackupPayload(
            exportedAt: Date(),
            pinboards: pinboards,
            items: exportedItems
        )
        let archiveData = try seal(payload: payload, password: password, iterations: iterations)
        guard Int64(archiveData.count) <= maxArchiveBytes else {
            throw ClipboardBackupError.archiveTooLarge(Int64(archiveData.count))
        }
        try writeUserArchiveFile(archiveData, to: destinationURL)

        return ClipboardBackupExportReport(
            exportedItemCount: exportedItems.count,
            exportedPinboardCount: payload.pinboards.count,
            skippedExternalFileCount: skippedExternal,
            skippedOversizedCount: skippedOversized,
            archiveByteSize: archiveData.count
        )
    }

    public static func importBackup(
        from sourceURL: URL,
        password: String,
        into repository: SQLiteAssetRepository,
        existingPinboards: [ClipboardPinboard],
        sensitiveFilter: SensitiveContentFilter,
        mistEnabled: Bool = false
    ) async throws -> ClipboardBackupImportReport {
        guard !mistEnabled else {
            throw ClipboardBackupError.blockedByMistShield
        }
        let archiveData = try readUserArchiveFile(from: sourceURL)
        let payload = try open(archiveData: archiveData, password: password)

        // Merge Pinboards without clobbering existing definitions.
        var mergedPinboards = existingPinboards
        var existingBoardIDs = Set(existingPinboards.map(\.id))
        var newlyAddedBoards = 0
        var nextOrder = (existingPinboards.map(\.sortOrder).max() ?? -1) + 1
        for rawBoard in payload.pinboards.prefix(maxImportPinboards) {
            let trimmedName = rawBoard.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty, !existingBoardIDs.contains(rawBoard.id) else { continue }
            var cleanBoard = rawBoard
            cleanBoard.name = String(trimmedName.prefix(32))
            cleanBoard.sortOrder = nextOrder
            nextOrder += 1
            mergedPinboards.append(cleanBoard)
            existingBoardIDs.insert(cleanBoard.id)
            newlyAddedBoards += 1
        }
        let validBoardIDs = Set(mergedPinboards.map(\.id))

        let existingAssets = try await repository.query(
            AssetQuery(scope: .clipboardHistory, limit: maxImportItems)
        )
        var existingByFingerprint: [String: WeaveAsset] = [:]
        existingByFingerprint.reserveCapacity(existingAssets.count)
        for asset in existingAssets {
            existingByFingerprint[asset.contentFingerprint] = asset
        }

        var importedCount = 0
        var skippedDuplicate = 0
        var skippedSensitive = 0
        var skippedOversized = 0

        for item in payload.items {
            guard item.kind != .file else { continue }

            // Re-run user's SensitiveContentFilter on imported text/link payloads so secrets don't sneak in.
            if let textToCheck = item.inlineText ?? item.plainText,
               sensitiveFilter.match(in: textToCheck) != nil {
                skippedSensitive += 1
                continue
            }

            let filteredBoards = WeaveAsset.normalizedBoardIDs(item.boardIDs.filter { validBoardIDs.contains($0) })

            if let existing = existingByFingerprint[item.contentFingerprint] {
                // Non-destructively merge newly imported board memberships into the matching existing item.
                let combinedBoards = WeaveAsset.normalizedBoardIDs(existing.boardIDs + filteredBoards)
                if combinedBoards != existing.boardIDs {
                    _ = try? await repository.updateBoardMembership(id: existing.id, boardIDs: combinedBoards)
                }
                if item.isPinned && !existing.isPinnedInClipboard {
                    _ = try? await repository.setPinned(
                        id: existing.id,
                        pinned: true,
                        in: .clipboardHistory
                    )
                }
                skippedDuplicate += 1
                continue
            }

            var managedBytes: Data?
            let location: PayloadStorageLocation
            let byteCount: Int64
            let fingerprint: String

            if let blobB64 = item.blobBase64, !blobB64.isEmpty {
                guard let blobData = Data(base64Encoded: blobB64) else { continue }
                guard blobData.count <= maxItemPayloadBytes else {
                    skippedOversized += 1
                    continue
                }
                let ext = ManagedBlobStore.sanitizeExtension(item.blobExtension ?? "bin")
                let newBlobID = UUID()
                managedBytes = blobData
                let digest = ManagedBlobStore.sha256Hex(of: blobData)
                location = .managedBlob(blobID: newBlobID, fileExtension: ext)
                byteCount = Int64(blobData.count)
                fingerprint = item.contentFingerprint.isEmpty
                    ? "\(item.kind.rawValue)|blob|\(ext)|\(digest)"
                    : item.contentFingerprint
            } else if let text = item.inlineText {
                guard text.utf8.count <= maxItemPayloadBytes else {
                    skippedOversized += 1
                    continue
                }
                location = .inlineText(text)
                byteCount = Int64(text.utf8.count)
                let fallbackContentType = item.kind == .link ? "public.url" : "public.utf8-plain-text"
                fingerprint = item.contentFingerprint.isEmpty
                    ? ParsedPasteboardPayload.computeFingerprint(
                        kind: item.kind,
                        contentType: fallbackContentType,
                        data: Data(text.utf8)
                    )
                    : item.contentFingerprint
            } else {
                continue
            }

            let asset = WeaveAsset(
                id: UUID(),
                kind: item.kind,
                scopes: [.clipboardHistory],
                payloadLocation: location,
                plainText: item.plainText,
                contentFingerprint: fingerprint,
                sourceBundleID: item.sourceBundleID,
                isPinned: item.isPinned,
                sourceAvailability: .available,
                byteCount: byteCount,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt,
                customAlias: item.customAlias,
                tags: item.tags,
                detectedQRPayloads: item.detectedQRPayloads,
                boardIDs: filteredBoards
            )
            let draft = SQLiteAssetRepository.ManagedAssetDraft(
                asset: asset, title: asset.preferredDisplayTitle, searchText: asset.defaultSearchableText, blobData: managedBytes
            )
            guard let saved = try await repository.publishManagedAssets([draft]).first else {
                throw ClipboardBackupError.invalidArchiveFormat
            }
            existingByFingerprint[saved.contentFingerprint] = saved
            importedCount += 1
        }

        return ClipboardBackupImportReport(
            importedItemCount: importedCount,
            skippedDuplicateCount: skippedDuplicate,
            skippedSensitiveCount: skippedSensitive,
            skippedOversizedCount: skippedOversized,
            mergedPinboardCount: newlyAddedBoards,
            mergedPinboards: mergedPinboards
        )
    }

    // MARK: - Symlink-Safe User Archive File I/O (Never chmods parent directory)

    private static func writeUserArchiveFile(_ data: Data, to destinationURL: URL) throws {
        let dir = destinationURL.deletingLastPathComponent()
        let fileName = destinationURL.lastPathComponent
        guard !fileName.isEmpty, fileName != ".", fileName != ".." else {
            throw ClipboardBackupError.invalidArchiveFormat
        }

        var existingStat = stat()
        if lstat(destinationURL.path, &existingStat) == 0 {
            guard (existingStat.st_mode & S_IFMT) == S_IFREG else {
                throw ClipboardBackupError.symlinkRejected
            }
        } else if errno != ENOENT {
            throw ClipboardBackupError.ioFailed(errno)
        }

        let tempURL = dir.appendingPathComponent(".\(fileName).\(UUID().uuidString).tmp")
        let fd = Darwin.open(
            tempURL.path,
            O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC,
            mode_t(0o600)
        )
        guard fd >= 0 else {
            let err = errno
            if err == ELOOP { throw ClipboardBackupError.symlinkRejected }
            throw ClipboardBackupError.ioFailed(err)
        }

        var moved = false
        defer {
            if !moved { _ = Darwin.unlink(tempURL.path) }
        }

        do {
            try data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                var written = 0
                while written < rawBuf.count {
                    let n = Darwin.write(fd, base.advanced(by: written), rawBuf.count - written)
                    if n < 0 {
                        if errno == EINTR { continue }
                        throw ClipboardBackupError.ioFailed(errno)
                    }
                    written += n
                }
            }
            if fsync(fd) != 0 {
                throw ClipboardBackupError.ioFailed(errno)
            }
            Darwin.close(fd)
        } catch {
            Darwin.close(fd)
            throw error
        }

        if Darwin.rename(tempURL.path, destinationURL.path) != 0 {
            throw ClipboardBackupError.ioFailed(errno)
        }
        moved = true
    }

    private static func readUserArchiveFile(from sourceURL: URL) throws -> Data {
        let fd = Darwin.open(sourceURL.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else {
            let err = errno
            if err == ELOOP { throw ClipboardBackupError.symlinkRejected }
            throw ClipboardBackupError.ioFailed(err)
        }
        defer { Darwin.close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            throw ClipboardBackupError.symlinkRejected
        }
        guard st.st_size <= maxArchiveBytes else {
            throw ClipboardBackupError.archiveTooLarge(st.st_size)
        }

        var data = Data()
        data.reserveCapacity(Int(min(st.st_size, maxArchiveBytes)))
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = Darwin.read(fd, &buffer, buffer.count)
            if n < 0 {
                if errno == EINTR { continue }
                throw ClipboardBackupError.ioFailed(errno)
            }
            if n == 0 { break }
            if Int64(data.count + n) > maxArchiveBytes {
                throw ClipboardBackupError.archiveTooLarge(Int64(data.count + n))
            }
            data.append(buffer, count: n)
        }
        return data
    }
}
