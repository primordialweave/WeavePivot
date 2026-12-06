import Darwin
import Foundation
import zlib
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

public enum ZipSecurityViolation: Equatable, Sendable {
    case pathTraversal(entryName: String)
    case symbolicLink(entryName: String)
    case entryCountExceeded(count: Int, limit: Int)
    case uncompressedBudgetExceeded(bytes: UInt64, limit: UInt64)
    case suspiciousCompressionRatio(entryName: String, ratio: Double)
    case encryptedArchiveUnsupported(entryName: String)
    case unsupportedCompressionMethod(entryName: String, method: UInt16)
    case corruptArchive(String)
    case crcMismatch(entryName: String)
}

public enum SafeZipError: Error, Equatable, Sendable {
    case securityViolation([ZipSecurityViolation])
    case invalidArchive(String)
    case entryNotFound(String)
    case compressionFailed(Int32)
    case decompressionFailed(Int32)
}

public struct ZipSecurityPolicy: Sendable, Equatable {
    public let maxEntries: Int
    public let maxTotalUncompressedBytes: UInt64
    public let maxSingleEntryBytes: UInt64
    public let maxCompressionRatio: Double
    public let minBytesForRatioCheck: UInt64

    public init(
        maxEntries: Int = 2_000,
        maxTotalUncompressedBytes: UInt64 = 512 * 1024 * 1024,
        maxSingleEntryBytes: UInt64 = 256 * 1024 * 1024,
        maxCompressionRatio: Double = 100.0,
        minBytesForRatioCheck: UInt64 = 10 * 1024 * 1024
    ) {
        self.maxEntries = maxEntries
        self.maxTotalUncompressedBytes = maxTotalUncompressedBytes
        self.maxSingleEntryBytes = maxSingleEntryBytes
        self.maxCompressionRatio = maxCompressionRatio
        self.minBytesForRatioCheck = minBytesForRatioCheck
    }
}

public struct ZipInputBudget: Sendable {
    public let policy: ZipSecurityPolicy
    private var used: UInt64 = 0

    public init(policy: ZipSecurityPolicy = .init()) {
        self.policy = policy
    }

    public func checkEntryCount(_ count: Int) throws {
        guard count <= policy.maxEntries else {
            throw SafeZipError.securityViolation([.entryCountExceeded(count: count, limit: policy.maxEntries)])
        }
    }

    public func checkAdding(_ bytes: UInt64) throws {
        let (total, overflow) = used.addingReportingOverflow(bytes)
        guard bytes <= policy.maxSingleEntryBytes else {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: bytes, limit: policy.maxSingleEntryBytes)])
        }
        guard !overflow, total <= policy.maxTotalUncompressedBytes else {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(
                bytes: overflow ? .max : total, limit: policy.maxTotalUncompressedBytes
            )])
        }
    }

    public mutating func add(_ bytes: UInt64) throws {
        try checkAdding(bytes)
        used += bytes
    }
}

public struct ZipEntryDescriptor: Identifiable, Sendable, Equatable {
    public let path: String
    public let isDirectory: Bool
    public let compressedBytes: UInt64
    public let uncompressedBytes: UInt64
    public let crc32: UInt32
    public let compressionMethod: UInt16
    public let localHeaderOffset: UInt64

    public var id: String { path }

    public init(
        path: String,
        isDirectory: Bool,
        compressedBytes: UInt64,
        uncompressedBytes: UInt64,
        crc32: UInt32,
        compressionMethod: UInt16,
        localHeaderOffset: UInt64
    ) {
        self.path = path
        self.isDirectory = isDirectory
        self.compressedBytes = compressedBytes
        self.uncompressedBytes = uncompressedBytes
        self.crc32 = crc32
        self.compressionMethod = compressionMethod
        self.localHeaderOffset = localHeaderOffset
    }
}

public struct ZipInspectionReport: Sendable, Equatable {
    public let archiveName: String
    public let entries: [ZipEntryDescriptor]
    public let totalCompressedBytes: UInt64
    public let totalUncompressedBytes: UInt64
    public let violations: [ZipSecurityViolation]

    public var isSafe: Bool { violations.isEmpty }
}

public struct ArchiveInputEntry: Sendable, Equatable {
    public let relativePath: String
    public let data: Data

