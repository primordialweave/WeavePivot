import CFNetwork
import Darwin
import Foundation
import Network
import os
import Security
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Single-shot validated network destination binding an authorized hostname to its pre-validated IP set (`P1-2`).
public struct ValidatedNetworkTarget: Sendable, Equatable {
    public let url: URL
    public let scheme: String
    public let host: String
    public let port: UInt16
    public let pinnedIPs: [String]

    public init(url: URL, scheme: String, host: String, port: UInt16, pinnedIPs: [String]) {
        self.url = url
        self.scheme = scheme
        self.host = host
        self.port = port
        self.pinnedIPs = pinnedIPs
    }

    public var originKey: String {
        "\(scheme)://\(host):\(port)"
    }
}

// MARK: - Anti-SSRF, HTTPS & Domain Allowlist Evaluator (`ADR-026`)

/// Stateless, pure-Foundation URL & DNS security evaluator shared by initial request checks and HTTP redirect guards.
public enum PluginNetworkSecurityEvaluator {
    public typealias DNSResolver = @Sendable (String) -> [String]

    public static func isLoopbackHost(_ rawHost: String) -> Bool {
        let normalized = stripBracketsAndZone(rawHost)
        switch normalized {
        case "localhost", "127.0.0.1", "::1", "0:0:0:0:0:0:0:1":
            return true
        default:
            // Check any 127.0.0.0/8 literal as loopback.
            var addr4 = in_addr()
            if inet_pton(AF_INET, normalized, &addr4) == 1 {
                let value = UInt32(bigEndian: addr4.s_addr)
                return ((value >> 24) & 0xFF) == 127
            }
            return false
        }
    }

