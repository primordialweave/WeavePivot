import Foundation
import Observation
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem

@MainActor
final class Stage3StateAndDefaultsTests: XCTestCase {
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

        // Reload while legacy suite STILL holds `true`: explicit JSON `false` must win
        let reloadedStore = SettingsStore(mode: .persistent(fileURL: settingsURL), legacyDefaults: suite)
        XCTAssertFalse(reloadedStore.current.developerModeEnabled)

        // Upgrading a pre-Wave-1B settings.json lacking `developerModeEnabled` migrates legacy `true` while keeping other fields
        let legacyJSON = #"{"languageRawValue":"en"}"#
        let upgradeURL = tempDir.appendingPathComponent("legacy-settings.json")
        try Data(legacyJSON.utf8).write(to: upgradeURL)
        let upgradedStore = SettingsStore(mode: .persistent(fileURL: upgradeURL), legacyDefaults: suite)
        XCTAssertEqual(upgradedStore.current.language, .en)
        XCTAssertTrue(upgradedStore.current.developerModeEnabled)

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

        // Removing all favorites persists explicit `[]` and must NOT resurrect legacy UserDefaults on next reload
        store.toggleFavorite(.zipTool)
        store.toggleFavorite(.qrBarcode)
        XCTAssertTrue(store.favoriteTools.isEmpty)

        let reloadedWithLegacy = PluginSettingsStore(mode: .persistent(directoryURL: tempDir), legacyDefaults: suite)
        let emptyAfterClear = ArchiveConvertStore(
            repository: repo,
            taskEngine: engine,
            persistsFavorites: true,
            pluginSettingsStore: reloadedWithLegacy
        )
        XCTAssertTrue(emptyAfterClear.favoriteTools.isEmpty)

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
}
