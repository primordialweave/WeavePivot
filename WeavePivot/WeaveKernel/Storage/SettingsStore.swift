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

    /// Optional Weave Island 2.0 scenario bundle linked to this built-in workspace profile (`ADR-024` Phase 3).
    /// `.allRound` returns `nil` so switching back restores the user's customized pre-profile Island preferences.
    public var linkedIslandScenario: IslandScenarioPreset? {
        switch self {
        case .allRound: nil
        case .coding: .minimalFocus
        case .visualCapture: .powerCollector
        case .focusPresentation: .minimalFocus
        }
    }

    /// Optional screen-capture stealth override when entering presentation mode (`ADR-024` Phase 3).
    public var hidesIslandInScreenCapture: Bool? {
        switch self {
        case .focusPresentation: true
        case .allRound, .coding, .visualCapture: nil
        }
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
    public var shortcutBindings: [String: KeyCombination]
    public var disabledPluginIDs: Set<String>
    public var pinnedMenuBarPluginIDs: Set<String>
    public var activeProfileRawValue: String?
    public var customWorkspaceProfiles: [CustomWorkspaceProfile]
    public var activeCustomProfileID: UUID?
    public var pluginFailureRecords: [String: PluginFailureRecord]
    public var accentMaterialRawValue: String
    public var clipboardViewModeRawValue: String
    public var clipboardSortReversed: Bool
    public var deskViewModeRawValue: String
    public var deskSortReversed: Bool
    public var flowWorkspaceModeRawValue: String
    /// Snapshot of the user's personalized `IslandPreferences` taken right before a Workspace Profile override
    /// so switching back to `.allRound` (or a profile without Island linkage) restores user tuning losslessly.
    public var islandPreferencesBeforeProfileOverride: IslandPreferences?

    enum CodingKeys: String, CodingKey {
        case languageRawValue
        case userSettings
        case customShortcuts
        case shortcutBindings
        case disabledPluginIDs
        case pinnedMenuBarPluginIDs
        case activeProfileRawValue
        case customWorkspaceProfiles
        case activeCustomProfileID
        case pluginFailureRecords
        case accentMaterialRawValue
        case clipboardViewModeRawValue
        case clipboardSortReversed
        case deskViewModeRawValue
        case deskSortReversed
        case flowWorkspaceModeRawValue
        case islandPreferencesBeforeProfileOverride
    }

    public init(
        language: ShellLanguage = .system,
        userSettings: UserSettings = .defaults,
        customShortcuts: [GlobalShortcutAction: KeyCombination] = [:],
        shortcutBindings: [String: KeyCombination] = [:],
        disabledPluginIDs: Set<String> = [],
        pinnedMenuBarPluginIDs: Set<String> = [],
        activeProfile: WorkspaceProfile? = nil,
        customWorkspaceProfiles: [CustomWorkspaceProfile] = [],
        activeCustomProfileID: UUID? = nil,
        pluginFailureRecords: [String: PluginFailureRecord] = [:],
        accentMaterialRawValue: String = "imperialEmerald",
        clipboardViewModeRawValue: String = "list",
        clipboardSortReversed: Bool = false,
        deskViewModeRawValue: String = "list",
        deskSortReversed: Bool = false,
        flowWorkspaceModeRawValue: String = "studio",
        islandPreferencesBeforeProfileOverride: IslandPreferences? = nil
    ) {
        self.languageRawValue = language.rawValue
        self.userSettings = Self.clamped(userSettings)
        var mergedBindings = shortcutBindings
        for (action, combo) in customShortcuts where mergedBindings[action.namespacedID] == nil {
            mergedBindings[action.namespacedID] = combo
        }
        var mergedLegacy = customShortcuts
        for (id, combo) in mergedBindings {
            if let action = GlobalShortcutAction(namespacedID: id) {
                mergedLegacy[action] = combo
            }
        }
        self.customShortcuts = mergedLegacy
        self.shortcutBindings = mergedBindings
        self.disabledPluginIDs = disabledPluginIDs
        self.pinnedMenuBarPluginIDs = pinnedMenuBarPluginIDs
        self.activeProfileRawValue = activeProfile?.rawValue
        self.customWorkspaceProfiles = customWorkspaceProfiles
        self.activeCustomProfileID = activeCustomProfileID
        self.pluginFailureRecords = pluginFailureRecords
        self.accentMaterialRawValue = accentMaterialRawValue
        self.clipboardViewModeRawValue = Self.normalizedCollectionViewModeRawValue(clipboardViewModeRawValue)
        self.clipboardSortReversed = clipboardSortReversed
        self.deskViewModeRawValue = Self.normalizedCollectionViewModeRawValue(deskViewModeRawValue)
        self.deskSortReversed = deskSortReversed
        self.flowWorkspaceModeRawValue = Self.normalizedFlowWorkspaceModeRawValue(flowWorkspaceModeRawValue)
        self.islandPreferencesBeforeProfileOverride = islandPreferencesBeforeProfileOverride?.sanitized()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.languageRawValue = try container.decodeIfPresent(String.self, forKey: .languageRawValue) ?? ShellLanguage.system.rawValue
        let decodedSettings = try container.decodeIfPresent(UserSettings.self, forKey: .userSettings) ?? .defaults
        self.userSettings = Self.clamped(decodedSettings)
        let legacyShortcuts = try container.decodeIfPresent([GlobalShortcutAction: KeyCombination].self, forKey: .customShortcuts) ?? [:]
        var decodedBindings = try container.decodeIfPresent([String: KeyCombination].self, forKey: .shortcutBindings) ?? [:]
        // Seamlessly migrate legacy enum-keyed shortcuts into canonical namespaced IDs (ADR-022).
        for (action, combo) in legacyShortcuts where decodedBindings[action.namespacedID] == nil {
            decodedBindings[action.namespacedID] = combo
        }
        var syncedLegacy = legacyShortcuts
        for (id, combo) in decodedBindings {
            if let action = GlobalShortcutAction(namespacedID: id) {
                syncedLegacy[action] = combo
            }
        }
        self.customShortcuts = syncedLegacy
        self.shortcutBindings = decodedBindings
        self.disabledPluginIDs = try container.decodeIfPresent(Set<String>.self, forKey: .disabledPluginIDs) ?? []
        self.pinnedMenuBarPluginIDs = try container.decodeIfPresent(Set<String>.self, forKey: .pinnedMenuBarPluginIDs) ?? []
        self.activeProfileRawValue = try container.decodeIfPresent(String.self, forKey: .activeProfileRawValue)
        self.customWorkspaceProfiles = try container.decodeIfPresent([CustomWorkspaceProfile].self, forKey: .customWorkspaceProfiles) ?? []
        self.activeCustomProfileID = try container.decodeIfPresent(UUID.self, forKey: .activeCustomProfileID)
        self.pluginFailureRecords = try container.decodeIfPresent([String: PluginFailureRecord].self, forKey: .pluginFailureRecords) ?? [:]
        self.accentMaterialRawValue = try container.decodeIfPresent(String.self, forKey: .accentMaterialRawValue) ?? "imperialEmerald"
        let rawClipboardView = try container.decodeIfPresent(String.self, forKey: .clipboardViewModeRawValue) ?? "list"
        self.clipboardViewModeRawValue = Self.normalizedCollectionViewModeRawValue(rawClipboardView)
        self.clipboardSortReversed = try container.decodeIfPresent(Bool.self, forKey: .clipboardSortReversed) ?? false
        let rawDeskView = try container.decodeIfPresent(String.self, forKey: .deskViewModeRawValue) ?? "list"
        self.deskViewModeRawValue = Self.normalizedCollectionViewModeRawValue(rawDeskView)
        self.deskSortReversed = try container.decodeIfPresent(Bool.self, forKey: .deskSortReversed) ?? false
        let rawFlowMode = try container.decodeIfPresent(String.self, forKey: .flowWorkspaceModeRawValue) ?? "studio"
        self.flowWorkspaceModeRawValue = Self.normalizedFlowWorkspaceModeRawValue(rawFlowMode)
        self.islandPreferencesBeforeProfileOverride = try container.decodeIfPresent(
            IslandPreferences.self,
            forKey: .islandPreferencesBeforeProfileOverride
        )?.sanitized()
    }

    public mutating func setShortcutBinding(_ combination: KeyCombination?, forActionID actionID: String) {
        if let combination {
            shortcutBindings[actionID] = combination
            if let builtIn = GlobalShortcutAction(namespacedID: actionID) {
                customShortcuts[builtIn] = combination
            }
        } else {
            shortcutBindings.removeValue(forKey: actionID)
            if let builtIn = GlobalShortcutAction(namespacedID: actionID) {
                customShortcuts.removeValue(forKey: builtIn)
            }
        }
    }

    public mutating func clearAllShortcutBindings() {
        shortcutBindings.removeAll()
        customShortcuts.removeAll()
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
        copy.island = copy.island.sanitized()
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
        try persist(sanitized)
    }

    /// Publish the new preference only after the status item can be restored on the next launch.
    @discardableResult
    public func setMenuBarPluginPinned(_ pinned: Bool, pluginID: String) throws -> PersistedPreferences {
        guard current.pinnedMenuBarPluginIDs.contains(pluginID) != pinned else { return current }
        var next = current
        if pinned {
            next.pinnedMenuBarPluginIDs.insert(pluginID)
        } else {
            next.pinnedMenuBarPluginIDs.remove(pluginID)
        }
        try persist(next)
        current = next
        return next
    }

    private func persist(_ preferences: PersistedPreferences) throws {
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
        let data = try encoder.encode(preferences)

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

/// Namespaced per-plugin preference store (`Preferences/Plugins/<pluginID>.json`, `0o600`, ADR-022).
/// Supports clean uninstall cleanup without touching external user files, plus live change streams for `PluginSettingsBroker`.
public final class PluginSettingsStore: @unchecked Sendable {
    public enum Mode: Sendable, Equatable {
        case persistent(directoryURL: URL)
        case ephemeral
    }

    public struct Record: Codable, Sendable, Equatable {
        public var schemaVersion: Int
        public var values: [String: PluginSettingValue]

        public init(schemaVersion: Int = 1, values: [String: PluginSettingValue] = [:]) {
            self.schemaVersion = schemaVersion
            self.values = values
        }
    }

    public let mode: Mode
    private let lock = NSLock()
    /// Serializes complete per-store read-modify-write operations, including the atomic file replacement.
    private let mutationLock = NSRecursiveLock()
    private var cache: [String: Record] = [:]
    private var changeContinuations: [String: [UUID: AsyncStream<PluginSettingChange>.Continuation]] = [:]
    private var externalChangeHandler: (@Sendable (PluginSettingChange) -> Void)?

    public init(mode: Mode) {
        self.mode = mode
    }

    deinit {
        let all = lock.withLock { () -> [AsyncStream<PluginSettingChange>.Continuation] in
            let flat = changeContinuations.values.flatMap(\.values)
            changeContinuations.removeAll()
            return flat
        }
        for c in all {
            c.finish()
        }
    }

    public func setExternalChangeHandler(_ handler: (@Sendable (PluginSettingChange) -> Void)?) {
        lock.withLock {
            externalChangeHandler = handler
        }
    }

    public func broker(for pluginID: String) -> any PluginSettingsBroker {
        ScopedPluginSettingsBroker(pluginID: pluginID, store: self)
    }

    public func changes(for pluginID: String) -> AsyncStream<PluginSettingChange> {
        AsyncStream { continuation in
            let token = UUID()
            self.lock.withLock {
                self.changeContinuations[pluginID, default: [:]][token] = continuation
            }
            continuation.onTermination = { [weak self] _ in
                self?.lock.withLock {
                    _ = self?.changeContinuations[pluginID]?.removeValue(forKey: token)
                }
            }
        }
    }

    public static func defaultDirectoryURL() -> URL {
        SettingsStore.defaultFileURL()
            .deletingLastPathComponent()
            .appendingPathComponent("Plugins", isDirectory: true)
    }

    public static func sanitizedFilename(for pluginID: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        let cleaned = String(pluginID.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return (trimmed.isEmpty ? "plugin" : trimmed) + ".json"
    }

    public func fileURL(for pluginID: String) -> URL? {
        guard case .persistent(let dir) = mode else { return nil }
        return dir.appendingPathComponent(Self.sanitizedFilename(for: pluginID), isDirectory: false)
    }

    public func record(for pluginID: String) -> Record {
        mutationLock.lock()
        defer { mutationLock.unlock() }

        if let cached = lock.withLock({ cache[pluginID] }) {
            return cached
        }
        guard let url = fileURL(for: pluginID) else {
            return Record()
        }
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return Record() }
        defer { Darwin.close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size <= 262_144 else {
            return Record()
        }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            if count <= 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        let decoded = (try? JSONDecoder().decode(Record.self, from: data)) ?? Record()
        lock.withLock { cache[pluginID] = decoded }
        return decoded
    }

    public func value(forKey key: String, pluginID: String) -> PluginSettingValue? {
        record(for: pluginID).values[key]
    }

    public func setValue(
        _ value: PluginSettingValue?,
        forKey key: String,
        pluginID: String,
        schemaVersion: Int = 1
    ) throws {
        let change = try updateValue(value, forKey: key, pluginID: pluginID, schemaVersion: schemaVersion)
        let (listeners, handler) = lock.withLock {
            (Array(changeContinuations[pluginID]?.values ?? [:].values), externalChangeHandler)
        }
        for continuation in listeners {
            continuation.yield(change)
        }
        handler?(change)
    }

    private func updateValue(
        _ value: PluginSettingValue?,
        forKey key: String,
        pluginID: String,
        schemaVersion: Int
    ) throws -> PluginSettingChange {
        mutationLock.lock()
        defer { mutationLock.unlock() }

        var next = record(for: pluginID)
        next.schemaVersion = schemaVersion
        if let value {
            next.values[key] = value
        } else {
            next.values.removeValue(forKey: key)
        }
        try save(next, for: pluginID)
        return PluginSettingChange(pluginID: pluginID, key: key, value: value)
    }

    public func save(_ record: Record, for pluginID: String) throws {
        mutationLock.lock()
        defer { mutationLock.unlock() }

        lock.withLock { cache[pluginID] = record }
        guard case .persistent(let dir) = mode else { return }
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

        let fileName = Self.sanitizedFilename(for: pluginID)
        var existingStat = stat()
        if fstatat(dirFD, fileName, &existingStat, AT_SYMLINK_NOFOLLOW) == 0 {
            guard (existingStat.st_mode & S_IFMT) == S_IFREG else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(ELOOP))
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(record)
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

    public func removeAll(for pluginID: String) throws {
        mutationLock.lock()
        defer { mutationLock.unlock() }

        lock.withLock { _ = cache.removeValue(forKey: pluginID) }
        guard case .persistent(let dir) = mode else { return }
        let dirFD = Darwin.open(dir.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirFD >= 0 else { return }
        defer { Darwin.close(dirFD) }
        let fileName = Self.sanitizedFilename(for: pluginID)
        if unlinkat(dirFD, fileName, 0) != 0 && errno != ENOENT {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
}

private struct ScopedPluginSettingsBroker: PluginSettingsBroker {
    let pluginID: String
    let store: PluginSettingsStore

    func value(forKey key: String) async -> PluginSettingValue? {
        store.value(forKey: key, pluginID: pluginID)
    }

    func allValues() async -> [String: PluginSettingValue] {
        store.record(for: pluginID).values
    }

    func setValue(_ value: PluginSettingValue?, forKey key: String) async throws {
        try store.setValue(value, forKey: key, pluginID: pluginID)
    }

    func changes() -> AsyncStream<PluginSettingChange> {
        store.changes(for: pluginID)
    }
}
