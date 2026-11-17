import ClipboardDomain
import CryptoKit
import Darwin
import Foundation

/// An isolated PoC cache, never a product retention or storage-policy decision.
/// The open directory descriptor anchors all operations even if its pathname moves.
public actor OwnedClipCache {
    public static let experimentMaxPayloadBytes = 8 * 1024 * 1024
    public static let experimentMaxTotalBytes = 32 * 1024 * 1024
    public static let experimentMaxRecords = 1_024

    public enum CacheError: Error, Equatable, Sendable {
        case invalidRoot, notOwned, unknownEntry, unsafeFile, invalidIndex
        case missingBlob, corruptBlob, sizeLimit, duplicateID, sensitiveRecord, immutableRecord
        case posix(Int32)
    }

    private struct Index: Codable {
        var format: String
        var records: [Metadata]
    }

    private struct Metadata: Codable {
        var id: UUID
        var kind: ClipKind
        var contentType: String
        var provenance: ClipProvenance
        var sensitive: Bool
        var createdAt: Date
        var fingerprint: String
        var byteCount: Int
        var blobDigest: String

        init(_ record: ClipRecord) {
            id = record.id
            kind = record.payload.kind
            contentType = record.payload.contentType
            provenance = record.payload.provenance
            sensitive = record.payload.sensitive
            createdAt = record.createdAt
            fingerprint = record.fingerprint
            byteCount = record.payload.data.count
            blobDigest = OwnedClipCache.digest(record.payload.data)
        }
    }

    private static let format = "weavepivot-poc-clipboard-v1"
    private let directoryFD: Int32
    private let maxPayloadBytes: Int
    private let maxTotalBytes: Int
    private let maxRecords: Int

    public init(root: URL,
                maxPayloadBytes: Int = OwnedClipCache.experimentMaxPayloadBytes,
                maxTotalBytes: Int = OwnedClipCache.experimentMaxTotalBytes,
                maxRecords: Int = OwnedClipCache.experimentMaxRecords) throws {
        guard root.isFileURL, maxPayloadBytes > 0, maxTotalBytes > 0, maxRecords > 0 else {
            throw CacheError.invalidRoot
        }
        let fd = try Self.openRoot(root)
        do {
            let names = try Self.entries(fd)
            try Self.validateEntries(names, directoryFD: fd)
            if !names.isEmpty {
                guard names.contains("index.json") else { throw CacheError.notOwned }
                let data = try Self.readFile("index.json", directoryFD: fd, limit: 1_048_576)
                guard let index = try? JSONDecoder().decode(Index.self, from: data),
                      index.format == Self.format else { throw CacheError.notOwned }
            }
        } catch {
            Darwin.close(fd)
            throw error
        }
        directoryFD = fd
        self.maxPayloadBytes = maxPayloadBytes
        self.maxTotalBytes = maxTotalBytes
        self.maxRecords = maxRecords
    }

    deinit { Darwin.close(directoryFD) }

    public func synchronize(_ records: [ClipRecord]) throws {
        guard records.count <= maxRecords else { throw CacheError.sizeLimit }
        var seen = Set<UUID>()
        var total = 0
        for record in records {
            guard seen.insert(record.id).inserted else { throw CacheError.duplicateID }
            guard !record.payload.sensitive else { throw CacheError.sensitiveRecord }
            guard record.payload.data.count <= maxPayloadBytes else { throw CacheError.sizeLimit }
            let next = total.addingReportingOverflow(record.payload.data.count)
            guard !next.overflow, next.partialValue <= maxTotalBytes else { throw CacheError.sizeLimit }
            total = next.partialValue
        }
        let existing = try Self.entries(directoryFD)
        try Self.validateEntries(existing, directoryFD: directoryFD)
        let current = try load()
        let currentDigests = Dictionary(uniqueKeysWithValues: current.map { ($0.id, Self.digest($0.payload.data)) })
        // IDs own immutable bytes. Metadata/date/provenance may change, but replacing
        // an existing ID's bytes before index commit would corrupt the old snapshot.
        for record in records {
            if let oldDigest = currentDigests[record.id], oldDigest != Self.digest(record.payload.data) {
                throw CacheError.immutableRecord
            }
        }
        if !existing.contains("index.json") {
            guard existing.isEmpty else { throw CacheError.notOwned }
            // Establish ownership before any blob can be left by an interrupted write.
            try writeIndex(Index(format: Self.format, records: []))
        }
        for record in records {
            try Self.writeAtomic(record.payload.data, name: Self.blobName(record.id), directoryFD: directoryFD)
        }
        try writeIndex(Index(format: Self.format, records: records.map(Metadata.init)))
        let referenced = Set(records.map { Self.blobName($0.id) })
        for name in try Self.entries(directoryFD) where name != "index.json" && !referenced.contains(name) {
            try Self.requireRegularFile(name, directoryFD: directoryFD)
            guard Self.isGeneratedName(name) else { throw CacheError.unknownEntry }
            guard unlinkat(directoryFD, name, 0) == 0 else { throw CacheError.posix(errno) }
        }
    }

    public func load() throws -> [ClipRecord] {
        let names = try Self.entries(directoryFD)
        try Self.validateEntries(names, directoryFD: directoryFD)
        guard names.contains("index.json") else {
            guard names.isEmpty else { throw CacheError.invalidIndex }
            return []
        }
        let data = try Self.readFile("index.json", directoryFD: directoryFD, limit: 1_048_576)
        guard let index = try? JSONDecoder().decode(Index.self, from: data),
              index.format == Self.format, index.records.count <= maxRecords else {
            throw CacheError.invalidIndex
        }
        var seen = Set<UUID>()
        var total = 0
        var result: [ClipRecord] = []
        for metadata in index.records {
            guard seen.insert(metadata.id).inserted,
                  metadata.byteCount >= 0, metadata.byteCount <= maxPayloadBytes,
                  !metadata.sensitive else { throw CacheError.invalidIndex }
            let next = total.addingReportingOverflow(metadata.byteCount)
            guard !next.overflow, next.partialValue <= maxTotalBytes else { throw CacheError.sizeLimit }
            total = next.partialValue
            let name = Self.blobName(metadata.id)
            guard names.contains(name) else { throw CacheError.missingBlob }
            let bytes = try Self.readFile(name, directoryFD: directoryFD, limit: maxPayloadBytes)
            guard bytes.count == metadata.byteCount, Self.digest(bytes) == metadata.blobDigest else {
                throw CacheError.corruptBlob
            }
            let payload = ClipPayload(kind: metadata.kind, data: bytes, contentType: metadata.contentType,
                                      provenance: metadata.provenance, sensitive: metadata.sensitive)
            result.append(ClipRecord(id: metadata.id, payload: payload,
                                     createdAt: metadata.createdAt, fingerprint: metadata.fingerprint))
        }
        return result
    }

    /// Removes only known owned regular files; unknown/unsafe entries survive and
    /// cause an explicit error rather than a misleading "all data cleared" result.
    public func clear() throws {
        var failure: Error?
        for name in try Self.entries(directoryFD) {
            guard name == "index.json" || Self.isGeneratedName(name) else {
                failure = failure ?? CacheError.unknownEntry
                continue
            }
            do {
                try Self.requireRegularFile(name, directoryFD: directoryFD)
                guard unlinkat(directoryFD, name, 0) == 0 else { throw CacheError.posix(errno) }
            } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }

    public func ownedFileCount() throws -> Int {
        let names = try Self.entries(directoryFD)
        try Self.validateEntries(names, directoryFD: directoryFD)
        return names.count
    }

    private func writeIndex(_ index: Index) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(index)
        guard data.count <= 1_048_576 else { throw CacheError.sizeLimit }
        try Self.writeAtomic(data, name: "index.json", directoryFD: directoryFD)
    }

    private static func openRoot(_ root: URL) throws -> Int32 {
        let manager = FileManager.default
        var info = stat()
        if lstat(root.path, &info) != 0 {
            guard errno == ENOENT else { throw CacheError.invalidRoot }
            try manager.createDirectory(at: root, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        }
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw CacheError.invalidRoot }
        guard fstat(fd, &info) == 0,
              info.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            Darwin.close(fd)
            throw CacheError.invalidRoot
        }
        return fd
    }

    private static func entries(_ directoryFD: Int32) throws -> [String] {
        let fd = openat(directoryFD, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw CacheError.posix(errno) }
        guard let stream = fdopendir(fd) else {
            Darwin.close(fd)
            throw CacheError.posix(errno)
        }
        defer { closedir(stream) }
        var names: [String] = []
        errno = 0
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            if name != "." && name != ".." { names.append(name) }
        }
        guard errno == 0 else { throw CacheError.posix(errno) }
        return names.sorted()
    }

    private static func validateEntries(_ names: [String], directoryFD: Int32) throws {
        for name in names {
            guard name == "index.json" || isGeneratedName(name) else { throw CacheError.unknownEntry }
            try requireRegularFile(name, directoryFD: directoryFD)
        }
    }

    private static func isGeneratedName(_ name: String) -> Bool {
        for suffix in [".blob", ".pending"] where name.hasSuffix(suffix) {
            let stem = String(name.dropLast(suffix.count))
            if let id = UUID(uuidString: stem), id.uuidString == stem { return true }
        }
        return false
    }

    private static func blobName(_ id: UUID) -> String { id.uuidString + ".blob" }
    private static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    private static func requireRegularFile(_ name: String, directoryFD: Int32) throws {
        var info = stat()
        guard fstatat(directoryFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw CacheError.posix(errno)
        }
        guard info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              info.st_nlink == 1, info.st_uid == getuid() else { throw CacheError.unsafeFile }
    }

    private static func readFile(_ name: String, directoryFD: Int32, limit: Int) throws -> Data {
        try requireRegularFile(name, directoryFD: directoryFD)
        let fd = openat(directoryFD, name, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { throw CacheError.posix(errno) }
        defer { Darwin.close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              info.st_nlink == 1, info.st_uid == getuid(), info.st_size >= 0,
              info.st_size <= limit else { throw CacheError.unsafeFile }
        var bytes = Data(count: Int(info.st_size))
        if !bytes.isEmpty {
            try bytes.withUnsafeMutableBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let count = Darwin.read(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                    if count < 0 && errno == EINTR { continue }
                    guard count > 0 else { throw CacheError.corruptBlob }
                    offset += count
                }
            }
        }
        return bytes
    }

    private static func writeAtomic(_ bytes: Data, name: String, directoryFD: Int32) throws {
        var info = stat()
        if fstatat(directoryFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 {
            try requireRegularFile(name, directoryFD: directoryFD)
        } else if errno != ENOENT { throw CacheError.posix(errno) }
        let pending = UUID().uuidString + ".pending"
        let fd = openat(directoryFD, pending, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard fd >= 0 else { throw CacheError.posix(errno) }
        defer {
            Darwin.close(fd)
            unlinkat(directoryFD, pending, 0)
        }
        if !bytes.isEmpty {
            try bytes.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let count = Darwin.write(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                    if count < 0 && errno == EINTR { continue }
                    guard count > 0 else { throw CacheError.posix(errno == 0 ? EIO : errno) }
                    offset += count
                }
            }
        }
        guard fsync(fd) == 0 else { throw CacheError.posix(errno) }
        guard renameat(directoryFD, pending, directoryFD, name) == 0 else { throw CacheError.posix(errno) }
    }
}
