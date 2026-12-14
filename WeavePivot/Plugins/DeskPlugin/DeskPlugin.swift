import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem

/// Decoupled host navigation hooks injected by the composition root (`App/`) so `DeskPlugin`
/// never imports sibling plugins or AppKit shell controllers (`BKD-03`, `ADR-016`).
public struct DeskPluginHostActions: Sendable {
    public var openDeskHub: @MainActor (UUID?) -> Void
    public var pasteFromSystemPasteboard: @MainActor () async -> Int
    public var localize: @Sendable (String) -> String

    public init(
        openDeskHub: @escaping @MainActor (UUID?) -> Void = { _ in },
        pasteFromSystemPasteboard: @escaping @MainActor () async -> Int = { 0 },
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.openDeskHub = openDeskHub
        self.pasteFromSystemPasteboard = pasteFromSystemPasteboard
        self.localize = localize
    }
}

/// V0.1–V1.0 Built-in Weave Desk Plugin (`DESK-01`, `DESK-02`, `ADR-016`, `ADR-022`).
/// Upgraded to full microkernel contracts: Island drop intake, executable quick commands,
/// Desk batch/context actions, federated workspace search, declarative settings + live observer,
/// `weavepivot://` deep links, redacted diagnostics, and `KernelEventBus` observation.
public final class DeskPlugin: @unchecked Sendable,
    WeavePlugin,
    IslandDropHandling,
    HubSidebarContributing,
    QuickCommandExecuting,
    DeskContextExecuting,
    WorkspaceSearchContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DeepLinkContributing,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.desk

    public let manifest: PluginManifest
    public let acceptedDropTypeIdentifiers = ["public.file-url", "public.utf8-plain-text", "public.png"]
    public let sidebarItem = HubSidebarDescriptor(
        id: "desk",
        titleKey: "island.action.desk",
        iconName: "desk",
        order: 5
    )
    public let quickCommands = [
        QuickCommandDescriptor(
            id: "desk.openHub",
            titleKey: "island.command.openHub",
            iconSystemName: "desk"
        ),
        QuickCommandDescriptor(
            id: "desk.pasteToDesk",
            titleKey: "plugin.desk.cmd.pasteToDesk",
            iconSystemName: "saveToDesk"
        )
    ]
    public let deskContextActions: [DeskContextActionDescriptor] = [
        DeskContextActionDescriptor(
            id: "desk.action.copyMergedText",
            titleKey: "plugin.desk.context.copyMergedText",
            supportedTypeIdentifiers: ["public.utf8-plain-text"],
            iconSystemName: "merge"
        )
    ]
    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: DeskPlugin.pluginID,
        titleKey: "island.action.desk",
        iconName: "desk",
        order: 5,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 1,
                sections: [
                    PluginSettingSection(
                        id: "desk.preferences",
                        titleKey: "plugin.desk.settings.section",
                        fields: [
                            PluginSettingField(
                                id: "deskDefaultViewMode",
                                titleKey: "plugin.desk.settings.defaultViewMode",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "list", titleKey: "plugin.desk.settings.viewList"),
                                        PluginSettingOption(id: "grid", titleKey: "plugin.desk.settings.viewGrid")
                                    ],
                                    defaultOptionID: "list"
                                )
                            ),
                            PluginSettingField(
                                id: "deskDoubleClickAction",
                                titleKey: "plugin.desk.settings.doubleClickAction",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: DeskDoubleClickAction.quickLook.rawValue, titleKey: "plugin.desk.settings.doubleClick.quickLook"),
                                        PluginSettingOption(id: DeskDoubleClickAction.openWindow.rawValue, titleKey: "plugin.desk.settings.doubleClick.openWindow"),
                                        PluginSettingOption(id: DeskDoubleClickAction.copy.rawValue, titleKey: "plugin.desk.settings.doubleClick.copy")
                                    ],
                                    defaultOptionID: DeskDoubleClickAction.quickLook.rawValue
                                )
                            ),
                            PluginSettingField(
                                id: "deskCopyExternalFilesOnImport",
                                titleKey: "plugin.desk.settings.copyExternalOnImport",
                                control: .toggle(defaultValue: false),
                                requiresCapability: .externalFileBookmark
                            ),
                            PluginSettingField(
                                id: "deskRemoveUnpinnedAfterDragOut",
                                titleKey: "plugin.desk.settings.removeUnpinnedAfterDragOut",
                                control: .toggle(defaultValue: false)
                            ),
                            PluginSettingField(
                                id: "deskUnpinnedCleanupReminderDays",
                                titleKey: "settings.desk.cleanupReminder",
                                control: .dropdown(
                                    options: [
                                        PluginSettingOption(id: "off", titleKey: "settings.clipboard.ephemeralBurn.off"),
                                        PluginSettingOption(id: "7", titleKey: "plugin.desk.settings.cleanup7Days"),
                                        PluginSettingOption(id: "30", titleKey: "plugin.desk.settings.cleanup30Days"),
                                        PluginSettingOption(id: "90", titleKey: "plugin.desk.settings.cleanup90Days")
                                    ],
                                    defaultOptionID: "off"
                                )
                            )
                        ]
                    )
                ]
            )
        )
    )
    public let supportedDeepLinkActions = ["open", "paste"]
    public let mistSafeDeepLinkActions: Set<String> = ["open"]

    public let store: DeskStore
    private let stateLock = NSLock()
    private var _hostActions: DeskPluginHostActions
    private var _activeContext: PluginContext?
    private var _eventStreamTask: Task<Void, Never>?

    public var hostActions: DeskPluginHostActions {
        get { stateLock.withLock { _hostActions } }
        set { stateLock.withLock { _hostActions = newValue } }
    }

    private var activeContext: PluginContext? {
        stateLock.withLock { _activeContext }
    }

    public init(store: DeskStore, hostActions: DeskPluginHostActions = DeskPluginHostActions()) {
        self.store = store
        self._hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "island.action.desk",
            summaryKey: "plugin.summary.desk",
            iconName: "desk",
            category: .core,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .externalFileBookmark, .pasteboardWrite],
            activationEvents: [.onLaunch],
            canDisable: false
        )
    }

    deinit {
        let task = stateLock.withLock { () -> Task<Void, Never>? in
            let current = _eventStreamTask
            _eventStreamTask = nil
            return current
        }
        task?.cancel()
    }

    public func activate(context: PluginContext) async throws {
        guard context.hasCapability(.assetStoreReadWrite),
              context.hasCapability(.externalFileBookmark) else {
            return
        }
        stateLock.withLock { _activeContext = context }
        await applyStoredSettings(from: context.services?.settings)
        await MainActor.run {
            store.observeTasks()
        }
        await store.reload()
        startEventObservation(from: context.services?.eventBus)
    }

    public func deactivate() async {
        let previousTask = stateLock.withLock { () -> Task<Void, Never>? in
            let task = _eventStreamTask
            _eventStreamTask = nil
            _activeContext = nil
            return task
        }
        previousTask?.cancel()
        await MainActor.run {
            store.stopObservingTasks()
        }
    }

    public var isActivated: Bool { activeContext != nil }

    // MARK: - Island Drop Intake

    public func handleIslandDrop(urls: [URL], typeIdentifiers: [String]) async throws -> String? {
        guard !urls.isEmpty else { return nil }
        let ingested = await store.ingestDroppedURLs(urls)
        guard let first = ingested.first else { return nil }
        if ingested.count == 1 {
            return first.defaultDisplayTitle
        }
        return "\(first.defaultDisplayTitle) +\(ingested.count - 1)"
    }

    // MARK: - Quick Commands

    public func executeQuickCommand(commandID: String) async throws {
        switch commandID {
        case "desk.openHub":
            await hostActions.openDeskHub(nil)
        case "desk.pasteToDesk":
            let count = await hostActions.pasteFromSystemPasteboard()
            if count > 0 {
                await activeContext?.services?.feedback?.performHaptic(.confirmation)
            }
        default:
            break
        }
    }

    // MARK: - Desk Context & Batch Actions

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        guard !assets.isEmpty else { return }
        switch actionID {
        case "desk.action.copyMergedText":
            let texts = assets.compactMap(\.readableText)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            guard !texts.isEmpty else { return }
            let merged = texts.joined(separator: "\n\n")
            if let pb = activeContext?.services?.pasteboard {
                _ = await pb.writeText(merged, currentHostOnly: true)
            }
            await activeContext?.services?.feedback?.performHaptic(.confirmation)
        default:
            break
        }
    }

    // MARK: - Federated Workspace Search

    @MainActor public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        // Strict Mist Shield compliance (`ADR-009`): never surface resident user assets when masked.
        guard !mistEnabled else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let needle = trimmed.lowercased()
        let items = await store.searchLibrary(trimmed, limit: 8)
        guard !store.mistEnabled else { return [] }
        return items.map { asset in
            let title = asset.preferredDisplayTitle
            let score = title.lowercased().contains(needle) ? 0.92 : 0.76
            return PluginSearchResult(
                id: "desk.asset.\(asset.id.uuidString)",
                pluginID: Self.pluginID,
                title: title,
                subtitle: asset.tags.isEmpty ? nil : asset.tags.prefix(3).joined(separator: " · "),
                iconName: JadeIconName.forAsset(asset).rawValue,
                categoryLabel: hostActions.localize("island.action.desk"),
                score: score
            )
        }
    }

    @MainActor public func openSearchResult(_ result: PluginSearchResult) async {
        guard result.id.hasPrefix("desk.asset."),
              let assetID = UUID(uuidString: String(result.id.dropFirst("desk.asset.".count))),
              !store.mistEnabled else { return }
        await store.revealAssets(ids: [assetID])
        guard store.items.contains(where: { $0.id == assetID }), !store.mistEnabled else { return }
        hostActions.openDeskHub(assetID)
    }

    // MARK: - Live Settings Observer

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await applySetting(key: key, value: value)
    }

    private func applyStoredSettings(from broker: (any PluginSettingsBroker)?) async {
        guard let broker else { return }
        let all = await broker.allValues()
        for (key, value) in all {
            await applySetting(key: key, value: value)
        }
    }

    private func applySetting(key: String, value: PluginSettingValue?) async {
        switch key {
        case "deskDefaultViewMode":
            if let raw = value?.stringValue, let mode = DeskViewMode(rawValue: raw) {
                await MainActor.run {
                    store.applyPersistedViewPreferences(viewMode: mode, isSortReversed: store.isSortReversed)
                }
            }
        case "deskCopyExternalFilesOnImport":
            let copy = value?.boolValue ?? false
            await MainActor.run {
                store.copyExternalFilesOnImport = copy
            }
        case "deskDoubleClickAction":
            let action = value?.stringValue.flatMap(DeskDoubleClickAction.init(rawValue:)) ?? .quickLook
            await MainActor.run {
                store.doubleClickAction = action
            }
        case "deskRemoveUnpinnedAfterDragOut":
            let removeAfterDragOut = value?.boolValue ?? false
            await MainActor.run {
                store.removeUnpinnedAfterDragOut = removeAfterDragOut
            }
        case "deskUnpinnedCleanupReminderDays":
            let days = value?.stringValue.flatMap(Int.init)
            await MainActor.run {
                store.setUnpinnedCleanupReminderDays(days)
            }
            await store.scanStaleUnpinnedAssets(force: true)
        default:
            break
        }
    }

    // MARK: - Deep Links

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        switch request.action {
        case "open":
            let assetID = request.parameters["asset"].flatMap(UUID.init(uuidString:))
            if let assetID, !(await store.mistEnabled) {
                await store.revealAssets(ids: [assetID])
            }
            await MainActor.run {
                hostActions.openDeskHub(store.mistEnabled ? nil : assetID)
            }
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "paste":
            let count = await hostActions.pasteFromSystemPasteboard()
            return PluginDeepLinkResponse(succeeded: count > 0, message: nil)
        default:
            throw PluginDeepLinkError.unsupportedAction(pluginID: Self.pluginID, action: request.action)
        }
    }

    // MARK: - Redacted Diagnostics

    public func diagnosticMetrics() async -> [String: String] {
        await MainActor.run {
            return [
                "deskItemCount": "\(store.totalDeskCount)",
                "pinnedCount": "\(store.pinnedDeskCount)",
                "selectedCount": "\(store.selection.selectedIDs.count)",
                "activeTaskCount": "\(store.tasks.count)",
                "viewMode": store.viewMode.rawValue,
                "doubleClickAction": store.doubleClickAction.rawValue,
                "copyExternalOnImport": store.copyExternalFilesOnImport ? "true" : "false",
                "removeUnpinnedAfterDragOut": store.removeUnpinnedAfterDragOut ? "true" : "false",
                "unpinnedCleanupReminderDays": store.unpinnedCleanupReminderDays.map(String.init) ?? "off",
                "staleUnpinnedCount": "\(store.staleUnpinnedCount)"
            ]
        }
    }

    // MARK: - Kernel Event Observation

    private func startEventObservation(from bus: (any PluginEventSubscribing)?) {
        let nextTask: Task<Void, Never>? = bus.map { bus in
            Task { [weak self] in
                let stream = bus.events()
                for await event in stream {
                    guard !Task.isCancelled, let self else { break }
                    switch event {
                    case .mistShieldChanged(let enabled):
                        await MainActor.run {
                            self.store.setMistEnabled(enabled)
                        }
                    case .assetCollected(_, _, let scopes) where scopes.contains(.deskResident):
                        await self.store.reload()
                    default:
                        break
                    }
                }
            }
        }
        let previousTask = stateLock.withLock { () -> Task<Void, Never>? in
            let previous = _eventStreamTask
            _eventStreamTask = nextTask
            return previous
        }
        previousTask?.cancel()
    }
}