    public init(relativePath: String, data: Data) {
        self.relativePath = relativePath
        self.data = data
    }
}

/// Zero-dependency PKZIP reader/inspector/extractor/writer backed by macOS system `zlib` (`ARCH-01`).
/// Enforces path traversal, symlink hijack, encryption, and zip-bomb ratio/budget checks prior to writing any disk output.
public struct SafeZipArchiveService: Sendable {
    private typealias ReadRange = (_ offset: Int, _ count: Int) throws -> Data

    public final class ArchiveFile {
        public let name: String
        public let length: Int
        private let handle: FileHandle
        private let modified: timespec

        fileprivate init(url: URL) throws {
            guard url.isFileURL else { throw SafeZipError.invalidArchive("not_a_file_url") }
            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            var info = stat()
            guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_size >= 0, let length = Int(exactly: info.st_size) else {
                throw SafeZipError.invalidArchive("invalid_archive_file")
            }
            self.handle = handle
            self.length = length
            self.name = url.lastPathComponent
            self.modified = info.st_mtimespec
        }

        fileprivate func read(offset: Int, count: Int) throws -> Data {
            try Task.checkCancellation()
            guard offset >= 0, offset <= length, count >= 0, count <= length - offset else {
                throw SafeZipError.invalidArchive("read_outside_archive")
            }
            guard count > 0 else { return Data() }
            try handle.seek(toOffset: UInt64(offset))
            var bytes = Data()
            bytes.reserveCapacity(count)
            while bytes.count < count {
                try Task.checkCancellation()
                let remaining = count - bytes.count
                guard let chunk = try handle.read(upToCount: min(64 * 1024, remaining)), !chunk.isEmpty else {
                    throw SafeZipError.invalidArchive("archive_changed_while_reading")
                }
                bytes.append(chunk)
            }
            return bytes
        }

        fileprivate func readArchiveInput(budget: ZipInputBudget) throws -> Data {
            try budget.checkAdding(UInt64(length))
            let data = try read(offset: 0, count: length)
            var current = stat()
            guard fstat(handle.fileDescriptor, &current) == 0, current.st_size == length,
                  current.st_mtimespec.tv_sec == modified.tv_sec,
                  current.st_mtimespec.tv_nsec == modified.tv_nsec else {
                throw SafeZipError.invalidArchive("archive_source_changed")
            }
            return data
        }
    }

    public init() {}

    public static func readArchiveInput(at url: URL, budget: ZipInputBudget) throws -> Data {
        try ArchiveFile(url: url).readArchiveInput(budget: budget)
    }

    public func inspect(fileURL: URL, policy: ZipSecurityPolicy = .init()) throws -> ZipInspectionReport {
        let file = try ArchiveFile(url: fileURL)
        return try inspect(archiveName: file.name, length: file.length, policy: policy, read: file.read)
    }

    public func inspect(data: Data, archiveName: String, policy: ZipSecurityPolicy = .init()) -> ZipInspectionReport {
        let report = try? inspect(archiveName: archiveName, length: data.count, policy: policy) { offset, count in
            let start = data.startIndex + offset
            return Data(data[start..<(start + count)])
        }
        return report ?? invalidReport(archiveName, reason: "archive_inspection_cancelled")
    }

