import CoreGraphics
import CoreImage
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - Universal Codec & Image <-> Data URI (`TBX-P1-08`)

public enum ToolboxCodecKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case base64
    case base64URL
    case urlPercent
    case unicodeEscape
    case htmlEntities

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .base64: "Base64"
        case .base64URL: "Base64URL"
        case .urlPercent: "URL"
        case .unicodeEscape: "Unicode"
        case .htmlEntities: "HTML"
        }
    }
}

public enum ToolboxCodecError: Error, Equatable, LocalizedError, Sendable {
    case invalidBase64
    case invalidUTF8
    case invalidPercentEncoding
    case invalidImagePayload

    public var errorDescription: String? {
        switch self {
        case .invalidBase64: "Invalid Base64 input."
        case .invalidUTF8: "Decoded bytes are not valid UTF-8 text."
        case .invalidPercentEncoding: "Invalid URL percent-encoding."
        case .invalidImagePayload: "Input does not decode to a supported image."
        }
    }
}

public struct ToolboxDecodedImagePayload: Sendable, Equatable {
    public let data: Data
    public let mimeType: String
    public let fileExtension: String
    public let pixelWidth: Int
    public let pixelHeight: Int
}

public enum ToolboxCodecService {
    public static func encode(_ text: String, kind: ToolboxCodecKind) -> String {
        switch kind {
        case .base64:
            return Data(text.utf8).base64EncodedString()

        case .base64URL:
            return Data(text.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")

        case .urlPercent:
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "+&=?/#")
            return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text

        case .unicodeEscape:
            return text.unicodeScalars.map { scalar -> String in
                let v = scalar.value
                if v >= 0x20 && v <= 0x7E {
                    return String(scalar)
                }
                if v <= 0xFFFF {
                    return String(format: "\\u%04X", v)
                }
                return String(format: "\\u{%X}", v)
            }.joined()

        case .htmlEntities:
            return text
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
        }
    }

    public static func decode(_ text: String, kind: ToolboxCodecKind) throws -> String {
        switch kind {
        case .base64:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = Data(base64Encoded: trimmed, options: [.ignoreUnknownCharacters]) else {
                throw ToolboxCodecError.invalidBase64
            }
            guard let str = String(data: data, encoding: .utf8) else {
                throw ToolboxCodecError.invalidUTF8
            }
            return str

        case .base64URL:
            var normalized = text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            let rem = normalized.count % 4
            if rem == 2 { normalized += "==" }
            else if rem == 3 { normalized += "=" }
            else if rem == 1 { throw ToolboxCodecError.invalidBase64 }
            guard !normalized.isEmpty,
                  let data = Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters]) else {
                throw ToolboxCodecError.invalidBase64
            }
            guard let str = String(data: data, encoding: .utf8) else {
                throw ToolboxCodecError.invalidUTF8
            }
            return str

        case .urlPercent:
            guard let decoded = text.removingPercentEncoding else {
                throw ToolboxCodecError.invalidPercentEncoding
            }
            return decoded

        case .unicodeEscape:
            return decodeUnicodeEscapes(text)

