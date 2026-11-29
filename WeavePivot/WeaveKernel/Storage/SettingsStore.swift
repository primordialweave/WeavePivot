import Darwin
import Foundation

/// Scene-based workspace plugin presets (`ADR-018 #7`).
public enum WorkspaceProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case allRound
    case coding
    case visualCapture
    case focusPresentation

    public var id: String { rawValue }

    public var disabledPluginIDs: Set<String> {
        switch self {
        case .allRound:
            []
        case .coding:
            ["builtin.capture"]
        case .visualCapture:
            ["builtin.clipboard"]
        case .focusPresentation:
            ["builtin.clipboard", "builtin.capture", "builtin.flow", "builtin.archiveConvert"]
        }
    }

    public var enablesMistShield: Bool {
        self == .focusPresentation
    }

    public var localizationKey: String {
        switch self {
        case .allRound: "profile.allRound"
        case .coding: "profile.coding"
        case .visualCapture: "profile.visualCapture"
        case .focusPresentation: "profile.focusPresentation"
        }
    }
}

/// Offline persisted user preferences (`CORE-01`, `CORE-02`, `CLIP-02`).
/// Stored locally in `~/Library/Application Support/WeavePivot/Preferences/settings.json` with `0o600` permissions.
public struct PersistedPreferences: Codable, Sendable, Equatable {
    public var languageRawValue: String
    public var userSettings: UserSettings
    public var customShortcuts: [GlobalShortcutAction: KeyCombination]
    public var disabledPluginIDs: Set<String>
    public var activeProfileRawValue: String?
    public var accentMaterialRawValue: String
    public var clipboardViewModeRawValue: String
    public var clipboardSortReversed: Bool
    public var deskViewModeRawValue: String
    public var deskSortReversed: Bool
    public var flowWorkspaceModeRawValue: String

    enum CodingKeys: String, CodingKey {
        case languageRawValue
        case userSettings
        case customShortcuts
        case disabledPluginIDs
        case activeProfileRawValue
        case accentMaterialRawValue
        case clipboardViewModeRawValue
        case clipboardSortReversed
        case deskViewModeRawValue
        case deskSortReversed
        case flowWorkspaceModeRawValue
    }

    public init(
        language: ShellLanguage = .system,
        userSettings: UserSettings = .defaults,
        customShortcuts: [GlobalShortcutAction: KeyCombination] = [:],
        disabledPluginIDs: Set<String> = [],
        activeProfile: WorkspaceProfile? = nil,
        accentMaterialRawValue: String = "imperialEmerald",
        clipboardViewModeRawValue: String = "list",
        clipboardSortReversed: Bool = false,
        deskViewModeRawValue: String = "list",
        deskSortReversed: Bool = false,
        flowWorkspaceModeRawValue: String = "studio"
    ) {
        self.languageRawValue = language.rawValue
        self.userSettings = Self.clamped(userSettings)
        self.customShortcuts = customShortcuts
        self.disabledPluginIDs = disabledPluginIDs
        self.activeProfileRawValue = activeProfile?.rawValue
        self.accentMaterialRawValue = accentMaterialRawValue
        self.clipboardViewModeRawValue = Self.normalizedCollectionViewModeRawValue(clipboardViewModeRawValue)
        self.clipboardSortReversed = clipboardSortReversed
        self.deskViewModeRawValue = Self.normalizedCollectionViewModeRawValue(deskViewModeRawValue)
        self.deskSortReversed = deskSortReversed
        self.flowWorkspaceModeRawValue = Self.normalizedFlowWorkspaceModeRawValue(flowWorkspaceModeRawValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.languageRawValue = try container.decodeIfPresent(String.self, forKey: .languageRawValue) ?? ShellLanguage.system.rawValue
        let decodedSettings = try container.decodeIfPresent(UserSettings.self, forKey: .userSettings) ?? .defaults
        self.userSettings = Self.clamped(decodedSettings)
        self.customShortcuts = try container.decodeIfPresent([GlobalShortcutAction: KeyCombination].self, forKey: .customShortcuts) ?? [:]
        self.disabledPluginIDs = try container.decodeIfPresent(Set<String>.self, forKey: .disabledPluginIDs) ?? []
        self.activeProfileRawValue = try container.decodeIfPresent(String.self, forKey: .activeProfileRawValue)
        self.accentMaterialRawValue = try container.decodeIfPresent(String.self, forKey: .accentMaterialRawValue) ?? "imperialEmerald"
        let rawClipboardView = try container.decodeIfPresent(String.self, forKey: .clipboardViewModeRawValue) ?? "list"
        self.clipboardViewModeRawValue = Self.normalizedCollectionViewModeRawValue(rawClipboardView)
        self.clipboardSortReversed = try container.decodeIfPresent(Bool.self, forKey: .clipboardSortReversed) ?? false
        let rawDeskView = try container.decodeIfPresent(String.self, forKey: .deskViewModeRawValue) ?? "list"
        self.deskViewModeRawValue = Self.normalizedCollectionViewModeRawValue(rawDeskView)
        self.deskSortReversed = try container.decodeIfPresent(Bool.self, forKey: .deskSortReversed) ?? false
        let rawFlowMode = try container.decodeIfPresent(String.self, forKey: .flowWorkspaceModeRawValue) ?? "studio"
        self.flowWorkspaceModeRawValue = Self.normalizedFlowWorkspaceModeRawValue(rawFlowMode)
    }

    static func normalizedCollectionViewModeRawValue(_ raw: String) -> String {
        raw == "grid" ? "grid" : "list"
    }

    static func normalizedFlowWorkspaceModeRawValue(_ raw: String) -> String {
        raw == "presets" ? "presets" : "studio"
    }

    public var language: ShellLanguage {
        get { ShellLanguage(rawValue: languageRawValue) ?? .system }
        set { languageRawValue = newValue.rawValue }
    }

    public var activeProfile: WorkspaceProfile? {
        get { activeProfileRawValue.flatMap(WorkspaceProfile.init(rawValue:)) }
        set { activeProfileRawValue = newValue?.rawValue }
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
    public private(set) var recoveredCorruptBackupURL: URL?
    public private(set) var loadFailureDescription: String?

    public init(mode: Mode) {
        self.mode = mode
        let loaded = Self.load(mode: mode)
        self.current = loaded.preferences
        self.recoveredCorruptBackupURL = loaded.corruptBackupURL
        self.loadFailureDescription = loaded.loadFailure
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
        sanitized.clipboardViewModeRawValue = PersistedPreferences.normalizedCollectionViewModeRawValue(preferences.clipboardViewModeRawValue)
        sanitized.deskViewModeRawValue = PersistedPreferences.normalizedCollectionViewModeRawValue(preferences.deskViewModeRawValue)
        sanitized.flowWorkspaceModeRawValue = PersistedPreferences.normalizedFlowWorkspaceModeRawValue(preferences.flowWorkspaceModeRawValue)
        current = sanitized

        guard case .persistent(let fileURL) = mode else { return }
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let dirFD = Darwin.open(dir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { Darwin.close(dirFD) }

        var dirStat = stat()
        guard fstat(dirFD, &dirStat) == 0,
              (dirStat.st_mode & S_IFMT) == S_IFDIR,
              dirStat.st_uid == geteuid() else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
        }
        if (dirStat.st_mode & 0o077) != 0 {
            _ = fchmod(dirFD, mode_t(0o700))
        }

        let fileName = fileURL.lastPathComponent
        var existingStat = stat()
        if fstatat(dirFD, fileName, &existingStat, AT_SYMLINK_NOFOLLOW) == 0 {
            guard (existingStat.st_mode & S_IFMT) == S_IFREG else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(ELOOP))
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(sanitized)

        let tempName = ".\(fileName).\(UUID().uuidString).tmp"
        let tempFD = openat(dirFD, tempName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard tempFD >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var renamed = false
        defer {
            Darwin.close(tempFD)
            if !renamed {
                _ = unlinkat(dirFD, tempName, 0)
            }
        }

        if !data.isEmpty {
            try data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.baseAddress else { return }
                var offset = 0
                while offset < rawBuffer.count {
                    let count = Darwin.write(tempFD, base.advanced(by: offset), rawBuffer.count - offset)
                    if count < 0 && errno == EINTR { continue }
                    guard count > 0 else {
                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno == 0 ? EIO : errno))
                    }
                    offset += count
                }
            }
        }
        guard fsync(tempFD) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard renameat(dirFD, tempName, dirFD, fileName) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        renamed = true
        _ = fsync(dirFD)
    }

