import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Security
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - TBX-P2-03: Streaming File/Text Checksums & Cryptographic Random Generator

public enum ToolboxHashAlgorithm: String, CaseIterable, Codable, Sendable, Identifiable {
    case sha256 = "SHA-256"
    case sha512 = "SHA-512"
    case sha384 = "SHA-384"
    case sha1 = "SHA-1"
    case md5 = "MD5"

    public var id: String { rawValue }
}

public struct ToolboxHashDigestSet: Equatable, Sendable {
    public let sourceLabel: String
    public let byteCount: Int64
    public let sha256: String
    public let sha512: String
    public let sha384: String
    public let sha1: String
    public let md5: String

    public func value(for algorithm: ToolboxHashAlgorithm) -> String {
        switch algorithm {
        case .sha256: sha256
        case .sha512: sha512
        case .sha384: sha384
        case .sha1: sha1
        case .md5: md5
        }
    }
}

public enum ToolboxRandomMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case uuidV4
    case uuidV7
    case password
    case hexToken
    case base64URLToken

    public var id: String { rawValue }
}

public struct ToolboxPasswordOptions: Equatable, Sendable {
    public var length: Int
    public var includeUppercase: Bool
    public var includeLowercase: Bool
    public var includeDigits: Bool
    public var includeSymbols: Bool
    public var excludeAmbiguous: Bool

    public init(
        length: Int = 20,
        includeUppercase: Bool = true,
        includeLowercase: Bool = true,
        includeDigits: Bool = true,
        includeSymbols: Bool = true,
        excludeAmbiguous: Bool = true
    ) {
        self.length = length
        self.includeUppercase = includeUppercase
        self.includeLowercase = includeLowercase
        self.includeDigits = includeDigits
        self.includeSymbols = includeSymbols
        self.excludeAmbiguous = excludeAmbiguous
    }
}

public enum ToolboxHashAndRandomService {
    public static func looksLikeHexChecksum(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard [32, 40, 64, 96, 128].contains(trimmed.count) else { return false }
        return trimmed.allSatisfy { $0.isHexDigit }
    }

    public static func hash(data: Data, sourceLabel: String = "Text") -> ToolboxHashDigestSet {
        ToolboxHashDigestSet(
            sourceLabel: sourceLabel,
            byteCount: Int64(data.count),
            sha256: hexString(SHA256.hash(data: data)),
            sha512: hexString(SHA512.hash(data: data)),
            sha384: hexString(SHA384.hash(data: data)),
            sha1: hexString(Insecure.SHA1.hash(data: data)),
            md5: hexString(Insecure.MD5.hash(data: data))
        )
    }

    /// Streams a file in 1 MB chunks so multi-GB archives use constant memory.
    public static func hash(fileURL: URL) throws -> ToolboxHashDigestSet {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var h256 = SHA256()
        var h512 = SHA512()
        var h384 = SHA384()
        var h1 = Insecure.SHA1()
        var hMD5 = Insecure.MD5()
        var totalBytes: Int64 = 0

        let chunkSize = 1_048_576
        while true {
            let chunk = try handle.read(upToCount: chunkSize)
            guard let chunk, !chunk.isEmpty else { break }
            totalBytes += Int64(chunk.count)
            h256.update(data: chunk)
            h512.update(data: chunk)
            h384.update(data: chunk)
            h1.update(data: chunk)
            hMD5.update(data: chunk)
        }

        return ToolboxHashDigestSet(
            sourceLabel: fileURL.lastPathComponent,
            byteCount: totalBytes,
            sha256: hexString(h256.finalize()),
            sha512: hexString(h512.finalize()),
            sha384: hexString(h384.finalize()),
            sha1: hexString(h1.finalize()),
            md5: hexString(hMD5.finalize())
        )
    }

    public static func match(
        expected rawExpected: String,
        against digests: ToolboxHashDigestSet
    ) -> ToolboxHashAlgorithm? {
        let cleaned = rawExpected
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !cleaned.isEmpty else { return nil }
        for algo in ToolboxHashAlgorithm.allCases {
            if digests.value(for: algo) == cleaned {
                return algo
            }
        }
        return nil
    }

