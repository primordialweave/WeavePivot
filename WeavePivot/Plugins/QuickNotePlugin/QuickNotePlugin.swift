import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveMediaUI

/// Decoupled host hooks for `QuickNotePlugin` (`玉笺`) so it stays pure Foundation with zero UI/sibling coupling (`BKD-01`, `BKD-03`).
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

/// One local scratchpad / checklist note managed by `QuickNotePlugin` (`玉笺`, `ADR-025` Step 2).
public struct QuickNoteItem: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var text: String
    public var isDone: Bool
    public var isPinned: Bool
    public let createdAt: Date
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case text
        case isDone
        case isPinned
        case createdAt
        case updatedAt
    }

    public init(
        id: UUID = UUID(),
        text: String,
        isDone: Bool = false,
        isPinned: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.isDone = isDone
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        isDone = try container.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }
}

/// Pure inline `#tag` extractor inspired by Notch Notes / Apple Notes — zero regex backtracking.
enum QuickNoteTagParser {
    static let maxTagsPerNote = 2

    static func parse(_ rawText: String) -> (body: String, tags: [String]) {
        let tokens = rawText.split(whereSeparator: \.isWhitespace)
        var tags: [String] = []
        var seenLower: Set<String> = []
        var keptTokens: [Substring] = []

        for token in tokens {
            if token.first == "#", token.count >= 2 {
                let candidate = String(token.dropFirst())
                    .trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "_-")))
                let lowered = candidate.lowercased()
                if !candidate.isEmpty, candidate.count <= 18, !seenLower.contains(lowered), tags.count < maxTagsPerNote {
                    seenLower.insert(lowered)
                    tags.append(candidate)
                    continue
                }
            }
            keptTokens.append(token)
        }

        let cleanedBody = keptTokens.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanedBody.isEmpty {
            return (rawText.trimmingCharacters(in: .whitespacesAndNewlines), tags)
        }
        return (cleanedBody, tags)
    }

    static func relativeTimestamp(for date: Date, now: Date = Date()) -> String {
        let elapsed = max(0, Int(now.timeIntervalSince(date)))
        if elapsed < 60 {
            return "quicknote.time.justNow"
        }
        let minutes = elapsed / 60
        if minutes < 60 {
            return "\(minutes)m"
        }
        let hours = minutes / 60
        if hours < 24 {
            return "\(hours)h"
        }
        let days = hours / 24
        return "\(days)d"
    }
}

private struct QuickNoteDocument: Codable, Sendable {
    var schemaVersion: Int = 2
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

    private var session: UInt64 = 0
    private var writable = true
    private var saving = false

    func configure(dataDirectory: (any PluginDataDirectoryBroker)?, showCompleted: Bool) async throws {
        session &+= 1
        let token = session
        writable = false
        var loaded: [QuickNoteItem] = []
        if let dataDirectory {
            do {
                let data = try await dataDirectory.readFile(relativePath: Self.storageFilename)
                let doc = try JSONDecoder().decode(QuickNoteDocument.self, from: data)
                guard doc.schemaVersion <= 2, doc.items.count <= Self.maxItems else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                loaded = doc.items
            } catch PluginDataStoreError.fileNotFound {
                // First run, unlike a format error or an unreadable existing file.
            }
        }
        guard session == token else { throw CancellationError() }
        self.dataDirectory = dataDirectory
        self.showCompleted = showCompleted
        items = loaded
        writable = true
        revision &+= 1
    }

    func detach() {
        session &+= 1
        writable = false
        dataDirectory = nil
        items = []
        revision &+= 1
    }

    func setShowCompleted(_ enabled: Bool) {
        showCompleted = enabled
        revision &+= 1
    }

    func snapshotState() -> (items: [QuickNoteItem], showCompleted: Bool, revision: UInt64) {
        (items, showCompleted, revision)
    }

    func replaceAll(_ nextItems: [QuickNoteItem]) async {
        _ = await commit(Array(nextItems.prefix(Self.maxItems)))
    }

    enum AddResult { case saved, full, failed }