        case .htmlEntities:
            return decodeHTMLEntities(text)
        }
    }

    public static func imageDataToDataURI(_ data: Data, fileExtension: String) -> String {
        let mime = mimeType(forExtension: fileExtension)
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    public static func decodeImageDataURIOrBase64(_ raw: String) throws -> ToolboxDecodedImagePayload {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var declaredMime: String?
        let base64Body: String
        if trimmed.hasPrefix("data:"), let commaIdx = trimmed.firstIndex(of: ",") {
            let header = String(trimmed[trimmed.index(trimmed.startIndex, offsetBy: 5)..<commaIdx])
            declaredMime = header.split(separator: ";").first.map(String.init)
            base64Body = String(trimmed[trimmed.index(after: commaIdx)...])
        } else {
            base64Body = trimmed
        }

        guard !base64Body.isEmpty,
              let data = Data(base64Encoded: base64Body, options: [.ignoreUnknownCharacters]),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              w > 0, h > 0 else {
            throw ToolboxCodecError.invalidImagePayload
        }

        let utTypeID = CGImageSourceGetType(src) as String?
        let resolvedUT = utTypeID.flatMap { UTType($0) }
        let ext = resolvedUT?.preferredFilenameExtension ?? extensionForMime(declaredMime) ?? "png"
        let mime = declaredMime ?? resolvedUT?.preferredMIMEType ?? mimeType(forExtension: ext)
        return ToolboxDecodedImagePayload(
            data: data,
            mimeType: mime,
            fileExtension: ext,
            pixelWidth: w,
            pixelHeight: h
        )
    }

    public static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "jpg", "jpeg": "image/jpeg"
        case "heic", "heif": "image/heic"
        case "webp": "image/webp"
        case "gif": "image/gif"
        case "tiff", "tif": "image/tiff"
        case "svg": "image/svg+xml"
        default: "image/png"
        }
    }

    private static func extensionForMime(_ mime: String?) -> String? {
        switch mime?.lowercased() {
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "image/heic", "image/heif": "heic"
        case "image/webp": "webp"
        case "image/gif": "gif"
        case "image/tiff": "tiff"
        default: nil
        }
    }

    private static func decodeUnicodeEscapes(_ input: String) -> String {
        var result = input
        // Handle \u{XXXXXX}
        if let braceRx = try? NSRegularExpression(pattern: #"\\u\{([0-9A-Fa-f]{1,6})\}"#) {
            let matches = braceRx.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for m in matches.reversed() {
                guard let fullRange = Range(m.range, in: result),
                      let hexRange = Range(m.range(at: 1), in: result),
                      let value = UInt32(result[hexRange], radix: 16),
                      let scalar = UnicodeScalar(value) else { continue }
                result.replaceSubrange(fullRange, with: String(scalar))
            }
        }
        // Handle \uXXXX
        if let fourRx = try? NSRegularExpression(pattern: #"\\u([0-9A-Fa-f]{4})"#) {
            let matches = fourRx.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for m in matches.reversed() {
                guard let fullRange = Range(m.range, in: result),
                      let hexRange = Range(m.range(at: 1), in: result),
                      let value = UInt32(result[hexRange], radix: 16),
                      let scalar = UnicodeScalar(value) else { continue }
                result.replaceSubrange(fullRange, with: String(scalar))
            }
        }
        return result
    }

    private static func decodeHTMLEntities(_ input: String) -> String {
        var result = input
        // Numeric hex entities &#xXXXX;
        if let hexRx = try? NSRegularExpression(pattern: #"&#[xX]([0-9A-Fa-f]+);"#) {
            let matches = hexRx.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for m in matches.reversed() {
                guard let full = Range(m.range, in: result),
                      let codeR = Range(m.range(at: 1), in: result),
                      let val = UInt32(result[codeR], radix: 16),
                      let scalar = UnicodeScalar(val) else { continue }
                result.replaceSubrange(full, with: String(scalar))
            }
        }
        // Numeric decimal entities &#DDDD;
        if let decRx = try? NSRegularExpression(pattern: #"&#([0-9]+);"#) {
            let matches = decRx.matches(in: result, range: NSRange(result.startIndex..<result.endIndex, in: result))
            for m in matches.reversed() {
                guard let full = Range(m.range, in: result),
                      let codeR = Range(m.range(at: 1), in: result),
                      let val = UInt32(result[codeR]),
                      let scalar = UnicodeScalar(val) else { continue }
                result.replaceSubrange(full, with: String(scalar))
            }
        }
        let named: [(String, String)] = [
            ("&quot;", "\""),
            ("&apos;", "'"),
            ("&#39;", "'"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&nbsp;", "\u{00A0}"),
            ("&amp;", "&")
        ]
        for (entity, replacement) in named {
            result = result.replacingOccurrences(of: entity, with: replacement)
        }
        return result
    }
}

// MARK: - 100% Offline JWT Inspector & Local HMAC Verifier (`TBX-P1-09`)

public enum ToolboxJWTSignatureStatus: Equatable, Sendable {
    case notChecked
    case valid
    case invalid
    case unsupportedAlgorithm(String)
}

public enum ToolboxJWTExpiryStatus: Equatable, Sendable {
    case valid(remainingSeconds: TimeInterval)
    case expired(elapsedSeconds: TimeInterval)
    case notYetValid(startsInSeconds: TimeInterval)
    case noExpiry
}

public struct ToolboxJWTClaimRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let key: String
    public let value: String
    public let formattedDate: String?

    public init(key: String, value: String, formattedDate: String? = nil) {
        self.id = key
        self.key = key
        self.value = value
        self.formattedDate = formattedDate
    }
}

public struct ToolboxJWTDecoded: Equatable, Sendable {
    public let algorithm: String
    public let tokenType: String
    public let headerJSON: String
    public let payloadJSON: String
    public let signatureSegment: String
    public let claims: [ToolboxJWTClaimRow]
    public let expiryStatus: ToolboxJWTExpiryStatus
    public let signatureStatus: ToolboxJWTSignatureStatus
}

public enum ToolboxJWTError: Error, Equatable, LocalizedError, Sendable {
    case invalidSegmentCount
    case invalidBase64Segment(String)
    case invalidJSONSegment(String)

    public var errorDescription: String? {
        switch self {
        case .invalidSegmentCount: "JWT must contain 3 dot-separated segments (header.payload.signature)."
        case .invalidBase64Segment(let seg): "Invalid Base64URL encoding in JWT \(seg)."
        case .invalidJSONSegment(let seg): "JWT \(seg) is not valid JSON."
        }
    }
}

