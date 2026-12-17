import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI

// MARK: - Full-Featured Test Plugin Exercising Every Contribution Point

private final class FullEcosystemTestPlugin: @unchecked Sendable,
    WeavePlugin,
    PluginLocalizing,
    IslandWingContributing,
    IslandDropHandling,
    HubDeclarativeViewProviding,
    DeskContextExecuting,
    FlowStepExecuting,
    QuickCommandExecuting,
    ShortcutExecuting,
    SettingsContributing,
    PluginSettingsObserving,
    WorkspaceSearchContributing,
    ToolboxToolContributing,
    AssetTransformContributing,
    ContextSuggestionContributing,
    MenuBarContributing,
    ClipboardPolicyContributing,
    DiagnosticContributing,
    DeepLinkContributing
{
    let manifest: PluginManifest
    let supportsMenuBarPin: Bool
    let islandWingSlotID = "com.example.full.wing"
    let acceptedDropTypeIdentifiers = ["public.utf8-plain-text"]
    let islandPanelActions = [QuickCommandDescriptor(id: "tile.ping", titleKey: "full.cmd.ping", iconSystemName: "bolt")]
    let sidebarItem = HubSidebarDescriptor(id: "full.hub", titleKey: "full.title", iconName: "plugins", order: 77)
    let deskContextActions = [
        DeskContextActionDescriptor(
            id: "desk.uppercase",
            titleKey: "full.desk.upper",
            supportedTypeIdentifiers: ["public.utf8-plain-text"],
            iconSystemName: "text"
        )
    ]
    let flowSteps = [
        FlowStepDescriptor(
            id: "step.prefix",
            titleKey: "full.flow.prefix",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "plugins",
            parameters: [
                PluginSettingField(
                    id: "prefix",
                    titleKey: "full.flow.prefixParam",
                    control: .text(placeholderKey: "full.flow.prefixParam", defaultValue: "[W]", monospaced: true)
                )
            ]
        )
    ]
    let quickCommands = [QuickCommandDescriptor(id: "cmd.ping", titleKey: "full.cmd.ping", iconSystemName: "bolt")]
    let shortcutDescriptors = [
        PluginShortcutDescriptor(
            id: "com.example.full.shortcut",
            ownerPluginID: "com.example.full",
            titleKey: "full.shortcut.title",
            scope: .global
        )
    ]
    let settingsDescriptor: PluginSettingsDescriptor
    let toolboxTools = [
        PluginToolboxToolDescriptor(
            id: "tool.echo",
            pluginID: "com.example.full",
            titleKey: "full.tool.echo",
            badgeKey: "full.title",
            iconName: "plugins",
            keywords: "echo demo"
        )
    ]
    let assetTransforms = [
        PluginAssetTransformDescriptor(
            id: "transform.reverse",
            pluginID: "com.example.full",
            titleKey: "full.transform.reverse",
            iconName: "text",
            supportedKinds: [.text]
        )
    ]
    let menuBarItems = [
        PluginMenuBarItemDescriptor(id: "menu.toggle", pluginID: "com.example.full", titleKey: "full.menu.toggle", isChecked: true, order: 10)
    ]
    let clipboardPolicyContribution = PluginClipboardPolicyContribution(
        pluginID: "com.example.full",
        ruleSetTitleKey: "full.policy.title",
        excludedBundleIDs: ["com.example.secretvault"],
        sensitiveRegexPatterns: ["WP_SECRET_[0-9]{6}"]
    )
    let supportedDeepLinkActions = ["ping", "mistSafeStatus"]
    let mistSafeDeepLinkActions: Set<String> = ["mistSafeStatus"]

    private let lock = NSLock()
    private var _lastContext: PluginContext?
    private var _executedCommands: [String] = []
    private var _executedShortcuts: [String] = []
    private var _executedDeskActions: [String] = []
    private var _executedMenuItems: [String] = []
    private var _openedSearchIDs: [String] = []
    private var _executedSuggestions: [String] = []
    private var _observedSettings: [String: PluginSettingValue?] = [:]

    var lastContext: PluginContext? { lock.withLock { _lastContext } }
    var executedCommands: [String] { lock.withLock { _executedCommands } }
    var executedShortcuts: [String] { lock.withLock { _executedShortcuts } }
    var executedDeskActions: [String] { lock.withLock { _executedDeskActions } }
    var executedMenuItems: [String] { lock.withLock { _executedMenuItems } }
    var openedSearchIDs: [String] { lock.withLock { _openedSearchIDs } }
    var executedSuggestions: [String] { lock.withLock { _executedSuggestions } }
    var observedSettings: [String: PluginSettingValue?] { lock.withLock { _observedSettings } }

    init(
        id: String = "com.example.full",
        activationEvents: [PluginActivationEvent] = [.onLaunch],
        supportsMenuBarPin: Bool = false
    ) {
        self.supportsMenuBarPin = supportsMenuBarPin
        self.manifest = PluginManifest(
            id: id,
            displayNameKey: "full.title",
            summaryKey: "full.summary",
            iconName: "plugins",
            category: .developer,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .localProcessStatus],
            optionalCapabilities: [.overlayPinWindow],
            activationEvents: activationEvents,
            canDisable: true
        )
        self.settingsDescriptor = PluginSettingsDescriptor(
            pluginID: id,
            titleKey: "full.title",
            iconName: "plugins",
            order: 80,
            presentation: .declarative(
                PluginSettingsSchema(sections: [
                    PluginSettingSection(id: "sec", titleKey: "full.section", fields: [
                        PluginSettingField(id: "tag", titleKey: "full.tag", control: .text(placeholderKey: "full.tag", defaultValue: "ok", monospaced: false))
                    ])
                ])
            )
        )
    }

    func activate(context: PluginContext) async throws {
        lock.withLock { _lastContext = context }
    }

    func deactivate() async {
        lock.withLock { _lastContext = nil }
    }

    func localizedString(forKey key: String, languageCode: String) -> String? {
        if key == "full.title" {
            return languageCode.hasPrefix("zh") ? "全能示例插件" : "Full Demo Plugin"
        }
        return nil
    }

    func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        lock.withLock { _observedSettings[key] = value }
    }

    func handleIslandDrop(urls: [URL], typeIdentifiers: [String]) async throws -> String? {
        "dropped:\(urls.count)"
    }

    func renderHubView(searchQuery: String, fieldValues: [String: PluginSettingValue]) async -> JadeDeclarativeViewSnapshot {
        JadeDeclarativeViewSnapshot(
            title: "full.title",
            iconName: "plugins",
            nodes: [
                .text(id: "q", content: "query:\(searchQuery)", style: .body),
                .actionButton(id: "btn", title: "Run", iconName: "play", actionID: "refresh", emphasis: .primary)
            ]
        )
    }

    func handleHubAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        JadeDeclarativeViewSnapshot(
            title: "full.title",
            iconName: "plugins",
            nodes: [.text(id: "done", content: "acted:\(event.actionID)", style: .caption)],
            revision: 2
        )
    }

    func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        lock.withLock { _executedDeskActions.append("\(actionID):\(assets.count)") }
    }

    func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        let prefix = parameters["prefix"]?.stringValue ?? "[W]"
        return inputs.map { item in
            let body = "\(prefix)\(item.text ?? String(decoding: item.data, as: UTF8.self))"
            return PluginFlowItem(
                kind: .text,
                data: Data(body.utf8),
                text: body,
                stem: "\(item.stem)-prefixed",
                fileExtension: "txt"
            )
        }
    }

    func executeQuickCommand(commandID: String) async throws {
        lock.withLock { _executedCommands.append(commandID) }
    }

    func executeShortcut(actionID: String) async throws {
        lock.withLock { _executedShortcuts.append(actionID) }
    }

    func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        guard !mistEnabled, query.lowercased().contains("demo") else { return [] }
        return [
            PluginSearchResult(
                id: "hit.1",
                pluginID: manifest.id,
                title: "Demo Match",
                subtitle: query,
                iconName: "plugins",
                categoryLabel: "Demo",
                score: 0.95
            )
        ]
    }

    func openSearchResult(_ result: PluginSearchResult) async {
        lock.withLock { _openedSearchIDs.append(result.id) }
    }

    func renderToolboxTool(toolID: String, fieldValues: [String: PluginSettingValue]) async -> JadeDeclarativeViewSnapshot {
        JadeDeclarativeViewSnapshot(
            title: toolID,
            iconName: "toolbox",
            nodes: [.keyValue(id: "kv", label: "Tool", value: toolID, monospaced: true)]
        )
    }

    func handleToolboxAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        JadeDeclarativeViewSnapshot(title: event.surfaceID, iconName: "toolbox", nodes: [], revision: 2)
    }

    func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        let input = asset.readableText ?? ""
        return .text(String(input.reversed()))
    }

    func evaluateContextSuggestions(for context: PluginSuggestionContext) -> [PluginContextSuggestion] {
        guard !context.mistEnabled, !context.assets.isEmpty else { return [] }
        return [
            PluginContextSuggestion(
                id: "suggest.upper",
                pluginID: manifest.id,
                title: "Transform Selected",
                actionTitle: "Apply",
                iconName: "plugins",
                confidence: 0.9,
                assetIDs: context.assets.map(\.id)
            )
        ]
    }

    func executeContextSuggestion(_ suggestion: PluginContextSuggestion) async throws {
        lock.withLock { _executedSuggestions.append(suggestion.id) }
    }

    func executeMenuBarItem(itemID: String) async throws {
        lock.withLock { _executedMenuItems.append(itemID) }
    }

    func diagnosticMetrics() async -> [String: String] {
        ["status": "healthy", "path": "/Users/alice/secret.txt"]
    }

    func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        PluginDeepLinkResponse(succeeded: true, message: "\(request.action):\(request.parameters["mode"] ?? "default")")
    }
}

