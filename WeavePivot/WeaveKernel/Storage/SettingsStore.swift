import Darwin
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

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
    public var clearedShortcutActionIDs: Set<String>
    public var disabledPluginIDs: Set<String>
    public var pinnedMenuBarPluginIDs: Set<String>
    /// Persisted layout for WeavePivot's Menu Bar Control Center (`ADR-039`).
    public var controlCenter: ControlCenterPreferences
    public var activeProfileRawValue: String?
    public var customWorkspaceProfiles: [CustomWorkspaceProfile]
    public var activeCustomProfileID: UUID?
    public var pluginFailureRecords: [String: PluginFailureRecord]
    public var pluginNetworkAuthorizations: [String: PluginNetworkAuthorization]
    public var accentMaterialRawValue: String
    public var clipboardViewModeRawValue: String
    public var clipboardSortReversed: Bool
    public var deskViewModeRawValue: String
    public var deskSortReversed: Bool
    public var flowWorkspaceModeRawValue: String
    /// Snapshot of the user's personalized `IslandPreferences` taken right before a Workspace Profile override
    /// so switching back to `.allRound` (or a profile without Island linkage) restores user tuning losslessly.
    public var islandPreferencesBeforeProfileOverride: IslandPreferences?
    /// Last primary Hub module selected by the user (`ADR-027`, supports `GeneralDefaultHubTab.rememberLast`).
    public var lastActiveHubTabRawValue: String
    /// Current first-launch onboarding experience version.
    /// Fresh installs start at `0`, while pre-existing `settings.json` files without this key migrate automatically.
    public static let currentOnboardingVersion: Int = 1

    /// Developer mode toggle for exposing Design System inspection surfaces (`Stage 3 Wave 1B`).
    public var developerModeEnabled: Bool
    /// Highest completed first-launch onboarding version (`0` = not yet completed).
    public var completedOnboardingVersion: Int

    public var needsOnboarding: Bool {
        completedOnboardingVersion < Self.currentOnboardingVersion
    }

    enum CodingKeys: String, CodingKey {
        case languageRawValue
        case userSettings
        case customShortcuts
        case shortcutBindings
        case clearedShortcutActionIDs
        case disabledPluginIDs
        case pinnedMenuBarPluginIDs
        case controlCenter
        case activeProfileRawValue
        case customWorkspaceProfiles
        case activeCustomProfileID
        case pluginFailureRecords
        case pluginNetworkAuthorizations
        case accentMaterialRawValue
        case clipboardViewModeRawValue
        case clipboardSortReversed
        case deskViewModeRawValue
        case deskSortReversed
        case flowWorkspaceModeRawValue
        case islandPreferencesBeforeProfileOverride
        case lastActiveHubTabRawValue
        case developerModeEnabled
        case completedOnboardingVersion
    }

    public init(
        language: ShellLanguage = .system,
        userSettings: UserSettings = .defaults,
        customShortcuts: [GlobalShortcutAction: KeyCombination] = [:],
        shortcutBindings: [String: KeyCombination] = [:],
        clearedShortcutActionIDs: Set<String> = [],
        disabledPluginIDs: Set<String> = [],
        pinnedMenuBarPluginIDs: Set<String> = [],
        controlCenter: ControlCenterPreferences = .defaults,
        activeProfile: WorkspaceProfile? = nil,
        customWorkspaceProfiles: [CustomWorkspaceProfile] = [],
        activeCustomProfileID: UUID? = nil,
        pluginFailureRecords: [String: PluginFailureRecord] = [:],
        pluginNetworkAuthorizations: [String: PluginNetworkAuthorization] = [:],
        accentMaterialRawValue: String = "imperialEmerald",
        clipboardViewModeRawValue: String = "list",
        clipboardSortReversed: Bool = false,
        deskViewModeRawValue: String = "list",
        deskSortReversed: Bool = false,
        flowWorkspaceModeRawValue: String = "studio",
        islandPreferencesBeforeProfileOverride: IslandPreferences? = nil,
        lastActiveHubTabRawValue: String = "desk",
        developerModeEnabled: Bool = false,
        completedOnboardingVersion: Int = 0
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
        self.clearedShortcutActionIDs = clearedShortcutActionIDs.subtracting(mergedBindings.keys)
        self.disabledPluginIDs = disabledPluginIDs
        self.pinnedMenuBarPluginIDs = pinnedMenuBarPluginIDs
        self.controlCenter = controlCenter.sanitized()
        self.activeProfileRawValue = activeProfile?.rawValue
        self.customWorkspaceProfiles = customWorkspaceProfiles
        self.activeCustomProfileID = activeCustomProfileID
        self.pluginFailureRecords = pluginFailureRecords
        self.pluginNetworkAuthorizations = pluginNetworkAuthorizations
        self.accentMaterialRawValue = accentMaterialRawValue
        self.clipboardViewModeRawValue = Self.normalizedCollectionViewModeRawValue(clipboardViewModeRawValue)
        self.clipboardSortReversed = clipboardSortReversed
        self.deskViewModeRawValue = Self.normalizedCollectionViewModeRawValue(deskViewModeRawValue)
        self.deskSortReversed = deskSortReversed
        self.flowWorkspaceModeRawValue = Self.normalizedFlowWorkspaceModeRawValue(flowWorkspaceModeRawValue)
        self.islandPreferencesBeforeProfileOverride = islandPreferencesBeforeProfileOverride?.sanitized()
        self.lastActiveHubTabRawValue = Self.normalizedHubTabRawValue(lastActiveHubTabRawValue)
        self.developerModeEnabled = developerModeEnabled
        self.completedOnboardingVersion = max(0, completedOnboardingVersion)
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
        let decodedCleared = try container.decodeIfPresent(Set<String>.self, forKey: .clearedShortcutActionIDs) ?? []
        self.clearedShortcutActionIDs = decodedCleared.subtracting(decodedBindings.keys)
        self.disabledPluginIDs = try container.decodeIfPresent(Set<String>.self, forKey: .disabledPluginIDs) ?? []
        self.pinnedMenuBarPluginIDs = try container.decodeIfPresent(Set<String>.self, forKey: .pinnedMenuBarPluginIDs) ?? []
        self.controlCenter = (try container.decodeIfPresent(ControlCenterPreferences.self, forKey: .controlCenter) ?? .defaults).sanitized()
        self.activeProfileRawValue = try container.decodeIfPresent(String.self, forKey: .activeProfileRawValue)
        self.customWorkspaceProfiles = try container.decodeIfPresent([CustomWorkspaceProfile].self, forKey: .customWorkspaceProfiles) ?? []
        self.activeCustomProfileID = try container.decodeIfPresent(UUID.self, forKey: .activeCustomProfileID)
        self.pluginFailureRecords = try container.decodeIfPresent([String: PluginFailureRecord].self, forKey: .pluginFailureRecords) ?? [:]
        self.pluginNetworkAuthorizations = try container.decodeIfPresent([String: PluginNetworkAuthorization].self, forKey: .pluginNetworkAuthorizations) ?? [:]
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
        let rawLastTab = try container.decodeIfPresent(String.self, forKey: .lastActiveHubTabRawValue) ?? "desk"
        self.lastActiveHubTabRawValue = Self.normalizedHubTabRawValue(rawLastTab)
        self.developerModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .developerModeEnabled) ?? false
        self.completedOnboardingVersion = max(
            0,
            try container.decodeIfPresent(Int.self, forKey: .completedOnboardingVersion) ?? 0
        )
    }

    public mutating func setShortcutBinding(_ combination: KeyCombination?, forActionID actionID: String) {
        let builtIn = GlobalShortcutAction(namespacedID: actionID)
        let canonicalID = builtIn?.namespacedID ?? actionID
        if let combination {
            shortcutBindings[canonicalID] = combination
            clearedShortcutActionIDs.remove(canonicalID)
            if let builtIn {
                customShortcuts[builtIn] = combination
            }
        } else {
            shortcutBindings.removeValue(forKey: canonicalID)
            clearedShortcutActionIDs.insert(canonicalID)
            if let builtIn {
                customShortcuts.removeValue(forKey: builtIn)
            }
        }
    }

    public mutating func restoreDefaultShortcutBinding(forActionID actionID: String) {
        let builtIn = GlobalShortcutAction(namespacedID: actionID)
        let canonicalID = builtIn?.namespacedID ?? actionID
        shortcutBindings.removeValue(forKey: canonicalID)
        clearedShortcutActionIDs.remove(canonicalID)
        if let builtIn {
            customShortcuts.removeValue(forKey: builtIn)
        }
    }

    public mutating func clearAllShortcutBindings() {
        shortcutBindings.removeAll()
        customShortcuts.removeAll()
        clearedShortcutActionIDs.removeAll()
    }

    static func normalizedCollectionViewModeRawValue(_ raw: String) -> String {
        raw == "grid" ? "grid" : "list"
    }

    static func normalizedFlowWorkspaceModeRawValue(_ raw: String) -> String {
        raw == "presets" ? "presets" : "studio"
    }

    static func normalizedHubTabRawValue(_ raw: String) -> String {
        switch raw {
        case "desk", "clipboard", "flow", "captures", "toolbox":
            return raw
        default:
            return "desk"
        }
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
        if copy.clipboardManagedBlobSoftLimitBytes <= 0 {
            copy.clipboardManagedBlobSoftLimitBytes = UserSettings.defaultManagedBlobSoftLimitBytes
        }
        copy.island = copy.island.sanitized()
        return copy
    }

    public func makePortableBundle() -> PortablePreferencesBundle {
        var exportedGeneral = userSettings.general
        exportedGeneral.launchAtLoginEnabled = false
        return PortablePreferencesBundle(
            schemaVersion: PortablePreferencesBundle.currentSchemaVersion,
            languageRawValue: languageRawValue,
            accentMaterialRawValue: accentMaterialRawValue,
            general: exportedGeneral,
            appearance: userSettings.appearance,
            island: userSettings.island.sanitized(),
            weftHoverZoomEnabled: userSettings.weftHoverZoomEnabled,
            weftSize: userSettings.weftSize,
            managedBlobSoftLimitBytes: userSettings.clipboardManagedBlobSoftLimitBytes,
            shortcutBindings: shortcutBindings,
            clearedShortcutActionIDs: clearedShortcutActionIDs.isEmpty ? nil : clearedShortcutActionIDs,
            disabledPluginIDs: disabledPluginIDs.subtracting(["builtin.desk"]),
            pinnedMenuBarPluginIDs: pinnedMenuBarPluginIDs,
            controlCenter: controlCenter.sanitized(),
            activeProfileRawValue: activeProfileRawValue,
            customWorkspaceProfiles: customWorkspaceProfiles,
            activeCustomProfileID: activeCustomProfileID,
            clipboardViewModeRawValue: clipboardViewModeRawValue,
            clipboardSortReversed: clipboardSortReversed,
            deskViewModeRawValue: deskViewModeRawValue,
            deskSortReversed: deskSortReversed,
            flowWorkspaceModeRawValue: flowWorkspaceModeRawValue
        )
    }

    public mutating func applyPortableBundle(
        _ bundle: PortablePreferencesBundle,
        preserveLaunchAtLogin: Bool
    ) {
        languageRawValue = (ShellLanguage(rawValue: bundle.languageRawValue) ?? .system).rawValue
        accentMaterialRawValue = bundle.accentMaterialRawValue
        var importedGeneral = bundle.general
        importedGeneral.launchAtLoginEnabled = preserveLaunchAtLogin
        userSettings.general = importedGeneral
        userSettings.appearance = bundle.appearance
        userSettings.applyIslandPreferences(bundle.island)
        userSettings.weftHoverZoomEnabled = bundle.weftHoverZoomEnabled
        userSettings.weftSize = bundle.weftSize
        if UserSettings.allowedManagedBlobSoftLimitBytes.contains(bundle.managedBlobSoftLimitBytes) {
            userSettings.clipboardManagedBlobSoftLimitBytes = bundle.managedBlobSoftLimitBytes
        }
        userSettings = Self.clamped(userSettings)
        clearAllShortcutBindings()
        for (actionID, combo) in bundle.shortcutBindings {
            setShortcutBinding(combo, forActionID: actionID)
        }
        for clearedID in bundle.clearedShortcutActionIDs ?? [] where bundle.shortcutBindings[clearedID] == nil {
            setShortcutBinding(nil, forActionID: clearedID)
        }
        disabledPluginIDs = bundle.disabledPluginIDs.subtracting(["builtin.desk"])
        pinnedMenuBarPluginIDs = bundle.pinnedMenuBarPluginIDs
        if let importedControlCenter = bundle.controlCenter {
            controlCenter = importedControlCenter.sanitized()
        }
        activeProfileRawValue = bundle.activeProfileRawValue
        customWorkspaceProfiles = bundle.customWorkspaceProfiles
        activeCustomProfileID = bundle.activeCustomProfileID
        clipboardViewModeRawValue = Self.normalizedCollectionViewModeRawValue(bundle.clipboardViewModeRawValue)
        clipboardSortReversed = bundle.clipboardSortReversed
        deskViewModeRawValue = Self.normalizedCollectionViewModeRawValue(bundle.deskViewModeRawValue)
        deskSortReversed = bundle.deskSortReversed
        flowWorkspaceModeRawValue = Self.normalizedFlowWorkspaceModeRawValue(bundle.flowWorkspaceModeRawValue)
        islandPreferencesBeforeProfileOverride = nil
    }
}

