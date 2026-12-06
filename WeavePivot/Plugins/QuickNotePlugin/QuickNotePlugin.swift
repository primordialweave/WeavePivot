import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveMediaUI

/// Decoupled host hooks for `QuickNotePlugin` so it stays pure Foundation with zero UI/sibling coupling (`BKD-01`, `BKD-03`).
public struct QuickNotePluginHostActions: Sendable {
    public var isMistEnabled: @Sendable () -> Bool
    public var localize: @Sendable (String) -> String
    public var onDeskAssetsMutated: @Sendable () async -> Void

    public init(
        isMistEnabled: @escaping @Sendable () -> Bool = { false },
        localize: @escaping @Sendable (String) -> String = { $0 },
        onDeskAssetsMutated: @escaping @Sendable () async -> Void = {}
    ) {
        self.isMistEnabled = isMistEnabled
        self.localize = localize
        self.onDeskAssetsMutated = onDeskAssetsMutated
    }
}

/// One local scratchpad / checklist note managed by `QuickNotePlugin` (`ADR-025` Step 2).
public struct QuickNoteItem: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var text: String
    public var isDone: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        text: String,
        isDone: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.isDone = isDone
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

private struct QuickNoteDocument: Codable, Sendable {
    var schemaVersion: Int = 1
    var items: [QuickNoteItem]
}

private actor QuickNoteStoreActor {
    static let storageFilename = "quick-notes.json"
    static let maxItems = 50
    static let maxTextLength = 280

    private var items: [QuickNoteItem] = []
    private var showCompleted: Bool = true
    private var revision: UInt64 = 1
    private var dataDirectory: (any PluginDataDirectoryBroker)?

    func configure(dataDirectory: (any PluginDataDirectoryBroker)?, showCompleted: Bool) async {
        self.dataDirectory = dataDirectory
        self.showCompleted = showCompleted
        if let dataDirectory,
           let data = try? await dataDirectory.readFile(relativePath: Self.storageFilename),
           let doc = try? JSONDecoder().decode(QuickNoteDocument.self, from: data) {
            self.items = Array(doc.items.prefix(Self.maxItems))
            self.revision &+= 1
        }
    }

    func detach() {
        dataDirectory = nil
    }

    func setShowCompleted(_ enabled: Bool) {
        showCompleted = enabled
        revision &+= 1
    }

    func snapshotState() -> (items: [QuickNoteItem], showCompleted: Bool, revision: UInt64) {
        (items, showCompleted, revision)
    }

    func replaceAll(_ nextItems: [QuickNoteItem]) async {
        items = Array(nextItems.prefix(Self.maxItems))
        revision &+= 1
        await persist()
    }

    @discardableResult
    func addItem(_ rawText: String) async -> QuickNoteItem? {
        let trimmed = rawText
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let bounded = String(trimmed.prefix(Self.maxTextLength))
        let item = QuickNoteItem(text: bounded)
        items.insert(item, at: 0)
        if items.count > Self.maxItems {
            items = Array(items.prefix(Self.maxItems))
        }
        revision &+= 1
        await persist()
        return item
    }

    @discardableResult
    func toggleItem(id: UUID) async -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items[index].isDone.toggle()
        items[index].updatedAt = Date()
        revision &+= 1
        await persist()
        return true
    }

    @discardableResult
    func clearCompleted() async -> Int {
        let before = items.count
        items.removeAll(where: \.isDone)
        let removed = before - items.count
        if removed > 0 {
            revision &+= 1
            await persist()
        }
        return removed
    }

    func exportTextForCopyOrDesk() -> (body: String, alias: String)? {
        let active = items.filter { !$0.isDone }
        let target = active.isEmpty ? items : active
        guard !target.isEmpty else { return nil }
        let body = target.map { item in
            item.isDone ? "[x] \(item.text)" : "- \(item.text)"
        }.joined(separator: "\n")
        let firstTitle = String(target[0].text.prefix(36))
        return (body, firstTitle)
    }

    private func persist() async {
        guard let dataDirectory else { return }
        let doc = QuickNoteDocument(items: items)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(doc) {
            try? await dataDirectory.writeFile(data, relativePath: Self.storageFilename)
        }
    }
}