    /// Returns true if `rawHost` parses as a private, loopback, link-local, metadata, multicast, or reserved IPv4/IPv6 literal.
    public static func isPrivateOrReservedIPAddress(_ rawHost: String) -> Bool {
        let normalized = stripBracketsAndZone(rawHost)
        guard !normalized.isEmpty else { return true }

        // 1. IPv4 literal check
        var addr4 = in_addr()
        if inet_pton(AF_INET, normalized, &addr4) == 1 {
            let value = UInt32(bigEndian: addr4.s_addr)
            return isPrivateOrReservedIPv4(
                UInt8((value >> 24) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8(value & 0xFF)
            )
        }

        // 2. IPv6 literal check (including IPv4-mapped `::ffff:a.b.c.d` and NAT64 `64:ff9b::/96`)
        var addr6 = in6_addr()
        if inet_pton(AF_INET6, normalized, &addr6) == 1 {
            let bytes = withUnsafeBytes(of: &addr6) { Array($0) }
            guard bytes.count == 16 else { return true }
            return isPrivateOrReservedIPv6(bytes)
        }

        return false
    }

    private static func isPrivateOrReservedIPv4(_ b0: UInt8, _ b1: UInt8, _ b2: UInt8, _ b3: UInt8) -> Bool {
        _ = b3
        if b0 == 0 { return true }                                  // 0.0.0.0/8 (unspecified)
        if b0 == 10 { return true }                                 // 10.0.0.0/8 (RFC 1918)
        if b0 == 100 && (b1 & 0xC0) == 64 { return true }           // 100.64.0.0/10 (CGNAT RFC 6598)
        if b0 == 127 { return true }                                // 127.0.0.0/8 (loopback)
        if b0 == 169 && b1 == 254 { return true }                   // 169.254.0.0/16 (link-local & cloud metadata)
        if b0 == 172 && (b1 & 0xF0) == 16 { return true }           // 172.16.0.0/12 (RFC 1918)
        if b0 == 192 && b1 == 0 && b2 == 0 { return true }          // 192.0.0.0/24 (IETF protocol assignments)
        if b0 == 192 && b1 == 0 && b2 == 2 { return true }          // 192.0.2.0/24 (TEST-NET-1)
        if b0 == 192 && b1 == 168 { return true }                   // 192.168.0.0/16 (RFC 1918)
        if b0 == 198 && (b1 == 18 || b1 == 19) { return true }      // 198.18.0.0/15 (benchmarking)
        if b0 == 198 && b1 == 51 && b2 == 100 { return true }       // 198.51.100.0/24 (TEST-NET-2)
        if b0 == 203 && b1 == 0 && b2 == 113 { return true }        // 203.0.113.0/24 (TEST-NET-3)
        if b0 >= 224 { return true }                                // 224.0.0.0/4 multicast & 240.0.0.0/4 reserved
        return false
    }

    /// Returns true if `rawHost` is an IPv4 address in RFC 2544 `198.18.0.0/15`, the standard Fake-IP pool
    /// synthesized by macOS TUN proxies (Clash / Mihomo / Surge / Sing-box / Shadowrocket) for external domains.
    public static func isTunnelFakeIPAddress(_ rawHost: String) -> Bool {
        let normalized = stripBracketsAndZone(rawHost)
        var addr4 = in_addr()
        guard inet_pton(AF_INET, normalized, &addr4) == 1 else { return false }
        let value = UInt32(bigEndian: addr4.s_addr)
        let b0 = UInt8((value >> 24) & 0xFF)
        let b1 = UInt8((value >> 16) & 0xFF)
        return b0 == 198 && (b1 == 18 || b1 == 19)
    }

    /// Detects whether macOS currently has an active system HTTP/HTTPS/SOCKS proxy or an IPv4-routed `utun*`
    /// tunnel interface (100% public `CFNetwork` + POSIX `getifaddrs` APIs).
    public static func hasActiveTunnelOrProxyInterface() -> Bool {
        if let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] {
            let httpEnabled = (settings[kCFNetworkProxiesHTTPEnable as String] as? NSNumber)?.boolValue ?? false
            let httpsEnabled = (settings[kCFNetworkProxiesHTTPSEnable as String] as? NSNumber)?.boolValue ?? false
            let socksEnabled = (settings[kCFNetworkProxiesSOCKSEnable as String] as? NSNumber)?.boolValue ?? false
            let pacEnabled = (settings[kCFNetworkProxiesProxyAutoConfigEnable as String] as? NSNumber)?.boolValue ?? false
            if httpEnabled || httpsEnabled || socksEnabled || pacEnabled {
                return true
            }
        }

        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let head = ifaddrPtr else { return false }
        defer { freeifaddrs(head) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = head
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_RUNNING) != 0,
                  let namePtr = current.pointee.ifa_name,
                  let addr = current.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }
            let name = String(cString: namePtr)
            if name.hasPrefix("utun") {
                return true
            }
        }
        return false
    }

    private static func isPrivateOrReservedIPv6(_ bytes: [UInt8]) -> Bool {
        // Unspecified `::`
        if bytes.allSatisfy({ $0 == 0 }) { return true }
        // Loopback `::1`
        if bytes[0..<15].allSatisfy({ $0 == 0 }) && bytes[15] == 1 { return true }
        // IPv4-mapped `::ffff:a.b.c.d`
        if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xFF && bytes[11] == 0xFF {
            return isPrivateOrReservedIPv4(bytes[12], bytes[13], bytes[14], bytes[15])
        }
        // Deprecated IPv4-compatible `::a.b.c.d`
        if bytes[0..<12].allSatisfy({ $0 == 0 }) {
            return isPrivateOrReservedIPv4(bytes[12], bytes[13], bytes[14], bytes[15])
        }
        // NAT64 well-known prefix `64:ff9b::/96`
        if bytes[0] == 0x00 && bytes[1] == 0x64 && bytes[2] == 0xFF && bytes[3] == 0x9B
            && bytes[4..<12].allSatisfy({ $0 == 0 }) {
            return isPrivateOrReservedIPv4(bytes[12], bytes[13], bytes[14], bytes[15])
        }
        // Unique Local `fc00::/7`
        if (bytes[0] & 0xFE) == 0xFC { return true }
        // Link-local `fe80::/10` and deprecated site-local `fec0::/10`
        if bytes[0] == 0xFE && (bytes[1] & 0x80) == 0x80 { return true }
        // Multicast `ff00::/8`
        if bytes[0] == 0xFF { return true }
        // Documentation `2001:db8::/32`
        if bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0x0D && bytes[3] == 0xB8 { return true }
        return false
    }

    private static func stripBracketsAndZone(_ rawHost: String) -> String {
        var host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") && host.count >= 2 {
            host.removeFirst()
            host.removeLast()
        }
        if let percentIndex = host.firstIndex(of: "%") {
            host = String(host[..<percentIndex])
        }
        if host.hasSuffix(".") {
            host.removeLast()
        }
        return host
    }

    /// Resolves host DNS records using POSIX `getaddrinfo` (used strictly inside live network checks to catch DNS rebinding / private A/AAAA targets).
    public static func resolveHostIPs(_ host: String) -> [String] {
        let cleaned = stripBracketsAndZone(host)
        guard !cleaned.isEmpty else { return [] }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(cleaned, nil, &hints, &result) == 0, let head = result else {
            return []
        }
        defer { freeaddrinfo(head) }

        var seen: Set<String> = []
        var ips: [String] = []
        var cursor: UnsafeMutablePointer<addrinfo>? = head
        while let current = cursor {
            if let sa = current.pointee.ai_addr {
                if current.pointee.ai_family == AF_INET {
                    var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    if inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                        let ip = buffer.withUnsafeBufferPointer { ptr in
                            ptr.baseAddress.map { String(cString: $0) } ?? ""
                        }
                        if !ip.isEmpty && seen.insert(ip).inserted {
                            ips.append(ip)
                        }
                    }
                } else if current.pointee.ai_family == AF_INET6 {
                    var addr = sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                    var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                    if inet_ntop(AF_INET6, &addr, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil {
                        let ip = buffer.withUnsafeBufferPointer { ptr in
                            ptr.baseAddress.map { String(cString: $0) } ?? ""
                        }
                        if !ip.isEmpty && seen.insert(ip).inserted {
                            ips.append(ip)
                        }
                    }
                }
            }
            cursor = current.pointee.ai_next
        }
        return ips
    }

    /// Validates an outbound URL against HTTPS, per-plugin allowlist, opt-in localhost, and anti-SSRF rules.
    /// Returns the normalized host name when valid.
    public static func validateTargetURL(
        _ url: URL,
        authorization: PluginNetworkAuthorization,
        policy: PluginNetworkPolicy?,
        isRedirect: Bool = false,
        previousURL: URL? = nil,
        dnsResolver: DNSResolver? = nil,
        allowTunnelFakeIP: Bool = PluginNetworkSecurityEvaluator.hasActiveTunnelOrProxyInterface()
    ) throws -> String {
        try validateAndResolveTargetURL(
            url,
            authorization: authorization,
            policy: policy,
            isRedirect: isRedirect,
            previousURL: previousURL,
            dnsResolver: dnsResolver,
            allowTunnelFakeIP: allowTunnelFakeIP
        ).host
    }

    /// Validates scheme, domain allowlist, redirect safety, and anti-SSRF in one pass, returning the
    /// resolved & vetted IP list so the transport can dial a pinned IP directly without a second DNS lookup (`P1-2`).
    public static func validateAndResolveTargetURL(
        _ url: URL,
        authorization: PluginNetworkAuthorization,
        policy: PluginNetworkPolicy?,
        isRedirect: Bool = false,
        previousURL: URL? = nil,
        dnsResolver: DNSResolver? = nil,
        allowTunnelFakeIP: Bool = PluginNetworkSecurityEvaluator.hasActiveTunnelOrProxyInterface()
    ) throws -> ValidatedNetworkTarget {
        guard let scheme = url.scheme?.lowercased(),
              let rawHost = url.host,
              !rawHost.isEmpty,
              url.user == nil,
              url.password == nil else {
            throw PluginNetworkError.invalidURL
        }

        let normalizedHost = stripBracketsAndZone(rawHost)
        guard !normalizedHost.isEmpty, !normalizedHost.contains("*") else {
            throw PluginNetworkError.invalidURL
        }

        let resolvedPort: UInt16
        if let explicitPort = url.port {
            guard explicitPort >= 1 && explicitPort <= Int(UInt16.max) else {
                throw PluginNetworkError.invalidURL
            }
            resolvedPort = UInt16(explicitPort)
        } else {
            resolvedPort = (scheme == "http") ? 80 : 443
        }

        let isLoopback = isLoopbackHost(normalizedHost)
        let loopbackPermitted = authorization.allowLocalhost
            && (policy?.allowLocalhost == true
                || (policy?.allowUserCustomEndpoints == true
                    && authorization.normalizedCustomEndpointHosts.contains(normalizedHost)))

        // Never permit an HTTPS -> HTTP downgrade or a public-to-loopback pivot during redirects (`P1-3`).
        if let previousURL {
            if previousURL.scheme?.lowercased() == "https" && scheme == "http" {
                throw PluginNetworkError.httpsRequired
            }
            if let prevRawHost = previousURL.host, !prevRawHost.isEmpty {
                let prevHost = stripBracketsAndZone(prevRawHost)
                if !isLoopbackHost(prevHost) && isLoopback {
                    throw PluginNetworkError.redirectToUnauthorizedHost(normalizedHost)
                }
            }
        }

        switch scheme {
        case "https":
            break
        case "http":
            guard isLoopback && loopbackPermitted else {
                throw PluginNetworkError.httpsRequired
            }
        default:
            throw PluginNetworkError.invalidURL
        }

        if isLoopback {
            guard loopbackPermitted else {
                throw isRedirect
                    ? PluginNetworkError.redirectToUnauthorizedHost(normalizedHost)
                    : PluginNetworkError.ssrfBlocked(normalizedHost)
            }
            let pinnedLoopbackIPs: [String]
            if isIPLiteral(normalizedHost) {
                pinnedLoopbackIPs = [normalizedHost]
            } else if let dnsResolver {
                let resolved = dnsResolver(normalizedHost)
                for ip in resolved where !isLoopbackHost(ip) {
                    throw PluginNetworkError.ssrfBlocked(ip)
                }
                pinnedLoopbackIPs = resolved.isEmpty ? ["127.0.0.1", "::1"] : resolved
            } else {
                pinnedLoopbackIPs = ["127.0.0.1", "::1"]
            }
            return ValidatedNetworkTarget(
                url: url,
                scheme: scheme,
                host: normalizedHost,
                port: resolvedPort,
                pinnedIPs: pinnedLoopbackIPs
            )
        }

        let allowedHosts = authorization.effectiveAllowedHosts(policy: policy)
        guard allowedHosts.contains(normalizedHost) else {
            throw isRedirect
                ? PluginNetworkError.redirectToUnauthorizedHost(normalizedHost)
                : PluginNetworkError.domainNotAuthorized(normalizedHost)
        }

        if isPrivateOrReservedIPAddress(normalizedHost) {
            throw PluginNetworkError.ssrfBlocked(normalizedHost)
        }

        var validatedIPs: [String] = []
        if isIPLiteral(normalizedHost) {
            validatedIPs = [normalizedHost]
        } else if let dnsResolver {
            let resolvedIPs = dnsResolver(normalizedHost)
            for ip in resolvedIPs where isPrivateOrReservedIPAddress(ip) {
                if allowTunnelFakeIP && scheme == "https" && isTunnelFakeIPAddress(ip) {
                    continue
                }
                throw PluginNetworkError.ssrfBlocked(ip)
            }
            validatedIPs = resolvedIPs
        }

        return ValidatedNetworkTarget(
            url: url,
            scheme: scheme,
            host: normalizedHost,
            port: resolvedPort,
            pinnedIPs: validatedIPs
        )
    }

    private static func isIPLiteral(_ normalizedHost: String) -> Bool {
        var addr4 = in_addr()
        if inet_pton(AF_INET, normalizedHost, &addr4) == 1 { return true }
        var addr6 = in6_addr()
        if inet_pton(AF_INET6, normalizedHost, &addr6) == 1 { return true }
        return false
    }
}

// MARK: - Transport Abstraction & Live Ephemeral URLSession Implementation (`BKD-04` Sole Allowlisted File)

/// Abstracts actual HTTP transport so unit tests execute 100% offline with deterministic redirect & quota fixtures.
public protocol PluginNetworkTransport: Sendable {
    typealias RedirectValidator = @Sendable (URL) throws -> String
    typealias PinnedRedirectValidator = @Sendable (URL, URL) throws -> ValidatedNetworkTarget

    func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse

    func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        secretHeaderNames: Set<String>,
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse

    func execute(
        _ request: PluginHTTPRequest,
        validatedTarget: ValidatedNetworkTarget,
        resolvedHeaders: [String: String],
        secretHeaderNames: Set<String>,
        maxResponseBytes: Int,
        validateRedirectTarget: @escaping PinnedRedirectValidator
    ) async throws -> PluginHTTPResponse
}

public extension PluginNetworkTransport {
    func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        secretHeaderNames: Set<String>,
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse {
        _ = secretHeaderNames
        return try await execute(
            request,
            resolvedHeaders: resolvedHeaders,
            maxResponseBytes: maxResponseBytes,
            validateRedirect: validateRedirect
        )
    }