    private func inspect(archiveName: String, length: Int, policy: ZipSecurityPolicy, read: ReadRange) throws -> ZipInspectionReport {
        guard length >= 22 else { return invalidReport(archiveName, reason: "archive_too_small") }
        let tailOffset = max(0, length - 65_557)
        let tail = try read(tailOffset, length - tailOffset)
        guard let eocd = findEOCD(in: tail) else { return invalidReport(archiveName, reason: "eocd_not_found") }
        let diskNumber = readUInt16(tail, at: eocd + 4)
        let cdDisk = readUInt16(tail, at: eocd + 6)
        let entryCount = Int(readUInt16(tail, at: eocd + 10))
        let cdSize = Int(readUInt32(tail, at: eocd + 12))
        let cdOffset = Int(readUInt32(tail, at: eocd + 16))
        guard diskNumber == 0, cdDisk == 0,
              cdOffset + cdSize <= tailOffset + eocd else {
            return invalidReport(archiveName, reason: "invalid_central_directory_bounds")
        }

        var violations: [ZipSecurityViolation] = []
        if entryCount > policy.maxEntries {
            violations.append(.entryCountExceeded(count: entryCount, limit: policy.maxEntries))
        }

        var entries: [ZipEntryDescriptor] = []
        var totalCompressed: UInt64 = 0
        var totalUncompressed: UInt64 = 0
        var cursor = cdOffset
        let cdEnd = cdOffset + cdSize
        var parsedCount = 0

        while cursor < cdEnd && parsedCount < max(0, min(Int(UInt16.max), policy.maxEntries) + 1) {
            try Task.checkCancellation()
            guard cursor + 46 <= cdEnd else {
                violations.append(.corruptArchive("bad_central_directory_header"))
                break
            }
            let header = try read(cursor, 46)
            guard readUInt32(header, at: 0) == 0x0201_4B50 else {
                violations.append(.corruptArchive("bad_central_directory_header"))
                break
            }
            let flags = readUInt16(header, at: 8)
            let method = readUInt16(header, at: 10)
            let crc = readUInt32(header, at: 16)
            let compressed = UInt64(readUInt32(header, at: 20))
            let uncompressed = UInt64(readUInt32(header, at: 24))
            let nameLen = Int(readUInt16(header, at: 28))
            let extraLen = Int(readUInt16(header, at: 30))
            let commentLen = Int(readUInt16(header, at: 32))
            let externalAttrs = readUInt32(header, at: 38)
            let localOffset = UInt64(readUInt32(header, at: 42))

            let recordEnd = cursor + 46 + nameLen + extraLen + commentLen
            guard recordEnd <= cdEnd else {
                violations.append(.corruptArchive("central_directory_truncated"))
                break
            }

            let nameData = try read(cursor + 46, nameLen)
            let rawName = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? "<invalid-name>"

            if Self.hasPathTraversal(rawName) {
                violations.append(.pathTraversal(entryName: rawName))
            }

            let unixMode = (externalAttrs >> 16) & 0o170000
            if unixMode == 0o120000 {
                violations.append(.symbolicLink(entryName: rawName))
            }

            if (flags & 0x0001) != 0 {
                violations.append(.encryptedArchiveUnsupported(entryName: rawName))
            }

            if method != 0 && method != 8 {
                violations.append(.unsupportedCompressionMethod(entryName: rawName, method: method))
            }

            if uncompressed > policy.maxSingleEntryBytes {
                violations.append(.uncompressedBudgetExceeded(bytes: uncompressed, limit: policy.maxSingleEntryBytes))
            }

            if uncompressed >= policy.minBytesForRatioCheck {
                let ratio = Double(uncompressed) / Double(max(1, compressed))
                if ratio > policy.maxCompressionRatio {
                    violations.append(.suspiciousCompressionRatio(entryName: rawName, ratio: ratio))
                }
            }

            totalCompressed &+= compressed
            totalUncompressed &+= uncompressed
            if totalUncompressed > policy.maxTotalUncompressedBytes {
                violations.append(.uncompressedBudgetExceeded(bytes: totalUncompressed, limit: policy.maxTotalUncompressedBytes))
            }

            let isDir = rawName.hasSuffix("/") || ((unixMode == 0o040000) && uncompressed == 0)
            entries.append(
                ZipEntryDescriptor(
                    path: rawName,
                    isDirectory: isDir,
                    compressedBytes: compressed,
                    uncompressedBytes: uncompressed,
                    crc32: crc,
                    compressionMethod: method,
                    localHeaderOffset: localOffset
                )
            )
            cursor = recordEnd
            parsedCount += 1
        }

        if parsedCount != entryCount && violations.isEmpty {
            violations.append(.corruptArchive("entry_count_mismatch"))
        }

        return ZipInspectionReport(
            archiveName: archiveName,
            entries: entries,
            totalCompressedBytes: totalCompressed,
            totalUncompressedBytes: totalUncompressed,
            violations: violations
        )
    }

    private func invalidReport(_ name: String, reason: String) -> ZipInspectionReport {
        ZipInspectionReport(
            archiveName: name, entries: [], totalCompressedBytes: 0, totalUncompressedBytes: 0,
            violations: [.corruptArchive(reason)]
        )
    }

