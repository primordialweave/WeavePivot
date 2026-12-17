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

    @MainActor
    func testIsland3WidgetSizeAndCompartmentReconfigUpdatesSnapshotsAndJadePillSelection() async throws {
        // 1. Regression guard: JadePill(selected: true, emphasis: .soft) MUST render prominently (never silently overwritten by `.soft`).
        let selectedPill = JadePill("2×1", icon: .check, selected: true, emphasis: .soft, height: 26, horizontalPadding: 9)
            .padding(6)
            .environment(\.colorScheme, .dark)
        let unselectedPill = JadePill("2×1", icon: .check, selected: false, emphasis: .soft, height: 26, horizontalPadding: 9)
            .padding(6)
            .environment(\.colorScheme, .dark)
        let selImg = try XCTUnwrap(renderInteractivePillCGImage(selectedPill, size: CGSize(width: 84, height: 42)))
        let unselImg = try XCTUnwrap(renderInteractivePillCGImage(unselectedPill, size: CGSize(width: 84, height: 42)))
        let selData = try XCTUnwrap(selImg.dataProvider?.data as Data?)
        let unselData = try XCTUnwrap(unselImg.dataProvider?.data as Data?)
        XCTAssertNotEqual(selData, unselData, "Selected JadePill must visually differ from unselected soft JadePill")

        // 2. Regression guard: Rendering the same widget across small1x1 / wide2x1 / canvas2x2 produces distinct adaptive layouts.
        let notePlugin = QuickNotePlugin()
        await notePlugin.seedItemsForTesting([
            QuickNoteItem(text: "Check Bento resize", isDone: false),
            QuickNoteItem(text: "Check top-wing compartment", isDone: false)
        ])
        let wideSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let smallSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .small1x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let canvasSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false,
            fieldValues: [:]
        )
        let wideJSON = try String(data: JSONEncoder().encode(wideSnap), encoding: .utf8) ?? ""
        let smallJSON = try String(data: JSONEncoder().encode(smallSnap), encoding: .utf8) ?? ""
        let canvasJSON = try String(data: JSONEncoder().encode(canvasSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(wideJSON.contains("quicknote.deck") && wideJSON.contains("wide2x1"), "wide2x1 should render obsidian note deck with wide2x1 layout")
        XCTAssertTrue(smallJSON.contains("quicknote.deck") && smallJSON.contains("compact1x1"), "small1x1 should render obsidian note deck with compact1x1 layout")
        XCTAssertTrue(canvasJSON.contains("quicknote.deck") && canvasJSON.contains("canvas2x2"), "canvas2x2 should render obsidian note deck with canvas2x2 layout")
    }

    @MainActor
    func testIsland3Step3MediaControlDormantLiveWingPriorityAndSatelliteTap() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }

        let mist = TestMistBox()
        let tracks = [
            MediaPlaybackSnapshot(
                player: .appleMusic,
                state: .playing,
                trackTitle: "Celadon Rain",
                artist: "Studio Jade",
                album: "Primordial",
                automationState: .authorized
            ),
            MediaPlaybackSnapshot(
                player: .appleMusic,
                state: .playing,
                trackTitle: "Obsidian Moon",
                artist: "Studio Jade",
                album: "Primordial",
                automationState: .authorized
            )
        ]
        let mockMedia = MockMediaControlProvider(tracks: tracks, automationState: .authorized)
        let mediaPlugin = MediaControlPlugin(
            provider: mockMedia,
            hostActions: MediaControlPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            )
        )

        let now = Date()
        let mockCal = MockCalendarEventProvider(
            state: .authorized,
            events: [
                CalendarAgendaItem(
                    id: "wing-ev-1",
                    title: "Island Review",
                    startDate: now.addingTimeInterval(12 * 60),
                    endDate: now.addingTimeInterval(42 * 60),
                    calendarTitle: "Work"
                )
            ]
        )
        let calPlugin = CalendarPlugin(
            provider: mockCal,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            ),
            nowProvider: { now }
        )

        let registry = PluginRegistry()
        try await registry.register(mediaPlugin)
        try await registry.register(calPlugin)
        try await registry.activate(id: MediaControlPlugin.pluginID)
        try await registry.activate(id: CalendarPlugin.pluginID)

        // 1. Media widget renders distinct adaptive 1x1, 2x1, and compartment views with dedicated skipPrevious/pause/skipNext icons.
        let wideSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        let wideJSON = try String(data: JSONEncoder().encode(wideSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(wideJSON.contains("Celadon Rain"))
        XCTAssertTrue(wideJSON.contains("skipPrevious"))
        XCTAssertTrue(wideJSON.contains("pause"))
        XCTAssertTrue(wideJSON.contains("skipNext"))

        let compSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: true, fieldValues: [:])
        let compJSON = try String(data: JSONEncoder().encode(compSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(compJSON.contains("media.action.previous"))
        XCTAssertTrue(compJSON.contains("media.action.pause"))
        XCTAssertTrue(compJSON.contains("media.action.next"))

        // 2. Transport actions advance track and toggle play/pause cleanly.
        let nextSnap = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.next"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        let nextJSON = try String(data: JSONEncoder().encode(nextSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(nextJSON.contains("Obsidian Moon"))

        // 3. Dormant Live Wing arbitration via PluginRegistry: urgent Calendar meeting (priority 25) preempts playing Music (priority 18).
        let bothWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(bothWings.count, 2)
        XCTAssertEqual(bothWings[0].snapshot.widgetID, CalendarPlugin.widgetID)
        XCTAssertEqual(bothWings[0].snapshot.rightLabel, "12m")
        XCTAssertEqual(bothWings[0].snapshot.badgeCount, 12)
        XCTAssertEqual(bothWings[0].snapshot.priority, 25)
        XCTAssertEqual(bothWings[1].snapshot.widgetID, MediaControlPlugin.widgetID)
        XCTAssertEqual(bothWings[1].snapshot.rightLabel, "♪")
        XCTAssertEqual(bothWings[1].snapshot.priority, 18)

        let calSatellite = IslandSatelliteBadgeModel.widget(
            widgetID: bothWings[0].snapshot.widgetID,
            iconName: bothWings[0].snapshot.iconName,
            badgeText: bothWings[0].snapshot.badgeCount.map { "\($0)" },
            isUrgent: bothWings[0].snapshot.priority >= 20
        )
        XCTAssertEqual(calSatellite.countText, "12")
        XCTAssertEqual(calSatellite.iconName, .calendar)

        // When no imminent meeting exists, playing Music seamlessly wins the dormant live wing.
        await mockCal.setState(.authorized, events: [])
        let musicOnlyWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(musicOnlyWings.count, 1)
        XCTAssertEqual(musicOnlyWings[0].snapshot.widgetID, MediaControlPlugin.widgetID)
        XCTAssertEqual(musicOnlyWings[0].snapshot.rightLabel, "♪")
        let musicSatellite = IslandSatelliteBadgeModel.widget(
            widgetID: musicOnlyWings[0].snapshot.widgetID,
            iconName: musicOnlyWings[0].snapshot.iconName,
            badgeText: nil,
            isUrgent: false
        )
        XCTAssertNil(musicSatellite.countText)
        XCTAssertEqual(musicSatellite.iconName, .music)

        // Pausing playback clears Music live wing cleanly.
        _ = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.playPause"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        let pausedWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertTrue(pausedWings.isEmpty)

        // Re-playing + enabling Mist Shield redacts track title and suppresses dormant live wing.
        _ = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.playPause"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        mist.set(true)
        let mistSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        let mistJSON = try String(data: JSONEncoder().encode(mistSnap), encoding: .utf8) ?? ""
        XCTAssertFalse(mistJSON.contains("Obsidian Moon"))
        XCTAssertEqual(mistSnap.subtitle, "island.action.mist")
        guard case .mediaDeck(_, let maskedModel) = mistSnap.nodes.first else {
            return XCTFail("Expected a redacted media deck")
        }
        XCTAssertEqual(maskedModel.subtitle, mistSnap.subtitle)
        let mistWing = await mediaPlugin.islandLiveWingSnapshot(widgetID: MediaControlPlugin.widgetID)
        XCTAssertNil(mistWing)

        await registry.deactivateAll()
    }

    @MainActor
    func testIsland3Step3ExternalJSCAndExtensionKitPluginsContributeDualFormIslandWidgets() async throws {
        // 1. Real third-party `.weaveplugin` JSC bundle with `contributions.json` declaring `islandWidgets` + isolated localization.
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-ext-island-\(UUID().uuidString)", isDirectory: true)
        let bundleURL = tempRoot.appendingPathComponent("com.demo.pomodoro.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let manifest = PluginManifest(
            id: "com.demo.pomodoro",
            displayNameKey: "pomodoro.plugin.title",
            summaryKey: "pomodoro.plugin.summary",
            iconName: "clock",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus],
            activationEvents: [.onLaunch],
            canDisable: true
        )
        try JSONEncoder().encode(manifest).write(to: bundleURL.appendingPathComponent("manifest.json"))

        // Include both a valid widget (with attempted spoofed pluginID) and a forbidden `builtin.` widget ID.
        let contributionsJSON = """
        {
          "islandWidgets": [
            {
              "id": "com.demo.pomodoro.timer",
              "pluginID": "builtin.calendar",
              "displayNameKey": "pomodoro.widget.title",
              "iconName": "clock",
              "supportedSizes": ["small1x1", "wide2x1"],
              "defaultSize": "wide2x1",
              "placement": "both",
              "supportsDormantLiveWing": true
            },
            {
              "id": "builtin.spoofed.widget",
              "displayNameKey": "bad",
              "iconName": "bolt"
            }
          ]
        }
        """
        try Data(contributionsJSON.utf8).write(to: bundleURL.appendingPathComponent("contributions.json"))

        let stringsJSON = """
        {
          "sourceLanguage": "en",
          "strings": {
            "pomodoro.widget.title": {
              "localizations": {
                "en": { "stringUnit": { "state": "translated", "value": "Pomodoro Focus" } },
                "zh-Hans": { "stringUnit": { "state": "translated", "value": "番茄专注" } }
              }
            }
          }
        }
        """
        try Data(stringsJSON.utf8).write(to: bundleURL.appendingPathComponent("Localizable.xcstrings"))

        let script = """
        let running = false;
        let rev = 1;
        function buildSnapshot(widgetID, size, isComp) {
          return {
            title: "pomodoro.widget.title",
            subtitle: running ? "24:59" : "25:00",
            iconName: "clock",
            revision: rev,
            nodes: [
              {
                text: { id: "p.status", content: running ? "Focusing" : "Ready", style: "sectionHeader" }
              },
              {
                actionButton: {
                  id: "p.toggle",
                  title: running ? "Pause" : "Start",
                  iconName: running ? "pause" : "play",
                  actionID: "pomodoro.toggle",
                  emphasis: "primary"
                }
              }
            ]
          };
        }
        module.exports = {
          activate() {},
          renderIslandWidget(widgetID, size, isComp, fields) {
            return buildSnapshot(widgetID, size, isComp);
          },
          handleIslandWidgetAction(actionID, widgetID, size, isComp, fields) {
            if (actionID === "pomodoro.toggle") {
              running = !running;
              rev += 1;
            }
            return buildSnapshot(widgetID, size, isComp);
          },
          islandLiveWingSnapshot(widgetID) {
            return running ? {
              widgetID: widgetID,
              iconName: "clock",
              leftLabel: "Focus",
              rightLabel: "25m",
              badgeCount: 25,
              priority: 99
            } : null;
          }
        };
        """
        try Data(script.utf8).write(to: bundleURL.appendingPathComponent("index.js"))

        let registry = PluginRegistry()
        let localizer = PluginLocalizer()
        await registry.setLocalizer(localizer)
        let manager = ExternalPluginManager(
            mode: .ephemeral,
            registry: registry,
            settingsStore: PluginSettingsStore(mode: .ephemeral),
            dataStore: PluginDataStore(mode: .ephemeral)
        )
        _ = try await manager.installBundle(at: bundleURL, approvedCapabilities: true, activateImmediately: true)

        // Security check: reserved `builtin.` widget rejected & owner pluginID re-stamped to `com.demo.pomodoro`.
        let widgets = await registry.activeIslandWidgetDescriptors()
        XCTAssertEqual(widgets.count, 1)
        XCTAssertEqual(widgets[0].id, "com.demo.pomodoro.timer")
        XCTAssertEqual(widgets[0].pluginID, "com.demo.pomodoro")

        // Plugin-isolated localization resolves cleanly.
        XCTAssertEqual(
            localizer.resolve(key: "pomodoro.widget.title", pluginID: "com.demo.pomodoro", languageCode: "zh-Hans", hostFallback: { $0 }),
            "番茄专注"
        )
        XCTAssertEqual(
            localizer.resolve(key: "pomodoro.widget.title", pluginID: "com.demo.pomodoro", languageCode: "en", hostFallback: { $0 }),
            "Pomodoro Focus"
        )

        // Render initial widget snapshot & dispatch toggle action inside isolated JSC worker.
        let rawInitial = await registry.renderIslandWidget(pluginID: "com.demo.pomodoro", widgetID: "com.demo.pomodoro.timer", size: .wide2x1, isCompartment: false)
        let initial = try XCTUnwrap(rawInitial)
        XCTAssertEqual(initial.subtitle, "25:00")
        let wingBefore = await registry.activeIslandLiveWingSnapshots()
        XCTAssertTrue(wingBefore.isEmpty)

        let rawToggled = await registry.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: "com.demo.pomodoro", surfaceID: "com.demo.pomodoro.timer", actionID: "pomodoro.toggle"),
            widgetID: "com.demo.pomodoro.timer",
            size: .wide2x1,
            isCompartment: false
        )
        let toggled = try XCTUnwrap(rawToggled)
        XCTAssertEqual(toggled.subtitle, "24:59")

        // External live wing priority is clamped <= 19 so untrusted plugins cannot hijack urgent built-in Calendar (25).
        let wingsAfter = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(wingsAfter.count, 1)
        XCTAssertEqual(wingsAfter[0].snapshot.widgetID, "com.demo.pomodoro.timer")
        XCTAssertEqual(wingsAfter[0].snapshot.rightLabel, "25m")
        XCTAssertLessThanOrEqual(wingsAfter[0].snapshot.priority, 19)

        // 2. ExtensionKit out-of-process XPC bridge round-trip for renderIslandWidget / handleIslandWidgetAction / islandLiveWingSnapshot.
        final class MockIslandXPCTransport: @unchecked Sendable, ExtensionKitTransport {
            func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {}
            func invalidateProcess() async {}
            func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
                switch request.command {
                case .activate, .deactivate:
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
                case .renderIslandWidget:
                    let snap = JadeDeclarativeViewSnapshot(title: "ext.widget", subtitle: "XPC", iconName: "plugins", nodes: [], revision: 1)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(snap))
                case .handleIslandWidgetAction:
                    let snap = JadeDeclarativeViewSnapshot(title: "ext.widget", subtitle: "Acted", iconName: "plugins", nodes: [], revision: 2)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(snap))
                case .islandLiveWingSnapshot:
                    let wing = IslandWidgetLiveWingSnapshot(widgetID: "com.ext.xpc.card", iconName: "plugins", leftLabel: "Sync", rightLabel: "OK", priority: 50)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(wing))
                default:
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: false)
                }
            }
        }

        let extManifest = PluginManifest(
            id: "com.ext.xpc",
            displayNameKey: "ext.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [.localProcessStatus],
            canDisable: true
        )
        let extPlugin = ExtensionKitHostPlugin(
            manifest: extManifest,
            contributions: ExternalPluginContributionsManifest(
                islandWidgets: [
                    IslandWidgetDescriptor(
                        id: "com.ext.xpc.card",
                        pluginID: "spoofed",
                        displayNameKey: "ext.card",
                        iconName: "plugins",
                        supportsDormantLiveWing: true
                    )
                ]
            ),
            transport: MockIslandXPCTransport()
        )
        try await registry.register(extPlugin)
        try await registry.activate(id: extManifest.id)

        XCTAssertEqual(extPlugin.islandWidgets.first?.pluginID, "com.ext.xpc")
        let rawExtSnap = await registry.renderIslandWidget(pluginID: "com.ext.xpc", widgetID: "com.ext.xpc.card", size: .wide2x1, isCompartment: true)
        let extSnap = try XCTUnwrap(rawExtSnap)
        XCTAssertEqual(extSnap.subtitle, "XPC")
        let rawExtActed = await registry.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: "com.ext.xpc", surfaceID: "com.ext.xpc.card", actionID: "refresh"),
            widgetID: "com.ext.xpc.card",
            size: .wide2x1,
            isCompartment: true
        )
        let extActed = try XCTUnwrap(rawExtActed)
        XCTAssertEqual(extActed.subtitle, "Acted")
        let rawExtWing = await extPlugin.islandLiveWingSnapshot(widgetID: "com.ext.xpc.card")
        let extWing = try XCTUnwrap(rawExtWing)
        XCTAssertEqual(extWing.rightLabel, "OK")
        XCTAssertLessThanOrEqual(extWing.priority, 19)

        await registry.deactivateAll()
    }

    @MainActor
    func testAgentPulseCardRedactsToolNameAndBlocksBlindApprovalUnderMistShield() async throws {
        // 1. Working badge must never leak `toolName` when Mist Shield redaction is active.
        XCTAssertEqual(
            IslandAgentPulseCardView.resolvedWorkingBadgeLabel(toolName: "Bash", workingShort: "Working", isRedacted: true),
            "Working"
        )
        XCTAssertEqual(
            IslandAgentPulseCardView.resolvedWorkingBadgeLabel(toolName: "Bash", workingShort: "Working", isRedacted: false),
            "Bash"
        )
        XCTAssertEqual(
            IslandAgentPulseCardView.resolvedWorkingBadgeLabel(toolName: "   ", workingShort: "Working", isRedacted: false),
            "Working"
        )

        // 2. Only strictly non-revealing deny/dismiss actions remain interactive under Mist Shield.
        XCTAssertTrue(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "approve", isRedacted: true))
        XCTAssertTrue(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "focus", isRedacted: true))
        XCTAssertTrue(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "open", isRedacted: true))
        XCTAssertFalse(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "deny", isRedacted: true))
        XCTAssertFalse(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "dismiss", isRedacted: true))
        XCTAssertFalse(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "approve", isRedacted: false))

        // 3. Defense-in-depth host gate blocks all non-safe actions on sensitive pulses while Mist Shield is on.
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {}
        )
        defer { host.shutDown() }

        var triggeredActionIDs: [String] = []
        host.onHandleTransientPulseAction = { _, action in
            triggeredActionIDs.append(action.id)
        }

        let approveAction = IslandTransientPulseAction(id: "approve", title: "Allow", iconName: "check", actionID: "zhiwei.agent.approve.req-1")
        let denyAction = IslandTransientPulseAction(id: "deny", title: "Deny", iconName: "close", actionID: "zhiwei.agent.deny.req-1")
        let dismissAction = IslandTransientPulseAction(id: "dismiss", title: "Close", iconName: "close", actionID: "zhiwei.agent.dismiss")
        let focusAction = IslandTransientPulseAction(id: "focus", title: "Jump", iconName: "externalLink", actionID: "zhiwei.agent.focus.sess-1")
        let openAction = IslandTransientPulseAction(id: "open", title: "Open", iconName: "openExternal", actionID: "zhiwei.download.open.1")
        let ejectAction = IslandTransientPulseAction(id: "eject", title: "Eject", iconName: "externalDrive", actionID: "zhiwei.volume.eject.1")
        let revealAction = IslandTransientPulseAction(id: "reveal", title: "Reveal", iconName: "folderOpen", actionID: "zhiwei.download.reveal.1")
        let sensitivePulse = IslandTransientPulse(
            id: "zhiwei.agent.waiting",
            pluginID: "builtin.zhiwei",
            iconName: "bolt",
            label: "Claude",
            value: "rm -rf /tmp/demo",
            durationSeconds: 30,
            priority: 40,
            isSensitive: true,
            actions: [approveAction, denyAction, focusAction, dismissAction]
        )

        host.setMistEnabled(true)
        host.presentTransientPulse(sensitivePulse)
        for blocked in [approveAction, focusAction, openAction, ejectAction, revealAction] {
            host.triggerTransientPulseAction(blocked)
        }
        await Task.yield()
        XCTAssertTrue(triggeredActionIDs.isEmpty, "Mist Shield must fail-closed block all non-safe actions on sensitive pulses")
        XCTAssertEqual(host.activeTransientPulse?.id, sensitivePulse.id)

        host.triggerTransientPulseAction(dismissAction)
        await Task.yield()
        XCTAssertEqual(triggeredActionIDs, ["dismiss"])
        XCTAssertNil(host.activeTransientPulse)

        host.presentTransientPulse(sensitivePulse)
        host.triggerTransientPulseAction(denyAction)
        await Task.yield()
        XCTAssertEqual(triggeredActionIDs, ["dismiss", "deny"])
        XCTAssertNil(host.activeTransientPulse)

        // With Mist Shield disabled, approve dispatches normally.
        host.setMistEnabled(false)
        host.presentTransientPulse(sensitivePulse)
        host.triggerTransientPulseAction(approveAction)
        await Task.yield()
        XCTAssertEqual(triggeredActionIDs, ["dismiss", "deny", "approve"])
    }

    func testCalendarEventScopedMeetingURLDoesNotFallbackToUnrelatedNextMeeting() async throws {
        final class ActionRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var openedURLs: [URL] = []
            func recordURL(_ url: URL) { lock.withLock { openedURLs.append(url) } }
            var urls: [URL] { lock.withLock { openedURLs } }
        }
        final class PasteboardCapture: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var copied: [String] = []
            var copiedTexts: [String] { lock.withLock { copied } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { copied.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        let fixedNow = Date(timeIntervalSince1970: 1_796_280_000)
        let events = [
            CalendarAgendaItem(
                id: "ev-with-link",
                title: "Design Sync",
                startDate: fixedNow.addingTimeInterval(15 * 60),
                endDate: fixedNow.addingTimeInterval(45 * 60),
                isAllDay: false,
                calendarTitle: "Work",
                meetingURLString: "https://meet.example.com/design-sync"
            ),
            CalendarAgendaItem(
                id: "ev-no-link",
                title: "In-Person Coffee",
                startDate: fixedNow.addingTimeInterval(90 * 60),
                endDate: fixedNow.addingTimeInterval(120 * 60),
                isAllDay: false,
                calendarTitle: "Personal",
                meetingURLString: nil
            )
        ]

        let recorder = ActionRecorder()
        let pasteboard = PasteboardCapture()
        let plugin = CalendarPlugin(
            provider: MockCalendarEventProvider(state: .authorized, events: events),
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { false },
                localize: { $0 },
                openURL: { recorder.recordURL($0) }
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

        // Render first to populate `meetingURLsByEventID` and `lastNextMeetingURL`.
        _ = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])

        // Event-scoped copy/join for an event with no meeting URL must NOT fall back to `ev-with-link`'s URL.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink.ev-no-link"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.joinMeeting.ev-no-link"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertTrue(pasteboard.copiedTexts.isEmpty, "Event without a meeting link must not copy another meeting's URL")
        XCTAssertTrue(recorder.urls.isEmpty, "Event without a meeting link must not open another meeting's URL")

        // Event-scoped action for an event that DOES have a link works normally.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink.ev-with-link"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.copiedTexts, ["https://meet.example.com/design-sync"])

        // Unscoped next-meeting join still uses `lastNextMeetingURL`.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.joinMeeting"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(recorder.urls.map(\.absoluteString), ["https://meet.example.com/design-sync"])
        await plugin.deactivate()
    }

    @MainActor
    func testCalendarMistShieldBlocksMeetingURLActionsAndCompactRenderPreservesMonthGridURLs() async throws {
        final class MistAndURLRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _mist = false
            private var _urls: [URL] = []
            var isMist: Bool { lock.withLock { _mist } }
            var urls: [URL] { lock.withLock { _urls } }
            func setMist(_ enabled: Bool) { lock.withLock { _mist = enabled } }
            func recordURL(_ url: URL) { lock.withLock { _urls.append(url) } }
        }
        final class PasteboardCapture: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var texts: [String] = []
            var copiedTexts: [String] { lock.withLock { texts } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { texts.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        let fixedNow = Date(timeIntervalSince1970: 1_770_000_000)
        let futureEvent = CalendarAgendaItem(
            id: "ev-future-grid",
            title: "Next Week Review",
            startDate: fixedNow.addingTimeInterval(4 * 86_400),
            endDate: fixedNow.addingTimeInterval(4 * 86_400 + 3600),
            calendarTitle: "Work",
            meetingURLString: "https://meet.example.com/future-review"
        )
        let todayEvent = CalendarAgendaItem(
            id: "ev-today",
            title: "Today Standup",
            startDate: fixedNow.addingTimeInterval(15 * 60),
            endDate: fixedNow.addingTimeInterval(45 * 60),
            calendarTitle: "Work",
            meetingURLString: "https://meet.example.com/today-standup"
        )
        let recorder = MistAndURLRecorder()
        let pasteboard = PasteboardCapture()
        let plugin = CalendarPlugin(
            provider: MockCalendarEventProvider(state: .authorized, events: [todayEvent, futureEvent]),
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { recorder.isMist },
                localize: { $0 },
                openURL: { recorder.recordURL($0) }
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

        // 1. Month-grid render caches both today and future event URLs; subsequent compact render must NOT wipe the future URL.
        _ = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])
        _ = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink.ev-future-grid"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.copiedTexts, ["https://meet.example.com/future-review"])

        // 2. Enabling Mist Shield clears cached URLs on render and blocks both copy and join actions.
        recorder.setMist(true)
        _ = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.joinMeeting.ev-today"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.copiedTexts.count, 1, "Mist Shield must block copying meeting links")
        XCTAssertTrue(recorder.urls.isEmpty, "Mist Shield must block opening meeting links")

        await plugin.deactivate()
    }
}
