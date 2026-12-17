import CryptoKit
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

// MARK: - Canonical Recursive Bundle SHA-256 Digest (`ADR-026` Phase 3)

/// Computes a deterministic recursive SHA-256 over a `.weaveplugin` directory without following symlinks.
/// Wire format (identical to `scripts/weave-plugin.py hash`):
/// For every regular file in sorted POSIX relative path order (skipping `.DS_Store`):
///   `F\0<relativePathUTF8>\0<byteLengthASCII>\0<rawBytes>\n`
public enum PluginBundleDigest {
    public static func computeSHA256(bundleURL: URL) throws -> String {
        let fm = FileManager.default
        let standardized = bundleURL.standardizedFileURL
        guard let rootValues = try? standardized.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]) else {
            throw PluginCatalogError.unreadableBundle(standardized.lastPathComponent)
        }
        if rootValues.isSymbolicLink == true {
            throw PluginCatalogError.symlinkRejected(standardized.lastPathComponent)
        }
        guard rootValues.isDirectory == true else {
            throw PluginCatalogError.unreadableBundle(standardized.lastPathComponent)
        }

        var files: [(relativePath: String, fileURL: URL)] = []
        try collectFiles(in: standardized, prefix: "", into: &files, fm: fm)
        files.sort { lhs, rhs in
            lhs.relativePath.utf8.lexicographicallyPrecedes(rhs.relativePath.utf8)
        }

        var hasher = SHA256()
        for entry in files {
            let data: Data
            do {
                data = try Data(contentsOf: entry.fileURL)
            } catch {
                throw PluginCatalogError.unreadableBundle(entry.relativePath)
            }
            let header = "F\0\(entry.relativePath)\0\(data.count)\0"
            hasher.update(data: Data(header.utf8))
            hasher.update(data: data)
            hasher.update(data: Data([0x0A]))
        }

        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func collectFiles(
        in directory: URL,
        prefix: String,
        into files: inout [(relativePath: String, fileURL: URL)],
        fm: FileManager
    ) throws {
        let names: [String]
        do {
            names = try fm.contentsOfDirectory(atPath: directory.path)
        } catch {
            throw PluginCatalogError.unreadableBundle(prefix.isEmpty ? directory.lastPathComponent : prefix)
        }

        for name in names.sorted() {
            if name == ".DS_Store" { continue }
            let childURL = directory.appendingPathComponent(name, isDirectory: false)
            let relPath = prefix.isEmpty ? name : "\(prefix)/\(name)"
            guard let values = try? childURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey]) else {
                throw PluginCatalogError.unreadableBundle(relPath)
            }
            if values.isSymbolicLink == true {
                throw PluginCatalogError.symlinkRejected(relPath)
            }
            if values.isDirectory == true {
                try collectFiles(in: childURL, prefix: relPath, into: &files, fm: fm)
            } else if values.isRegularFile == true {
                files.append((relPath, childURL))
            }
        }
    }
}

// MARK: - Ed25519 Signed Plugin Catalog Verifier & Signer (`ADR-026` Phase 3)

public enum PluginCatalogVerifier {
    public static let supportedSchemaVersion = 1

    public static func makePayloadEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func makePayloadDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Signs a `PluginCatalogPayload` using a `Curve25519.Signing.PrivateKey` into a `SignedPluginCatalogDocument`.
    public static func sign(
        payload: PluginCatalogPayload,
        signingKeyID: String,
        privateKey: Curve25519.Signing.PrivateKey
    ) throws -> SignedPluginCatalogDocument {
        let payloadData = try makePayloadEncoder().encode(payload)
        guard let payloadJSON = String(data: payloadData, encoding: .utf8) else {
            throw PluginCatalogError.malformedDocument("utf8_encoding_failed")
        }
        let signature = try privateKey.signature(for: payloadData)
        return SignedPluginCatalogDocument(
            payloadJSON: payloadJSON,
            signingKeyID: signingKeyID,
            signatureBase64: signature.base64EncodedString()
        )
    }