/// Zero-PII portable configuration archive (`ADR-027`).
/// Never contains clipboard items, screenshots, Desk files, local paths, network authorizations, or Keychain secrets.
public struct PortablePreferencesBundle: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var languageRawValue: String
    public var accentMaterialRawValue: String
    public var general: GeneralPreferences
    public var appearance: AppearancePreferences
    public var island: IslandPreferences
    public var weftHoverZoomEnabled: Bool
    public var weftSize: WeaveWeftSize
    public var managedBlobSoftLimitBytes: Int64
    public var shortcutBindings: [String: KeyCombination]
    public var clearedShortcutActionIDs: Set<String>?
    public var disabledPluginIDs: Set<String>
    public var pinnedMenuBarPluginIDs: Set<String>
    public var controlCenter: ControlCenterPreferences?
    public var activeProfileRawValue: String?
    public var customWorkspaceProfiles: [CustomWorkspaceProfile]
    public var activeCustomProfileID: UUID?
    public var clipboardViewModeRawValue: String
    public var clipboardSortReversed: Bool
    public var deskViewModeRawValue: String
    public var deskSortReversed: Bool
    public var flowWorkspaceModeRawValue: String
}

/// Atomic local settings repository supporting `.persistent` and zero-disk `.ephemeral` (`--smoke` / tests).
/// Thread-safe via `NSRecursiveLock` and backed by `POSIXAtomicFileStore` (`ADR-006`).
public final class SettingsStore: @unchecked Sendable {
    public enum Mode: Sendable, Equatable {
        case persistent(fileURL: URL)
        case ephemeral
    }