    // MARK: - Cryptographic Random Generators

    public static func secureRandomBytes(count: Int) -> [UInt8] {
        let safeCount = max(1, count)
        var bytes = [UInt8](repeating: 0, count: safeCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, safeCount, &bytes)
        if status != errSecSuccess {
            for i in 0..<safeCount {
                bytes[i] = UInt8.random(in: 0...255)
            }
        }
        return bytes
    }

    public static func generateUUIDv4() -> String {
        var bytes = secureRandomBytes(count: 16)
        bytes[6] = (bytes[6] & 0x0F) | 0x40 // version 4
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // RFC 4122 / 9562 variant 10xx
        return formatUUID(bytes)
    }

    /// Generates an RFC 9562 time-ordered UUID v7 using a 48-bit Unix millisecond timestamp + CSPRNG bits.
    public static func generateUUIDv7(date: Date = Date()) -> String {
        let unixMs = UInt64(max(0, Int64((date.timeIntervalSince1970 * 1_000.0).rounded(.towardZero))))
        var bytes = secureRandomBytes(count: 16)
        bytes[0] = UInt8((unixMs >> 40) & 0xFF)
        bytes[1] = UInt8((unixMs >> 32) & 0xFF)
        bytes[2] = UInt8((unixMs >> 24) & 0xFF)
        bytes[3] = UInt8((unixMs >> 16) & 0xFF)
        bytes[4] = UInt8((unixMs >> 8) & 0xFF)
        bytes[5] = UInt8(unixMs & 0xFF)
        bytes[6] = (bytes[6] & 0x0F) | 0x70 // version 7
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // variant 10xx
        return formatUUID(bytes)
    }

    public static func generatePassword(options: ToolboxPasswordOptions) -> (value: String, entropyBits: Double) {
        let ambiguous = Set("0O1lI|`'\"")
        let filter: (String) -> [Character] = { chars in
            options.excludeAmbiguous ? chars.filter { !ambiguous.contains($0) } : Array(chars)
        }

        var pools: [[Character]] = []
        if options.includeUppercase { pools.append(filter("ABCDEFGHIJKLMNOPQRSTUVWXYZ")) }
        if options.includeLowercase { pools.append(filter("abcdefghijklmnopqrstuvwxyz")) }
        if options.includeDigits { pools.append(filter("0123456789")) }
        if options.includeSymbols { pools.append(filter("!@#$%^&*()-_=+[]{}?")) }
        if pools.isEmpty {
            pools.append(filter("abcdefghijklmnopqrstuvwxyz0123456789"))
        }

        let combined = pools.flatMap { $0 }
        let targetLen = max(4, min(128, options.length))
        var chars: [Character] = []
        chars.reserveCapacity(targetLen)

        // Ensure at least one character from each enabled class
        for pool in pools where !pool.isEmpty && chars.count < targetLen {
            chars.append(pool[secureUniformIndex(upperBound: pool.count)])
        }
        while chars.count < targetLen {
            chars.append(combined[secureUniformIndex(upperBound: combined.count)])
        }

        // CSPRNG Fisher-Yates shuffle
        if chars.count > 1 {
            for i in stride(from: chars.count - 1, through: 1, by: -1) {
                let j = secureUniformIndex(upperBound: i + 1)
                if i != j { chars.swapAt(i, j) }
            }
        }

        let entropy = Double(targetLen) * log2(Double(max(2, combined.count)))
        return (String(chars), entropy)
    }