    func execute(
        _ request: PluginHTTPRequest,
        validatedTarget: ValidatedNetworkTarget,
        resolvedHeaders: [String: String],
        secretHeaderNames: Set<String>,
        maxResponseBytes: Int,
        validateRedirectTarget: @escaping PinnedRedirectValidator
    ) async throws -> PluginHTTPResponse {
        let initialURL = validatedTarget.url
        return try await execute(
            request,
            resolvedHeaders: resolvedHeaders,
            secretHeaderNames: secretHeaderNames,
            maxResponseBytes: maxResponseBytes
        ) { nextURL in
            try validateRedirectTarget(nextURL, initialURL).host
        }
    }
}

// MARK: - IP-Pinned HTTP/1.1 Wire Codec & NWConnection Transport (`P1-2` DNS-Rebinding TOCTOU Defense)

/// Pure-Foundation HTTP/1.1 serializer and streaming response parser with CRLF-injection defense,
/// `Content-Length` / `Transfer-Encoding: chunked` decoding, and strict `maxResponseBytes` enforcement (`P1-2`).
public enum PinnedHTTPWireCodec {
    public static let maxHeaderBytes = 64 * 1024

    public struct ParsedResponse: Sendable, Equatable {
        public let statusCode: Int
        public let headers: [String: String]
        public let body: Data
    }

    public static func hostHeaderValue(for target: ValidatedNetworkTarget) -> String {
        let formattedHost = target.host.contains(":") ? "[\(target.host)]" : target.host
        let isDefaultPort = (target.scheme == "https" && target.port == 443)
            || (target.scheme == "http" && target.port == 80)
        return isDefaultPort ? formattedHost : "\(formattedHost):\(target.port)"
    }

    /// Byte-level check immune to Swift's `\r\n` extended-grapheme-cluster coalescing
    /// (where `"a\r\nb".contains("\r")` evaluates to `false`).
    private static func containsCRLFOrControlBytes(_ value: String, allowHTAB: Bool = false) -> Bool {
        for byte in value.utf8 {
            if byte == 0x0D || byte == 0x0A || byte == 0x00 || byte == 0x7F {
                return true
            }
            if byte < 0x20 && !(allowHTAB && byte == 0x09) {
                return true
            }
        }
        return false
    }

    public static func requestTarget(for url: URL) throws -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
            throw PluginNetworkError.invalidURL
        }
        let rawPath = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        let target: String
        if let query = components.percentEncodedQuery, !query.isEmpty {
            target = "\(rawPath)?\(query)"
        } else {
            target = rawPath
        }
        guard !containsCRLFOrControlBytes(target) else {
            throw PluginNetworkError.invalidURL
        }
        return target
    }

    public static func serializeRequest(
        method: PluginHTTPMethod,
        target: ValidatedNetworkTarget,
        headers: [String: String],
        body: Data?
    ) throws -> Data {
        let pathAndQuery = try requestTarget(for: target.url)
        let hostHeader = hostHeaderValue(for: target)
        guard !containsCRLFOrControlBytes(hostHeader) else {
            throw PluginNetworkError.invalidURL
        }

        let managedKeys: Set<String> = [
            "host",
            "connection",
            "content-length",
            "transfer-encoding",
            "accept-encoding",
        ]

        let hasExplicitUserAgent = headers.keys.contains {
            $0.trimmingCharacters(in: .whitespaces).lowercased() == "user-agent"
        }

        var lines: [String] = [
            "\(method.rawValue) \(pathAndQuery) HTTP/1.1",
            "Host: \(hostHeader)",
        ]
        if !hasExplicitUserAgent {
            lines.append("User-Agent: WeavePivot-PluginGateway/1.0")
        }
        lines.append(contentsOf: [
            "Accept-Encoding: identity",
            "Connection: close",
        ])

        for name in headers.keys.sorted() {
            guard !containsCRLFOrControlBytes(name) else {
                throw PluginNetworkError.transportFailed("invalid_http_header")
            }
            let trimmedName = name.trimmingCharacters(in: .whitespaces)
            guard !trimmedName.isEmpty else { continue }
            let lowered = trimmedName.lowercased()
            if managedKeys.contains(lowered) { continue }
            let value = headers[name] ?? ""
            guard !trimmedName.contains(":"),
                  !trimmedName.contains(" "),
                  !containsCRLFOrControlBytes(value, allowHTAB: true) else {
                throw PluginNetworkError.transportFailed("invalid_http_header")
            }
            lines.append("\(trimmedName): \(value)")
        }

        let bodyData = body ?? Data()
        if body != nil || method == .post || method == .put || method == .patch {
            lines.append("Content-Length: \(bodyData.count)")
        }

        var wire = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if !bodyData.isEmpty {
            wire.append(bodyData)
        }
        return wire
    }

    /// Incremental streaming HTTP/1.1 response parser that enforces `maxHeaderBytes` and `maxResponseBytes`
    /// on every received chunk so oversized payloads abort immediately without OOM.
    public struct ResponseAccumulator: Sendable {
        private enum BodyFraming: Sendable {
            case none
            case contentLength(Int)
            case chunked
            case untilEOF
        }

        private let method: PluginHTTPMethod
        private let maxResponseBytes: Int
        private var headerBuffer = Data()
        private var headersParsed = false
        private var statusCode = 0
        private var headers: [String: String] = [:]
        private var framing: BodyFraming = .untilEOF
        private var bodyBuffer = Data()
        private var chunkedScratch = Data()
        private var expectedChunkRemaining: Int?
        private var awaitingChunkCRLF = false
        private var awaitingChunkTrailers = false
        public private(set) var isComplete = false

        public init(method: PluginHTTPMethod, maxResponseBytes: Int) {
            self.method = method
            self.maxResponseBytes = maxResponseBytes
        }

        public mutating func append(_ slice: Data) throws {
            guard !isComplete, !slice.isEmpty else { return }
            if !headersParsed {
                headerBuffer.append(slice)
                let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n
                if let range = headerBuffer.range(of: delimiter) {
                    let headerBytes = headerBuffer.subdata(in: headerBuffer.startIndex..<range.lowerBound)
                    if headerBytes.count > PinnedHTTPWireCodec.maxHeaderBytes {
                        throw PluginNetworkError.transportFailed("response_headers_too_large")
                    }
                    let remainder = headerBuffer.subdata(in: range.upperBound..<headerBuffer.endIndex)
                    headerBuffer.removeAll(keepingCapacity: false)
                    try parseHeaderBlock(headerBytes)
                    if !isComplete && !remainder.isEmpty {
                        try appendBodyBytes(remainder)
                    }
                } else if headerBuffer.count > PinnedHTTPWireCodec.maxHeaderBytes {
                    throw PluginNetworkError.transportFailed("response_headers_too_large")
                }
            } else {
                try appendBodyBytes(slice)
            }
        }

        public mutating func finishEOF() throws -> ParsedResponse {
            guard headersParsed else {
                throw PluginNetworkError.transportFailed("incomplete_http_headers")
            }
            switch framing {
            case .none, .untilEOF:
                isComplete = true
            case .contentLength(let expected):
                if bodyBuffer.count < expected {
                    throw PluginNetworkError.transportFailed("truncated_http_body")
                }
                isComplete = true
            case .chunked:
                if !isComplete {
                    throw PluginNetworkError.transportFailed("truncated_chunked_body")
                }
            }
            return ParsedResponse(statusCode: statusCode, headers: headers, body: bodyBuffer)
        }

        public func parsedIfComplete() -> ParsedResponse? {
            guard isComplete else { return nil }
            return ParsedResponse(statusCode: statusCode, headers: headers, body: bodyBuffer)
        }

        private mutating func parseHeaderBlock(_ data: Data) throws {
            guard let text = String(data: data, encoding: .isoLatin1) else {
                throw PluginNetworkError.transportFailed("malformed_http_headers")
            }
            let lines = text.components(separatedBy: "\r\n")
            guard let statusLine = lines.first, !statusLine.isEmpty else {
                throw PluginNetworkError.transportFailed("missing_http_status")
            }
            let parts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count >= 2,
                  parts[0].uppercased().hasPrefix("HTTP/"),
                  let code = Int(parts[1]),
                  (100...599).contains(code) else {
                throw PluginNetworkError.transportFailed("invalid_http_status")
            }

            var parsedHeaders: [String: String] = [:]
            var loweredHeaders: [String: String] = [:]
            for line in lines.dropFirst() where !line.isEmpty {
                guard let colon = line.firstIndex(of: ":") else { continue }
                let rawKey = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let rawValue = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                guard !rawKey.isEmpty else { continue }
                let lowerKey = rawKey.lowercased()
                if let existing = loweredHeaders[lowerKey] {
                    loweredHeaders[lowerKey] = "\(existing), \(rawValue)"
                    parsedHeaders[rawKey] = "\(existing), \(rawValue)"
                } else {
                    loweredHeaders[lowerKey] = rawValue
                    parsedHeaders[rawKey] = rawValue
                }
            }

            self.statusCode = code
            self.headers = parsedHeaders
            self.headersParsed = true

            if method == .head || code == 204 || code == 304 || (100...199).contains(code) {
                framing = .none
                isComplete = true
                return
            }

            if let te = loweredHeaders["transfer-encoding"]?.lowercased(), te.contains("chunked") {
                framing = .chunked
                return
            }

            if let clHeader = loweredHeaders["content-length"] {
                let trimmed = clHeader.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? clHeader
                guard let expected = Int(trimmed), expected >= 0 else {
                    throw PluginNetworkError.transportFailed("invalid_content_length")
                }
                if expected > maxResponseBytes {
                    throw PluginNetworkError.responseBodyTooLarge(expected)
                }
                framing = .contentLength(expected)
                if expected == 0 {
                    isComplete = true
                } else {
                    bodyBuffer.reserveCapacity(min(expected, maxResponseBytes))
                }
                return
            }

            framing = .untilEOF
        }

        private mutating func appendBodyBytes(_ slice: Data) throws {
            switch framing {
            case .none:
                return
            case .contentLength(let expected):
                let remaining = expected - bodyBuffer.count
                guard remaining > 0 else {
                    isComplete = true
                    return
                }
                let take = min(remaining, slice.count)
                if bodyBuffer.count + take > maxResponseBytes {
                    throw PluginNetworkError.responseBodyTooLarge(bodyBuffer.count + take)
                }
                bodyBuffer.append(slice.prefix(take))
                if bodyBuffer.count >= expected {
                    isComplete = true
                }
            case .untilEOF:
                if bodyBuffer.count + slice.count > maxResponseBytes {
                    throw PluginNetworkError.responseBodyTooLarge(bodyBuffer.count + slice.count)
                }
                bodyBuffer.append(slice)
            case .chunked:
                chunkedScratch.append(slice)
                try drainChunkedScratch()
            }
        }

        private mutating func drainChunkedScratch() throws {
            let crlf = Data([0x0D, 0x0A])
            while !isComplete {
                if awaitingChunkTrailers {
                    if chunkedScratch.starts(with: crlf) {
                        chunkedScratch.removeFirst(2)
                        isComplete = true
                        return
                    }
                    let endTrailers = Data([0x0D, 0x0A, 0x0D, 0x0A])
                    if let range = chunkedScratch.range(of: endTrailers) {
                        chunkedScratch.removeSubrange(chunkedScratch.startIndex..<range.upperBound)
                        isComplete = true
                        return
                    }
                    if chunkedScratch.count > PinnedHTTPWireCodec.maxHeaderBytes {
                        throw PluginNetworkError.transportFailed("chunk_trailers_too_large")
                    }
                    return
                }

                if awaitingChunkCRLF {
                    guard chunkedScratch.count >= 2 else { return }
                    guard chunkedScratch.starts(with: crlf) else {
                        throw PluginNetworkError.transportFailed("malformed_chunk_terminator")
                    }
                    chunkedScratch.removeFirst(2)
                    awaitingChunkCRLF = false
                    continue
                }

                if let remaining = expectedChunkRemaining {
                    guard !chunkedScratch.isEmpty else { return }
                    let take = min(remaining, chunkedScratch.count)
                    if bodyBuffer.count + take > maxResponseBytes {
                        throw PluginNetworkError.responseBodyTooLarge(bodyBuffer.count + take)
                    }
                    bodyBuffer.append(chunkedScratch.prefix(take))
                    chunkedScratch.removeFirst(take)
                    let left = remaining - take
                    if left == 0 {
                        expectedChunkRemaining = nil
                        awaitingChunkCRLF = true
                    } else {
                        expectedChunkRemaining = left
                    }
                    continue
                }

                guard let lineEnd = chunkedScratch.range(of: crlf) else {
                    if chunkedScratch.count > 1024 {
                        throw PluginNetworkError.transportFailed("malformed_chunk_header")
                    }
                    return
                }
                let sizeBytes = chunkedScratch.subdata(in: chunkedScratch.startIndex..<lineEnd.lowerBound)
                chunkedScratch.removeSubrange(chunkedScratch.startIndex..<lineEnd.upperBound)
                guard let sizeLine = String(data: sizeBytes, encoding: .ascii) else {
                    throw PluginNetworkError.transportFailed("malformed_chunk_header")
                }
                let hexToken = sizeLine.split(separator: ";", maxSplits: 1).first?
                    .trimmingCharacters(in: .whitespaces) ?? ""
                guard !hexToken.isEmpty, let chunkSize = Int(hexToken, radix: 16), chunkSize >= 0 else {
                    throw PluginNetworkError.transportFailed("invalid_chunk_size")
                }
                if chunkSize == 0 {
                    awaitingChunkTrailers = true
                    continue
                }
                if bodyBuffer.count + chunkSize > maxResponseBytes {
                    throw PluginNetworkError.responseBodyTooLarge(bodyBuffer.count + chunkSize)
                }
                expectedChunkRemaining = chunkSize
            }
        }
    }
}

