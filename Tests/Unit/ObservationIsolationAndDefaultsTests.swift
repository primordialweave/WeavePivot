import Foundation
import Observation
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveArchiveConvertPlugin

@MainActor
final class ObservationIsolationAndDefaultsTests: XCTestCase {
    private final class ObservationFlagBox: @unchecked Sendable {
        private let lock = NSLock()
        private var triggered = false

        func mark() {
            lock.withLock {
                triggered = true
            }
        }

        var isTriggered: Bool {
            lock.withLock { triggered }
        }
    }

    private final class DiagnosticEventBox: @unchecked Sendable {
        private let lock = NSLock()
        private var events: [WeaveBoundaryDiagnosticEvent] = []

        func append(_ event: WeaveBoundaryDiagnosticEvent) {
            lock.withLock {
                events.append(event)
            }
        }

        func snapshot() -> [WeaveBoundaryDiagnosticEvent] {
            lock.withLock { events }
        }
    }

    private func makeDummySnapshot(id: String = "com.example.mock") -> PluginSnapshot {
        let manifest = PluginManifest(
            id: id,
            displayNameKey: "plugin.mock.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [],
            canDisable: true
        )
        return PluginSnapshot(
            manifest: manifest,
            state: .active,
            contributionPoints: [],
            grantedCapabilities: []
        )
    }

    // MARK: - 1. Observation Domain Isolation (`withObservationTracking`)

    func testAppearanceStateIsolationDoesNotInvalidateOnPluginOrRuntimeOrNonAppearanceMutations() async {
        let controller = ApplicationController(automated: true)
        let appearanceFlag = ObservationFlagBox()

        withObservationTracking {
            _ = controller.appearanceState.accentMaterial
            _ = controller.appearanceState.appearancePreferences
            _ = controller.appearanceState.islandPreferences
            _ = controller.appearanceState.weftHoverZoomEnabled
            _ = controller.appearanceState.weftSize
            _ = controller.appearanceState.language
            _ = controller.appearanceState.resolvedColorScheme
            _ = controller.appearanceState.selectedHubTab
        } onChange: {
            appearanceFlag.mark()
        }

        // Unrelated mutations across PluginEcosystemState, ShellRuntimeState, non-appearance UserSettings, and ShellState lifecycle
        controller.pluginState.disabledPluginIDs.insert(BuiltInPluginID.capture)
        controller.pluginState.pluginSnapshots = [makeDummySnapshot()]
        controller.pluginState.verifiedPluginCatalogs = [
            VerifiedPluginCatalog(
                id: "cat.test",
                title: "Test Catalog",
                signingKeyID: "key.test",
                generatedAt: Date(timeIntervalSince1970: 1_700_000_000),
                entries: []
            )
        ]
        controller.pluginState.trustedCatalogKeys = [
            PluginCatalogTrustedKey(id: "key.test", label: "Test Key", publicKeyBase64: "AAAA")
        ]
        controller.pluginState.activeWorkspaceProfile = .coding
        controller.pluginState.isSafeModeActive = true
        controller.pluginState.pluginNetworkRevision &+= 1
        controller.pluginState.workspacePluginSearchResults = [
            PluginSearchResult(id: "hit.1", pluginID: "com.example.mock", title: "Mock Hit")
        ]

        controller.runtimeState.managedStorageBytes = 4096
        controller.runtimeState.isStorageDegraded = true
        controller.runtimeState.developerModeEnabled = true
        controller.runtimeState.launchAtLoginState = .enabled

        controller.currentUserSettings.clipboardRetentionDays = 7
        controller.currentUserSettings.clipboardMaxItems = 100
        _ = controller.state.apply(.openHub)

        XCTAssertFalse(
            appearanceFlag.isTriggered,
            "Mutating plugin, runtime, non-appearance UserSettings, or shell open/close must not invalidate ShellAppearanceState"
        )

        // Mutating an appearance property via ApplicationController forwarding must trigger ShellAppearanceState
        controller.accentMaterial = .blueWater
        XCTAssertTrue(appearanceFlag.isTriggered)
        XCTAssertEqual(controller.appearanceState.accentMaterial, .blueWater)
        XCTAssertEqual(controller.accentMaterial, .blueWater)

        await controller.cleanUpAsync()
    }