    func addItem(_ rawText: String) async -> AddResult {
        let trimmed = rawText
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failed }
        var next = items
        if next.count >= Self.maxItems {
            guard let victim = next.lastIndex(where: { $0.isDone && !$0.isPinned })
                    ?? next.lastIndex(where: { !$0.isPinned }) else { return .full }
            next.remove(at: victim)
        }
        next.insert(QuickNoteItem(text: String(trimmed.prefix(Self.maxTextLength))), at: 0)
        return await commit(next) ? .saved : .failed
    }

    func toggleItem(id: UUID) async -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        var next = items
        next[index].isDone.toggle()
        if next[index].isDone { next[index].isPinned = false }
        next[index].updatedAt = Date()
        return await commit(next)
    }

    func togglePin(id: UUID) async -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        var next = items
        next[index].isPinned.toggle()
        if next[index].isPinned { next[index].isDone = false }
        next[index].updatedAt = Date()
        return await commit(next)
    }

    func deleteItem(id: UUID) async -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        var next = items
        next.remove(at: index)
        return await commit(next)
    }

    func clearCompleted() async -> Bool {
        let next = items.filter { !$0.isDone }
        guard next.count != items.count else { return false }
        return await commit(next)
    }

    func exportTextForCopyOrDesk() -> (body: String, alias: String)? {
        let active = orderedItems(from: items, includeCompleted: false)
        let target = active.isEmpty ? orderedItems(from: items, includeCompleted: true) : active
        guard !target.isEmpty else { return nil }
        let body = target.map { item in
            if item.isDone {
                return "[x] \(item.text)"
            }
            return item.isPinned ? "* \(item.text)" : "- \(item.text)"
        }.joined(separator: "\n")
        let firstTitle = String(target[0].text.prefix(36))
        return (body, firstTitle)
    }

    func orderedItems(from source: [QuickNoteItem], includeCompleted: Bool) -> [QuickNoteItem] {
        let pinnedActive = source.filter { !$0.isDone && $0.isPinned }
        let regularActive = source.filter { !$0.isDone && !$0.isPinned }
        let completed = includeCompleted ? source.filter(\.isDone) : []
        return pinnedActive + regularActive + completed
    }

    /// Publish only after the broker confirms the write. Reject overlapping mutations
    /// instead of overwriting a newer revision when an actor call resumes.
    private func commit(_ next: [QuickNoteItem]) async -> Bool {
        guard writable, !saving, !Task.isCancelled else { return false }
        let token = session
        saving = true
        defer { saving = false }
        if let dataDirectory {
            do {
                let data = try JSONEncoder().encode(QuickNoteDocument(items: next))
                try await dataDirectory.writeFile(data, relativePath: Self.storageFilename)
            } catch { return false }
        }
        guard token == session else { return false }
        items = next
        revision &+= 1
        return true
    }
}