/// Minimal async byte-stream connection protocol so `IPPinnedPluginNetworkTransport` is 100% unit-testable
/// offline while production dials real IP-pinned `NWConnection` + `NWProtocolTLS` sockets (`P1-2`).
public protocol PinnedNetworkConnection: Sendable {
    func send(_ data: Data) async throws
    func receiveChunk(maxLength: Int) async throws -> Data?
    func close()
}

public protocol PinnedNetworkDialer: Sendable {
    func connect(
        pinnedIP: String,
        port: UInt16,
        useTLS: Bool,
        tlsServerName: String,
        timeoutSeconds: TimeInterval
    ) async throws -> any PinnedNetworkConnection
}

/// Real `Network.framework` IP-pinned dialer: connects directly to `pinnedIP` (never re-resolving DNS)
/// and configures `sec_protocol_options_set_tls_server_name` for TLS SNI + X.509 certificate hostname verification (`P1-2`).
public final class LiveNWConnectionPinnedDialer: PinnedNetworkDialer, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.weavepivot.pluginnetwork.pinned", qos: .userInitiated)

    public init() {}

    public func connect(
        pinnedIP: String,
        port: UInt16,
        useTLS: Bool,
        tlsServerName: String,
        timeoutSeconds: TimeInterval
    ) async throws -> any PinnedNetworkConnection {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw PluginNetworkError.invalidURL
        }

        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.connectionTimeout = max(1, Int(ceil(timeoutSeconds)))
        tcpOptions.noDelay = true

        let parameters: NWParameters
        if useTLS {
            let tlsOptions = NWProtocolTLS.Options()
            let secOptions = tlsOptions.securityProtocolOptions
            tlsServerName.withCString { cHost in
                sec_protocol_options_set_tls_server_name(secOptions, cHost)
            }
            sec_protocol_options_set_min_tls_protocol_version(secOptions, .TLSv12)
            parameters = NWParameters(tls: tlsOptions, tcp: tcpOptions)
        } else {
            parameters = NWParameters(tls: nil, tcp: tcpOptions)
        }
        parameters.prohibitExpensivePaths = false
        parameters.allowLocalEndpointReuse = false

        let connection = NWConnection(host: NWEndpoint.Host(pinnedIP), port: nwPort, using: parameters)
        try await waitUntilReady(connection, timeoutSeconds: timeoutSeconds)
        return LiveNWConnectionWrapper(connection: connection)
    }

    private func waitUntilReady(_ connection: NWConnection, timeoutSeconds: TimeInterval) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let finished = OSAllocatedUnfairLock(initialState: false)
                let timeoutTask = Task {
                    let ns = UInt64(max(0.2, timeoutSeconds) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: ns)
                    let shouldResume = finished.withLock { done -> Bool in
                        if done { return false }
                        done = true
                        return true
                    }
                    if shouldResume {
                        connection.stateUpdateHandler = nil
                        connection.cancel()
                        continuation.resume(throwing: PluginNetworkError.transportFailed("connect_timeout"))
                    }
                }

                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        timeoutTask.cancel()
                        let shouldResume = finished.withLock { done -> Bool in
                            if done { return false }
                            done = true
                            return true
                        }
                        if shouldResume {
                            connection.stateUpdateHandler = nil
                            continuation.resume()
                        }
                    case .failed(let error):
                        timeoutTask.cancel()
                        let shouldResume = finished.withLock { done -> Bool in
                            if done { return false }
                            done = true
                            return true
                        }
                        if shouldResume {
                            connection.stateUpdateHandler = nil
                            connection.cancel()
                            continuation.resume(throwing: PluginNetworkError.transportFailed(LogRedactor.redact(error.localizedDescription)))
                        }
                    case .cancelled:
                        timeoutTask.cancel()
                        let shouldResume = finished.withLock { done -> Bool in
                            if done { return false }
                            done = true
                            return true
                        }
                        if shouldResume {
                            connection.stateUpdateHandler = nil
                            continuation.resume(throwing: PluginNetworkError.cancelled)
                        }
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
            }
        } onCancel: {
            connection.cancel()
        }
    }
}

