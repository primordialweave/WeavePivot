@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem

import Carbon.HIToolbox
import Foundation
import XCTest
@testable import WeaveCapturePlugin

@MainActor
private final class MockShortcutRegistrar: GlobalShortcutRegistrar {
    var rejected: [KeyCombination: Int32] = [:]
    private(set) var active: [GlobalShortcutRegistrationToken: (KeyCombination, @MainActor () -> Void)] = [:]
    private var nextToken: UInt32 = 1

    func register(
        combination: KeyCombination,
        handler: @escaping @MainActor () -> Void
    ) -> GlobalShortcutRegistrationResult {
        if let code = rejected[combination] {
            return .failed(osStatus: code)
        }
        let token = GlobalShortcutRegistrationToken(id: nextToken)
        nextToken += 1
        active[token] = (combination, handler)
        return .registered(token)
    }

    func unregister(token: GlobalShortcutRegistrationToken) {
        active.removeValue(forKey: token)
    }

    func unregisterAll() {
        active.removeAll()
    }

    func fire(_ combination: KeyCombination) {
        active.values.first(where: { $0.0 == combination })?.1()
    }
}

private final class DynamicDemoPlugin: @unchecked Sendable, WeavePlugin, ShortcutContributing, SettingsContributing {
    let manifest: PluginManifest
    let shortcutDescriptors: [PluginShortcutDescriptor]
    let settingsDescriptor: PluginSettingsDescriptor
    private(set) var isActivated = false

    init(
        id: String = "com.example.demo",
        tier: PluginTier = .extensionKit,
        requiredCapabilities: Set<PluginCapability> = [.localProcessStatus],
        optionalCapabilities: Set<PluginCapability> = [.localVision],
        defaultCombo: KeyCombination? = nil
    ) {
        self.manifest = PluginManifest(
            id: id,
            displayNameKey: "demo.title",
            summaryKey: "demo.summary",
            iconName: "plugins",
            author: "Example Author",
            category: .developer,
            license: "MIT",
            version: "1.2.0",
            minKernelVersion: "0.1.0",
            minMacOSVersion: "26.0.0",
            tier: tier,
            trustLevel: .localDeveloper,
            requiredCapabilities: requiredCapabilities,
            optionalCapabilities: optionalCapabilities,
            activationEvents: [.onCommand("\(id).run")],
            canDisable: true
        )
        self.shortcutDescriptors = [
            PluginShortcutDescriptor(
                id: "\(id).run",
                ownerPluginID: id,
                titleKey: "demo.shortcut.run",
                scope: .global,
                defaultCombination: defaultCombo
            )
        ]
        self.settingsDescriptor = PluginSettingsDescriptor(
            pluginID: id,
            titleKey: "demo.title",
            iconName: "plugins",
            order: 90,
            presentation: .declarative(
                PluginSettingsSchema(
                    schemaVersion: 1,
                    sections: [
                        PluginSettingSection(
                            id: "demo.general",
                            titleKey: "demo.section",
                            fields: [
                                PluginSettingField(
                                    id: "demoEnabled",
                                    titleKey: "demo.field.enabled",
                                    control: .toggle(defaultValue: true)
                                )
                            ]
                        )
                    ]
                )
            )
        )
    }

    func activate(context: PluginContext) async throws {
        isActivated = true
    }

    func deactivate() async {
        isActivated = false
    }
}

