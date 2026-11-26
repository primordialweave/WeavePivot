import Foundation
import zlib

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
    public init() {}

    public func inspect(fileURL: URL, policy: ZipSecurityPolicy = .init()) throws -> ZipInspectionReport {
        let data = try Data(contentsOf: fileURL)
        return inspect(data: data, archiveName: fileURL.lastPathComponent, policy: policy)
    }

    public func inspect(data: Data, archiveName: String, policy: ZipSecurityPolicy = .init()) -> ZipInspectionReport {
        guard data.count >= 22 else {
            return ZipInspectionReport(
                archiveName: archiveName,
                entries: [],
                totalCompressedBytes: 0,
                totalUncompressedBytes: 0,
                violations: [.corruptArchive("archive_too_small")]
            )
        }

        guard let eocdOffset = findEOCD(in: data) else {
            return ZipInspectionReport(
                archiveName: archiveName,
                entries: [],
                totalCompressedBytes: 0,
                totalUncompressedBytes: 0,
                violations: [.corruptArchive("eocd_not_found")]
            )
        }

        let diskNumber = readUInt16(data, at: eocdOffset + 4)
        let cdDisk = readUInt16(data, at: eocdOffset + 6)
        let entryCount = Int(readUInt16(data, at: eocdOffset + 10))
        let cdSize = Int(readUInt32(data, at: eocdOffset + 12))
        let cdOffset = Int(readUInt32(data, at: eocdOffset + 16))

        guard diskNumber == 0, cdDisk == 0,
              cdOffset >= 0, cdSize >= 0,
              cdOffset + cdSize <= eocdOffset else {
            return ZipInspectionReport(
                archiveName: archiveName,
                entries: [],
                totalCompressedBytes: 0,
                totalUncompressedBytes: 0,
                violations: [.corruptArchive("invalid_central_directory_bounds")]
            )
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

        while cursor < cdEnd && parsedCount < policy.maxEntries + 1 {
            guard cursor + 46 <= cdEnd, readUInt32(data, at: cursor) == 0x0201_4B50 else {
                violations.append(.corruptArchive("bad_central_directory_header"))
                break
            }

            let flags = readUInt16(data, at: cursor + 8)
            let method = readUInt16(data, at: cursor + 10)
            let crc = readUInt32(data, at: cursor + 16)
            let compressed = UInt64(readUInt32(data, at: cursor + 20))
            let uncompressed = UInt64(readUInt32(data, at: cursor + 24))
            let nameLen = Int(readUInt16(data, at: cursor + 28))
            let extraLen = Int(readUInt16(data, at: cursor + 30))
            let commentLen = Int(readUInt16(data, at: cursor + 32))
            let externalAttrs = readUInt32(data, at: cursor + 38)
            let localOffset = UInt64(readUInt32(data, at: cursor + 42))

            let recordEnd = cursor + 46 + nameLen + extraLen + commentLen
            guard recordEnd <= cdEnd else {
                violations.append(.corruptArchive("central_directory_truncated"))
                break
            }

            let nameData = data.subdata(in: (cursor + 46)..<(cursor + 46 + nameLen))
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

    public func extractEntryData(
        from archiveData: Data,
        entry: ZipEntryDescriptor,
        policy: ZipSecurityPolicy = .init()
    ) throws -> Data {
        guard !Self.hasPathTraversal(entry.path) else {
            throw SafeZipError.securityViolation([.pathTraversal(entryName: entry.path)])
        }
        guard entry.uncompressedBytes <= policy.maxSingleEntryBytes else {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: entry.uncompressedBytes, limit: policy.maxSingleEntryBytes)])
        }

        let localOffset = Int(entry.localHeaderOffset)
        guard localOffset >= 0,
              localOffset + 30 <= archiveData.count,
              readUInt32(archiveData, at: localOffset) == 0x0403_4B50 else {
            throw SafeZipError.invalidArchive("invalid_local_header")
        }

        let nameLen = Int(readUInt16(archiveData, at: localOffset + 26))
        let extraLen = Int(readUInt16(archiveData, at: localOffset + 28))
        let payloadStart = localOffset + 30 + nameLen + extraLen
        let compressedCount = Int(entry.compressedBytes)
        guard compressedCount >= 0, payloadStart + compressedCount <= archiveData.count else {
            throw SafeZipError.invalidArchive("entry_payload_out_of_bounds")
        }

        let compressedPayload = archiveData.subdata(in: payloadStart..<(payloadStart + compressedCount))
        let output: Data
        switch entry.compressionMethod {
        case 0:
            output = compressedPayload
        case 8:
            let cap = min(entry.uncompressedBytes, policy.maxSingleEntryBytes)
            output = try Self.inflateRawDeflate(compressedPayload, maxOutputBytes: cap)
        default:
            throw SafeZipError.securityViolation([.unsupportedCompressionMethod(entryName: entry.path, method: entry.compressionMethod)])
        }

        guard UInt64(output.count) <= policy.maxSingleEntryBytes,
              UInt64(output.count) == entry.uncompressedBytes else {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: UInt64(output.count), limit: entry.uncompressedBytes)])
        }

        let actualCRC = Self.computeCRC32(output)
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
        let archiveData = try Data(contentsOf: fileURL)
        let report = inspect(data: archiveData, archiveName: fileURL.lastPathComponent, policy: policy)
        guard report.isSafe else {
            throw SafeZipError.securityViolation(report.violations)
        }

        let fm = FileManager.default
        let baseName = fileURL.deletingPathExtension().lastPathComponent
        let sanitizedStem = baseName.isEmpty ? "Archive" : baseName
        let outputFolder = uniqueSubfolder(named: sanitizedStem, in: destinationRoot)
        try fm.createDirectory(at: outputFolder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let canonicalRoot = outputFolder.standardizedFileURL.path

        var writtenURLs: [URL] = []
        for entry in report.entries {
            if let selectedEntryIDs, !selectedEntryIDs.contains(entry.id) {
                continue
            }
            let targetURL = outputFolder.appendingPathComponent(entry.path).standardizedFileURL
            guard targetURL.path == canonicalRoot || targetURL.path.hasPrefix(canonicalRoot + "/") else {
                throw SafeZipError.securityViolation([.pathTraversal(entryName: entry.path)])
            }
            if entry.isDirectory {
                try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
                continue
            }
            let parent = targetURL.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            let bytes = try extractEntryData(from: archiveData, entry: entry, policy: policy)
            try bytes.write(to: targetURL, options: .atomic)
            writtenURLs.append(targetURL)
        }
        return writtenURLs
    }

    public func createArchive(entries: [ArchiveInputEntry]) throws -> Data {
        var archive = Data()
        var centralDirectory = Data()
        var seenPaths: Set<String> = []
        var entryCount: UInt16 = 0

        for rawEntry in entries {
            let safePath = deduplicatedSafeRelativePath(rawEntry.relativePath, seen: &seenPaths)
            let nameData = Data(safePath.utf8)
            let crc = Self.computeCRC32(rawEntry.data)
            let compressed = try Self.deflateRaw(rawEntry.data)
            let useStored = compressed.count >= rawEntry.data.count
            let method: UInt16 = useStored ? 0 : 8
            let payload = useStored ? rawEntry.data : compressed

            let localOffset = UInt32(archive.count)
            // Local file header (30 bytes + name)
            appendUInt32(&archive, 0x0403_4B50)
            appendUInt16(&archive, 20)     // version needed: 2.0
            appendUInt16(&archive, 0x0800) // UTF-8 filename flag
            appendUInt16(&archive, method)
            appendUInt16(&archive, 0)      // mod time
            appendUInt16(&archive, 0x5421) // mod date
            appendUInt32(&archive, crc)
            appendUInt32(&archive, UInt32(payload.count))
            appendUInt32(&archive, UInt32(rawEntry.data.count))
            appendUInt16(&archive, UInt16(nameData.count))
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
            appendUInt32(&centralDirectory, UInt32(payload.count))
            appendUInt32(&centralDirectory, UInt32(rawEntry.data.count))
            appendUInt16(&centralDirectory, UInt16(nameData.count))
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt32(&centralDirectory, UInt32(0o100644) << 16)
            appendUInt32(&centralDirectory, localOffset)
            centralDirectory.append(nameData)

            entryCount &+= 1
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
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

    private func uniqueSubfolder(named stem: String, in directory: URL) -> URL {
        let fm = FileManager.default
        let candidate = directory.appendingPathComponent(stem, isDirectory: true)
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        var idx = 2
        while true {
            let next = directory.appendingPathComponent("\(stem)-\(idx)", isDirectory: true)
            if !fm.fileExists(atPath: next.path) {
                return next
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

    private static func computeCRC32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: Bytef.self).baseAddress else { return 0 }
            let result = zlib.crc32(0, base, uInt(raw.count))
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

        let result: Int32 = input.withUnsafeBytes { rawInput in
            guard let inPtr = rawInput.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
            stream.next_in = UnsafeMutablePointer(mutating: inPtr)
            stream.avail_in = uInt(rawInput.count)

            var status = Z_OK
            repeat {
                let produced = scratch.withUnsafeMutableBytes { rawOut -> Int in
                    stream.next_out = rawOut.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = deflate(&stream, Z_FINISH)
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

    private static func inflateRawDeflate(_ input: Data, maxOutputBytes: UInt64) throws -> Data {
        if input.isEmpty && maxOutputBytes == 0 { return Data() }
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
        var budgetExceeded = false

        let finalStatus: Int32 = input.withUnsafeBytes { rawInput in
            guard let inPtr = rawInput.bindMemory(to: Bytef.self).baseAddress else { return Z_DATA_ERROR }
            stream.next_in = UnsafeMutablePointer(mutating: inPtr)
            stream.avail_in = uInt(rawInput.count)

            var status = Z_OK
            while true {
                let produced = scratch.withUnsafeMutableBytes { rawOut -> Int in
                    stream.next_out = rawOut.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return chunkSize - Int(stream.avail_out)
                }
                if produced > 0 {
                    if UInt64(output.count + produced) > maxOutputBytes {
                        budgetExceeded = true
                        return Z_BUF_ERROR
                    }
                    output.append(scratch, count: produced)
                }
                if status == Z_STREAM_END { break }
                if status != Z_OK { return status }
                if stream.avail_in == 0 && produced == 0 { return Z_BUF_ERROR }
            }
            return status
        }

        if budgetExceeded {
            throw SafeZipError.securityViolation([.uncompressedBudgetExceeded(bytes: maxOutputBytes + 1, limit: maxOutputBytes)])
        }
        guard finalStatus == Z_STREAM_END else {
            throw SafeZipError.decompressionFailed(finalStatus)
        }
        return output
    }
}