    public static let legacyDeveloperModeDefaultsKey = "WeavePivot.DeveloperMode"

    public let mode: Mode
    private let legacyDefaults: UserDefaults?
    private let stateLock = NSRecursiveLock()
    private let persistQueue = DispatchQueue(label: "com.willxue.pw.weavepivot.settings.persist", qos: .utility)
    private var _current: PersistedPreferences
    private var pendingPersistGeneration: UInt64 = 0
    private var lastPersistedGeneration: UInt64 = 0
    private let _recoveredCorruptBackupURL: URL?
    private let _loadFailureDescription: String?
    private var pendingLegacyDeveloperModeCleanup = false

    public var current: PersistedPreferences {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _current
    }

    public var recoveredCorruptBackupURL: URL? { _recoveredCorruptBackupURL }
    public var loadFailureDescription: String? { _loadFailureDescription }

    public init(mode: Mode, legacyDefaults: UserDefaults? = nil) {
        self.mode = mode
        self.legacyDefaults = legacyDefaults
        let loaded = Self.load(mode: mode, legacyDefaults: legacyDefaults)
        self._current = loaded.preferences
        self._recoveredCorruptBackupURL = loaded.corruptBackupURL
        self._loadFailureDescription = loaded.loadFailure
        if loaded.migratedLegacyDeveloperMode, case .persistent = mode {
            let persisted = WeaveBoundaryDiagnostics.run(
                domain: .settings,
                operation: "settings.persistLegacyDeveloperModeMigration"
            ) {
                try persist(loaded.preferences)
                return true
            } ?? false
            if persisted {
                legacyDefaults?.removeObject(forKey: Self.legacyDeveloperModeDefaultsKey)
            } else {
                self.pendingLegacyDeveloperModeCleanup = true
            }
        }
    }