    /// Verifies the Ed25519 signature over the exact UTF-8 bytes of `payloadJSON` BEFORE decoding any untrusted JSON.
    public static func verify(
        document: SignedPluginCatalogDocument,
        trustedKeys: [PluginCatalogTrustedKey]
    ) throws -> VerifiedPluginCatalog {
        let keyID = document.signingKeyID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let keyRecord = trustedKeys.first(where: { $0.id == keyID }) else {
            throw PluginCatalogError.untrustedSigningKey(keyID)
        }
        guard let rawKey = Data(base64Encoded: keyRecord.publicKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey) else {
            throw PluginCatalogError.invalidPublicKey(keyID)
        }
        guard let sigData = Data(base64Encoded: document.signatureBase64.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw PluginCatalogError.invalidSignature
        }

        let messageData = Data(document.payloadJSON.utf8)
        guard publicKey.isValidSignature(sigData, for: messageData) else {
            throw PluginCatalogError.invalidSignature
        }

        let payload: PluginCatalogPayload
        do {
            payload = try makePayloadDecoder().decode(PluginCatalogPayload.self, from: messageData)
        } catch {
            throw PluginCatalogError.malformedDocument(error.localizedDescription)
        }
        guard payload.schemaVersion == supportedSchemaVersion else {
            throw PluginCatalogError.unsupportedSchemaVersion(payload.schemaVersion)
        }
        return VerifiedPluginCatalog(
            id: payload.catalogID,
            title: payload.title,
            signingKeyID: keyID,
            generatedAt: payload.generatedAt,
            entries: payload.entries
        )
    }
}

// MARK: - Offline-First Signed Plugin Catalog Store (`ADR-006`, `ADR-026` Phase 3)

