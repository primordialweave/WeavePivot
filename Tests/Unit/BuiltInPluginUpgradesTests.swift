import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveArchiveConvertPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin

// MARK: - Isolated Test Brokers (Zero NSPasteboard.general / Zero Disk Side Effects)

private actor MockPluginPasteboardBroker: PluginPasteboardBroker {
    var writtenTexts: [String] = []
    var writtenPNGCount = 0

    func readCurrentText() async -> String? { writtenTexts.last }
    func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
        writtenTexts.append(text)
        return true
    }
    func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool {
        writtenPNGCount += 1
        return true
    }
}

private actor MockPluginFeedbackBroker: PluginFeedbackBroker {
    var haptics: [PluginHapticCue] = []
    var toasts: [String] = []

    func showToast(message: String, tone: PluginFeedbackTone) async { toasts.append(message) }
    func announceVoiceOver(_ message: String) async {}
    func performHaptic(_ cue: PluginHapticCue) async { haptics.append(cue) }
    func triggerReturnFlight(summary: String, assetID: UUID?) async {}
}

private actor MockPluginAssetBroker: PluginAssetBroker {
    let repository: SQLiteAssetRepository
    var savedAssets: [WeaveAsset] = []

    init(repository: SQLiteAssetRepository) {
        self.repository = repository
    }

    func query(_ filter: AssetQuery) async throws -> [WeaveAsset] {
        try await repository.query(filter)
    }

    func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset {
        try await repository.upsert(asset)
    }

    func saveTextToDesk(_ text: String, alias: String?, tags: [String], triggerReturnFlight: Bool) async throws -> WeaveAsset {
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(text),
            contentFingerprint: "mock-text:\(UUID().uuidString)",
            customAlias: alias,
            tags: tags
        )
        let saved = try await repository.upsert(asset)
        savedAssets.append(saved)
        return saved
    }

    func saveManagedBlobToDesk(
        data: Data,
        fileExtension: String,
        kind: AssetKind,
        plainText: String?,
        alias: String?,
        tags: [String],
        triggerReturnFlight: Bool
    ) async throws -> WeaveAsset {
        let blobID = UUID()
        let asset = WeaveAsset(
            kind: kind,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: fileExtension),
            plainText: plainText,
            contentFingerprint: "mock-blob:\(ManagedBlobStore.sha256Hex(of: data))",
            byteCount: Int64(data.count),
            customAlias: alias,
            tags: tags
        )
        let saved = try await repository.publishManagedAssets([
            SQLiteAssetRepository.ManagedAssetDraft(
                asset: asset,
                title: alias ?? "blob.\(fileExtension)",
                searchText: "\(alias ?? "") \(tags.joined(separator: " "))",
                blobData: data
            )
        ])
        let out = saved.first ?? asset
        savedAssets.append(out)
        return out
    }

    func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data {
        try await repository.readManagedBlob(id: id, fileExtension: fileExtension)
    }

    func remove(ids: Set<UUID>) async throws {
        try await repository.remove(ids: ids)
    }
}

private struct MockOCRService: TextRecognizing {
    let fixedText: String
    func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
        fixedText
    }
}

private struct MockScreenPermissionProvider: ScreenCapturePermissionProviding {
    let state: PermissionState
    func currentPermissionState() -> PermissionState { state }
    @MainActor func requestPermission() -> Bool { state == .granted }
    @MainActor func openScreenRecordingSettings() {}
}

private struct MockScreenCapturer: ScreenRegionCapturing {
    func capture(region: CaptureRegion) async throws -> CaptureOutput {
        let sample = BuiltInPluginUpgradesTests.makeTestPNGImage()
        return CaptureOutput(region: region, pngData: sample.pngData, cgImage: sample.cgImage)
    }
}

// MARK: - Full Built-in Plugin Upgrade Test Suite (`ADR-016`, `ADR-022`)

final class BuiltInPluginUpgradesTests: XCTestCase {

    static func makeTestPNGImage(width: Int = 24, height: Int = 16) -> (cgImage: CGImage, pngData: Data) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(red: 0.24, green: 0.65, blue: 0.52, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cg = ctx.makeImage()!
        let data = CaptureFlowImageService.encodePNG(cg)!
        return (cg, data)
    }