    public func openCheckedArchive(
        fileURL: URL, expected: ZipInspectionReport?, policy: ZipSecurityPolicy = .init()
    ) throws -> (file: ArchiveFile, report: ZipInspectionReport) {
        let file = try ArchiveFile(url: fileURL)
        let report = try inspect(archiveName: file.name, length: file.length, policy: policy, read: file.read)
        guard report.isSafe else { throw SafeZipError.securityViolation(report.violations) }
        if let expected, expected != report {
            throw SafeZipError.invalidArchive("archive_changed_since_inspection")
        }
        return (file, report)
    }

    public func extractEntryData(
        from archiveData: Data,
        entry: ZipEntryDescriptor,
        policy: ZipSecurityPolicy = .init()
    ) throws -> Data {
        try extractEntryData(length: archiveData.count, entry: entry, policy: policy) { offset, count in
            let start = archiveData.startIndex + offset
            return Data(archiveData[start..<(start + count)])
        }
    }

    public func extractEntryData(from file: ArchiveFile, entry: ZipEntryDescriptor, policy: ZipSecurityPolicy = .init()) throws -> Data {
        try extractEntryData(length: file.length, entry: entry, policy: policy, read: file.read)
    }

    private func extractEntryData(length: Int, entry: ZipEntryDescriptor, policy: ZipSecurityPolicy, read: ReadRange) throws -> Data {
        try Task.checkCancellation()
        guard !Self.hasPathTraversal(entry.path) else {
            throw SafeZipError.securityViolation([.pathTraversal(entryName: entry.path)])
        }
        guard entry.uncompressedBytes <= policy.maxSingleEntryBytes else {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: entry.uncompressedBytes, limit: policy.maxSingleEntryBytes)])
        }

        guard let localOffset = Int(exactly: entry.localHeaderOffset), length >= 30, localOffset <= length - 30 else {
            throw SafeZipError.invalidArchive("invalid_local_header")
        }
        let header = try read(localOffset, 30)
        guard readUInt32(header, at: 0) == 0x0403_4B50 else {
            throw SafeZipError.invalidArchive("invalid_local_header")
        }

        let nameLen = Int(readUInt16(header, at: 26))
        let extraLen = Int(readUInt16(header, at: 28))
        guard nameLen + extraLen <= length - localOffset - 30,
              let compressedCount = Int(exactly: entry.compressedBytes) else {
            throw SafeZipError.invalidArchive("entry_payload_out_of_bounds")
        }
        let payloadStart = localOffset + 30 + nameLen + extraLen
        guard compressedCount <= length - payloadStart else {
            throw SafeZipError.invalidArchive("entry_payload_out_of_bounds")
        }

        let output: Data
        switch entry.compressionMethod {
        case 0:
            guard entry.compressedBytes == entry.uncompressedBytes else {
                throw SafeZipError.invalidArchive("stored_entry_size_mismatch")
            }
            output = try read(payloadStart, compressedCount)
        case 8:
            let cap = min(entry.uncompressedBytes, policy.maxSingleEntryBytes)
            output = try Self.inflateRawDeflate(inputCount: compressedCount, maxOutputBytes: cap) { offset, count in
                try read(payloadStart + offset, count)
            }
        default:
            throw SafeZipError.securityViolation([.unsupportedCompressionMethod(entryName: entry.path, method: entry.compressionMethod)])
        }

        guard UInt64(output.count) <= policy.maxSingleEntryBytes,
              UInt64(output.count) == entry.uncompressedBytes else {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: UInt64(output.count), limit: entry.uncompressedBytes)])
        }

        let actualCRC = try Self.computeCRC32(output)
        guard actualCRC == entry.crc32 else {
            throw SafeZipError.securityViolation([.crcMismatch(entryName: entry.path)])
        }

        return output
    }

    @discardableResult
    public func extractSafeArchive(
        fileURL: URL,
        destinationRoot: URL,
        selectedEntryIDs: Set<String>? = nil,
        policy: ZipSecurityPolicy = .init()
    ) throws -> [URL] {
        try extractSafeArchive(fileURL: fileURL, destinationRoot: destinationRoot,
                               selectedEntryIDs: selectedEntryIDs, expected: nil, policy: policy)
    }

    public func extractSafeArchive(
        fileURL: URL,
        destinationRoot: URL,
        selectedEntryIDs: Set<String>?,
        expected: ZipInspectionReport?,
        policy: ZipSecurityPolicy = .init()
    ) throws -> [URL] {
        let (file, report) = try openCheckedArchive(fileURL: fileURL, expected: expected, policy: policy)
        let entries = report.entries.filter { selectedEntryIDs?.contains($0.id) ?? true }
        guard !entries.isEmpty else { return [] }
        let fm = FileManager.default
        try fm.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
        let baseName = fileURL.deletingPathExtension().lastPathComponent
        let sanitizedStem = baseName.isEmpty ? "Archive" : baseName
        var writtenPaths: [String] = []
        let outputFolder = try NonOverwritingExport.publish(
            in: destinationRoot, stem: sanitizedStem, fileExtension: "", suffixSeparator: "-"
        ) { stagedFolder in
            try fm.createDirectory(at: stagedFolder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let rootPath = stagedFolder.standardizedFileURL.path
            for entry in entries {
                try Task.checkCancellation()
                let targetURL = stagedFolder.appendingPathComponent(entry.path).standardizedFileURL
                guard targetURL.path.hasPrefix(rootPath + "/") else {
                    throw SafeZipError.securityViolation([.pathTraversal(entryName: entry.path)])
                }
                if entry.isDirectory {
                    try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
                } else {
                    try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    // Stream directly to disk in bounded 64 KB chunks with O_CREAT|O_EXCL no-overwrite enforcement (`P2-17`).
                    try extractEntryToFile(from: file, entry: entry, destinationURL: targetURL, policy: policy)
                    writtenPaths.append(entry.path)
                }
            }
        }
        return writtenPaths.map { outputFolder.appendingPathComponent($0).standardizedFileURL }
    }

    public func createArchive(entries: [ArchiveInputEntry]) throws -> Data {
        try createArchive(entries: entries, policy: .init())
    }

    func createArchive(entries: [ArchiveInputEntry], policy: ZipSecurityPolicy) throws -> Data {
        try Task.checkCancellation()
        guard let entryCount = UInt16(exactly: entries.count) else {
            throw SafeZipError.invalidArchive("zip32_entry_count_exceeded")
        }
        var budget = ZipInputBudget(policy: policy)
        try budget.checkEntryCount(entries.count)
        for entry in entries {
            try budget.add(UInt64(entry.data.count))
        }
        var archive = Data()
        var centralDirectory = Data()
        var seenPaths: Set<String> = []

        for rawEntry in entries {
            try Task.checkCancellation()
            let safePath = deduplicatedSafeRelativePath(rawEntry.relativePath, seen: &seenPaths)
            let nameData = Data(safePath.utf8)
            guard let nameLength = UInt16(exactly: nameData.count),
                  let inputSize = UInt32(exactly: rawEntry.data.count),
                  let localOffset = UInt32(exactly: archive.count) else {
                throw SafeZipError.invalidArchive("zip32_entry_size_exceeded")
            }
            let crc = try Self.computeCRC32(rawEntry.data)
            let compressed = try Self.deflateRaw(rawEntry.data)
            let useStored = compressed.count >= rawEntry.data.count
            let method: UInt16 = useStored ? 0 : 8
            let payload = useStored ? rawEntry.data : compressed
            guard let payloadSize = UInt32(exactly: payload.count),
                  UInt32(exactly: archive.count + 30 + nameData.count + payload.count) != nil,
                  UInt32(exactly: centralDirectory.count + 46 + nameData.count) != nil else {
                throw SafeZipError.invalidArchive("zip32_archive_size_exceeded")
            }
            // Local file header (30 bytes + name)
            appendUInt32(&archive, 0x0403_4B50)
            appendUInt16(&archive, 20)     // version needed: 2.0
            appendUInt16(&archive, 0x0800) // UTF-8 filename flag
            appendUInt16(&archive, method)
            appendUInt16(&archive, 0)      // mod time
            appendUInt16(&archive, 0x5421) // mod date
            appendUInt32(&archive, crc)
            appendUInt32(&archive, payloadSize)
            appendUInt32(&archive, inputSize)
            appendUInt16(&archive, nameLength)
            appendUInt16(&archive, 0)      // extra len
            archive.append(nameData)
            archive.append(payload)

            // Central directory header (46 bytes + name)
            appendUInt32(&centralDirectory, 0x0201_4B50)
            appendUInt16(&centralDirectory, 0x031E) // UNIX + 3.0
            appendUInt16(&centralDirectory, 20)
            appendUInt16(&centralDirectory, 0x0800) // UTF-8
            appendUInt16(&centralDirectory, method)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0x5421)
            appendUInt32(&centralDirectory, crc)
            appendUInt32(&centralDirectory, payloadSize)
            appendUInt32(&centralDirectory, inputSize)
            appendUInt16(&centralDirectory, nameLength)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt32(&centralDirectory, UInt32(0o100644) << 16)
            appendUInt32(&centralDirectory, localOffset)
            centralDirectory.append(nameData)

        }

        try Task.checkCancellation()
        guard let cdOffset = UInt32(exactly: archive.count),
              let cdSize = UInt32(exactly: centralDirectory.count) else {
            throw SafeZipError.invalidArchive("zip32_archive_size_exceeded")
        }
        archive.append(centralDirectory)

        // End of central directory (22 bytes)
        appendUInt32(&archive, 0x0605_4B50)
        appendUInt16(&archive, 0)
        appendUInt16(&archive, 0)
        appendUInt16(&archive, entryCount)
        appendUInt16(&archive, entryCount)
        appendUInt32(&archive, cdSize)
        appendUInt32(&archive, cdOffset)
        appendUInt16(&archive, 0)
        return archive
    }

    // MARK: - Path & Binary Helpers

    public static func hasPathTraversal(_ path: String) -> Bool {
        if path.isEmpty || path.contains("\0") || path.contains("\\") { return true }
        if path.hasPrefix("/") || path.hasPrefix("~") { return true }
        let scalars = Array(path.unicodeScalars)
        if scalars.count >= 2 && scalars[1] == ":" { return true }
        if scalars.contains(where: { $0.value < 0x20 }) { return true }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.contains("..")
    }

    private func deduplicatedSafeRelativePath(_ raw: String, seen: inout Set<String>) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\", with: "/")
        let components = trimmed
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        let base = components.isEmpty ? "item.bin" : components.joined(separator: "/")
        if !seen.contains(base) {
            seen.insert(base)
            return base
        }
        let url = URL(fileURLWithPath: base)
        let dir = (base as NSString).deletingLastPathComponent
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        var idx = 2
        while true {
            let filename = ext.isEmpty ? "\(stem)-\(idx)" : "\(stem)-\(idx).\(ext)"
            let candidate = dir.isEmpty ? filename : "\(dir)/\(filename)"
            if !seen.contains(candidate) {
                seen.insert(candidate)
                return candidate
            }
            idx += 1
        }
    }

    private func findEOCD(in data: Data) -> Int? {
        let minOffset = max(0, data.count - 65_557)
        var i = data.count - 22
        while i >= minOffset {
            if readUInt32(data, at: i) == 0x0605_4B50 {
                let commentLen = Int(readUInt16(data, at: i + 20))
                if i + 22 + commentLen == data.count {
                    return i
                }
            }
            i -= 1
        }
        return nil
    }

    private func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private func appendUInt16(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private func appendUInt32(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    private static func computeCRC32(_ data: Data) throws -> UInt32 {
        try data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            var result: uLong = 0
            var offset = 0
            while offset < raw.count {
                try Task.checkCancellation()
                let count = min(64 * 1024, raw.count - offset)
                result = zlib.crc32(result, base.advanced(by: offset), uInt(count))
                offset += count
            }
            return UInt32(truncatingIfNeeded: result)
        }
    }

    private static func deflateRaw(_ input: Data) throws -> Data {
        if input.isEmpty { return Data() }
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            -MAX_WBITS,
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw SafeZipError.compressionFailed(initStatus)
        }
        defer { deflateEnd(&stream) }

        var output = Data()
        let chunkSize = 64 * 1024
        var scratch = [UInt8](repeating: 0, count: chunkSize)

        let result: Int32 = try input.withUnsafeBytes { rawInput in
            guard let inPtr = rawInput.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }

            var status = Z_OK
            var offset = 0
            repeat {
                try Task.checkCancellation()
                if stream.avail_in == 0 && offset < rawInput.count {
                    let count = min(chunkSize, rawInput.count - offset)
                    stream.next_in = UnsafeMutablePointer(mutating: inPtr.advanced(by: offset))
                    stream.avail_in = uInt(count)
                    offset += count
                }
                let flush = offset == rawInput.count ? Z_FINISH : Z_NO_FLUSH
                let produced = scratch.withUnsafeMutableBytes { rawOut -> Int in
                    stream.next_out = rawOut.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = deflate(&stream, flush)
                    return chunkSize - Int(stream.avail_out)
                }
                if produced > 0 {
                    output.append(scratch, count: produced)
                }
            } while status == Z_OK
            return status
        }

        guard result == Z_STREAM_END else {
            throw SafeZipError.compressionFailed(result)
        }
        return output
    }

    private func extractEntryToFile(
        from file: ArchiveFile,
        entry: ZipEntryDescriptor,
        destinationURL: URL,
        policy: ZipSecurityPolicy
    ) throws {
        try Task.checkCancellation()
        guard !Self.hasPathTraversal(entry.path) else {
            throw SafeZipError.securityViolation([.pathTraversal(entryName: entry.path)])
        }
        guard entry.uncompressedBytes <= policy.maxSingleEntryBytes else {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: entry.uncompressedBytes, limit: policy.maxSingleEntryBytes)])
        }

        let length = file.length
        guard let localOffset = Int(exactly: entry.localHeaderOffset), length >= 30, localOffset <= length - 30 else {
            throw SafeZipError.invalidArchive("invalid_local_header")
        }
        let header = try file.read(offset: localOffset, count: 30)
        guard readUInt32(header, at: 0) == 0x0403_4B50 else {
            throw SafeZipError.invalidArchive("invalid_local_header")
        }
        let nameLen = Int(readUInt16(header, at: 26))
        let extraLen = Int(readUInt16(header, at: 28))
        guard nameLen + extraLen <= length - localOffset - 30,
              let compressedCount = Int(exactly: entry.compressedBytes) else {
            throw SafeZipError.invalidArchive("entry_payload_out_of_bounds")
        }
        let payloadStart = localOffset + 30 + nameLen + extraLen
        guard compressedCount <= length - payloadStart else {
            throw SafeZipError.invalidArchive("entry_payload_out_of_bounds")
        }

        let fd = Darwin.open(destinationURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var succeeded = false
        defer {
            _ = Darwin.close(fd)
            if !succeeded {
                try? FileManager.default.removeItem(at: destinationURL)
            }
        }

        var writtenBytes: UInt64 = 0
        var runningCRC: uLong = 0
        let maxBytes = min(entry.uncompressedBytes, policy.maxSingleEntryBytes)

        let writeChunk: (UnsafePointer<UInt8>, Int) throws -> Void = { ptr, count in
            guard count > 0 else { return }
            let nextTotal = writtenBytes + UInt64(count)
            guard nextTotal <= maxBytes else {
                throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: nextTotal, limit: maxBytes)])
            }
            runningCRC = zlib.crc32(runningCRC, ptr, uInt(count))
            var sent = 0
            while sent < count {
                let n = Darwin.write(fd, ptr.advanced(by: sent), count - sent)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                sent += n
            }
            writtenBytes = nextTotal
        }

        switch entry.compressionMethod {
        case 0:
            guard entry.compressedBytes == entry.uncompressedBytes else {
                throw SafeZipError.invalidArchive("stored_entry_size_mismatch")
            }
            let chunkSize = 64 * 1024
            var offset = 0
            while offset < compressedCount {
                try Task.checkCancellation()
                let count = min(chunkSize, compressedCount - offset)
                let chunk = try file.read(offset: payloadStart + offset, count: count)
                try chunk.withUnsafeBytes { raw in
                    guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                    try writeChunk(base, raw.count)
                }
                offset += count
            }
        case 8:
            try Self.inflateRawDeflateStreaming(
                inputCount: compressedCount,
                maxOutputBytes: maxBytes,
                read: { offset, count in try file.read(offset: payloadStart + offset, count: count) },
                sink: writeChunk
            )
        default:
            throw SafeZipError.securityViolation([.unsupportedCompressionMethod(entryName: entry.path, method: entry.compressionMethod)])
        }

        guard writtenBytes <= policy.maxSingleEntryBytes, writtenBytes == entry.uncompressedBytes else {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: writtenBytes, limit: entry.uncompressedBytes)])
        }
        guard UInt32(truncatingIfNeeded: runningCRC) == entry.crc32 else {
            throw SafeZipError.securityViolation([.crcMismatch(entryName: entry.path)])
        }
        succeeded = true
    }

    private static func inflateRawDeflateStreaming(
        inputCount: Int,
        maxOutputBytes: UInt64,
        read: ReadRange,
        sink: (UnsafePointer<UInt8>, Int) throws -> Void
    ) throws {
        if inputCount == 0 && maxOutputBytes == 0 { return }
        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            -MAX_WBITS,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw SafeZipError.decompressionFailed(initStatus)
        }
        defer { inflateEnd(&stream) }

        let chunkSize = 64 * 1024
        var scratch = [UInt8](repeating: 0, count: chunkSize)
        var offset = 0
        while offset < inputCount {
            try Task.checkCancellation()
            let count = min(chunkSize, inputCount - offset)
            let input = try read(offset, count)
            offset += count

            let status: Int32 = try input.withUnsafeBytes { rawInput in
                guard let inPtr = rawInput.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
                stream.next_in = UnsafeMutablePointer(mutating: inPtr)
                stream.avail_in = uInt(rawInput.count)
                var status = Z_OK
                repeat {
                    try Task.checkCancellation()
                    let produced = scratch.withUnsafeMutableBytes { rawOut -> Int in
                        stream.next_out = rawOut.bindMemory(to: Bytef.self).baseAddress
                        stream.avail_out = uInt(chunkSize)
                        status = inflate(&stream, Z_NO_FLUSH)
                        return chunkSize - Int(stream.avail_out)
                    }
                    if produced > 0 {
                        try scratch.withUnsafeBufferPointer { buf in
                            guard let base = buf.baseAddress else { return }
                            try sink(base, produced)
                        }
                    }
                    if status == Z_BUF_ERROR && stream.avail_in == 0 { return Z_OK }
                    if status != Z_OK { return status }
                } while stream.avail_in > 0 || stream.avail_out == 0
                return status
            }

            if status == Z_STREAM_END { return }
            guard status == Z_OK else { throw SafeZipError.decompressionFailed(status) }
        }
        throw SafeZipError.decompressionFailed(Z_BUF_ERROR)
    }

    private static func inflateRawDeflate(inputCount: Int, maxOutputBytes: UInt64, read: ReadRange) throws -> Data {
        if inputCount == 0 && maxOutputBytes == 0 { return Data() }
        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            -MAX_WBITS,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw SafeZipError.decompressionFailed(initStatus)
        }
        defer { inflateEnd(&stream) }

        var output = Data()
        let chunkSize = 64 * 1024
        var scratch = [UInt8](repeating: 0, count: chunkSize)
        var offset = 0
        while offset < inputCount {
            try Task.checkCancellation()
            let count = min(chunkSize, inputCount - offset)
            let input = try read(offset, count)
            offset += count

            let status: Int32 = try input.withUnsafeBytes { rawInput in
                guard let inPtr = rawInput.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
                stream.next_in = UnsafeMutablePointer(mutating: inPtr)
                stream.avail_in = uInt(rawInput.count)
                var status = Z_OK
                repeat {
                    try Task.checkCancellation()
                    let produced = scratch.withUnsafeMutableBytes { rawOut -> Int in
                        stream.next_out = rawOut.bindMemory(to: Bytef.self).baseAddress
                        stream.avail_out = uInt(chunkSize)
                        status = inflate(&stream, Z_NO_FLUSH)
                        return chunkSize - Int(stream.avail_out)
                    }
                    let total = UInt64(output.count) + UInt64(produced)
                    guard total <= maxOutputBytes else {
                        throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: total, limit: maxOutputBytes)])
                    }
                    output.append(scratch, count: produced)
                    if status == Z_BUF_ERROR && stream.avail_in == 0 { return Z_OK }
                    if status != Z_OK { return status }
                } while stream.avail_in > 0 || stream.avail_out == 0
                return status
            }

            if status == Z_STREAM_END { return output }
            guard status == Z_OK else { throw SafeZipError.decompressionFailed(status) }
        }
        throw SafeZipError.decompressionFailed(Z_BUF_ERROR)
    }
}