private final class FlakyOrSlowPlugin: @unchecked Sendable, WeavePlugin {
    let manifest: PluginManifest
    private let shouldFail: Bool
    private let delayNanos: UInt64
    private let lock = NSLock()
    private var _activateCount = 0
    private var _deactivateCount = 0

    var activateCount: Int { lock.withLock { _activateCount } }
    var deactivateCount: Int { lock.withLock { _deactivateCount } }

    init(
        id: String,
        canDisable: Bool = true,
        activationEvents: [PluginActivationEvent] = [.onLaunch],
        shouldFail: Bool = false,
        delayNanos: UInt64 = 0
    ) {
        self.manifest = PluginManifest(
            id: id,
            displayNameKey: id,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [],
            activationEvents: activationEvents,
            canDisable: canDisable
        )
        self.shouldFail = shouldFail
        self.delayNanos = delayNanos
    }

    func activate(context: PluginContext) async throws {
        if delayNanos > 0 {
            try await Task.sleep(nanoseconds: delayNanos)
        }
        lock.withLock { _activateCount += 1 }
        if shouldFail {
            throw NSError(domain: "FlakyPlugin", code: 42, userInfo: [NSLocalizedDescriptionKey: "boom"])
        }
    }

    func deactivate() async {
        lock.withLock { _deactivateCount += 1 }
    }
}

private actor MockExtensionKitTransport: ExtensionKitTransport {
    private var interruptionCallback: (@Sendable () -> Void)?
    private(set) var receivedCommands: [ExtensionKitXPCCommand] = []
    private(set) var invalidated = false

    func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {
        interruptionCallback = onInterruption
        invalidated = false
    }

    func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
        receivedCommands.append(request.command)
        switch request.command {
        case .activate, .deactivate, .executeCommand:
            return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
        case .executeFlowStep:
            let out = [PluginFlowItem(kind: .text, data: Data("xpc-out".utf8), text: "xpc-out", stem: "xpc", fileExtension: "txt")]
            return ExtensionKitResponseEnvelope(
                requestID: request.requestID,
                succeeded: true,
                payloadJSON: try JSONEncoder().encode(out)
            )
        case .searchWorkspace:
            let hits = [PluginSearchResult(id: "xpc-hit", pluginID: request.pluginID, title: "XPC Result")]
            return ExtensionKitResponseEnvelope(
                requestID: request.requestID,
                succeeded: true,
                payloadJSON: try JSONEncoder().encode(hits)
            )
        case .diagnosticMetrics:
            return ExtensionKitResponseEnvelope(
                requestID: request.requestID,
                succeeded: true,
                payloadJSON: try JSONEncoder().encode(["xpcWorker": "alive"])
            )
        default:
            return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
        }
    }

    func invalidateProcess() async {
        invalidated = true
    }

    func simulateCrash() {
        interruptionCallback?()
    }
}

// MARK: - Comprehensive Plugin Ecosystem Unit & Integration Tests

final class PluginEcosystemFullTests: XCTestCase {
    func testPinnedMenuUsesDormantMetadataAndRejectsOldOrBlockedCommands() async throws {
        let legacy = try JSONDecoder().decode(ExternalPluginContributionsManifest.self, from: Data("{}".utf8))
        XCTAssertFalse(legacy.supportsMenuBarPin)

        let registry = PluginRegistry()
        let plugin = FullEcosystemTestPlugin(activationEvents: [], supportsMenuBarPin: true)
        let pluginID = plugin.manifest.id
        try await registry.register(plugin)
        let snapshot = await registry.snapshot(id: pluginID)
        XCTAssertEqual(snapshot?.supportsMenuBarPin, true)
        let menus = await registry.pinnedMenuBarMenus(pluginIDs: [pluginID])
        let menu = try XCTUnwrap(menus.first)
        XCTAssertEqual(menu.items.map(\.id), ["menu.toggle"])
        XCTAssertNil(plugin.lastContext)

        do {
            try await registry.executePinnedMenuBarItem(pluginID: pluginID, itemID: "menu.toggle", registrationID: menu.registrationID, canExecute: { false })
            XCTFail("A blocked command must stay dormant")
        } catch PluginRegistryError.unsupportedContribution { }
        XCTAssertNil(plugin.lastContext)

        try await registry.executePinnedMenuBarItem(pluginID: pluginID, itemID: "menu.toggle", registrationID: menu.registrationID)
        XCTAssertNotNil(plugin.lastContext)
        XCTAssertEqual(plugin.executedMenuItems, ["menu.toggle"])

        try await registry.setEnabled(false, id: pluginID)
        let disabledMenus = await registry.pinnedMenuBarMenus(pluginIDs: [pluginID])
        XCTAssertTrue(disabledMenus.isEmpty)
        try await registry.setEnabled(true, id: pluginID)
        do {
            try await registry.executePinnedMenuBarItem(pluginID: pluginID, itemID: "menu.toggle", registrationID: menu.registrationID)
            XCTFail("Disabling must invalidate an already-open menu")
        } catch PluginRegistryError.unsupportedContribution { }

        let enabledMenus = await registry.pinnedMenuBarMenus(pluginIDs: [pluginID])
        let enabledMenu = try XCTUnwrap(enabledMenus.first)
        await registry.setSafeMode(true)
        let safeMenus = await registry.pinnedMenuBarMenus(pluginIDs: [pluginID])
        XCTAssertTrue(safeMenus.isEmpty)
        do {
            try await registry.executePinnedMenuBarItem(pluginID: pluginID, itemID: "menu.toggle", registrationID: enabledMenu.registrationID)
            XCTFail("Safe Mode must block an already-open menu")
        } catch PluginRegistryError.unsupportedContribution { }
        XCTAssertEqual(plugin.executedMenuItems, ["menu.toggle"])
    }

