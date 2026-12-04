import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Parsed string table loaded from a `.weaveplugin/Localizable.xcstrings` file (zero Foundation Bundle execution).
public struct PluginStringCatalog: Sendable, Equatable {
    private let entries: [String: [String: String]]

    public init(entries: [String: [String: String]] = [:]) {
        self.entries = entries
    }

    public static func load(from xcstringsURL: URL) -> PluginStringCatalog {
        guard let values = try? xcstringsURL.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey]),
              values.isSymbolicLink != true,
              (values.fileSize ?? 0) <= 512 * 1024,
              let data = try? Data(contentsOf: xcstringsURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let strings = root["strings"] as? [String: Any] else {
            return PluginStringCatalog()
        }

        var parsed: [String: [String: String]] = [:]
        for (key, rawEntry) in strings {
            guard let entryDict = rawEntry as? [String: Any],
                  let locs = entryDict["localizations"] as? [String: Any] else { continue }
            var langMap: [String: String] = [:]
            for (lang, rawLoc) in locs {
                if let locDict = rawLoc as? [String: Any],
                   let unit = locDict["stringUnit"] as? [String: Any],
                   let value = unit["value"] as? String,
                   !value.isEmpty {
                    langMap[lang] = value
                }
            }
            if !langMap.isEmpty {
                parsed[key] = langMap
            }
        }
        return PluginStringCatalog(entries: parsed)
    }

    public func string(forKey key: String, languageCode: String) -> String? {
        guard let langMap = entries[key] else { return nil }
        if let exact = langMap[languageCode] { return exact }
        if languageCode.hasPrefix("zh"), let zh = langMap["zh-Hans"] { return zh }
        if let en = langMap["en"] { return en }
        return langMap.values.first
    }
}

/// Resolves plugin localization keys cleanly without colliding with host `Localizable.xcstrings`.
/// Order: plugin's own `PluginLocalizing` / `.weaveplugin/Localizable.xcstrings` -> host localizer -> raw key.
public final class PluginLocalizer: @unchecked Sendable {
    private let lock = NSLock()
    private var providers: [String: @Sendable (String, String) -> String?] = [:]

    public init() {}

    public func register(pluginID: String, provider: @escaping @Sendable (String, String) -> String?) {
        lock.withLock {
            providers[pluginID] = provider
        }
    }

    public func register(pluginID: String, catalog: PluginStringCatalog) {
        register(pluginID: pluginID) { key, lang in
            catalog.string(forKey: key, languageCode: lang)
        }
    }

    public func unregister(pluginID: String) {
        _ = lock.withLock {
            providers.removeValue(forKey: pluginID)
        }
    }

    public func resolve(
        key: String,
        pluginID: String?,
        languageCode: String,
        hostFallback: (String) -> String
    ) -> String {
        if let pluginID {
            let provider = lock.withLock { providers[pluginID] }
            if let hit = provider?(key, languageCode), !hit.isEmpty {
                return hit
            }
        }
        let hostResult = hostFallback(key)
        if hostResult != key {
            return hostResult
        }
        // Fallback scan across registered plugin catalogs when caller didn't tag pluginID.
        let snapshot = lock.withLock { Array(providers.values) }
        for provider in snapshot {
            if let hit = provider(key, languageCode), !hit.isEmpty {
                return hit
            }
        }
        return hostResult
    }
}