/// 100% local offline Quick Note & mini-checklist built-in plugin for Weave Island 3.0 (`ADR-025` Step 2).
/// Zero TCC permissions, zero network, symlink-safe isolated storage (`PluginDataStore`), Mist Shield aware.
public final class QuickNotePlugin: @unchecked Sendable,
    WeavePlugin,
    IslandWidgetContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.quickNote
    public static let widgetID = "builtin.quicknote.scratchpad"

    public let manifest: PluginManifest

    public let islandWidgets: [IslandWidgetDescriptor] = [
        IslandWidgetDescriptor(
            id: QuickNotePlugin.widgetID,
            pluginID: QuickNotePlugin.pluginID,
            displayNameKey: "quicknote.widget.title",
            iconName: "quickNote",
            supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            defaultSize: .wide2x1,
            placement: .both,
            supportsDormantLiveWing: false,
            preferredCompartmentWidth: 468,
            preferredCompartmentHeight: 214,
            order: 10
        )
    ]

    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: QuickNotePlugin.pluginID,
        titleKey: "quicknote.plugin.title",
        iconName: "quickNote",
        order: 35,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 1,
                sections: [
                    PluginSettingSection(
                        id: "quicknote.display",
                        titleKey: "quicknote.settings.section",
                        fields: [
                            PluginSettingField(
                                id: "showCompletedNotes",
                                titleKey: "quicknote.settings.showCompleted",
                                control: .toggle(defaultValue: true)
                            )
                        ]
                    )
                ]
            )
        )
    )

    private let hostActions: QuickNotePluginHostActions
    private let store = QuickNoteStoreActor()
    private let contextLock = NSLock()
    private var activeContext: PluginContext?

    public init(hostActions: QuickNotePluginHostActions = QuickNotePluginHostActions()) {
        self.hostActions = hostActions
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "quicknote.plugin.title",
            summaryKey: "quicknote.plugin.summary",
            iconName: "quickNote",
            author: "Primordial Weave",
            category: .productivity,
            license: "Proprietary",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            minMacOSVersion: "26.0.0",
            tier: .builtInCore,
            trustLevel: .builtInCore,
            requiredCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            optionalCapabilities: [],
            activationEvents: [.onLaunch],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        contextLock.withLock {
            activeContext = context
        }
        let showCompleted = await context.services?.settings?.value(forKey: "showCompletedNotes")?.boolValue ?? true
        await store.configure(
            dataDirectory: context.services?.dataDirectory,
            showCompleted: showCompleted
        )
    }

    public func deactivate() async {
        contextLock.withLock {
            activeContext = nil
        }
        await store.detach()
    }

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        if key == "showCompletedNotes" {
            await store.setShowCompleted(value?.boolValue ?? true)
        }
    }

    /// Deterministic seed helper used by unit tests and `--smoke` offscreen proofs.
    public func seedItemsForTesting(_ items: [QuickNoteItem]) async {
        await store.replaceAll(items)
    }

    public func currentItems() async -> [QuickNoteItem] {
        await store.snapshotState().items
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let state = await store.snapshotState()
        let activeCount = state.items.filter { !$0.isDone }.count
        let doneCount = state.items.count - activeCount
        let subtitle = activeCount > 0 ? "\(activeCount)" : nil

        if hostActions.isMistEnabled() {
            return JadeDeclarativeViewSnapshot(
                title: "quicknote.widget.title",
                subtitle: subtitle,
                iconName: "quickNote",
                nodes: [
                    .hstack(id: "quicknote.mist.row", spacing: 8, children: [
                        .badge(id: "quicknote.mist.badge", title: "island.action.mist", iconName: "mistVeil", tone: .muted),
                        .text(
                            id: "quicknote.mist.count",
                            content: "\(state.items.count)",
                            style: .caption
                        )
                    ])
                ],
                revision: state.revision
            )
        }

        let orderedItems: [QuickNoteItem] = {
            let active = state.items.filter { !$0.isDone }
            let completed = state.showCompleted ? state.items.filter(\.isDone) : []
            return active + completed
        }()

        let maxVisibleItems: Int = if isCompartment {
            5
        } else {
            switch size {
            case .small1x1: 1
            case .wide2x1: 1
            case .tall1x2: 3
            case .canvas2x2: 4
            }
        }

        let draftValue = fieldValues["draft"]?.stringValue ?? ""
        var nodes: [JadeDeclarativeNode] = []

        if !isCompartment && size == .small1x1 {
            nodes.append(
                .textInput(
                    id: "quicknote.input.draft",
                    fieldID: "draft",
                    label: nil,
                    placeholder: "quicknote.input.placeholder",
                    value: draftValue
                )
            )
        } else {
            nodes.append(
                .hstack(id: "quicknote.composer", spacing: 6, children: [
                    .textInput(
                        id: "quicknote.input.draft",
                        fieldID: "draft",
                        label: nil,
                        placeholder: "quicknote.input.placeholder",
                        value: draftValue
                    ),
                    .actionButton(
                        id: "quicknote.btn.add",
                        title: "quicknote.action.add",
                        iconName: "plus",
                        actionID: "quicknote.add",
                        emphasis: .primary
                    )
                ])
            )
        }

        let visibleSlice = Array(orderedItems.prefix(maxVisibleItems))
        if visibleSlice.isEmpty {
            nodes.append(
                .emptyState(
                    id: "quicknote.empty",
                    iconName: "quickNote",
                    title: "quicknote.empty.title",
                    subtitle: nil
                )
            )
        } else {
            let checklistNodes: [JadeDeclarativeNode] = visibleSlice.map { item in
                .toggleInput(
                    id: "quicknote.item.\(item.id.uuidString)",
                    fieldID: "note.\(item.id.uuidString)",
                    title: item.text,
                    isOn: item.isDone
                )
            }
            nodes.append(.vstack(id: "quicknote.list", spacing: isCompartment ? 6 : 4, children: checklistNodes))
        }

        let showFooterActions = isCompartment || size == .tall1x2 || size == .canvas2x2
        if showFooterActions && !state.items.isEmpty {
            var footerButtons: [JadeDeclarativeNode] = [
                .actionButton(
                    id: "quicknote.btn.copy",
                    title: "quicknote.action.copy",
                    iconName: "copy",
                    actionID: "quicknote.copy",
                    emphasis: .soft
                ),
                .actionButton(
                    id: "quicknote.btn.saveToDesk",
                    title: "quicknote.action.saveToDesk",
                    iconName: "saveToDesk",
                    actionID: "quicknote.saveToDesk",
                    emphasis: isCompartment ? .primary : .soft
                )
            ]
            if doneCount > 0 {
                footerButtons.append(
                    .actionButton(
                        id: "quicknote.btn.clearDone",
                        title: "quicknote.action.clearDone",
                        iconName: "broom",
                        actionID: "quicknote.clearDone",
                        emphasis: .subtle
                    )
                )
            }
            nodes.append(.hstack(id: "quicknote.footer", spacing: isCompartment ? 6 : 4, children: footerButtons))
        }

        return JadeDeclarativeViewSnapshot(
            title: "quicknote.widget.title",
            subtitle: subtitle,
            iconName: "quickNote",
            nodes: nodes,
            revision: state.revision
        )
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        let context = contextLock.withLock { activeContext }
        if event.actionID == "quicknote.add" || event.actionID == "submit:draft" {
            let draft = event.fieldValues["draft"]?.stringValue ?? ""
            if await store.addItem(draft) != nil {
                await context?.services?.feedback?.performHaptic(.confirmation)
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: ["draft": .string("")]
            )
        }

        if event.actionID.hasPrefix("toggle:note.") {
            let rawUUID = String(event.actionID.dropFirst("toggle:note.".count))
            if let id = UUID(uuidString: rawUUID), await store.toggleItem(id: id) {
                await context?.services?.feedback?.performHaptic(.alignment)
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if event.actionID == "quicknote.copy" {
            if let exported = await store.exportTextForCopyOrDesk() {
                _ = await context?.services?.pasteboard?.writeText(exported.body, currentHostOnly: false)
                await context?.services?.feedback?.showToast(
                    message: hostActions.localize("quicknote.toast.copied"),
                    tone: .success
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if event.actionID == "quicknote.saveToDesk" {
            if let exported = await store.exportTextForCopyOrDesk() {
                _ = try? await context?.services?.assets?.saveTextToDesk(
                    exported.body,
                    alias: exported.alias,
                    tags: ["quick-note"],
                    triggerReturnFlight: true
                )
                await hostActions.onDeskAssetsMutated()
                await context?.services?.feedback?.showToast(
                    message: hostActions.localize("quicknote.toast.savedToDesk"),
                    tone: .success
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if event.actionID == "quicknote.clearDone" {
            let removed = await store.clearCompleted()
            if removed > 0 {
                await context?.services?.feedback?.performHaptic(.alignment)
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        return nil
    }

    public func diagnosticMetrics() async -> [String: String] {
        let state = await store.snapshotState()
        let active = state.items.filter { !$0.isDone }.count
        let done = state.items.count - active
        return [
            "totalNotes": "\(state.items.count)",
            "activeNotes": "\(active)",
            "completedNotes": "\(done)",
            "showCompletedNotes": state.showCompleted ? "true" : "false"
        ]
    }
}
