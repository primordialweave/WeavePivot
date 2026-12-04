import Foundation

// MARK: - Signed Plugin Catalog & Bundle Integrity Models (`ADR-026` Phase 3)

/// Trust provenance declared by an Ed25519-signed offline plugin catalog entry.
public enum PluginCatalogTrustTier: String, Codable, Sendable, Equatable, CaseIterable {
    case officialCurated
    case communityVerified

    public var localizationKey: String {
        switch self {
        case .officialCurated: "settings.plugins.catalog.tier.official"
        case .communityVerified: "settings.plugins.catalog.tier.community"
        }
    }
}

/// A single plugin entry listed inside an Ed25519-signed catalog index.
public struct PluginCatalogEntry: Codable, Sendable, Equatable, Identifiable {
    public let pluginID: String
    public let displayName: String
    public let summary: String
    public let author: String
    public let version: String
    public let tier: PluginTier
    public let category: PluginCategory
    public let license: String
    public let minKernelVersion: String
    public let requiredCapabilities: Set<PluginCapability>
    public let networkDomains: [String]
    /// Lowercase 64-hex canonical recursive SHA-256 computed by `PluginBundleDigest`.
    public let bundleSHA256: String
    public let trustTier: PluginCatalogTrustTier
    public let homepageURLString: String?

    public var id: String { "\(pluginID)@\(version)" }

    public init(
        pluginID: String,
        displayName: String,
        summary: String,
        author: String,
        version: String,
        tier: PluginTier,
        category: PluginCategory = .utilities,
        license: String = "MIT",
        minKernelVersion: String = "0.1.0",
        requiredCapabilities: Set<PluginCapability> = [],
        networkDomains: [String] = [],
        bundleSHA256: String,
        trustTier: PluginCatalogTrustTier = .communityVerified,
        homepageURLString: String? = nil
    ) {
        self.pluginID = pluginID
        self.displayName = displayName
        self.summary = summary
        self.author = author
        self.version = version
        self.tier = tier
        self.category = category
        self.license = license
        self.minKernelVersion = minKernelVersion
        self.requiredCapabilities = requiredCapabilities
        self.networkDomains = networkDomains
        self.bundleSHA256 = bundleSHA256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.trustTier = trustTier
        self.homepageURLString = homepageURLString
    }
}

/// Decoded payload of a verified signed plugin catalog index.
public struct PluginCatalogPayload: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let catalogID: String
    public let title: String
    public let generatedAt: Date
    public let entries: [PluginCatalogEntry]

    public init(
        schemaVersion: Int = 1,
        catalogID: String,
        title: String,
        generatedAt: Date = Date(),
        entries: [PluginCatalogEntry]
    ) {
        self.schemaVersion = schemaVersion
        self.catalogID = catalogID
        self.title = title
        self.generatedAt = generatedAt
        self.entries = entries
    }
}

/// JWS-style detached-envelope signed catalog document (`ADR-026` Phase 3).
/// The Ed25519 signature covers the exact UTF-8 bytes of `payloadJSON`, eliminating cross-language JSON canonicalization drift.
public struct SignedPluginCatalogDocument: Codable, Sendable, Equatable {
    public let payloadJSON: String
    public let signingKeyID: String
    public let signatureBase64: String

    public init(
        payloadJSON: String,
        signingKeyID: String,
        signatureBase64: String
    ) {
        self.payloadJSON = payloadJSON
        self.signingKeyID = signingKeyID
        self.signatureBase64 = signatureBase64
    }
}

/// Public Ed25519 key pinned or imported by the user to verify signed plugin catalogs offline.
public struct PluginCatalogTrustedKey: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    /// Base64-encoded 32-byte raw Curve25519 signing public key.
    public let publicKeyBase64: String

    public init(id: String, label: String, publicKeyBase64: String) {
        self.id = id
        self.label = label
        self.publicKeyBase64 = publicKeyBase64
    }
}

/// Verified catalog snapshot cached in memory after Ed25519 verification succeeds.
public struct VerifiedPluginCatalog: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let signingKeyID: String
    public let generatedAt: Date
    public let entries: [PluginCatalogEntry]

    public init(
        id: String,
        title: String,
        signingKeyID: String,
        generatedAt: Date,
        entries: [PluginCatalogEntry]
    ) {
        self.id = id
        self.title = title
        self.signingKeyID = signingKeyID
        self.generatedAt = generatedAt
        self.entries = entries
    }
}

/// Result of matching a local `.weaveplugin` directory's recursive SHA-256 against verified catalogs.
public enum PluginBundleCatalogMatch: Sendable, Equatable {
    case verifiedMatch(entry: PluginCatalogEntry, catalogID: String, digest: String)
    case digestMismatch(entry: PluginCatalogEntry, catalogID: String, expected: String, actual: String)
    case unlisted(digest: String)

    public var digestSHA256: String {
        switch self {
        case .verifiedMatch(_, _, let digest): digest
        case .digestMismatch(_, _, _, let actual): actual
        case .unlisted(let digest): digest
        }
    }

    public var isDigestMismatch: Bool {
        if case .digestMismatch = self { return true }
        return false
    }
}

public enum PluginCatalogError: Error, Equatable, Sendable, LocalizedError {
    case malformedDocument(String)
    case untrustedSigningKey(String)
    case invalidPublicKey(String)
    case invalidSignature
    case unsupportedSchemaVersion(Int)
    case symlinkRejected(String)
    case unreadableBundle(String)

    public var errorDescription: String? {
        switch self {
        case .malformedDocument(let reason):
            "Signed catalog document is malformed: \(reason)"
        case .untrustedSigningKey(let keyID):
            "Catalog signing key '\(keyID)' is not in the trusted key list."
        case .invalidPublicKey(let keyID):
            "Trusted Ed25519 public key '\(keyID)' is invalid."
        case .invalidSignature:
            "Catalog Ed25519 signature verification failed."
        case .unsupportedSchemaVersion(let version):
            "Unsupported catalog schema version: \(version)"
        case .symlinkRejected(let path):
            "Symlink rejected during bundle digest computation: \(path)"
        case .unreadableBundle(let path):
            "Bundle could not be read for digest computation: \(path)"
        }
    }
}