    func testPersistedPluginScanRejectsManagedRootSymlinkWithoutTouchingTarget() async throws {
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-plugin-root-symlink-\(UUID().uuidString)", isDirectory: true)
        let managedParent = temporaryRoot.appendingPathComponent("managed", isDirectory: true)
        let externalDirectory = temporaryRoot.appendingPathComponent("user-files", isDirectory: true)
        try FileManager.default.createDirectory(at: managedParent, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }

        let package = externalDirectory.appendingPathComponent("untrusted.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let manifest = PluginManifest(
            id: "com.example.untrusted-root-plugin",
            displayNameKey: "untrusted.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus],
            activationEvents: [.onLaunch],
            canDisable: true
        )
        try JSONEncoder().encode(manifest).write(to: package.appendingPathComponent("manifest.json"))
        try Data("module.exports = { activate() {} };".utf8).write(to: package.appendingPathComponent("index.js"))

        let userFile = externalDirectory.appendingPathComponent("keep.txt")
        let sentinel = Data("user-owned fixture".utf8)
        try sentinel.write(to: userFile)
        let originalPackageURL = package.standardizedFileURL
        let installedPluginsURL = managedParent.appendingPathComponent("InstalledPlugins", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: installedPluginsURL, withDestinationURL: externalDirectory)

        let registry = PluginRegistry()
        let manager = ExternalPluginManager(
            mode: .persistent(directoryURL: installedPluginsURL),
            registry: registry,
            settingsStore: PluginSettingsStore(mode: .ephemeral),
            dataStore: PluginDataStore(mode: .ephemeral)
        )

        let errors = await manager.loadPersistedBundles()
        let pluginSnapshot = await registry.snapshot(id: manifest.id)
        let wasInstalled = await manager.isInstalledExternal(pluginID: manifest.id)
        if wasInstalled {
            try await manager.uninstallPlugin(id: manifest.id)
        }

        XCTAssertTrue(errors["managed_root"]?.contains("managed_plugin_root_symlink_rejected") == true)
        XCTAssertNil(pluginSnapshot)
        XCTAssertFalse(wasInstalled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: originalPackageURL.path))
        XCTAssertEqual(try Data(contentsOf: userFile), sentinel)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: installedPluginsURL.path), externalDirectory.path)
    }

    func testUninstallRejectsManagedRootReplacedBySymlink() async throws {
        let temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-plugin-uninstall-root-symlink-\(UUID().uuidString)", isDirectory: true)
        let sourceBundle = temporaryRoot.appendingPathComponent("source.weaveplugin", isDirectory: true)
        let managedRoot = temporaryRoot.appendingPathComponent("InstalledPlugins", isDirectory: true)
        let movedManagedRoot = temporaryRoot.appendingPathComponent("InstalledPlugins-original", isDirectory: true)
        let externalDirectory = temporaryRoot.appendingPathComponent("user-files", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceBundle, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: externalDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryRoot) }

        let manifest = PluginManifest(
            id: "com.example.root-swap",
            displayNameKey: "rootSwap.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [],
            canDisable: true
        )
        try JSONEncoder().encode(manifest).write(to: sourceBundle.appendingPathComponent("manifest.json"))
        try Data("module.exports = { activate() {} };".utf8).write(to: sourceBundle.appendingPathComponent("index.js"))

        let registry = PluginRegistry()
        let manager = ExternalPluginManager(
            mode: .persistent(directoryURL: managedRoot),
            registry: registry,
            settingsStore: PluginSettingsStore(mode: .ephemeral),
            dataStore: PluginDataStore(mode: .ephemeral)
        )
        let installed = try await manager.installBundle(at: sourceBundle, approvedCapabilities: true)
        let externalClone = externalDirectory.appendingPathComponent(
            "\(PluginDataStore.sanitizedDirectoryName(for: manifest.id)).\(PluginPackageValidator.bundleExtension)",
            isDirectory: true
        )
        try FileManager.default.copyItem(at: URL(fileURLWithPath: installed.installedBundlePath), to: externalClone)
        let userFile = externalDirectory.appendingPathComponent("keep.txt")
        let sentinel = Data("keep original user file".utf8)
        try sentinel.write(to: userFile)
        try FileManager.default.moveItem(at: managedRoot, to: movedManagedRoot)
        try FileManager.default.createSymbolicLink(at: managedRoot, withDestinationURL: externalDirectory)

        do {
            try await manager.uninstallPlugin(id: manifest.id)
            XCTFail("Uninstall must reject a managed root replaced by a symbolic link")
        } catch { }

        let isStillInstalled = await manager.isInstalledExternal(pluginID: manifest.id)
        let registrySnapshot = await registry.snapshot(id: manifest.id)
        XCTAssertTrue(isStillInstalled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalClone.path))
        XCTAssertEqual(try Data(contentsOf: userFile), sentinel)
        XCTAssertEqual(registrySnapshot?.state, .active)
    }

    func testConcurrentDeepLinksJoinAnInFlightPluginActivation() async throws {
        let gate = PluginActivationGate()
        let plugin = PausedDeepLinkPlugin(gate: gate)
        let registry = PluginRegistry()
        try await registry.register(plugin)
        let router = PluginDeepLinkRouter(registry: registry)
        let route = WeaveDeepLinkRoute.pluginAction(pluginID: plugin.manifest.id, action: "ping", parameters: [:])

        let first = Task { try await router.dispatch(route) }
        await gate.waitUntilStarted()
        let second = Task { try await router.dispatch(route) }
        try await Task.sleep(for: .milliseconds(25))
        await gate.release()

        let firstResponse = try await first.value
        let secondResponse = try await second.value
        XCTAssertTrue(firstResponse.succeeded)
        XCTAssertTrue(secondResponse.succeeded)
    }

    func testJSCWorkerTerminatesSynchronousActivationAndSupportsFreshWorker() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-jsc-worker-timeout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let manifest = PluginManifest(
            id: "com.example.jsc-timeout",
            displayNameKey: "jsc.timeout.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus],
            canDisable: true
        )
        let context = PluginContext(
            pluginID: manifest.id,
            grantedCapabilities: [.localProcessStatus],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        let loopingPlugin = JSCSandboxedPlugin(
            manifest: manifest,
            bundleURL: root,
            scriptSource: "module.exports = { activate() { while (true) {} } };"
        )

        let start = ProcessInfo.processInfo.systemUptime
        do {
            try await loopingPlugin.activate(context: context)
            XCTFail("Expected the isolated JavaScript activation to time out")
        } catch let error as JSCPluginRuntimeError {
            guard case .executionTimedOut(let method, _) = error else {
                return XCTFail("Unexpected runtime error: \(error)")
            }
            XCTAssertEqual(method, "activate")
        }
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 5)
        await loopingPlugin.deactivate()

        let healthyPlugin = JSCSandboxedPlugin(
            manifest: PluginManifest(
                id: "com.example.jsc-healthy",
                displayNameKey: "jsc.healthy.title",
                version: "1.0.0",
                minKernelVersion: "0.1.0",
                tier: .jscScript,
                requiredCapabilities: [.localProcessStatus],
                canDisable: true
            ),
            bundleURL: root,
            scriptSource: "module.exports = { activate() {}, diagnosticMetrics() { return { status: 'ok' }; } };",
            contributions: ExternalPluginContributionsManifest(supportsDiagnostics: true)
        )
        let healthyContext = PluginContext(
            pluginID: healthyPlugin.manifest.id,
            grantedCapabilities: [.localProcessStatus],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        try await healthyPlugin.activate(context: healthyContext)
        let metrics = await healthyPlugin.diagnosticMetrics()
        XCTAssertEqual(metrics["status"], "ok")
        await healthyPlugin.deactivate()
    }

    func testWorkspaceSearchRequestRejectsStaleQueriesAndMistShieldResults() {
        let request = WorkspaceSearchRequest(generation: 7, query: "private asset")

        XCTAssertTrue(request.canPublish(
            currentGeneration: 7,
            currentQuery: "private asset",
            mistEnabled: false
        ))
        XCTAssertFalse(request.canPublish(
            currentGeneration: 7,
            currentQuery: "private asset",
            mistEnabled: true
        ))
        XCTAssertFalse(request.canPublish(
            currentGeneration: 8,
            currentQuery: "private asset",
            mistEnabled: false
        ))
        XCTAssertFalse(request.canPublish(
            currentGeneration: 7,
            currentQuery: "new query",
            mistEnabled: false
        ))
    }

    func testKernelEventBusBroadcastAndSettingsBrokerLiveStream() async throws {
        let bus = KernelEventBus()
        let stream = bus.events()
        let collectedTask = Task<[KernelEvent], Never> {
            var seen: [KernelEvent] = []
            for await event in stream {
                seen.append(event)
                if seen.count == 2 { break }
            }
            return seen
        }
        try await Task.sleep(nanoseconds: 25_000_000)
        await bus.publish(.mistShieldChanged(enabled: true))
        await bus.publish(.workspaceProfileChanged(profileID: "coding"))
        let received = await collectedTask.value
        XCTAssertEqual(received, [.mistShieldChanged(enabled: true), .workspaceProfileChanged(profileID: "coding")])

        // PluginSettingsStore broker live stream + PluginSettingsObserving callback
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let registry = PluginRegistry(eventBus: bus)
        let plugin = FullEcosystemTestPlugin()
        try await registry.register(plugin)
        await registry.setServicesFactory { manifest, _, _ in
            PluginContextServices(settings: settingsStore.broker(for: manifest.id), eventBus: bus)
        }
        try await registry.activate(id: plugin.manifest.id)
        XCTAssertNotNil(plugin.lastContext?.services?.settings)

        let broker = try XCTUnwrap(plugin.lastContext?.services?.settings)
        let changeStream = broker.changes()
        let changeTask = Task<PluginSettingChange?, Never> {
            for await change in changeStream {
                return change
            }
            return nil
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        try await broker.setValue(.string("celadon"), forKey: "tag")
        await registry.notifySettingChanged(pluginID: plugin.manifest.id, key: "tag", value: .string("celadon"))

        let firstChange = await changeTask.value
        XCTAssertEqual(firstChange, PluginSettingChange(pluginID: plugin.manifest.id, key: "tag", value: .string("celadon")))
        let storedVal = await broker.value(forKey: "tag")
        XCTAssertEqual(storedVal, .string("celadon"))
        XCTAssertEqual(plugin.observedSettings["tag"] ?? nil, .string("celadon"))
    }

    func testPluginDataStoreIsolationO_NOFOLLOWAndSafeCleanup() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-plugindata-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let externalFile = tempRoot.appendingPathComponent("user-important.txt")
        try Data("do-not-delete".utf8).write(to: externalFile)

        let store = PluginDataStore(mode: .persistent(rootDirectoryURL: tempRoot.appendingPathComponent("Managed", isDirectory: true)))
        let broker = store.broker(for: "com.example.alpha")

        try await broker.writeFile(Data("hello-jade".utf8), relativePath: "state.json")
        let readBack = try await broker.readFile(relativePath: "state.json")
        XCTAssertEqual(String(decoding: readBack, as: UTF8.self), "hello-jade")
        let files = try await broker.listFiles()
        XCTAssertEqual(files, ["state.json"])

        // Traversal and absolute paths must be rejected.
        do {
            try await broker.writeFile(Data("x".utf8), relativePath: "../escape.txt")
            XCTFail("Expected invalidRelativePath")
        } catch let error as PluginDataStoreError {
            XCTAssertEqual(error, .invalidRelativePath("../escape.txt"))
        }

        // Symlink inside managed directory must be rejected by O_NOFOLLOW.
        let pluginDir = tempRoot
            .appendingPathComponent("Managed", isDirectory: true)
            .appendingPathComponent("com.example.alpha", isDirectory: true)
        let symlinkPath = pluginDir.appendingPathComponent("sneaky.txt")
        try FileManager.default.createSymbolicLink(at: symlinkPath, withDestinationURL: externalFile)
        do {
            _ = try await broker.readFile(relativePath: "sneaky.txt")
            XCTFail("Expected symlink rejection")
        } catch let error as PluginDataStoreError {
            XCTAssertEqual(error, .symlinkRejected("sneaky.txt"))
        }

        // Uninstall cleanup deletes plugin's regular files without touching external target.
        try await broker.removeAllData()
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalFile.path))
        XCTAssertEqual(try String(contentsOf: externalFile, encoding: .utf8), "do-not-delete")
    }

    func testPluginLocalizerIsolatedCatalogAndFallback() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-l10n-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let xcstrings = """
        {
          "sourceLanguage": "en",
          "strings": {
            "demo.greeting": {
              "localizations": {
                "en": { "stringUnit": { "state": "translated", "value": "Hello Plugin" } },
                "zh-Hans": { "stringUnit": { "state": "translated", "value": "你好插件" } }
              }
            }
          }
        }
        """
        let url = tempDir.appendingPathComponent("Localizable.xcstrings")
        try Data(xcstrings.utf8).write(to: url)

        let catalog = PluginStringCatalog.load(from: url)
        let localizer = PluginLocalizer()
        localizer.register(pluginID: "com.example.l10n", catalog: catalog)

        XCTAssertEqual(
            localizer.resolve(key: "demo.greeting", pluginID: "com.example.l10n", languageCode: "zh-Hans", hostFallback: { "host:\($0)" }),
            "你好插件"
        )
        XCTAssertEqual(
            localizer.resolve(key: "demo.greeting", pluginID: "com.example.l10n", languageCode: "en", hostFallback: { "host:\($0)" }),
            "Hello Plugin"
        )
        XCTAssertEqual(
            localizer.resolve(key: "host.only.key", pluginID: "com.example.l10n", languageCode: "en", hostFallback: { "host:\($0)" }),
            "host:host.only.key"
        )
    }

    func testRegistryGovernanceLazyActivationIdleTeardownQuarantineTimeoutAndSafeMode() async throws {
        // 1. Lazy activation + idle teardown
        let registry = PluginRegistry(maxConsecutiveFailures: 3, activationTimeoutSeconds: 0.15)
        let launchPlugin = FlakyOrSlowPlugin(id: "com.test.launch", activationEvents: [.onLaunch])
        let lazyPlugin = FlakyOrSlowPlugin(
            id: "com.test.lazy",
            activationEvents: [.onCommand("com.test.lazy.run"), .onAssetType("public.image")]
        )
        try await registry.register(launchPlugin)
        try await registry.register(lazyPlugin)

        _ = await registry.activateLaunchPlugins()
        let launchSnap = await registry.snapshot(id: "com.test.launch")
        let lazySnapBefore = await registry.snapshot(id: "com.test.lazy")
        XCTAssertEqual(launchSnap?.state, .active)
        XCTAssertEqual(lazySnapBefore?.state, .registered)
        XCTAssertEqual(lazyPlugin.activateCount, 0)

        // Matching UTI conformance (`public.png` conforms to `public.image`) lazily activates!
        let activated = await registry.activateForEvent(.onAssetType("public.png"))
        XCTAssertEqual(activated, ["com.test.lazy"])
        let lazySnapAfter = await registry.snapshot(id: "com.test.lazy")
        XCTAssertEqual(lazySnapAfter?.state, .active)

        // Idle teardown deactivates non-onLaunch plugin while sparing onLaunch plugin.
        let future = Date().addingTimeInterval(600)
        let tornDown = await registry.deactivateIdlePlugins(idleThreshold: 300, now: future)
        XCTAssertEqual(tornDown, ["com.test.lazy"])
        XCTAssertEqual(lazyPlugin.deactivateCount, 1)
        let launchStillActive = await registry.snapshot(id: "com.test.launch")
        XCTAssertEqual(launchStillActive?.state, .active)

        // 2. 3-strike quarantine
        let flaky = FlakyOrSlowPlugin(id: "com.test.flaky", shouldFail: true)
        try await registry.register(flaky)
        for _ in 0..<3 {
            _ = try? await registry.activate(id: "com.test.flaky")
        }
        let quarantinedSnap = await registry.snapshot(id: "com.test.flaky")
        XCTAssertEqual(quarantinedSnap?.state.isQuarantined, true)
        XCTAssertEqual(quarantinedSnap?.consecutiveFailures, 3)
        let quarantinedList = await registry.quarantinedPluginIDs()
        XCTAssertEqual(quarantinedList, ["com.test.flaky"])

        // 3. Activation timeout circuit breaker
        let slow = FlakyOrSlowPlugin(id: "com.test.slow", delayNanos: 500_000_000)
        try await registry.register(slow)
        do {
            try await registry.activate(id: "com.test.slow")
            XCTFail("Expected activationTimedOut")
        } catch let err as PluginRegistryError {
            if case .activationTimedOut(let pid, _) = err {
                XCTAssertEqual(pid, "com.test.slow")
            } else {
                XCTFail("Unexpected error: \(err)")
            }
        }

        // 4. Safe mode activates only core non-disableable plugins
        let safeRegistry = PluginRegistry(safeMode: true)
        let core = FlakyOrSlowPlugin(id: "com.test.core", canDisable: false)
        let optional = FlakyOrSlowPlugin(id: "com.test.optional", canDisable: true)
        try await safeRegistry.register(core)
        try await safeRegistry.register(optional)
        _ = await safeRegistry.activateAllEnabled()
        let coreSnap = await safeRegistry.snapshot(id: "com.test.core")
        let optionalSnap = await safeRegistry.snapshot(id: "com.test.optional")
        XCTAssertEqual(coreSnap?.state, .active)
        XCTAssertEqual(optionalSnap?.state, .registered)
    }

    @MainActor
    func testAllExecutableContributionPointsAndDynamicFlowOrchestrator() async throws {
        let localizer = PluginLocalizer()
        let registry = PluginRegistry(localizer: localizer)
        let plugin = FullEcosystemTestPlugin()
        try await registry.register(plugin)
        try await registry.activate(id: plugin.manifest.id)

        // Declarative Hub, QuickCommand, Shortcut, DeskContext, Toolbox, Transform, Suggestion, MenuBar, Policy, Diagnostics
        let hubTabs = await registry.activeDeclarativeHubTabs()
        XCTAssertEqual(hubTabs.map(\.pluginID), ["com.example.full"])
        let hubView = await registry.renderDeclarativeHubView(pluginID: plugin.manifest.id, searchQuery: "jade", fieldValues: [:])
        XCTAssertEqual(hubView?.nodes.count, 2)
        let hubAfter = await registry.handleDeclarativeHubAction(
            JadeDeclarativeActionEvent(pluginID: plugin.manifest.id, surfaceID: "hub", actionID: "refresh")
        )
        XCTAssertEqual(hubAfter?.revision, 2)

        try await registry.executeQuickCommand(pluginID: plugin.manifest.id, commandID: "cmd.ping")
        XCTAssertEqual(plugin.executedCommands, ["cmd.ping"])

        let handledShortcut = try await registry.executeShortcut(actionID: "com.example.full.shortcut")
        XCTAssertTrue(handledShortcut)
        XCTAssertEqual(plugin.executedShortcuts, ["com.example.full.shortcut"])

        let sampleAsset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("WeavePivot"),
            contentFingerprint: "fp-demo"
        )
        let deskActions = await registry.activeDeskContextActionsWithOwner(for: .utf8PlainText)
        XCTAssertEqual(deskActions.count, 1)
        try await registry.executeDeskContextAction(pluginID: plugin.manifest.id, actionID: "desk.uppercase", assets: [sampleAsset])
        XCTAssertEqual(plugin.executedDeskActions, ["desk.uppercase:1"])

        let searchHits = await registry.searchWorkspace(query: "demo", mistEnabled: false)
        XCTAssertEqual(searchHits.map(\.id), ["hit.1"])
        let mistHits = await registry.searchWorkspace(query: "demo", mistEnabled: true)
        XCTAssertTrue(mistHits.isEmpty)
        await registry.openSearchResult(searchHits[0])
        XCTAssertEqual(plugin.openedSearchIDs, ["hit.1"])

        let tools = await registry.activeToolboxTools()
        XCTAssertEqual(tools.map(\.id), ["tool.echo"])
        let toolSnap = await registry.renderToolboxTool(pluginID: plugin.manifest.id, toolID: "tool.echo", fieldValues: [:])
        XCTAssertEqual(toolSnap?.title, "tool.echo")

        let transforms = await registry.activeAssetTransforms(for: .text)
        XCTAssertEqual(transforms.map(\.id), ["transform.reverse"])
        let transformed = try await registry.applyAssetTransform(pluginID: plugin.manifest.id, transformID: "transform.reverse", asset: sampleAsset)
        XCTAssertEqual(transformed, .text("toviPevaeW"))

        let suggestions = await registry.evaluateContextSuggestions(for: PluginSuggestionContext(surface: .desk, assets: [sampleAsset], mistEnabled: false))
        XCTAssertEqual(suggestions.count, 1)
        try await registry.executeContextSuggestion(suggestions[0])
        XCTAssertEqual(plugin.executedSuggestions, ["suggest.upper"])
        let mistSuggestions = await registry.evaluateContextSuggestions(for: PluginSuggestionContext(surface: .desk, assets: [sampleAsset], mistEnabled: true))
        XCTAssertTrue(mistSuggestions.isEmpty)

        let menuItems = await registry.activeMenuBarItems()
        XCTAssertEqual(menuItems.map(\.id), ["menu.toggle"])
        try await registry.executeMenuBarItem(pluginID: plugin.manifest.id, itemID: "menu.toggle")
        XCTAssertEqual(plugin.executedMenuItems, ["menu.toggle"])

        let policies = await registry.activeClipboardPolicyContributions()
        XCTAssertEqual(policies.first?.excludedBundleIDs, ["com.example.secretvault"])

        let dropSummary = try await registry.handleIslandDrop(
            pluginID: plugin.manifest.id,
            urls: [URL(fileURLWithPath: "/tmp/note.txt")],
            typeIdentifiers: ["public.utf8-plain-text"]
        )
        XCTAssertEqual(dropSummary, "dropped:1")

        // Diagnostics redacts PII paths cleanly.
        let diagMetrics = await registry.collectDiagnosticMetrics()
        let diagJSON = DiagnosticReportBuilder.buildJSON(
            DiagnosticSnapshot(
                appVersion: "1.0.0",
                osVersion: "26.0",
                storageMode: "memoryOnly",
                schemaVersion: 3,
                activePluginIDs: [plugin.manifest.id],
                quarantinedPluginIDs: [],
                safeModeActive: false,
                clipboardItemCount: 0,
                deskItemCount: 1,
                customWorkflowCount: 1,
                mistShieldEnabled: false,
                pluginDiagnostics: diagMetrics
            )
        )
        XCTAssertFalse(diagJSON.contains("/Users/alice"))
        XCTAssertTrue(diagJSON.contains("healthy"))

        // End-to-end WorkflowOrchestrator executing dynamic `.pluginStep`!
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let savedInput = try await repo.upsert(sampleAsset)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine()
        )
        let executableSteps = await registry.activeExecutableFlowSteps()
        orchestrator.availablePluginSteps = executableSteps.map { RegisteredPluginFlowStep(pluginID: $0.pluginID, descriptor: $0.descriptor) }
        orchestrator.pluginStepExecutor = { pid, stepID, items, params in
            try await registry.executeFlowStep(pluginID: pid, stepID: stepID, inputs: items, parameters: params)
        }
        let wf = orchestrator.createNewWorkflow(name: "Plugin Prefix Flow")
        orchestrator.mutateSelectedWorkflow { def in
            def.steps = [
                WorkflowStep(
                    kind: .pluginStep(
                        pluginID: plugin.manifest.id,
                        stepID: "step.prefix",
                        title: "Prefix Step",
                        parameters: ["prefix": .string("[JADE]")]
                    )
                ),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ]
        }
        let outputs = await orchestrator.runWorkflow(id: wf.id, explicitAssetIDs: [savedInput.id])
        XCTAssertEqual(outputs.count, 1)
        XCTAssertEqual(outputs.first?.readableText, "[JADE]WeavePivot")
    }

    func testDeepLinkRouterMistShieldSafeModeAndLazyActivation() async throws {
        let registry = PluginRegistry()
        let plugin = FullEcosystemTestPlugin(activationEvents: [.onCommand("com.example.full.ping")])
        try await registry.register(plugin)

        let mistFlag = LockBox(false)
        let router = PluginDeepLinkRouter(
            registry: registry,
            mistShieldProvider: { mistFlag.value }
        )

        // Valid URL lazily activates dormant plugin and executes action!
        let url = try XCTUnwrap(URL(string: "weavepivot://plugin/com.example.full/ping?mode=turbo"))
        let res = try await router.route(url: url)
        XCTAssertTrue(res.succeeded)
        XCTAssertEqual(res.message, "ping:turbo")

        // Mist Shield blocks non-mist-safe action but allows mistSafeStatus.
        mistFlag.value = true
        do {
            _ = try await router.route(url: url)
            XCTFail("Expected blockedByMistShield")
        } catch let err as PluginDeepLinkError {
            XCTAssertEqual(err, .blockedByMistShield(pluginID: "com.example.full", action: "ping"))
        }
        let mistSafeURL = try XCTUnwrap(URL(string: "weavepivot://plugin/com.example.full/mistSafeStatus"))
        let safeRes = try await router.route(url: mistSafeURL)
        XCTAssertTrue(safeRes.succeeded)

        // Invalid scheme & traversal rejected cleanly.
        XCTAssertThrowsError(try PluginDeepLinkRouter.parse(url: URL(string: "https://evil.example/plugin/a/b")!))
        XCTAssertThrowsError(try PluginDeepLinkRouter.parse(url: URL(string: "weavepivot://plugin/..bad/run")!))
    }

    func testJSCSandboxedPluginAndExternalPluginManagerReviewInstallUpgradeUninstall() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-jsc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let bundleV1 = tempRoot.appendingPathComponent("hello-jsc.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleV1, withIntermediateDirectories: true)

        let manifestV1 = PluginManifest(
            id: "com.community.jscdemo",
            displayNameKey: "jsc.title",
            summaryKey: "jsc.summary",
            iconName: "plugins",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus],
            activationEvents: [.onLaunch],
            canDisable: true
        )
        try JSONEncoder().encode(manifestV1).write(to: bundleV1.appendingPathComponent("manifest.json"))

        let contribs = ExternalPluginContributionsManifest(
            sidebarItem: HubSidebarDescriptor(id: "jsc.hub", titleKey: "jsc.title", iconName: "plugins", order: 91),
            flowSteps: [
                FlowStepDescriptor(
                    id: "jsc.shout",
                    titleKey: "jsc.flow.shout",
                    inputTypeIdentifiers: ["public.utf8-plain-text"],
                    outputTypeIdentifiers: ["public.utf8-plain-text"]
                )
            ],
            assetTransforms: [
                PluginAssetTransformDescriptor(
                    id: "jsc.upper",
                    pluginID: "com.community.jscdemo",
                    titleKey: "jsc.upper",
                    supportedKinds: [.text]
                )
            ],
            menuBarItems: [
                PluginMenuBarItemDescriptor(id: "jsc.run", pluginID: manifestV1.id, titleKey: "jsc.menu"),
                PluginMenuBarItemDescriptor(id: "wrong.owner", pluginID: "com.example.other", titleKey: "jsc.menu")
            ],
            supportsMenuBarPin: true,
            deepLinkActions: ["echo"],
            supportsWorkspaceSearch: true,
            supportsDiagnostics: true
        )
        try JSONEncoder().encode(contribs).write(to: bundleV1.appendingPathComponent("contributions.json"))

        let jsCode = """
        module.exports = {
          activate() {
            weave.log("info", "activated jscdemo");
          },
          renderHubView(query, fields) {
            return {
              title: "JSC Demo",
              iconName: "plugins",
              revision: 1,
              nodes: [
                { text: { id: "t1", content: "Hello " + query, style: "body" } }
              ]
            };
          },
          executeFlowStep(stepID, inputs, params) {
            return inputs.map(it => ({
              kind: "text",
              text: (it.text || "").toUpperCase() + "!",
              stem: it.stem,
              fileExtension: "txt"
            }));
          },
          applyAssetTransform(transformID, text) {
            return "[" + text.toUpperCase() + "]";
          },
          searchWorkspace(query) {
            return [{ id: "jsc-hit-1", pluginID: "com.community.jscdemo", title: "JSC Hit: " + query, iconName: "plugins", score: 0.9 }];
          },
          handleDeepLink(action, params) {
            return { succeeded: true, message: "jsc:" + action };
          },
          executeMenuBarItem(itemID) {
            if (itemID !== "jsc.run") throw Error("Unexpected command " + itemID);
            this.lastMenuCommand = itemID;
          },
          diagnosticMetrics() {
            return { engine: "jsc", status: "ok", lastMenuCommand: this.lastMenuCommand || "none" };
          }
        };
        """
        try Data(jsCode.utf8).write(to: bundleV1.appendingPathComponent("index.js"))
        let templateData = Data("%PDF-1.3\nTest fixture for bounded file reading".utf8)
        try templateData.write(to: bundleV1.appendingPathComponent("icon-template.pdf"))

        let registry = PluginRegistry()
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let dataStore = PluginDataStore(mode: .ephemeral)
        let manager = ExternalPluginManager(
            mode: .persistent(directoryURL: tempRoot.appendingPathComponent("Installed", isDirectory: true)),
            registry: registry,
            settingsStore: settingsStore,
            dataStore: dataStore
        )

        let review = await manager.reviewBundle(at: bundleV1)
        XCTAssertTrue(review.canInstall)
        XCTAssertFalse(review.isUpgrade)
        XCTAssertEqual(review.capabilityDiff?.requiresUserApproval, true)

        // Must refuse install without explicit capability approval.
        do {
            _ = try await manager.installBundle(at: bundleV1, approvedCapabilities: false)
            XCTFail("Expected capabilityApprovalRequired")
        } catch let err as ExternalPluginInstallError {
            if case .capabilityApprovalRequired = err { } else { XCTFail("Unexpected: \(err)") }
        }

        // Approve & install!
        let installed = try await manager.installBundle(at: bundleV1, approvedCapabilities: true)
        XCTAssertEqual(installed.pluginID, "com.community.jscdemo")
        let activeMenus = await registry.pinnedMenuBarMenus(pluginIDs: [manifestV1.id])
        let activeMenu = try XCTUnwrap(activeMenus.first)
        XCTAssertEqual(activeMenu.items.map(\.id), ["jsc.run"])
        XCTAssertEqual(activeMenu.iconTemplateData, templateData)
        try await registry.executePinnedMenuBarItem(pluginID: manifestV1.id, itemID: "jsc.run", registrationID: activeMenu.registrationID)

        // Verify live JSC execution through PluginRegistry!
        let hubSnap = await registry.renderDeclarativeHubView(pluginID: "com.community.jscdemo", searchQuery: "Jade", fieldValues: [:])
        XCTAssertEqual(hubSnap?.title, "JSC Demo")
        XCTAssertEqual(hubSnap?.nodes.count, 1)

        let flowOut = try await registry.executeFlowStep(
            pluginID: "com.community.jscdemo",
            stepID: "jsc.shout",
            inputs: [PluginFlowItem(kind: .text, data: Data("weave".utf8), text: "weave", stem: "note", fileExtension: "txt")],
            parameters: [:]
        )
        XCTAssertEqual(flowOut.first?.text, "WEAVE!")

        let asset = WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("jade"), contentFingerprint: "fp-jsc")
        let transformOut = try await registry.applyAssetTransform(pluginID: "com.community.jscdemo", transformID: "jsc.upper", asset: asset)
        XCTAssertEqual(transformOut, .text("[JADE]"))

        let hits = await registry.searchWorkspace(query: "hello", mistEnabled: false)
        XCTAssertEqual(hits.first?.title, "JSC Hit: hello")

        let dlRes = try await registry.executeDeepLink(PluginDeepLinkRequest(pluginID: "com.community.jscdemo", action: "echo"))
        XCTAssertEqual(dlRes.message, "jsc:echo")

        let metrics = await registry.collectDiagnosticMetrics()
        XCTAssertEqual(metrics["com.community.jscdemo"]?["engine"], "jsc")
        XCTAssertEqual(metrics["com.community.jscdemo"]?["lastMenuCommand"], "jsc.run")

        // Persisted disabled external plugins must stay dormant even when opting into onLaunch.
        let installedRoot = URL(fileURLWithPath: installed.installedBundlePath, isDirectory: true)
        let restartRegistry = PluginRegistry()
        let restartManager = ExternalPluginManager(
            mode: .persistent(directoryURL: installedRoot.deletingLastPathComponent()),
            registry: restartRegistry,
            settingsStore: .init(mode: .ephemeral),
            dataStore: .init(mode: .ephemeral)
        )
        let restartErrors = await restartManager.loadPersistedBundles(disabledPluginIDs: [manifestV1.id])
        let restarted = await restartRegistry.snapshot(id: manifestV1.id)
        XCTAssertEqual(restartErrors, [:])
        XCTAssertEqual(restarted?.state, .disabled)
        XCTAssertNil(restarted?.lastActivationDurationMs)
        try await restartRegistry.setEnabled(true, id: manifestV1.id)
        let restartedMenus = await restartRegistry.pinnedMenuBarMenus(pluginIDs: [manifestV1.id])
        XCTAssertEqual(restartedMenus.count, 1)
        XCTAssertEqual(restartedMenus.first?.iconTemplateData, templateData)
        await restartRegistry.deactivateAll()

        // Tampering with an installed bundle by replacing an asset with a symlink must be rejected
        // at bundle validation time AND still drop iconTemplateData via O_NOFOLLOW defense-in-depth.
        let installedIcon = installedRoot.appendingPathComponent("icon-template.pdf")
        let externalFile = tempRoot.appendingPathComponent("user-owned.pdf")
        try templateData.write(to: externalFile)
        try FileManager.default.removeItem(at: installedIcon)
        try FileManager.default.createSymbolicLink(at: installedIcon, withDestinationURL: externalFile)

        let tamperedRegistry = PluginRegistry()
        let tamperedManager = ExternalPluginManager(
            mode: .persistent(directoryURL: installedRoot.deletingLastPathComponent()),
            registry: tamperedRegistry,
            settingsStore: .init(mode: .ephemeral),
            dataStore: .init(mode: .ephemeral)
        )
        let tamperedErrors = await tamperedManager.loadPersistedBundles(disabledPluginIDs: [manifestV1.id])
        XCTAssertEqual(tamperedErrors[installedRoot.lastPathComponent], "validation_failed")
        let tamperedSnapshot = await tamperedRegistry.snapshot(id: manifestV1.id)
        XCTAssertNil(tamperedSnapshot)

        XCTAssertThrowsError(
            try JSCSandboxedPlugin.load(bundleURL: installedRoot, currentKernelVersion: SemanticVersion(major: 0, minor: 2, patch: 0))
        )
        XCTAssertThrowsError(
            try POSIXAtomicFileStore.readRegularFile(fileName: "icon-template.pdf", inDirectory: installedRoot, maxBytes: 128 * 1024)
        )

        // Uninstall cleanly removes from registry & managed directory!
        try await manager.uninstallPlugin(id: "com.community.jscdemo")
        let afterUninstall = await registry.snapshot(id: "com.community.jscdemo")
        XCTAssertNil(afterUninstall)
        XCTAssertFalse(FileManager.default.fileExists(atPath: installed.installedBundlePath))
    }

    func testExtensionKitHostSkeletonInspectionXPCAndCrashIsolation() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-extkit-\(UUID().uuidString)", isDirectory: true)
        let bundle = tempRoot.appendingPathComponent("demo-ext.weaveplugin", isDirectory: true)
        let appexContents = bundle
            .appendingPathComponent("DemoWorker.appex", isDirectory: true)
            .appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: appexContents, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let infoPlist: [String: Any] = [
            "CFBundleIdentifier": "com.community.extdemo.worker",
            "CFBundleShortVersionString": "2.1.0",
            "EXAppExtensionAttributes": [
                "EXExtensionPointIdentifier": ExtensionKitHostConfig.extensionPointIdentifier
            ]
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: infoPlist, format: .xml, options: 0)
        try plistData.write(to: appexContents.appendingPathComponent("Info.plist"))

        let inspection = try ExtensionKitBundleInspector.inspect(bundleURL: bundle)
        XCTAssertEqual(inspection.bundleIdentifier, "com.community.extdemo.worker")
        XCTAssertTrue(inspection.matchesWeaveExtensionPoint)

        let transport = MockExtensionKitTransport()
        let manifest = PluginManifest(
            id: "com.community.extdemo",
            displayNameKey: "ext.title",
            version: "2.1.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [.localProcessStatus],
            canDisable: true
        )
        let hostPlugin = ExtensionKitHostPlugin(
            manifest: manifest,
            bundleURL: bundle,
            inspection: inspection,
            contributions: ExternalPluginContributionsManifest(
                flowSteps: [FlowStepDescriptor(id: "xpc.step", titleKey: "xpc.step", inputTypeIdentifiers: ["public.text"], outputTypeIdentifiers: ["public.text"])],
                menuBarItems: [PluginMenuBarItemDescriptor(id: "xpc.menu", pluginID: manifest.id, titleKey: "xpc.menu")],
                supportsMenuBarPin: true,
                supportsWorkspaceSearch: true,
                supportsDiagnostics: true
            ),
            transport: transport
        )
        let registry = PluginRegistry()
        try await registry.register(hostPlugin)
        let dormantMenus = await registry.pinnedMenuBarMenus(pluginIDs: [manifest.id])
        let dormantMenu = try XCTUnwrap(dormantMenus.first)
        XCTAssertEqual(hostPlugin.processState, .idle)
        try await registry.executePinnedMenuBarItem(pluginID: manifest.id, itemID: "xpc.menu", registrationID: dormantMenu.registrationID)
        let startupCommands = await transport.receivedCommands
        XCTAssertEqual(startupCommands, [.activate, .executeMenuBarItem])
        XCTAssertEqual(hostPlugin.processState, .running)

        let flowOut = try await registry.executeFlowStep(pluginID: manifest.id, stepID: "xpc.step", inputs: [], parameters: [:])
        XCTAssertEqual(flowOut.first?.text, "xpc-out")
        let hits = await registry.searchWorkspace(query: "xpc", mistEnabled: false)
        XCTAssertEqual(hits.first?.id, "xpc-hit")

        // Simulate out-of-process crash: host stays alive and reports `.processInterrupted`.
        await transport.simulateCrash()
        XCTAssertEqual(hostPlugin.processState, .interrupted)
        XCTAssertEqual(hostPlugin.interruptionCount, 1)
        do {
            _ = try await registry.executeFlowStep(pluginID: manifest.id, stepID: "xpc.step", inputs: [], parameters: [:])
            XCTFail("Expected processInterrupted")
        } catch let err as ExtensionKitHostError {
            XCTAssertEqual(err, .processInterrupted(pluginID: manifest.id))
        }
    }

    @MainActor
    func testDeclarativeJadeRendererTaskMetadataAndCustomProfilesPersistence() async throws {
        let snapshot = JadeDeclarativeViewSnapshot(
            title: "Declarative Test",
            subtitle: "Subtitle",
            iconName: "plugins",
            nodes: [
                .section(id: "s1", title: "Overview", children: [
                    .card(id: "c1", title: "Card", subtitle: "Sub", iconName: "plugins", children: [
                        .text(id: "t1", content: "Body", style: .body),
                        .keyValue(id: "kv1", label: "Key", value: "Val", monospaced: true),
                        .badge(id: "b1", title: "Active", iconName: "checkCircle", tone: .emerald),
                        .progress(id: "p1", label: "Sync", fraction: 0.65),
                        .textInput(id: "in1", fieldID: "name", label: "Name", placeholder: "Type…", value: "Jade"),
                        .toggleInput(id: "tg1", fieldID: "enabled", title: "Enabled", isOn: true),
                        .actionButton(id: "act1", title: "Run", iconName: "play", actionID: "go", emphasis: .primary),
                        .divider(id: "d1"),
                        .emptyState(id: "e1", iconName: "plugins", title: "Empty", subtitle: "Nothing yet")
                    ])
                ])
            ]
        )

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let view = JadeDeclarativeViewRenderer(
                pluginID: "com.example.render",
                surfaceID: "test",
                snapshot: snapshot,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .environment(\.colorScheme, scheme)
            .frame(width: 480, height: 520)

            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 480, height: 520)
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(host.bounds.size, NSSize(width: 480, height: 520))
        }

        // TaskEngine propagates plugin metadata & feedback policy.
        let engine = TaskEngine()
        let tid = await engine.submit(TaskSubmission(
            kind: "plugin.custom.task",
            pluginID: "com.example.full",
            titleKey: "full.task.title",
            titleFallback: "Custom Task",
            feedbackPolicy: .toast
        ))
        let record = await engine.record(id: tid)
        XCTAssertEqual(record?.pluginID, "com.example.full")
        XCTAssertEqual(record?.titleKey, "full.task.title")
        XCTAssertEqual(record?.feedbackPolicy, .toast)

        // CustomWorkspaceProfile round-trip persistence in SettingsStore.
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-profiles-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("settings.json")
        let customProfile = CustomWorkspaceProfile(name: "Deep Focus", disabledPluginIDs: ["builtin.capture"], enablesMistShield: true)
        let store1 = SettingsStore(mode: .persistent(fileURL: fileURL))
        try store1.update { prefs in
            prefs.customWorkspaceProfiles = [customProfile]
            prefs.activeCustomProfileID = customProfile.id
        }
        let store2 = SettingsStore(mode: .persistent(fileURL: fileURL))
        XCTAssertEqual(store2.current.customWorkspaceProfiles, [customProfile])
        XCTAssertEqual(store2.current.activeCustomProfileID, customProfile.id)
    }
}

