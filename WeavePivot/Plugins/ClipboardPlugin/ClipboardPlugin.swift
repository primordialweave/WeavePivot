import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI

/// Decoupled host hooks injected by `App/` so `ClipboardPlugin` never imports AppKit shell views
/// or sibling plugins (`BKD-03`, `ADR-016`).
public struct ClipboardPluginHostActions: Sendable {
    public var openClipboardHub: @MainActor (UUID?) -> Void
    public var setMistEnabled: @MainActor (Bool) -> Void
    public var popAndPasteNextFromQueue: @MainActor () async -> Void
    public var toggleQuickMenu: @MainActor () -> Void
    public var localize: @Sendable (String) -> String

    public init(
        openClipboardHub: @escaping @MainActor (UUID?) -> Void = { _ in },
        setMistEnabled: @escaping @MainActor (Bool) -> Void = { _ in },
        popAndPasteNextFromQueue: @escaping @MainActor () async -> Void = {},
        toggleQuickMenu: @escaping @MainActor () -> Void = {},
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.openClipboardHub = openClipboardHub
        self.setMistEnabled = setMistEnabled
        self.popAndPasteNextFromQueue = popAndPasteNextFromQueue
        self.toggleQuickMenu = toggleQuickMenu
        self.localize = localize
    }
}