public enum ToolboxJWTService {
    public static func looksLikeJWT(_ raw: String) -> Bool {
        let token = stripBearerPrefix(raw)
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].hasPrefix("eyJ"),
              parts[0].count >= 12,
              parts[1].count >= 8 else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_=")
        return parts.allSatisfy { !$0.isEmpty && $0.unicodeScalars.allSatisfy { allowed.contains($0) } }
    }

    public static func stripBearerPrefix(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("bearer ") {
            return String(trimmed.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmed
    }

    public static func decode(
        _ rawToken: String,
        hmacSecret: String? = nil,
        now: Date = Date()
    ) throws -> ToolboxJWTDecoded {
        let token = stripBearerPrefix(rawToken)
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3 else { throw ToolboxJWTError.invalidSegmentCount }

        guard let headerData = decodeBase64URLData(parts[0]) else {
            throw ToolboxJWTError.invalidBase64Segment("header")
        }
        guard let payloadData = decodeBase64URLData(parts[1]) else {
            throw ToolboxJWTError.invalidBase64Segment("payload")
        }
        guard let headerDict = (try? JSONSerialization.jsonObject(with: headerData)) as? [String: Any] else {
            throw ToolboxJWTError.invalidJSONSegment("header")
        }
        guard let payloadDict = (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any] else {
            throw ToolboxJWTError.invalidJSONSegment("payload")
        }

        let headerJSON = prettyJSONString(headerDict)
        let payloadJSON = prettyJSONString(payloadDict)
        let algorithm = (headerDict["alg"] as? String) ?? "unknown"
        let tokenType = (headerDict["typ"] as? String) ?? "JWT"

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss ZZZZ"

        let dateClaimKeys: Set<String> = ["exp", "iat", "nbf", "auth_time"]
        let orderedKeys = ["iss", "sub", "aud", "iat", "nbf", "exp", "jti"]
        var claims: [ToolboxJWTClaimRow] = []
        var seen: Set<String> = []
        for k in orderedKeys + payloadDict.keys.sorted() {
            guard seen.insert(k).inserted, let rawVal = payloadDict[k] else { continue }
            var humanDate: String?
            if dateClaimKeys.contains(k), let epoch = numericTimestamp(rawVal) {
                humanDate = dateFormatter.string(from: Date(timeIntervalSince1970: epoch))
            }
            claims.append(ToolboxJWTClaimRow(key: k, value: displayClaimValue(rawVal), formattedDate: humanDate))
        }

        let expiryStatus: ToolboxJWTExpiryStatus
        if let nbf = numericTimestamp(payloadDict["nbf"]), Date(timeIntervalSince1970: nbf) > now {
            expiryStatus = .notYetValid(startsInSeconds: Date(timeIntervalSince1970: nbf).timeIntervalSince(now))
        } else if let exp = numericTimestamp(payloadDict["exp"]) {
            let delta = Date(timeIntervalSince1970: exp).timeIntervalSince(now)
            expiryStatus = delta >= 0 ? .valid(remainingSeconds: delta) : .expired(elapsedSeconds: -delta)
        } else {
            expiryStatus = .noExpiry
        }

        let signatureStatus: ToolboxJWTSignatureStatus
        if let secret = hmacSecret, !secret.isEmpty {
            let signingInput = Data("\(parts[0]).\(parts[1])".utf8)
            let key = SymmetricKey(data: Data(secret.utf8))
            if let providedSig = decodeBase64URLData(parts[2]) {
                switch algorithm.uppercased() {
                case "HS256":
                    let ok = HMAC<SHA256>.isValidAuthenticationCode(providedSig, authenticating: signingInput, using: key)
                    signatureStatus = ok ? .valid : .invalid
                case "HS384":
                    let ok = HMAC<SHA384>.isValidAuthenticationCode(providedSig, authenticating: signingInput, using: key)
                    signatureStatus = ok ? .valid : .invalid
                case "HS512":
                    let ok = HMAC<SHA512>.isValidAuthenticationCode(providedSig, authenticating: signingInput, using: key)
                    signatureStatus = ok ? .valid : .invalid
                default:
                    signatureStatus = .unsupportedAlgorithm(algorithm)
                }
            } else {
                signatureStatus = .invalid
            }
        } else {
            signatureStatus = .notChecked
        }

        return ToolboxJWTDecoded(
            algorithm: algorithm,
            tokenType: tokenType,
            headerJSON: headerJSON,
            payloadJSON: payloadJSON,
            signatureSegment: parts[2],
            claims: claims,
            expiryStatus: expiryStatus,
            signatureStatus: signatureStatus
        )
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        let secs = total % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        if minutes > 0 { return "\(minutes)m \(secs)s" }
        return "\(secs)s"
    }

    private static func decodeBase64URLData(_ segment: String) -> Data? {
        var padded = segment
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = padded.count % 4
        if rem == 2 { padded += "==" }
        else if rem == 3 { padded += "=" }
        else if rem == 1 { return nil }
        return Data(base64Encoded: padded)
    }

    private static func prettyJSONString(_ obj: Any) -> String {
        guard let data = try? JSONSerialization.data(
            withJSONObject: obj,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    private static func numericTimestamp(_ val: Any?) -> Double? {
        if let n = val as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            return n.doubleValue
        }
        if let s = val as? String, let d = Double(s) {
            return d
        }
        return nil
    }

    private static func displayClaimValue(_ val: Any) -> String {
        if let s = val as? String { return s }
        if let n = val as? NSNumber {
            return CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? "true" : "false") : "\(n)"
        }
        if let arr = val as? [Any] {
            return arr.map { String(describing: $0) }.joined(separator: ", ")
        }
        return String(describing: val)
    }
}

