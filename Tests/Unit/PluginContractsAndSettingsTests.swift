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

    /// Enforces all 44 active engineering rules (`JUI-01..15` parity + `BKD-01..12`, `MOT-01..07`,
    /// `TST-01..02`, `L10N-01..04`, `PRJ-01..03`, `SEC-01`) on every test run.
    func testRepositoryCompliesWithBackendMotionTestingAndL10nStandards() throws {
        let activeRuleIDs: Set<String> = [
            "JUI-01", "JUI-02", "JUI-03", "JUI-04", "JUI-05",
            "JUI-06", "JUI-07", "JUI-08", "JUI-09", "JUI-10",
            "JUI-11", "JUI-12", "JUI-13", "JUI-14", "JUI-15",
            "BKD-01", "BKD-02", "BKD-03", "BKD-04", "BKD-05",
            "BKD-06", "BKD-07", "BKD-08", "BKD-09", "BKD-10",
            "BKD-11", "BKD-12",
            "MOT-01", "MOT-02", "MOT-03", "MOT-04", "MOT-05", "MOT-06", "MOT-07",
            "TST-01", "TST-02",
            "L10N-01", "L10N-02", "L10N-03", "L10N-04",
            "PRJ-01", "PRJ-02", "PRJ-03",
            "SEC-01"
        ]
        XCTAssertEqual(activeRuleIDs.count, 44)

        let repoRoot = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        struct StringFrame {
            let isTriple: Bool
            let rawHashes: Int
            var interpParenDepth: Int
        }

        func lexSwift(_ source: String, blankStrings: Bool) -> String {
            let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            let chars = Array(normalized)
            let n = chars.count
            var out: [Character] = []
            out.reserveCapacity(n)
            var i = 0
            var blockDepth = 0
            var frames: [StringFrame] = []

            func matchesHashes(from start: Int, count: Int) -> Bool {
                guard start + count <= n else { return false }
                for offset in 0..<count where chars[start + offset] != "#" {
                    return false
                }
                return true
            }

            func isTripleQuote(at pos: Int) -> Bool {
                pos + 2 < n && chars[pos] == "\"" && chars[pos + 1] == "\"" && chars[pos + 2] == "\""
            }

            while i < n {
                let ch = chars[i]
                let nxt: Character? = (i + 1 < n) ? chars[i + 1] : nil

                if blockDepth > 0 {
                    if ch == "/" && nxt == "*" {
                        blockDepth += 1; out.append(" "); out.append(" "); i += 2
                    } else if ch == "*" && nxt == "/" {
                        blockDepth -= 1; out.append(" "); out.append(" "); i += 2
                    } else {
                        out.append(ch == "\n" ? "\n" : " "); i += 1
                    }
                    continue
                }

                if let top = frames.last, top.interpParenDepth == 0 {
                    let h = top.rawHashes
                    if ch == "\\" && matchesHashes(from: i + 1, count: h) {
                        let afterHashes = i + 1 + h
                        if afterHashes < n && chars[afterHashes] == "(" {
                            frames[frames.count - 1].interpParenDepth = 1
                            if blankStrings {
                                for _ in 0..<(1 + h) { out.append(" ") }
                                out.append("(")
                            } else {
                                out.append(contentsOf: chars[i...afterHashes])
                            }
                            i = afterHashes + 1
                            continue
                        }
                        if afterHashes < n {
                            let escCh = chars[afterHashes]
                            if blankStrings {
                                for _ in 0..<(1 + h) { out.append(" ") }
                                out.append(escCh == "\n" ? "\n" : " ")
                            } else {
                                out.append(contentsOf: chars[i...afterHashes])
                            }
                            i = afterHashes + 1
                            continue
                        }
                    }

                    if top.isTriple {
                        if isTripleQuote(at: i) && matchesHashes(from: i + 3, count: h) {
                            frames.removeLast()
                            out.append("\""); out.append("\""); out.append("\"")
                            for _ in 0..<h { out.append(blankStrings ? " " : "#") }
                            i += 3 + h
                            continue
                        }
                    } else {
                        if ch == "\"" && matchesHashes(from: i + 1, count: h) {
                            frames.removeLast()
                            out.append("\"")
                            for _ in 0..<h { out.append(blankStrings ? " " : "#") }
                            i += 1 + h
                            continue
                        }
                        if ch == "\n" {
                            frames.removeLast()
                            out.append("\n")
                            i += 1
                            continue
                        }
                    }

                    out.append(blankStrings ? (ch == "\n" ? "\n" : " ") : ch)
                    i += 1
                    continue
                }

                if ch == "/" && nxt == "/" {
                    while i < n && chars[i] != "\n" { out.append(" "); i += 1 }
                    continue
                }
                if ch == "/" && nxt == "*" {
                    blockDepth = 1; out.append(" "); out.append(" "); i += 2; continue
                }

                if let top = frames.last, top.interpParenDepth > 0 {
                    if ch == "(" {
                        frames[frames.count - 1].interpParenDepth += 1
                        out.append(ch); i += 1; continue
                    }
                    if ch == ")" {
                        frames[frames.count - 1].interpParenDepth -= 1
                        out.append(ch); i += 1; continue
                    }
                }

                if ch == "#" || ch == "\"" {
                    var k = 0
                    while i + k < n && chars[i + k] == "#" { k += 1 }
                    if isTripleQuote(at: i + k) {
                        frames.append(StringFrame(isTriple: true, rawHashes: k, interpParenDepth: 0))
                        for _ in 0..<k { out.append(blankStrings ? " " : "#") }
                        out.append("\""); out.append("\""); out.append("\"")
                        i += k + 3
                        continue
                    }
                    if i + k < n && chars[i + k] == "\"" {
                        frames.append(StringFrame(isTriple: false, rawHashes: k, interpParenDepth: 0))
                        for _ in 0..<k { out.append(blankStrings ? " " : "#") }
                        out.append("\"")
                        i += k + 1
                        continue
                    }
                }

                out.append(ch)
                i += 1
            }

            return String(out)
        }

        func lexLines(_ source: String) -> (raw: [String], code: [String], call: [String]) {
            let normalized = source.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            let raw = normalized.components(separatedBy: "\n")
            let noComments = lexSwift(normalized, blankStrings: false)
            let blanked = lexSwift(noComments, blankStrings: true)
            return (raw, noComments.components(separatedBy: "\n"), blanked.components(separatedBy: "\n"))
        }

        func stripGenericsAndWhere(_ header: String) -> String {
            let chars = Array(header)
            var out = ""
            var angleDepth = 0
            var i = 0
            while i < chars.count {
                let ch = chars[i]
                if ch == "-" && i + 1 < chars.count && chars[i + 1] == ">" {
                    if angleDepth == 0 { out.append("->") }
                    i += 2
                    continue
                }
                if ch == "<" {
                    angleDepth += 1
                } else if ch == ">" {
                    if angleDepth > 0 { angleDepth -= 1 }
                } else if angleDepth == 0 {
                    out.append(ch)
                }
                i += 1
            }
            if let range = out.range(of: #"(?s)\bwhere\b.*$"#, options: .regularExpression) {
                out.removeSubrange(range)
            }
            return out
        }

        func headerConformsToView(_ header: String) -> Bool {
            let cleaned = stripGenericsAndWhere(header)
            guard let colonIdx = cleaned.firstIndex(of: ":") else { return false }
            let inheritance = cleaned[cleaned.index(after: colonIdx)...]
            return inheritance
                .split(separator: ",")
                .map { rawPart in
                    var token = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let attrRange = token.range(
                        of: #"^(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?\s+)+"#,
                        options: .regularExpression
                    ) {
                        token.removeSubrange(attrRange)
                    }
                    return token.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                .contains { $0 == "View" || $0 == "SwiftUI.View" }
        }

        let uiImportRegex = try NSRegularExpression(pattern: #"^\s*import\s+(SwiftUI|AppKit|Cocoa|WebKit)\b"#)
        let networkRegex = try NSRegularExpression(pattern: #"\b(URLSession|NWConnection|NWBrowser|CFHTTP|URLConnection)\b"#)
        let privateRegex = try NSRegularExpression(pattern: #"\b(dlopen|dlsym|NSClassFromString|libproc)\b"#)
        let smappRegex = try NSRegularExpression(pattern: #"\bSMAppService\b"#)
        let rawPrintRegex = try NSRegularExpression(pattern: #"(?<!\w)(?:print|debugPrint|NSLog)\s*\("#)
        let bareNSAppRegex = try NSRegularExpression(pattern: #"\bNSApp\s*!?\s*\."#)
        let crlfLit = #"(?:"(?:\\r|\\n)"|Character\s*\(\s*"(?:\\r|\\n)"\s*\))"#
        let crlfContainsDirectRegex = try NSRegularExpression(
            pattern: #"\.contains\s*\(\s*"# + crlfLit + #"\s*\)"#,
            options: [.dotMatchesLineSeparators]
        )
        let crlfContainsWhereRegex = try NSRegularExpression(
            pattern: #"\.contains\s*(?:\(\s*where\s*:\s*\{[^{}]{0,240}?(?:(?:==|!=)\s*"# + crlfLit + #"|"# + crlfLit + #"\s*(?:==|!=))[^{}]{0,240}?\}\s*\)|\{\s*[^{}]{0,240}?(?:(?:==|!=)\s*"# + crlfLit + #"|"# + crlfLit + #"\s*(?:==|!=))[^{}]{0,240}?\})"#,
            options: [.dotMatchesLineSeparators]
        )
        let scalarOrUTF8SuffixRegex = try NSRegularExpression(pattern: #"\.(?:unicodeScalars|utf8)\s*$"#)
        let trailingIdentRegex = try NSRegularExpression(pattern: #"(?<!\.)\b([A-Za-z_][A-Za-z0-9_]*)\s*$"#)
        let funcBoundaryRegex = try NSRegularExpression(pattern: #"\b(?:func|init|subscript)\b[^;{}\u0001]*$"#)
        let ifWhileHeaderRegex = try NSRegularExpression(pattern: #"^\s*(?:if|while)\b"#)
        let trailingElseWhereRegex = try NSRegularExpression(pattern: #"\s+\b(?:else|where)\b.*$"#)
        let strictScalarViewRHSRegex = try NSRegularExpression(pattern: #"^(?:\s*:\s*[^=]+)?\s*=\s*.+?\.(?:unicodeScalars|utf8)\s*$"#)
        let asyncCanvasRegex = try NSRegularExpression(pattern: #"rendersAsynchronously\s*:\s*true"#)
        let timelineRegex = try NSRegularExpression(pattern: #"\bTimelineView\s*\("#)
        let timerRegex = try NSRegularExpression(pattern: #"\bTimer\.(?:scheduledTimer|publish)\b"#)
        let repeatForeverRegex = try NSRegularExpression(pattern: #"\.repeatForever\s*\("#)
        let rawAnimRegex = try NSRegularExpression(
            pattern: #"(?:withAnimation|\.animation)\s*\(\s*\.(?:spring|easeIn|easeOut|easeInOut|linear|bouncy|smooth|snappy)"#
        )
        let legacySpringRegex = try NSRegularExpression(pattern: #"\.spring\s*\(\s*response\s*:"#)
        let nsAnimContextRegex = try NSRegularExpression(pattern: #"\bNSAnimationContext\.(?:runAnimationGroup|animate)\b"#)
        let displayLinkRegex = try NSRegularExpression(pattern: #"\bCADisplayLink\b"#)
        let innerShadowRegex = try NSRegularExpression(pattern: #"\.shadow\s*\(\s*\.inner\b"#)
        let matchedGeometryRegex = try NSRegularExpression(pattern: #"\.matchedGeometryEffect\s*\("#)
        let easeInCallRegex = try NSRegularExpression(pattern: #"(?:\bAnimation|(?<!\w))\.easeIn\s*\("#)
        let viewThatFitsRegex = try NSRegularExpression(pattern: #"\bViewThatFits\s*\("#)
        let glassContainerRegex = try NSRegularExpression(pattern: #"\bGlassEffectContainer\b"#)
        let animatableTypeRegex = try NSRegularExpression(pattern: #"\b(?:struct|class)\s+[A-Za-z_][A-Za-z0-9_]*[^;{]*:\s*[^;{]*\bAnimatable\b"#)
        let hardcodedZhTextRegex = try NSRegularExpression(pattern: #"\bText\s*\(\s*"([^"]*[\u4e00-\u9fff][^"]*)"\s*\)"#)
        let generalPBRegex = try NSRegularExpression(pattern: #"\bNSPasteboard\.general\b"#)
        let winInitRegex = try NSRegularExpression(
            pattern: #"\b(?:let|var)\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?::\s*(?:NSWindow|NSPanel)\??\s*)?=\s*(NSWindow|NSPanel)\s*\("#
        )
        let releasedFalseRegex = try NSRegularExpression(pattern: #"\b([A-Za-z_][A-Za-z0-9_]*)\??\.isReleasedWhenClosed\s*=\s*false\b"#)
        let winCloseRegex = try NSRegularExpression(pattern: #"\b([A-Za-z_][A-Za-z0-9_]*)\??\.close\s*\(\s*\)"#)
        let deferOpenRegex = try NSRegularExpression(pattern: #"\bdefer\s*\{"#)
        let topLevelTypeDeclRegex = try NSRegularExpression(
            pattern: #"^\s*(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?\s+)*(?:(?:public|internal|package|open|final|nonisolated|indirect|distributed)\s+)*(?:class|struct|enum|actor|protocol|typealias)\s+([A-Z][A-Za-z0-9_]+)\b"#
        )
        let typeHeaderRegex = try NSRegularExpression(
            pattern: #"^\s*(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?\s+)*(?:(?:public|internal|package|open|private|fileprivate|final|nonisolated|indirect|distributed)\s+)*(class|struct|enum|actor|extension)\s+(?!(?:var|let|func|subscript|override|final|static)\b)([A-Za-z_][A-Za-z0-9_.]*)"#
        )
        let fileScopedModifierRegex = try NSRegularExpression(pattern: #"\b(?:private|fileprivate)\b"#)
        let focusStateRegex = try NSRegularExpression(pattern: #"@FocusState\b"#)
        let deinitRegex = try NSRegularExpression(pattern: #"^\s*(?:isolated\s+|nonisolated\s+)?deinit\b"#)
        let monitorRegex = try NSRegularExpression(pattern: #"\b(?:addGlobalMonitorForEvents|addLocalMonitorForEvents)\b"#)
        let dispatchSourceRegex = try NSRegularExpression(
            pattern: #"\bDispatchSource(?:FileSystemObject|Read|Write|Timer|Signal|Process|MemoryPressure|MachSend|MachReceive|UserDataAdd|UserDataOr|UserDataReplace|Protocol)?\b"#
        )
        let fdIdentPattern = #"(?:fd|fileDescriptor|[A-Za-z_][A-Za-z0-9_]*(?:FD|Fd|FileDescriptor))"#
        let fdPropRegex = try NSRegularExpression(
            pattern: #"^\s*(?:@[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\))?\s+)*(?:(?:public|internal|package|open|private|fileprivate|nonisolated)\s+)*(?:let|var)\s+"#
                + fdIdentPattern
                + #"\s*(?::\s*(?:Int32|CInt|FileDescriptor)\??\s*(?:=[^=]|$)|=\s*(?:Darwin\.)?(?:open|openat|kqueue|socket|pipe)\s*\()"#
        )
        let fdAssignRegex = try NSRegularExpression(
            pattern: #"^\s*(?:self\.)?"# + fdIdentPattern + #"\s*=\s*(?:Darwin\.)?(?:open|openat|kqueue|socket|pipe)\s*\("#
        )
        let l10nKeyRegex = try NSRegularExpression(
            pattern: #"\b(?:(?:localize|text|resolveText|localizedPluginText)\s*\(|(?:displayNameKey|titleKey|summaryKey)\s*:)"#
                + #"\s*"([a-zA-Z0-9_.-]+)"(?=\s*[,)]|\s*$)"#
        )
        let flowImportRegex = try NSRegularExpression(pattern: #"^\s*import\s+WeaveFlowEngine\b"#)

        let frozenCouplings: Set<String> = []
        let networkAllowlist: Set<String> = [
            "WeavePivot/WeaveKernel/Network/PluginNetworkBroker.swift",
            "WeavePivot/WeaveServices/AppUpdateService.swift"
        ]
        let smappAllowlist: Set<String> = ["WeavePivot/App/ShellWindowController.swift"]
        let printAllowlist: Set<String> = ["WeavePivot/App/ShellSmokeHarness.swift"]
        let displayLinkAllowlist: Set<String> = [
            "WeavePivot/WeaveKernel/StageHosts/WeftPendulumPhysics.swift",
            "WeavePivot/WeaveKernel/StageHosts/IslandWukongStageOverlay.swift"
        ]
        let appCompositionRootAllowlist: Set<String> = [
            "WeavePivot/App/ApplicationController.swift",
            "WeavePivot/App/ApplicationController+PluginEcosystem.swift",
            "WeavePivot/App/ApplicationController+PluginWiring.swift",
            "WeavePivot/App/ApplicationController+FlowAndStageSync.swift",
            "WeavePivot/App/ApplicationController+SettingsAndPermissions.swift",
            "WeavePivot/App/PluginServiceBrokers.swift",
            "WeavePivot/App/ShellViews.swift",
            "WeavePivot/App/ShellSmokeHarness.swift"
        ]
        let languageNames: Set<String> = ["简体中文"]
        let safeFixtureUsers: Set<String> = [
            "alice", "bob", "charlie", "example", "fixture", "mock",
            "placeholder", "redacted", "sample", "shared", "test", "tester", "user"
        ]

        var violations: [String] = []
        let fm = FileManager.default

        func swiftFiles(under relDir: String) -> [URL] {
            let dirURL = repoRoot.appendingPathComponent(relDir, isDirectory: true)
            guard let enumerator = fm.enumerator(at: dirURL, includingPropertiesForKeys: nil) else { return [] }
            var urls: [URL] = []
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                urls.append(url)
            }
            return urls.sorted { $0.path < $1.path }
        }

        func collectTopLevelTypes(in files: [URL]) -> [String: String] {
            var symbols: [String: String] = [:]
            for fileURL in files {
                let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                guard let source = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
                let (_, _, callLines) = lexLines(source)
                var depth = 0
                for line in callLines {
                    if depth == 0 {
                        let nsLine = line as NSString
                        if let m = topLevelTypeDeclRegex.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)),
                           let r = Range(m.range(at: 1), in: line) {
                            let sym = String(line[r])
                            if symbols[sym] == nil {
                                symbols[sym] = relPath
                            }
                        }
                    }
                    for ch in line {
                        if ch == "{" { depth += 1 }
                        else if ch == "}" { depth = max(0, depth - 1) }
                    }
                }
            }
            return symbols
        }

        // 1. Load all WeavePivot/Resources/*.xcstrings catalogs and enforce L10N-01 + cross-table uniqueness
        let (xcStrings, xcDuplicates) = try TestResourceCatalogLoader.loadAllStrings(repoRoot: repoRoot)
        XCTAssertGreaterThan(xcStrings.count, 500)
        for dup in xcDuplicates {
            violations.append("[L10N-01] Duplicate localization key '\(dup.key)' in \(dup.firstFile) and \(dup.secondFile)")
        }

        for (key, entry) in xcStrings {
            let locs = entry["localizations"] as? [String: [String: Any]]
            let zh = (((locs?["zh-Hans"]?["stringUnit"] as? [String: Any])?["value"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let en = (((locs?["en"]?["stringUnit"] as? [String: Any])?["value"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if zh.isEmpty || en.isEmpty {
                violations.append("[L10N-01] String catalog missing translation for '\(key)'")
            }
        }

        // 1b. Enforce L10N-04 terminology consistency directly from docs/design/TERMINOLOGY_STANDARD.md SSOT
        let terminologyDocURL = repoRoot.appendingPathComponent("docs/design/TERMINOLOGY_STANDARD.md")
        if let termRaw = try? String(contentsOf: terminologyDocURL, encoding: .utf8),
           let startRange = termRaw.range(of: "<!-- L10N-04-RULES-START -->"),
           let endRange = termRaw.range(of: "<!-- L10N-04-RULES-END -->"),
           startRange.upperBound < endRange.lowerBound {
            var jsonBlock = String(termRaw[startRange.upperBound..<endRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if jsonBlock.hasPrefix("```json") {
                jsonBlock = String(jsonBlock.dropFirst("```json".count))
            } else if jsonBlock.hasPrefix("```") {
                jsonBlock = String(jsonBlock.dropFirst("```".count))
            }
            if jsonBlock.hasSuffix("```") {
                jsonBlock = String(jsonBlock.dropLast("```".count))
            }
            jsonBlock = jsonBlock.trimmingCharacters(in: .whitespacesAndNewlines)

            if let jsonData = jsonBlock.data(using: .utf8),
               let payload = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
               let rules = payload["rules"] as? [[String: Any]], !rules.isEmpty {
                for rule in rules {
                    guard let ruleID = rule["id"] as? String,
                          let lang = rule["lang"] as? String,
                          let pattern = rule["pattern"] as? String,
                          let canonical = rule["canonical"] as? String else {
                        violations.append("[L10N-04] Malformed rule entry in docs/design/TERMINOLOGY_STANDARD.md")
                        continue
                    }
                    let ignoreCase = (rule["ignoreCase"] as? Bool) ?? false
                    let allowKeys = Set((rule["allowKeys"] as? [String]) ?? [])
                    let options: NSRegularExpression.Options = ignoreCase ? [.caseInsensitive] : []
                    guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
                        violations.append("[L10N-04] Invalid regex '\(pattern)' in rule '\(ruleID)'")
                        continue
                    }
                    for (key, entry) in xcStrings where !allowKeys.contains(key) {
                        let locs = entry["localizations"] as? [String: [String: Any]]
                        let value = ((locs?[lang]?["stringUnit"] as? [String: Any])?["value"] as? String) ?? ""
                        guard !value.isEmpty else { continue }
                        let range = NSRange(value.startIndex..<value.endIndex, in: value)
                        if regex.firstMatch(in: value, options: [], range: range) != nil {
                            violations.append("[L10N-04] Terminology drift [\(ruleID)] in '\(key)' [\(lang)] = '\(value)' — use '\(canonical)'")
                        }
                    }
                }
            } else {
                violations.append("[L10N-04] Failed to parse L10N-04 JSON rules in docs/design/TERMINOLOGY_STANDARD.md")
            }
        } else {
            violations.append("[L10N-04] Missing docs/design/TERMINOLOGY_STANDARD.md or L10N-04 rule markers")
        }

        // 2. Scan production Swift files (BKD-01,02,04..07,09..12, MOT-01..05, L10N-02,03)
        let prodFiles = swiftFiles(under: "WeavePivot")
        XCTAssertGreaterThan(prodFiles.count, 80)

        struct PrimaryResourceInfo {
            let kind: String
            let displayName: String
            let file: String
            let line: Int
            let isFileScoped: Bool
            var hasDeinit: Bool
            var resources: [(file: String, line: Int, kind: String)]
        }
        var primaryResourceTypes: [String: PrimaryResourceInfo] = [:]
        var simpleToKeys: [String: [String]] = [:]
        var extResourceUses: [(target: String, file: String, line: Int, kind: String)] = []

        func isScalarOrUTF8Receiver(_ prefix: String) -> Bool {
            let nsPrefix = prefix as NSString
            let fullRange = NSRange(location: 0, length: nsPrefix.length)
            if scalarOrUTF8SuffixRegex.firstMatch(in: prefix, range: fullRange) != nil {
                return true
            }
            guard let idMatch = trailingIdentRegex.firstMatch(in: prefix, range: fullRange),
                  let idRange = Range(idMatch.range(at: 1), in: prefix) else {
                return false
            }
            if prefix[..<idRange.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(".") {
                return false
            }

            var scopes: [(text: String, isFuncBoundary: Bool)] = [("", false)]
            for ch in prefix {
                if ch == "{" {
                    let parentText = scopes[scopes.count - 1].text
                    let nsParent = parentText as NSString
                    let isFuncBoundary = funcBoundaryRegex.firstMatch(
                        in: parentText,
                        range: NSRange(location: 0, length: nsParent.length)
                    ) != nil
                    let lastSepIndex: String.Index? = [
                        parentText.lastIndex(of: "\n"),
                        parentText.lastIndex(of: ";"),
                        parentText.lastIndex(of: "\u{0001}"),
                    ].compactMap { $0 }.max()
                    let splitIndex = lastSepIndex.map { parentText.index(after: $0) } ?? parentText.startIndex
                    let headerTail = String(parentText[splitIndex...])
                    let nsHeader = headerTail as NSString
                    if ifWhileHeaderRegex.firstMatch(
                        in: headerTail,
                        range: NSRange(location: 0, length: nsHeader.length)
                    ) != nil {
                        scopes[scopes.count - 1].text = String(parentText[..<splitIndex])
                        scopes.append((headerTail, false))
                    } else {
                        scopes.append(("", isFuncBoundary))
                    }
                } else if ch == "}" {
                    if scopes.count > 1 {
                        _ = scopes.popLast()
                    }
                    scopes[scopes.count - 1].text.append("\u{0001}")
                } else {
                    scopes[scopes.count - 1].text.append(ch)
                }
            }

            let ident = NSRegularExpression.escapedPattern(for: String(prefix[idRange]))
            guard let declRegex = try? NSRegularExpression(pattern: #"\b(?:let|var)\s+\#(ident)\b([^;\n,]*)"#) else {
                return false
            }
            for scope in scopes.reversed() {
                let nsScope = scope.text as NSString
                if let lastDecl = declRegex.matches(
                    in: scope.text,
                    range: NSRange(location: 0, length: nsScope.length)
                ).last,
                   let rhsRange = Range(lastDecl.range(at: 1), in: scope.text) {
                    var rhs = String(scope.text[rhsRange])
                    let nsRHS = rhs as NSString
                    if let clauseMatch = trailingElseWhereRegex.firstMatch(
                        in: rhs,
                        range: NSRange(location: 0, length: nsRHS.length)
                    ),
                       let clauseRange = Range(clauseMatch.range, in: rhs) {
                        rhs.removeSubrange(clauseRange)
                    }
                    let nsCleaned = rhs as NSString
                    return strictScalarViewRHSRegex.firstMatch(
                        in: rhs,
                        range: NSRange(location: 0, length: nsCleaned.length)
                    ) != nil
                }
                if scope.isFuncBoundary {
                    break
                }
            }
            return false
        }

        for fileURL in prodFiles {
            let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            let (_, codeLines, callLines) = lexLines(source)
            let codeText = codeLines.joined(separator: "\n")
            let callText = callLines.joined(separator: "\n")
            let nsCodeText = codeText as NSString
            let nsCallText = callText as NSString

            let isPluginKit = relPath.hasPrefix("WeavePivot/WeavePluginKit/")
            let isNonUIKernel = relPath.hasPrefix("WeavePivot/WeaveKernel/") && !relPath.contains("/StageHosts/")
            let isBusinessLayer = relPath.hasPrefix("WeavePivot/App/")
                || relPath.hasPrefix("WeavePivot/Plugins/")
                || relPath.hasPrefix("WeavePivot/WeaveKernel/")
                || relPath.hasPrefix("WeavePivot/WeaveMediaUI/")
            let isAppOrPlugin = relPath.hasPrefix("WeavePivot/App/")
                || relPath.hasPrefix("WeavePivot/Plugins/")
                || relPath.hasPrefix("WeavePivot/WeaveMediaUI/")

            // BKD-10 whole-file scan on callText so multiline `NSApp\n.` is caught
            for nm in bareNSAppRegex.matches(in: callText, range: NSRange(location: 0, length: nsCallText.length)) {
                if let r = Range(nm.range, in: callText) {
                    let lineNo = callText[..<r.lowerBound].reduce(into: 1) { if $1 == "\n" { $0 += 1 } }
                    violations.append("[BKD-10] \(relPath):\(lineNo) Bare NSApp. / NSApp!. forbidden; use NSApp?.")
                }
            }

            // BKD-11 whole-file scan for multiline `.contains("\n")` / `.contains(where:)`
            if nsCodeText.length > 0 {
                var seenOffsets: Set<Int> = []
                for rx in [crlfContainsDirectRegex, crlfContainsWhereRegex] {
                    for cm in rx.matches(in: codeText, range: NSRange(location: 0, length: nsCodeText.length)) {
                        guard let matchRange = Range(cm.range, in: codeText) else { continue }
                        let charOffset = codeText.distance(from: codeText.startIndex, to: matchRange.lowerBound)
                        guard !seenOffsets.contains(charOffset), charOffset < callText.count else { continue }
                        let callPos = callText.index(callText.startIndex, offsetBy: charOffset)
                        guard callText[callPos] == "." else { continue }
                        let prefix = String(callText[..<callPos])
                        if !isScalarOrUTF8Receiver(prefix) {
                            seenOffsets.insert(charOffset)
                            let lineNo = codeText[..<matchRange.lowerBound].reduce(into: 1) { if $1 == "\n" { $0 += 1 } }
                            violations.append("[BKD-11] \(relPath):\(lineNo) Swift String .contains(\"\\r\")/(\"\\n\") fails on CRLF")
                        }
                    }
                }
            }

            // Collect same-file extension `: View` conformances for BKD-09
            var viewExtensions: Set<String> = []
            var extHeaderBuf: [String] = []
            var collectingExtHeader = false
            for callLine in callLines {
                let nsLine = callLine as NSString
                if !collectingExtHeader {
                    if let m = typeHeaderRegex.firstMatch(in: callLine, range: NSRange(location: 0, length: nsLine.length)),
                       let kRange = Range(m.range(at: 1), in: callLine),
                       let nRange = Range(m.range(at: 2), in: callLine),
                       callLine[kRange] == "extension" {
                        let name = String(callLine[nRange]).split(separator: ".").last.map(String.init) ?? ""
                        if let braceIdx = callLine.firstIndex(of: "{") {
                            if headerConformsToView(String(callLine[..<braceIdx])) {
                                viewExtensions.insert(name)
                            }
                        } else {
                            extHeaderBuf = [callLine]
                            collectingExtHeader = true
                        }
                    }
                } else {
                    extHeaderBuf.append(callLine)
                    if let braceIdx = callLine.firstIndex(of: "{") {
                        let firstLine = extHeaderBuf[0]
                        let full = (extHeaderBuf.dropLast() + [String(callLine[..<braceIdx])]).joined(separator: "\n")
                        if let m = typeHeaderRegex.firstMatch(in: firstLine, range: NSRange(location: 0, length: (firstLine as NSString).length)),
                           let nRange = Range(m.range(at: 2), in: firstLine),
                           headerConformsToView(full) {
                            viewExtensions.insert(String(firstLine[nRange]).split(separator: ".").last.map(String.init) ?? "")
                        }
                        extHeaderBuf = []
                        collectingExtHeader = false
                    }
                }
            }

            var focusDepth = 0
            var focusStack: [(depth: Int, kind: String, name: String, isView: Bool)] = []
            var pendingFocusHdr: (kind: String, name: String, lines: [String])?

            var resDepth = 0
            var resStack: [(depth: Int, kind: String, qual: String, simple: String, startLine: Int, hasDeinit: Bool, resources: [(String, Int, String)], isFileScoped: Bool)] = []
            var pendingResHdr: (kind: String, qual: String, simple: String, startLine: Int, isFileScoped: Bool)?
            var animatableDepthStack: [Int] = []
            var animatablePending = false
            var animatableBraceDepth = 0
            let isStageHost = relPath.hasPrefix("WeavePivot/WeaveKernel/StageHosts/")

            for (idx, callLine) in callLines.enumerated() {
                let lineNo = idx + 1
                let codeLine = idx < codeLines.count ? codeLines[idx] : callLine
                let nsCall = callLine as NSString
                let callRange = NSRange(location: 0, length: nsCall.length)
                let nsCode = codeLine as NSString
                let codeRange = NSRange(location: 0, length: nsCode.length)

                // BKD-09 header tracking + left-to-right brace/@FocusState order
                if pendingFocusHdr == nil {
                    if let m = typeHeaderRegex.firstMatch(in: callLine, range: callRange),
                       let kRange = Range(m.range(at: 1), in: callLine),
                       let nRange = Range(m.range(at: 2), in: callLine) {
                        let kind = String(callLine[kRange])
                        let name = String(callLine[nRange]).split(separator: ".").last.map(String.init) ?? ""
                        pendingFocusHdr = (kind, name, [callLine])
                    }
                } else {
                    pendingFocusHdr?.lines.append(callLine)
                }

                enum FocusLineEventKind { case openBrace, closeBrace, focusState }
                var focusEvents: [(pos: Int, kind: FocusLineEventKind)] = []
                for pos in 0..<nsCall.length {
                    let u = nsCall.character(at: pos)
                    if u == 0x7B {
                        focusEvents.append((pos, .openBrace))
                    } else if u == 0x7D {
                        focusEvents.append((pos, .closeBrace))
                    }
                }
                for fm in focusStateRegex.matches(in: callLine, range: callRange) {
                    focusEvents.append((fm.range.location, .focusState))
                }
                focusEvents.sort { $0.pos < $1.pos }

                for ev in focusEvents {
                    switch ev.kind {
                    case .openBrace:
                        focusDepth += 1
                        if let pending = pendingFocusHdr {
                            let prefixOnCurrentLine = nsCall.substring(to: ev.pos)
                            let joinedBeforeBrace = (pending.lines.dropLast() + [prefixOnCurrentLine]).joined(separator: "\n")
                            let isView = headerConformsToView(joinedBeforeBrace) || viewExtensions.contains(pending.name)
                            focusStack.append((focusDepth, pending.kind, pending.name, isView))
                            pendingFocusHdr = nil
                        }
                    case .closeBrace:
                        while let last = focusStack.last, last.depth == focusDepth {
                            focusStack.removeLast()
                        }
                        focusDepth = max(0, focusDepth - 1)
                    case .focusState:
                        let enclosing = focusStack.last
                        let isView = enclosing.map { $0.isView || viewExtensions.contains($0.name) } ?? false
                        if !isView {
                            violations.append("[BKD-09] \(relPath):\(lineNo) @FocusState inside non-View type")
                        }
                    }
                }

                // BKD-12 header & resource tracking
                if pendingResHdr == nil {
                    if let m = typeHeaderRegex.firstMatch(in: callLine, range: callRange),
                       let kRange = Range(m.range(at: 1), in: callLine),
                       let nRange = Range(m.range(at: 2), in: callLine) {
                        let kind = String(callLine[kRange])
                        let rawName = String(callLine[nRange])
                        let simple = rawName.split(separator: ".").last.map(String.init) ?? rawName
                        let headerPrefix = nsCall.substring(to: m.range(at: 1).location)
                        let ownFileScoped = fileScopedModifierRegex.firstMatch(
                            in: headerPrefix,
                            range: NSRange(location: 0, length: (headerPrefix as NSString).length)
                        ) != nil
                        let outerFileScoped = resStack.contains { $0.kind != "extension" && $0.isFileScoped }
                        let isFileScoped = (kind != "extension") && (ownFileScoped || outerFileScoped)
                        let qual: String
                        if kind == "extension" {
                            qual = rawName
                        } else {
                            let outer = resStack.filter { $0.kind != "extension" }.map(\.simple)
                            qual = (outer + [simple]).joined(separator: ".")
                        }
                        pendingResHdr = (kind, qual, simple, lineNo, isFileScoped)
                    }
                }

                if let topIdx = resStack.indices.last {
                    let top = resStack[topIdx]
                    if resDepth == top.depth && deinitRegex.firstMatch(in: callLine, range: callRange) != nil {
                        if top.kind == "extension" {
                            violations.append("[BKD-12] \(relPath):\(lineNo) deinit inside extension for '\(top.qual)'")
                        } else if top.kind == "class" || top.kind == "actor" {
                            resStack[topIdx].hasDeinit = true
                        }
                    }
                    if resDepth == top.depth && (top.kind == "class" || top.kind == "actor"),
                       fdPropRegex.firstMatch(in: callLine, range: callRange) != nil {
                        resStack[topIdx].resources.append((relPath, lineNo, "stored POSIX FD"))
                    }
                    var foundResource: String?
                    if monitorRegex.firstMatch(in: callLine, range: callRange) != nil {
                        foundResource = "NSEvent monitor"
                    } else if dispatchSourceRegex.firstMatch(in: callLine, range: callRange) != nil {
                        foundResource = "DispatchSource"
                    } else if fdAssignRegex.firstMatch(in: callLine, range: callRange) != nil {
                        foundResource = "POSIX FD assignment"
                    }
                    if let foundResource {
                        if top.kind == "extension" {
                            extResourceUses.append((top.qual, relPath, lineNo, foundResource))
                        } else if top.kind == "class" || top.kind == "actor" {
                            resStack[topIdx].resources.append((relPath, lineNo, foundResource))
                        }
                    }
                }

                for ch in callLine {
                    if ch == "{" {
                        resDepth += 1
                        if let pending = pendingResHdr {
                            resStack.append((resDepth, pending.kind, pending.qual, pending.simple, pending.startLine, false, [], pending.isFileScoped))
                            pendingResHdr = nil
                        }
                    } else if ch == "}" {
                        while let last = resStack.last, last.depth == resDepth {
                            let popped = resStack.removeLast()
                            if popped.kind == "class" || popped.kind == "actor" {
                                let key = popped.isFileScoped ? "\(relPath)::\(popped.qual)" : popped.qual
                                var info = primaryResourceTypes[key] ?? PrimaryResourceInfo(
                                    kind: popped.kind,
                                    displayName: popped.qual,
                                    file: relPath,
                                    line: popped.startLine,
                                    isFileScoped: popped.isFileScoped,
                                    hasDeinit: false,
                                    resources: []
                                )
                                if popped.hasDeinit { info.hasDeinit = true }
                                info.resources.append(contentsOf: popped.resources)
                                primaryResourceTypes[key] = info
                                if simpleToKeys[popped.simple]?.contains(key) != true {
                                    simpleToKeys[popped.simple, default: []].append(key)
                                }
                            }
                        }
                        resDepth = max(0, resDepth - 1)
                    }
                }

                if nsCall.length > 0 {
                    if animatableTypeRegex.firstMatch(in: callLine, range: callRange) != nil {
                        animatablePending = true
                    }
                    for ch in callLine {
                        if ch == "{" {
                            animatableBraceDepth += 1
                            if animatablePending {
                                animatableDepthStack.append(animatableBraceDepth)
                                animatablePending = false
                            }
                        } else if ch == "}" {
                            while let last = animatableDepthStack.last, last == animatableBraceDepth {
                                animatableDepthStack.removeLast()
                            }
                            animatableBraceDepth = max(0, animatableBraceDepth - 1)
                        }
                    }
                    if isPluginKit && uiImportRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[BKD-01] \(relPath):\(lineNo) UI/AppKit import in WeavePluginKit")
                    }
                    if isNonUIKernel && uiImportRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[BKD-02] \(relPath):\(lineNo) UI/AppKit import in non-UI WeaveKernel")
                    }
                    if !networkAllowlist.contains(relPath) && networkRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[BKD-04] \(relPath):\(lineNo) Unapproved networking API")
                    }
                    if privateRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[BKD-05] \(relPath):\(lineNo) Private/dynamic API probe")
                    }
                    if !smappAllowlist.contains(relPath) && smappRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[BKD-06] \(relPath):\(lineNo) Unapproved SMAppService (only ShellWindowController.swift allowed per ADR-028)")
                    }
                    if !printAllowlist.contains(relPath) && rawPrintRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[BKD-07] \(relPath):\(lineNo) Raw print/NSLog in production code")
                    }
                    if asyncCanvasRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-01] \(relPath):\(lineNo) Canvas(rendersAsynchronously: true) forbidden")
                    }
                    if timelineRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-02] \(relPath):\(lineNo) TimelineView forbidden")
                    }
                    if timerRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-03] \(relPath):\(lineNo) Timer.scheduledTimer/publish forbidden")
                    }
                    if isBusinessLayer && repeatForeverRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-04] \(relPath):\(lineNo) .repeatForever forbidden in business layer")
                    }
                    if isAppOrPlugin && rawAnimRegex.firstMatch(in: callLine, range: callRange) != nil {
                        let start = max(0, idx - 4)
                        let window = callLines[start...idx].joined(separator: "\n")
                        if !window.contains("reduceMotion") && !callLine.contains("JadeMotion.resolve") {
                            violations.append("[MOT-05] \(relPath):\(lineNo) Unguarded raw SwiftUI animation")
                        }
                    }
                    if legacySpringRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-06] \(relPath):\(lineNo) Legacy .spring(response:dampingFraction:) forbidden")
                    }
                    if relPath.hasPrefix("WeavePivot/DesignSystem/Jade/") && nsAnimContextRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-07] \(relPath):\(lineNo) NSAnimationContext floating-panel animation forbidden in DesignSystem/Jade")
                    }
                    if !displayLinkAllowlist.contains(relPath) && displayLinkRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-07] \(relPath):\(lineNo) Unapproved CADisplayLink outside auto-sleeping physics allowlist")
                    }
                    if innerShadowRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-08] \(relPath):\(lineNo) .shadow(.inner) forbidden (MOTION_STANDARD V3.0)")
                    }
                    if !animatableDepthStack.isEmpty && glassContainerRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-09] \(relPath):\(lineNo) Animatable GlassEffectContainer host forbidden (MOTION_STANDARD V3.0)")
                    }
                    if matchedGeometryRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-10] \(relPath):\(lineNo) .matchedGeometryEffect forbidden (MOTION_STANDARD V3.0)")
                    }
                    if easeInCallRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-11] \(relPath):\(lineNo) SwiftUI .easeIn(...) forbidden (MOTION_STANDARD V3.0)")
                    }
                    if isStageHost && viewThatFitsRegex.firstMatch(in: callLine, range: callRange) != nil {
                        violations.append("[MOT-12] \(relPath):\(lineNo) ViewThatFits forbidden in StageHosts (MOTION_STANDARD V3.0)")
                    }
                }

                if nsCode.length > 0 {
                    if isAppOrPlugin {
                        for match in hardcodedZhTextRegex.matches(in: codeLine, range: codeRange) {
                            if let r = Range(match.range(at: 1), in: codeLine), !languageNames.contains(String(codeLine[r])) {
                                violations.append("[L10N-03] \(relPath):\(lineNo) Hardcoded Chinese Text literal")
                            }
                        }
                    }
                    for match in l10nKeyRegex.matches(in: codeLine, range: codeRange) {
                        if let r = Range(match.range(at: 1), in: codeLine) {
                            let key = String(codeLine[r])
                            if xcStrings[key] == nil {
                                violations.append("[L10N-02] \(relPath):\(lineNo) Missing localization key '\(key)'")
                            }
                        }
                    }
                }
            }
        }

        // Finalize BKD-12 across extension resource owners
        for use in extResourceUses {
            let matched: [String]
            let sameFileKey = "\(use.file)::\(use.target)"
            if primaryResourceTypes[sameFileKey] != nil {
                matched = [sameFileKey]
            } else if primaryResourceTypes[use.target] != nil {
                matched = [use.target]
            } else {
                let simple = use.target.split(separator: ".").last.map(String.init) ?? use.target
                let candidates = simpleToKeys[simple] ?? []
                let sameFile = candidates.filter { primaryResourceTypes[$0]?.file == use.file }
                if !sameFile.isEmpty {
                    matched = sameFile
                } else {
                    let nonFileScoped = candidates.filter { primaryResourceTypes[$0]?.isFileScoped == false }
                    if nonFileScoped.count <= 1 {
                        matched = nonFileScoped
                    } else {
                        let extDir = URL(fileURLWithPath: use.file).deletingLastPathComponent().path
                        let sameDir = nonFileScoped.filter { key in
                            guard let f = primaryResourceTypes[key]?.file else { return false }
                            return URL(fileURLWithPath: f).deletingLastPathComponent().path == extDir
                        }
                        matched = sameDir.isEmpty ? [nonFileScoped[0]] : sameDir
                    }
                }
            }
            for key in matched {
                primaryResourceTypes[key]?.resources.append((use.file, use.line, use.kind))
            }
        }
        for (_, info) in primaryResourceTypes.sorted(by: { $0.key < $1.key }) {
            if let first = info.resources.first, !info.hasDeinit {
                violations.append("[BKD-12] \(first.file):\(first.line) \(info.kind) '\(info.displayName)' holds \(first.kind) without primary deinit/isolated deinit")
            }
        }

        // 3. Cross-plugin symbol coupling ratchet (BKD-03, upgraded with attributes & typealias)
        let pluginsRoot = repoRoot.appendingPathComponent("WeavePivot/Plugins", isDirectory: true)
        let pluginDirs = try fm.contentsOfDirectory(at: pluginsRoot, includingPropertiesForKeys: [.isDirectoryKey])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        var pluginTypes: [String: Set<String>] = [:]
        for dir in pluginDirs {
            pluginTypes[dir.lastPathComponent] = Set(collectTopLevelTypes(in: swiftFiles(under: "WeavePivot/Plugins/\(dir.lastPathComponent)")).keys)
        }
        for dir in pluginDirs {
            let dirName = dir.lastPathComponent
            let others = pluginTypes.filter { $0.key != dirName }
            for fileURL in swiftFiles(under: "WeavePivot/Plugins/\(dirName)") {
                let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                let (_, _, callLines) = lexLines(try String(contentsOf: fileURL, encoding: .utf8))
                let joined = callLines.joined(separator: "\n")
                let ns = joined as NSString
                let fullRange = NSRange(location: 0, length: ns.length)
                for (owner, types) in others {
                    for sym in types {
                        let symRegex = try NSRegularExpression(pattern: "\\b\(NSRegularExpression.escapedPattern(for: sym))\\b")
                        if symRegex.firstMatch(in: joined, range: fullRange) != nil {
                            let token = "\(dirName)/\(fileURL.lastPathComponent)->\(owner).\(sym)"
                            if !frozenCouplings.contains(token) {
                                violations.append("[BKD-03] \(relPath): New cross-plugin coupling: \(token)")
                            }
                        }
                    }
                }
            }
        }

        // 4. Cross-layer architecture boundaries (BKD-08)
        let flowFiles = swiftFiles(under: "WeavePivot/WeaveKernel/FlowEngine")
        let stageFiles = swiftFiles(under: "WeavePivot/WeaveKernel/StageHosts")
        let allPluginFiles = swiftFiles(under: "WeavePivot/Plugins")
        let mediaFiles = swiftFiles(under: "WeavePivot/WeaveMediaUI")
        let appFiles = swiftFiles(under: "WeavePivot/App")

        let flowSyms = collectTopLevelTypes(in: flowFiles)
        let stageSyms = collectTopLevelTypes(in: stageFiles)
        let pluginSyms = collectTopLevelTypes(in: allPluginFiles)
        let mediaSyms = collectTopLevelTypes(in: mediaFiles)
        let appSyms = collectTopLevelTypes(in: appFiles)

        func scanLayerBoundary(
            files: [URL],
            forbiddenSyms: [String: String],
            label: String,
            extraImportRegex: NSRegularExpression? = nil,
            allowlist: Set<String> = []
        ) throws {
            let symRegex: NSRegularExpression?
            if forbiddenSyms.isEmpty {
                symRegex = nil
            } else {
                let pattern = "\\b(" + forbiddenSyms.keys.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")\\b"
                symRegex = try NSRegularExpression(pattern: pattern)
            }
            for fileURL in files {
                let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                if allowlist.contains(relPath) { continue }
                let (_, _, callLines) = lexLines(try String(contentsOf: fileURL, encoding: .utf8))
                for (idx, line) in callLines.enumerated() {
                    let nsLine = line as NSString
                    if nsLine.length == 0 { continue }
                    let range = NSRange(location: 0, length: nsLine.length)
                    if let extraImportRegex, extraImportRegex.firstMatch(in: line, range: range) != nil {
                        violations.append("[BKD-08] \(relPath):\(idx + 1) \(label): forbidden module import")
                    }
                    if let symRegex {
                        for m in symRegex.matches(in: line, range: range) {
                            let sym = nsLine.substring(with: m.range(at: 1))
                            violations.append("[BKD-08] \(relPath):\(idx + 1) \(label): forbidden reference to '\(sym)' (\(forbiddenSyms[sym] ?? ""))")
                        }
                    }
                }
            }
        }

        var mediaForbidden: [String: String] = [:]
        for dict in [flowSyms, stageSyms, pluginSyms, appSyms] {
            for (sym, owner) in dict where mediaSyms[sym] == nil {
                mediaForbidden[sym] = owner
            }
        }
        if mediaSyms["WeaveFlowEngine"] == nil {
            mediaForbidden["WeaveFlowEngine"] = "Package.swift:WeaveFlowEngine"
        }
        try scanLayerBoundary(files: mediaFiles, forbiddenSyms: mediaForbidden, label: "WeaveMediaUI boundary", extraImportRegex: flowImportRegex)

        let appForbidden = pluginSyms.filter { appSyms[$0.key] == nil }
        try scanLayerBoundary(files: appFiles, forbiddenSyms: appForbidden, label: "Non-composition-root App->Plugins", allowlist: appCompositionRootAllowlist)

        let stageUnique = stageSyms.filter { pluginSyms[$0.key] == nil }
        try scanLayerBoundary(files: allPluginFiles, forbiddenSyms: stageUnique, label: "Plugins->StageHosts")

        // 5. Scan test files (TST-01, TST-02 with full brace scope for NSWindow & NSPanel)
        final class WindowTrack {
            let kind: String
            var safe = false
            init(kind: String) { self.kind = kind }
        }
        final class BraceScope {
            var vars: [String: WindowTrack] = [:]
            let isDefer: Bool
            var deferredCloses: [(track: WindowTrack, name: String, line: Int, snippet: String)] = []
            init(isDefer: Bool) { self.isDefer = isDefer }
        }

        for fileURL in swiftFiles(under: "Tests") {
            let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
            let (rawLines, _, callLines) = lexLines(try String(contentsOf: fileURL, encoding: .utf8))
            var scopes = [BraceScope(isDefer: false)]

            func findTrack(_ name: String) -> WindowTrack? {
                for sc in scopes.reversed() {
                    if let hit = sc.vars[name] { return hit }
                }
                return nil
            }
            func flush(_ sc: BraceScope) {
                for closeHit in sc.deferredCloses where !closeHit.track.safe {
                    violations.append("[TST-02] \(relPath):\(closeHit.line) Raw \(closeHit.track.kind) '\(closeHit.name).close()' without isReleasedWhenClosed = false")
                }
            }

            for (idx, line) in callLines.enumerated() {
                let lineNo = idx + 1
                let nsLine = line as NSString
                if nsLine.length == 0 { continue }
                let fullRange = NSRange(location: 0, length: nsLine.length)
                if generalPBRegex.firstMatch(in: line, range: fullRange) != nil {
                    violations.append("[TST-01] \(relPath):\(lineNo) Tests must not touch the shared general pasteboard")
                }

                let deferBracePositions = Set(deferOpenRegex.matches(in: line, range: fullRange).map { $0.range.location + $0.range.length - 1 })
                enum LineEventKind { case deferOpen, openBrace, closeBrace, winInit(String, String), releasedFalse(String), winClose(String) }
                var events: [(pos: Int, kind: LineEventKind)] = []
                for pos in 0..<nsLine.length {
                    let u = nsLine.character(at: pos)
                    if u == 0x7B {
                        events.append((pos, deferBracePositions.contains(pos) ? .deferOpen : .openBrace))
                    } else if u == 0x7D {
                        events.append((pos, .closeBrace))
                    }
                }
                for im in winInitRegex.matches(in: line, range: fullRange) {
                    let varName = nsLine.substring(with: im.range(at: 1))
                    let clsName = nsLine.substring(with: im.range(at: 2))
                    events.append((im.range.location, .winInit(varName, clsName)))
                }
                for rm in releasedFalseRegex.matches(in: line, range: fullRange) {
                    events.append((rm.range.location, .releasedFalse(nsLine.substring(with: rm.range(at: 1)))))
                }
                for cm in winCloseRegex.matches(in: line, range: fullRange) {
                    events.append((cm.range.location, .winClose(nsLine.substring(with: cm.range(at: 1)))))
                }
                events.sort { $0.pos < $1.pos }

                for ev in events {
                    switch ev.kind {
                    case .winInit(let varName, let clsName):
                        scopes.last?.vars[varName] = WindowTrack(kind: clsName)
                    case .releasedFalse(let varName):
                        findTrack(varName)?.safe = true
                    case .deferOpen:
                        scopes.append(BraceScope(isDefer: true))
                    case .openBrace:
                        scopes.append(BraceScope(isDefer: false))
                    case .closeBrace:
                        if scopes.count > 1, let popped = scopes.popLast() {
                            flush(popped)
                        }
                    case .winClose(let varName):
                        if let track = findTrack(varName) {
                            if let firstDeferIdx = scopes.firstIndex(where: \.isDefer) {
                                let parentIdx = max(0, firstDeferIdx - 1)
                                let rawSnippet = idx < rawLines.count ? rawLines[idx].trimmingCharacters(in: .whitespaces) : line
                                scopes[parentIdx].deferredCloses.append((track, varName, lineNo, rawSnippet))
                            } else if !track.safe {
                                violations.append("[TST-02] \(relPath):\(lineNo) Raw \(track.kind) '\(varName).close()' without isReleasedWhenClosed = false")
                            }
                        }
                    }
                }
            }
            while let popped = scopes.popLast() {
                flush(popped)
            }
        }

        // 6. PRJ-01: SwiftPM 15-module linkage (6 core + 9 isolated plugins) + Xcode 16+ synchronized-group / source sync in project.pbxproj
        let canonicalPluginSPMProducts = [
            "WeaveArchiveConvertPlugin",
            "WeaveCalendarPlugin",
            "WeaveCapturePlugin",
            "WeaveClipboardPlugin",
            "WeaveDeskPlugin",
            "WeaveFlowPlugin",
            "WeaveMediaControlPlugin",
            "WeaveMenuBarPlugin",
            "WeaveQuickNotePlugin",
            "WeaveZhiweiPlugin",
        ]
        let canonicalSPMProducts = [
            "WeavePluginKit",
            "WeaveKernelCore",
            "WeaveServices",
            "WeaveFlowEngine",
            "WeaveDesignSystem",
            "WeaveMediaUI",
        ] + canonicalPluginSPMProducts
        let canonicalSPMTargetDirs: [(String, String)] = [
            ("WeavePluginKit", "WeavePivot/WeavePluginKit"),
            ("WeaveKernelCore", "WeavePivot/WeaveKernel"),
            ("WeaveServices", "WeavePivot/WeaveServices"),
            ("WeaveFlowEngine", "WeavePivot/WeaveKernel/FlowEngine"),
            ("WeaveDesignSystem", "WeavePivot/DesignSystem"),
            ("WeaveMediaUI", "WeavePivot/WeaveMediaUI"),
            ("WeaveArchiveConvertPlugin", "WeavePivot/Plugins/ArchiveConvertPlugin"),
            ("WeaveCalendarPlugin", "WeavePivot/Plugins/CalendarPlugin"),
            ("WeaveCapturePlugin", "WeavePivot/Plugins/CapturePlugin"),
            ("WeaveClipboardPlugin", "WeavePivot/Plugins/ClipboardPlugin"),
            ("WeaveDeskPlugin", "WeavePivot/Plugins/DeskPlugin"),
            ("WeaveFlowPlugin", "WeavePivot/Plugins/FlowPlugin"),
            ("WeaveMediaControlPlugin", "WeavePivot/Plugins/MediaControlPlugin"),
            ("WeaveMenuBarPlugin", "WeavePivot/Plugins/MenuBarPlugin"),
            ("WeaveQuickNotePlugin", "WeavePivot/Plugins/QuickNotePlugin"),
            ("WeaveZhiweiPlugin", "WeavePivot/Plugins/ZhiweiPlugin"),
        ]
        let spmPathPrefixes = canonicalSPMTargetDirs.map { $0.1 + "/" }
        func isSPMOwnedPath(_ relPath: String) -> Bool {
            if relPath.hasPrefix("WeavePivot/WeaveKernel/StageHosts/") {
                return false
            }
            return spmPathPrefixes.contains { relPath.hasPrefix($0) }
        }

        let pkgURL = repoRoot.appendingPathComponent("Package.swift")
        if !fm.fileExists(atPath: pkgURL.path) {
            violations.append("[PRJ-01] Missing Package.swift at repository root")
        } else {
            let pkgText = try String(contentsOf: pkgURL, encoding: .utf8)
            let nsPkg = pkgText as NSString
            let pkgFullRange = NSRange(location: 0, length: nsPkg.length)
            for prodName in canonicalSPMProducts {
                let libRegex = try NSRegularExpression(
                    pattern: #"\.library\s*\(\s*name:\s*""# + NSRegularExpression.escapedPattern(for: prodName) + #"""#
                )
                if libRegex.firstMatch(in: pkgText, range: pkgFullRange) == nil {
                    violations.append("[PRJ-01] Package.swift does not declare canonical library product '\(prodName)'")
                }
            }
            for (targetName, relDir) in canonicalSPMTargetDirs {
                var isDir: ObjCBool = false
                if !fm.fileExists(atPath: repoRoot.appendingPathComponent(relDir).path, isDirectory: &isDir) || !isDir.boolValue {
                    violations.append("[PRJ-01] SwiftPM target directory '\(relDir)' for '\(targetName)' missing on disk")
                }
            }
            let pluginProductSet = Set(canonicalPluginSPMProducts)
            let depQuotedRegex = try NSRegularExpression(pattern: #""([A-Za-z0-9_]+)""#)
            for pluginName in canonicalPluginSPMProducts {
                let targetDepRegex = try NSRegularExpression(
                    pattern: #"\.target\s*\(\s*name:\s*""# + NSRegularExpression.escapedPattern(for: pluginName) + #"[\s\S]*?dependencies:\s*\[([^\]]*)\]"#
                )
                if let match = targetDepRegex.firstMatch(in: pkgText, range: pkgFullRange) {
                    let depsBlock = nsPkg.substring(with: match.range(at: 1))
                    let nsDeps = depsBlock as NSString
                    for dm in depQuotedRegex.matches(in: depsBlock, range: NSRange(location: 0, length: nsDeps.length)) {
                        let dep = nsDeps.substring(with: dm.range(at: 1))
                        if pluginProductSet.contains(dep) {
                            violations.append("[PRJ-01] Package.swift plugin target '\(pluginName)' must not depend on sibling plugin '\(dep)'")
                        }
                    }
                }
            }
        }

        let pbxURL = repoRoot.appendingPathComponent("WeavePivot.xcodeproj/project.pbxproj")
        let pbxData = try Data(contentsOf: pbxURL)
        let pbxRoot = try XCTUnwrap(PropertyListSerialization.propertyList(from: pbxData, format: nil) as? [String: Any])
        let pbxObjects = try XCTUnwrap(pbxRoot["objects"] as? [String: [String: Any]])
        let rootObjectID = try XCTUnwrap(pbxRoot["rootObject"] as? String)
        let rootProj = try XCTUnwrap(pbxObjects[rootObjectID])
        let mainGroupID = try XCTUnwrap(rootProj["mainGroup"] as? String)

        var localPkgRefs: Set<String> = []
        for refID in (rootProj["packageReferences"] as? [String]) ?? [] {
            if let refObj = pbxObjects[refID],
               (refObj["isa"] as? String) == "XCLocalSwiftPackageReference",
               let relPath = refObj["relativePath"] as? String,
               ["", ".", "./"].contains(relPath.trimmingCharacters(in: .whitespaces)) {
                localPkgRefs.insert(refID)
            }
        }
        if localPkgRefs.isEmpty {
            violations.append("[PRJ-01] PBXProject.packageReferences missing XCLocalSwiftPackageReference ('.' or '')")
        }

        func normPosix(_ raw: String) -> String {
            let parts = raw.split(separator: "/").map(String.init)
            var stack: [String] = []
            for part in parts where part != "." && !part.isEmpty {
                if part == ".." {
                    if !stack.isEmpty { stack.removeLast() }
                } else {
                    stack.append(part)
                }
            }
            return stack.joined(separator: "/")
        }

        var resolvedSwiftRefs: [String: String] = [:]
        var resolvedSyncRoots: [String: String] = [:]
        var syncRootExceptions: [String: Set<String>] = [:]
        func walkGroup(_ gid: String, prefix: String) {
            guard let grp = pbxObjects[gid] else { return }
            let st = (grp["sourceTree"] as? String) ?? "<group>"
            let gpath = grp["path"] as? String
            var cur = prefix
            if st == "SOURCE_ROOT" {
                cur = (gpath.map { normPosix($0) }) ?? ""
            } else if let gpath, !gpath.isEmpty {
                cur = cur.isEmpty ? normPosix(gpath) : normPosix(cur + "/" + gpath)
            }
            for cid in (grp["children"] as? [String]) ?? [] {
                guard let child = pbxObjects[cid], let isa = child["isa"] as? String else { continue }
                if isa == "PBXGroup" {
                    walkGroup(cid, prefix: cur)
                } else if isa == "PBXFileSystemSynchronizedRootGroup" {
                    let sp = (child["path"] as? String) ?? ""
                    let sst = (child["sourceTree"] as? String) ?? "<group>"
                    let relSync = sst == "SOURCE_ROOT"
                        ? normPosix(sp)
                        : (cur.isEmpty ? normPosix(sp) : (sp.isEmpty ? normPosix(cur) : normPosix(cur + "/" + sp)))
                    resolvedSyncRoots[cid] = relSync
                    for excID in (child["exceptions"] as? [String]) ?? [] {
                        if let excObj = pbxObjects[excID],
                           (excObj["isa"] as? String) == "PBXFileSystemSynchronizedBuildFileExceptionSet",
                           let excTarget = excObj["target"] as? String {
                            let mapKey = "\(cid)::\(excTarget)"
                            for member in (excObj["membershipExceptions"] as? [String]) ?? [] {
                                let fullExc = relSync.isEmpty ? normPosix(member) : normPosix(relSync + "/" + member)
                                syncRootExceptions[mapKey, default: []].insert(fullExc)
                            }
                        }
                    }
                } else if isa == "PBXFileReference", let fp = child["path"] as? String, fp.hasSuffix(".swift") {
                    let fst = (child["sourceTree"] as? String) ?? "<group>"
                    let rel = fst == "SOURCE_ROOT" ? normPosix(fp) : (cur.isEmpty ? normPosix(fp) : normPosix(cur + "/" + fp))
                    resolvedSwiftRefs[cid] = rel
                }
            }
        }
        walkGroup(mainGroupID, prefix: "")

        var targetCompiledPaths: [String: Set<String>] = [:]
        var targetPkgDeps: [String: [(depID: String, pkgRef: String, productName: String)]] = [:]
        var targetFwProductRefs: [String: Set<String>] = [:]
        for tid in (rootProj["targets"] as? [String]) ?? [] {
            guard let targetObj = pbxObjects[tid],
                  (targetObj["isa"] as? String) == "PBXNativeTarget",
                  let tname = targetObj["name"] as? String else { continue }
            var deps: [(String, String, String)] = []
            for depID in (targetObj["packageProductDependencies"] as? [String]) ?? [] {
                if let depObj = pbxObjects[depID], (depObj["isa"] as? String) == "XCSwiftPackageProductDependency" {
                    deps.append((depID, (depObj["package"] as? String) ?? "", (depObj["productName"] as? String) ?? ""))
                } else {
                    deps.append((depID, "", "<invalid:\(depID)>"))
                }
            }
            targetPkgDeps[tname] = deps

            var fwRefs: Set<String> = []
            var compiledPaths: Set<String>? = nil
            for bpid in (targetObj["buildPhases"] as? [String]) ?? [] {
                guard let bp = pbxObjects[bpid], let isa = bp["isa"] as? String else { continue }
                if isa == "PBXSourcesBuildPhase" {
                    var paths: Set<String> = []
                    for bfid in (bp["files"] as? [String]) ?? [] {
                        guard let bf = pbxObjects[bfid], let fref = bf["fileRef"] as? String else { continue }
                        if let resolved = resolvedSwiftRefs[fref] {
                            paths.insert(resolved)
                        } else if let fobj = pbxObjects[fref], let fpath = fobj["path"] as? String, fpath.hasSuffix(".swift") {
                            paths.insert("<unresolved>:\(fpath)")
                        }
                    }
                    compiledPaths = paths
                } else if isa == "PBXFrameworksBuildPhase" {
                    for bfid in (bp["files"] as? [String]) ?? [] {
                        if let bf = pbxObjects[bfid], let pref = bf["productRef"] as? String {
                            fwRefs.insert(pref)
                        }
                    }
                }
            }
            targetFwProductRefs[tname] = fwRefs

            let syncGroupIDs = (targetObj["fileSystemSynchronizedGroups"] as? [String]) ?? []
            if !syncGroupIDs.isEmpty {
                var paths = compiledPaths ?? []
                for srid in syncGroupIDs {
                    guard let syncRel = resolvedSyncRoots[srid], !syncRel.isEmpty else {
                        violations.append("[PRJ-01] Target '\(tname)' references unresolved PBXFileSystemSynchronizedRootGroup '\(srid)'")
                        continue
                    }
                    let excluded = syncRootExceptions["\(srid)::\(tid)"] ?? []
                    for excPath in excluded.sorted() {
                        if !fm.fileExists(atPath: repoRoot.appendingPathComponent(excPath).path) {
                            violations.append("[PRJ-01] Target '\(tname)' membershipException '\(excPath)' does not exist on disk")
                        }
                    }
                    for fileURL in swiftFiles(under: syncRel) {
                        let relSwift = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                        if !excluded.contains(relSwift) {
                            paths.insert(relSwift)
                        }
                    }
                }
                compiledPaths = paths
            }
            if let compiledPaths {
                targetCompiledPaths[tname] = compiledPaths
            }
        }

        let canonicalProductSet = Set(canonicalSPMProducts)
        for tname in ["WeavePivot", "WeavePivotTests"] {
            guard let deps = targetPkgDeps[tname] else {
                violations.append("[PRJ-01] Missing PBXNativeTarget '\(tname)' in project.pbxproj")
                continue
            }
            let fwRefs = targetFwProductRefs[tname] ?? []
            var linkedProducts: Set<String> = []
            for dep in deps {
                if !localPkgRefs.contains(dep.pkgRef) {
                    violations.append("[PRJ-01] Target '\(tname)' dep '\(dep.productName)' does not reference local XCLocalSwiftPackageReference")
                }
                if !fwRefs.contains(dep.depID) {
                    violations.append("[PRJ-01] Target '\(tname)' dep '\(dep.productName)' missing productRef link in PBXFrameworksBuildPhase")
                }
                linkedProducts.insert(dep.productName)
            }
            for missingProd in canonicalProductSet.subtracting(linkedProducts).sorted() {
                violations.append("[PRJ-01] Target '\(tname)' missing SwiftPM product '\(missingProd)'")
            }
            for extraProd in linkedProducts.subtracting(canonicalProductSet).sorted() {
                violations.append("[PRJ-01] Target '\(tname)' links unexpected SwiftPM product '\(extraProd)'")
            }
            let depIDs = Set(deps.map(\.depID))
            for dangling in fwRefs.subtracting(depIDs).sorted() {
                violations.append("[PRJ-01] Target '\(tname)' PBXFrameworksBuildPhase contains dangling productRef '\(dangling)'")
            }
        }
        if !(targetPkgDeps["WeaveJSCWorker"] ?? []).isEmpty || !(targetFwProductRefs["WeaveJSCWorker"] ?? []).isEmpty {
            violations.append("[PRJ-01] Sandboxed target 'WeaveJSCWorker' must not depend on any SwiftPM products")
        }

        let prodPathSet = Set(prodFiles.map { $0.path.replacingOccurrences(of: repoRoot.path + "/", with: "") })
        let workerPathSet = Set(swiftFiles(under: "WeavePivot/WeaveJSCWorker").map { $0.path.replacingOccurrences(of: repoRoot.path + "/", with: "") })
        let spmOwnedPathSet = Set(prodPathSet.filter { isSPMOwnedPath($0) })
        let testPathSet = Set(swiftFiles(under: "Tests").map { $0.path.replacingOccurrences(of: repoRoot.path + "/", with: "") })
        let appExpectedPaths = prodPathSet.subtracting(workerPathSet).subtracting(spmOwnedPathSet)
        let testsExpectedPaths = appExpectedPaths.subtracting(["WeavePivot/App/WeavePivotApp.swift"]).union(testPathSet)
        let targetChecks: [(String, Set<String>)] = [
            ("WeavePivot", appExpectedPaths),
            ("WeaveJSCWorker", workerPathSet),
            ("WeavePivotTests", testsExpectedPaths)
        ]
        for (tname, expectedSet) in targetChecks {
            guard let compiled = targetCompiledPaths[tname] else {
                violations.append("[PRJ-01] Missing PBXSourcesBuildPhase for target '\(tname)'")
                continue
            }
            for missingPath in expectedSet.subtracting(compiled).sorted() {
                violations.append("[PRJ-01] Missing from Xcode target '\(tname)': \(missingPath)")
            }
            for stalePath in compiled.subtracting(expectedSet).sorted() {
                let kind = isSPMOwnedPath(stalePath) ? "Duplicate SwiftPM-owned file in PBXSourcesBuildPhase" : "Stale ref in Xcode target '\(tname)'"
                violations.append("[PRJ-01] \(kind) ('\(tname)'): \(stalePath)")
            }
        }

        // 7. PRJ-02: Zero bundled third-party fonts inside WeavePivot/
        let forbiddenFontExts: Set<String> = ["ttf", "otf", "ttc", "woff", "woff2"]
        if let fontEnum = fm.enumerator(at: repoRoot.appendingPathComponent("WeavePivot", isDirectory: true), includingPropertiesForKeys: nil) {
            for case let fileURL as URL in fontEnum where forbiddenFontExts.contains(fileURL.pathExtension.lowercased()) {
                let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
                violations.append("[PRJ-02] Forbidden bundled font file: \(relPath)")
            }
        }

        // 7b. PRJ-03: Domain-oriented Swift filenames, XCTestCase names, and .gitignore hygiene
        violations.append(contentsOf: try checkNamingAndGitignoreHygiene(repoRoot: repoRoot))

        // 8. SEC-01: Zero personal /Users/<name> paths or private keys/tokens
        let userPathRegex = try NSRegularExpression(pattern: "/" + "Users/([A-Za-z0-9._-]+)")
        let pemBlockRegex = try NSRegularExpression(
            pattern: "-----BEGIN (?:RSA |EC |OPENSSH |PGP )?" + "PRIVATE KEY-----\\s+[A-Za-z0-9+/=]{40,}",
            options: [.dotMatchesLineSeparators]
        )
        let pemHeaderRegex = try NSRegularExpression(pattern: "-----BEGIN (?:RSA |EC |OPENSSH |PGP )?" + "PRIVATE KEY-----")
        let tokenRegex = try NSRegularExpression(
            pattern: #"\b(sk-ant-[A-Za-z0-9_-]{20,}|sk-(?:proj-)?[A-Za-z0-9]{32,}|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|AKIA[0-9A-Z]{16})\b"#
        )
        let syntheticMarkers = ["EXAMPLE", "1234567890", "abcdefghij", "00000000"]
        let secExts: Set<String> = ["swift", "py", "sh", "yml", "yaml", "json", "plist", "entitlements", "xcstrings"]

        var secTargets: [URL] = []
        var seenSecPaths: Set<String> = []
        for sub in ["WeavePivot", "Tests", "scripts", ".github"] {
            let subURL = repoRoot.appendingPathComponent(sub, isDirectory: true)
            if let enumerator = fm.enumerator(at: subURL, includingPropertiesForKeys: nil) {
                for case let url as URL in enumerator where secExts.contains(url.pathExtension.lowercased()) {
                    let std = url.standardizedFileURL.path
                    if seenSecPaths.insert(std).inserted { secTargets.append(url) }
                }
            }
        }
        for extraRel in ["Package.swift", "WeavePivot.xcodeproj/project.pbxproj", "WeavePivot/Resources/Localizable.xcstrings"] {
            let extraURL = repoRoot.appendingPathComponent(extraRel)
            if fm.fileExists(atPath: extraURL.path), seenSecPaths.insert(extraURL.standardizedFileURL.path).inserted {
                secTargets.append(extraURL)
            }
        }

        for fileURL in secTargets.sorted(by: { $0.path < $1.path }) {
            let relPath = fileURL.resolvingSymlinksInPath().path.replacingOccurrences(of: repoRoot.path + "/", with: "")
            let isTest = relPath.hasPrefix("Tests/")
            guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
            if isTest {
                let fullNS = content as NSString
                if pemBlockRegex.firstMatch(in: content, range: NSRange(location: 0, length: fullNS.length)) != nil {
                    violations.append("[SEC-01] \(relPath): multi-line PEM private key forbidden")
                }
            } else {
                for (idx, line) in content.components(separatedBy: .newlines).enumerated() {
                    let ns = line as NSString
                    if pemHeaderRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) != nil {
                        violations.append("[SEC-01] \(relPath):\(idx + 1) PEM private key header forbidden")
                    }
                }
            }
            for (idx, line) in content.components(separatedBy: .newlines).enumerated() {
                let ns = line as NSString
                let lineRange = NSRange(location: 0, length: ns.length)
                for um in userPathRegex.matches(in: line, range: lineRange) {
                    let uname = ns.substring(with: um.range(at: 1))
                    if !safeFixtureUsers.contains(uname.lowercased()) {
                        violations.append("[SEC-01] \(relPath):\(idx + 1) Personal /Users/\(uname) path forbidden")
                    }
                }
                for tm in tokenRegex.matches(in: line, range: lineRange) {
                    let tok = ns.substring(with: tm.range(at: 1))
                    if isTest && syntheticMarkers.contains(where: { tok.contains($0) }) { continue }
                    violations.append("[SEC-01] \(relPath):\(idx + 1) Hardcoded API token / credential forbidden")
                }
            }
        }

        XCTAssertTrue(
            violations.isEmpty,
            "Engineering standards violations (\(violations.count)):\n" + violations.joined(separator: "\n")
        )
    }

    @MainActor
    func testAppearancePreferencesCodableRoundTripLegacyMigrationAndRuntimeSync() throws {
        defer {
            JadeAppearanceRuntime.shared.sync(preferences: .defaults, systemIsDark: false)
        }

        let custom = AppearancePreferences(
            themeMode: .obsidianDark,
            backdropStyle: .bamboo,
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