    public static func makeProductionPersistent(
        fileURL: URL = defaultFileURL(),
        legacyDefaults: UserDefaults? = .standard
    ) -> SettingsStore {
        SettingsStore(mode: .persistent(fileURL: fileURL), legacyDefaults: legacyDefaults)
    }

    /// Reads macOS global `AppleInterfaceStyle` without scattering raw `UserDefaults.standard` calls.
    /// Pass an isolated `UserDefaults` suite in tests for deterministic behavior.
    public static func systemInterfaceStyle(defaults: UserDefaults? = nil) -> String? {
        if let defaults {
            return defaults.string(forKey: "AppleInterfaceStyle")
        }
        return UserDefaults().persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String
    }

    @discardableResult
    public func setDeveloperModeEnabled(_ enabled: Bool) throws -> PersistedPreferences {
        try update { prefs in
            prefs.developerModeEnabled = enabled
        }
    }

    /// Persists onboarding completion asynchronously without blocking the main thread.
    @discardableResult
    public func markOnboardingCompleted(
        version: Int = PersistedPreferences.currentOnboardingVersion
    ) -> PersistedPreferences {
        updateAsyncPersist { prefs in
            prefs.completedOnboardingVersion = max(prefs.completedOnboardingVersion, max(0, version))
        }
    }