    public static func generateToken(byteCount: Int, base64URL: Bool) -> String {
        let clamped = max(8, min(128, byteCount))
        let bytes = secureRandomBytes(count: clamped)
        if base64URL {
            return Data(bytes)
                .base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public static func generateBatch(
        mode: ToolboxRandomMode,
        count: Int,
        passwordOptions: ToolboxPasswordOptions = ToolboxPasswordOptions(),
        tokenByteCount: Int = 32
    ) -> (lines: [String], entropyBits: Double) {
        let safeCount = max(1, min(50, count))
        switch mode {
        case .uuidV4:
            return ((0..<safeCount).map { _ in generateUUIDv4() }, 122.0)
        case .uuidV7:
            return ((0..<safeCount).map { _ in generateUUIDv7() }, 74.0)
        case .password:
            var entropy = 0.0
            let list = (0..<safeCount).map { _ -> String in
                let res = generatePassword(options: passwordOptions)
                entropy = res.entropyBits
                return res.value
            }
            return (list, entropy)
        case .hexToken:
            let bytes = max(8, min(128, tokenByteCount))
            return ((0..<safeCount).map { _ in generateToken(byteCount: bytes, base64URL: false) }, Double(bytes * 8))
        case .base64URLToken:
            let bytes = max(8, min(128, tokenByteCount))
            return ((0..<safeCount).map { _ in generateToken(byteCount: bytes, base64URL: true) }, Double(bytes * 8))
        }
    }

    private static func secureUniformIndex(upperBound: Int) -> Int {
        guard upperBound > 1 else { return 0 }
        let bound = UInt32(upperBound)
        let threshold = UInt32.max - (UInt32.max % bound)
        while true {
            let bytes = secureRandomBytes(count: 4)
            let value = (UInt32(bytes[0]) << 24)
                | (UInt32(bytes[1]) << 16)
                | (UInt32(bytes[2]) << 8)
                | UInt32(bytes[3])
            if value < threshold {
                return Int(value % bound)
            }
        }
    }

    private static func formatUUID(_ b: [UInt8]) -> String {
        String(
            format: "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
            b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
            b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]
        )
    }

    private static func hexString<D: Digest>(_ digest: D) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - TBX-P2-04: Regular Expression Laboratory

public struct ToolboxRegexOptions: Equatable, Sendable {
    public var caseInsensitive: Bool
    public var anchorsMatchLines: Bool
    public var dotMatchesLineSeparators: Bool

    public init(
        caseInsensitive: Bool = false,
        anchorsMatchLines: Bool = true,
        dotMatchesLineSeparators: Bool = false
    ) {
        self.caseInsensitive = caseInsensitive
        self.anchorsMatchLines = anchorsMatchLines
        self.dotMatchesLineSeparators = dotMatchesLineSeparators
    }

    var nsOptions: NSRegularExpression.Options {
        var opts: NSRegularExpression.Options = []
        if caseInsensitive { opts.insert(.caseInsensitive) }
        if anchorsMatchLines { opts.insert(.anchorsMatchLines) }
        if dotMatchesLineSeparators { opts.insert(.dotMatchesLineSeparators) }
        return opts
    }
}

public struct ToolboxRegexCaptureGroup: Identifiable, Equatable, Sendable {
    public let id: Int
    public let index: Int
    public let value: String?
    public let location: Int
    public let length: Int
}

public struct ToolboxRegexMatchItem: Identifiable, Equatable, Sendable {
    public let id: Int
    public let fullMatch: String
    public let location: Int
    public let length: Int
    public let groups: [ToolboxRegexCaptureGroup]
}

public struct ToolboxRegexResult: Equatable, Sendable {
    public let isValid: Bool
    public let errorMessage: String?
    public let totalMatchCount: Int
    public let matches: [ToolboxRegexMatchItem]
    public let replacedText: String

    public init(
        isValid: Bool,
        errorMessage: String? = nil,
        totalMatchCount: Int = 0,
        matches: [ToolboxRegexMatchItem] = [],
        replacedText: String = ""
    ) {
        self.isValid = isValid
        self.errorMessage = errorMessage
        self.totalMatchCount = totalMatchCount
        self.matches = matches
        self.replacedText = replacedText
    }
}

public struct ToolboxRegexPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let labelKey: String
    public let pattern: String
    public let sampleText: String
    public let replacementTemplate: String
}

public enum ToolboxRegexLabService {
    public static let presets: [ToolboxRegexPreset] = [
        ToolboxRegexPreset(
            id: "email",
            labelKey: "toolbox.regex.preset.email",
            pattern: #"([A-Za-z0-9._%+\-]+)@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})"#,
            sampleText: "owner: dev@weavepivot.local, ops: alerts+prod@example.com",
            replacementTemplate: "$1@[REDACTED]"
        ),
        ToolboxRegexPreset(
            id: "ipv4",
            labelKey: "toolbox.regex.preset.ipv4",
            pattern: #"\b((?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b"#,
            sampleText: "gateway 192.168.1.1 -> node 10.0.4.25 (invalid 999.1.1.1)",
            replacementTemplate: "[IP]"
        ),
        ToolboxRegexPreset(
            id: "url",
            labelKey: "toolbox.regex.preset.url",
            pattern: #"https?://([A-Za-z0-9.\-]+)(/[^\s"'<>]*)?"#,
            sampleText: "Docs: https://weavepivot.example/docs/v1 and http://localhost:8080/api",
            replacementTemplate: "host=$1"
        ),
        ToolboxRegexPreset(
            id: "isoDate",
            labelKey: "toolbox.regex.preset.isoDate",
            pattern: #"(\d{4})-(\d{2})-(\d{2})"#,
            sampleText: "release: 2026-12-02, archive: 2025-07-19",
            replacementTemplate: "$1/$2/$3"
        ),
        ToolboxRegexPreset(
            id: "secret",
            labelKey: "toolbox.regex.preset.secret",
            pattern: #"\b(sk-[A-Za-z0-9_\-]{12,}|ghp_[A-Za-z0-9]{16,})\b"#,
            sampleText: "TOKEN=sk-demo_1234567890abcdef KEY=ghp_0123456789abcdef1234",
            replacementTemplate: "[REDACTED_KEY]"
        )
    ]