    @discardableResult
    public func update(_ mutate: (inout PersistedPreferences) -> Void) throws -> PersistedPreferences {
        var next = current
        mutate(&next)
        try save(next)
        return current
    }

    private static func load(mode: Mode) -> (preferences: PersistedPreferences, corruptBackupURL: URL?, loadFailure: String?) {
        guard case .persistent(let fileURL) = mode else {
            return (PersistedPreferences(), nil, nil)
        }
        let fd = Darwin.open(fileURL.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 {
            let err = errno
            if err == ENOENT {
                return (PersistedPreferences(), nil, nil)
            }
            return (PersistedPreferences(), nil, "POSIX errno \(err) opening settings file")
        }
        defer { Darwin.close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            return (PersistedPreferences(), nil, "settings path is not a regular file")
        }
        if st.st_size > 1_048_576 {
            return (PersistedPreferences(), nil, "settings file exceeds 1 MiB safety limit")
        }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count < 0 {
                return (PersistedPreferences(), nil, "POSIX errno \(errno) reading settings file")
            }
            if count == 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }

        do {
            var decoded = try JSONDecoder().decode(PersistedPreferences.self, from: data)
            decoded.userSettings = PersistedPreferences.clamped(decoded.userSettings)
            return (decoded, nil, nil)
        } catch {
            let backupURL = preserveCorruptSettingsFile(at: fileURL)
            return (PersistedPreferences(), backupURL, "corrupt JSON settings backed up")
        }
    }

    private static func preserveCorruptSettingsFile(at fileURL: URL) -> URL? {
        let dir = fileURL.deletingLastPathComponent()
        let dirFD = Darwin.open(dir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else { return nil }
        defer { Darwin.close(dirFD) }

        let fileName = fileURL.lastPathComponent
        var st = stat()
        guard fstatat(dirFD, fileName, &st, AT_SYMLINK_NOFOLLOW) == 0,
              (st.st_mode & S_IFMT) == S_IFREG else {
            return nil
        }

        let timestamp = Int(Date().timeIntervalSince1970)
        let stem = fileURL.deletingPathExtension().lastPathComponent
        let ext = fileURL.pathExtension.isEmpty ? "json" : fileURL.pathExtension
        let backupName = "\(stem).corrupt.\(timestamp).\(UUID().uuidString.prefix(8)).\(ext)"
        guard renameat(dirFD, fileName, dirFD, backupName) == 0 else {
            return nil
        }
        let backupFD = openat(dirFD, backupName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if backupFD >= 0 {
            _ = fchmod(backupFD, mode_t(0o600))
            Darwin.close(backupFD)
        }
        return dir.appendingPathComponent(backupName)
    }
}