    public static func defaultFileURL() -> URL {
        WeaveRuntimeEnvironment.applicationSupportDirectoryURL()
            .appendingPathComponent("Preferences", isDirectory: true)
            .appendingPathComponent("settings.json")
    }

    private static func sanitize(_ preferences: PersistedPreferences) -> PersistedPreferences {
        var sanitized = preferences
        sanitized.userSettings = PersistedPreferences.clamped(preferences.userSettings)
        sanitized.clipboardViewModeRawValue = PersistedPreferences.normalizedCollectionViewModeRawValue(preferences.clipboardViewModeRawValue)
        sanitized.deskViewModeRawValue = PersistedPreferences.normalizedCollectionViewModeRawValue(preferences.deskViewModeRawValue)
        sanitized.flowWorkspaceModeRawValue = PersistedPreferences.normalizedFlowWorkspaceModeRawValue(preferences.flowWorkspaceModeRawValue)
        sanitized.controlCenter = preferences.controlCenter.sanitized()
        sanitized.completedOnboardingVersion = max(0, preferences.completedOnboardingVersion)
        return sanitized
    }

    public func save(_ preferences: PersistedPreferences) throws {
        let sanitized = Self.sanitize(preferences)
        try persistQueue.sync {
            let (previous, targetGen): (PersistedPreferences, UInt64) = {
                self.stateLock.lock()
                defer { self.stateLock.unlock() }
                let prev = self._current
                self._current = sanitized
                self.pendingPersistGeneration &+= 1
                return (prev, self.pendingPersistGeneration)
            }()
            do {
                try self.persist(sanitized)
            } catch {
                self.stateLock.lock()
                if self.pendingPersistGeneration == targetGen {
                    self._current = previous
                }
                self.stateLock.unlock()
                throw error
            }
            let shouldCleanLegacy: Bool = {
                self.stateLock.lock()
                defer { self.stateLock.unlock() }
                if targetGen > self.lastPersistedGeneration {
                    self.lastPersistedGeneration = targetGen
                }
                let clean = self.pendingLegacyDeveloperModeCleanup
                if clean {
                    self.pendingLegacyDeveloperModeCleanup = false
                }
                return clean
            }()
            if shouldCleanLegacy {
                self.legacyDefaults?.removeObject(forKey: Self.legacyDeveloperModeDefaultsKey)
            }
        }
    }

