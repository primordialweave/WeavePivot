import Foundation

// MARK: - Plugin Declarative Network Policy & Authorization (`ADR-026`)

/// A single outbound host declared in a plugin's `manifest.json` (`networkPolicy.domains`).
/// Wildcards (`*`) are strictly forbidden; every target host must be explicitly declared and user-approved.
public struct PluginNetworkDomainDeclaration: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let host: String
    public let reasonKey: String

    public var id: String {
        normalizedHost ?? host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var normalizedHost: String? {
        PluginNetworkPolicy.normalizeDeclaredDomain(host)
    }

    public init(host: String, reasonKey: String) {
        self.host = host
        self.reasonKey = reasonKey
    }
}

/// Declarative outbound network contract attached to `PluginManifest` (`ADR-026`).
/// Declaring a policy never grants network access by itself; all plugins default to offline (`isEnabled = false`).
public struct PluginNetworkPolicy: Codable, Sendable, Equatable {
    public let domains: [PluginNetworkDomainDeclaration]
    public let allowLocalhost: Bool
    public let allowUserCustomEndpoints: Bool

    public var normalizedDeclaredHosts: Set<String> {
        Set(domains.compactMap(\.normalizedHost))
    }

    public init(
        domains: [PluginNetworkDomainDeclaration] = [],
        allowLocalhost: Bool = false,
        allowUserCustomEndpoints: Bool = false
    ) {
        self.domains = domains
        self.allowLocalhost = allowLocalhost
        self.allowUserCustomEndpoints = allowUserCustomEndpoints
    }

    enum CodingKeys: String, CodingKey {
        case domains
        case allowLocalhost
        case allowUserCustomEndpoints
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.domains = try container.decodeIfPresent([PluginNetworkDomainDeclaration].self, forKey: .domains) ?? []
        self.allowLocalhost = try container.decodeIfPresent(Bool.self, forKey: .allowLocalhost) ?? false
        self.allowUserCustomEndpoints = try container.decodeIfPresent(Bool.self, forKey: .allowUserCustomEndpoints) ?? false
    }

    /// Returns true if the raw host string attempts wildcard matching (`*`).
    public static func containsWildcard(_ raw: String) -> Bool {
        raw.contains("*")
    }

    /// Validates and normalizes an explicitly declared DNS domain (rejects wildcards, schemes, paths, ports, IP literals, and single-label intranet names).
    public static func normalizeDeclaredDomain(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, !trimmed.contains("*") else { return nil }
        if trimmed.hasSuffix(".") {
            trimmed.removeLast()
        }
        guard !trimmed.isEmpty, trimmed.count <= 253 else { return nil }
        let forbidden = CharacterSet(charactersIn: ":/?#[]@ \t\r\n")
        guard trimmed.rangeOfCharacter(from: forbidden) == nil else { return nil }

        let labels = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2 else { return nil }

        let allowedChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        var allNumericLabels = true
        for label in labels {
            guard !label.isEmpty, label.count <= 63 else { return nil }
            guard !label.hasPrefix("-"), !label.hasSuffix("-") else { return nil }
            guard label.unicodeScalars.allSatisfy({ allowedChars.contains($0) }) else { return nil }
            if !label.allSatisfy(\.isNumber) {
                allNumericLabels = false
            }
        }
        // Reject raw IPv4 literals in manifest declarations; loopback uses `allowLocalhost`, private IPs are blocked.
        guard !allNumericLabels else { return nil }
        return trimmed
    }

    /// Extracts and normalizes the hostname from a user-supplied custom endpoint (either a full URL or a bare host).
    public static func normalizeCustomEndpointHost(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("*") else { return nil }

        let candidateString: String
        if trimmed.contains("://") {
            candidateString = trimmed
        } else {
            candidateString = "https://\(trimmed)"
        }
        guard let components = URLComponents(string: candidateString),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              var host = components.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        if host.hasSuffix(".") {
            host.removeLast()
        }
        guard !host.isEmpty, !host.contains("*"), host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return nil
        }
        return host
    }
}