    @MainActor
    func testApplicationCaptureCallbacksCopyOnceAndRefreshIndependentHistories() async throws {
        _ = NSApplication.shared
        let captureRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let clipboardRepository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.app-capture-completion.\(UUID().uuidString)"))
        let controller = ApplicationController(automated: true)
        controller.clipboardStore = ClipboardStore(
            repository: clipboardRepository,
            broker: PasteboardBroker(board: board),
            settings: UserSettings(),
            deskRepository: captureRepository,
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )
        controller.wirePluginCallbacks()
        let coordinator = controller.captureCoordinator
        coordinator.autoIndexCapturesInBackground = false
        defer {
            coordinator.shutDown()
            controller.clipboardStore.stopMonitoring()
            board.releaseGlobally()
        }

        // Exercise the production image result writer and production callback, without
        // launching the app or replacing its history-refresh callback with a test double.
        let image = Self.makeTestPNGImage(width: 64, height: 48)
        let rect = CGRect(x: 0, y: 0, width: 64, height: 48)
        let output = CaptureOutput(
            region: CaptureRegion(
                displayID: 1, globalPointsRect: rect, displayLocalSourceRect: rect,
                pixelWidth: 64, pixelHeight: 48, backingScaleFactor: 1
            ),
            pngData: image.pngData,
            cgImage: image.cgImage
        )
        coordinator.lastOutput = output
        coordinator.lastOriginalOutput = output
        coordinator.copyLastCapture()
        let afterImageCopy = board.changeCount
        XCTAssertEqual(board.data(forType: .png), image.pngData)
        for _ in 0..<100 {
            if controller.deskStore.captureItems.count == 1, controller.clipboardStore.items.count == 1 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(board.changeCount, afterImageCopy, "History refresh must not write the image a second time")
        XCTAssertEqual(controller.deskStore.captureItems.count, 1)
        XCTAssertEqual(controller.clipboardStore.items.count, 1)
        XCTAssertEqual(controller.deskStore.captureItems.first?.scopes, [.captureHistory])
        XCTAssertEqual(controller.clipboardStore.items.first?.scopes, [.clipboardHistory])

        // Wrap, then invoke, the actual App wiring so duplicate publication or a writer
        // left inside the notification callback cannot hide behind hand-built callbacks.
        let liveWriter = try XCTUnwrap(coordinator.recordingPasteboardWriter)
        let liveNotification = try XCTUnwrap(coordinator.onRecordingHistoryRecorded)
        var writeCount = 0
        var notificationCount = 0
        var afterMediaCopy: Int?
        coordinator.recordingPasteboardWriter = { asset, data in
            writeCount += 1
            let succeeded = liveWriter(asset, data)
            afterMediaCopy = board.changeCount
            return succeeded
        }
        coordinator.onRecordingHistoryRecorded = { asset, result in
            notificationCount += 1
            liveNotification(asset, result)
        }
        let gif = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(
            frames: [(image: image.cgImage, delaySeconds: 0.1), (image: image.cgImage, delaySeconds: 0.1)]
        ))
        let posterPNG = try XCTUnwrap(SystemScreenCaptureBroker.encodePNG(from: image.cgImage))
        let result = CaptureRecordingResult(
            format: .gif, data: gif, pixelWidth: 64, pixelHeight: 48,
            durationSeconds: 0.2, frameCount: 2, previewImageData: posterPNG
        )
        let published = await coordinator.publishFinishedRecording(
            result, sourceBundleID: "org.example.AppCapture", lifecycleGeneration: coordinator.lifecycleGeneration
        )
        let recording = try XCTUnwrap(published)
        for _ in 0..<100 {
            if controller.deskStore.captureItems.count == 2, controller.clipboardStore.items.count == 2 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(writeCount, 1)
        XCTAssertEqual(notificationCount, 1)
        XCTAssertEqual(board.changeCount, afterMediaCopy)
        XCTAssertEqual(board.data(forType: .init(UTType.gif.identifier)), gif)
        XCTAssertEqual(recording.scopes, [.captureHistory])
        XCTAssertEqual(controller.deskStore.captureItems.count, 2)
        XCTAssertEqual(controller.clipboardStore.items.count, 2)
        XCTAssertTrue(controller.deskStore.items.isEmpty, "Default completion must not add Desk ownership")
        let diskClipboard = try await captureRepository.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertTrue(diskClipboard.isEmpty, "Memory-only clipboard ownership stays in its independent repository")

        // Verify memory-only recording thumbnail seeding uses the merged clipboard asset ID rather than the capture ID.
        let existingClipboardID = UUID()
        let sharedFingerprint = "capture-rec-gif-remap-\(UUID().uuidString)"
        let existingClipboardSeed = WeaveAsset(
            id: existingClipboardID,
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "gif"),
            contentFingerprint: sharedFingerprint,
            sourceBundleID: "org.example.AppCapture",
            byteCount: Int64(gif.count),
            customAlias: "Existing.gif"
        )
        _ = try await clipboardRepository.publishManagedAssets([
            .init(asset: existingClipboardSeed, title: "Existing.gif", searchText: "Existing gif", blobData: gif)
        ])
        XCTAssertNil(controller.clipboardStore.thumbnails[existingClipboardID])
        let remappedCapture = WeaveAsset(
            id: UUID(),
            kind: .image,
            scopes: [.captureHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "gif"),
            contentFingerprint: sharedFingerprint,
            sourceBundleID: "org.example.AppCapture",
            byteCount: Int64(gif.count),
            customAlias: "Remapped.gif"
        )
        liveNotification(remappedCapture, result)
        for _ in 0..<100 {
            if controller.clipboardStore.thumbnails[existingClipboardID] != nil { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNotNil(controller.clipboardStore.thumbnails[existingClipboardID])
        XCTAssertNil(controller.clipboardStore.thumbnails[remappedCapture.id])

        await controller.clipboardStore.clearClipboardHistory()
        let survivingCaptures = try await captureRepository.query(AssetQuery(scope: .captureHistory))
        XCTAssertEqual(survivingCaptures.count, 2)
        guard case .managedBlob(let blobID, let ext) = recording.payloadLocation else {
            return XCTFail("Recording must own its original media payload")
        }
        let survivingGIF = try await captureRepository.readManagedBlob(id: blobID, fileExtension: ext)
        XCTAssertEqual(survivingGIF, gif)
        await clipboardRepository.close()
        await captureRepository.close()
    }

    // MARK: 1. DeskPlugin

    @MainActor
    func testDeskPluginFullEcosystemContracts() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let taskEngine = TaskEngine()
        let deskStore = DeskStore(repository: repo, taskEngine: taskEngine)
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let eventBus = KernelEventBus()
        let pbBroker = MockPluginPasteboardBroker()
        let feedbackBroker = MockPluginFeedbackBroker()
        let assetBroker = MockPluginAssetBroker(repository: repo)

        var openedAssetID: UUID?
        var pasteCount = 0
        let plugin = DeskPlugin(
            store: deskStore,
            hostActions: DeskPluginHostActions(
                openDeskHub: { id in openedAssetID = id },
                pasteFromSystemPasteboard: {
                    pasteCount += 1
                    return 1
                },
                localize: { $0 }
            )
        )

        let registry = PluginRegistry(eventBus: eventBus)
        await registry.setServicesFactory { manifest, _, _ in
            PluginContextServices(
                assets: assetBroker,
                settings: settingsStore.broker(for: manifest.id),
                pasteboard: pbBroker,
                feedback: feedbackBroker,
                eventBus: eventBus
            )
        }
        try await registry.register(plugin)
        try await registry.activate(id: DeskPlugin.pluginID)

        // Settings observer live updates DeskStore
        await registry.notifySettingChanged(pluginID: DeskPlugin.pluginID, key: "deskDefaultViewMode", value: .string("grid"))
        await registry.notifySettingChanged(pluginID: DeskPlugin.pluginID, key: "deskDoubleClickAction", value: .string("openWindow"))
        await registry.notifySettingChanged(pluginID: DeskPlugin.pluginID, key: "deskCopyExternalFilesOnImport", value: .bool(true))
        await registry.notifySettingChanged(pluginID: DeskPlugin.pluginID, key: "deskRemoveUnpinnedAfterDragOut", value: .bool(true))
        await registry.notifySettingChanged(pluginID: DeskPlugin.pluginID, key: "deskUnpinnedCleanupReminderDays", value: .string("30"))
        XCTAssertEqual(deskStore.viewMode, .grid)
        XCTAssertEqual(deskStore.doubleClickAction, .openWindow)
        XCTAssertTrue(deskStore.copyExternalFilesOnImport)
        XCTAssertTrue(deskStore.removeUnpinnedAfterDragOut)
        XCTAssertEqual(deskStore.unpinnedCleanupReminderDays, 30)

        // IslandDropHandling ingests file cleanly
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("weave-desk-drop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let noteURL = tmpDir.appendingPathComponent("celadon-note.txt")
        try Data("jade content".utf8).write(to: noteURL)

        let dropSummary = try await registry.handleIslandDrop(
            pluginID: DeskPlugin.pluginID,
            urls: [noteURL],
            typeIdentifiers: [UTType.fileURL.identifier]
        )
        XCTAssertNotNil(dropSummary)
        XCTAssertFalse(deskStore.items.isEmpty)

        // Seed two text items for merged copy + federated search
        let a1 = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("First celadon paragraph"),
            contentFingerprint: "desk-t1",
            customAlias: "Celadon Invoice",
            tags: ["finance"]
        ))
        let a2 = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Second bamboo paragraph"),
            contentFingerprint: "desk-t2"
        ))
        await deskStore.reload()

        // DeskContextExecuting: copyMergedText uses PluginPasteboardBroker (never NSPasteboard.general)
        try await registry.executeDeskContextAction(
            pluginID: DeskPlugin.pluginID,
            actionID: "desk.action.copyMergedText",
            assets: [a1, a2]
        )
        let written = await pbBroker.writtenTexts
        XCTAssertEqual(written.last, "First celadon paragraph\n\nSecond bamboo paragraph")

        // QuickCommandExecuting
        try await registry.executeQuickCommand(pluginID: DeskPlugin.pluginID, commandID: "desk.pasteToDesk")
        XCTAssertEqual(pasteCount, 1)

        // Federated WorkspaceSearch + Mist Shield privacy gate
        let hits = await registry.searchWorkspace(query: "Celadon", mistEnabled: false)
        XCTAssertTrue(hits.contains(where: { $0.id == "desk.asset.\(a1.id.uuidString)" }))
        let maskedHits = await registry.searchWorkspace(query: "Celadon", mistEnabled: true)
        XCTAssertTrue(maskedHits.isEmpty)

        if let hit = hits.first(where: { $0.id == "desk.asset.\(a1.id.uuidString)" }) {
            await registry.openSearchResult(hit)
            XCTAssertEqual(openedAssetID, a1.id)
        }

        // DeepLinkRouter: open is Mist-safe, paste is blocked under Mist Shield
        let router = PluginDeepLinkRouter(registry: registry)
        await router.setMistShieldProvider { true }
        let openRes = try await router.route(url: URL(string: "weavepivot://plugin/builtin.desk/open?asset=\(a2.id.uuidString)")!)
        XCTAssertTrue(openRes.succeeded)
        XCTAssertEqual(openedAssetID, a2.id)

        do {
            _ = try await router.route(url: URL(string: "weavepivot://plugin/builtin.desk/paste")!)
            XCTFail("Expected mist shield block on desk/paste")
        } catch let err as PluginDeepLinkError {
            if case .blockedByMistShield = err { } else { XCTFail("Unexpected error: \(err)") }
        }

        // KernelEventBus mist propagation + redacted diagnostics
        await eventBus.publish(.mistShieldChanged(enabled: true))
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertTrue(deskStore.mistEnabled)

        let metrics = await registry.collectDiagnosticMetrics()
        XCTAssertEqual(metrics[DeskPlugin.pluginID]?["viewMode"], "grid")
        XCTAssertEqual(metrics[DeskPlugin.pluginID]?["doubleClickAction"], "openWindow")
        XCTAssertEqual(metrics[DeskPlugin.pluginID]?["copyExternalOnImport"], "true")
        XCTAssertEqual(metrics[DeskPlugin.pluginID]?["removeUnpinnedAfterDragOut"], "true")
        XCTAssertEqual(metrics[DeskPlugin.pluginID]?["unpinnedCleanupReminderDays"], "30")

        try await registry.deactivate(id: DeskPlugin.pluginID)
    }

    // MARK: 2. ClipboardPlugin

    @MainActor
    func testClipboardPluginFullEcosystemContracts() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let testBoard = NSPasteboard.withUniqueName()
        defer { testBoard.releaseGlobally() }
        let broker = PasteboardBroker(board: testBoard)
        let store = ClipboardStore(repository: repo, broker: broker, settings: .defaults)

        var openedHubCount = 0
        var mistState = false
        var pastedNextCount = 0
        let plugin = ClipboardPlugin(
            store: store,
            liveMonitoring: false,
            hostActions: ClipboardPluginHostActions(
                openClipboardHub: { _ in openedHubCount += 1 },
                setMistEnabled: { enabled in
                    mistState = enabled
                    store.setMistEnabled(enabled)
                },
                popAndPasteNextFromQueue: { pastedNextCount += 1 },
                localize: { $0 }
            )
        )

        let registry = PluginRegistry()
        try await registry.register(plugin)
        try await registry.activate(id: ClipboardPlugin.pluginID)

        // Seed clipboard item for search (including Pinyin)
        let clipAsset = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("青玉织枢剪贴板测试内容"),
            contentFingerprint: "clip-pinyin-1"
        ))
        await store.reload()

        // QuickCommand + Shortcut execution
        try await registry.executeQuickCommand(pluginID: ClipboardPlugin.pluginID, commandID: "clipboard.showHistory")
        let handled = try await registry.executeShortcut(actionID: GlobalShortcutAction.pasteQueueNext.descriptor.id)
        XCTAssertTrue(handled)
        XCTAssertEqual(openedHubCount, 1)
        XCTAssertEqual(pastedNextCount, 1)

        // DeskContextExecuting: enqueue + save as phrase
        let deskText = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Reusable phrase snippet"),
            contentFingerprint: "desk-phrase-1"
        )
        try await registry.executeDeskContextAction(
            pluginID: ClipboardPlugin.pluginID,
            actionID: "clipboard.desk.addToQueue",
            assets: [deskText]
        )
        XCTAssertTrue(store.pasteQueue.isActive)
        XCTAssertEqual(store.pasteQueue.count, 1)

        try await registry.executeDeskContextAction(
            pluginID: ClipboardPlugin.pluginID,
            actionID: "clipboard.desk.saveAsPhrase",
            assets: [deskText]
        )
        await store.reload()
        XCTAssertTrue(store.items.contains(where: { $0.readableText == "Reusable phrase snippet" && $0.isPinned }))

        // Weft AssetTransforms
        let messy = WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("  hello\n\n\nworld  "), contentFingerprint: "t-clean")
        let cleaned = try await registry.applyAssetTransform(pluginID: ClipboardPlugin.pluginID, transformID: "clipboard.transform.cleanPlainText", asset: messy)
        if case .text(let s) = cleaned {
            XCTAssertFalse(s.contains("\n\n\n"))
            XCTAssertEqual(s.first, "h")
        } else {
            XCTFail("Expected text output")
        }

        let md = WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("# **Bold** Title"), contentFingerprint: "t-md")
        let stripped = try await registry.applyAssetTransform(pluginID: ClipboardPlugin.pluginID, transformID: "clipboard.transform.stripMarkdown", asset: md)
        if case .text(let s) = stripped {
            XCTAssertFalse(s.contains("**"))
            XCTAssertTrue(s.contains("Bold"))
        } else {
            XCTFail("Expected text output")
        }

        // Federated Pinyin search + Mist Shield zero-leak enforcement
        let pinyinHits = await registry.searchWorkspace(query: "qyzs", mistEnabled: false)
        XCTAssertTrue(pinyinHits.contains(where: { $0.id == "clipboard.asset.\(clipAsset.id.uuidString)" }))
        let mistHits = await registry.searchWorkspace(query: "qyzs", mistEnabled: true)
        XCTAssertTrue(mistHits.isEmpty)

        // DeepLinkRouter
        let router = PluginDeepLinkRouter(registry: registry)
        await router.setMistShieldProvider { false }
        _ = try await router.route(url: URL(string: "weavepivot://plugin/builtin.clipboard/mist?enabled=true")!)
        XCTAssertTrue(mistState)
        _ = try await router.route(url: URL(string: "weavepivot://plugin/builtin.clipboard/clearQueue")!)
        XCTAssertEqual(store.pasteQueue.count, 0)

        await router.setMistShieldProvider { true }
        do {
            _ = try await router.route(url: URL(string: "weavepivot://plugin/builtin.clipboard/pasteNext")!)
            XCTFail("Expected pasteNext blocked under Mist Shield")
        } catch let err as PluginDeepLinkError {
            if case .blockedByMistShield = err { } else { XCTFail("Unexpected: \(err)") }
        }

        // Redacted diagnostics (must contain zero user text)
        let metrics = await registry.collectDiagnosticMetrics()
        XCTAssertEqual(metrics[ClipboardPlugin.pluginID]?["memoryOnly"], "true")
        XCTAssertNil(metrics[ClipboardPlugin.pluginID]?.values.first(where: { $0.contains("青玉") }))

        try await registry.deactivate(id: ClipboardPlugin.pluginID)
    }

    // MARK: 3. CapturePlugin

    func testStillCaptureKeepsOnlyExplicitOwnWindowIDsForSnapAndAttribution() throws {
        let ownBundle = try XCTUnwrap(Bundle.main.bundleIdentifier)
        let otherBundle = "org.example.Editor"
        let rect = CGRect(x: 20, y: 35, width: 360, height: 240)
        let candidates: [(pid_t, CaptureWindowHint)] = [
            (10, CaptureWindowHint(windowID: 401, ownerBundleID: ownBundle, frameGlobalPoints: rect)),
            (10, CaptureWindowHint(windowID: 402, ownerBundleID: ownBundle, frameGlobalPoints: rect)),
            (20, CaptureWindowHint(windowID: 403, ownerBundleID: otherBundle, frameGlobalPoints: rect))
        ]
        let center = CGPoint(x: rect.midX, y: rect.midY)

        func snapshot(includingOwnWindowIDs: Set<CGWindowID>) -> CaptureFrozenSnapshot {
            let hints = candidates.compactMap { pid, hint in
                SystemScreenCaptureBroker.excludesOwnWindow(
                    windowID: hint.windowID, ownerPID: pid, currentPID: 10,
                    includingOwnWindowIDs: includingOwnWindowIDs
                ) ? nil : hint
            }
            return CaptureFrozenSnapshot(
                displays: [], framesByDisplayID: [:], windowHints: hints,
                includesOwnWindows: !includingOwnWindowIDs.isEmpty
            )
        }

        let defaultSnapshot = snapshot(includingOwnWindowIDs: [])
        XCTAssertEqual(defaultSnapshot.windowHints.map(\.windowID), [403])
        XCTAssertEqual(CaptureVisualSnapEngine.build(from: defaultSnapshot).hoveredWindow(at: center)?.windowID, 403)

        let optInSnapshot = snapshot(includingOwnWindowIDs: [402])
        XCTAssertEqual(optInSnapshot.windowHints.map(\.windowID), [402, 403])
        XCTAssertEqual(CaptureVisualSnapEngine.build(from: optInSnapshot).hoveredWindow(at: center)?.windowID, 402)
        XCTAssertEqual(CaptureSelectionGeometry.resolveSourceBundleID(
            for: rect, windows: optInSnapshot.windowHints,
            excludingBundleID: optInSnapshot.includesOwnWindows ? nil : ownBundle
        ), ownBundle)
    }

    @MainActor
    func testCapturePluginFullEcosystemContracts() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let taskEngine = TaskEngine()
        let coordinator = CaptureCoordinator(
            repository: repo,
            taskEngine: taskEngine,
            permissionProvider: MockScreenPermissionProvider(state: .granted),
            capturer: MockScreenCapturer(),
            textRecognizer: MockOCRService(fixedText: "Celadon OCR Line"),
            pasteboardWriter: { _, _ in },
            textPasteboardWriter: { _ in },
            presentsOverlays: false
        )
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let assetBroker = MockPluginAssetBroker(repository: repo)

        var requestedModes: [(String, Int?)] = []
        var openedStudioID: UUID?
        let plugin = CapturePlugin(
            coordinator: coordinator,
            hostActions: CapturePluginHostActions(
                openCaptureStudio: { id in openedStudioID = id },
                onCaptureRequested: { mode, secs in requestedModes.append((mode, secs)) },
                localize: { $0 }
            )
        )

        let registry = PluginRegistry()
        await registry.setServicesFactory { manifest, _, _ in
            PluginContextServices(
                assets: assetBroker,
                settings: settingsStore.broker(for: manifest.id)
            )
        }
        try await registry.register(plugin)
        try await registry.activate(id: CapturePlugin.pluginID)

        // Preserve existing TaskCaptureDeskTests invariant
        XCTAssertEqual(plugin.flowSteps.count, 4)

        // Live PluginSettingsObserving syncs directly to CaptureCoordinator
        await registry.notifySettingChanged(pluginID: CapturePlugin.pluginID, key: "captureOutputFormat", value: .string("jpeg"))
        await registry.notifySettingChanged(pluginID: CapturePlugin.pluginID, key: "captureDelaySeconds", value: .string("10"))
        await registry.notifySettingChanged(pluginID: CapturePlugin.pluginID, key: "capturePostSelectionMode", value: .string("quickAccess"))
        await registry.notifySettingChanged(pluginID: CapturePlugin.pluginID, key: "captureShowsCursor", value: .bool(true))
        XCTAssertEqual(coordinator.outputOptions.format, .jpeg)
        XCTAssertEqual(coordinator.delaySeconds, 10)
        XCTAssertEqual(coordinator.postSelectionMode, .quickAccess)
        XCTAssertTrue(coordinator.outputOptions.showsCursor)
        XCTAssertFalse(coordinator.includesOwnWindowsInScreenshots)
        await registry.notifySettingChanged(
            pluginID: CapturePlugin.pluginID, key: "captureIncludesOwnWindows", value: .bool(true)
        )
        XCTAssertTrue(coordinator.includesOwnWindowsInScreenshots)
        await registry.notifySettingChanged(
            pluginID: CapturePlugin.pluginID, key: "captureIncludesOwnWindows", value: .bool(false)
        )
        XCTAssertFalse(coordinator.includesOwnWindowsInScreenshots)
        await registry.notifySettingChanged(
            pluginID: CapturePlugin.pluginID, key: "captureIncludesOwnWindows", value: .bool(true)
        )
        await registry.notifySettingChanged(
            pluginID: CapturePlugin.pluginID, key: "captureIncludesOwnWindows", value: nil
        )
        XCTAssertFalse(coordinator.includesOwnWindowsInScreenshots)

        // Blank filename template normalizes back to default; global mute is never clobbered by plugin sound toggle
        await registry.notifySettingChanged(
            pluginID: CapturePlugin.pluginID, key: "captureFilenameTemplate", value: .string("Custom_{date}")
        )
        XCTAssertEqual(coordinator.filenameTemplate, "Custom_{date}")
        await registry.notifySettingChanged(
            pluginID: CapturePlugin.pluginID, key: "captureFilenameTemplate", value: .string("   ")
        )
        XCTAssertEqual(coordinator.filenameTemplate, CaptureFilenameFormatter.defaultTemplate)

        coordinator.globalSoundEffectsEnabled = false
        await registry.notifySettingChanged(
            pluginID: CapturePlugin.pluginID, key: "captureShutterSoundEnabled", value: .bool(true)
        )
        XCTAssertTrue(coordinator.shutterSoundEnabled)
        XCTAssertFalse(coordinator.isShutterFeedbackEffective)

        // Quality field is conditionally visible only for lossy formats (JPEG / HEIC)
        if case .declarative(let schema) = plugin.settingsDescriptor.presentation {
            let qualityField = schema.sections.flatMap(\.fields).first { $0.id == "captureCompressionQuality" }
            XCTAssertEqual(
                qualityField?.visibleWhen,
                PluginSettingVisibilityCondition(fieldID: "captureOutputFormat", matchingValues: ["jpeg", "heic"])
            )
        } else {
            XCTFail("Expected declarative schema for CapturePlugin")
        }

        // FlowStepExecuting: stitchImages & exportPDF
        let sample = Self.makeTestPNGImage(width: 20, height: 12)
        let items = [
            PluginFlowItem(kind: .image, data: sample.pngData, stem: "s1", fileExtension: "png"),
            PluginFlowItem(kind: .image, data: sample.pngData, stem: "s2", fileExtension: "png")
        ]
        let stitched = try await registry.executeFlowStep(pluginID: CapturePlugin.pluginID, stepID: "capture.flow.stitchImages", inputs: items, parameters: [:])
        XCTAssertEqual(stitched.count, 1)
        XCTAssertEqual(stitched.first?.fileExtension, "png")

        let pdfOut = try await registry.executeFlowStep(pluginID: CapturePlugin.pluginID, stepID: "capture.flow.exportPDF", inputs: items, parameters: [:])
        XCTAssertEqual(pdfOut.first?.fileExtension, "pdf")
        XCTAssertTrue(pdfOut.first?.data.starts(with: Data("%PDF".utf8)) == true)

        // Weft AssetTransforms: OCR & SmartRedact
        let imgAsset = try await assetBroker.saveManagedBlobToDesk(
            data: sample.pngData,
            fileExtension: "png",
            kind: .image,
            plainText: nil,
            alias: "Shot1",
            tags: [],
            triggerReturnFlight: false
        )
        let ocrOut = try await registry.applyAssetTransform(pluginID: CapturePlugin.pluginID, transformID: "capture.transform.ocrExtract", asset: imgAsset)
        XCTAssertEqual(ocrOut, .text("Celadon OCR Line"))

        let redactOut = try await registry.applyAssetTransform(pluginID: CapturePlugin.pluginID, transformID: "capture.transform.smartRedact", asset: imgAsset)
        if case .asset(let created) = redactOut {
            XCTAssertEqual(created.kind, .image)
            XCTAssertTrue(created.tags.contains("redacted"))
        } else {
            XCTFail("Expected redacted image asset")
        }

        // DeskContextExecuting: openInAnnotator
        try await registry.executeDeskContextAction(pluginID: CapturePlugin.pluginID, actionID: "capture.desk.openInAnnotator", assets: [imgAsset])
        XCTAssertEqual(openedStudioID, imgAsset.id)

        // Federated search + Shortcut + DeepLinkRouter + Diagnostics
        let capShortcutHandled = try await registry.executeShortcut(actionID: GlobalShortcutAction.captureRegion.descriptor.id)
        XCTAssertTrue(capShortcutHandled)
        XCTAssertEqual(requestedModes.last?.0, "region")

        let hits = await registry.searchWorkspace(query: "scroll", mistEnabled: false)
        XCTAssertTrue(hits.contains(where: { $0.id == "capture.mode.scrolling" }))

        let router = PluginDeepLinkRouter(registry: registry)
        await router.setMistShieldProvider { false }
        let dlRes = try await router.route(url: URL(string: "weavepivot://plugin/builtin.capture/delayed?seconds=5")!)
        XCTAssertTrue(dlRes.succeeded)
        XCTAssertEqual(requestedModes.last?.0, "delayed")
        XCTAssertEqual(requestedModes.last?.1, 5)

        let metrics = await registry.collectDiagnosticMetrics()
        XCTAssertEqual(metrics[CapturePlugin.pluginID]?["outputFormat"], "jpeg")
        XCTAssertEqual(metrics[CapturePlugin.pluginID]?["permissionState"], "granted")

        try await registry.deactivate(id: CapturePlugin.pluginID)
    }

    // MARK: 4. FlowPlugin

    @MainActor
    func testFlowPluginFullEcosystemContracts() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let taskEngine = TaskEngine()
        let runner = FlowPresetRunner(repository: repo, taskEngine: taskEngine, ocrService: MockOCRService(fixedText: "Flow OCR"))
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: taskEngine,
            ocrService: MockOCRService(fixedText: "Flow OCR")
        )
        let eventBus = KernelEventBus()
        var openedPreset: FlowPresetID?
        var autoRuleToggled: Bool?

        let plugin = FlowPlugin(
            runner: runner,
            orchestrator: orchestrator,
            hostActions: FlowPluginHostActions(
                openFlowStudio: { _, _ in },
                openFlowPreset: { preset, _ in openedPreset = preset },
                onAutoRuleSuggestionsChanged: { enabled in autoRuleToggled = enabled },
                localize: { $0 }
            )
        )

        let registry = PluginRegistry(eventBus: eventBus)
        await registry.setServicesFactory { _, _, _ in
            PluginContextServices(eventBus: eventBus)
        }
        try await registry.register(plugin)
        try await registry.activate(id: FlowPlugin.pluginID)

        // MenuBarContributing reflects workflows & hides under Mist Shield
        let menuItems = await registry.activeMenuBarItems()
        XCTAssertFalse(menuItems.isEmpty)
        await eventBus.publish(.mistShieldChanged(enabled: true))
        try await Task.sleep(for: .milliseconds(40))
        let maskedMenuItems = await registry.activeMenuBarItems()
        XCTAssertTrue(maskedMenuItems.isEmpty)
        await eventBus.publish(.mistShieldChanged(enabled: false))
        try await Task.sleep(for: .milliseconds(40))

        // FlowStepExecuting: bundleArchiveZip creates valid PKZIP
        let zipped = try await registry.executeFlowStep(
            pluginID: FlowPlugin.pluginID,
            stepID: FlowPresetID.bundleArchiveZip.rawValue,
            inputs: [PluginFlowItem(kind: .text, data: Data("hello".utf8), text: "hello", stem: "readme", fileExtension: "txt")],
            parameters: [:]
        )
        XCTAssertEqual(zipped.first?.fileExtension, "zip")
        XCTAssertEqual(zipped.first?.data.prefix(2), Data([0x50, 0x4B])) // "PK"

        // FlowStepExecuting: batchConvertImages PNG -> JPEG
        let sample = Self.makeTestPNGImage()
        let converted = try await registry.executeFlowStep(
            pluginID: FlowPlugin.pluginID,
            stepID: FlowPresetID.batchConvertImages.rawValue,
            inputs: [PluginFlowItem(kind: .image, data: sample.pngData, stem: "pic", fileExtension: "png")],
            parameters: ["format": .string("jpeg")]
        )
        XCTAssertEqual(converted.first?.fileExtension, "jpeg")

        // ContextSuggestionContributing on .toolbox surface with 2 images
        let twoImages = [
            WeaveAsset(kind: .image, scopes: [.deskResident], payloadLocation: .inlineText(""), contentFingerprint: "i1"),
            WeaveAsset(kind: .image, scopes: [.deskResident], payloadLocation: .inlineText(""), contentFingerprint: "i2")
        ]
        let suggestions = await registry.evaluateContextSuggestions(for: PluginSuggestionContext(surface: .toolbox, assets: twoImages, mistEnabled: false))
        XCTAssertEqual(suggestions.first?.id, "flow.rule.\(FlowPresetID.batchConvertImages.rawValue)")
        if let first = suggestions.first {
            try await registry.executeContextSuggestion(first)
            XCTAssertEqual(openedPreset, .batchConvertImages)
        }

        // Settings observer + DeepLink + Diagnostics
        await registry.notifySettingChanged(pluginID: FlowPlugin.pluginID, key: "deskAutoRuleSuggestionsEnabled", value: .bool(false))
        XCTAssertEqual(autoRuleToggled, false)

        let router = PluginDeepLinkRouter(registry: registry)
        await router.setMistShieldProvider { true }
        let presetRes = try await router.route(url: URL(string: "weavepivot://plugin/builtin.flow/preset?id=\(FlowPresetID.bundleArchiveZip.rawValue)")!)
        XCTAssertTrue(presetRes.succeeded)
        XCTAssertEqual(openedPreset, .bundleArchiveZip)

        do {
            _ = try await router.route(url: URL(string: "weavepivot://plugin/builtin.flow/run")!)
            XCTFail("Expected flow/run blocked under Mist Shield")
        } catch let err as PluginDeepLinkError {
            if case .blockedByMistShield = err { } else { XCTFail("Unexpected: \(err)") }
        }

        let metrics = await registry.collectDiagnosticMetrics()
        XCTAssertEqual(metrics[FlowPlugin.pluginID]?["autoRuleSuggestionsEnabled"], "false")
        let suppressedSuggestions = await registry.evaluateContextSuggestions(for: PluginSuggestionContext(surface: .toolbox, assets: twoImages, mistEnabled: false))
        XCTAssertTrue(suppressedSuggestions.isEmpty)

        // Updating and resetting (nil / invalid) Flow settings restores schema defaults cleanly.
        await registry.notifySettingChanged(pluginID: FlowPlugin.pluginID, key: "flowOnDeviceAIEnabled", value: .bool(false))
        await registry.notifySettingChanged(pluginID: FlowPlugin.pluginID, key: "flowDefaultStepTimeoutSeconds", value: .string("60"))
        XCTAssertFalse(orchestrator.onDeviceAIEnabled)
        XCTAssertEqual(orchestrator.defaultStepTimeoutSeconds, 60)

        await registry.notifySettingChanged(pluginID: FlowPlugin.pluginID, key: "flowDefaultStepTimeoutSeconds", value: .string("bad"))
        XCTAssertEqual(orchestrator.defaultStepTimeoutSeconds, 30)
        await registry.notifySettingChanged(pluginID: FlowPlugin.pluginID, key: "flowDefaultStepTimeoutSeconds", value: .string("15"))
        XCTAssertEqual(orchestrator.defaultStepTimeoutSeconds, 15)
        await registry.notifySettingChanged(pluginID: FlowPlugin.pluginID, key: "flowDefaultStepTimeoutSeconds", value: nil)
        await registry.notifySettingChanged(pluginID: FlowPlugin.pluginID, key: "flowOnDeviceAIEnabled", value: nil)
        await registry.notifySettingChanged(pluginID: FlowPlugin.pluginID, key: "deskAutoRuleSuggestionsEnabled", value: nil)

        XCTAssertTrue(orchestrator.onDeviceAIEnabled)
        XCTAssertEqual(orchestrator.defaultStepTimeoutSeconds, 30)
        XCTAssertEqual(autoRuleToggled, true)
        let restoredMetrics = await registry.collectDiagnosticMetrics()
        XCTAssertEqual(restoredMetrics[FlowPlugin.pluginID]?["autoRuleSuggestionsEnabled"], "true")
        XCTAssertEqual(restoredMetrics[FlowPlugin.pluginID]?["onDeviceAIEnabled"], "true")
        XCTAssertEqual(restoredMetrics[FlowPlugin.pluginID]?["defaultStepTimeoutSeconds"], "30")
        let restoredSuggestions = await registry.evaluateContextSuggestions(for: PluginSuggestionContext(surface: .toolbox, assets: twoImages, mistEnabled: false))
        XCTAssertFalse(restoredSuggestions.isEmpty)

        try await registry.deactivate(id: FlowPlugin.pluginID)
    }

    // MARK: 5. ArchiveConvertPlugin (Toolbox) + End-to-End Flow Orchestrator Composition

    @MainActor
    func testArchiveConvertPluginFullEcosystemContractsAndFlowStudioComposition() async throws {
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let taskEngine = TaskEngine()
        let store = ArchiveConvertStore(repository: repo, taskEngine: taskEngine, persistsFavorites: false)
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let pbBroker = MockPluginPasteboardBroker()
        let assetBroker = MockPluginAssetBroker(repository: repo)

        var openedTool: ToolboxToolID?
        let plugin = ArchiveConvertPlugin(
            store: store,
            hostActions: ArchiveConvertPluginHostActions(
                openToolboxHub: { tool in openedTool = tool },
                localize: { $0 }
            )
        )

        let registry = PluginRegistry()
        await registry.setServicesFactory { manifest, _, _ in
            PluginContextServices(
                assets: assetBroker,
                settings: settingsStore.broker(for: manifest.id),
                pasteboard: pbBroker
            )
        }
        try await registry.register(plugin)
        try await registry.activate(id: ArchiveConvertPlugin.pluginID)

        // Fresh activation aligns runtime defaults with schema defaults (e.g. 0.88 balanced quality)
        XCTAssertTrue(store.packExcludeMacJunk)
        XCTAssertEqual(store.ocrLanguagePreset, .zhEn)
        XCTAssertEqual(store.redactStyle, .taggedPlaceholder)
        XCTAssertEqual(store.conversionOptions.compressionQuality, 0.88, accuracy: 0.001)

        // Schema exposes all 4 OCR presets (including Traditional Chinese) as a dropdown
        if case .declarative(let schema) = plugin.settingsDescriptor.presentation {
            let ocrField = try XCTUnwrap(schema.sections.flatMap(\.fields).first(where: { $0.id == "toolboxOCRLanguagePreset" }))
            if case .dropdown(let options, let defaultID) = ocrField.control {
                XCTAssertEqual(options.map(\.id), ToolboxOCRLanguagePreset.allCases.map(\.rawValue))
                XCTAssertEqual(defaultID, ToolboxOCRLanguagePreset.zhEn.rawValue)
            } else {
                XCTFail("Expected toolboxOCRLanguagePreset to use a dropdown control")
            }
        } else {
            XCTFail("Expected declarative schema for ArchiveConvertPlugin")
        }

        // Live Settings Observer syncs directly into ArchiveConvertStore
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxPackExcludeMacJunk", value: .bool(false))
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxOCRLanguagePreset", value: .string(ToolboxOCRLanguagePreset.zhHantEn.rawValue))
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxRedactStyle", value: .string(ToolboxRedactStyle.solidBlocks.rawValue))
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxDefaultImageQuality", value: .string("0.72"))
        XCTAssertFalse(store.packExcludeMacJunk)
        XCTAssertEqual(store.ocrLanguagePreset, .zhHantEn)
        XCTAssertEqual(store.redactStyle, .solidBlocks)
        XCTAssertEqual(store.conversionOptions.compressionQuality, 0.72, accuracy: 0.001)

        // End-to-End WorkflowOrchestrator chaining Toolbox `.pluginStep`s!
        // Input JSON containing an email -> jsonFormat(compact:true, sortedKeys:true) -> textRedact -> sha256Hash -> deliverOutput
        let rawJSON = #"{"z": 1, "email": "alice@example.com"}"#
        let inputAsset = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(rawJSON),
            contentFingerprint: "toolbox-flow-in-1"
        ))
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: taskEngine
        )
        orchestrator.pluginStepExecutor = { pid, stepID, items, params in
            try await registry.executeFlowStep(pluginID: pid, stepID: stepID, inputs: items, parameters: params)
        }
        let wf = orchestrator.createNewWorkflow(name: "JSON Redact & Hash")
        orchestrator.mutateSelectedWorkflow { def in
            def.steps = [
                WorkflowStep(kind: .pluginStep(
                    pluginID: ArchiveConvertPlugin.pluginID,
                    stepID: "toolbox.jsonFormat",
                    title: "JSON",
                    parameters: ["compact": .bool(true), "sortedKeys": .bool(true)]
                )),
                WorkflowStep(kind: .pluginStep(
                    pluginID: ArchiveConvertPlugin.pluginID,
                    stepID: "toolbox.textRedact",
                    title: "Redact",
                    parameters: ["style": .string(ToolboxRedactStyle.taggedPlaceholder.rawValue)]
                )),
                WorkflowStep(kind: .pluginStep(
                    pluginID: ArchiveConvertPlugin.pluginID,
                    stepID: "toolbox.sha256Hash",
                    title: "SHA256",
                    parameters: [:]
                )),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ]
        }
        let flowOutputs = await orchestrator.runWorkflow(id: wf.id, explicitAssetIDs: [inputAsset.id])
        XCTAssertEqual(flowOutputs.count, 1)
        let hashOut = flowOutputs.first?.readableText ?? ""
        XCTAssertEqual(hashOut.count, 64)

        // Direct Flow steps: Base64, Regex, EXIF Scrub
        let b64Enc = try await registry.executeFlowStep(
            pluginID: ArchiveConvertPlugin.pluginID,
            stepID: "toolbox.base64Codec",
            inputs: [PluginFlowItem(kind: .text, data: Data("WeavePivot".utf8), text: "WeavePivot", stem: "s", fileExtension: "txt")],
            parameters: ["mode": .string("encode")]
        )
        XCTAssertEqual(b64Enc.first?.text, "V2VhdmVQaXZvdA==")

        let regexOut = try await registry.executeFlowStep(
            pluginID: ArchiveConvertPlugin.pluginID,
            stepID: "toolbox.regexReplace",
            inputs: [PluginFlowItem(kind: .text, data: Data("v1.2.3".utf8), text: "v1.2.3", stem: "s", fileExtension: "txt")],
            parameters: ["pattern": .string(#"\d+"#), "replacement": .string("X")]
        )
        XCTAssertEqual(regexOut.first?.text, "vX.X.X")

        let samplePNG = Self.makeTestPNGImage()
        let exifOut = try await registry.executeFlowStep(
            pluginID: ArchiveConvertPlugin.pluginID,
            stepID: "toolbox.exifScrub",
            inputs: [PluginFlowItem(kind: .image, data: samplePNG.pngData, stem: "photo", fileExtension: "png")],
            parameters: [:]
        )
        XCTAssertEqual(exifOut.count, 1)
        XCTAssertFalse(exifOut[0].data.isEmpty)

        // Weft AssetTransforms: JSON pretty, Base64, SHA256, EXIF scrub
        let jsonAsset = WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText(#"{"b":1,"a":2}"#), contentFingerprint: "w-json")
        let prettyOut = try await registry.applyAssetTransform(pluginID: ArchiveConvertPlugin.pluginID, transformID: "toolbox.transform.formatJSON", asset: jsonAsset)
        if case .text(let s) = prettyOut {
            XCTAssertTrue(s.contains("\n"))
        } else {
            XCTFail("Expected formatted JSON text")
        }

        let imgAsset = try await assetBroker.saveManagedBlobToDesk(
            data: samplePNG.pngData,
            fileExtension: "png",
            kind: .image,
            plainText: nil,
            alias: "RawShot",
            tags: [],
            triggerReturnFlight: false
        )
        let scrubbedTransform = try await registry.applyAssetTransform(pluginID: ArchiveConvertPlugin.pluginID, transformID: "toolbox.transform.scrubEXIF", asset: imgAsset)
        if case .asset(let created) = scrubbedTransform {
            XCTAssertTrue(created.tags.contains("exif-clean"))
        } else {
            XCTFail("Expected scrubbed image asset")
        }

        // DeskContextExecuting: computeHash copies SHA-256 via PluginPasteboardBroker & opens hash tool
        try await registry.executeDeskContextAction(pluginID: ArchiveConvertPlugin.pluginID, actionID: "toolbox.desk.computeHash", assets: [jsonAsset])
        let writtenHashes = await pbBroker.writtenTexts
        XCTAssertEqual(writtenHashes.last?.count, 64)
        XCTAssertEqual(openedTool, .hashRandom)

        // 20-tool Federated Search (works even under Mist Shield since catalog is static metadata)
        let jwtHits = await registry.searchWorkspace(query: "jwt", mistEnabled: true)
        XCTAssertTrue(jwtHits.contains(where: { $0.id == "toolbox.tool.jwtInspector" }))

        // Desk ContextSuggestion -> Toolbox preloaded handoff (strictly empty under Mist Shield)
        let deskJSONCtx = PluginSuggestionContext(surface: .desk, assets: [], latestClipboardText: #"{"hello":"jade"}"#, mistEnabled: false)
        let deskSuggestions = await registry.evaluateContextSuggestions(for: deskJSONCtx)
        XCTAssertEqual(deskSuggestions.first?.id, "toolbox.suggest.structuredData")
        if let suggestion = deskSuggestions.first {
            try await registry.executeContextSuggestion(suggestion)
            XCTAssertEqual(store.activeTool, .structuredData)
            XCTAssertEqual(openedTool, .structuredData)
        }
        let maskedSuggestions = await registry.evaluateContextSuggestions(
            for: PluginSuggestionContext(surface: .desk, assets: [], latestClipboardText: #"{"hello":"jade"}"#, mistEnabled: true)
        )
        XCTAssertTrue(maskedSuggestions.isEmpty)

        // DeepLink alias routing (Mist-safe) + Redacted Diagnostics
        let router = PluginDeepLinkRouter(registry: registry)
        await router.setMistShieldProvider { true }
        let dlRes = try await router.route(url: URL(string: "weavepivot://plugin/builtin.archiveConvert/open?tool=jwt")!)
        XCTAssertTrue(dlRes.succeeded)
        XCTAssertEqual(store.activeTool, .jwtInspector)
        XCTAssertEqual(openedTool, .jwtInspector)

        let metrics = await registry.collectDiagnosticMetrics()
        XCTAssertEqual(metrics[ArchiveConvertPlugin.pluginID]?["activeTool"], "jwtInspector")
        XCTAssertEqual(metrics[ArchiveConvertPlugin.pluginID]?["packExcludeMacJunk"], "false")

        // Flow step `archive.imageConvert` honors `toolboxDefaultImageQuality` rather than hardcoded 0.85
        let patternPNG = try Self.makeHighDetailTestPNGData()
        let imgInput = PluginFlowItem(kind: .image, data: patternPNG, stem: "grad", fileExtension: "png")
        let compactOut = try await registry.executeFlowStep(
            pluginID: ArchiveConvertPlugin.pluginID,
            stepID: "archive.imageConvert",
            inputs: [imgInput],
            parameters: ["format": .string("jpeg")]
        )
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxDefaultImageQuality", value: .string("0.96"))
        let highOut = try await registry.executeFlowStep(
            pluginID: ArchiveConvertPlugin.pluginID,
            stepID: "archive.imageConvert",
            inputs: [imgInput],
            parameters: ["format": .string("jpeg")]
        )
        XCTAssertLessThan(try XCTUnwrap(compactOut.first?.data.count), try XCTUnwrap(highOut.first?.data.count))

        // Clearing / resetting plugin settings (`nil`) restores every field to schema defaults
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxPackExcludeMacJunk", value: nil)
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxOCRLanguagePreset", value: nil)
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxRedactStyle", value: nil)
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxDefaultImageQuality", value: nil)
        XCTAssertTrue(store.packExcludeMacJunk)
        XCTAssertEqual(store.ocrLanguagePreset, .zhEn)
        XCTAssertEqual(store.redactStyle, .taggedPlaceholder)
        XCTAssertEqual(store.conversionOptions.compressionQuality, 0.88, accuracy: 0.001)

        try await registry.deactivate(id: ArchiveConvertPlugin.pluginID)
    }

    private struct StubPluginOfflineTranslator: OfflineTranslationProviding, Sendable {
        var simulateMissingPack: Bool = false

        func supportedLanguageCodes() async -> [String] { ["en", "zh-Hans", "ja"] }

        func inferLanguagePair(
            for text: String,
            preferredTargetCode: String?,
            systemPreferredLanguages: [String]
        ) -> (sourceCode: String, targetCode: String) {
            LiveOfflineTranslationService().inferLanguagePair(
                for: text,
                preferredTargetCode: preferredTargetCode,
                systemPreferredLanguages: systemPreferredLanguages
            )
        }

        func translateStrictlyOffline(
            _ text: String,
            sourceCode: String?,
            targetCode: String?,
            outputMode: OfflineTranslationOutputMode
        ) async -> OfflineTranslationOutcome {
            if simulateMissingPack {
                return .languagePackNotInstalled(sourceCode: "en", targetCode: "zh-Hans")
            }
            let raw = "译:\(text)"
            return .translated(
                text: OfflineTranslationFormatter.format(source: text, translated: raw, mode: outputMode),
                sourceCode: sourceCode ?? "en",
                targetCode: targetCode ?? "zh-Hans"
            )
        }

        func translateBatchStrictlyOffline(
            _ texts: [String],
            sourceCode: String?,
            targetCode: String?
        ) async -> [OfflineTranslationOutcome] {
            var out: [OfflineTranslationOutcome] = []
            for item in texts {
                out.append(await translateStrictlyOffline(item, sourceCode: sourceCode, targetCode: targetCode, outputMode: .translatedOnly))
            }
            return out
        }
    }

    @MainActor
    func testOfflineTranslationCrossStagePluginIntegrationAndCapabilityGating() async throws {
        // 1. ClipboardPlugin Weft transform (`clipboard.transform.translateOffline`) + missing-pack & Mist Shield guards.
        let clipBlobs = try ManagedBlobStore(mode: .memoryOnly)
        let clipRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: clipBlobs)
        let deskRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: try ManagedBlobStore(mode: .memoryOnly))
        let testBoard = NSPasteboard.withUniqueName()
        defer { testBoard.releaseGlobally() }
        let clipStore = ClipboardStore(
            repository: clipRepo,
            broker: PasteboardBroker(board: testBoard),
            settings: .defaults,
            deskRepository: deskRepo
        )
        let clipPlugin = ClipboardPlugin(store: clipStore, liveMonitoring: false)
        clipPlugin.translationService = StubPluginOfflineTranslator()
        XCTAssertTrue(clipPlugin.manifest.optionalCapabilities.contains(.localTranslation))

        let registry = PluginRegistry()
        try await registry.register(clipPlugin)
        try await registry.activate(id: ClipboardPlugin.pluginID)

        let textAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Hello WeavePivot"),
            plainText: "Hello WeavePivot",
            contentFingerprint: "clip-trans-1",
            byteCount: 16
        )
        let translatedOut = try await registry.applyAssetTransform(
            pluginID: ClipboardPlugin.pluginID,
            transformID: "clipboard.transform.translateOffline",
            asset: textAsset
        )
        XCTAssertEqual(translatedOut, .text("译:Hello WeavePivot"))

        // Missing pack throws typed `OfflineTranslationTransformError`.
        clipPlugin.translationService = StubPluginOfflineTranslator(simulateMissingPack: true)
        do {
            _ = try await registry.applyAssetTransform(
                pluginID: ClipboardPlugin.pluginID,
                transformID: "clipboard.transform.translateOffline",
                asset: textAsset
            )
            XCTFail("Expected languagePackNotInstalled error")
        } catch let err as OfflineTranslationTransformError {
            XCTAssertEqual(err, .languagePackNotInstalled(sourceCode: "en", targetCode: "zh-Hans"))
        }

        // Mist Shield blocks Clipboard transform & saveTextToDesk.
        clipPlugin.translationService = StubPluginOfflineTranslator()
        clipStore.setMistEnabled(true)
        let mistSaved = await clipStore.saveTextToDesk("Secret", title: "Blocked")
        XCTAssertNil(mistSaved)
        clipStore.setMistEnabled(false)
        let savedFromClip = await clipStore.saveTextToDesk("译:Hello WeavePivot", title: "Translated")
        XCTAssertNotNil(savedFromClip)
        XCTAssertEqual(savedFromClip?.customAlias, "Translated")

        // 2. CapturePlugin one-step OCR & Translate (`capture.transform.ocrAndTranslate` & `capture.desk.ocrAndTranslate`).
        let capBlobs = try ManagedBlobStore(mode: .memoryOnly)
        let capRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: capBlobs)
        var capturedPasteboardTexts: [String] = []
        let coordinator = CaptureCoordinator(
            repository: capRepo,
            taskEngine: TaskEngine(),
            textRecognizer: MockOCRService(fixedText: "Celadon capture line"),
            textPasteboardWriter: { capturedPasteboardTexts.append($0) },
            presentsOverlays: false
        )
        coordinator.translationService = StubPluginOfflineTranslator()
        let capPlugin = CapturePlugin(coordinator: coordinator)
        XCTAssertTrue(capPlugin.manifest.optionalCapabilities.contains(.localTranslation))
        try await registry.register(capPlugin)
        try await registry.activate(id: CapturePlugin.pluginID)

        let png = try Self.makeHighDetailTestPNGData()
        let imgBlobID = UUID()
        let imgAsset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: imgBlobID, fileExtension: "png"),
            contentFingerprint: "cap-trans-img",
            byteCount: Int64(png.count)
        )
        _ = try await capRepo.publishManagedAssets([
            SQLiteAssetRepository.ManagedAssetDraft(asset: imgAsset, title: "shot", searchText: "shot", blobData: png)
        ])

        let capTransformOut = try await registry.applyAssetTransform(
            pluginID: CapturePlugin.pluginID,
            transformID: "capture.transform.ocrAndTranslate",
            asset: imgAsset
        )
        XCTAssertEqual(capTransformOut, .text("译:Celadon capture line"))

        let taskID = await coordinator.extractAndTranslateText(from: imgAsset)
        XCTAssertNotNil(taskID)
        if let taskID {
            await coordinator.taskEngine.awaitCompletion(id: taskID)
        }
        XCTAssertEqual(capturedPasteboardTexts.last, "译:Celadon capture line")

        // 3. DeskStore.saveTextToDesk saves managed inline text cleanly.
        let deskStore = DeskStore(repository: deskRepo, taskEngine: TaskEngine())
        let savedDesk = await deskStore.saveTextToDesk("Translated note", title: "离线翻译")
        XCTAssertNotNil(savedDesk)
        XCTAssertEqual(savedDesk?.readableText, "Translated note")

        try await registry.deactivate(id: CapturePlugin.pluginID)
        try await registry.deactivate(id: ClipboardPlugin.pluginID)
    }

    private static func makeHighDetailTestPNGData() throws -> Data {
        let width = 64
        let height = 64
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                pixels[idx] = UInt8((x * 13 + y * 29) & 0xFF)
                pixels[idx + 1] = UInt8(((x ^ y) * 19) & 0xFF)
                pixels[idx + 2] = UInt8((x * 7 + y * 53) & 0xFF)
                pixels[idx + 3] = 255
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ),
              let png = ToolboxImageStudioService.encodeImage(cg, format: .png, quality: 1.0) else {
            throw NSError(domain: "BuiltInPluginUpgradesTests", code: 1)
        }
        return png
    }
}