    /// Publish the new preference only after the status item can be restored on the next launch.
    @discardableResult
    public func setMenuBarPluginPinned(_ pinned: Bool, pluginID: String) throws -> PersistedPreferences {
        try persistQueue.sync {
            let transition: (previous: PersistedPreferences, sanitized: PersistedPreferences, targetGen: UInt64)? = {
                self.stateLock.lock()
                defer { self.stateLock.unlock() }
                guard self._current.pinnedMenuBarPluginIDs.contains(pluginID) != pinned else {
                    return nil
                }
                let previous = self._current
                var next = previous
                if pinned {
                    next.pinnedMenuBarPluginIDs.insert(pluginID)
                } else {
                    next.pinnedMenuBarPluginIDs.remove(pluginID)
                }
                let sanitized = Self.sanitize(next)
                self._current = sanitized
                self.pendingPersistGeneration &+= 1
                return (previous, sanitized, self.pendingPersistGeneration)
            }()
            guard let transition else {
                return self.current
            }
            do {
                try self.persist(transition.sanitized)
            } catch {
                self.stateLock.lock()
                if self.pendingPersistGeneration == transition.targetGen {
                    self._current = transition.previous
                }
                self.stateLock.unlock()
                throw error
            }
            let shouldCleanLegacy: Bool = {
                self.stateLock.lock()
                defer { self.stateLock.unlock() }
                if transition.targetGen > self.lastPersistedGeneration {
                    self.lastPersistedGeneration = transition.targetGen
                }
                let clean = self.pendingLegacyDeveloperModeCleanup
                if clean {
                    self.pendingLegacyDeveloperModeCleanup = false
                }
                return clean
            }()
            if shouldCleanLegacy {
                self.legacyDefaults?.removeObject(forKey: Self.legacyDeveloperModeDefaultsKey)
            }
            return transition.sanitized
        }
    }

    private func persist(_ preferences: PersistedPreferences) throws {
        guard case .persistent(let fileURL) = mode else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(preferences)
        do {
            try POSIXAtomicFileStore.writeAtomic(data, to: fileURL)
        } catch let error as POSIXAtomicFileStoreError {
            throw error.nsError
        }
    }

    private func drainPendingPersistence() {
        let snapshot: (preferences: PersistedPreferences, generation: UInt64)? = {
            stateLock.lock()
            defer { stateLock.unlock() }
            guard pendingPersistGeneration > lastPersistedGeneration else { return nil }
            return (_current, pendingPersistGeneration)
        }()
        guard let snapshot else { return }
        let persisted = WeaveBoundaryDiagnostics.run(
            domain: .settings,
            operation: "settings.asyncPersist"
        ) {
            try persist(snapshot.preferences)
            return true
        } ?? false
        guard persisted else { return }
        let shouldCleanLegacy: Bool = {
            stateLock.lock()
            defer { stateLock.unlock() }
            if snapshot.generation > lastPersistedGeneration {
                lastPersistedGeneration = snapshot.generation
            }
            let clean = pendingLegacyDeveloperModeCleanup
            if clean {
                pendingLegacyDeveloperModeCleanup = false
            }
            return clean
        }()
        if shouldCleanLegacy {
            legacyDefaults?.removeObject(forKey: Self.legacyDeveloperModeDefaultsKey)
        }
    }

    @discardableResult
    public func update(_ mutate: (inout PersistedPreferences) -> Void) throws -> PersistedPreferences {
        try persistQueue.sync {
            let (previous, sanitized, targetGen): (PersistedPreferences, PersistedPreferences, UInt64) = {
                self.stateLock.lock()
                defer { self.stateLock.unlock() }
                let prev = self._current
                var next = prev
                mutate(&next)
                let clamped = Self.sanitize(next)
                self._current = clamped
                self.pendingPersistGeneration &+= 1
                return (prev, clamped, self.pendingPersistGeneration)
            }()
            do {
                try self.persist(sanitized)
            } catch {
                self.stateLock.lock()
                if self.pendingPersistGeneration == targetGen {
                    self._current = previous
                }
                self.stateLock.unlock()
                throw error
            }
            let shouldCleanLegacy: Bool = {
                self.stateLock.lock()
                defer { self.stateLock.unlock() }
                if targetGen > self.lastPersistedGeneration {
                    self.lastPersistedGeneration = targetGen
                }
                let clean = self.pendingLegacyDeveloperModeCleanup
                if clean {
                    self.pendingLegacyDeveloperModeCleanup = false
                }
                return clean
            }()
            if shouldCleanLegacy {
                self.legacyDefaults?.removeObject(forKey: Self.legacyDeveloperModeDefaultsKey)
            }
            return sanitized
        }
    }

    /// Updates in-memory preferences immediately (zero main-thread APFS `fsync` stall) and coalesces
    /// atomic disk persistence on a serial background utility queue.
    /// Pair with `flushPendingPersistence()` during app termination to guarantee durability.
    @discardableResult
    public func updateAsyncPersist(_ mutate: (inout PersistedPreferences) -> Void) -> PersistedPreferences {
        let sanitized: PersistedPreferences = {
            stateLock.lock()
            defer { stateLock.unlock() }
            var next = _current
            mutate(&next)
            let clamped = Self.sanitize(next)
            _current = clamped
            pendingPersistGeneration &+= 1
            return clamped
        }()
        if case .persistent = mode {
            persistQueue.async { [weak self] in
                self?.drainPendingPersistence()
            }
        }
        return sanitized
    }