/// User-controlled per-plugin outbound network authorization persisted in `PersistedPreferences` (`ADR-026`).
/// Strictly defaults to completely offline (`isEnabled == false`, empty allowlist).
public struct PluginNetworkAuthorization: Codable, Sendable, Equatable {
    public var isEnabled: Bool
    public var approvedDomains: Set<String>
    public var customEndpoints: [String]
    public var allowLocalhost: Bool
    public var blockUnderMistShield: Bool
    public var foregroundOnly: Bool

    public static let defaultOffline = PluginNetworkAuthorization()

    public init(
        isEnabled: Bool = false,
        approvedDomains: Set<String> = [],
        customEndpoints: [String] = [],
        allowLocalhost: Bool = false,
        blockUnderMistShield: Bool = true,
        foregroundOnly: Bool = true
    ) {
        self.isEnabled = isEnabled
        self.approvedDomains = Set(approvedDomains.compactMap { PluginNetworkPolicy.normalizeDeclaredDomain($0) })
        self.customEndpoints = customEndpoints
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        self.allowLocalhost = allowLocalhost
        self.blockUnderMistShield = blockUnderMistShield
        self.foregroundOnly = foregroundOnly
    }

    enum CodingKeys: String, CodingKey {
        case isEnabled
        case approvedDomains
        case customEndpoints
        case allowLocalhost
        case blockUnderMistShield
        case foregroundOnly
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        let approvedDomains = try container.decodeIfPresent(Set<String>.self, forKey: .approvedDomains) ?? []
        let customEndpoints = try container.decodeIfPresent([String].self, forKey: .customEndpoints) ?? []
        let allowLocalhost = try container.decodeIfPresent(Bool.self, forKey: .allowLocalhost) ?? false
        let blockUnderMistShield = try container.decodeIfPresent(Bool.self, forKey: .blockUnderMistShield) ?? true
        let foregroundOnly = try container.decodeIfPresent(Bool.self, forKey: .foregroundOnly) ?? true
        self.init(
            isEnabled: isEnabled,
            approvedDomains: approvedDomains,
            customEndpoints: customEndpoints,
            allowLocalhost: allowLocalhost,
            blockUnderMistShield: blockUnderMistShield,
            foregroundOnly: foregroundOnly
        )
    }

    /// Lowercased normalized hosts derived from `customEndpoints`.
    public var normalizedCustomEndpointHosts: Set<String> {
        Set(customEndpoints.compactMap { PluginNetworkPolicy.normalizeCustomEndpointHost($0) })
    }

    /// Effective outbound host allowlist after intersecting user approvals with the manifest policy.
    public func effectiveAllowedHosts(policy: PluginNetworkPolicy?) -> Set<String> {
        guard isEnabled else { return [] }
        let declared = policy?.normalizedDeclaredHosts ?? []
        var allowed = approvedDomains.intersection(declared)
        if policy?.allowUserCustomEndpoints == true {
            allowed.formUnion(normalizedCustomEndpointHosts)
        }
        return allowed
    }
}

// MARK: - HTTP Request / Response / Audit Models (`ADR-026`)

public enum PluginHTTPMethod: String, Codable, Sendable, Equatable, CaseIterable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
    case head = "HEAD"
}

public struct PluginHTTPRequest: Codable, Sendable, Equatable {
    public let url: URL
    public let method: PluginHTTPMethod
    public let headers: [String: String]
    public let body: Data?
    public let timeoutSeconds: TimeInterval
    public let isUserInitiated: Bool

    public init(
        url: URL,
        method: PluginHTTPMethod = .get,
        headers: [String: String] = [:],
        body: Data? = nil,
        timeoutSeconds: TimeInterval = 15,
        isUserInitiated: Bool = true
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.timeoutSeconds = timeoutSeconds
        self.isUserInitiated = isUserInitiated
    }
}

public struct PluginHTTPResponse: Codable, Sendable, Equatable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data
    public let finalHost: String
    public let durationMs: Int

    public var bodyUTF8: String? {
        String(data: body, encoding: .utf8)
    }

    public init(
        statusCode: Int,
        headers: [String: String] = [:],
        body: Data = Data(),
        finalHost: String,
        durationMs: Int = 0
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
        self.finalHost = finalHost
        self.durationMs = max(0, durationMs)
    }
}