private actor PluginActivationGate {
    private var started = false
    private var released = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func pauseUntilReleased() async {
        started = true
        let waiters = startWaiters
        startWaiters.removeAll()
        waiters.forEach { $0.resume() }
        guard !released else { return }
        await withCheckedContinuation { releaseWaiters.append($0) }
    }

    func waitUntilStarted() async {
        guard !started else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }

    func release() {
        released = true
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

private final class PausedDeepLinkPlugin: @unchecked Sendable, WeavePlugin, DeepLinkContributing {
    let manifest = PluginManifest(
        id: "com.example.paused-deep-link",
        displayNameKey: "paused.title",
        version: "1.0.0",
        minKernelVersion: "0.1.0",
        tier: .builtInCore,
        requiredCapabilities: [],
        activationEvents: [.onCommand("com.example.paused-deep-link.ping")],
        canDisable: true
    )
    let supportedDeepLinkActions = ["ping"]
    let mistSafeDeepLinkActions: Set<String> = ["ping"]
    private let gate: PluginActivationGate

    init(gate: PluginActivationGate) { self.gate = gate }

    func activate(context: PluginContext) async throws {
        await gate.pauseUntilReleased()
    }

    func deactivate() async {}

    func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        PluginDeepLinkResponse(succeeded: true, message: request.action)
    }
}

private final class LockBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T
    init(_ value: T) { _value = value }
    var value: T {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