    /// Blocks until all queued `updateAsyncPersist` mutations have been durably written to disk.
    public func flushPendingPersistence() {
        guard case .persistent = mode else { return }
        persistQueue.sync {
            self.drainPendingPersistence()
        }
    }

    private static func applyingLegacyDefaults(
        to preferences: PersistedPreferences,
        legacyDefaults: UserDefaults?,
        hasExplicitDeveloperMode: Bool
    ) -> (preferences: PersistedPreferences, didMigrate: Bool) {
        guard !hasExplicitDeveloperMode,
              let legacyDefaults,
              legacyDefaults.object(forKey: Self.legacyDeveloperModeDefaultsKey) != nil else {
            return (preferences, false)
        }
        var migrated = preferences
        migrated.developerModeEnabled = legacyDefaults.bool(forKey: Self.legacyDeveloperModeDefaultsKey)
        return (migrated, true)
    }

    private static func load(
        mode: Mode,
        legacyDefaults: UserDefaults?
    ) -> (preferences: PersistedPreferences, corruptBackupURL: URL?, loadFailure: String?, migratedLegacyDeveloperMode: Bool) {
        guard case .persistent(let fileURL) = mode else {
            let migrated = applyingLegacyDefaults(
                to: PersistedPreferences(),
                legacyDefaults: legacyDefaults,
                hasExplicitDeveloperMode: false
            )
            return (migrated.preferences, nil, nil, migrated.didMigrate)
        }
        let data: Data
        do {
            data = try POSIXAtomicFileStore.readRegularFile(at: fileURL, maxBytes: 1_048_576)
        } catch POSIXAtomicFileStoreError.fileNotFound {
            let migrated = applyingLegacyDefaults(
                to: PersistedPreferences(),
                legacyDefaults: legacyDefaults,
                hasExplicitDeveloperMode: false
            )
            return (migrated.preferences, nil, nil, migrated.didMigrate)
        } catch POSIXAtomicFileStoreError.symlinkOrNonRegularFile {
            return (PersistedPreferences(), nil, "settings path is not a regular file", false)
        } catch POSIXAtomicFileStoreError.fileTooLarge {
            return (PersistedPreferences(), nil, "settings file exceeds 1 MiB safety limit", false)
        } catch POSIXAtomicFileStoreError.posix(let err) {
            return (PersistedPreferences(), nil, "POSIX errno \(err) reading settings file", false)
        } catch {
            return (PersistedPreferences(), nil, "failed reading settings file", false)
        }

        do {
            var decoded = try JSONDecoder().decode(PersistedPreferences.self, from: data)
            decoded.userSettings = PersistedPreferences.clamped(decoded.userSettings)
            let rawObject = WeaveBoundaryDiagnostics.run(
                domain: .settings,
                operation: "settings.inspectRawJSONForLegacyMigration"
            ) {
                try JSONSerialization.jsonObject(with: data)
            } as? [String: Any]
            let hasExplicitDevMode = rawObject?["developerModeEnabled"] != nil
            if rawObject?["completedOnboardingVersion"] == nil {
                // Pre-existing settings.json created before onboarding was introduced:
                // mark current version completed so upgrading users are never interrupted on launch.
                decoded.completedOnboardingVersion = PersistedPreferences.currentOnboardingVersion
            }
            let migrated = applyingLegacyDefaults(
                to: decoded,
                legacyDefaults: legacyDefaults,
                hasExplicitDeveloperMode: hasExplicitDevMode
            )
            return (migrated.preferences, nil, nil, migrated.didMigrate)
        } catch {
            let backupURL = POSIXAtomicFileStore.preserveCorruptBackup(at: fileURL)
            return (PersistedPreferences(), backupURL, "corrupt JSON settings backed up", false)
        }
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
    private let legacyDefaults: UserDefaults?
    private let lock = NSLock()
    /// Serializes complete per-store read-modify-write operations, including the atomic file replacement.
    private let mutationLock = NSRecursiveLock()
    private var cache: [String: Record] = [:]
    private var changeContinuations: [String: [UUID: AsyncStream<PluginSettingChange>.Continuation]] = [:]
    private var externalChangeHandler: (@Sendable (PluginSettingChange) -> Void)?

    public init(mode: Mode, legacyDefaults: UserDefaults? = nil) {
        self.mode = mode
        self.legacyDefaults = legacyDefaults
    }

    public static func makeProductionPersistent(
        directoryURL: URL = defaultDirectoryURL(),
        legacyDefaults: UserDefaults? = .standard
    ) -> PluginSettingsStore {
        PluginSettingsStore(mode: .persistent(directoryURL: directoryURL), legacyDefaults: legacyDefaults)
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
        guard let data = WeaveBoundaryDiagnostics.run(
            domain: .settings,
            operation: "pluginSettings.readRecord",
            suppressNotFound: true,
            { try POSIXAtomicFileStore.readRegularFile(at: url, maxBytes: 262_144) }
        ) else {
            return Record()
        }
        let decoded = WeaveBoundaryDiagnostics.run(
            domain: .settings,
            operation: "pluginSettings.decodeRecord",
            { try JSONDecoder().decode(Record.self, from: data) }
        ) ?? Record()
        lock.withLock { cache[pluginID] = decoded }
        return decoded
    }

    public func value(forKey key: String, pluginID: String) -> PluginSettingValue? {
        record(for: pluginID).values[key]
    }

    /// Reads a string-list plugin setting, transparently migrating from an optional legacy `UserDefaults`
    /// key on first access only when the plugin setting key has never been stored in `PluginSettingsStore`.
    public func stringList(
        forKey key: String,
        pluginID: String,
        legacyDefaultsKey: String? = nil
    ) -> [String]? {
        mutationLock.lock()
        defer { mutationLock.unlock() }

        if let stored = value(forKey: key, pluginID: pluginID)?.stringListValue {
            return stored
        }
        guard let legacyDefaultsKey,
              let legacy = legacyDefaults?.stringArray(forKey: legacyDefaultsKey) else {
            return nil
        }
        let migrated = WeaveBoundaryDiagnostics.run(
            domain: .settings,
            operation: "pluginSettings.migrateLegacyStringList"
        ) {
            _ = try updateValue(.stringList(legacy), forKey: key, pluginID: pluginID, schemaVersion: 1)
            return true
        } ?? false
        if migrated, case .persistent = mode {
            legacyDefaults?.removeObject(forKey: legacyDefaultsKey)
        }
        return legacy
    }

    public func setStringList(
        _ values: [String],
        forKey key: String,
        pluginID: String
    ) throws {
        try setValue(.stringList(values), forKey: key, pluginID: pluginID)
    }

    public func setValue(
        _ value: PluginSettingValue?,
        forKey key: String,
        pluginID: String,
        schemaVersion: Int = 1,
        notifyExternalHandler: Bool = true
    ) throws {
        let change = try updateValue(value, forKey: key, pluginID: pluginID, schemaVersion: schemaVersion)
        let (listeners, handler) = lock.withLock {
            (Array(changeContinuations[pluginID]?.values ?? [:].values), externalChangeHandler)
        }
        for continuation in listeners {
            continuation.yield(change)
        }
        if notifyExternalHandler {
            handler?(change)
        }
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

        if case .persistent(let dir) = mode {
            let fileName = Self.sanitizedFilename(for: pluginID)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(record)
            do {
                try POSIXAtomicFileStore.writeAtomic(data, fileName: fileName, inDirectory: dir)
            } catch let error as POSIXAtomicFileStoreError {
                throw error.nsError
            }
        }
        lock.withLock { cache[pluginID] = record }
    }

    public func removeAll(for pluginID: String) throws {
        mutationLock.lock()
        defer { mutationLock.unlock() }

        lock.withLock { _ = cache.removeValue(forKey: pluginID) }
        guard case .persistent(let dir) = mode else { return }
        let fileName = Self.sanitizedFilename(for: pluginID)
        do {
            try POSIXAtomicFileStore.deleteRegularFile(fileName: fileName, inDirectory: dir)
        } catch let error as POSIXAtomicFileStoreError {
            throw error.nsError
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
        try store.setValue(value, forKey: key, pluginID: pluginID, notifyExternalHandler: false)
    }

    func changes() -> AsyncStream<PluginSettingChange> {
        store.changes(for: pluginID)
    }
}