final class PluginContractsAndSettingsTests: XCTestCase {
    func testManifestV2BackwardCompatibleDecodingAndValidation() throws {
        // V1 manifest JSON without V2 fields must still decode cleanly with safe defaults.
        let v1JSON = """
        {
          "id": "com.community.quicknote",
          "displayNameKey": "plugin.quicknote.title",
          "version": "1.0.0",
          "minKernelVersion": "0.1.0",
          "tier": "jscScript",
          "requiredCapabilities": ["localProcessStatus"],
          "canDisable": true
        }
        """
        let decoded = try JSONDecoder().decode(PluginManifest.self, from: Data(v1JSON.utf8))
        XCTAssertTrue(decoded.validate().isEmpty)
        XCTAssertEqual(decoded.trustLevel, .localDeveloper)
        XCTAssertEqual(decoded.minMacOSVersion, "26.0.0")
        XCTAssertTrue(decoded.optionalCapabilities.isEmpty)
        XCTAssertEqual(decoded.activationEvents, [.onLaunch])

        // Capability-to-OS-permission mapping covers all 6 TCC categories cleanly.
        XCTAssertEqual(PluginCapability.pasteboardObserve.requiredOSPermission, .pasteboardRead)
        XCTAssertEqual(PluginCapability.accessibilityEventPost.requiredOSPermission, .accessibility)
        XCTAssertEqual(PluginCapability.screenCapture.requiredOSPermission, .screenRecording)
        XCTAssertEqual(PluginCapability.externalFileBookmark.requiredOSPermission, .folderBookmark)
        XCTAssertEqual(PluginCapability.calendarRead.requiredOSPermission, .calendars)
        XCTAssertEqual(PluginCapability.mediaAutomation.requiredOSPermission, .automation)
        XCTAssertNil(PluginCapability.localVision.requiredOSPermission)
    }

    func testLocalPluginPackageValidatorAcceptsValidBundleAndRejectsUnsafeBundles() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-pkg-validator-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let kernelVersion = SemanticVersion(major: 0, minor: 1, patch: 0)
        let allowed = CapabilityPolicy.default.allowedByTier

