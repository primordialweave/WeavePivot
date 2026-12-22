import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveCalendarPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin
@testable import WeaveQuickNotePlugin

extension IslandStageTests {
    func testQuickNoteRejectedWritesAndFullPinnedDeckPreserveDraft() async throws {
        struct FailingDirectory: PluginDataDirectoryBroker {
            func readFile(relativePath: String) async throws -> Data { throw PluginDataStoreError.fileNotFound(relativePath) }
            func writeFile(_ data: Data, relativePath: String) async throws { throw CocoaError(.fileWriteOutOfSpace) }
            func deleteFile(relativePath: String) async throws {}
            func listFiles() async throws -> [String] { [] }
            func removeAllData() async throws {}
        }
        let plugin = QuickNotePlugin()
        let full = (0..<50).map { QuickNoteItem(text: "pin \($0)", isPinned: true) }
        await plugin.seedItemsForTesting(full)
        let ctx = PluginContext(pluginID: QuickNotePlugin.pluginID, grantedCapabilities: [],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(dataDirectory: FailingDirectory()))
        for expected in [full, []] {
            if expected.isEmpty { try await plugin.activate(context: ctx) }
            let snapshot = await plugin.handleIslandWidgetAction(
                JadeDeclarativeActionEvent(pluginID: QuickNotePlugin.pluginID, surfaceID: QuickNotePlugin.widgetID,
                    actionID: "quicknote.add", fieldValues: ["draft": .string("retry")]),
                widgetID: QuickNotePlugin.widgetID, size: .wide2x1, isCompartment: false
            )
            guard case .noteDeck(_, let deck) = snapshot?.nodes.first else { return XCTFail("Missing deck") }
            XCTAssertEqual(deck.draft, "retry")
            let actual = await plugin.currentItems()
            XCTAssertEqual(actual, expected)
        }
        await plugin.deactivate()
    }