private final class LiveNWConnectionWrapper: PinnedNetworkConnection, @unchecked Sendable {
    private let connection: NWConnection

    init(connection: NWConnection) {
        self.connection = connection
    }

    deinit {
        connection.cancel()
    }

    func send(_ data: Data) async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connection.send(content: data, completion: .contentProcessed { error in
                    if let error {
                        continuation.resume(throwing: PluginNetworkError.transportFailed(LogRedactor.redact(error.localizedDescription)))
                    } else {
                        continuation.resume()
                    }
                })
            }
        } onCancel: {
            connection.cancel()
        }
    }

    func receiveChunk(maxLength: Int) async throws -> Data? {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data?, Error>) in
                connection.receive(minimumIncompleteLength: 1, maximumLength: maxLength) { content, _, isComplete, error in
                    if let error {
                        if case .posix(let code) = error, code == .ECANCELED {
                            continuation.resume(throwing: PluginNetworkError.cancelled)
                        } else {
                            continuation.resume(throwing: PluginNetworkError.transportFailed(LogRedactor.redact(error.localizedDescription)))
                        }
                        return
                    }
                    if let content, !content.isEmpty {
                        continuation.resume(returning: content)
                    } else if isComplete {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(returning: Data())
                    }
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    func close() {
        connection.cancel()
    }
}

/// Primary production transport that eliminates the DNS-rebinding TOCTOU window (`P1-2`):
/// connects directly to the IP already vetted by `PluginNetworkSecurityEvaluator`, preserves TLS SNI &
/// X.509 hostname verification, enforces manual hop-by-hop redirects with cross-origin secret stripping,
/// and aborts oversized responses mid-stream without OOM.
public final class IPPinnedPluginNetworkTransport: PluginNetworkTransport, @unchecked Sendable {
    public static let maxRedirects = 5
    private static let maxPinnedIPAttemptsPerHop = 4
    private static let receiveChunkBytes = 32 * 1024

    private let dialer: any PinnedNetworkDialer

    public init(dialer: any PinnedNetworkDialer = LiveNWConnectionPinnedDialer()) {
        self.dialer = dialer
    }

    public func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse {
        try await execute(
            request,
            resolvedHeaders: resolvedHeaders,
            secretHeaderNames: [],
            maxResponseBytes: maxResponseBytes,
            validateRedirect: validateRedirect
        )
    }

    public func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        secretHeaderNames: Set<String>,
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse {
        let fallbackTarget = ValidatedNetworkTarget(
            url: request.url,
            scheme: request.url.scheme?.lowercased() ?? "https",
            host: request.url.host?.lowercased() ?? "",
            port: UInt16(request.url.port ?? ((request.url.scheme?.lowercased() == "http") ? 80 : 443)),
            pinnedIPs: []
        )
        return try await execute(
            request,
            validatedTarget: fallbackTarget,
            resolvedHeaders: resolvedHeaders,
            secretHeaderNames: secretHeaderNames,
            maxResponseBytes: maxResponseBytes
        ) { nextURL, _ in
            let host = try validateRedirect(nextURL)
            return ValidatedNetworkTarget(
                url: nextURL,
                scheme: nextURL.scheme?.lowercased() ?? "https",
                host: host,
                port: UInt16(nextURL.port ?? ((nextURL.scheme?.lowercased() == "http") ? 80 : 443)),
                pinnedIPs: []
            )
        }
    }

    public func execute(
        _ request: PluginHTTPRequest,
        validatedTarget: ValidatedNetworkTarget,
        resolvedHeaders: [String: String],
        secretHeaderNames: Set<String>,
        maxResponseBytes: Int,
        validateRedirectTarget: @escaping PinnedRedirectValidator
    ) async throws -> PluginHTTPResponse {
        let startedAt = Date()
        let deadline = startedAt.addingTimeInterval(max(0.2, request.timeoutSeconds))
        let sensitiveNames = Set(secretHeaderNames.map { $0.lowercased() })
            .union(["authorization", "proxy-authorization", "cookie"])

        var currentTarget = validatedTarget
        var currentMethod = request.method
        var currentHeaders = resolvedHeaders
        var currentBody = request.body
        var redirectCount = 0

        while true {
            try Task.checkCancellation()
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                throw PluginNetworkError.transportFailed("request_timeout")
            }

            let parsed = try await executeSingleHop(
                method: currentMethod,
                target: currentTarget,
                headers: currentHeaders,
                body: currentBody,
                maxResponseBytes: maxResponseBytes,
                remainingTimeout: remaining
            )

            if isRedirectStatus(parsed.statusCode),
               let location = headerValue("location", in: parsed.headers),
               let nextURL = URL(string: location, relativeTo: currentTarget.url)?.absoluteURL {
                redirectCount += 1
                if redirectCount > Self.maxRedirects {
                    throw PluginNetworkError.transportFailed("too_many_redirects")
                }

                let previousTarget = currentTarget
                // Re-validate redirect hop (including single-shot DNS) off the cooperative pool (`P1-2`, `P1-3`).
                let nextTarget: ValidatedNetworkTarget = try await withCheckedThrowingContinuation { continuation in
                    DispatchQueue.global(qos: .utility).async {
                        do {
                            let validated = try validateRedirectTarget(nextURL, previousTarget.url)
                            continuation.resume(returning: validated)
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    }
                }

                if nextTarget.originKey != previousTarget.originKey {
                    currentHeaders = currentHeaders.filter { !sensitiveNames.contains($0.key.lowercased()) }
                }

                if parsed.statusCode == 303 || ((parsed.statusCode == 301 || parsed.statusCode == 302) && currentMethod != .get && currentMethod != .head) {
                    currentMethod = .get
                    currentBody = nil
                    currentHeaders = currentHeaders.filter {
                        let lowered = $0.key.lowercased()
                        return lowered != "content-type" && lowered != "content-length"
                    }
                }

                currentTarget = nextTarget
                continue
            }

            let durationMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
            return PluginHTTPResponse(
                statusCode: parsed.statusCode,
                headers: parsed.headers,
                body: parsed.body,
                finalHost: currentTarget.host,
                durationMs: durationMs
            )
        }
    }

    private func executeSingleHop(
        method: PluginHTTPMethod,
        target: ValidatedNetworkTarget,
        headers: [String: String],
        body: Data?,
        maxResponseBytes: Int,
        remainingTimeout: TimeInterval
    ) async throws -> PinnedHTTPWireCodec.ParsedResponse {
        let candidates = Array(target.pinnedIPs.prefix(Self.maxPinnedIPAttemptsPerHop))
        guard !candidates.isEmpty else {
            throw PluginNetworkError.transportFailed("dns_resolution_empty")
        }

        let wireRequest = try PinnedHTTPWireCodec.serializeRequest(
            method: method,
            target: target,
            headers: headers,
            body: body
        )

        let deadline = Date().addingTimeInterval(max(0.2, remainingTimeout))
        var lastConnectError: Error?
        var connection: (any PinnedNetworkConnection)?
        for ip in candidates {
            try Task.checkCancellation()
            let budget = deadline.timeIntervalSinceNow
            if budget <= 0 {
                throw PluginNetworkError.transportFailed("request_timeout")
            }
            let perAttemptTimeout = max(0.2, budget)
            do {
                connection = try await dialer.connect(
                    pinnedIP: ip,
                    port: target.port,
                    useTLS: target.scheme == "https",
                    tlsServerName: target.host,
                    timeoutSeconds: perAttemptTimeout
                )
                break
            } catch let err as PluginNetworkError {
                if case .cancelled = err { throw err }
                lastConnectError = err
            } catch {
                lastConnectError = error
            }
        }

        guard let activeConnection = connection else {
            if let netErr = lastConnectError as? PluginNetworkError {
                throw netErr
            }
            throw PluginNetworkError.transportFailed(LogRedactor.redact(lastConnectError?.localizedDescription ?? "connect_failed"))
        }
        defer { activeConnection.close() }

        let remainingAfterConnect = deadline.timeIntervalSinceNow
        if remainingAfterConnect <= 0 {
            throw PluginNetworkError.transportFailed("request_timeout")
        }
        let timedOut = OSAllocatedUnfairLock(initialState: false)
        let timeoutTask = Task {
            let ns = UInt64(max(0.05, remainingAfterConnect) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: ns)
            if !Task.isCancelled {
                timedOut.withLock { $0 = true }
                activeConnection.close()
            }
        }
        defer { timeoutTask.cancel() }

        do {
            try await activeConnection.send(wireRequest)

            var accumulator = PinnedHTTPWireCodec.ResponseAccumulator(
                method: method,
                maxResponseBytes: maxResponseBytes
            )
            while !accumulator.isComplete {
                if Date() >= deadline {
                    timedOut.withLock { $0 = true }
                    activeConnection.close()
                    throw PluginNetworkError.transportFailed("request_timeout")
                }
                try Task.checkCancellation()
                guard let chunk = try await activeConnection.receiveChunk(maxLength: Self.receiveChunkBytes) else {
                    if timedOut.withLock({ $0 }) {
                        throw PluginNetworkError.transportFailed("request_timeout")
                    }
                    return try accumulator.finishEOF()
                }
                if !chunk.isEmpty {
                    try accumulator.append(chunk)
                }
            }
            return try accumulator.parsedIfComplete() ?? accumulator.finishEOF()
        } catch let error as PluginNetworkError where timedOut.withLock({ $0 }) {
            if case .cancelled = error {
                throw PluginNetworkError.transportFailed("request_timeout")
            }
            if case .transportFailed = error {
                throw PluginNetworkError.transportFailed("request_timeout")
            }
            throw error
        }
    }