        // 1. Valid `.weaveplugin` JSC script bundle
        let validBundle = tempRoot.appendingPathComponent("hello.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: validBundle, withIntermediateDirectories: true)
        let validManifest = PluginManifest(
            id: "com.dev.hello",
            displayNameKey: "hello.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus],
            canDisable: true
        )
        try JSONEncoder().encode(validManifest).write(to: validBundle.appendingPathComponent("manifest.json"))
        try "export default {};".data(using: .utf8)!.write(to: validBundle.appendingPathComponent("index.js"))

        let validReport = PluginPackageValidator.validate(
            bundleURL: validBundle,
            currentKernelVersion: kernelVersion,
            allowedCapabilitiesByTier: allowed
        )
        XCTAssertTrue(validReport.isValid, "Expected valid JSC bundle to pass: \(validReport.issues)")

        // 2. Disallowed capability + missing entry point + reserved builtInCore tier
        let badBundle = tempRoot.appendingPathComponent("bad.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: badBundle, withIntermediateDirectories: true)
        let badManifest = PluginManifest(
            id: "com.dev.bad",
            displayNameKey: "bad.title",
            version: "1.0.0",
            minKernelVersion: "0.2.0",
            tier: .jscScript,
            requiredCapabilities: [.screenCapture],
            canDisable: true
        )
        try JSONEncoder().encode(badManifest).write(to: badBundle.appendingPathComponent("manifest.json"))

        let badReport = PluginPackageValidator.validate(
            bundleURL: badBundle,
            currentKernelVersion: kernelVersion,
            allowedCapabilitiesByTier: allowed
        )
        XCTAssertFalse(badReport.isValid)
        XCTAssertTrue(badReport.issues.contains(.disallowedCapabilities([.screenCapture])))
        XCTAssertTrue(badReport.issues.contains(.missingEntryPoint("index.js")))
        XCTAssertTrue(badReport.issues.contains(.incompatibleKernelVersion(
            required: SemanticVersion(major: 0, minor: 2, patch: 0),
            current: kernelVersion
        )))

        // 3. Reject symlink bundle
        let symlinkBundle = tempRoot.appendingPathComponent("link.weaveplugin")
        try FileManager.default.createSymbolicLink(at: symlinkBundle, withDestinationURL: validBundle)
        let symlinkReport = PluginPackageValidator.validate(
            bundleURL: symlinkBundle,
            currentKernelVersion: kernelVersion,
            allowedCapabilitiesByTier: allowed
        )
        XCTAssertFalse(symlinkReport.isValid)
        XCTAssertEqual(symlinkReport.issues, [.symlinkRejected("link.weaveplugin")])
    }

    @MainActor
    func testDynamicPluginShortcutsConflictDetectionAndReleaseOnDisable() {
        let registrar = MockShortcutRegistrar()
        let manager = GlobalShortcutManager(registrar: registrar)
        manager.applyDefaults()

        var firedDynamicIDs: [String] = []
        let collidingWithHub = GlobalShortcutAction.openHub.defaultCombination
        let pluginDesc = PluginShortcutDescriptor(
            id: "com.example.demo.run",
            ownerPluginID: "com.example.demo",
            titleKey: "demo.run",
            scope: .global,
            defaultCombination: collidingWithHub
        )

        // Third-party default colliding with existing binding must NOT hijack `.openHub`.
        manager.registerPluginShortcuts([pluginDesc], persistedBindings: [:], allowDefaults: true) { id in
            firedDynamicIDs.append(id)
        }
        XCTAssertEqual(manager.status(for: .openHub), .registered(collidingWithHub))
        XCTAssertEqual(manager.status(forActionID: pluginDesc.id), .unassigned)

        // Binding a clean combination registers and triggers properly.
        let customCombo = KeyCombination(keyCode: KeyCode.ansiK, modifiers: [.control, .option])
        XCTAssertEqual(manager.bindDynamic(customCombo, to: pluginDesc.id), .registered(customCombo))
        registrar.fire(customCombo)
        XCTAssertEqual(firedDynamicIDs, [pluginDesc.id])

        // Built-in action cannot collide with an active dynamic plugin shortcut.
        XCTAssertEqual(
            manager.bind(customCombo, to: .captureRegion),
            .conflicted(combination: customCombo, conflict: .duplicateWithinPluginAction(conflictingActionID: pluginDesc.id))
        )

        // Disabling plugin owner immediately unregisters its hotkey (0% overhead) and frees the key combo.
        manager.unregisterPluginShortcuts(ownerID: "com.example.demo")
        XCTAssertEqual(manager.status(forActionID: pluginDesc.id), .unassigned)
        registrar.fire(customCombo)
        XCTAssertEqual(firedDynamicIDs.count, 1)
        XCTAssertEqual(manager.bind(customCombo, to: .captureRegion), .registered(customCombo))

        // Disabling builtin.capture releases captureRegion immediately.
        manager.unregisterPluginShortcuts(ownerID: CapturePlugin.pluginID)
        XCTAssertEqual(manager.status(for: .captureRegion), .unassigned)
        XCTAssertFalse(manager.activeDescriptors().contains { $0.ownerPluginID == CapturePlugin.pluginID })
    }

    func testPersistedPreferencesMigratesLegacyCustomShortcutsToNamespacedBindings() throws {
        let legacyCombo = KeyCombination(keyCode: KeyCode.ansi7, modifiers: [.shift, .command])
        let legacyJSON = """
        {
          "languageRawValue": "zh-Hans",
          "customShortcuts": ["captureRegion", {"keyCode": \(legacyCombo.keyCode), "modifiers": \(legacyCombo.modifiers.rawValue)}]
        }
        """
        let decoded = try JSONDecoder().decode(PersistedPreferences.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.customShortcuts[.captureRegion], legacyCombo)
        XCTAssertEqual(decoded.shortcutBindings[GlobalShortcutAction.captureRegion.namespacedID], legacyCombo)
        XCTAssertTrue(decoded.pinnedMenuBarPluginIDs.isEmpty)
    }

    func testMenuBarPluginPinsRoundTripWithoutOverwritingOtherPreferences() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-menu-bar-pins-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("settings.json")
        let mode = SettingsStore.Mode.persistent(fileURL: fileURL)
        let store = SettingsStore(mode: mode)

        try store.setMenuBarPluginPinned(true, pluginID: "builtin.flow")
        try store.update { $0.disabledPluginIDs = ["com.example.utility"] }
        try store.setMenuBarPluginPinned(true, pluginID: "com.example.helper")
        try store.setMenuBarPluginPinned(true, pluginID: "com.example.helper")

        let restored = SettingsStore(mode: mode)
        XCTAssertEqual(restored.current.pinnedMenuBarPluginIDs, ["builtin.flow", "com.example.helper"])
        XCTAssertEqual(restored.current.disabledPluginIDs, ["com.example.utility"])

        try restored.setMenuBarPluginPinned(false, pluginID: "builtin.flow")
        XCTAssertEqual(SettingsStore(mode: mode).current.pinnedMenuBarPluginIDs, ["com.example.helper"])
    }

