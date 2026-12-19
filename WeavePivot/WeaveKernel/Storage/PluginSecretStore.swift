import Foundation
import Security
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Per-plugin Keychain secret store (`ADR-026`).
///
/// Security boundaries:
/// - Each plugin is isolated under its own Keychain service namespace (`<servicePrefix>.<sanitizedPluginID>`).
/// - Production writes use `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and `kSecAttrSynchronizable = false`
///   so API keys never sync to iCloud and remain inaccessible while the Mac is locked.
/// - Automated tests and `--smoke` runs MUST use `.ephemeral` so developer Keychain items are never touched.
/// - Raw secret values are strictly internal to the host kernel and injected into authorized outbound HTTP headers
///   via `{{secret:<key>}}` placeholders only after `PluginNetworkSecurityEvaluator` approves the target host.
public actor PluginSecretStore {
    public enum Mode: Sendable, Equatable {
        case keychain(servicePrefix: String)
        case ephemeral
    }

    public static var defaultServicePrefix: String {
        WeaveRuntimeEnvironment.keychainServicePrefix()
    }

    public nonisolated let mode: Mode
    private var ephemeralStorage: [String: [String: String]] = [:]

    public init(mode: Mode = .keychain(servicePrefix: defaultServicePrefix)) {
        self.mode = mode
    }

    // MARK: - Key Validation

    public static func isValidKey(_ key: String) -> Bool {
        guard !key.isEmpty, key.count <= 64 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        return key.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private func serviceName(for pluginID: String, prefix: String) -> String {
        let sanitized = PluginDataStore.sanitizedDirectoryName(for: pluginID)
        return "\(prefix).\(sanitized)"
    }

    // MARK: - Scoped Broker Factory

    nonisolated public func broker(for pluginID: String) -> any PluginSecretBroker {
        ScopedPluginSecretBroker(pluginID: pluginID, store: self)
    }

    // MARK: - Public Secret Lifecycle API

    public func setSecret(_ value: String, forKey key: String, pluginID: String) throws {
        guard Self.isValidKey(key) else {
            throw PluginSecretError.invalidKey(key)
        }
        guard !value.isEmpty else {
            throw PluginSecretError.emptyValue
        }
        guard !Self.containsControlCharacters(value) else {
            throw PluginSecretError.invalidValue
        }

        switch mode {
        case .ephemeral:
            var bucket = ephemeralStorage[pluginID] ?? [:]
            bucket[key] = value
            ephemeralStorage[pluginID] = bucket

        case .keychain(let prefix):
            let service = serviceName(for: pluginID, prefix: prefix)
            let data = Data(value.utf8)
            let baseQuery: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: key,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            ]
            // Prefer atomic in-place update so an add failure cannot destroy an existing secret (`P2-1`).
            let updateAttributes: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ]
            let updateStatus = SecItemUpdate(baseQuery as CFDictionary, updateAttributes as CFDictionary)
            if updateStatus == errSecSuccess {
                return
            }
            if updateStatus != errSecItemNotFound {
                throw PluginSecretError.storageFailure(updateStatus)
            }
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw PluginSecretError.storageFailure(addStatus)
            }
        }
    }

    private static func containsControlCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            scalar == "\r" || scalar == "\n" || scalar == "\0"
        }
    }

    public func hasSecret(forKey key: String, pluginID: String) -> Bool {
        guard Self.isValidKey(key) else { return false }
        switch mode {
        case .ephemeral:
            return ephemeralStorage[pluginID]?[key] != nil

        case .keychain(let prefix):
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName(for: pluginID, prefix: prefix),
                kSecAttrAccount as String: key,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecReturnAttributes as String: kCFBooleanTrue as Any,
            ]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            return status == errSecSuccess
        }
    }

    public func deleteSecret(forKey key: String, pluginID: String) throws {
        guard Self.isValidKey(key) else {
            throw PluginSecretError.invalidKey(key)
        }
        switch mode {
        case .ephemeral:
            ephemeralStorage[pluginID]?.removeValue(forKey: key)
            if ephemeralStorage[pluginID]?.isEmpty == true {
                ephemeralStorage.removeValue(forKey: pluginID)
            }

        case .keychain(let prefix):
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName(for: pluginID, prefix: prefix),
                kSecAttrAccount as String: key,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            ]
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                throw PluginSecretError.storageFailure(status)
            }
        }
    }

    public func listSecretKeys(for pluginID: String) -> [String] {
        switch mode {
        case .ephemeral:
            return Array((ephemeralStorage[pluginID] ?? [:]).keys).sorted()

        case .keychain(let prefix):
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName(for: pluginID, prefix: prefix),
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
                kSecMatchLimit as String: kSecMatchLimitAll,
                kSecReturnAttributes as String: kCFBooleanTrue as Any,
            ]
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            guard status == errSecSuccess else { return [] }
            if let dicts = result as? [[String: Any]] {
                return dicts.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
            }
            if let single = result as? [String: Any],
               let account = single[kSecAttrAccount as String] as? String {
                return [account]
            }
            return []
        }
    }

    public func removeAllSecrets(for pluginID: String) throws {
        switch mode {
        case .ephemeral:
            ephemeralStorage.removeValue(forKey: pluginID)

        case .keychain(let prefix):
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName(for: pluginID, prefix: prefix),
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
            ]
            let status = SecItemDelete(query as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                throw PluginSecretError.storageFailure(status)
            }
        }
    }

    // MARK: - Host-Internal Secret Injection (Never Exposed to Plugins)

    internal func rawSecret(forKey key: String, pluginID: String) -> String? {
        guard Self.isValidKey(key) else { return nil }
        switch mode {
        case .ephemeral:
            return ephemeralStorage[pluginID]?[key]

        case .keychain(let prefix):
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName(for: pluginID, prefix: prefix),
                kSecAttrAccount as String: key,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
                kSecMatchLimit as String: kSecMatchLimitOne,
                kSecReturnData as String: kCFBooleanTrue as Any,
            ]
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            guard status == errSecSuccess,
                  let data = item as? Data,
                  let value = String(data: data, encoding: .utf8) else {
                return nil
            }
            return value
        }
    }

    /// Resolves `{{secret:<key>}}` templates inside HTTP headers on behalf of an authorized host request.
    /// Throws `PluginNetworkError.secretNotFound(key)` if any referenced secret is absent.
    internal func resolveHeaderTemplates(
        _ headers: [String: String],
        pluginID: String
    ) throws -> [String: String] {
        try resolveHeaderTemplatesWithMetadata(headers, pluginID: pluginID).headers
    }

    /// Resolves `{{secret:<key>}}` templates and returns the set of lowercased header names that received
    /// secret material so redirect delegates can strip ALL secret-bearing headers across origins (`P1-1`).
    internal func resolveHeaderTemplatesWithMetadata(
        _ headers: [String: String],
        pluginID: String
    ) throws -> (headers: [String: String], secretHeaderNames: Set<String>) {
        var resolved: [String: String] = [:]
        resolved.reserveCapacity(headers.count)
        var secretHeaderNames: Set<String> = []

        for (name, value) in headers {
            guard !Self.containsControlCharacters(name), !Self.containsControlCharacters(value) else {
                throw PluginNetworkError.invalidURL
            }
            let (resolvedValue, injectedSecret) = try resolveTemplateString(value, pluginID: pluginID)
            guard !Self.containsControlCharacters(resolvedValue) else {
                throw PluginNetworkError.invalidURL
            }
            resolved[name] = resolvedValue
            if injectedSecret {
                secretHeaderNames.insert(name.lowercased())
            }
        }
        return (resolved, secretHeaderNames)
    }

    private func resolveTemplateString(_ input: String, pluginID: String) throws -> (value: String, injectedSecret: Bool) {
        let openToken = "{{secret:"
        let closeToken = "}}"
        guard input.contains(openToken) else { return (input, false) }

        var output = ""
        var cursor = input.startIndex
        var injectedSecret = false
        while let openRange = input.range(of: openToken, range: cursor..<input.endIndex) {
            output.append(contentsOf: input[cursor..<openRange.lowerBound])
            guard let closeRange = input.range(of: closeToken, range: openRange.upperBound..<input.endIndex) else {
                output.append(contentsOf: input[openRange.lowerBound..<input.endIndex])
                cursor = input.endIndex
                break
            }
            let key = String(input[openRange.upperBound..<closeRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let secretValue = rawSecret(forKey: key, pluginID: pluginID) else {
                throw PluginNetworkError.secretNotFound(key)
            }
            output.append(secretValue)
            injectedSecret = true
            cursor = closeRange.upperBound
        }
        if cursor < input.endIndex {
            output.append(contentsOf: input[cursor..<input.endIndex])
        }
        return (output, injectedSecret)
    }
}

private struct ScopedPluginSecretBroker: PluginSecretBroker {
    let pluginID: String
    let store: PluginSecretStore

    func hasSecret(forKey key: String) async -> Bool {
        await store.hasSecret(forKey: key, pluginID: pluginID)
    }

    func setSecret(_ value: String, forKey key: String) async throws {
        try await store.setSecret(value, forKey: key, pluginID: pluginID)
    }

    func deleteSecret(forKey key: String) async throws {
        try await store.deleteSecret(forKey: key, pluginID: pluginID)
    }

    func listSecretKeys() async -> [String] {
        await store.listSecretKeys(for: pluginID)
    }
}