    public static func evaluate(
        pattern: String,
        text: String,
        replacement: String = "",
        options: ToolboxRegexOptions = ToolboxRegexOptions(),
        maxReturnedMatches: Int = 200
    ) -> ToolboxRegexResult {
        guard !pattern.isEmpty else {
            return ToolboxRegexResult(
                isValid: true,
                errorMessage: nil,
                totalMatchCount: 0,
                matches: [],
                replacedText: text
            )
        }

        if ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(pattern) {
            return ToolboxRegexResult(
                isValid: false,
                errorMessage: "Pattern rejected: potential catastrophic backtracking (ReDoS) risk.",
                totalMatchCount: 0,
                matches: [],
                replacedText: text
            )
        }

        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: pattern, options: options.nsOptions)
        } catch {
            return ToolboxRegexResult(
                isValid: false,
                errorMessage: error.localizedDescription,
                totalMatchCount: 0,
                matches: [],
                replacedText: text
            )
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let rawMatches = regex.matches(in: text, options: [], range: fullRange)

        var items: [ToolboxRegexMatchItem] = []
        items.reserveCapacity(min(rawMatches.count, maxReturnedMatches))

        for (idx, match) in rawMatches.prefix(maxReturnedMatches).enumerated() {
            let full = nsText.substring(with: match.range)
            var groups: [ToolboxRegexCaptureGroup] = []
            if match.numberOfRanges > 1 {
                for g in 1..<match.numberOfRanges {
                    let r = match.range(at: g)
                    if r.location != NSNotFound {
                        groups.append(ToolboxRegexCaptureGroup(
                            id: g,
                            index: g,
                            value: nsText.substring(with: r),
                            location: r.location,
                            length: r.length
                        ))
                    } else {
                        groups.append(ToolboxRegexCaptureGroup(
                            id: g,
                            index: g,
                            value: nil,
                            location: -1,
                            length: 0
                        ))
                    }
                }
            }
            items.append(ToolboxRegexMatchItem(
                id: idx + 1,
                fullMatch: full,
                location: match.range.location,
                length: match.range.length,
                groups: groups
            ))
        }

        let replaced = regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: fullRange,
            withTemplate: replacement
        )

        return ToolboxRegexResult(
            isValid: true,
            errorMessage: nil,
            totalMatchCount: rawMatches.count,
            matches: items,
            replacedText: replaced
        )
    }
}