/// V0.1–V1.0 Built-in Clipboard History, Phrases & Sequential Paste Queue Plugin (`CLIP-01..03`, `ADR-016`, `ADR-022`).
/// Upgraded to full microkernel contracts: executable commands/shortcuts, Desk queue & snippet actions,
/// Weft plain-text/Markdown transforms, Mist-aware Pinyin federated search, `weavepivot://` deep links,
/// redacted diagnostics, and `KernelEventBus` observation with strict zero-cost teardown on deactivation.
public final class ClipboardPlugin: @unchecked Sendable,
    WeavePlugin,
    IslandWingContributing,
    IslandPanelContributing,
    HubSidebarContributing,
    FlowStepExecuting,
    QuickCommandExecuting,
    ShortcutExecuting,
    DeskContextExecuting,
    AssetTransformContributing,
    WorkspaceSearchContributing,
    SettingsContributing,
    DeepLinkContributing,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.clipboard

    public let manifest: PluginManifest
    public let islandWingSlotID = "clipboard.wing"
    public let acceptedDropTypeIdentifiers = ["public.file-url", "public.utf8-plain-text", "public.url"]
    public let sidebarItem = HubSidebarDescriptor(
        id: "clipboard",
        titleKey: "island.action.clipboard",
        iconName: "clipboard",
        order: 10
    )
    public let flowSteps: [FlowStepDescriptor] = [
        FlowStepDescriptor(
            id: "clipboard.flow.textTransform",
            titleKey: "plugin.clipboard.flow.textTransform",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "textReplace",
            parameters: [
                PluginSettingField(
                    id: "transform",
                    titleKey: "clipboard.action.transform",
                    control: .dropdown(
                        options: [
                            PluginSettingOption(id: TextTransformKind.stripMarkdown.rawValue, titleKey: TextTransformKind.stripMarkdown.localizationKey),
                            PluginSettingOption(id: TextTransformKind.collapseNewlines.rawValue, titleKey: TextTransformKind.collapseNewlines.localizationKey),
                            PluginSettingOption(id: TextTransformKind.trimWhitespace.rawValue, titleKey: TextTransformKind.trimWhitespace.localizationKey),
                            PluginSettingOption(id: TextTransformKind.uppercase.rawValue, titleKey: TextTransformKind.uppercase.localizationKey),
                            PluginSettingOption(id: TextTransformKind.lowercase.rawValue, titleKey: TextTransformKind.lowercase.localizationKey),
                            PluginSettingOption(id: TextTransformKind.camelCase.rawValue, titleKey: TextTransformKind.camelCase.localizationKey),
                            PluginSettingOption(id: TextTransformKind.urlEncode.rawValue, titleKey: TextTransformKind.urlEncode.localizationKey),
                            PluginSettingOption(id: TextTransformKind.urlDecode.rawValue, titleKey: TextTransformKind.urlDecode.localizationKey),
                            PluginSettingOption(id: TextTransformKind.cleanTrackingURL.rawValue, titleKey: TextTransformKind.cleanTrackingURL.localizationKey)
                        ],
                        defaultOptionID: TextTransformKind.stripMarkdown.rawValue
                    )
                )
            ],
            category: .textClean,
            supportsPerItemConcurrency: true,
            keywords: "text markdown transform case url wenben bianhuan 文本 变换 去Markdown"
        ),
        FlowStepDescriptor(
            id: "clipboard.flow.mergeText",
            titleKey: "plugin.clipboard.flow.mergeText",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"],
            iconName: "merge",
            parameters: [
                PluginSettingField(
                    id: "separator",
                    titleKey: "plugin.clipboard.param.separator",
                    control: .segmented(
                        options: [
                            PluginSettingOption(id: "blankLine", titleKey: "plugin.clipboard.param.sepBlankLine"),
                            PluginSettingOption(id: "newline", titleKey: "clipboard.merge.newline"),
                            PluginSettingOption(id: "divider", titleKey: "plugin.clipboard.param.sepDivider")
                        ],
                        defaultOptionID: "blankLine"
                    )
                )
            ],
            category: .textClean,
            supportsPerItemConcurrency: false,
            keywords: "merge join text combine hebing wenben 合并 拼接文本"
        )
    ]

    public let quickCommands = [
        QuickCommandDescriptor(
            id: "clipboard.showHistory",
            titleKey: "shortcut.action.showClipboard",
            iconSystemName: "clipboard"
        ),
        QuickCommandDescriptor(
            id: "clipboard.toggleMist",
            titleKey: "shortcut.action.toggleMist",
            iconSystemName: "mistVeil"
        ),
        QuickCommandDescriptor(
            id: "clipboard.pasteQueueNext",
            titleKey: "shortcut.action.pasteQueueNext",
            iconSystemName: "queue"
        ),
        QuickCommandDescriptor(
            id: "clipboard.quickMenu",
            titleKey: "shortcut.action.clipboardQuickMenu",
            iconSystemName: "cursor"
        )
    ]
    public let shortcutDescriptors: [PluginShortcutDescriptor] = [
        GlobalShortcutAction.showClipboard.descriptor,
        GlobalShortcutAction.clipboardQuickMenu.descriptor,
        GlobalShortcutAction.pasteQueueNext.descriptor
    ]
    public let deskContextActions: [DeskContextActionDescriptor] = [
        DeskContextActionDescriptor(
            id: "clipboard.desk.addToQueue",
            titleKey: "plugin.clipboard.context.addToQueue",
            supportedTypeIdentifiers: ["public.item"],
            iconSystemName: "queue"
        ),
        DeskContextActionDescriptor(
            id: "clipboard.desk.saveAsPhrase",
            titleKey: "plugin.clipboard.context.saveAsPhrase",
            supportedTypeIdentifiers: ["public.utf8-plain-text"],
            iconSystemName: "bookmark"
        )
    ]
    public let assetTransforms: [PluginAssetTransformDescriptor] = [
        PluginAssetTransformDescriptor(
            id: "clipboard.transform.cleanPlainText",
            pluginID: ClipboardPlugin.pluginID,
            titleKey: "plugin.clipboard.transform.cleanPlainText",
            iconName: "textClean",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "clipboard.transform.stripMarkdown",
            pluginID: ClipboardPlugin.pluginID,
            titleKey: "plugin.clipboard.transform.stripMarkdown",
            iconName: "fileMarkdown",
            supportedKinds: [.text]
        ),
        PluginAssetTransformDescriptor(
            id: "clipboard.transform.translateOffline",
            pluginID: ClipboardPlugin.pluginID,
            titleKey: "plugin.clipboard.transform.translateOffline",
            iconName: "translateText",
            supportedKinds: [.text]
        )
    ]
    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: ClipboardPlugin.pluginID,
        titleKey: "island.action.clipboard",
        iconName: "clipboard",
        order: 10,
        presentation: .builtInCustom
    )
    public let supportedDeepLinkActions = ["open", "mist", "pasteNext", "clearQueue"]
    // `"mist"` is intentionally excluded from `mistSafeDeepLinkActions` so external deep links can only enable Mist Shield, never turn it off (`P1-7`).
    public let mistSafeDeepLinkActions: Set<String> = ["open", "clearQueue"]

    public let store: ClipboardStore
    public let liveMonitoring: Bool
    private let stateLock = NSLock()
    private var _hostActions: ClipboardPluginHostActions
    private var _translationService: any OfflineTranslationProviding = RoutedTranslationService()
    private var _activeContext: PluginContext?
    private var _eventStreamTask: Task<Void, Never>?

    public var translationService: any OfflineTranslationProviding {
        get { stateLock.withLock { _translationService } }
        set { stateLock.withLock { _translationService = newValue } }
    }

    public var hostActions: ClipboardPluginHostActions {
        get { stateLock.withLock { _hostActions } }
        set { stateLock.withLock { _hostActions = newValue } }
    }

    private var activeContext: PluginContext? {
        stateLock.withLock { _activeContext }
    }

    public init(
        store: ClipboardStore,
        liveMonitoring: Bool,
        hostActions: ClipboardPluginHostActions = ClipboardPluginHostActions()
    ) {
        self.store = store
        self.liveMonitoring = liveMonitoring
        self._hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "island.action.clipboard",
            summaryKey: "plugin.summary.clipboard",
            iconName: "clipboard",
            category: .productivity,
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .builtInCore,
            requiredCapabilities: [.pasteboardObserve, .pasteboardWrite, .assetStoreReadWrite, .localVision],
            optionalCapabilities: [.accessibilityEventPost, .localTranslation],
            activationEvents: [.onLaunch],
            canDisable: true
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
              context.hasCapability(.pasteboardObserve),
              context.hasCapability(.pasteboardWrite) else {
            return
        }
        stateLock.withLock { _activeContext = context }
        _ = try? await store.repository.reconcileOrphanedBlobs()
        await store.reload()
        if liveMonitoring {
            await MainActor.run {
                store.startMonitoring()
            }
        }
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
            store.stopMonitoring()
            store.onWingClaimChanged?(nil)
        }
    }

    public var isActivated: Bool { activeContext != nil }

    // MARK: - Executable Flow Steps (`FLOW-P1-04`)

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        guard !inputs.isEmpty else { return [] }
        switch stepID {
        case "clipboard.flow.textTransform":
            let rawKind = parameters["transform"]?.stringValue ?? TextTransformKind.stripMarkdown.rawValue
            let kind = TextTransformKind(rawValue: rawKind) ?? .stripMarkdown
            return try inputs.map { item in
                let raw = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                let transformed = AssetContextDetector.transform(raw, using: kind) ?? raw
                return PluginFlowItem(
                    kind: .text,
                    data: Data(transformed.utf8),
                    text: transformed,
                    stem: item.stem,
                    fileExtension: "txt",
                    metadata: item.metadata
                )
            }

        case "clipboard.flow.mergeText":
            let sepMode = parameters["separator"]?.stringValue ?? "blankLine"
            let separator: String = switch sepMode {
            case "newline": "\n"
            case "divider": "\n\n---\n\n"
            default: "\n\n"
            }
            let parts = try inputs.compactMap { item -> String? in
                guard item.kind == .text else { return nil }
                let text = try item.text ?? String(decoding: item.readPayloadData(), as: UTF8.self)
                return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
            }
            guard !parts.isEmpty else { return [] }
            let merged = parts.joined(separator: separator)
            return [PluginFlowItem(
                kind: .text,
                data: Data(merged.utf8),
                text: merged,
                stem: "WeavePivot-Merged",
                fileExtension: "txt"
            )]

        default:
            return inputs
        }
    }

    // MARK: - Quick Commands & Shortcuts

    public func executeQuickCommand(commandID: String) async throws {
        switch commandID {
        case "clipboard.showHistory":
            await hostActions.openClipboardHub(nil)
        case "clipboard.toggleMist":
            let next = await MainActor.run { !store.mistEnabled }
            await hostActions.setMistEnabled(next)
        case "clipboard.pasteQueueNext":
            await hostActions.popAndPasteNextFromQueue()
        case "clipboard.quickMenu":
            await hostActions.toggleQuickMenu()
        default:
            break
        }
    }

    public func executeShortcut(actionID: String) async throws {
        switch actionID {
        case GlobalShortcutAction.showClipboard.descriptor.id, GlobalShortcutAction.showClipboard.rawValue:
            await hostActions.openClipboardHub(nil)
        case GlobalShortcutAction.clipboardQuickMenu.descriptor.id, GlobalShortcutAction.clipboardQuickMenu.rawValue:
            await hostActions.toggleQuickMenu()
        case GlobalShortcutAction.pasteQueueNext.descriptor.id, GlobalShortcutAction.pasteQueueNext.rawValue:
            await hostActions.popAndPasteNextFromQueue()
        default:
            break
        }
    }

    // MARK: - Desk Context & Batch Actions

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        guard !assets.isEmpty else { return }
        switch actionID {
        case "clipboard.desk.addToQueue":
            await MainActor.run {
                store.setPasteQueueActive(true)
                store.enqueueToPasteQueue(assets.map(\.id))
            }
            await activeContext?.services?.feedback?.performHaptic(.confirmation)
        case "clipboard.desk.saveAsPhrase":
            var created = 0
            for asset in assets {
                if let text = asset.readableText?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty,
                   await store.createSnippet(text: text, pinned: true) != nil {
                    created += 1
                }
            }
            if created > 0 {
                await activeContext?.services?.feedback?.performHaptic(.confirmation)
            }
        default:
            break
        }
    }

    // MARK: - Weft Asset Transforms

    public func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        guard let source = asset.readableText, !source.isEmpty else {
            return .text("")
        }
        switch transformID {
        case "clipboard.transform.cleanPlainText":
            let collapsed = AssetContextDetector.transform(source, using: .collapseNewlines) ?? source
            let cleaned = AssetContextDetector.transform(collapsed, using: .trimWhitespace)
                ?? collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
            return .text(cleaned)
        case "clipboard.transform.stripMarkdown":
            let stripped = AssetContextDetector.transform(source, using: .stripMarkdown) ?? source
            return .text(stripped)
        case "clipboard.transform.translateOffline":
            let mistActive = await MainActor.run { store.mistEnabled }
            guard !mistActive else {
                throw OfflineTranslationTransformError.failed("Mist Shield active")
            }
            let outcome = await translationService.translateStrictlyOffline(
                source,
                sourceCode: nil,
                targetCode: OfflineTranslationPreferences.preferredTargetCode,
                outputMode: .translatedOnly
            )
            switch outcome {
            case .translated(let translated, _, _):
                return .text(translated)
            case .languagePackNotInstalled(let src, let dst):
                throw OfflineTranslationTransformError.languagePackNotInstalled(sourceCode: src, targetCode: dst)
            case .unsupportedLanguagePair(let src, let dst):
                throw OfflineTranslationTransformError.unsupportedLanguagePair(sourceCode: src, targetCode: dst)
            case .failed(let message):
                throw OfflineTranslationTransformError.failed(message)
            }
        default:
            return .text(source)
        }
    }

    // MARK: - Mist-Aware Pinyin Federated Workspace Search

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        // Strict Mist Shield compliance (`ADR-009`): zero clipboard text leaks when masked.
        guard !mistEnabled else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let lower = trimmed.lowercased()
        let snapshot = await MainActor.run { store.items }
        var matched: [(asset: WeaveAsset, title: String, directMatch: Bool)] = []
        for asset in snapshot {
            let title = asset.defaultDisplayTitle
            let text = asset.readableText ?? ""
            let tags = asset.tags.joined(separator: " ")
            let directMatch = title.lowercased().contains(lower)
                || text.lowercased().contains(lower)
                || tags.lowercased().contains(lower)
            let pinyinMatch = !directMatch && (
                ClipboardPinyinHelper.matchesPinyin(query: trimmed, in: title)
                    || ClipboardPinyinHelper.matchesPinyin(query: trimmed, in: text)
            )
            guard directMatch || pinyinMatch else { continue }
            matched.append((asset: asset, title: title, directMatch: directMatch))
            if matched.count >= 8 { break }
        }
        return await MainActor.run {
            matched.map { entry in
                let subtitle = entry.asset.sourceBundleID.map { bundleID in
                    SourceAppMetadataResolver.shared.resolve(
                        bundleID: bundleID,
                        fallbackName: bundleID
                    ).displayName
                }
                return PluginSearchResult(
                    id: "clipboard.asset.\(entry.asset.id.uuidString)",
                    pluginID: Self.pluginID,
                    title: entry.title,
                    subtitle: subtitle,
                    iconName: entry.asset.isPinnedInClipboard ? "pinFilled" : "clipboard",
                    categoryLabel: hostActions.localize("island.action.clipboard"),
                    score: entry.directMatch ? 0.88 : 0.74
                )
            }
        }
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        let mistEnabled = await MainActor.run { store.mistEnabled }
        guard !mistEnabled else { return }
        let assetID = UUID(uuidString: String(result.id.dropFirst("clipboard.asset.".count)))
        await hostActions.openClipboardHub(assetID)
        if let assetID, let asset = await store.lookupAsset(id: assetID) {
            _ = await store.pasteOrCopy(asset, plainTextOnly: nil, allowDirectPaste: false)
        }
    }

    // MARK: - Deep Links

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        switch request.action {
        case "open":
            let assetID = request.parameters["asset"].flatMap(UUID.init(uuidString:))
            await hostActions.openClipboardHub(assetID)
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "mist":
            let target: Bool
            if let raw = request.parameters["enabled"]?.lowercased() {
                target = (raw == "true" || raw == "1" || raw == "on")
            } else {
                target = await MainActor.run { !store.mistEnabled }
            }
            let currentlyEnabled = await MainActor.run { store.mistEnabled } || request.mistEnabled
            if !target && currentlyEnabled {
                throw PluginDeepLinkError.blockedByMistShield(pluginID: Self.pluginID, action: "mist")
            }
            if target {
                await hostActions.setMistEnabled(true)
            }
            return PluginDeepLinkResponse(succeeded: true, message: target ? "mist_on" : nil)
        case "pasteNext":
            await hostActions.popAndPasteNextFromQueue()
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        case "clearQueue":
            await MainActor.run { store.clearPasteQueue() }
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        default:
            throw PluginDeepLinkError.unsupportedAction(pluginID: Self.pluginID, action: request.action)
        }
    }

    // MARK: - Redacted Diagnostics

    public func diagnosticMetrics() async -> [String: String] {
        await MainActor.run {
            let stateLabel: String = switch store.captureState {
            case .inactive: "inactive"
            case .recording: "recording"
            case .skippingNextCopy: "skippingNextCopy"
            case .paused: "paused"
            case .systemAccessRestricted: "systemAccessRestricted"
            }
            return [
                "historyCount": "\(store.totalClipboardCount)",
                "pinnedCount": "\(store.pinnedClipboardCount)",
                "queueCount": "\(store.pasteQueue.count)",
                "queueActive": store.pasteQueue.isActive ? "true" : "false",
                "mistEnabled": store.mistEnabled ? "true" : "false",
                "memoryOnly": store.isMemoryOnly ? "true" : "false",
                "captureState": stateLabel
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
                    case .assetsRemoved:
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