    private func isRedirectStatus(_ statusCode: Int) -> Bool {
        statusCode == 301 || statusCode == 302 || statusCode == 303 || statusCode == 307 || statusCode == 308
    }

    private func headerValue(_ lowercasedName: String, in headers: [String: String]) -> String? {
        for (key, value) in headers where key.lowercased() == lowercasedName {
            return value
        }
        return nil
    }
}

/// Production transport backed by a single `URLSessionConfiguration.ephemeral` session (zero cookies, zero cache, zero credential persistence).
public final class LiveURLSessionPluginNetworkTransport: PluginNetworkTransport, @unchecked Sendable {
    private let session: URLSession

    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = PluginNetworkGateway.maxTimeoutSeconds
        config.timeoutIntervalForResource = PluginNetworkGateway.maxTimeoutSeconds
        self.session = URLSession(configuration: config)
    }

    deinit {
        session.invalidateAndCancel()
    }

    public func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse {
        try await execute(
            request,
            resolvedHeaders: resolvedHeaders,
            secretHeaderNames: [],
            maxResponseBytes: maxResponseBytes,
            validateRedirect: validateRedirect
        )
    }

    public func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        secretHeaderNames: Set<String>,
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.timeoutInterval = request.timeoutSeconds
        urlRequest.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        urlRequest.httpShouldHandleCookies = false
        for (name, value) in resolvedHeaders {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        urlRequest.httpBody = request.body

        let delegate = RedirectGuardTaskDelegate(
            initialURL: request.url,
            secretHeaderNames: secretHeaderNames,
            validateRedirect: validateRedirect
        )

        let startedAt = Date()
        do {
            // Stream response bytes so an oversized body aborts immediately without OOM (`P1-2`).
            let (asyncBytes, response) = try await session.bytes(for: urlRequest, delegate: delegate)
            if let blocked = delegate.blockedError {
                throw blocked
            }
            guard let http = response as? HTTPURLResponse else {
                throw PluginNetworkError.transportFailed("non_http_response")
            }
            if http.expectedContentLength > 0, http.expectedContentLength > Int64(maxResponseBytes) {
                throw PluginNetworkError.responseBodyTooLarge(Int(min(http.expectedContentLength, Int64(Int.max))))
            }

            var data = Data()
            if http.expectedContentLength > 0 {
                data.reserveCapacity(min(Int(http.expectedContentLength), maxResponseBytes))
            }
            var chunk: [UInt8] = []
            chunk.reserveCapacity(16 * 1024)
            for try await byte in asyncBytes {
                chunk.append(byte)
                if chunk.count >= 16 * 1024 {
                    if data.count + chunk.count > maxResponseBytes {
                        throw PluginNetworkError.responseBodyTooLarge(data.count + chunk.count)
                    }
                    data.append(contentsOf: chunk)
                    chunk.removeAll(keepingCapacity: true)
                }
            }
            if !chunk.isEmpty {
                if data.count + chunk.count > maxResponseBytes {
                    throw PluginNetworkError.responseBodyTooLarge(data.count + chunk.count)
                }
                data.append(contentsOf: chunk)
            }
            if let blocked = delegate.blockedError {
                throw blocked
            }

            var responseHeaders: [String: String] = [:]
            for (k, v) in http.allHeaderFields {
                responseHeaders[String(describing: k)] = String(describing: v)
            }
            let elapsedMs = max(0, Int(Date().timeIntervalSince(startedAt) * 1000))
            let finalHost = http.url?.host?.lowercased() ?? delegate.currentHost
            return PluginHTTPResponse(
                statusCode: http.statusCode,
                headers: responseHeaders,
                body: data,
                finalHost: finalHost,
                durationMs: elapsedMs
            )
        } catch let networkError as PluginNetworkError {
            throw networkError
        } catch is CancellationError {
            if let blocked = delegate.blockedError {
                throw blocked
            }
            throw PluginNetworkError.cancelled
        } catch let urlError as URLError where urlError.code == .cancelled {
            if let blocked = delegate.blockedError {
                throw blocked
            }
            throw PluginNetworkError.cancelled
        } catch {
            if let blocked = delegate.blockedError {
                throw blocked
            }
            throw PluginNetworkError.transportFailed(error.localizedDescription)
        }
    }
}

private final class RedirectGuardTaskDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private struct Origin: Equatable {
        let scheme: String
        let host: String
        let port: Int
    }

    private struct State {
        var currentURL: URL
        var currentOrigin: Origin
        var redirectCount: Int = 0
        var blockedError: PluginNetworkError?
    }

    private let maxRedirects = 5
    private let secretHeaderNames: Set<String>
    private let validateRedirect: PluginNetworkTransport.RedirectValidator
    private let state: OSAllocatedUnfairLock<State>

    init(
        initialURL: URL,
        secretHeaderNames: Set<String>,
        validateRedirect: @escaping PluginNetworkTransport.RedirectValidator
    ) {
        self.secretHeaderNames = Set(secretHeaderNames.map { $0.lowercased() })
        self.validateRedirect = validateRedirect
        let initialOrigin = Self.origin(for: initialURL)
        self.state = OSAllocatedUnfairLock(initialState: State(currentURL: initialURL, currentOrigin: initialOrigin))
    }

    private static func origin(for url: URL) -> Origin {
        let scheme = url.scheme?.lowercased() ?? ""
        let host = url.host?.lowercased() ?? ""
        let defaultPort = scheme == "https" ? 443 : 80
        return Origin(scheme: scheme, host: host, port: url.port ?? defaultPort)
    }

    var blockedError: PluginNetworkError? {
        state.withLock { $0.blockedError }
    }

    var currentHost: String {
        state.withLock { $0.currentOrigin.host }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        _ = session
        _ = response
        guard let nextURL = request.url else {
            state.withLock { $0.blockedError = .invalidURL }
            completionHandler(nil)
            task.cancel()
            return
        }

        let (exceededHops, previousURL) = state.withLock { s -> (Bool, URL) in
            s.redirectCount += 1
            return (s.redirectCount > maxRedirects, s.currentURL)
        }
        if exceededHops {
            state.withLock { $0.blockedError = .transportFailed("too_many_redirects") }
            completionHandler(nil)
            task.cancel()
            return
        }

        // Enforce scheme-downgrade and public->loopback redirect blocking before target validation (`P1-14`).
        let previousScheme = previousURL.scheme?.lowercased() ?? ""
        let nextScheme = nextURL.scheme?.lowercased() ?? ""
        if previousScheme == "https" && nextScheme == "http" {
            state.withLock { $0.blockedError = .httpsRequired }
            completionHandler(nil)
            task.cancel()
            return
        }
        let prevHostRaw = previousURL.host?.lowercased() ?? ""
        let nextHostRaw = nextURL.host?.lowercased() ?? ""
        if !prevHostRaw.isEmpty,
           !PluginNetworkSecurityEvaluator.isLoopbackHost(prevHostRaw),
           PluginNetworkSecurityEvaluator.isLoopbackHost(nextHostRaw) {
            state.withLock { $0.blockedError = .redirectToUnauthorizedHost(nextHostRaw) }
            completionHandler(nil)
            task.cancel()
            return
        }

        do {
            let nextHost = try validateRedirect(nextURL)
            let nextOrigin = Origin(
                scheme: nextScheme,
                host: nextHost,
                port: nextURL.port ?? (nextScheme == "https" ? 443 : 80)
            )
            let previousOrigin = state.withLock { s -> Origin in
                let prev = s.currentOrigin
                s.currentURL = nextURL
                s.currentOrigin = nextOrigin
                return prev
            }
            var sanitized = request
            sanitized.httpShouldHandleCookies = false
            // Never forward Authorization, Cookie, or ANY Keychain-injected secret header across origins (`P1-1`).
            if nextOrigin != previousOrigin {
                sanitized.setValue(nil, forHTTPHeaderField: "Authorization")
                sanitized.setValue(nil, forHTTPHeaderField: "Proxy-Authorization")
                sanitized.setValue(nil, forHTTPHeaderField: "Cookie")
                if let existingHeaders = sanitized.allHTTPHeaderFields {
                    for headerName in existingHeaders.keys where secretHeaderNames.contains(headerName.lowercased()) {
                        sanitized.setValue(nil, forHTTPHeaderField: headerName)
                    }
                }
            }
            completionHandler(sanitized)
        } catch let error as PluginNetworkError {
            state.withLock { $0.blockedError = error }
            completionHandler(nil)
            task.cancel()
        } catch {
            state.withLock { $0.blockedError = .redirectToUnauthorizedHost(nextURL.host?.lowercased() ?? "unknown") }
            completionHandler(nil)
            task.cancel()
        }
    }
}

