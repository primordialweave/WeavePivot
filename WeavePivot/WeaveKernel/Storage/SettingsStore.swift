import Foundation

/// Offline persisted user preferences (`CORE-01`, `CORE-02`, `CLIP-02`).
/// Stored locally in `~/Library/Application Support/WeavePivot/Preferences/settings.json` with `0o600` permissions.
public struct PersistedPreferences: Codable, Sendable, Equatable {
    public var languageRawValue: String
    public var userSettings: UserSettings
    public var customShortcuts: [GlobalShortcutAction: KeyCombination]
    public var disabledPluginIDs: Set<String>

    enum CodingKeys: String, CodingKey {
        case languageRawValue
        case userSettings
        case customShortcuts
        case disabledPluginIDs
    }

    public init(
        language: ShellLanguage = .system,
        userSettings: UserSettings = .defaults,
        customShortcuts: [GlobalShortcutAction: KeyCombination] = [:],
        disabledPluginIDs: Set<String> = []
    ) {
        self.languageRawValue = language.rawValue
        self.userSettings = Self.clamped(userSettings)
        self.customShortcuts = customShortcuts
        self.disabledPluginIDs = disabledPluginIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.languageRawValue = try container.decodeIfPresent(String.self, forKey: .languageRawValue) ?? ShellLanguage.system.rawValue
        let decodedSettings = try container.decodeIfPresent(UserSettings.self, forKey: .userSettings) ?? .defaults
        self.userSettings = Self.clamped(decodedSettings)
        self.customShortcuts = try container.decodeIfPresent([GlobalShortcutAction: KeyCombination].self, forKey: .customShortcuts) ?? [:]
        self.disabledPluginIDs = try container.decodeIfPresent(Set<String>.self, forKey: .disabledPluginIDs) ?? []
    }

    public var language: ShellLanguage {
        get { ShellLanguage(rawValue: languageRawValue) ?? .system }
        set { languageRawValue = newValue.rawValue }
    }

    public static func clamped(_ settings: UserSettings) -> UserSettings {
        var copy = settings
        if !UserSettings.allowedRetentionDays.contains(copy.clipboardRetentionDays) {
            copy.clipboardRetentionDays = UserSettings.defaults.clipboardRetentionDays
        }
        if !UserSettings.allowedMaxItems.contains(copy.clipboardMaxItems) {
            copy.clipboardMaxItems = UserSettings.defaults.clipboardMaxItems
        }
        if copy.clipboardMaxSinglePayloadBytes <= 0 {
            copy.clipboardMaxSinglePayloadBytes = UserSettings.defaultMaxSinglePayloadBytes
        }
        return copy
    }
}

/// Atomic local settings repository supporting `.persistent` and zero-disk `.ephemeral` (`--smoke` / tests).
public final class SettingsStore {
    public enum Mode: Sendable, Equatable {
        case persistent(fileURL: URL)
        case ephemeral
    }

    public let mode: Mode
    public private(set) var current: PersistedPreferences

    public init(mode: Mode) {
        self.mode = mode
        self.current = PersistedPreferences()
        self.current = Self.load(mode: mode)
    }

    public static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport
            .appendingPathComponent("WeavePivot", isDirectory: true)
            .appendingPathComponent("Preferences", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    public func save(_ preferences: PersistedPreferences) throws {
        var sanitized = preferences
        sanitized.userSettings = PersistedPreferences.clamped(preferences.userSettings)
        current = sanitized

        guard case .persistent(let fileURL) = mode else { return }
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(sanitized)
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    @discardableResult
    public func update(_ mutate: (inout PersistedPreferences) -> Void) throws -> PersistedPreferences {
        var next = current
        mutate(&next)
        try save(next)
        return current
    }

    private static func load(mode: Mode) -> PersistedPreferences {
        guard case .persistent(let fileURL) = mode,
              let data = try? Data(contentsOf: fileURL),
              var decoded = try? JSONDecoder().decode(PersistedPreferences.self, from: data) else {
            return PersistedPreferences()
        }
        decoded.userSettings = PersistedPreferences.clamped(decoded.userSettings)
        return decoded
    }
}
