import AppKit
import Darwin
import QuickLookUI
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveArchiveConvertPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin

@MainActor


extension JadeDesignSystemAndIconsTests {
    func testPrivacyPermissionsSettingsAccessibilityRequirementEmptyStateMistBadgeAndRender() throws {
        // 1. Required requester vs optional auto-paste Accessibility status logic
        let optionalClipboard = PluginPermissionRequester(
            pluginID: BuiltInPluginID.clipboard,
            displayNameKey: "plugin.clipboard.name",
            capability: .accessibilityEventPost,
            isOptional: true,
            isPluginActive: true
        )
        let requiredMenuBar = PluginPermissionRequester(
            pluginID: BuiltInPluginID.menuBar,
            displayNameKey: "plugin.menubar.name",
            capability: .accessibilityEventPost,
            isOptional: false,
            isPluginActive: true
        )
        XCTAssertFalse(
            PrivacyPermissionsSettingsView.isAccessibilityRequired(
                requesters: [optionalClipboard],
                autoPasteEnabled: false
            )
        )
        XCTAssertTrue(
            PrivacyPermissionsSettingsView.isAccessibilityRequired(
                requesters: [optionalClipboard],
                autoPasteEnabled: true
            )
        )
        XCTAssertTrue(
            PrivacyPermissionsSettingsView.isAccessibilityRequired(
                requesters: [optionalClipboard, requiredMenuBar],
                autoPasteEnabled: false
            )
        )

        // 2. Mist shortcut badge helper hides badge when shortcut is cleared
        let mistDefault = GlobalShortcutAction.toggleMist.defaultCombination
        let activeStatuses: [GlobalShortcutAction: ShortcutBindingStatus] = [
            .toggleMist: .registered(mistDefault)
        ]
        XCTAssertEqual(
            PrivacyPermissionsSettingsView.registeredMistShortcutDisplay(statuses: activeStatuses),
            mistDefault.displayString
        )
        let clearedStatuses: [GlobalShortcutAction: ShortcutBindingStatus] = [
            .toggleMist: .unassigned
        ]
        XCTAssertNil(PrivacyPermissionsSettingsView.registeredMistShortcutDisplay(statuses: clearedStatuses))
        XCTAssertNil(PrivacyPermissionsSettingsView.registeredMistShortcutDisplay(statuses: [:]))

        // 3. Bilingual catalog coverage for updated & new Privacy keys
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "settings.privacy.grantAccess",
            "settings.privacy.confirmRevokeAllNetwork",
            "settings.privacy.networkAuthorizedCount",
            "settings.privacy.domainsApprovedCount",
            "settings.privacy.noSystemPermissions",
            "privacy.permission.screenRecording.desc",
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty, "Empty zh-Hans \(key)")
            XCTAssertFalse(en.isEmpty, "Empty en \(key)")
            if key == "settings.privacy.networkAuthorizedCount" || key == "settings.privacy.domainsApprovedCount" {
                XCTAssertTrue(zh.contains("%d"), "zh-Hans \(key) must include %d")
                XCTAssertTrue(en.contains("%d"), "en \(key) must include %d")
            }
        }

        // 4. Render PrivacyPermissionsSettingsView in light & dark schemes (including cleared Mist & empty permissions)
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        _ = controller.rebindShortcut(nil, for: .toggleMist)
        XCTAssertNil(
            PrivacyPermissionsSettingsView.registeredMistShortcutDisplay(
                statuses: controller.islandHost.shortcutStatuses
            )
        )

        for scheme: ColorScheme in [.light, .dark] {
            let view = PrivacyPermissionsSettingsView(
                controller: controller,
                onOpenClipboardSettings: {},
                onOpenPluginSettings: { _ in }
            )
            .frame(width: 720, height: 780)
            .environment(\.colorScheme, scheme)
            let image = renderInteractiveViewCGImage(view, size: CGSize(width: 720, height: 780), scale: 1)
            XCTAssertNotNil(image, "PrivacyPermissionsSettingsView should render in \(scheme)")
        }

        controller.pluginState.permissionAuditEntries = []
        let emptyView = PrivacyPermissionsSettingsView(
            controller: controller,
            onOpenClipboardSettings: {},
            onOpenPluginSettings: { _ in }
        )
        .frame(width: 720, height: 640)
        .environment(\.colorScheme, .dark)
        XCTAssertNotNil(renderInteractiveViewCGImage(emptyView, size: CGSize(width: 720, height: 640), scale: 1))
    }

    func testAboutSettingsDeveloperModeUpdateStatusAndActivePluginCount() throws {
        // 1. Developer mode truthfully gates showsDesignSystemSettings (DEBUG / WEAVE_DEV_UI)
        let suiteName = "com.primordialweave.WeavePivot.aboutDevMode.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-about-devmode-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsStore = SettingsStore(
            mode: .persistent(fileURL: tempDir.appendingPathComponent("settings.json")),
            legacyDefaults: defaults
        )
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                settingsStore: settingsStore
            )
        )
        defer { controller.cleanUp() }

        XCTAssertFalse(controller.runtimeState.developerModeEnabled)
        XCTAssertFalse(controller.showsDesignSystemSettings)
        XCTAssertFalse(
            SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings)
                .contains(.designSystem)
        )

        controller.toggleDeveloperMode()
        XCTAssertTrue(controller.runtimeState.developerModeEnabled)
        #if DEBUG || WEAVE_DEV_UI
        XCTAssertTrue(controller.showsDesignSystemSettings)
        XCTAssertTrue(
            SettingsDestination.footerDestinations(showDesignSystem: controller.showsDesignSystemSettings)
                .contains(.designSystem)
        )
        #else
        XCTAssertFalse(controller.showsDesignSystemSettings)
        #endif

        controller.toggleDeveloperMode()
        XCTAssertFalse(controller.runtimeState.developerModeEnabled)
        XCTAssertFalse(controller.showsDesignSystemSettings)

        // 2. Dynamic update pill presentation across coordinator phases
        let localize: (String) -> String = { key in
            switch key {
            case "settings.update.versionAvailable": return "Version %@ is available"
            default: return key
            }
        }
        let idle = AboutSettingsView.updateActionPresentation(phase: .idle, releaseVersion: nil, localize: localize)
        XCTAssertEqual(idle, .init(title: "settings.update.check", emphasis: .soft))

        let available = AboutSettingsView.updateActionPresentation(
            phase: .available,
            releaseVersion: "1.2.3",
            localize: localize
        )
        XCTAssertEqual(available, .init(title: "Version 1.2.3 is available", emphasis: .prominent))

        let downloading = AboutSettingsView.updateActionPresentation(
            phase: .downloading(0.42),
            releaseVersion: "1.2.3",
            localize: localize
        )
        XCTAssertEqual(downloading, .init(title: "settings.update.downloading", emphasis: .prominent))

        let verifying = AboutSettingsView.updateActionPresentation(
            phase: .verifying,
            releaseVersion: "1.2.3",
            localize: localize
        )
        XCTAssertEqual(verifying, .init(title: "settings.update.verifying", emphasis: .prominent))

        let ready = AboutSettingsView.updateActionPresentation(
            phase: .installerReady(URL(fileURLWithPath: "/tmp/WeavePivot.dmg")),
            releaseVersion: "1.2.3",
            localize: localize
        )
        XCTAssertEqual(ready, .init(title: "settings.update.installerReady", emphasis: .prominent))

        let failed = AboutSettingsView.updateActionPresentation(
            phase: .failed(.check),
            releaseVersion: nil,
            localize: localize
        )
        XCTAssertEqual(failed, .init(title: "settings.update.check", emphasis: .soft))

        // 3. Active plugin count excludes quarantined / failed / disabled snapshots
        XCTAssertEqual(AboutSettingsView.resolvedActivePluginCount(snapshots: [], fallbackEnabledCount: 5), 5)
        let manifest = { (id: String) in
            PluginManifest(
                id: id,
                displayNameKey: "plugin.mock.title",
                version: "1.0.0",
                minKernelVersion: "0.1.0",
                tier: .extensionKit,
                requiredCapabilities: [],
                canDisable: true
            )
        }
        let snapshots = [
            PluginSnapshot(manifest: manifest("a"), state: .active, contributionPoints: [], grantedCapabilities: []),
            PluginSnapshot(manifest: manifest("b"), state: .disabled, contributionPoints: [], grantedCapabilities: []),
            PluginSnapshot(manifest: manifest("c"), state: .failed("boom"), contributionPoints: [], grantedCapabilities: []),
            PluginSnapshot(manifest: manifest("d"), state: .quarantined(failures: 3, reason: "crash"), contributionPoints: [], grantedCapabilities: []),
            PluginSnapshot(manifest: manifest("e"), state: .active, contributionPoints: [], grantedCapabilities: [])
        ]
        XCTAssertEqual(AboutSettingsView.resolvedActivePluginCount(snapshots: snapshots, fallbackEnabledCount: 5), 2)

        // 4. Updated About bilingual keys exist and preserve placeholders
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "settings.about.section.runtime",
            "settings.about.section.support",
            "settings.about.spec.presence",
            "settings.about.spec.stack",
            "settings.about.spec.security",
            "settings.about.spec.storage",
            "settings.about.spec.storagePersistent",
            "settings.about.spec.storageDegraded",
            "settings.about.posture.mistActive",
            "settings.about.triad.deskMetric",
            "settings.about.triad.flowMetric",
            "settings.about.triad.islandAdaptive",
            "settings.about.triad.islandDetached",
            "settings.about.copyDiagnostics",
            "settings.about.diagnosticsCopied",
            "settings.about.diagnosticsCopyFailed",
            "settings.about.revealDataDir",
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty, "Empty zh-Hans \(key)")
            XCTAssertFalse(en.isEmpty, "Empty en \(key)")
            if key == "settings.about.triad.deskMetric" || key == "settings.about.triad.flowMetric" {
                XCTAssertTrue(zh.contains("%1$d") && zh.contains("%2$d"), "zh-Hans \(key) placeholders")
                XCTAssertTrue(en.contains("%1$d") && en.contains("%2$d"), "en \(key) placeholders")
            }
        }
    }

    func testDeskPluginSettingsSyncMenuBarPinVisibilityAndSearchKeywords() throws {
        let suiteName = "com.primordialweave.WeavePivot.deskSettings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-desk-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsStore = SettingsStore(
            mode: .persistent(fileURL: tempDir.appendingPathComponent("settings.json")),
            legacyDefaults: defaults
        )
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                settingsStore: settingsStore
            )
        )
        defer { controller.cleanUp() }

        let descriptor = try XCTUnwrap(controller.pluginSettingsDescriptor(for: DeskPlugin.pluginID))
        guard case .declarative(let schema) = descriptor.presentation else {
            return XCTFail("Desk plugin settings must be declarative")
        }
        let allFields = schema.sections.flatMap(\.fields)
        let viewModeField = try XCTUnwrap(allFields.first(where: { $0.id == "deskDefaultViewMode" }))
        let doubleClickField = try XCTUnwrap(allFields.first(where: { $0.id == "deskDoubleClickAction" }))
        let removeAfterDragField = try XCTUnwrap(allFields.first(where: { $0.id == "deskRemoveUnpinnedAfterDragOut" }))
        let reminderField = try XCTUnwrap(allFields.first(where: { $0.id == "deskUnpinnedCleanupReminderDays" }))

        // 1. Single source of truth for deskDefaultViewMode between Settings and DeskStore.
        XCTAssertEqual(
            controller.declarativeSettingValue(for: viewModeField, pluginID: DeskPlugin.pluginID),
            .string("list")
        )
        controller.setDeclarativeSettingValue(.string("grid"), for: viewModeField, pluginID: DeskPlugin.pluginID)
        XCTAssertEqual(controller.deskStore.viewMode, .grid)
        XCTAssertEqual(settingsStore.current.deskViewModeRawValue, "grid")
        XCTAssertEqual(
            controller.declarativeSettingValue(for: viewModeField, pluginID: DeskPlugin.pluginID),
            .string("grid")
        )

        // Switching inside DeskHub updates Settings immediately.
        controller.deskStore.viewMode = .list
        XCTAssertEqual(
            controller.declarativeSettingValue(for: viewModeField, pluginID: DeskPlugin.pluginID),
            .string("list")
        )

        // 1b. Double-click action & drag-out auto-remove sync cleanly between Settings, UserSettings and DeskStore.
        XCTAssertEqual(
            controller.declarativeSettingValue(for: doubleClickField, pluginID: DeskPlugin.pluginID),
            .string(DeskDoubleClickAction.quickLook.rawValue)
        )
        controller.setDeclarativeSettingValue(.string(DeskDoubleClickAction.copy.rawValue), for: doubleClickField, pluginID: DeskPlugin.pluginID)
        XCTAssertEqual(controller.currentUserSettings.deskDoubleClickAction, .copy)
        XCTAssertEqual(controller.deskStore.doubleClickAction, .copy)

        XCTAssertEqual(
            controller.declarativeSettingValue(for: removeAfterDragField, pluginID: DeskPlugin.pluginID),
            .bool(false)
        )
        controller.setDeclarativeSettingValue(.bool(true), for: removeAfterDragField, pluginID: DeskPlugin.pluginID)
        XCTAssertTrue(controller.currentUserSettings.deskRemoveUnpinnedAfterDragOut)
        XCTAssertTrue(controller.deskStore.removeUnpinnedAfterDragOut)

        // 2. Stale unpinned cleanup reminder propagates directly to DeskStore.
        XCTAssertNil(controller.deskStore.unpinnedCleanupReminderDays)
        controller.setDeclarativeSettingValue(.string("30"), for: reminderField, pluginID: DeskPlugin.pluginID)
        XCTAssertEqual(controller.currentUserSettings.deskUnpinnedCleanupReminderDays, 30)
        XCTAssertEqual(controller.deskStore.unpinnedCleanupReminderDays, 30)

        controller.setDeclarativeSettingValue(.string("off"), for: reminderField, pluginID: DeskPlugin.pluginID)
        XCTAssertNil(controller.currentUserSettings.deskUnpinnedCleanupReminderDays)
        XCTAssertNil(controller.deskStore.unpinnedCleanupReminderDays)

        // 3. Menu bar pin row hides completely for non-pinnable plugins like Desk.
        XCTAssertFalse(PluginMenuBarPinRow.shouldShow(supportsPinning: false, canPin: false, isPinned: false))
        XCTAssertTrue(PluginMenuBarPinRow.shouldShow(supportsPinning: true, canPin: false, isPinned: false))
        XCTAssertTrue(PluginMenuBarPinRow.shouldShow(supportsPinning: false, canPin: true, isPinned: false))
        XCTAssertTrue(PluginMenuBarPinRow.shouldShow(supportsPinning: false, canPin: false, isPinned: true))

        // 4. Settings search keywords aggregate declarative section/field/option labels.
        let zhKeywords = ShellSettingsView.pluginSearchKeywords(
            pluginID: DeskPlugin.pluginID,
            descriptor: descriptor,
            summaryKey: "plugin.desk.summary",
            localize: { key in controller.localizedPluginText(key, pluginID: DeskPlugin.pluginID) }
        )
        XCTAssertTrue(zhKeywords.contains("deskDefaultViewMode"))
        XCTAssertTrue(zhKeywords.contains("deskDoubleClickAction"))
        XCTAssertTrue(zhKeywords.contains("deskRemoveUnpinnedAfterDragOut"))
        XCTAssertTrue(zhKeywords.contains(controller.localizedPluginText("plugin.desk.settings.copyExternalOnImport", pluginID: DeskPlugin.pluginID)))
        XCTAssertTrue(zhKeywords.contains(controller.localizedPluginText("plugin.desk.settings.doubleClickAction", pluginID: DeskPlugin.pluginID)))
        XCTAssertTrue(zhKeywords.contains(controller.localizedPluginText("plugin.desk.settings.removeUnpinnedAfterDragOut", pluginID: DeskPlugin.pluginID)))
        XCTAssertTrue(zhKeywords.contains(controller.localizedPluginText("settings.desk.cleanupReminder", pluginID: DeskPlugin.pluginID)))

        // 5. Desk plugin settings view renders in light & dark mode without crashing.
        let hostView = PluginSettingsHostView(
            controller: controller,
            pluginID: DeskPlugin.pluginID,
            onOpenPrivacy: {},
            onPluginDisabled: {}
        )
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .light), size: CGSize(width: 720, height: 640), scale: 1))
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .dark), size: CGSize(width: 720, height: 640), scale: 1))

        // 6. New Desk settings & stale-unpinned banner bilingual strings exist cleanly in catalog.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "component.cleanup.stale.bannerTitle",
            "component.cleanup.stale.inspect",
            "component.cleanup.stale.cleanNow",
            "component.cleanup.stale.cleaned",
            "component.cleanup.stale.none",
            "plugin.desk.settings.copyExternalOnImport",
            "plugin.desk.settings.doubleClickAction",
            "plugin.desk.settings.doubleClick.quickLook",
            "plugin.desk.settings.doubleClick.openWindow",
            "plugin.desk.settings.doubleClick.copy",
            "plugin.desk.settings.removeUnpinnedAfterDragOut",
            "settings.desk.cleanupReminder",
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty, "Empty zh-Hans \(key)")
            XCTAssertFalse(en.isEmpty, "Empty en \(key)")
        }
    }

    func testClipboardPluginSettingsSearchKeywordsL10nAndRender() throws {
        let suiteName = "com.primordialweave.WeavePivot.clipboardSettings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-clipboard-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsStore = SettingsStore(
            mode: .persistent(fileURL: tempDir.appendingPathComponent("settings.json")),
            legacyDefaults: defaults
        )
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                settingsStore: settingsStore
            )
        )
        defer { controller.cleanUp() }

        let descriptor = try XCTUnwrap(controller.pluginSettingsDescriptor(for: BuiltInPluginID.clipboard))
        let keywords = ShellSettingsView.pluginSearchKeywords(
            pluginID: BuiltInPluginID.clipboard,
            descriptor: descriptor,
            summaryKey: "plugin.summary.clipboard",
            localize: { key in controller.localizedPluginText(key, pluginID: BuiltInPluginID.clipboard) }
        ).lowercased()
        for expected in [
            "ocr",
            "regex",
            "handoff",
            "weaveclip",
            "阅后即焚",
            "自动化规则",
            "排除应用",
            controller.text("settings.clipboard.autoOCR").lowercased(),
            controller.text("settings.clipboard.ephemeralBurn").lowercased(),
            controller.text("settings.clipboard.plainTextApps").lowercased(),
            controller.text("settings.clipboard.ai.section").lowercased()
        ] {
            XCTAssertTrue(keywords.contains(expected), "Clipboard settings search keywords missing '\(expected)'")
        }

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "settings.clipboard.ruleEdit",
            "settings.clipboard.ruleNoBoardsHint",
            "settings.clipboard.ruleNoFlowsHint",
            "settings.clipboard.backup.blockedMist"
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty)
            XCTAssertFalse(en.isEmpty)
        }

        // Render ClipboardPluginSettingsView across light/dark and dependent-state toggles.
        var toggled = controller.currentUserSettings
        toggled.captureImagesEnabled = false
        toggled.clipboardPrefersPlainText = true
        toggled.clipboardAutoPasteEnabled = true
        controller.updateClipboardSettings(toggled)

        let view = ClipboardPluginSettingsView(controller: controller, onOpenPrivacy: {})
        XCTAssertNotNil(renderInteractiveViewCGImage(view.environment(\.colorScheme, .light), size: CGSize(width: 720, height: 1200), scale: 1))
        XCTAssertNotNil(renderInteractiveViewCGImage(view.environment(\.colorScheme, .dark), size: CGSize(width: 720, height: 1200), scale: 1))
    }

    func testCapturePluginSettingsSoundSyncTemplateAndRender() throws {
        let suiteName = "com.primordialweave.WeavePivot.captureSettings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-capture-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsStore = SettingsStore(
            mode: .persistent(fileURL: tempDir.appendingPathComponent("settings.json")),
            legacyDefaults: defaults
        )
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                settingsStore: settingsStore
            )
        )
        defer { controller.cleanUp() }

        // 1. General sound mute immediately disables effective shutter sound, and Capture toggle cannot override it.
        XCTAssertTrue(controller.captureCoordinator.isShutterFeedbackEffective)
        controller.updateGeneralPreferences { $0.soundEffectsEnabled = false }
        XCTAssertFalse(controller.captureCoordinator.globalSoundEffectsEnabled)
        XCTAssertFalse(controller.captureCoordinator.isShutterFeedbackEffective)

        let descriptor = try XCTUnwrap(controller.pluginSettingsDescriptor(for: BuiltInPluginID.capture))
        guard case .declarative(let schema) = descriptor.presentation else {
            return XCTFail("Expected declarative schema for CapturePlugin")
        }
        let fields = Dictionary(uniqueKeysWithValues: schema.sections.flatMap(\.fields).map { ($0.id, $0) })
        let shutterField = try XCTUnwrap(fields["captureShutterSoundEnabled"])
        controller.setDeclarativeSettingValue(.bool(true), for: shutterField, pluginID: BuiltInPluginID.capture)
        XCTAssertTrue(controller.captureCoordinator.shutterSoundEnabled)
        XCTAssertFalse(controller.captureCoordinator.isShutterFeedbackEffective)

        controller.updateGeneralPreferences { $0.soundEffectsEnabled = true }
        XCTAssertTrue(controller.captureCoordinator.isShutterFeedbackEffective)

        // 2. Empty filename template normalizes back to default.
        let templateField = try XCTUnwrap(fields["captureFilenameTemplate"])
        controller.setDeclarativeSettingValue(.string("   "), for: templateField, pluginID: BuiltInPluginID.capture)
        XCTAssertEqual(controller.captureCoordinator.filenameTemplate, CaptureFilenameFormatter.defaultTemplate)

        // 3. Screenshot watcher prerequisite hint reports inactive clipboard accurately.
        XCTAssertEqual(controller.screenshotWatcherInactiveReasonKey, "settings.capture.watchRequiresClipboardActive")

        // 4. Capture settings host renders cleanly in PNG (quality hidden) and JPEG (quality visible), light & dark.
        let formatField = try XCTUnwrap(fields["captureOutputFormat"])
        let watchField = try XCTUnwrap(fields["watchSystemScreenshotsEnabled"])
        controller.setDeclarativeSettingValue(.bool(true), for: watchField, pluginID: BuiltInPluginID.capture)
        controller.setDeclarativeSettingValue(.string("png"), for: formatField, pluginID: BuiltInPluginID.capture)
        let hostView = PluginSettingsHostView(
            controller: controller,
            pluginID: BuiltInPluginID.capture,
            onOpenPrivacy: {},
            onPluginDisabled: {}
        )
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .light), size: CGSize(width: 720, height: 960), scale: 1))
        controller.setDeclarativeSettingValue(.string("jpeg"), for: formatField, pluginID: BuiltInPluginID.capture)
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .dark), size: CGSize(width: 720, height: 960), scale: 1))
    }

    func testToolboxPluginSettingsSearchKeywordsL10nAndRender() throws {
        let suiteName = "com.primordialweave.WeavePivot.toolboxSettings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-toolbox-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settingsStore = SettingsStore(
            mode: .persistent(fileURL: tempDir.appendingPathComponent("settings.json")),
            legacyDefaults: defaults
        )
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                settingsStore: settingsStore
            )
        )
        defer { controller.cleanUp() }

        let descriptor = try XCTUnwrap(controller.pluginSettingsDescriptor(for: BuiltInPluginID.archiveConvert))
        let keywords = ShellSettingsView.pluginSearchKeywords(
            pluginID: BuiltInPluginID.archiveConvert,
            descriptor: descriptor,
            summaryKey: "plugin.summary.toolbox",
            localize: { key in controller.localizedPluginText(key, pluginID: BuiltInPluginID.archiveConvert) }
        ).lowercased()
        for expected in [
            "toolboxpackexcludemacjunk",
            "toolboxocrlanguagepreset",
            "toolboxredactstyle",
            "toolboxdefaultimagequality",
            controller.localizedPluginText("plugin.toolbox.settings.excludeMacJunk", pluginID: BuiltInPluginID.archiveConvert).lowercased(),
            controller.localizedPluginText("toolbox.ocr.lang.zhHantEn", pluginID: BuiltInPluginID.archiveConvert).lowercased(),
            controller.localizedPluginText("toolbox.redact.style.block", pluginID: BuiltInPluginID.archiveConvert).lowercased()
        ] {
            XCTAssertTrue(keywords.contains(expected), "Toolbox settings search keywords missing '\(expected)'")
        }

        // Verify sidebar search wires pluginSearchKeywords instead of bare pluginID.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let settingsShellSource = try String(
            contentsOf: repoRoot.appendingPathComponent("WeavePivot/App/Settings/SettingsShellView.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(settingsShellSource.contains("keywords: searchKeywords(for: .plugin(id: $0.pluginID))"))
        XCTAssertFalse(settingsShellSource.contains("keywords: $0.pluginID"))

        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "plugin.summary.toolbox",
            "plugin.toolbox.settings.section",
            "plugin.toolbox.settings.excludeMacJunk",
            "plugin.toolbox.settings.ocrLanguage",
            "plugin.toolbox.settings.redactStyle",
            "plugin.toolbox.settings.imageQuality",
            "toolbox.redact.style.tag",
            "toolbox.redact.style.mask",
            "toolbox.redact.style.block"
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty)
            XCTAssertFalse(en.isEmpty)
        }

        let hostView = PluginSettingsHostView(
            controller: controller,
            pluginID: BuiltInPluginID.archiveConvert,
            onOpenPrivacy: {},
            onPluginDisabled: {}
        )
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .light), size: CGSize(width: 720, height: 640), scale: 1))
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .dark), size: CGSize(width: 720, height: 640), scale: 1))
    }

    func testFlowPluginSettingsSyncDisableBannerL10nAndRender() async throws {
        let suiteName = "com.primordialweave.WeavePivot.flowSettings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-flow-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Pre-seed UserSettings with auto rule suggestions disabled to verify cold-start sync to FlowPlugin.
        let settingsStore = SettingsStore(
            mode: .persistent(fileURL: tempDir.appendingPathComponent("settings.json")),
            legacyDefaults: defaults
        )
        try settingsStore.update { prefs in
            prefs.userSettings.deskAutoRuleSuggestionsEnabled = false
        }
        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(
                settingsStore: settingsStore
            )
        )
        defer { controller.cleanUp() }
        controller.launch()

        XCTAssertEqual(
            controller.pluginSettingsStore.value(forKey: "deskAutoRuleSuggestionsEnabled", pluginID: FlowPlugin.pluginID),
            .bool(false)
        )
        await controller.activateCorePlugins()
        let coldMetrics = await controller.pluginRegistry.collectDiagnosticMetrics()
        XCTAssertEqual(coldMetrics[FlowPlugin.pluginID]?["autoRuleSuggestionsEnabled"], "false")
        XCTAssertFalse(controller.deskStore.autoRuleSuggestionsEnabled)

        let descriptor = try XCTUnwrap(controller.pluginSettingsDescriptor(for: FlowPlugin.pluginID))
        guard case .declarative(let schema) = descriptor.presentation else {
            return XCTFail("Flow plugin settings must be declarative")
        }
        let autoRuleField = try XCTUnwrap(schema.sections.flatMap(\.fields).first(where: { $0.id == "deskAutoRuleSuggestionsEnabled" }))

        // Enabling via Settings updates UserSettings, DeskStore, pluginSettingsStore and live FlowPlugin.
        controller.setDeclarativeSettingValue(.bool(true), for: autoRuleField, pluginID: FlowPlugin.pluginID)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(controller.currentUserSettings.deskAutoRuleSuggestionsEnabled)
        XCTAssertTrue(controller.deskStore.autoRuleSuggestionsEnabled)
        XCTAssertEqual(
            controller.pluginSettingsStore.value(forKey: "deskAutoRuleSuggestionsEnabled", pluginID: FlowPlugin.pluginID),
            .bool(true)
        )
        let enabledMetrics = await controller.pluginRegistry.collectDiagnosticMetrics()
        XCTAssertEqual(enabledMetrics[FlowPlugin.pluginID]?["autoRuleSuggestionsEnabled"], "true")

        // Clicking Desk banner "Don't Suggest Again" syncs back to pluginSettingsStore and FlowPlugin.
        controller.disableAutoRuleSuggestions()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(controller.currentUserSettings.deskAutoRuleSuggestionsEnabled)
        XCTAssertFalse(controller.deskStore.autoRuleSuggestionsEnabled)
        XCTAssertEqual(
            controller.pluginSettingsStore.value(forKey: "deskAutoRuleSuggestionsEnabled", pluginID: FlowPlugin.pluginID),
            .bool(false)
        )
        let disabledMetrics = await controller.pluginRegistry.collectDiagnosticMetrics()
        XCTAssertEqual(disabledMetrics[FlowPlugin.pluginID]?["autoRuleSuggestionsEnabled"], "false")

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        // Flow shares Clipboard's Apple Intelligence section & toggle keys directly (single source of truth).
        let aiSection = try XCTUnwrap(schema.sections.first(where: { $0.id == "flow.intelligence" }))
        XCTAssertEqual(aiSection.titleKey, "settings.clipboard.ai.section")
        XCTAssertEqual(aiSection.fields.first?.id, "flowOnDeviceAIEnabled")
        XCTAssertEqual(aiSection.fields.first?.titleKey, "settings.clipboard.ai.enabled")
        XCTAssertNil(strings["plugin.flow.settings.onDeviceAI"])
        XCTAssertNil(strings["plugin.flow.settings.onDeviceAIUnavailableHint"])

        for key in [
            "settings.flow.section",
            "settings.desk.autoRuleSuggestions",
            "settings.clipboard.ai.section",
            "settings.clipboard.ai.enabled",
            "settings.clipboard.ai.statusReady",
            "settings.clipboard.ai.statusDisabled",
            "settings.clipboard.ai.statusNotEnabled",
            "settings.clipboard.ai.statusModelNotReady",
            "settings.clipboard.ai.statusLocalFallback",
            "plugin.flow.settings.stepTimeout",
            "plugin.flow.settings.timeout15s",
            "plugin.flow.settings.timeout30s",
            "plugin.flow.settings.timeout60s"
        ] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty)
            XCTAssertFalse(en.isEmpty)
        }

        // Cross-settings terminology consistency (Mist Shield, Haptics, Follow System, Dock, Backup, Defaults).
        func val(_ key: String, _ lang: String) -> String? {
            let locs = strings[key]?["localizations"] as? [String: [String: [String: String]]]
            return locs?[lang]?["stringUnit"]?["value"]
        }
        XCTAssertEqual(val("island.action.mist", "zh-Hans"), "雾隐护盾")
        XCTAssertEqual(val("settings.plugin.network.blockUnderMistShield", "zh-Hans"), "雾隐护盾开启时暂停联网")
        XCTAssertEqual(val("plugin.menubar.settings.mistShieldPolicy", "zh-Hans"), "雾隐护盾开启时")
        XCTAssertEqual(val("settings.island.haptics", "zh-Hans"), val("settings.general.feedback.haptics", "zh-Hans"))
        XCTAssertEqual(val("settings.island.haptics", "en"), val("settings.general.feedback.haptics", "en"))
        XCTAssertEqual(val("settings.appearance.theme.system", "en"), val("language.system", "en"))
        XCTAssertEqual(val("plugin.menubar.settings.exportJSON", "zh-Hans"), val("settings.general.backup.export", "zh-Hans"))
        XCTAssertEqual(val("plugin.menubar.settings.importJSON", "zh-Hans"), val("settings.general.backup.import", "zh-Hans"))
        XCTAssertEqual(val("plugin.desk.settings.section", "zh-Hans"), val("plugin.toolbox.settings.section", "zh-Hans"))
        XCTAssertEqual(val("plugin.desk.settings.section", "en"), val("plugin.toolbox.settings.section", "en"))

        let hostView = PluginSettingsHostView(
            controller: controller,
            pluginID: FlowPlugin.pluginID,
            onOpenPrivacy: {},
            onPluginDisabled: {}
        )
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .light), size: CGSize(width: 720, height: 640), scale: 1))
        XCTAssertNotNil(renderInteractiveViewCGImage(hostView.environment(\.colorScheme, .dark), size: CGSize(width: 720, height: 640), scale: 1))
    }


    func testSourceSyntaxHighlighterLinearTimeOnAdversarialEscapedQuotesAndCancellation() async throws {
        // 1. 16 KiB+ adversarial unclosed escaped-quote payload (previously O(N^2) / ~700ms).
        let payload = "let s = \"" + String(repeating: "\\\"", count: 8_192) + "\nlet ok = true\n"
        let start = CFAbsoluteTimeGetCurrent()
        let tokens = SourceSyntaxHighlighter.tokens(in: payload, language: .typescript)
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        XCTAssertLessThan(elapsed, 0.5, "Adversarial escaped-quote highlighting must stay linear O(N), took \(elapsed)s")
        XCTAssertTrue(tokens.contains {
            $0.kind == .keyword && (payload as NSString).substring(with: $0.range) == "let"
        })

        // 2. Unclosed backtick & malformed HTML tag must complete in linear time as well.
        let unclosedBacktick = "const raw = `" + String(repeating: "\\`", count: 8_192)
        let backtickStart = CFAbsoluteTimeGetCurrent()
        _ = SourceSyntaxHighlighter.tokens(in: unclosedBacktick, language: .javascript)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - backtickStart, 0.5)

        let unclosedHTML = String(repeating: "<div data-a=\"x", count: 2_048)
        let htmlStart = CFAbsoluteTimeGetCurrent()
        _ = SourceSyntaxHighlighter.tokens(in: unclosedHTML, language: .html)
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - htmlStart, 0.5)

        // 3. Cooperative task cancellation inside large source (> 4,096 UTF-16 code units).
        let largeSource = String(repeating: "const value = 42;\n", count: 1_024)
        let cancelledTask = Task { () -> [SourceSyntaxHighlighter.Token] in
            try? await Task.sleep(for: .milliseconds(10))
            return SourceSyntaxHighlighter.tokens(in: largeSource, language: .javascript)
        }
        cancelledTask.cancel()
        let cancelledTokens = await cancelledTask.value
        XCTAssertTrue(cancelledTokens.isEmpty)

        // 4. Out-of-bounds token ranges are safely ignored by buildAttributedString.
        let built = SourceSyntaxHighlighter.buildAttributedString(
            text: "let x = 1",
            tokens: [
                SourceSyntaxHighlighter.Token(range: NSRange(location: 0, length: 3), kind: .keyword),
                SourceSyntaxHighlighter.Token(range: NSRange(location: 50, length: 10), kind: .string)
            ],
            fontSize: 13,
            isDark: false,
            highContrast: true
        )
        XCTAssertEqual(built.string, "let x = 1")
    }

    func testAssetWindowRevalidateCancelsOldRepoOpeningPreservesLatestBreaksCycleAndLRU() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-assetwin-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // 1. decodeExternalImage / loadImage(at:) rejects FIFO and directory URLs cleanly.
        let fifoURL = directory.appendingPathComponent("image-pipe.png")
        XCTAssertEqual(mkfifo(fifoURL.path, 0o600), 0)
        let fifoLoaded = await AssetWindowController.loadImage(at: fifoURL)
        XCTAssertNil(fifoLoaded)
        let dirURL = directory.appendingPathComponent("fake.png", isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let dirLoaded = await AssetWindowController.loadImage(at: dirURL)
        XCTAssertNil(dirLoaded)

        // 2. WeakApplicationControllerBox breaks AssetWindowContent <-> ApplicationController retain cycle.
        let retained = autoreleasepool { () -> (content: AssetWindowContent, box: WeakApplicationControllerBox) in
            let ephemeralController = ApplicationController(automated: true)
            let box = WeakApplicationControllerBox(ephemeralController)
            let cycleAsset = WeaveAsset(
                kind: .text,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText("weak cycle"),
                contentFingerprint: "weak-cycle"
            )
            let content = AssetWindowContent(
                asset: cycleAsset,
                image: nil,
                fileURL: nil,
                bundle: nil,
                scope: .clipboardHistory,
                thumbnailService: ephemeralController.thumbnailService,
                controllerBox: box
            )
            XCTAssertTrue(box.value === ephemeralController)
            return (content, box)
        }
        withExtendedLifetime(retained.content) {
            XCTAssertNil(retained.box.value, "AssetWindowContent must not strongly retain ApplicationController")
        }

        // 3. BoundedAnnotationDocumentCache enforces 16-entry LRU eviction.
        var cache = BoundedAnnotationDocumentCache()
        XCTAssertEqual(BoundedAnnotationDocumentCache.defaultLimit, 16)
        let urls = (0..<17).map { directory.appendingPathComponent("img-\($0).png") }
        var sampleDoc = CaptureAnnotationDocument()
        sampleDoc.rotateClockwise90()
        for idx in 0..<16 {
            cache.set(sampleDoc, for: urls[idx])
        }
        XCTAssertEqual(cache.count, 16)
        cache.touch(urls[0])
        cache.set(sampleDoc, for: urls[16])
        XCTAssertEqual(cache.count, 16)
        XCTAssertNotNil(cache.document(for: urls[0]), "Most recently touched entry should stay cached")
        XCTAssertNil(cache.document(for: urls[1]), "Least recently used entry should be evicted")

        // 4. revalidate cancels stale-repo opening tasks even when windows dictionary is still empty.
        let repoA = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let repoB = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true)
        controller.clipboardStore = ClipboardStore(repository: repoA, broker: PasteboardBroker(board: board))
        defer { controller.assetWindows.closeAll() }

        let titleA = "StaleRepoWindow-\(UUID().uuidString)"
        let assetA = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("from repo A"),
            contentFingerprint: titleA,
            customAlias: titleA
        )
        try await repoA.upsert(assetA)
        controller.assetWindows.show(assetA, scope: .clipboardHistory, repository: repoA, controller: controller)
        controller.clipboardStore = ClipboardStore(repository: repoB, broker: PasteboardBroker(board: board))
        controller.assetWindows.revalidate(scope: .clipboardHistory, repository: repoB)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(
            (NSApp?.windows ?? []).contains { $0 is AssetImageWindow && $0.isVisible && $0.title == titleA },
            "Stale repository opening task must be cancelled on revalidate"
        )
        await repoA.close()
        await repoB.close()
    }

    func testAssetBundleNavigationOverviewMoveAndQLPreviewEventPassThrough() throws {
        // 1. Overview navigation moves overview slice without jumping into detail selection.
        let paths = (0..<5).map { "/tmp/bundle-\($0).txt" }
        let nav = AssetBundleNavigation(paths: paths)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 0..<3)
        XCTAssertFalse(nav.canMovePrevious)
        XCTAssertTrue(nav.canMoveNext)

        nav.move(by: 1)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 1..<4)
        XCTAssertTrue(nav.canMovePrevious)
        XCTAssertTrue(nav.canMoveNext)

        nav.move(by: 1)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 2..<5)
        XCTAssertFalse(nav.canMoveNext)

        nav.select(3)
        XCTAssertEqual(nav.selection, 3)
        nav.move(by: -1)
        XCTAssertEqual(nav.selection, 2)
        nav.showOverview()
        XCTAssertNil(nav.selection)

        nav.jumpToOverviewOffset(99)
        XCTAssertNil(nav.selection)
        XCTAssertEqual(nav.visibleIndices, 2..<5)
        nav.jumpToOverviewOffset(-5)
        XCTAssertEqual(nav.visibleIndices, 0..<3)

        // 2. AssetImageWindow does not hijack arrow keys or horizontal scroll from QLPreviewView.
        let window = AssetImageWindow(
            contentRect: CGRect(x: -9000, y: -9000, width: 320, height: 240),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.orderOut(nil) }

        var navigatedSteps: [Int] = []
        window.onBundleNavigate = { navigatedSteps.append($0) }

        let qlView = try XCTUnwrap(QLPreviewView(frame: CGRect(x: 0, y: 0, width: 320, height: 240), style: .normal))
        qlView.shouldCloseWithWindow = false
        defer { qlView.close() }
        window.contentView = qlView
        window.makeFirstResponder(qlView)

        let rightArrow = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            characters: "\u{F703}",
            charactersIgnoringModifiers: "\u{F703}",
            isARepeat: false,
            keyCode: 124
        ))
        window.sendEvent(rightArrow)
        XCTAssertTrue(navigatedSteps.isEmpty, "QLPreviewView focused responder must retain arrow keys")

        let screenHeight = NSScreen.screens.first?.frame.height ?? 900
        let qlGlobalPoint = CGPoint(x: 160, y: screenHeight - 120)

        let scrollBegan = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -24, wheel3: 0
        ))
        scrollBegan.location = qlGlobalPoint
        scrollBegan.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1) // .began
        window.sendEvent(try XCTUnwrap(NSEvent(cgEvent: scrollBegan)))

        let scrollChanged = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: -60, wheel3: 0
        ))
        scrollChanged.location = qlGlobalPoint
        scrollChanged.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2) // .changed
        window.sendEvent(try XCTUnwrap(NSEvent(cgEvent: scrollChanged)))
        XCTAssertTrue(navigatedSteps.isEmpty, "Horizontal scroll over QLPreviewView must not trigger bundle swipe")

        // When focus is outside QLPreviewView on regular contentView, arrow key navigates.
        let plainContent = NSView(frame: CGRect(x: 0, y: 0, width: 320, height: 240))
        window.contentView = plainContent
        window.makeFirstResponder(window)
        window.sendEvent(rightArrow)
        XCTAssertEqual(navigatedSteps, [1])

        // 3. AssetViewportZoomModel tracks zoom percentage cleanly in isolation.
        let zoomModel = AssetViewportZoomModel()
        XCTAssertEqual(zoomModel.percent, 100)
        zoomModel.percent = 150
        XCTAssertEqual(zoomModel.percent, 150)
    }

    func testSourceSyntaxHighlighterNestedSwiftCommentsRawStringsGoBackticksAndDigitBoundary() {
        // 1. Swift nested block comments & raw strings (#"..."#, #"""..."""#).
        let swiftNested = "/* outer /* inner */ still comment */ let x = 1"
        let nestedTokens = SourceSyntaxHighlighter.tokens(in: swiftNested, language: .swift)
        XCTAssertEqual(nestedTokens.first?.kind, .comment)
        XCTAssertEqual((swiftNested as NSString).substring(with: nestedTokens[0].range), "/* outer /* inner */ still comment */")
        XCTAssertTrue(nestedTokens.contains { $0.kind == .keyword && (swiftNested as NSString).substring(with: $0.range) == "let" })

        let swiftRaw = "let s = #\"a\\\"b\\#\"c\"# + #\"\"\"\n\"quoted\"\n\"\"\"#"
        let rawTokens = SourceSyntaxHighlighter.tokens(in: swiftRaw, language: .swift)
        let rawStrings = rawTokens.filter { $0.kind == .string }.map { (swiftRaw as NSString).substring(with: $0.range) }
        XCTAssertEqual(rawStrings, ["#\"a\\\"b\\#\"c\"#", "#\"\"\"\n\"quoted\"\n\"\"\"#"])

        // 2. Go backtick raw literal does not treat `\` as an escape.
        let goCode = "var p = `C:\\` return"
        let goTokens = SourceSyntaxHighlighter.tokens(in: goCode, language: .go)
        XCTAssertTrue(goTokens.contains { $0.kind == .string && (goCode as NSString).substring(with: $0.range) == "`C:\\`" })
        XCTAssertTrue(goTokens.contains { $0.kind == .keyword && (goCode as NSString).substring(with: $0.range) == "return" })

        // 3. Digit immediately preceding identifier (`123return`) must not highlight `return` or `123`.
        let malformed = "123return"
        let malformedTokens = SourceSyntaxHighlighter.tokens(in: malformed, language: .swift)
        XCTAssertTrue(malformedTokens.isEmpty)
    }

    func testSourceSyntaxHighlighterMultilineRawStringConsecutiveQuotesBoundary() {
        let cases: [(source: String, expectedString: String, expectedKeyword: String)] = [
            ("#\"\"\"\n\"\"\"\"# let after = 1", "#\"\"\"\n\"\"\"\"#", "let"),
            ("#\"\"\"\n\"\"\"\"\"# return", "#\"\"\"\n\"\"\"\"\"#", "return"),
            ("##\"\"\"\n\"\"\"\"#\"\"\"## func f()", "##\"\"\"\n\"\"\"\"#\"\"\"##", "func"),
            ("#\"\"\"\n\\#\"\"\"\"\"# var x = 0", "#\"\"\"\n\\#\"\"\"\"\"#", "var")
        ]

        for testCase in cases {
            let nsSource = testCase.source as NSString
            let tokens = SourceSyntaxHighlighter.tokens(in: testCase.source, language: .swift)
            let stringTokens = tokens
                .filter { $0.kind == .string }
                .map { nsSource.substring(with: $0.range) }
            XCTAssertEqual(stringTokens, [testCase.expectedString], "Source: \(testCase.source)")

            let keywordTokens = tokens
                .filter { $0.kind == .keyword }
                .map { nsSource.substring(with: $0.range) }
            XCTAssertTrue(
                keywordTokens.contains(testCase.expectedKeyword),
                "Expected keyword '\(testCase.expectedKeyword)' after closing raw string in: \(testCase.source)"
            )
        }
    }

    func testJadeLanguagePropagatesThroughAppearanceRuntimeAndIslandHost() {
        let originalRuntimeLang = JadeAppearanceRuntime.shared.language
        defer { JadeAppearanceRuntime.shared.syncLanguage(originalRuntimeLang) }

        let controller = ApplicationController(automated: true)
        defer { controller.cleanUp() }
        controller.apply(.chooseLanguage(.en))
        XCTAssertEqual(JadeAppearanceRuntime.shared.language, .en)
        XCTAssertEqual(controller.islandHost.language, .en)

        controller.apply(.chooseLanguage(.zhHans))
        XCTAssertEqual(JadeAppearanceRuntime.shared.language, .zhHans)
        XCTAssertEqual(controller.islandHost.language, .zhHans)
    }

    func testShortcutsSettingsClearedPersistenceRestoreConflictValidationAndRender() throws {
        // 1. PersistedPreferences persists explicitly cleared shortcuts across JSON & portable bundle round-trips.
        var prefs = PersistedPreferences()
        let captureID = GlobalShortcutAction.captureRegion.namespacedID
        prefs.setShortcutBinding(nil, forActionID: captureID)
        XCTAssertTrue(prefs.clearedShortcutActionIDs.contains(captureID))
        XCTAssertNil(prefs.shortcutBindings[captureID])

        let encoded = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(PersistedPreferences.self, from: encoded)
        XCTAssertTrue(decoded.clearedShortcutActionIDs.contains(captureID))

        let bundle = prefs.makePortableBundle()
        XCTAssertEqual(bundle.clearedShortcutActionIDs, [captureID])
        var imported = PersistedPreferences()
        imported.applyPortableBundle(bundle, preserveLaunchAtLogin: true)
        XCTAssertTrue(imported.clearedShortcutActionIDs.contains(captureID))

        imported.restoreDefaultShortcutBinding(forActionID: captureID)
        XCTAssertFalse(imported.clearedShortcutActionIDs.contains(captureID))

        // 2. ApplicationController preserves cleared shortcuts on applyCustomShortcutBindings,
        //    validates conflicts without clobbering existing bindings, and supports per-row restore.
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        XCTAssertFalse(controller.hasCustomizedShortcuts)
        let clearStatus = controller.rebindShortcut(nil, forActionID: captureID)
        XCTAssertEqual(clearStatus, .unassigned)
        XCTAssertTrue(controller.hasCustomizedShortcuts)
        XCTAssertTrue(controller.isShortcutCustomized(forActionID: captureID))
        XCTAssertTrue(controller.settingsStore.current.clearedShortcutActionIDs.contains(captureID))

        controller.islandHost.applyCustomShortcutBindings(
            controller.settingsStore.current.shortcutBindings,
            clearedActionIDs: controller.settingsStore.current.clearedShortcutActionIDs
        )
        XCTAssertEqual(controller.islandHost.shortcutStatuses[.captureRegion], .unassigned)

        // Conflict pre-validation identifies the exact conflicting built-in action without altering openHub.
        let hubCombo = GlobalShortcutAction.openHub.defaultCombination
        let conflict = controller.validateShortcut(hubCombo, forActionID: captureID)
        XCTAssertEqual(conflict, .duplicateWithinApp(conflictingAction: .openHub))
        XCTAssertEqual(controller.islandHost.shortcutStatuses[.openHub], .registered(hubCombo))

        // Per-row restore restores the default combination and clears customization flags.
        let restored = controller.restoreDefaultShortcut(for: GlobalShortcutAction.captureRegion.descriptor)
        XCTAssertEqual(restored, .registered(GlobalShortcutAction.captureRegion.defaultCombination))
        XCTAssertFalse(controller.isShortcutCustomized(forActionID: captureID))
        XCTAssertFalse(controller.hasCustomizedShortcuts)

        // 3. New localization keys exist in both zh-Hans and en.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in [
            "settings.shortcuts.group.kernel",
            "settings.shortcuts.rebind",
            "settings.shortcuts.recording",
            "settings.shortcuts.restoreDefault",
            "settings.shortcuts.confirmResetDefaults",
            "settings.shortcuts.conflictWithAction"
        ] {
            let locs = strings[key]?["localizations"] as? [String: [String: [String: String]]]
            XCTAssertFalse((locs?["zh-Hans"]?["stringUnit"]?["value"] ?? "").isEmpty, "Missing zh-Hans for \(key)")
            XCTAssertFalse((locs?["en"]?["stringUnit"]?["value"] ?? "").isEmpty, "Missing en for \(key)")
        }

        // 4. ShortcutsSettingsView renders cleanly in both light and dark modes.
        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let view = ShortcutsSettingsView(
                controller: controller,
                standaloneWindow: true,
                onOpenPlugins: {}
            )
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .celadonJade)
            .environment(\.jadeLanguage, .zhHans)
            let image = renderInteractiveViewCGImage(view, size: CGSize(width: 680, height: 640))
            XCTAssertNotNil(image)
        }
    }

    func testSettingsWarmTabPassiveProbeTTLAndBatchPulseLocalizations() throws {
        // 1. Privacy & About warm tab passive probes short-circuit inside 3.0 s TTL unless forced (e.g. didBecomeActive).
        XCTAssertTrue(PrivacyPermissionsSettingsView.shouldRunPassiveProbe(lastUptime: 0, now: 50.0, force: false))
        XCTAssertFalse(PrivacyPermissionsSettingsView.shouldRunPassiveProbe(lastUptime: 50.0, now: 52.4, force: false))
        XCTAssertTrue(PrivacyPermissionsSettingsView.shouldRunPassiveProbe(lastUptime: 50.0, now: 53.1, force: false))
        XCTAssertTrue(PrivacyPermissionsSettingsView.shouldRunPassiveProbe(lastUptime: 50.0, now: 50.5, force: true))

        XCTAssertTrue(AboutSettingsView.shouldRefreshStorage(lastUptime: 0, now: 80.0, force: false))
        XCTAssertFalse(AboutSettingsView.shouldRefreshStorage(lastUptime: 80.0, now: 82.9, force: false))
        XCTAssertTrue(AboutSettingsView.shouldRefreshStorage(lastUptime: 80.0, now: 83.0, force: false))
        XCTAssertTrue(AboutSettingsView.shouldRefreshStorage(lastUptime: 80.0, now: 80.2, force: true))

        // 2. Bilingual Zhiwei batch pulse localizations exist in both zh-Hans and en.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let (strings, _) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        for key in ["zhiwei.pulse.batchLabel", "zhiwei.pulse.batchDoneValue"] {
            let locs = try XCTUnwrap(strings[key]?["localizations"] as? [String: [String: [String: String]]], "Missing \(key)")
            let zh = try XCTUnwrap(locs["zh-Hans"]?["stringUnit"]?["value"], "Missing zh-Hans \(key)")
            let en = try XCTUnwrap(locs["en"]?["stringUnit"]?["value"], "Missing en \(key)")
            XCTAssertFalse(zh.isEmpty)
            XCTAssertFalse(en.isEmpty)
        }
    }
}