public enum PluginNetworkError: Error, Equatable, Sendable, LocalizedError {
    case networkDisabledByUser
    case safeModeBlocked
    case blockedByMistShield
    case backgroundRequestDisallowed
    case invalidURL
    case httpsRequired
    case domainNotAuthorized(String)
    case ssrfBlocked(String)
    case redirectToUnauthorizedHost(String)
    case requestBodyTooLarge(Int)
    case responseBodyTooLarge(Int)
    case rateLimitExceeded
    case secretNotFound(String)
    case cancelled
    case transportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .networkDisabledByUser:
            "Network access is disabled for this plugin."
        case .safeModeBlocked:
            "Plugin network access is disabled while Safe Mode is active."
        case .blockedByMistShield:
            "Plugin network access is paused while Mist Shield is active."
        case .backgroundRequestDisallowed:
            "Background plugin network requests are blocked by user policy."
        case .invalidURL:
            "The requested URL is invalid."
        case .httpsRequired:
            "HTTPS is required for outbound plugin requests."
        case .domainNotAuthorized(let host):
            "Host '\(host)' is not authorized for this plugin."
        case .ssrfBlocked(let target):
            "Request to private or reserved address '\(target)' was blocked."
        case .redirectToUnauthorizedHost(let host):
            "Redirect to unauthorized host '\(host)' was blocked."
        case .requestBodyTooLarge(let bytes):
            "Request body (\(bytes) bytes) exceeds the 1 MB limit."
        case .responseBodyTooLarge(let bytes):
            "Response body (\(bytes) bytes) exceeds the 5 MB limit."
        case .rateLimitExceeded:
            "Plugin outbound request rate limit exceeded."
        case .secretNotFound(let key):
            "Referenced plugin secret '\(key)' was not found."
        case .cancelled:
            "Plugin network request was cancelled."
        case .transportFailed(let reason):
            "Network transport failed: \(reason)"
        }
    }
}

public enum PluginNetworkAuditOutcome: String, Codable, Sendable, Equatable {
    case allowed
    case blocked
    case failed
}

/// Redacted, in-memory-only network audit record (`ADR-026`).
/// Never stores URL paths, query strings, request/response headers, Authorization tokens, or payload bodies.
public struct PluginNetworkAuditEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let timestamp: Date
    public let pluginID: String
    public let method: PluginHTTPMethod
    public let host: String
    public let statusCode: Int?
    public let requestBytes: Int
    public let responseBytes: Int
    public let durationMs: Int
    public let outcome: PluginNetworkAuditOutcome
    public let reason: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        pluginID: String,
        method: PluginHTTPMethod,
        host: String,
        statusCode: Int? = nil,
        requestBytes: Int = 0,
        responseBytes: Int = 0,
        durationMs: Int = 0,
        outcome: PluginNetworkAuditOutcome,
        reason: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.pluginID = pluginID
        self.method = method
        self.host = host
        self.statusCode = statusCode
        self.requestBytes = max(0, requestBytes)
        self.responseBytes = max(0, responseBytes)
        self.durationMs = max(0, durationMs)
        self.outcome = outcome
        self.reason = reason
    }
}

public enum PluginSecretError: Error, Equatable, Sendable {
    case invalidKey(String)
    case emptyValue
    case invalidValue
    case storageFailure(Int32)
}

// MARK: - Host-Mediated Network & Secret Broker Protocols (`ADR-026`)

/// Capability-gated and user-opt-in outbound HTTP broker (`PluginCapability.networkOutbound`).
/// All requests pass through the host's single audited `PluginNetworkGateway` (`BKD-04`).
public protocol PluginNetworkBroker: Sendable {
    func send(_ request: PluginHTTPRequest) async throws -> PluginHTTPResponse
    func isNetworkEnabled() async -> Bool
    func approvedHosts() async -> Set<String>
}

/// Per-plugin Keychain secret broker (`ADR-026`).
/// Deliberately omits raw secret read APIs: plugins reference secrets inside authorized HTTP headers
/// via `{{secret:<key>}}`, which the host injects only after domain & SSRF checks pass.
public protocol PluginSecretBroker: Sendable {
    func hasSecret(forKey key: String) async -> Bool
    func setSecret(_ value: String, forKey key: String) async throws
    func deleteSecret(forKey key: String) async throws
    func listSecretKeys() async -> [String]
}