/// Persists trusted Ed25519 signing keys and locally imported signed catalog documents with zero automatic networking.
/// Every persisted catalog is cryptographically re-verified on load to defend against on-disk tampering.
public actor PluginCatalogStore {
    public enum Mode: Sendable, Equatable {
        case persistent(directoryURL: URL)
        case ephemeral
    }

    public nonisolated let mode: Mode
    private var trustedKeyMap: [String: PluginCatalogTrustedKey] = [:]
    private var catalogsByID: [String: VerifiedPluginCatalog] = [:]

    public init(
        mode: Mode = .ephemeral,
        initialTrustedKeys: [PluginCatalogTrustedKey] = []
    ) {
        self.mode = mode
        for key in initialTrustedKeys {
            trustedKeyMap[key.id] = key
        }
    }

    public static func defaultDirectoryURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("WeavePivot", isDirectory: true)
            .appendingPathComponent("PluginCatalogs", isDirectory: true)
    }

    public func trustedKeys() -> [PluginCatalogTrustedKey] {
        trustedKeyMap.values.sorted { $0.id < $1.id }
    }

    public func addTrustedKey(_ key: PluginCatalogTrustedKey) throws {
        let trimmedID = key.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty else {
            throw PluginCatalogError.invalidPublicKey(key.id)
        }
        let trimmedKey = key.publicKeyBase64.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rawKey = Data(base64Encoded: trimmedKey),
              (try? Curve25519.Signing.PublicKey(rawRepresentation: rawKey)) != nil else {
            throw PluginCatalogError.invalidPublicKey(trimmedID)
        }
        trustedKeyMap[trimmedID] = PluginCatalogTrustedKey(
            id: trimmedID,
            label: key.label.trimmingCharacters(in: .whitespacesAndNewlines),
            publicKeyBase64: trimmedKey
        )
        try persistTrustedKeysIfNeeded()
    }

    public func removeTrustedKey(id: String) throws {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        trustedKeyMap.removeValue(forKey: trimmedID)
        // Drop any cached catalog signed solely by the revoked key.
        catalogsByID = catalogsByID.filter { $0.value.signingKeyID != trimmedID }
        try persistTrustedKeysIfNeeded()
    }

    public func verifiedCatalogs() -> [VerifiedPluginCatalog] {
        catalogsByID.values.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public func allVerifiedEntries() -> [PluginCatalogEntry] {
        verifiedCatalogs().flatMap(\.entries)
    }

    /// Verifies and imports a locally provided Ed25519-signed catalog JSON document (never fetches remotely).
    @discardableResult
    public func importSignedCatalog(data: Data) throws -> VerifiedPluginCatalog {
        let document: SignedPluginCatalogDocument
        do {
            document = try JSONDecoder().decode(SignedPluginCatalogDocument.self, from: data)
        } catch {
            throw PluginCatalogError.malformedDocument(error.localizedDescription)
        }
        let verified = try PluginCatalogVerifier.verify(
            document: document,
            trustedKeys: Array(trustedKeyMap.values)
        )
        catalogsByID[verified.id] = verified
        try persistCatalogDocumentIfNeeded(data: data, catalogID: verified.id)
        return verified
    }

    public func removeCatalog(id: String) throws {
        catalogsByID.removeValue(forKey: id)
        if case .persistent(let dir) = mode {
            let fileName = "\(PluginDataStore.sanitizedDirectoryName(for: id)).catalog.json"
            do {
                try POSIXAtomicFileStore.deleteRegularFile(fileName: fileName, inDirectory: dir)
            } catch POSIXAtomicFileStoreError.fileNotFound {
                // Already absent on disk.
            }
        }
    }

    /// Loads persisted trusted keys and re-verifies every persisted `.catalog.json` document cryptographically.
    public func loadPersisted() {
        guard case .persistent(let dir) = mode else { return }
        let fm = FileManager.default
        if let keyData = try? POSIXAtomicFileStore.readRegularFile(
            fileName: "trusted-keys.json",
            inDirectory: dir,
            maxBytes: 1_048_576
        ),
           let decodedKeys = try? JSONDecoder().decode([PluginCatalogTrustedKey].self, from: keyData) {
            for key in decodedKeys {
                let trimmedID = key.id.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedID.isEmpty else { continue }
                trustedKeyMap[trimmedID] = key
            }
        }
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names.sorted() where name.hasSuffix(".catalog.json") {
            guard let data = try? POSIXAtomicFileStore.readRegularFile(
                fileName: name,
                inDirectory: dir,
                maxBytes: 4_194_304
            ),
                  let document = try? JSONDecoder().decode(SignedPluginCatalogDocument.self, from: data),
                  let verified = try? PluginCatalogVerifier.verify(
                    document: document,
                    trustedKeys: Array(trustedKeyMap.values)
                  ) else {
                continue
            }
            catalogsByID[verified.id] = verified
        }
    }

    /// Computes the bundle's canonical recursive SHA-256 and matches it against all verified catalog entries.
    public func matchBundle(at bundleURL: URL, pluginID: String, version: String? = nil) throws -> PluginBundleCatalogMatch {
        let actualDigest = try PluginBundleDigest.computeSHA256(bundleURL: bundleURL)
        for catalog in verifiedCatalogs() {
            // Prefer exact pluginID + version match; fall back to latest entry for pluginID.
            if let exact = catalog.entries.first(where: { $0.pluginID == pluginID && (version == nil || $0.version == version) }) {
                if exact.bundleSHA256 == actualDigest {
                    return .verifiedMatch(entry: exact, catalogID: catalog.id, digest: actualDigest)
                }
                return .digestMismatch(
                    entry: exact,
                    catalogID: catalog.id,
                    expected: exact.bundleSHA256,
                    actual: actualDigest
                )
            }
            if let byID = catalog.entries.first(where: { $0.pluginID == pluginID }) {
                if byID.bundleSHA256 == actualDigest {
                    return .verifiedMatch(entry: byID, catalogID: catalog.id, digest: actualDigest)
                }
                return .digestMismatch(
                    entry: byID,
                    catalogID: catalog.id,
                    expected: byID.bundleSHA256,
                    actual: actualDigest
                )
            }
        }
        return .unlisted(digest: actualDigest)
    }

    private func persistTrustedKeysIfNeeded() throws {
        guard case .persistent(let dir) = mode else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(trustedKeys())
        try POSIXAtomicFileStore.writeAtomic(data, fileName: "trusted-keys.json", inDirectory: dir)
    }

    private func persistCatalogDocumentIfNeeded(data: Data, catalogID: String) throws {
        guard case .persistent(let dir) = mode else { return }
        let fileName = "\(PluginDataStore.sanitizedDirectoryName(for: catalogID)).catalog.json"
        try POSIXAtomicFileStore.writeAtomic(data, fileName: fileName, inDirectory: dir)
    }
}