// MARK: - Single Host-Mediated Plugin Network Gateway (`ADR-026`)

/// Single audited outbound HTTP gateway for all WeavePivot plugins (`ADR-026`, `BKD-04`).
/// Enforces default-OFF per-plugin authorization, declarative domain allowlists, anti-SSRF, redirect re-validation,
/// Mist Shield & Safe Mode gating, body/timeout/rate quotas, Keychain header secret injection, and redacted audit logging.
public actor PluginNetworkGateway {
    public static let maxRequestBodyBytes = 1 * 1024 * 1024   // 1 MB
    public static let maxResponseBodyBytes = 5 * 1024 * 1024  // 5 MB
    public static let maxTimeoutSeconds: TimeInterval = 15
    public static let maxRequestsPerMinute = 30
    public static let maxAuditEntriesPerPlugin = 20

    private let secretStore: PluginSecretStore
    private let transport: any PluginNetworkTransport
    private let dnsResolver: PluginNetworkSecurityEvaluator.DNSResolver
    private let clock: @Sendable () -> Date

    private var authorizations: [String: PluginNetworkAuthorization] = [:]
    private var policies: [String: PluginNetworkPolicy] = [:]
    private var isMistShieldActive: Bool = false
    private var isSafeModeActive: Bool = false
    private var rateTimestamps: [String: [Date]] = [:]
    private var auditEntriesByPlugin: [String: [PluginNetworkAuditEntry]] = [:]
    private var activeTasks: [String: [UUID: Task<PluginHTTPResponse, Error>]] = [:]

    public init(
        secretStore: PluginSecretStore,
        transport: any PluginNetworkTransport = IPPinnedPluginNetworkTransport(),
        dnsResolver: @escaping PluginNetworkSecurityEvaluator.DNSResolver = PluginNetworkSecurityEvaluator.resolveHostIPs,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.secretStore = secretStore
        self.transport = transport
        self.dnsResolver = dnsResolver
        self.clock = clock
    }

    // MARK: - Policy, Authorization & Runtime State Management

    public func configure(authorizations: [String: PluginNetworkAuthorization]) {
        self.authorizations = authorizations
    }

    public func registerPolicy(_ policy: PluginNetworkPolicy?, for pluginID: String) {
        if let policy {
            policies[pluginID] = policy
        } else {
            policies.removeValue(forKey: pluginID)
        }
    }

    public func authorization(for pluginID: String) -> PluginNetworkAuthorization {
        authorizations[pluginID] ?? .defaultOffline
    }

    public func setAuthorization(_ authorization: PluginNetworkAuthorization, for pluginID: String) {
        authorizations[pluginID] = authorization
        if !authorization.isEnabled {
            cancelAllRequests(for: pluginID)
        }
    }

    public func setMistShieldActive(_ active: Bool) {
        isMistShieldActive = active
        if active {
            for (pluginID, auth) in authorizations where auth.blockUnderMistShield {
                cancelAllRequests(for: pluginID)
            }
        }
    }

    public func setSafeModeActive(_ active: Bool) {
        isSafeModeActive = active
        if active {
            cancelAllRequests()
        }
    }

    public func cancelAllRequests(for pluginID: String) {
        guard let tasks = activeTasks.removeValue(forKey: pluginID) else { return }
        for task in tasks.values {
            task.cancel()
        }
    }

    public func cancelAllRequests() {
        let all = activeTasks
        activeTasks.removeAll()
        for tasks in all.values {
            for task in tasks.values {
                task.cancel()
            }
        }
    }

    /// Removes all in-memory authorization, policy, quota, and audit state when an external plugin is uninstalled.
    public func removeState(for pluginID: String) {
        cancelAllRequests(for: pluginID)
        authorizations.removeValue(forKey: pluginID)
        policies.removeValue(forKey: pluginID)
        rateTimestamps.removeValue(forKey: pluginID)
        auditEntriesByPlugin.removeValue(forKey: pluginID)
    }

    public func auditEntries(for pluginID: String) -> [PluginNetworkAuditEntry] {
        auditEntriesByPlugin[pluginID] ?? []
    }

    public func clearAuditEntries(for pluginID: String) {
        auditEntriesByPlugin.removeValue(forKey: pluginID)
    }

    // MARK: - Scoped Broker Factory

    nonisolated public func broker(for pluginID: String, policy: PluginNetworkPolicy?) -> any PluginNetworkBroker {
        ScopedPluginNetworkBroker(pluginID: pluginID, policy: policy, gateway: self)
    }

    // MARK: - Authorized Request Execution

    internal func isNetworkEnabled(for pluginID: String) -> Bool {
        guard !isSafeModeActive else { return false }
        let auth = authorizations[pluginID] ?? .defaultOffline
        if auth.blockUnderMistShield && isMistShieldActive {
            return false
        }
        return auth.isEnabled
    }

    internal func approvedHosts(for pluginID: String, policyOverride: PluginNetworkPolicy? = nil) -> Set<String> {
        let auth = authorizations[pluginID] ?? .defaultOffline
        return auth.effectiveAllowedHosts(policy: policyOverride ?? policies[pluginID])
    }

    public func send(
        _ request: PluginHTTPRequest,
        pluginID: String,
        policyOverride: PluginNetworkPolicy? = nil
    ) async throws -> PluginHTTPResponse {
        let now = clock()
        let auditHost = request.url.host?.lowercased() ?? "invalid"
        let requestBytes = request.body?.count ?? 0

        if isSafeModeActive {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: auditHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "safe_mode",
                timestamp: now
            )
            throw PluginNetworkError.safeModeBlocked
        }

        let auth = authorizations[pluginID] ?? .defaultOffline
        guard auth.isEnabled else {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: auditHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "disabled",
                timestamp: now
            )
            throw PluginNetworkError.networkDisabledByUser
        }

        if auth.blockUnderMistShield && isMistShieldActive {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: auditHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "mist_shield",
                timestamp: now
            )
            throw PluginNetworkError.blockedByMistShield
        }

        if auth.foregroundOnly && !request.isUserInitiated {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: auditHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "background_disallowed",
                timestamp: now
            )
            throw PluginNetworkError.backgroundRequestDisallowed
        }

        if requestBytes > Self.maxRequestBodyBytes {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: auditHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "request_body_too_large",
                timestamp: now
            )
            throw PluginNetworkError.requestBodyTooLarge(requestBytes)
        }

        // Sliding 60-second rate limit per plugin — reserve slot BEFORE suspension points (`P1-3`).
        let windowCutoff = now.addingTimeInterval(-60)
        var timestamps = (rateTimestamps[pluginID] ?? []).filter { $0 > windowCutoff }
        if timestamps.count >= Self.maxRequestsPerMinute {
            rateTimestamps[pluginID] = timestamps
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: auditHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "rate_limit",
                timestamp: now
            )
            throw PluginNetworkError.rateLimitExceeded
        }
        timestamps.append(now)
        rateTimestamps[pluginID] = timestamps
        var rateReservationConsumed = false
        defer {
            if !rateReservationConsumed, var current = rateTimestamps[pluginID],
               let idx = current.lastIndex(of: now) {
                current.remove(at: idx)
                rateTimestamps[pluginID] = current
            }
        }

        let policy = policyOverride ?? policies[pluginID]
        let dnsResolver = self.dnsResolver
        let validatedTarget: ValidatedNetworkTarget
        do {
            // Run single-shot DNS lookup (`getaddrinfo`) + anti-SSRF off the Swift cooperative thread pool (`P1-2`, `P1-3`).
            validatedTarget = try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    do {
                        let target = try PluginNetworkSecurityEvaluator.validateAndResolveTargetURL(
                            request.url,
                            authorization: auth,
                            policy: policy,
                            isRedirect: false,
                            dnsResolver: dnsResolver
                        )
                        continuation.resume(returning: target)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } catch let error as PluginNetworkError {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: auditHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: auditReason(for: error),
                timestamp: now
            )
            throw error
        }
        let validatedHost = validatedTarget.host

        // Resolve Keychain `{{secret:<key>}}` templates ONLY after URL/domain/SSRF checks succeed.
        let resolvedHeaders: [String: String]
        let secretHeaderNames: Set<String>
        do {
            let resolution = try await secretStore.resolveHeaderTemplatesWithMetadata(request.headers, pluginID: pluginID)
            resolvedHeaders = resolution.headers
            secretHeaderNames = resolution.secretHeaderNames
        } catch let error as PluginNetworkError {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: validatedHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: auditReason(for: error),
                timestamp: now
            )
            throw error
        }

        // Re-check dynamic kill switches after suspension points so Safe Mode / Mist Shield / disable cannot be raced (`P1-3`).
        if isSafeModeActive {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: validatedHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "safe_mode",
                timestamp: clock()
            )
            throw PluginNetworkError.safeModeBlocked
        }
        let currentAuth = authorizations[pluginID] ?? .defaultOffline
        guard currentAuth.isEnabled else {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: validatedHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "disabled",
                timestamp: clock()
            )
            throw PluginNetworkError.networkDisabledByUser
        }
        if currentAuth.blockUnderMistShield && isMistShieldActive {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: validatedHost,
                requestBytes: requestBytes,
                outcome: .blocked,
                reason: "mist_shield",
                timestamp: clock()
            )
            throw PluginNetworkError.blockedByMistShield
        }

        rateReservationConsumed = true

        let clampedTimeout = min(max(1, request.timeoutSeconds), Self.maxTimeoutSeconds)
        let boundedRequest = PluginHTTPRequest(
            url: request.url,
            method: request.method,
            headers: request.headers,
            body: request.body,
            timeoutSeconds: clampedTimeout,
            isUserInitiated: request.isUserInitiated
        )

        let transport = self.transport
        let taskID = UUID()
        let task = Task<PluginHTTPResponse, Error> {
            try await transport.execute(
                boundedRequest,
                validatedTarget: validatedTarget,
                resolvedHeaders: resolvedHeaders,
                secretHeaderNames: secretHeaderNames,
                maxResponseBytes: Self.maxResponseBodyBytes
            ) { redirectURL, previousURL in
                try PluginNetworkSecurityEvaluator.validateAndResolveTargetURL(
                    redirectURL,
                    authorization: currentAuth,
                    policy: policy,
                    isRedirect: true,
                    previousURL: previousURL,
                    dnsResolver: dnsResolver
                )
            }
        }
        var pluginTasks = activeTasks[pluginID] ?? [:]
        pluginTasks[taskID] = task
        activeTasks[pluginID] = pluginTasks

        defer {
            activeTasks[pluginID]?.removeValue(forKey: taskID)
            if activeTasks[pluginID]?.isEmpty == true {
                activeTasks.removeValue(forKey: pluginID)
            }
        }

        let startedAt = clock()
        do {
            let response = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            if response.body.count > Self.maxResponseBodyBytes {
                let err = PluginNetworkError.responseBodyTooLarge(response.body.count)
                recordAudit(
                    pluginID: pluginID,
                    method: request.method,
                    host: response.finalHost.isEmpty ? validatedHost : response.finalHost,
                    statusCode: response.statusCode,
                    requestBytes: requestBytes,
                    responseBytes: response.body.count,
                    durationMs: response.durationMs,
                    outcome: .blocked,
                    reason: auditReason(for: err),
                    timestamp: clock()
                )
                throw err
            }
            let durationMs = response.durationMs > 0
                ? response.durationMs
                : max(0, Int(clock().timeIntervalSince(startedAt) * 1000))
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: response.finalHost.isEmpty ? validatedHost : response.finalHost,
                statusCode: response.statusCode,
                requestBytes: requestBytes,
                responseBytes: response.body.count,
                durationMs: durationMs,
                outcome: .allowed,
                reason: nil,
                timestamp: clock()
            )
            return response
        } catch let error as PluginNetworkError {
            let outcome: PluginNetworkAuditOutcome = switch error {
            case .transportFailed, .cancelled:
                .failed
            default:
                .blocked
            }
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: validatedHost,
                requestBytes: requestBytes,
                durationMs: max(0, Int(clock().timeIntervalSince(startedAt) * 1000)),
                outcome: outcome,
                reason: auditReason(for: error),
                timestamp: clock()
            )
            throw error
        } catch is CancellationError {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: validatedHost,
                requestBytes: requestBytes,
                durationMs: max(0, Int(clock().timeIntervalSince(startedAt) * 1000)),
                outcome: .failed,
                reason: "cancelled",
                timestamp: clock()
            )
            throw PluginNetworkError.cancelled
        } catch {
            recordAudit(
                pluginID: pluginID,
                method: request.method,
                host: validatedHost,
                requestBytes: requestBytes,
                durationMs: max(0, Int(clock().timeIntervalSince(startedAt) * 1000)),
                outcome: .failed,
                reason: "transport_failed",
                timestamp: clock()
            )
            throw PluginNetworkError.transportFailed(error.localizedDescription)
        }
    }

    private func recordAudit(
        pluginID: String,
        method: PluginHTTPMethod,
        host: String,
        statusCode: Int? = nil,
        requestBytes: Int = 0,
        responseBytes: Int = 0,
        durationMs: Int = 0,
        outcome: PluginNetworkAuditOutcome,
        reason: String?,
        timestamp: Date
    ) {
        let entry = PluginNetworkAuditEntry(
            timestamp: timestamp,
            pluginID: pluginID,
            method: method,
            host: host,
            statusCode: statusCode,
            requestBytes: requestBytes,
            responseBytes: responseBytes,
            durationMs: durationMs,
            outcome: outcome,
            reason: reason
        )
        var entries = auditEntriesByPlugin[pluginID] ?? []
        entries.insert(entry, at: 0)
        if entries.count > Self.maxAuditEntriesPerPlugin {
            entries.removeSubrange(Self.maxAuditEntriesPerPlugin..<entries.count)
        }
        auditEntriesByPlugin[pluginID] = entries
    }

    private func auditReason(for error: PluginNetworkError) -> String {
        switch error {
        case .networkDisabledByUser: "disabled"
        case .safeModeBlocked: "safe_mode"
        case .blockedByMistShield: "mist_shield"
        case .backgroundRequestDisallowed: "background_disallowed"
        case .invalidURL: "invalid_url"
        case .httpsRequired: "https_required"
        case .domainNotAuthorized: "domain_not_authorized"
        case .ssrfBlocked: "ssrf_blocked"
        case .redirectToUnauthorizedHost: "redirect_blocked"
        case .requestBodyTooLarge: "request_body_too_large"
        case .responseBodyTooLarge: "response_body_too_large"
        case .rateLimitExceeded: "rate_limit"
        case .secretNotFound: "secret_not_found"
        case .cancelled: "cancelled"
        case .transportFailed: "transport_failed"
        }
    }
}

private struct ScopedPluginNetworkBroker: PluginNetworkBroker {
    let pluginID: String
    let policy: PluginNetworkPolicy?
    let gateway: PluginNetworkGateway

    func send(_ request: PluginHTTPRequest) async throws -> PluginHTTPResponse {
        try await gateway.send(request, pluginID: pluginID, policyOverride: policy)
    }

    func isNetworkEnabled() async -> Bool {
        await gateway.isNetworkEnabled(for: pluginID)
    }

    func approvedHosts() async -> Set<String> {
        await gateway.approvedHosts(for: pluginID, policyOverride: policy)
    }
}
