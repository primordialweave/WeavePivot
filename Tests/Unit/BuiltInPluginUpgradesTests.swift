import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest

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
        await registry.notifySettingChanged(pluginID: DeskPlugin.pluginID, key: "deskCopyExternalFilesOnImport", value: .bool(true))
        XCTAssertEqual(deskStore.viewMode, .grid)
        XCTAssertTrue(deskStore.copyExternalFilesOnImport)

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
        XCTAssertEqual(metrics[DeskPlugin.pluginID]?["copyExternalOnImport"], "true")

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

        // Live Settings Observer syncs directly into ArchiveConvertStore
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxPackExcludeMacJunk", value: .bool(false))
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxOCRLanguagePreset", value: .string("enOnly"))
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxRedactStyle", value: .string(ToolboxRedactStyle.solidBlocks.rawValue))
        await registry.notifySettingChanged(pluginID: ArchiveConvertPlugin.pluginID, key: "toolboxDefaultImageQuality", value: .string("0.72"))
        XCTAssertFalse(store.packExcludeMacJunk)
        XCTAssertEqual(store.ocrLanguagePreset, .enOnly)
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

        try await registry.deactivate(id: ArchiveConvertPlugin.pluginID)
    }
}