    func testPluginStateIsolationDoesNotInvalidateOnAppearanceOrRuntimeMutations() async {
        let controller = ApplicationController(automated: true)
        let pluginFlag = ObservationFlagBox()

        withObservationTracking {
            _ = controller.pluginState.disabledPluginIDs
            _ = controller.pluginState.pluginSnapshots
            _ = controller.pluginState.isSafeModeActive
            _ = controller.pluginState.verifiedPluginCatalogs
            _ = controller.pluginState.trustedCatalogKeys
            _ = controller.pluginState.activeWorkspaceProfile
            _ = controller.pluginState.pluginSettingsRevision
        } onChange: {
            pluginFlag.mark()
        }

        controller.appearanceState.accentMaterial = .amberHoney
        controller.appearanceState.systemIsDark = true
        controller.appearanceState.appearancePreferences.themeMode = .obsidianDark
        controller.appearanceState.selectedHubTab = .clipboard
        _ = controller.state.apply(.chooseLanguage(.en))

        controller.runtimeState.managedStorageBytes = 2048
        controller.runtimeState.isStorageDegraded = true
        controller.runtimeState.developerModeEnabled = true

        XCTAssertFalse(
            pluginFlag.isTriggered,
            "Mutating ShellAppearanceState or ShellRuntimeState must not invalidate PluginEcosystemState"
        )

        controller.disabledPluginIDs.insert(BuiltInPluginID.capture)
        XCTAssertTrue(pluginFlag.isTriggered)
        XCTAssertTrue(controller.pluginState.disabledPluginIDs.contains(BuiltInPluginID.capture))
        XCTAssertFalse(controller.isPluginEnabled(BuiltInPluginID.capture))
        XCTAssertTrue(controller.isPluginEnabled(BuiltInPluginID.desk), "Core Desk plugin stays permanently enabled")

        await controller.cleanUpAsync()
    }

    func testRuntimeStateIsolationAndSelectiveUserSettingsSync() async {
        let controller = ApplicationController(automated: true)
        let runtimeFlag = ObservationFlagBox()

        withObservationTracking {
            _ = controller.runtimeState.isStorageDegraded
            _ = controller.runtimeState.managedStorageBytes
            _ = controller.runtimeState.developerModeEnabled
            _ = controller.runtimeState.generalPreferences
        } onChange: {
            runtimeFlag.mark()
        }

        controller.appearanceState.accentMaterial = .celadonJade
        controller.pluginState.isSafeModeActive = true
        controller.currentUserSettings.appearance.themeMode = .obsidianDark

        XCTAssertFalse(
            runtimeFlag.isTriggered,
            "Mutating appearance-only UserSettings fields must not invalidate ShellRuntimeState"
        )
        XCTAssertEqual(controller.appearanceState.appearancePreferences.themeMode, .obsidianDark)
        XCTAssertEqual(controller.resolvedColorScheme, .dark)

        let languageFlag = ObservationFlagBox()
        withObservationTracking {
            _ = controller.appearanceState.language
        } onChange: {
            languageFlag.mark()
        }
        _ = controller.state.apply(.openHub)
        XCTAssertFalse(languageFlag.isTriggered, "Non-language ShellAction must not invalidate appearanceState.language")

        _ = controller.state.apply(.chooseLanguage(.en))
        XCTAssertTrue(languageFlag.isTriggered)
        XCTAssertEqual(controller.appearanceState.language, .en)

        controller.managedStorageBytes = 8192
        XCTAssertTrue(runtimeFlag.isTriggered)
        XCTAssertEqual(controller.runtimeState.managedStorageBytes, 8192)

        await controller.cleanUpAsync()
    }

    // MARK: - 2. UserDefaults Consolidation & Legacy Migration