/// 100% local offline Quick Note & mini-checklist built-in plugin (`玉笺` / Yujian) for Weave Island (`ADR-025` Step 2).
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
            preferredCompartmentWidth: 584,
            preferredCompartmentHeight: 196,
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
            version: "2.0.0",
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
        try await store.configure(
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
        await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderDeckSnapshot(
            size: size,
            mode: mode,
            isCompartment: isCompartment,
            controlCenterTileSize: nil,
            forceMistRedacted: false,
            fieldValues: fieldValues
        )
    }

    func renderDeckSnapshot(
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        controlCenterTileSize: ControlCenterTileSize?,
        forceMistRedacted: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let state = await store.snapshotState()
        let deckLayout = resolveDeckLayout(size: size, isCompartment: isCompartment)
        if forceMistRedacted || hostActions.isMistEnabled() {
            let mistModel = JadeNoteDeckModel(
                layout: deckLayout,
                status: .mistRedacted,
                title: "quicknote.widget.title",
                draft: "",
                placeholder: "quicknote.input.placeholder",
                items: [],
                totalCount: 0,
                activeCount: 0,
                doneCount: 0,
                pinnedCount: 0,
                showCompleted: state.showCompleted,
                isPreviewMode: mode == .preview,
                controlCenterTileSize: controlCenterTileSize
            )
            return JadeDeclarativeViewSnapshot(
                title: "quicknote.widget.title",
                subtitle: nil,
                iconName: "quickNote",
                nodes: [.noteDeck(id: "quicknote.deck", model: mistModel)],
                revision: state.revision
            )
        }

        let isPreviewSample = (mode == .preview && state.items.isEmpty)
        let effectiveItems: [QuickNoteItem] = isPreviewSample ? makePreviewSampleItems() : state.items

        let activeCount = effectiveItems.filter { !$0.isDone }.count
        let doneCount = effectiveItems.count - activeCount
        let pinnedCount = effectiveItems.filter { !$0.isDone && $0.isPinned }.count
        let subtitle = activeCount > 0 ? "\(activeCount)" : nil

        let orderedItems = await store.orderedItems(from: effectiveItems, includeCompleted: state.showCompleted)
        let maxVisibleItems: Int = switch deckLayout {
        case .compact1x1: 12
        case .wide2x1: 4
        case .tall1x2: 6
        case .canvas2x2: 8
        case .compartment: QuickNoteStoreActor.maxItems
        }

        let now = Date()
        let deckItems: [JadeNoteDeckItem] = orderedItems.prefix(maxVisibleItems).map { item in
            let parsed = QuickNoteTagParser.parse(item.text)
            return JadeNoteDeckItem(
                id: item.id.uuidString,
                text: parsed.body,
                tags: parsed.tags,
                isDone: item.isDone,
                isPinned: item.isPinned,
                relativeTime: QuickNoteTagParser.relativeTimestamp(for: item.updatedAt, now: now)
            )
        }

        let draftValue = fieldValues["draft"]?.stringValue ?? ""
        let deckModel = JadeNoteDeckModel(
            layout: deckLayout,
            status: deckItems.isEmpty ? .empty : .active,
            title: "quicknote.widget.title",
            draft: draftValue,
            placeholder: "quicknote.input.placeholder",
            items: deckItems,
            totalCount: effectiveItems.count,
            activeCount: activeCount,
            doneCount: doneCount,
            pinnedCount: pinnedCount,
            showCompleted: state.showCompleted,
            isPreviewMode: mode == .preview,
            acceptedDraftID: fieldValues["acceptedDraftID"]?.stringValue,
            controlCenterTileSize: controlCenterTileSize
        )

        return JadeDeclarativeViewSnapshot(
            title: "quicknote.widget.title",
            subtitle: subtitle,
            iconName: "quickNote",
            nodes: [.noteDeck(id: "quicknote.deck", model: deckModel)],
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
            let outcome = await store.addItem(draft)
            if outcome == .saved {
                await context?.services?.feedback?.performHaptic(.confirmation)
            } else {
                let key = outcome == .full ? "quicknote.toast.full" : "quicknote.toast.failed"
                await context?.services?.feedback?.showToast(message: hostActions.localize(key), tone: .error)
            }
            var fields: [String: PluginSettingValue] = ["draft": .string(outcome == .saved ? "" : draft)]
            if outcome == .saved { fields["acceptedDraftID"] = event.fieldValues["draftID"] }
            return await renderIslandWidget(
                widgetID: widgetID, size: size, isCompartment: isCompartment, fieldValues: fields
            )
        }

        if event.actionID.hasPrefix("toggle:note.") {
            let rawUUID = String(event.actionID.dropFirst("toggle:note.".count))
            if let id = UUID(uuidString: rawUUID), await store.toggleItem(id: id) {
                await context?.services?.feedback?.performHaptic(.alignment)
            } else {
                await context?.services?.feedback?.showToast(message: hostActions.localize("quicknote.toast.failed"), tone: .error)
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if event.actionID.hasPrefix("quicknote.pin.") {
            let rawUUID = String(event.actionID.dropFirst("quicknote.pin.".count))
            if let id = UUID(uuidString: rawUUID), await store.togglePin(id: id) {
                await context?.services?.feedback?.performHaptic(.alignment)
            } else {
                await context?.services?.feedback?.showToast(message: hostActions.localize("quicknote.toast.failed"), tone: .error)
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if event.actionID.hasPrefix("quicknote.delete.") {
            let rawUUID = String(event.actionID.dropFirst("quicknote.delete.".count))
            if let id = UUID(uuidString: rawUUID), await store.deleteItem(id: id) {
                await context?.services?.feedback?.performHaptic(.alignment)
            } else {
                await context?.services?.feedback?.showToast(message: hostActions.localize("quicknote.toast.failed"), tone: .error)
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
                let copied = await context?.services?.pasteboard?.writeText(exported.body, currentHostOnly: false) == true
                await context?.services?.feedback?.showToast(
                    message: hostActions.localize(copied ? "quicknote.toast.copied" : "quicknote.toast.failed"),
                    tone: copied ? .success : .error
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
                let saved = try? await context?.services?.assets?.saveTextToDesk(
                    exported.body,
                    alias: exported.alias,
                    tags: ["quick-note"],
                    triggerReturnFlight: true
                )
                if saved != nil { await hostActions.onDeskAssetsMutated() }
                await context?.services?.feedback?.showToast(
                    message: hostActions.localize(saved != nil ? "quicknote.toast.savedToDesk" : "quicknote.toast.failed"),
                    tone: saved != nil ? .success : .error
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
            if await store.clearCompleted() {
                await context?.services?.feedback?.performHaptic(.alignment)
            } else {
                await context?.services?.feedback?.showToast(message: hostActions.localize("quicknote.toast.failed"), tone: .error)
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if event.actionID == "quicknote.toggleShowCompleted" {
            let current = await store.snapshotState().showCompleted
            let target = event.fieldValues["showCompleted"]?.boolValue ?? !current
            await store.setShowCompleted(target)
            try? await context?.services?.settings?.setValue(.bool(target), forKey: "showCompletedNotes")
            await context?.services?.feedback?.performHaptic(.alignment)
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
        let pinned = state.items.filter { !$0.isDone && $0.isPinned }.count
        return [
            "totalNotes": "\(state.items.count)",
            "activeNotes": "\(active)",
            "completedNotes": "\(done)",
            "pinnedNotes": "\(pinned)",
            "showCompletedNotes": state.showCompleted ? "true" : "false"
        ]
    }

    private func resolveDeckLayout(size: IslandWidgetSize, isCompartment: Bool) -> JadeNoteDeckLayout {
        if isCompartment {
            return .compartment
        }
        switch size {
        case .small1x1: return .compact1x1
        case .wide2x1: return .wide2x1
        case .tall1x2: return .tall1x2
        case .canvas2x2: return .canvas2x2
        }
    }

    private func makePreviewSampleItems() -> [QuickNoteItem] {
        let now = Date()
        let t1 = hostActions.localize("quicknote.preview.item1")
        let t2 = hostActions.localize("quicknote.preview.item2")
        let t3 = hostActions.localize("quicknote.preview.item3")
        let t4 = hostActions.localize("quicknote.preview.item4")
        return [
            QuickNoteItem(
                text: t1 == "quicknote.preview.item1" ? "Refine Island Bento layout #UI" : t1,
                isDone: false,
                isPinned: true,
                createdAt: now.addingTimeInterval(-180),
                updatedAt: now.addingTimeInterval(-180)
            ),
            QuickNoteItem(
                text: t2 == "quicknote.preview.item2" ? "Prepare release notes #v1" : t2,
                isDone: false,
                isPinned: false,
                createdAt: now.addingTimeInterval(-1500),
                updatedAt: now.addingTimeInterval(-1500)
            ),
            QuickNoteItem(
                text: t3 == "quicknote.preview.item3" ? "Sync bilingual strings #L10N" : t3,
                isDone: false,
                isPinned: false,
                createdAt: now.addingTimeInterval(-4200),
                updatedAt: now.addingTimeInterval(-4200)
            ),
            QuickNoteItem(
                text: t4 == "quicknote.preview.item4" ? "Verify DMG package" : t4,
                isDone: true,
                isPinned: false,
                createdAt: now.addingTimeInterval(-7200),
                updatedAt: now.addingTimeInterval(-7200)
            )
        ]
    }
}