    func testMenuBarPluginPinWriteFailurePreservesLastSavedChoice() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-menu-bar-pin-failure-\(UUID().uuidString)", isDirectory: true)
        let files = FileManager.default
        defer { try? files.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("settings.json")
        let backupURL = directory.appendingPathComponent("saved-settings.json")
        let mode = SettingsStore.Mode.persistent(fileURL: fileURL)
        let store = SettingsStore(mode: mode)
        try store.setMenuBarPluginPinned(true, pluginID: "builtin.flow")

        try files.moveItem(at: fileURL, to: backupURL)
        try files.createDirectory(at: fileURL, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.setMenuBarPluginPinned(true, pluginID: "com.example.utility"))
        XCTAssertThrowsError(try store.setMenuBarPluginPinned(false, pluginID: "builtin.flow"))
        XCTAssertEqual(store.current.pinnedMenuBarPluginIDs, ["builtin.flow"])

        try files.removeItem(at: fileURL)
        try files.moveItem(at: backupURL, to: fileURL)
        XCTAssertEqual(SettingsStore(mode: mode).current, store.current)
        try store.setMenuBarPluginPinned(false, pluginID: "builtin.flow")
        XCTAssertTrue(SettingsStore(mode: mode).current.pinnedMenuBarPluginIDs.isEmpty)
    }

    func testPluginSettingsStorePersistsWith0600PermissionsAndCleansUpOnUninstall() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-plugin-prefs-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = PluginSettingsStore(mode: .persistent(directoryURL: dir))
        try store.setValue(.bool(true), forKey: "autoTag", pluginID: "com.example.demo", schemaVersion: 2)
        try store.setValue(.string("compact"), forKey: "density", pluginID: "com.example.demo", schemaVersion: 2)

        let fileURL = try XCTUnwrap(store.fileURL(for: "com.example.demo"))
        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        XCTAssertEqual(perms & 0o777, 0o600)

        let reloaded = PluginSettingsStore(mode: .persistent(directoryURL: dir))
        XCTAssertEqual(reloaded.value(forKey: "autoTag", pluginID: "com.example.demo"), .bool(true))
        XCTAssertEqual(reloaded.value(forKey: "density", pluginID: "com.example.demo"), .string("compact"))
        XCTAssertEqual(reloaded.record(for: "com.example.demo").schemaVersion, 2)