    func testIsland3Step2QuickNotePluginLifecyclePersistenceDeskExportAndMistShield() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }
        final class TestPasteboardBox: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var written: [String] = []
            var lastWritten: String? { lock.withLock { written.last } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { written.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }
        actor TestAssetBox: PluginAssetBroker {
            private(set) var savedTexts: [(text: String, alias: String?, tags: [String])] = []
            func query(_ filter: AssetQuery) async throws -> [WeaveAsset] { [] }
            func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset { asset }
            func saveTextToDesk(_ text: String, alias: String?, tags: [String], triggerReturnFlight: Bool) async throws -> WeaveAsset {
                savedTexts.append((text, alias, tags))
                return WeaveAsset(
                    kind: .text,
                    scopes: [.deskResident],
                    payloadLocation: .inlineText(text),
                    plainText: text,
                    contentFingerprint: "note-\(savedTexts.count)"
                )
            }
            func saveManagedBlobToDesk(data: Data, fileExtension: String, kind: AssetKind, plainText: String?, alias: String?, tags: [String], triggerReturnFlight: Bool) async throws -> WeaveAsset {
                WeaveAsset(
                    kind: kind,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: fileExtension),
                    plainText: plainText,
                    contentFingerprint: "blob-\(data.count)"
                )
            }
            func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data { Data() }
            func remove(ids: Set<UUID>) async throws {}
        }
        struct TestDataDirectoryBroker: PluginDataDirectoryBroker {
            let store: PluginDataStore
            let pluginID: String
            func readFile(relativePath: String) async throws -> Data {
                try await store.readFile(pluginID: pluginID, relativePath: relativePath)
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                try await store.writeFile(data, pluginID: pluginID, relativePath: relativePath)
            }
            func deleteFile(relativePath: String) async throws {
                try await store.deleteFile(pluginID: pluginID, relativePath: relativePath)
            }
            func listFiles() async throws -> [String] {
                try await store.listFiles(pluginID: pluginID)
            }
            func removeAllData() async throws {
                try await store.removeAllData(for: pluginID)
            }
        }

        let dataStore = PluginDataStore(mode: .ephemeral)
        let pasteboard = TestPasteboardBox()
        let assets = TestAssetBox()
        let mist = TestMistBox()

        let plugin = QuickNotePlugin(
            hostActions: QuickNotePluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            )
        )
        let services = PluginContextServices(
            assets: assets,
            pasteboard: pasteboard,
            dataDirectory: TestDataDirectoryBroker(store: dataStore, pluginID: QuickNotePlugin.pluginID)
        )
        let ctx = PluginContext(
            pluginID: QuickNotePlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: services
        )
        try await plugin.activate(context: ctx)

        // 1. Add notes via both button action and Return submit action
        let snap1 = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Review Jade Island Step 2")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        XCTAssertNotNil(snap1)
        let snap2 = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "submit:draft",
                fieldValues: ["draft": .string("Ship Quick Note & Calendar")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertNotNil(snap2)
        let items = await plugin.currentItems()
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].text, "Ship Quick Note & Calendar")

        // 2. Toggle completion & verify persistence across fresh plugin activation
        let toggledID = items[1].id
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "toggle:note.\(toggledID.uuidString)"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let reloadedPlugin = QuickNotePlugin()
        try await reloadedPlugin.activate(context: ctx)
        let reloadedItems = await reloadedPlugin.currentItems()
        XCTAssertEqual(reloadedItems.count, 2)
        XCTAssertEqual(reloadedItems.first(where: { $0.id == toggledID })?.isDone, true)

        // 3. Copy to pasteboard & Save to Desk export only active items when active items exist
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.copy"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.lastWritten, "- Ship Quick Note & Calendar")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.saveToDesk"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let savedToDesk = await assets.savedTexts
        XCTAssertEqual(savedToDesk.count, 1)
        XCTAssertEqual(savedToDesk.first?.text, "- Ship Quick Note & Calendar")
        XCTAssertEqual(savedToDesk.first?.tags, ["quick-note"])

        // 4. Clear completed items removes done entries cleanly
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.clearDone"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let afterClear = await plugin.currentItems()
        XCTAssertEqual(afterClear.count, 1)

        // 5. Mist Shield hides all note text, and diagnostics never leak raw note content
        mist.set(true)
        let mistSnapshot = await plugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let mistEncoded = try String(data: JSONEncoder().encode(mistSnapshot), encoding: .utf8) ?? ""
        XCTAssertFalse(mistEncoded.contains("Ship Quick Note"))
        for size in [IslandWidgetSize.small1x1, .wide2x1, .tall1x2, .canvas2x2] {
            let snapshot = await plugin.renderIslandWidget(
                widgetID: QuickNotePlugin.widgetID, size: size, mode: .preview, isCompartment: false, fieldValues: [:]
            )
            guard case .noteDeck(_, let deck) = snapshot.nodes.first else { return XCTFail("Missing deck") }
            XCTAssertEqual(deck.status, .mistRedacted)
            XCTAssertTrue(deck.items.isEmpty && deck.draft.isEmpty)
        }
        let diag = await plugin.diagnosticMetrics()
        XCTAssertEqual(diag["totalNotes"], "1")
        XCTAssertFalse(diag.values.joined(separator: " ").contains("Ship Quick Note"))

        await plugin.deactivate()
        await reloadedPlugin.deactivate()
    }

    func testYujianNoteDeckLayoutsPinTagParsingAndDelete() async throws {
        struct TestDataDirectoryBroker: PluginDataDirectoryBroker {
            let store: PluginDataStore
            let pluginID: String
            func readFile(relativePath: String) async throws -> Data {
                try await store.readFile(pluginID: pluginID, relativePath: relativePath)
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                try await store.writeFile(data, pluginID: pluginID, relativePath: relativePath)
            }
            func deleteFile(relativePath: String) async throws {
                try await store.deleteFile(pluginID: pluginID, relativePath: relativePath)
            }
            func listFiles() async throws -> [String] {
                try await store.listFiles(pluginID: pluginID)
            }
            func removeAllData() async throws {
                try await store.removeAllData(for: pluginID)
            }
        }

        let dataStore = PluginDataStore(mode: .ephemeral)
        let plugin = QuickNotePlugin()
        let services = PluginContextServices(
            dataDirectory: TestDataDirectoryBroker(store: dataStore, pluginID: QuickNotePlugin.pluginID)
        )
        let ctx = PluginContext(
            pluginID: QuickNotePlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: services
        )
        try await plugin.activate(context: ctx)

        // 1. Preview mode returns rich sample noteDeck when empty
        let previewSnap = await plugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .noteDeck(_, let previewModel) = previewSnap.nodes.first else {
            return XCTFail("Expected .noteDeck node for Yujian preview")
        }
        XCTAssertEqual(previewModel.layout, .wide2x1)
        XCTAssertEqual(previewModel.status, .active)
        XCTAssertTrue(previewModel.isPreviewMode)
        XCTAssertEqual(previewModel.items.first?.isPinned, true)

        // 2. Add notes with inline #tags
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Refine Yujian deck #UI #Jade")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Ship DMG release #v1")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )

        let itemsBeforePin = await plugin.currentItems()
        XCTAssertEqual(itemsBeforePin.count, 2)
        // Pin the older note so it rises to the top
        let olderID = itemsBeforePin[1].id
        let pinnedSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.pin.\(olderID.uuidString)"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        guard case .noteDeck(_, let pinnedModel) = pinnedSnap?.nodes.first else {
            return XCTFail("Expected .noteDeck after pinning")
        }
        XCTAssertEqual(pinnedModel.pinnedCount, 1)
        XCTAssertEqual(pinnedModel.items.first?.id, olderID.uuidString)
        XCTAssertEqual(pinnedModel.items.first?.isPinned, true)
        XCTAssertEqual(pinnedModel.items.first?.text, "Refine Yujian deck")
        XCTAssertEqual(pinnedModel.items.first?.tags, ["UI", "Jade"])

        // 3. Delete single note
        let deletedSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.delete.\(olderID.uuidString)"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .small1x1,
            isCompartment: false
        )
        guard case .noteDeck(_, let compactModel) = deletedSnap?.nodes.first else {
            return XCTFail("Expected .noteDeck after deletion")
        }
        XCTAssertEqual(compactModel.layout, .compact1x1)
        XCTAssertEqual(compactModel.totalCount, 1)
        XCTAssertEqual(compactModel.pinnedCount, 0)

        await plugin.deactivate()
    }

    @MainActor
    func testQuickNoteHiddenCompletedEmptyStateCacheInvalidationResetAndPinnedCapacity() async throws {
        struct TestDataDirectoryBroker: PluginDataDirectoryBroker {
            let store: PluginDataStore
            let pluginID: String
            func readFile(relativePath: String) async throws -> Data {
                try await store.readFile(pluginID: pluginID, relativePath: relativePath)
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                try await store.writeFile(data, pluginID: pluginID, relativePath: relativePath)
            }
            func deleteFile(relativePath: String) async throws {
                try await store.deleteFile(pluginID: pluginID, relativePath: relativePath)
            }
            func listFiles() async throws -> [String] {
                try await store.listFiles(pluginID: pluginID)
            }
            func removeAllData() async throws {
                try await store.removeAllData(for: pluginID)
            }
        }

        // 1. Empty state distinguishes truly blank sheet vs all items completed & hidden (using real Localizable.xcstrings entries).
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = repoRoot.appendingPathComponent("WeavePivot/Resources/Localizable.xcstrings")
        let catalogData = try Data(contentsOf: catalogURL)
        let catalogJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: catalogData) as? [String: Any])
        let catalogStrings = try XCTUnwrap(catalogJSON["strings"] as? [String: [String: Any]])
        func catalogValue(_ key: String, lang: String) -> String {
            let localizations = catalogStrings[key]?["localizations"] as? [String: Any]
            let entry = localizations?[lang] as? [String: Any]
            let unit = entry?["stringUnit"] as? [String: Any]
            return unit?["value"] as? String ?? key
        }

        let zhEmpty = JadeObsidianNoteDeckView.emptyStateText(
            for: JadeNoteDeckModel(
                layout: .wide2x1,
                status: .empty,
                title: "quicknote.widget.title",
                draft: "",
                placeholder: "quicknote.input.placeholder",
                items: [],
                totalCount: 0,
                activeCount: 0,
                doneCount: 0,
                pinnedCount: 0,
                showCompleted: false
            ),
            resolveText: { catalogValue($0, lang: "zh-Hans") }
        )
        XCTAssertEqual(zhEmpty, "笺纸尚空")

        let zhHiddenDone = JadeObsidianNoteDeckView.emptyStateText(
            for: JadeNoteDeckModel(
                layout: .wide2x1,
                status: .empty,
                title: "quicknote.widget.title",
                draft: "",
                placeholder: "quicknote.input.placeholder",
                items: [],
                totalCount: 3,
                activeCount: 0,
                doneCount: 3,
                pinnedCount: 0,
                showCompleted: false
            ),
            resolveText: { catalogValue($0, lang: "zh-Hans") }
        )
        XCTAssertEqual(zhHiddenDone, "已完成 3 项（已隐藏）")

        let enHiddenDone = JadeObsidianNoteDeckView.emptyStateText(
            for: JadeNoteDeckModel(
                layout: .compartment,
                status: .empty,
                title: "quicknote.widget.title",
                draft: "",
                placeholder: "quicknote.input.placeholder",
                items: [],
                totalCount: 2,
                activeCount: 0,
                doneCount: 2,
                pinnedCount: 0,
                showCompleted: false
            ),
            resolveText: { catalogValue($0, lang: "en") }
        )
        XCTAssertEqual(enHiddenDone, "2 completed (hidden)")

        // 2. Deactivate + reactivate on empty backing storage clears stale in-memory items.
        let dataStore = PluginDataStore(mode: .ephemeral)
        let plugin = QuickNotePlugin()
        let broker = TestDataDirectoryBroker(store: dataStore, pluginID: QuickNotePlugin.pluginID)
        let ctx = PluginContext(
            pluginID: QuickNotePlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(dataDirectory: broker)
        )
        try await plugin.activate(context: ctx)
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Temporary note")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        var current = await plugin.currentItems()
        XCTAssertEqual(current.count, 1)

        await plugin.deactivate()
        current = await plugin.currentItems()
        XCTAssertTrue(current.isEmpty, "deactivate() must clear in-memory notes")

        try await dataStore.removeAllData(for: QuickNotePlugin.pluginID)
        try await plugin.activate(context: ctx)
        current = await plugin.currentItems()
        XCTAssertTrue(current.isEmpty, "reactivating with missing quick-notes.json must stay empty")

        // 3. Reaching 50-item cap evicts unpinned completed / oldest unpinned items first, preserving pinned notes.
        let pinnedItem = QuickNoteItem(text: "Keep me pinned", isDone: false, isPinned: true)
        let oldestDoneItem = QuickNoteItem(text: "Evict completed first", isDone: true, isPinned: false)
        var seeded: [QuickNoteItem] = (0..<48).map { idx in
            QuickNoteItem(text: "Active \(idx)", isDone: false, isPinned: false)
        }
        seeded.append(pinnedItem)
        seeded.append(oldestDoneItem)
        await plugin.seedItemsForTesting(seeded)

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("New note #51")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        let afterCap = await plugin.currentItems()
        XCTAssertEqual(afterCap.count, 50)
        XCTAssertTrue(afterCap.contains(where: { $0.id == pinnedItem.id }), "Pinned note must be preserved at capacity")
        XCTAssertFalse(afterCap.contains(where: { $0.id == oldestDoneItem.id }), "Oldest unpinned completed note should be evicted first")

        // 4. IslandStageHost invalidates inactive cached snapshots for the changed plugin without disturbing other plugins.
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {}
        )
        defer { host.shutDown() }

        final class GenerationBox: @unchecked Sendable {
            var value: UInt64 = 1
        }
        let renderGeneration = GenerationBox()
        host.onRenderIslandWidget = { _, widgetID, size, mode, isCompartment in
            let gen = renderGeneration.value
            return JadeDeclarativeViewSnapshot(
                title: widgetID,
                subtitle: "gen-\(gen)-\(size.rawValue)-\(mode.rawValue)-\(isCompartment)",
                iconName: "quickNote",
                nodes: [],
                revision: gen
            )
        }
        host.updateRegisteredIslandWidgets([
            IslandWidgetDescriptor(
                id: QuickNotePlugin.widgetID,
                pluginID: QuickNotePlugin.pluginID,
                displayNameKey: "quicknote.widget.title",
                iconName: "quickNote",
                supportedSizes: [.small1x1, .wide2x1],
                defaultSize: .wide2x1,
                placement: .both
            ),
            IslandWidgetDescriptor(
                id: CalendarPlugin.widgetID,
                pluginID: CalendarPlugin.pluginID,
                displayNameKey: "calendar.widget.title",
                iconName: "calendar",
                supportedSizes: [.wide2x1],
                defaultSize: .wide2x1,
                placement: .both
            )
        ])
        var prefs = host.islandPreferences
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: QuickNotePlugin.widgetID,
                pluginID: QuickNotePlugin.pluginID,
                enabled: true,
                size: .wide2x1,
                showInHub: true,
                showAsCompartment: true
            ),
            IslandWidgetPlacementConfig(
                widgetID: CalendarPlugin.widgetID,
                pluginID: CalendarPlugin.pluginID,
                enabled: true,
                size: .wide2x1,
                showInHub: true,
                showAsCompartment: false
            )
        ]
        host.applyIslandPreferences(prefs)

        // Populate hub, compartment, preview snapshots for QuickNote + a snapshot for Calendar.
        host.selectPluginCompartment(QuickNotePlugin.widgetID)
        await host.refreshActiveIslandWidgetSnapshotsNow()
        await host.refreshGalleryPreviewSnapshotsNow(for: QuickNotePlugin.pluginID)
        host.selectCompartment(.hub)
        await host.refreshActiveIslandWidgetSnapshotsNow()

        let compKeyBefore = host.widgetSnapshot(widgetID: QuickNotePlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: true)
        let previewKeyBefore = host.widgetSnapshot(widgetID: QuickNotePlugin.widgetID, size: .wide2x1, mode: .preview, isCompartment: false)
        let calBefore = host.widgetSnapshot(widgetID: CalendarPlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: false)
        XCTAssertEqual(compKeyBefore?.revision, 1)
        XCTAssertEqual(previewKeyBefore?.revision, 1)

        // Move away to .shelf and simulate QuickNote setting change.
        host.selectCompartment(.shelf)
        renderGeneration.value = 2
        await host.invalidateAndRefreshWidgetSnapshots(forPluginID: QuickNotePlugin.pluginID)

        XCTAssertNil(
            host.widgetSnapshot(widgetID: QuickNotePlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: true),
            "Inactive compartment cache must be evicted when plugin settings change"
        )
        XCTAssertNil(
            host.widgetSnapshot(widgetID: QuickNotePlugin.widgetID, size: .wide2x1, mode: .preview, isCompartment: false),
            "Inactive gallery preview cache must be evicted when plugin settings change"
        )
        XCTAssertNil(
            host.widgetSnapshot(widgetID: QuickNotePlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: false),
            "Inactive hub cache must be evicted when user is on another compartment"
        )
        if let calBefore {
            XCTAssertEqual(
                host.widgetSnapshot(widgetID: CalendarPlugin.widgetID, size: .wide2x1, mode: .live, isCompartment: false)?.revision,
                calBefore.revision,
                "Other plugins' cached snapshots must remain untouched"
            )
        }

        await plugin.deactivate()
    }

    @MainActor
    func testQuickNoteHorologicalMovableTypeApertureAndRotaryWindow() async throws {
        // 1. Pure aperture helpers: cyclic index wrapping, zero-padded counters, active-first ordering.
        XCTAssertEqual(JadeObsidianNoteDeckView.resolvedApertureIndex(current: 0, itemCount: 0, step: 1), 0)
        XCTAssertEqual(JadeObsidianNoteDeckView.resolvedApertureIndex(current: 0, itemCount: 5, step: -1), 4)
        XCTAssertEqual(JadeObsidianNoteDeckView.resolvedApertureIndex(current: 4, itemCount: 5, step: 1), 0)
        XCTAssertEqual(JadeObsidianNoteDeckView.resolvedApertureIndex(current: 9, itemCount: 4, step: 0), 1)
        XCTAssertEqual(JadeObsidianNoteDeckView.formattedCounter(0), "00")
        XCTAssertEqual(JadeObsidianNoteDeckView.formattedCounter(7), "07")
        XCTAssertEqual(JadeObsidianNoteDeckView.formattedCounter(12), "12")

        let sampleItems = [
            JadeNoteDeckItem(id: "done-1", text: "Completed old item", tags: ["done"], isDone: true, isPinned: false, relativeTime: "10m"),
            JadeNoteDeckItem(id: "pin-1", text: "Pinned active item", tags: ["UI"], isDone: false, isPinned: true, relativeTime: "2m"),
            JadeNoteDeckItem(id: "act-1", text: "Normal active item", tags: [], isDone: false, isPinned: false, relativeTime: "1m")
        ]
        let prioritized = JadeObsidianNoteDeckView.prioritizedDisplayItems(from: sampleItems)
        XCTAssertEqual(prioritized.map(\.id), ["pin-1", "act-1", "done-1"])

        // 2. Compact 1×1 snapshot carries up to 12 notes for knurled-crown dialing, and 2×1 carries up to 4.
        let plugin = QuickNotePlugin()
        let context = PluginContext(
            pluginID: QuickNotePlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        try await plugin.activate(context: context)
        for index in 1...14 {
            _ = await plugin.handleIslandWidgetAction(
                JadeDeclarativeActionEvent(
                    pluginID: QuickNotePlugin.pluginID,
                    surfaceID: QuickNotePlugin.widgetID,
                    actionID: "quicknote.add",
                    fieldValues: ["draft": .string("Movable type note \(index) #t\(index)")]
                ),
                widgetID: QuickNotePlugin.widgetID,
                size: .small1x1,
                isCompartment: false
            )
        }
        let compactSnap = await plugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .small1x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .noteDeck(_, let compactModel) = compactSnap.nodes.first else {
            return XCTFail("Expected .noteDeck for 1×1 QuickNote")
        }
        XCTAssertEqual(compactModel.layout, .compact1x1)
        XCTAssertEqual(compactModel.totalCount, 14)
        XCTAssertEqual(compactModel.items.count, 12, "1×1 rotary aperture must receive up to 12 items")

        let wideSnap = await plugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .noteDeck(_, let wideModel) = wideSnap.nodes.first else {
            return XCTFail("Expected .noteDeck for 2×1 QuickNote")
        }
        XCTAssertEqual(wideModel.items.count, 4, "2×1 movable-type deck should expose up to 4 items")

        // 3. Layout render smoke across all 5 footprints + Mist shutter + all 3 Island surface personas,
        //    plus strict Compact 1×1 interior width non-overflow guard (124 pt cell − 22 pt horizontal padding = 102 pt).
        let layouts: [(JadeNoteDeckLayout, CGSize)] = [
            (.compact1x1, CGSize(width: 102, height: 104)),
            (.compact1x1, CGSize(width: 136, height: 136)),
            (.wide2x1, CGSize(width: 284, height: 136)),
            (.tall1x2, CGSize(width: 136, height: 284)),
            (.canvas2x2, CGSize(width: 284, height: 284)),
            (.compartment, CGSize(width: 520, height: 290))
        ]
        for (layout, size) in layouts {
            let deckModel = JadeNoteDeckModel(
                layout: layout,
                status: .active,
                title: "quicknote.widget.title",
                draft: "",
                placeholder: "quicknote.input.placeholder",
                items: prioritized,
                totalCount: prioritized.count,
                activeCount: 2,
                doneCount: 1,
                pinnedCount: 1,
                showCompleted: true
            )
            for persona in IslandSurfaceStyle.allCases {
                let hosting = NSHostingView(
                    rootView: JadeObsidianNoteDeckView(
                        pluginID: QuickNotePlugin.pluginID,
                        surfaceID: QuickNotePlugin.widgetID,
                        model: deckModel,
                        resolveText: { $0 },
                        onAction: { _ in }
                    )
                    .environment(\.jadeSurfacePalette, .obsidianGold)
                    .environment(\.islandSurfaceStyle, persona)
                )
                hosting.frame = CGRect(origin: .zero, size: size)
                hosting.layoutSubtreeIfNeeded()
                XCTAssertEqual(hosting.frame.size, size)
                if layout == .compact1x1 && size.width == 102 {
                    let controller = NSHostingController(
                        rootView: JadeObsidianNoteDeckView(
                            pluginID: QuickNotePlugin.pluginID,
                            surfaceID: QuickNotePlugin.widgetID,
                            model: deckModel,
                            resolveText: { $0 },
                            onAction: { _ in }
                        )
                        .environment(\.jadeSurfacePalette, .obsidianGold)
                        .environment(\.islandSurfaceStyle, persona)
                    )
                    let constrainedSize = controller.sizeThatFits(in: size)
                    XCTAssertLessThanOrEqual(
                        constrainedSize.width,
                        102,
                        "1×1 QuickNote interior must never demand wider than Compact cell interior (102 pt)"
                    )
                    XCTAssertLessThanOrEqual(
                        constrainedSize.height,
                        104,
                        "1×1 QuickNote interior must never demand taller than Compact cell interior (104 pt)"
                    )
                }
            }
        }

        // Mist shutter smoke on celadon palette
        let mistModel = JadeNoteDeckModel(
            layout: .wide2x1,
            status: .mistRedacted,
            title: "quicknote.widget.title",
            draft: "",
            placeholder: "quicknote.input.placeholder",
            items: [],
            totalCount: 5,
            activeCount: 3,
            doneCount: 2,
            pinnedCount: 1,
            showCompleted: true
        )
        let mistHosting = NSHostingView(
            rootView: JadeObsidianNoteDeckView(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                model: mistModel,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .celadon)
        )
        mistHosting.frame = CGRect(x: 0, y: 0, width: 284, height: 136)
        mistHosting.layoutSubtreeIfNeeded()
        XCTAssertEqual(mistHosting.frame.width, 284)

        await plugin.deactivate()
    }

    func testIsland3Step2CalendarPluginAuthorizationCountdownMistShieldAndStudioBento() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }
        final class TestPasteboardBox: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var written: [String] = []
            var lastWritten: String? { lock.withLock { written.last } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { written.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        let fixedNow = Date(timeIntervalSince1970: 1_796_280_000)
        let sampleEvents = [
            CalendarAgendaItem(
                id: "ev-1",
                title: "Liquid Jade Design Review",
                startDate: fixedNow.addingTimeInterval(15 * 60),
                endDate: fixedNow.addingTimeInterval(45 * 60),
                isAllDay: false,
                calendarTitle: "Work",
                location: "Studio A",
                meetingURLString: "https://meet.example.com/jade-review"
            ),
            CalendarAgendaItem(
                id: "ev-2",
                title: "Release Planning",
                startDate: fixedNow.addingTimeInterval(3 * 3600),
                endDate: fixedNow.addingTimeInterval(4 * 3600),
                isAllDay: false,
                calendarTitle: "Work"
            ),
            CalendarAgendaItem(
                id: "ev-all-day",
                title: "Sprint Milestone Day",
                startDate: fixedNow,
                endDate: fixedNow.addingTimeInterval(12 * 3600),
                isAllDay: true,
                calendarTitle: "Team"
            )
        ]

        let provider = MockCalendarEventProvider(state: .notDetermined, grantOnRequest: true, events: sampleEvents)
        let pasteboard = TestPasteboardBox()
        let mist = TestMistBox()
        let plugin = CalendarPlugin(
            provider: provider,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            ),
            nowProvider: { fixedNow }
        )
        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(pasteboard: pasteboard)
        )
        try await plugin.activate(context: ctx)

        // 1. Unauthorized state passively renders explicit authorization button without touching events
        let unauthSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let unauthJSON = try String(data: JSONEncoder().encode(unauthSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(unauthJSON.contains("calendar.authorize"))
        XCTAssertFalse(unauthJSON.contains("Liquid Jade Design Review"))

        // 2. Explicit user action requests access and renders upcoming agenda + meeting URL copy
        let rawAuthSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.authorize"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let authSnap = try XCTUnwrap(rawAuthSnap)
        let authJSON = try String(data: JSONEncoder().encode(authSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(authJSON.contains("Liquid Jade Design Review"))
        XCTAssertTrue(authJSON.contains("Release Planning"))
        XCTAssertTrue(authJSON.contains("calendar.copyMeetingLink"))

        // 3. Copy meeting link writes exact https URL to pasteboard
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.copyMeetingLink"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.lastWritten, "https://meet.example.com/jade-review")

        // 4. All-day toggle filters out all-day events cleanly
        await plugin.handleSettingChanged(key: "includeAllDayEvents", value: .bool(false))
        let noAllDaySnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        let noAllDayJSON = try String(data: JSONEncoder().encode(noAllDaySnap), encoding: .utf8) ?? ""
        XCTAssertFalse(noAllDayJSON.contains("Sprint Milestone Day"))

        // 5. Mist Shield hides event titles/locations while preserving relative ETA + redacted diagnostics
        mist.set(true)
        let mistSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let mistJSON = try String(data: JSONEncoder().encode(mistSnap), encoding: .utf8) ?? ""
        XCTAssertFalse(mistJSON.contains("Liquid Jade Design Review"))
        XCTAssertFalse(mistJSON.contains("Studio A"))
        let diag = await plugin.diagnosticMetrics()
        XCTAssertEqual(diag["authorizationState"], "authorized")
        XCTAssertFalse(diag.values.joined(separator: " ").contains("Liquid Jade"))

        // 6. 3-widget Studio Bento (`QuickNote 2×1 + Calendar 1×1 + Flow 2×1`) packs horizontally into 4 cols × 2 rows within iPhone bounds
        let studioSolution = IslandBentoGridSolver.solve(
            widgets: [
                IslandWidgetPlacementConfig(widgetID: QuickNotePlugin.widgetID, pluginID: QuickNotePlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
                IslandWidgetPlacementConfig(widgetID: CalendarPlugin.widgetID, pluginID: CalendarPlugin.pluginID, enabled: true, size: .small1x1, showInHub: true, showAsCompartment: true),
                IslandWidgetPlacementConfig(widgetID: "builtin.flow.quickRuns", pluginID: FlowPlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: false)
            ],
            maxCanvasWidth: 604
        )
        XCTAssertEqual(studioSolution.columnBudget, 3)
        XCTAssertEqual(studioSolution.usedRows, 2)
        XCTAssertEqual(studioSolution.occupiedCells, 5)
        XCTAssertTrue(studioSolution.overflowWidgetIDs.isEmpty)
        XCTAssertLessThanOrEqual(studioSolution.suggestedBodyWidth, 604)

        await plugin.deactivate()
    }

    func testYuelingCalendarAlmanacAdaptiveLayoutsAndInteractiveNavigation() async throws {
        final class ActionRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var openedURLs: [URL] = []
            private var openedCalendarCount = 0
            func recordURL(_ url: URL) { lock.withLock { openedURLs.append(url) } }
            func recordOpenCalendar() { lock.withLock { openedCalendarCount += 1 } }
            var urls: [URL] { lock.withLock { openedURLs } }
            var calendarOpens: Int { lock.withLock { openedCalendarCount } }
        }
        final class PasteboardCapture: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var copied: [String] = []
            var lastCopied: String? { lock.withLock { copied.last } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { copied.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        // Fixed UTC calendar on 2026-12-12 10:15 UTC
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        utcCal.firstWeekday = 2
        let fixedNow = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10, minute: 15)))
        let dec15Start = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 14, minute: 0)))
        let jan05Start = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 9, minute: 30)))

        // 1. CalendarAlmanac pure-Foundation math checks
        let decGrid = CalendarAlmanac.monthGrid(containing: fixedNow, calendar: utcCal)
        XCTAssertTrue(decGrid.dayStarts.count == 35 || decGrid.dayStarts.count == 42)
        XCTAssertEqual(CalendarAlmanac.dayKey(for: fixedNow, calendar: utcCal), "2026-12-12")
        XCTAssertNotNil(CalendarAlmanac.date(fromDayKey: "2026-12-15", calendar: utcCal))
        XCTAssertNil(CalendarAlmanac.date(fromDayKey: "2026-02-31", calendar: utcCal))
        let lunarTitle = CalendarAlmanac.lunarMonthDay(for: fixedNow, timeZone: utcCal.timeZone, includeGanZhiYear: true)
        XCTAssertTrue(lunarTitle.contains("年 · "))

        let events = [
            CalendarAgendaItem(
                id: "ev-ongoing",
                title: "Ongoing Sync",
                startDate: fixedNow.addingTimeInterval(-15 * 60),
                endDate: fixedNow.addingTimeInterval(30 * 60),
                isAllDay: false,
                calendarTitle: "Studio",
                location: "Room B",
                meetingURLString: "https://meet.example.com/ongoing",
                calendarColorHex: "#57B89A"
            ),
            CalendarAgendaItem(
                id: "ev-later",
                title: "Architecture Review",
                startDate: fixedNow.addingTimeInterval(2 * 3600),
                endDate: fixedNow.addingTimeInterval(3 * 3600),
                isAllDay: false,
                calendarTitle: "Eng",
                meetingURLString: "https://meet.example.com/arch",
                calendarColorHex: "#6FA3D8"
            ),
            CalendarAgendaItem(
                id: "ev-dec15",
                title: "Design Critique",
                startDate: dec15Start,
                endDate: dec15Start.addingTimeInterval(3600),
                isAllDay: false,
                calendarTitle: "Design",
                meetingURLString: "https://meet.example.com/dec15",
                calendarColorHex: "#E2BC72"
            ),
            CalendarAgendaItem(
                id: "ev-jan05",
                title: "New Year Kickoff",
                startDate: jan05Start,
                endDate: jan05Start.addingTimeInterval(3600),
                isAllDay: false,
                calendarTitle: "Company",
                calendarColorHex: "#D97B72"
            )
        ]

        let provider = MockCalendarEventProvider(state: .authorized, events: events)
        let recorder = ActionRecorder()
        let pasteboard = PasteboardCapture()
        let frozenCal = utcCal
        let plugin = CalendarPlugin(
            provider: provider,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { false },
                localize: { key in
                    switch key {
                    case "calendar.widget.title": return "月令"
                    case "calendar.action.today": return "今天"
                    case "calendar.badge.now": return "进行中"
                    default: return key
                    }
                },
                openURL: { recorder.recordURL($0) },
                openCalendarApp: { recorder.recordOpenCalendar() }
            ),
            nowProvider: { fixedNow },
            calendarProvider: { frozenCal }
        )
        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(pasteboard: pasteboard)
        )
        try await plugin.activate(context: ctx)

        // 2. Five adaptive footprints map to 5 distinct JadeCalendarDeckLayout values with tailored payloads
        let snap1x1 = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .small1x1, isCompartment: false, fieldValues: [:])
        let snap2x1 = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        let snap1x2 = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .tall1x2, isCompartment: false, fieldValues: [:])
        let snap2x2 = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: false, fieldValues: [:])
        let snapComp = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])

        guard case .calendarDeck(_, let m1x1) = snap1x1.nodes.first,
              case .calendarDeck(_, let m2x1) = snap2x1.nodes.first,
              case .calendarDeck(_, let m1x2) = snap1x2.nodes.first,
              case .calendarDeck(_, let m2x2) = snap2x2.nodes.first,
              case .calendarDeck(_, let mComp) = snapComp.nodes.first else {
            return XCTFail("Expected single .calendarDeck node across all 5 Yueling footprints")
        }

        XCTAssertEqual(m1x1.layout, .compact1x1)
        XCTAssertEqual(m2x1.layout, .wide2x1)
        XCTAssertEqual(m1x2.layout, .tall1x2)
        XCTAssertEqual(m2x2.layout, .canvas2x2)
        XCTAssertEqual(mComp.layout, .compartment)

        XCTAssertTrue(m1x1.dayCells.isEmpty)
        XCTAssertTrue(m2x1.dayCells.isEmpty)
        XCTAssertFalse(m1x2.dayCells.isEmpty)
        XCTAssertFalse(m2x2.dayCells.isEmpty)
        XCTAssertFalse(mComp.dayCells.isEmpty)
        XCTAssertEqual(mComp.spotlightEvent?.id, "ev-ongoing")
        XCTAssertEqual(mComp.spotlightEvent?.isOngoing, true)
        XCTAssertNotNil(mComp.spotlightEvent?.progress)
        XCTAssertNotNil(mComp.lunarSubtitle)
        XCTAssertEqual(mComp.dayCells.first(where: { $0.id == "2026-12-15" })?.dotHexes, ["#E2BC72"])

        // 3. Clicking Dec 15 selects that day and scopes events to Dec 15
        let dec15Snap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.selectDay.2026-12-15"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        guard case .calendarDeck(_, let dec15Model) = dec15Snap?.nodes.first else {
            return XCTFail("Expected .calendarDeck after selecting Dec 15")
        }
        XCTAssertFalse(dec15Model.isViewingToday)
        XCTAssertEqual(dec15Model.events.map(\.id), ["ev-dec15"])

        // 4. Per-event joinMeeting + copyMeetingLink + openCalendarApp host actions
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.joinMeeting.ev-dec15"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(recorder.urls.last?.absoluteString, "https://meet.example.com/dec15")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink.ev-later"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.lastCopied, "https://meet.example.com/arch")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.openCalendarApp"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(recorder.calendarOpens, 1)

        // 5. Next month shifts to Jan 2027 (dots on Jan 5), goToday snaps back to Dec 12
        let janSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.nextMonth"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        guard case .calendarDeck(_, let janModel) = janSnap?.nodes.first else {
            return XCTFail("Expected .calendarDeck for Jan 2027")
        }
        XCTAssertTrue(janModel.monthTitle.contains("2027"))
        XCTAssertEqual(janModel.dayCells.first(where: { $0.id == "2027-01-05" })?.dotHexes, ["#D97B72"])

        let backTodaySnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.goToday"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        guard case .calendarDeck(_, let backTodayModel) = backTodaySnap?.nodes.first else {
            return XCTFail("Expected .calendarDeck after goToday")
        }
        XCTAssertTrue(backTodayModel.isViewingToday)

        // 6. Toggle showLunarDate hides lunar subtitle cleanly
        await plugin.handleSettingChanged(key: "showLunarDate", value: .bool(false))
        let noLunarSnap = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])
        guard case .calendarDeck(_, let noLunarModel) = noLunarSnap.nodes.first else {
            return XCTFail("Expected .calendarDeck with lunar off")
        }
        XCTAssertNil(noLunarModel.lunarSubtitle)

        await plugin.deactivate()
    }

    @MainActor
    func testYuelingLunarAstrolabePhaseNoPermissionAndCompactNonOverflow() {
        // 1. Astronomical lunar phase helper parses Chinese lunar tokens deterministically and falls back offline
        XCTAssertEqual(JadeObsidianCalendarDeckView.lunarPhaseFraction(lunarLabel: "初一"), 0.0, accuracy: 0.001)
        XCTAssertEqual(JadeObsidianCalendarDeckView.lunarPhaseFraction(lunarLabel: "冬月初八"), 7.0 / 29.53059, accuracy: 0.01)
        XCTAssertEqual(JadeObsidianCalendarDeckView.lunarPhaseFraction(lunarLabel: "冬月十五"), 14.0 / 29.53059, accuracy: 0.01)
        XCTAssertEqual(JadeObsidianCalendarDeckView.lunarPhaseFraction(lunarLabel: "丙午年腊月廿三"), 22.0 / 29.53059, accuracy: 0.01)
        XCTAssertEqual(JadeObsidianCalendarDeckView.lunarPhaseFraction(lunarLabel: "三十"), 29.0 / 29.53059, accuracy: 0.01)

        let fallbackPhase = JadeObsidianCalendarDeckView.lunarPhaseFraction(lunarLabel: nil, fallbackDate: Date(timeIntervalSince1970: 1_797_724_800))
        XCTAssertGreaterThanOrEqual(fallbackPhase, 0.0)
        XCTAssertLessThan(fallbackPhase, 1.0)

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let noon = utcCal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12, minute: 0))!
        XCTAssertEqual(JadeObsidianCalendarDeckView.solarDayProgress(for: noon, calendar: utcCal), 0.5, accuracy: 0.005)

        // 2. Compact 1×1 flip eligibility is strictly gated to authorized states with an event
        let liveSpotlight = JadeCalendarDeckEvent(
            id: "ev-live",
            title: "织岛交互终审与发布节奏校准",
            calendarTitle: "Work",
            accentHex: "#7CD4B0",
            timeLabel: "10:00",
            endTimeLabel: "11:00",
            countdownLabel: "进行中",
            location: "会议室 A",
            meetingURL: "https://meet.example.com/live",
            isOngoing: true,
            progress: 0.42
        )
        let authorizedModel = JadeCalendarDeckModel(
            layout: .compact1x1,
            status: .authorized,
            todayWeekday: "周日",
            todayDayNumber: "20",
            todayMonthShort: "12月",
            todayLunarShort: "冬月十一",
            weekOfYearLabel: "第51周",
            events: [liveSpotlight],
            spotlightEvent: liveSpotlight
        )
        let emptyAuthorizedModel = JadeCalendarDeckModel(
            layout: .compact1x1,
            status: .authorized,
            todayWeekday: "周日",
            todayDayNumber: "20",
            todayMonthShort: "12月",
            todayLunarShort: "冬月十一",
            weekOfYearLabel: "第51周"
        )
        let notDeterminedModel = JadeCalendarDeckModel(
            layout: .compact1x1,
            status: .notDetermined,
            todayWeekday: "周日",
            todayDayNumber: "20",
            todayMonthShort: "12月",
            todayLunarShort: "冬月十一",
            weekOfYearLabel: "第51周"
        )
        let deniedModel = JadeCalendarDeckModel(
            layout: .compact1x1,
            status: .denied,
            todayWeekday: "周日",
            todayDayNumber: "20",
            todayMonthShort: "12月",
            todayLunarShort: "冬月十一",
            weekOfYearLabel: "第51周"
        )
        let mistModel = JadeCalendarDeckModel(
            layout: .compact1x1,
            status: .mistRedacted,
            todayWeekday: "周日",
            todayDayNumber: "20",
            todayMonthShort: "12月",
            todayLunarShort: "冬月十一",
            mistCountdownLabel: "18 分钟后"
        )

        // 2. Compact 1×1 supports tap-to-flip across ALL statuses (schedule on authorized, centered Authorize / Settings on no-permission)
        XCTAssertTrue(JadeObsidianCalendarDeckView.compact1x1AllowsFlip(model: authorizedModel))
        XCTAssertTrue(JadeObsidianCalendarDeckView.compact1x1AllowsFlip(model: emptyAuthorizedModel))
        XCTAssertTrue(JadeObsidianCalendarDeckView.compact1x1AllowsFlip(model: notDeterminedModel))
        XCTAssertTrue(JadeObsidianCalendarDeckView.compact1x1AllowsFlip(model: deniedModel))
        XCTAssertTrue(JadeObsidianCalendarDeckView.compact1x1AllowsFlip(model: mistModel))

        // Offline 7-day Monday-first week strip for 2×1 pure-calendar no-permission mode
        let weekStrip = JadeObsidianCalendarDeckView.currentWeekStrip(for: noon, weekdaySymbols: ["一", "二", "三", "四", "五", "六", "日"], calendar: utcCal)
        XCTAssertEqual(weekStrip.count, 7)
        XCTAssertEqual(weekStrip.filter(\.isToday).count, 1)
        XCTAssertEqual(weekStrip.last?.isToday, true, "2026-12-20 is Sunday, the 7th day of the Monday-first week strip")
        XCTAssertEqual(weekStrip.filter(\.isWeekend).count, 2)

        // 3. Compact 1×1 interior (102×104 pt) must never overflow across ALL 4 statuses & ALL 3 Island personas
        let resolveText: (String) -> String = { key in
            switch key {
            case "calendar.widget.title": return "月令"
            case "calendar.empty.clearShort": return "今日清闲"
            case "calendar.action.authorizeShort": return "授权"
            case "calendar.permission.authorize": return "授权读取本地日历"
            case "calendar.action.openSettings": return "前往系统设置"
            case "calendar.status.needsAccess": return "授权后查看日程"
            case "calendar.status.denied": return "日历权限未开启"
            case "calendar.mist.badge": return "雾盾已遮蔽日程"
            case "calendar.action.joinShort": return "加入"
            default: return key
            }
        }
        let compactModels = [authorizedModel, emptyAuthorizedModel, notDeterminedModel, deniedModel, mistModel]
        let compactProposal = CGSize(width: 102, height: 104)
        for style in IslandSurfaceStyle.allCases {
            for candidate in compactModels {
                let view = JadeObsidianCalendarDeckView(
                    pluginID: CalendarPlugin.pluginID,
                    surfaceID: CalendarPlugin.widgetID,
                    model: candidate,
                    resolveText: resolveText,
                    onAction: { _ in }
                )
                .environment(\.islandSurfaceStyle, style)
                let fitted = NSHostingController(rootView: view).sizeThatFits(in: compactProposal)
                XCTAssertLessThanOrEqual(
                    fitted.width,
                    compactProposal.width + 0.5,
                    "Yueling 1×1 (\(candidate.status), \(style)) must not widen past compact 102 pt interior (got \(fitted.width))"
                )
                XCTAssertLessThanOrEqual(
                    fitted.height,
                    compactProposal.height + 0.5,
                    "Yueling 1×1 (\(candidate.status), \(style)) must not exceed compact 104 pt interior (got \(fitted.height))"
                )
            }
        }

        // 4. No-permission 2×1 pure week strip, 2×2 full-card month almanac & compartment preserve compact bounds and height
        let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
        let cells = (1...35).map { idx in
            JadeCalendarDeckDayCell(
                id: "2026-12-\(idx)",
                dayNumber: ((idx - 1) % 31) + 1,
                lunarShort: "十一",
                isCurrentMonth: idx <= 31,
                isToday: idx == 20,
                isSelected: idx == 20
            )
        }
        for unauthStatus in [JadeCalendarDeckStatus.notDetermined, .denied] {
            let wideModel = JadeCalendarDeckModel(
                layout: .wide2x1,
                status: unauthStatus,
                monthTitle: "2026年12月",
                lunarSubtitle: "丙午年冬月十一",
                todayWeekday: "周日",
                todayDayNumber: "20",
                todayMonthShort: "12月",
                todayLunarShort: "十一",
                weekOfYearLabel: "第51周",
                weekdaySymbols: weekdays
            )
            let wideView = JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                model: wideModel,
                resolveText: resolveText,
                onAction: { _ in }
            )
            let wideFitted = NSHostingController(rootView: wideView).sizeThatFits(in: CGSize(width: 236, height: 104))
            XCTAssertLessThanOrEqual(wideFitted.width, 236.5)
            XCTAssertLessThanOrEqual(wideFitted.height, 104.5)

            let full2x2Model = JadeCalendarDeckModel(
                layout: .canvas2x2,
                status: unauthStatus,
                monthTitle: "2026年12月",
                lunarSubtitle: "丙午年冬月十一",
                selectedDayTitle: "12月20日 周日",
                selectedDayLunar: "冬月十一",
                weekOfYearLabel: "第51周",
                weekdaySymbols: weekdays,
                dayCells: cells
            )
            let full2x2View = JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                model: full2x2Model,
                resolveText: resolveText,
                onAction: { _ in }
            )
            let full2x2Fitted = NSHostingController(rootView: full2x2View).sizeThatFits(in: CGSize(width: 236, height: 236))
            XCTAssertLessThanOrEqual(full2x2Fitted.width, 236.5)
            XCTAssertLessThanOrEqual(full2x2Fitted.height, 236.5)
        }
        for unauthStatus in [JadeCalendarDeckStatus.notDetermined, .denied, .mistRedacted] {
            let compModel = JadeCalendarDeckModel(
                layout: .compartment,
                status: unauthStatus,
                monthTitle: "2026年12月",
                lunarSubtitle: "丙午年冬月十一",
                selectedDayTitle: "12月20日 周日",
                selectedDayLunar: "冬月十一",
                weekOfYearLabel: "第51周",
                weekdaySymbols: weekdays,
                dayCells: cells,
                mistCountdownLabel: unauthStatus == .mistRedacted ? "18 分钟后" : nil
            )
            let compView = JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                model: compModel,
                resolveText: resolveText,
                onAction: { _ in }
            )
            let compFitted = NSHostingController(rootView: compView).sizeThatFits(in: CGSize(width: 520, height: 420))
            XCTAssertGreaterThanOrEqual(
                compFitted.height,
                180,
                "Yueling compartment (\(unauthStatus)) must preserve full interactive month almanac height (got \(compFitted.height))"
            )
        }
    }

    func testYuelingAuthorizeActionFallsBackToSystemSettingsWhenTCCRemainsNotDetermined() async throws {
        final class StalledNotDeterminedCalendarProvider: CalendarEventProviding {
            func authorizationState() async -> CalendarAuthorizationState { .notDetermined }
            func requestAccess() async -> CalendarAuthorizationState { .notDetermined }
            func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem] { [] }
        }
        final class SpyPermissionBroker: @unchecked Sendable, PluginPermissionBroker {
            private let lock = NSLock()
            private var opened: [OSPermissionKind] = []
            var openedPermissions: [OSPermissionKind] { lock.withLock { opened } }

            func status(for permission: OSPermissionKind) async -> PermissionState { .notDetermined }
            func requestExplicitAccess(for permission: OSPermissionKind) async -> Bool { false }
            func openSystemSettings(for permission: OSPermissionKind) async {
                lock.withLock { opened.append(permission) }
            }
        }

        let permissions = SpyPermissionBroker()
        let plugin = CalendarPlugin(
            provider: StalledNotDeterminedCalendarProvider(),
            hostActions: CalendarPluginHostActions(localize: { $0 })
        )
        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(permissions: permissions)
        )
        try await plugin.activate(context: ctx)

        // Dispatch through protocol existential to guarantee signature fidelity (see HANDOFF).
        let contributor: any IslandWidgetContributing = plugin
        let snap = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.authorize"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .small1x1,
            isCompartment: false
        )
        XCTAssertNotNil(snap)
        XCTAssertEqual(permissions.openedPermissions, [.calendars])

        // Verify Hardened Runtime entitlements plist includes the Calendar TCC entitlement.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let entitlementsURL = repoRoot.appendingPathComponent("WeavePivot/Resources/WeavePivot.entitlements")
        let plistData = try Data(contentsOf: entitlementsURL)
        let plist = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        )
        XCTAssertEqual(plist["com.apple.security.personal-information.calendars"] as? Bool, true)

        await plugin.deactivate()
    }

    @MainActor
    func renderInteractivePillCGImage<V: View>(
        _ content: V,
        size explicitSize: CGSize? = nil,
        scale: CGFloat = 1
    ) -> CGImage? {
        _ = NSApplication.shared
        let host = NSHostingView(
            rootView: content
                .transaction {
                    $0.animation = nil
                    $0.disablesAnimations = true
                }
        )
        let fitting = host.fittingSize
        let size = explicitSize ?? CGSize(width: max(1, ceil(fitting.width)), height: max(1, ceil(fitting.height)))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        let effectiveScale = max(1, scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int((size.width * effectiveScale).rounded())),
            pixelsHigh: max(1, Int((size.height * effectiveScale).rounded())),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }
}