    func testDeveloperModeMigratesLegacyUserDefaultsIntoSettingsStoreWithoutPollutingStandard() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-s3w1b-devmode-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "com.willxue.pw.weavepivot.test.devmode.\(UUID().uuidString)"
        let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }

        let standardBefore = UserDefaults.standard.object(forKey: SettingsStore.legacyDeveloperModeDefaultsKey) as? Bool
        suite.set(true, forKey: SettingsStore.legacyDeveloperModeDefaultsKey)

        let settingsURL = tempDir.appendingPathComponent("settings.json")
        let initialStore = SettingsStore(mode: .persistent(fileURL: settingsURL), legacyDefaults: suite)
        XCTAssertTrue(initialStore.current.developerModeEnabled)
        XCTAssertNil(
            suite.object(forKey: SettingsStore.legacyDeveloperModeDefaultsKey),
            "Successful persistent migration must clear legacy UserDefaults key"
        )

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(settingsStore: initialStore)
        )
        controller.launch()
        XCTAssertTrue(controller.developerModeEnabled)
        XCTAssertTrue(controller.runtimeState.developerModeEnabled)

        // Toggle off: persists explicit `false` into settings.json
        controller.toggleDeveloperMode()
        XCTAssertFalse(controller.developerModeEnabled)
        XCTAssertFalse(controller.runtimeState.developerModeEnabled)
        await controller.cleanUpAsync()

        // Reload while an independent legacy suite STILL holds `true`: explicit JSON `false` must win
        let staleSuiteName = "com.willxue.pw.weavepivot.test.devmode.stale.\(UUID().uuidString)"
        let staleSuite = try XCTUnwrap(UserDefaults(suiteName: staleSuiteName))
        defer { staleSuite.removePersistentDomain(forName: staleSuiteName) }
        staleSuite.set(true, forKey: SettingsStore.legacyDeveloperModeDefaultsKey)
        let reloadedStore = SettingsStore(mode: .persistent(fileURL: settingsURL), legacyDefaults: staleSuite)
        XCTAssertFalse(reloadedStore.current.developerModeEnabled)

        // Deleting settings.json and reloading with original `suite` must NOT resurrect legacy `true`
        try FileManager.default.removeItem(at: settingsURL)
        let reloadedAfterDelete = SettingsStore(mode: .persistent(fileURL: settingsURL), legacyDefaults: suite)
        XCTAssertFalse(reloadedAfterDelete.current.developerModeEnabled)

        // Upgrading a pre-Wave-1B settings.json lacking `developerModeEnabled` migrates legacy `true` while keeping other fields
        suite.set(true, forKey: SettingsStore.legacyDeveloperModeDefaultsKey)
        let legacyJSON = #"{"languageRawValue":"en"}"#
        let upgradeURL = tempDir.appendingPathComponent("legacy-settings.json")
        try Data(legacyJSON.utf8).write(to: upgradeURL)
        let upgradedStore = SettingsStore(mode: .persistent(fileURL: upgradeURL), legacyDefaults: suite)
        XCTAssertEqual(upgradedStore.current.language, .en)
        XCTAssertTrue(upgradedStore.current.developerModeEnabled)
        XCTAssertNil(suite.object(forKey: SettingsStore.legacyDeveloperModeDefaultsKey))

        try FileManager.default.removeItem(at: upgradeURL)
        let upgradedReloadAfterDelete = SettingsStore(mode: .persistent(fileURL: upgradeURL), legacyDefaults: suite)
        XCTAssertFalse(upgradedReloadAfterDelete.current.developerModeEnabled)

        let standardAfter = UserDefaults.standard.object(forKey: SettingsStore.legacyDeveloperModeDefaultsKey) as? Bool
        XCTAssertEqual(standardBefore, standardAfter, "Tests must never mutate UserDefaults.standard")
    }

    func testArchiveConvertStoreFavoritesPersistViaPluginSettingsStoreWithLegacyMigration() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-s3w1b-toolbox-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "com.willxue.pw.weavepivot.test.toolbox.\(UUID().uuidString)"
        let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }

        let standardBefore = UserDefaults.standard.stringArray(forKey: ArchiveConvertStore.favoritesDefaultsKey)
        suite.set(
            [ToolboxToolID.zipTool.rawValue, ToolboxToolID.qrBarcode.rawValue],
            forKey: ArchiveConvertStore.favoritesDefaultsKey
        )

        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let engine = TaskEngine()
        let pluginStore = PluginSettingsStore(mode: .persistent(directoryURL: tempDir), legacyDefaults: suite)

        let store = ArchiveConvertStore(
            repository: repo,
            taskEngine: engine,
            persistsFavorites: true,
            pluginSettingsStore: pluginStore
        )
        XCTAssertEqual(store.favoriteTools, [.zipTool, .qrBarcode])
        XCTAssertNil(
            suite.object(forKey: ArchiveConvertStore.favoritesDefaultsKey),
            "Successful persistent plugin migration must clear legacy UserDefaults key"
        )

        // Removing all favorites persists explicit `[]` and must NOT resurrect legacy UserDefaults on next reload
        store.toggleFavorite(.zipTool)
        store.toggleFavorite(.qrBarcode)
        XCTAssertTrue(store.favoriteTools.isEmpty)

        let staleSuiteName = "com.willxue.pw.weavepivot.test.toolbox.stale.\(UUID().uuidString)"
        let staleSuite = try XCTUnwrap(UserDefaults(suiteName: staleSuiteName))
        defer { staleSuite.removePersistentDomain(forName: staleSuiteName) }
        staleSuite.set([ToolboxToolID.zipTool.rawValue], forKey: ArchiveConvertStore.favoritesDefaultsKey)
        let reloadedWithLegacy = PluginSettingsStore(mode: .persistent(directoryURL: tempDir), legacyDefaults: staleSuite)
        let emptyAfterClear = ArchiveConvertStore(
            repository: repo,
            taskEngine: engine,
            persistsFavorites: true,
            pluginSettingsStore: reloadedWithLegacy
        )
        XCTAssertTrue(emptyAfterClear.favoriteTools.isEmpty)

        // Deleting the persisted plugin JSON file and reloading with original `suite` must NOT resurrect legacy favorites
        let pluginJSONURL = try XCTUnwrap(pluginStore.fileURL(for: ArchiveConvertStore.favoritesPluginID))
        try FileManager.default.removeItem(at: pluginJSONURL)
        let reloadedAfterDelete = PluginSettingsStore(mode: .persistent(directoryURL: tempDir), legacyDefaults: suite)
        let emptyAfterJSONDelete = ArchiveConvertStore(
            repository: repo,
            taskEngine: engine,
            persistsFavorites: true,
            pluginSettingsStore: reloadedAfterDelete
        )
        XCTAssertTrue(emptyAfterJSONDelete.favoriteTools.isEmpty)

        // Adding a new favorite persists in PluginSettingsStore and wires through ApplicationController injection
        emptyAfterClear.toggleFavorite(.jwtInspector)
        XCTAssertEqual(emptyAfterClear.favoriteTools, [.jwtInspector])

        let isolatedReloaded = PluginSettingsStore(mode: .persistent(directoryURL: tempDir))
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(pluginSettingsStore: isolatedReloaded)
        )
        XCTAssertEqual(controller.archiveConvertStore.favoriteTools, [.jwtInspector])

        await controller.cleanUpAsync()
        await repo.close()

        let standardAfter = UserDefaults.standard.stringArray(forKey: ArchiveConvertStore.favoritesDefaultsKey)
        XCTAssertEqual(standardBefore, standardAfter, "Tests must never mutate UserDefaults.standard")
    }

    func testLegacyMigrationFailurePreservesDefaultsAndRecordsSettingsDiagnostics() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-s3rework-migration-diag-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let eventBox = DiagnosticEventBox()
        let token = WeaveBoundaryDiagnostics.addObserver { event in
            eventBox.append(event)
        }
        defer { token.cancel() }

        let suiteName = "com.willxue.pw.weavepivot.test.migfail.\(UUID().uuidString)"
        let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }

        suite.set(true, forKey: SettingsStore.legacyDeveloperModeDefaultsKey)
        suite.set([ToolboxToolID.zipTool.rawValue], forKey: ArchiveConvertStore.favoritesDefaultsKey)

        // Symlinked directory allows initial ENOENT read but causes O_NOFOLLOW write failure during migration.
        let realEmptyDir = tempDir.appendingPathComponent("real-empty", isDirectory: true)
        try FileManager.default.createDirectory(at: realEmptyDir, withIntermediateDirectories: true)
        let symlinkDir = tempDir.appendingPathComponent("symlink-dir", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: symlinkDir, withDestinationURL: realEmptyDir)

        let blockedSettingsURL = symlinkDir.appendingPathComponent("settings.json")
        let settingsStore = SettingsStore(mode: .persistent(fileURL: blockedSettingsURL), legacyDefaults: suite)
        XCTAssertTrue(settingsStore.current.developerModeEnabled)
        XCTAssertEqual(
            suite.object(forKey: SettingsStore.legacyDeveloperModeDefaultsKey) as? Bool,
            true,
            "Failed migration write must preserve legacy developer mode key"
        )

        let blockedPluginStore = PluginSettingsStore(mode: .persistent(directoryURL: symlinkDir), legacyDefaults: suite)
        let migratedList = blockedPluginStore.stringList(
            forKey: ArchiveConvertStore.favoritesSettingKey,
            pluginID: ArchiveConvertStore.favoritesPluginID,
            legacyDefaultsKey: ArchiveConvertStore.favoritesDefaultsKey
        )
        XCTAssertEqual(migratedList, [ToolboxToolID.zipTool.rawValue])
        XCTAssertEqual(
            suite.stringArray(forKey: ArchiveConvertStore.favoritesDefaultsKey),
            [ToolboxToolID.zipTool.rawValue],
            "Failed plugin migration write must preserve legacy favorites key"
        )

        // Normal missing plugin settings file must suppress ENOENT diagnostics, whereas corrupt JSON must record.
        let cleanPluginDir = tempDir.appendingPathComponent("clean-plugins", isDirectory: true)
        try FileManager.default.createDirectory(at: cleanPluginDir, withIntermediateDirectories: true)
        let cleanPluginStore = PluginSettingsStore(mode: .persistent(directoryURL: cleanPluginDir))
        XCTAssertTrue(cleanPluginStore.record(for: "com.example.missing").values.isEmpty)

        let corruptPluginURL = try XCTUnwrap(cleanPluginStore.fileURL(for: "com.example.corrupt"))
        try Data("{corrupt-plugin-json".utf8).write(to: corruptPluginURL)
        XCTAssertTrue(cleanPluginStore.record(for: "com.example.corrupt").values.isEmpty)

        let recordedOps = eventBox.snapshot().filter { $0.domain == .settings }.map(\.operation)
        XCTAssertTrue(recordedOps.contains("settings.persistLegacyDeveloperModeMigration"))
        XCTAssertTrue(recordedOps.contains("pluginSettings.migrateLegacyStringList"))
        XCTAssertTrue(recordedOps.contains("pluginSettings.decodeRecord"))
        XCTAssertFalse(recordedOps.contains("pluginSettings.readRecord"))
    }

    func testSystemDarkModeDetectionSupportsIsolatedDefaults() throws {
        let suiteName = "com.willxue.pw.weavepivot.test.theme.\(UUID().uuidString)"
        let suite = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { suite.removePersistentDomain(forName: suiteName) }

        suite.set("Dark", forKey: "AppleInterfaceStyle")
        XCTAssertTrue(ShellAppearanceState.detectSystemDarkMode(defaults: suite))
        XCTAssertTrue(ApplicationController.detectSystemDarkMode(defaults: suite))

        suite.set("Light", forKey: "AppleInterfaceStyle")
        XCTAssertFalse(ShellAppearanceState.detectSystemDarkMode(defaults: suite))
        XCTAssertFalse(ApplicationController.detectSystemDarkMode(defaults: suite))
    }

    func testHubTabSelectionFromAppearanceStatePersistsToInjectedSettingsStore() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-s3w1b-hubtab-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsURL = tempDir.appendingPathComponent("settings.json")
        let injectedStore = SettingsStore(mode: .persistent(fileURL: settingsURL))
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(settingsStore: injectedStore)
        )

        controller.appearanceState.selectedHubTab = .clipboard
        XCTAssertEqual(controller.selectedHubTab, .clipboard)
        XCTAssertEqual(injectedStore.current.lastActiveHubTabRawValue, "clipboard")

        // Selecting `.settings` must keep the previous primary tab persisted
        controller.appearanceState.selectedHubTab = .settings
        XCTAssertEqual(injectedStore.current.lastActiveHubTabRawValue, "clipboard")

        await controller.cleanUpAsync()
    }

    func testShellHubRoutingDynamicTabClearingSettingsTargetAndRelabel() async throws {
        let controller = ApplicationController(automated: true)
        controller.windows.contentViewControllerFactory = { _ in NSViewController() }
        defer { controller.windows.shutDown() }

        // 1. Navigating to any built-in Hub tab must clear an active dynamic plugin tab.
        controller.selectedDynamicPluginTabID = "com.example.weather"
        controller.openDeskTab(nil)
        XCTAssertNil(controller.selectedDynamicPluginTabID)
        XCTAssertEqual(controller.selectedHubTab, .desk)

        controller.selectedDynamicPluginTabID = "com.example.weather"
        controller.openFlowTab(nil)
        XCTAssertNil(controller.selectedDynamicPluginTabID)
        XCTAssertEqual(controller.selectedHubTab, .flow)

        controller.selectedDynamicPluginTabID = "com.example.weather"
        controller.openClipboardHistory(nil)
        XCTAssertNil(controller.selectedDynamicPluginTabID)
        XCTAssertEqual(controller.selectedHubTab, .clipboard)

        controller.selectedDynamicPluginTabID = "com.example.weather"
        controller.openCapturesTab(nil)
        XCTAssertNil(controller.selectedDynamicPluginTabID)
        XCTAssertEqual(controller.selectedHubTab, .captures)

        controller.selectedDynamicPluginTabID = "com.example.weather"
        controller.openToolboxTab(nil)
        XCTAssertNil(controller.selectedDynamicPluginTabID)
        XCTAssertEqual(controller.selectedHubTab, .toolbox)

        controller.selectedDynamicPluginTabID = "com.example.weather"
        controller.openCaptureForLiveEditing(UUID())
        XCTAssertNil(controller.selectedDynamicPluginTabID)
        XCTAssertEqual(controller.selectedHubTab, .captures)

        // 2. Settings destination target disambiguation prevents background standalone window from stealing Hub jumps.
        controller.openShortcutSettings()
        XCTAssertEqual(controller.appearanceState.requestedSettingsTarget, .hub)
        XCTAssertEqual(controller.requestedSettingsDestination, .shortcuts)
        XCTAssertTrue(
            SettingsDestinationTarget.hub.shouldConsume(
                standaloneWindow: false,
                standaloneVisible: true,
                hubSelectedTab: .settings
            )
        )
        XCTAssertFalse(
            SettingsDestinationTarget.hub.shouldConsume(
                standaloneWindow: true,
                standaloneVisible: true,
                hubSelectedTab: .settings
            )
        )

        controller.openShortcutsSettings(nil)
        XCTAssertEqual(controller.appearanceState.requestedSettingsTarget, .standalone)
        XCTAssertTrue(
            SettingsDestinationTarget.standalone.shouldConsume(
                standaloneWindow: true,
                standaloneVisible: true,
                hubSelectedTab: .settings
            )
        )
        XCTAssertFalse(
            SettingsDestinationTarget.standalone.shouldConsume(
                standaloneWindow: false,
                standaloneVisible: true,
                hubSelectedTab: .settings
            )
        )

        // 3. Standalone Settings & Hub windows expose system-native traffic lights with unified transparent titlebar.
        controller.apply(.chooseLanguage(.zhHans))
        controller.windows.showHub(activate: false)
        controller.windows.showSettings(activate: false)
        let hubWindow = try XCTUnwrap(controller.windows.hub)
        let settingsWindow = try XCTUnwrap(controller.windows.settings)
        let expectedTitle = controller.text("settings.title").replacingOccurrences(of: "…", with: "")
        XCTAssertFalse(settingsWindow.title.contains("…"))
        XCTAssertEqual(settingsWindow.title, expectedTitle)
        XCTAssertEqual(settingsWindow.accessibilityLabel(), expectedTitle)
        for window in [hubWindow, settingsWindow] {
            XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
            XCTAssertTrue(window.titlebarAppearsTransparent)
            XCTAssertEqual(window.titleVisibility, .hidden)
            XCTAssertNotNil(window.toolbar)
            XCTAssertEqual(window.toolbar?.items.count, 0)
            XCTAssertEqual(window.toolbarStyle, .unified)
            XCTAssertEqual(window.titlebarSeparatorStyle, .none)
            for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                let button = try XCTUnwrap(window.standardWindowButton(type))
                XCTAssertFalse(button.isHidden)
                XCTAssertEqual(button.alphaValue, 1.0, accuracy: 0.001)
                XCTAssertTrue(button.isAccessibilityElement())
            }
        }

        // 4. Updated shell bilingual copy keys resolve cleanly in the source xcstrings catalogs.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        func catalogValue(catalog: String, key: String, locale: String) throws -> String {
            let url = repoRoot.appendingPathComponent("WeavePivot/Resources/\(catalog)")
            let raw = try Data(contentsOf: url)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [String: Any])
            let strings = try XCTUnwrap(json["strings"] as? [String: Any])
            let entry = try XCTUnwrap(strings[key] as? [String: Any])
            let locs = try XCTUnwrap(entry["localizations"] as? [String: Any])
            let loc = try XCTUnwrap(locs[locale] as? [String: Any])
            let unit = try XCTUnwrap(loc["stringUnit"] as? [String: Any])
            return try XCTUnwrap(unit["value"] as? String)
        }
        XCTAssertEqual(try catalogValue(catalog: "Localizable.xcstrings", key: "nav.appearance.themeMode", locale: "zh-Hans"), "主题模式")
        XCTAssertEqual(try catalogValue(catalog: "Localizable.xcstrings", key: "nav.appearance.themeMode", locale: "en"), "Appearance")
        XCTAssertEqual(try catalogValue(catalog: "Localizable.xcstrings", key: "nav.plugin.openSettings", locale: "zh-Hans"), "插件设置")
        XCTAssertEqual(try catalogValue(catalog: "Localizable.xcstrings", key: "nav.plugin.openSettings", locale: "en"), "Plugin Settings")
        XCTAssertEqual(try catalogValue(catalog: "Localizable.xcstrings", key: "safemode.banner.notice", locale: "zh-Hans"), "安全模式已开启：仅保留核心功能，其他插件已暂停。")
        XCTAssertEqual(try catalogValue(catalog: "Plugins.xcstrings", key: "capture.search.placeholder", locale: "zh-Hans"), "搜索截图文字、应用或二维码…")
        XCTAssertEqual(try catalogValue(catalog: "Plugins.xcstrings", key: "clipboard.search.placeholder", locale: "en"), "Search clipboard history…")
        XCTAssertEqual(try catalogValue(catalog: "Toolbox.xcstrings", key: "toolbox.search.placeholder", locale: "zh-Hans"), "搜索工具或格式…")

        await controller.cleanUpAsync()
    }
}