        try reloaded.removeAll(for: "com.example.demo")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertNil(reloaded.value(forKey: "autoTag", pluginID: "com.example.demo"))
    }

    func testConcurrentPluginSettingWritesPreserveEveryKey() throws {
        final class ErrorBox: @unchecked Sendable {
            private let lock = NSLock()
            private var storedError: Error?

            func record(_ error: Error) {
                lock.withLock { storedError = error }
            }

            var error: Error? { lock.withLock { storedError } }
        }

        let store = PluginSettingsStore(mode: .ephemeral)
        let pluginID = "com.example.concurrent"
        let writeCount = 256
        let errorBox = ErrorBox()

        DispatchQueue.concurrentPerform(iterations: writeCount) { index in
            do {
                try store.setValue(.string("value-\(index)"), forKey: "key-\(index)", pluginID: pluginID)
            } catch {
                errorBox.record(error)
            }
        }

        if let error = errorBox.error {
            throw error
        }
        XCTAssertEqual(store.record(for: pluginID).values.count, writeCount)
    }

    func testSettingsPermissionFooterUsesOnlyDeclaredSystemPermissions() {
        let capture = DynamicDemoPlugin(
            requiredCapabilities: [.screenCapture, .assetStoreReadWrite],
            optionalCapabilities: [.screenCapture, .externalFileBookmark, .accessibilityEventPost]
        )
        let utility = DynamicDemoPlugin(
            requiredCapabilities: [.localVision],
            optionalCapabilities: [.pasteboardWrite]
        )

        let permissions = capture.manifest.systemPermissionRequirements
        XCTAssertEqual(permissions.map(\.permission), [.screenRecording, .accessibility, .folderBookmark])
        XCTAssertEqual(permissions.map(\.isOptional), [false, true, true])
        XCTAssertTrue(utility.manifest.systemPermissionRequirements.isEmpty)
    }

    func testPluginRegistryTracksSettingsShortcutsAndOSPermissionAuditAcrossToggle() async throws {
        let registry = PluginRegistry(kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0))
        let demo = DynamicDemoPlugin(
            id: "com.example.ext",
            tier: .extensionKit,
            requiredCapabilities: [.localProcessStatus],
            optionalCapabilities: [.localVision, .screenCapture] // screenCapture disallowed for extensionKit -> filtered from optional
        )
        let captureStub = DynamicDemoPlugin(
            id: "builtin.mockCapture",
            tier: .builtInCore,
            requiredCapabilities: [.screenCapture],
            optionalCapabilities: [.externalFileBookmark]
        )

        try await registry.register(demo)
        try await registry.register(captureStub)
        _ = await registry.activateAllEnabled()

        let rawDemoSnap = await registry.snapshot(id: "com.example.ext")
        let demoSnap = try XCTUnwrap(rawDemoSnap)
        XCTAssertEqual(demoSnap.state, .active)
        XCTAssertEqual(demoSnap.grantedCapabilities, [.localProcessStatus])
        XCTAssertEqual(demoSnap.optionalGrantedCapabilities, [.localVision])
        XCTAssertTrue(demoSnap.contributionPoints.contains(.shortcuts))
        XCTAssertTrue(demoSnap.contributionPoints.contains(.settings))

        let auditBefore = await registry.permissionAuditEntries()
        XCTAssertTrue(auditBefore.contains { $0.permission == .screenRecording })
        XCTAssertTrue(auditBefore.contains { $0.permission == .folderBookmark })
        let settingsBefore = await registry.activeSettingsDescriptors()
        XCTAssertEqual(settingsBefore.count, 2)

        try await registry.setEnabled(false, id: "builtin.mockCapture")
        let auditAfter = await registry.permissionAuditEntries()
        XCTAssertFalse(auditAfter.contains { $0.permission == .screenRecording })
        let settingsAfter = await registry.activeSettingsDescriptors()
        XCTAssertEqual(settingsAfter.map(\.pluginID), ["com.example.ext"])
    }

    @MainActor
    func testAppearancePreferencesCodableRoundTripLegacyMigrationAndRuntimeSync() throws {
        defer {
            JadeAppearanceRuntime.shared.sync(preferences: .defaults, systemIsDark: false)
        }

        let custom = AppearancePreferences(
            themeMode: .obsidianDark,
            backdropStyle: .silkVeil,
            surfaceTranslucency: .solid,
            density: .compact,
            cornerSoftness: .crisp,
            showsFiligree: false,
            sidebarStyle: .compactIcons,
            motionRhythm: .snappy,
            fontStyle: .serif,
            fontScale: .large,
            codeFontScale: .small,
            appIconStyle: .ivory,
            menuBarIconStyle: .celadonTinted,
            menuBarShowsStatusDot: false,
            weftLayoutStyle: .flat,
            weftCardStyle: .classic,
            detachedCapsulePosition: .trailing
        )

        var settings = UserSettings.defaults
        settings.appearance = custom
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(UserSettings.self, from: encoded)
        XCTAssertEqual(decoded.appearance, custom)

        // Legacy UserSettings JSON without an `appearance` key must decode cleanly to `.defaults`.
        let legacyJSON = """
        {
          "clipboardRetentionDays": 30,
          "clipboardMaxItems": 500,
          "clipboardPersistenceEnabled": true
        }
        """.data(using: .utf8)!
        let migrated = try JSONDecoder().decode(UserSettings.self, from: legacyJSON)
        XCTAssertEqual(migrated.appearance, .defaults)

        // Legacy WindowBackdropStyle raw values ("bamboo", "celadonGlaze") must decode cleanly to replacements.
        let legacyBamboo = try JSONDecoder().decode(WindowBackdropStyle.self, from: Data(#""bamboo""#.utf8))
        let legacyGlaze = try JSONDecoder().decode(WindowBackdropStyle.self, from: Data(#""celadonGlaze""#.utf8))
        XCTAssertEqual(legacyBamboo, .silkVeil)
        XCTAssertEqual(legacyGlaze, .jadeRipples)

        // Theme resolution contract (青玉浅色 / 玄墨深色 / 跟随系统).
        XCTAssertEqual(AppearanceThemeMode.celadonLight.resolvedColorScheme(systemScheme: .dark), .light)
        XCTAssertEqual(AppearanceThemeMode.obsidianDark.resolvedColorScheme(systemScheme: .light), .dark)
        XCTAssertEqual(AppearanceThemeMode.system.resolvedColorScheme(systemScheme: .dark), .dark)
        XCTAssertEqual(AppearanceThemeMode.system.resolvedColorScheme(systemScheme: .light), .light)

        // End-to-end runtime sync across JadeAppearanceRuntime, WeaveWeftHost, and IslandStageHost.
        JadeAppearanceRuntime.shared.sync(preferences: custom, systemIsDark: false)
        XCTAssertEqual(JadeAppearanceRuntime.shared.preferences, custom)
        XCTAssertEqual(JadeAppearanceRuntime.shared.resolvedColorScheme, .dark)
        XCTAssertEqual(JadeTypography.currentUIScale, InterfaceFontScale.large.multiplier, accuracy: 0.001)
        XCTAssertEqual(JadeTypography.currentCodeScale, CodeFontScale.small.multiplier, accuracy: 0.001)
        XCTAssertEqual(JadeMotion.currentRhythm, .snappy)
        XCTAssertNil(JadeMotion.resolve(JadeMotion.interactive, reduceMotion: true))

        let weftHost = WeaveWeftHost(localize: { $0 })
        weftHost.applySettings(settings)
        weftHost.setAppearance(custom, colorScheme: .dark)
        XCTAssertEqual(weftHost.layoutStyle, .flat)
        XCTAssertEqual(weftHost.cardStyle, .classic)
        XCTAssertEqual(weftHost.resolvedColorScheme, .dark)

        // Reset back to defaults cleanly restores all runtime state.
        JadeAppearanceRuntime.shared.sync(preferences: .defaults, systemIsDark: false)
        weftHost.setAppearance(.defaults, colorScheme: .light)
        XCTAssertEqual(JadeAppearanceRuntime.shared.resolvedColorScheme, .light)
        XCTAssertEqual(JadeTypography.currentUIScale, 1.0, accuracy: 0.001)
        XCTAssertEqual(JadeMotion.currentRhythm, .spring)
        XCTAssertEqual(weftHost.layoutStyle, .catenary)
        XCTAssertEqual(weftHost.cardStyle, .artifact)
    }
}
