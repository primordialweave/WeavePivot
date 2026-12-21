import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveCapturePlugin
@testable import WeaveTranslatePlugin

// MARK: - Deterministic Test Doubles (Zero Network / Zero NSPasteboard.general)

private struct MockTranslateOfflineService: OfflineTranslationProviding {
    enum Behavior: Sendable {
        case prefix(String)
        case missingPack(source: String, target: String)
    }

    let behavior: Behavior

    init(behavior: Behavior = .prefix("[译] ")) {
        self.behavior = behavior
    }

    func supportedLanguageCodes() async -> [String] {
        ["zh-Hans", "en", "ja", "ko"]
    }

    func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String) {
        let isASCII = text.unicodeScalars.allSatisfy(\.isASCII)
        let src = isASCII ? "en" : "zh-Hans"
        let dst = preferredTargetCode ?? (isASCII ? "zh-Hans" : "en")
        return (src, dst)
    }

    func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        let inferred = inferLanguagePair(
            for: text,
            preferredTargetCode: targetCode,
            systemPreferredLanguages: ["zh-Hans"]
        )
        let src = sourceCode ?? inferred.sourceCode
        let dst = targetCode ?? inferred.targetCode
        switch behavior {
        case .prefix(let tag):
            let translated = "\(tag)\(text)"
            let formatted = OfflineTranslationFormatter.format(source: text, translated: translated, mode: outputMode)
            return .translated(text: formatted, sourceCode: src, targetCode: dst)
        case .missingPack(let missingSrc, let missingDst):
            return .languagePackNotInstalled(sourceCode: missingSrc, targetCode: missingDst)
        }
    }

    func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        var results: [OfflineTranslationOutcome] = []
        for item in texts {
            results.append(await translateStrictlyOffline(
                item,
                sourceCode: sourceCode,
                targetCode: targetCode,
                outputMode: .translatedOnly
            ))
        }
        return results
    }
}

private actor MockTranslatePasteboardBroker: PluginPasteboardBroker {
    private(set) var writtenTexts: [String] = []

    func readCurrentText() async -> String? { writtenTexts.last }

    func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
        writtenTexts.append(text)
        return true
    }

    func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { true }
}

private actor MockTranslateFeedbackBroker: PluginFeedbackBroker {
    private(set) var toasts: [(message: String, tone: PluginFeedbackTone)] = []
    private(set) var haptics: [PluginHapticCue] = []

    func showToast(message: String, tone: PluginFeedbackTone) async {
        toasts.append((message, tone))
    }

    func announceVoiceOver(_ message: String) async {}

    func performHaptic(_ cue: PluginHapticCue) async {
        haptics.append(cue)
    }

    func triggerReturnFlight(summary: String, assetID: UUID?) async {}
}

private actor MockTranslateAssetBroker: PluginAssetBroker {
    private(set) var savedTexts: [(text: String, alias: String?, tags: [String])] = []

    func query(_ filter: AssetQuery) async throws -> [WeaveAsset] { [] }

    func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset { asset }

    func saveTextToDesk(
        _ text: String,
        alias: String?,
        tags: [String],
        triggerReturnFlight: Bool
    ) async throws -> WeaveAsset {
        savedTexts.append((text, alias, tags))
        return WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(text),
            contentFingerprint: "translate-test:\(UUID().uuidString)",
            customAlias: alias,
            tags: tags
        )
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
        WeaveAsset(
            kind: kind,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: fileExtension),
            plainText: plainText,
            contentFingerprint: "translate-blob:\(UUID().uuidString)",
            customAlias: alias,
            tags: tags
        )
    }

    func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data { Data() }

    func remove(ids: Set<UUID>) async throws {}
}

private actor TranslateEventCounter {
    private(set) var openedCompartmentCount = 0
    private(set) var openedLanguageSettingsCount = 0
    private(set) var deskMutatedCount = 0
    private(set) var pinnedItems: [(title: String, body: String)] = []
    private(set) var islandSummaries: [String] = []

    func recordOpenCompartment() { openedCompartmentCount += 1 }
    func recordOpenLanguageSettings() { openedLanguageSettingsCount += 1 }
    func recordDeskMutated() { deskMutatedCount += 1 }
    func recordPin(title: String, body: String) { pinnedItems.append((title, body)) }
    func recordIslandSummary(_ summary: String) { islandSummaries.append(summary) }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Bool

    init(_ initial: Bool) { self.storage = initial }

    var value: Bool {
        get { lock.withLock { storage } }
        set { lock.withLock { storage = newValue } }
    }
}

// MARK: - WeaveTranslatePlugin Unit & Integration Tests (`P2`)

final class TranslatePluginTests: XCTestCase {
    private func makeTestContext(
        pasteboard: MockTranslatePasteboardBroker = MockTranslatePasteboardBroker(),
        assets: MockTranslateAssetBroker = MockTranslateAssetBroker(),
        feedback: MockTranslateFeedbackBroker = MockTranslateFeedbackBroker()
    ) -> PluginContext {
        let services = PluginContextServices(
            assets: assets,
            pasteboard: pasteboard,
            feedback: feedback
        )
        return PluginContext(
            pluginID: WeaveTranslatePlugin.pluginID,
            grantedCapabilities: [.localTranslation],
            optionalGrantedCapabilities: [.pasteboardObserve, .pasteboardWrite, .assetStoreReadWrite, .overlayPinWindow],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: services
        )
    }

    private func makeTempPNGFile(width: Int = 40, height: Int = 20) throws -> URL {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "TranslatePluginTests", code: 1)
        }
        ctx.setFillColor(CGColor(red: 0.1, green: 0.3, blue: 0.25, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = ctx.makeImage() else {
            throw NSError(domain: "TranslatePluginTests", code: 2)
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-translate-\(UUID().uuidString).png")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "TranslatePluginTests", code: 3)
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    func testManifestCapabilitiesSettingsAndDiagnostics() async throws {
        let plugin = WeaveTranslatePlugin(translationService: MockTranslateOfflineService())
        XCTAssertEqual(plugin.manifest.id, BuiltInPluginID.translate)
        XCTAssertEqual(plugin.manifest.requiredCapabilities, [.localTranslation])
        XCTAssertTrue(plugin.manifest.optionalCapabilities.contains(.networkOutbound))
        XCTAssertEqual(plugin.manifest.networkPolicy?.allowLocalhost, true)
        XCTAssertEqual(plugin.manifest.networkPolicy?.allowUserCustomEndpoints, true)
        XCTAssertEqual(plugin.manifest.networkPolicy?.domains.count, 8)
        XCTAssertTrue(plugin.manifest.canDisable)
        XCTAssertEqual(plugin.manifest.validate(), [])
        XCTAssertEqual(plugin.islandWidgets.map(\.id), [WeaveTranslatePlugin.widgetID])
        XCTAssertEqual(plugin.shortcutDescriptors.count, 2)
        XCTAssertEqual(plugin.quickCommands.count, 4)
        XCTAssertEqual(plugin.supportedDeepLinkActions, ["open", "clipboard", "text"])
        XCTAssertEqual(plugin.mistSafeDeepLinkActions, ["open"])
        XCTAssertEqual(plugin.settingsDescriptor.presentation, .builtInCustom)

        try await plugin.activate(context: makeTestContext())
        await plugin.handleSettingChanged(key: WeaveTranslatePlugin.SettingKey.defaultTargetLanguage, value: .string("ja"))
        await plugin.handleSettingChanged(key: WeaveTranslatePlugin.SettingKey.defaultOutputMode, value: .string("bilingual"))
        await plugin.handleSettingChanged(key: WeaveTranslatePlugin.SettingKey.autoCopyOnTranslate, value: .bool(false))
        await plugin.syncEngineConfiguration(TranslationEngineConfiguration(primaryEngine: .microsoft))

        let metrics = await plugin.diagnosticMetrics()
        XCTAssertEqual(metrics["targetLanguage"], "ja")
        XCTAssertEqual(metrics["outputMode"], "bilingual")
        XCTAssertEqual(metrics["autoCopy"], "false")
        XCTAssertEqual(metrics["activeEngine"], TranslationEngineID.microsoft.rawValue)
        XCTAssertEqual(metrics["translatedCount"], "0")
        await plugin.deactivate()
    }

    func testIslandDeclarativeWidgetsActionsSwapBilingualAndMistShield() async throws {
        let mist = LockedFlag(false)
        let counter = TranslateEventCounter()
        let pasteboard = MockTranslatePasteboardBroker()
        let assets = MockTranslateAssetBroker()
        let feedback = MockTranslateFeedbackBroker()

        let plugin = WeaveTranslatePlugin(
            hostActions: TranslatePluginHostActions(
                isMistEnabled: { mist.value },
                localize: { $0 },
                readClipboardText: { "Hello Island" },
                pinTextToScreen: { title, body in
                    await counter.recordPin(title: title, body: body)
                    return true
                },
                onDeskAssetsMutated: { await counter.recordDeskMutated() }
            ),
            translationService: MockTranslateOfflineService(behavior: .prefix("[译] "))
        )
        try await plugin.activate(context: makeTestContext(pasteboard: pasteboard, assets: assets, feedback: feedback))

        // Preview and live footprint snapshots across golden trio + compartment
        let preview = await plugin.renderIslandWidget(
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .small1x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        XCTAssertEqual(preview.iconName, "translateText")
        XCTAssertFalse(preview.nodes.isEmpty)

        for size in [IslandWidgetSize.small1x1, .wide2x1, .canvas2x2] {
            let snap = await plugin.renderIslandWidget(
                widgetID: WeaveTranslatePlugin.widgetID,
                size: size,
                isCompartment: false,
                fieldValues: [:]
            )
            XCTAssertFalse(snap.nodes.isEmpty)
        }

        // Submit inline draft text -> translates offline and auto-copies
        let afterSubmit = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.submitDraft,
                fieldValues: ["draft": .string("Liquid Jade")]
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertNotNil(afterSubmit)
        var state = await plugin.currentStateSnapshot()
        XCTAssertEqual(state.translatedText, "[译] Liquid Jade")
        XCTAssertEqual(state.translatedCount, 1)
        let writtenAfterSubmit = await pasteboard.writtenTexts
        XCTAssertEqual(writtenAfterSubmit.last, "[译] Liquid Jade")

        // Toggle bilingual mode -> formatted output contains both source and translation
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.toggleBilingual
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        state = await plugin.currentStateSnapshot()
        XCTAssertEqual(state.outputMode, .bilingual)
        XCTAssertEqual(state.formattedOutput, "Liquid Jade\n\n[译] Liquid Jade")

        // Save to Desk & Pin to Screen
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.saveToDesk
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.pinToScreen
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let savedAssets = await assets.savedTexts
        XCTAssertEqual(savedAssets.count, 1)
        XCTAssertEqual(savedAssets.first?.tags, ["translation"])
        let mutatedCount = await counter.deskMutatedCount
        XCTAssertEqual(mutatedCount, 1)
        let pinned = await counter.pinnedItems
        XCTAssertEqual(pinned.count, 1)
        XCTAssertEqual(pinned.first?.body, "Liquid Jade\n\n[译] Liquid Jade")

        // Swap languages -> re-translates back to previous source language
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.swapLanguages
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        state = await plugin.currentStateSnapshot()
        XCTAssertEqual(state.resolvedTargetCode, "en")
        XCTAssertEqual(state.translatedCount, 2)

        // Mist Shield redaction: hides all content and blocks further actions
        mist.value = true
        let mistSnap = await plugin.renderIslandWidget(
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        XCTAssertEqual(mistSnap.iconName, "mistVeil")
        XCTAssertEqual(mistSnap.subtitle, MistShieldMask.fixedPlaceholder)
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.translateClipboard
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        state = await plugin.currentStateSnapshot()
        XCTAssertEqual(state.translatedCount, 2, "Actions must not execute under Mist Shield")

        // Clear restores clean state once Mist Shield is off
        mist.value = false
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.clear
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        state = await plugin.currentStateSnapshot()
        XCTAssertFalse(state.hasTranslation)
        XCTAssertTrue(state.draftText.isEmpty)
    }

    func testMissingLanguagePackStateAndSettingsRedirect() async throws {
        let counter = TranslateEventCounter()
        let plugin = WeaveTranslatePlugin(
            hostActions: TranslatePluginHostActions(
                localize: { $0 },
                openLanguagePackSettings: { await counter.recordOpenLanguageSettings() }
            ),
            translationService: MockTranslateOfflineService(behavior: .missingPack(source: "en", target: "ja"))
        )
        try await plugin.activate(context: makeTestContext())

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.translateInput,
                fieldValues: ["draft": .string("Good morning")]
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let state = await plugin.currentStateSnapshot()
        XCTAssertTrue(state.isMissingLanguagePack)
        XCTAssertEqual(state.missingPackSourceCode, "en")
        XCTAssertEqual(state.missingPackTargetCode, "ja")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.openLanguageSettings
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let openCount = await counter.openedLanguageSettingsCount
        XCTAssertEqual(openCount, 1)
    }

    func testIslandDropHandlesTextAndImageFilesNonDestructively() async throws {
        let mist = LockedFlag(false)
        let pasteboard = MockTranslatePasteboardBroker()
        let plugin = WeaveTranslatePlugin(
            hostActions: TranslatePluginHostActions(
                isMistEnabled: { mist.value },
                localize: { $0 }
            ),
            translationService: MockTranslateOfflineService(behavior: .prefix("[T] ")),
            imageBlockDetector: { _ in
                [
                    ImageOCRTextBlock(
                        text: "Celadon Window",
                        normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.2)
                    )
                ]
            }
        )
        try await plugin.activate(context: makeTestContext(pasteboard: pasteboard))

        // 1. UTF-8 text file drop (non-destructive)
        let textURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-translate-drop-\(UUID().uuidString).txt")
        let originalContent = "Hello Dropped Note"
        try originalContent.write(to: textURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: textURL) }

        let textSummary = try await plugin.handleIslandDrop(
            urls: [textURL],
            typeIdentifiers: [UTType.plainText.identifier]
        )
        XCTAssertEqual(textSummary, "[T] Hello Dropped Note")
        XCTAssertEqual(try String(contentsOf: textURL, encoding: .utf8), originalContent)

        // 2. Image file drop (OCR + offline translate, non-destructive)
        let imageURL = try makeTempPNGFile()
        defer { try? FileManager.default.removeItem(at: imageURL) }
        let originalBytes = try Data(contentsOf: imageURL)

        let imageSummary = try await plugin.handleIslandDrop(
            urls: [imageURL],
            typeIdentifiers: [UTType.png.identifier]
        )
        XCTAssertEqual(imageSummary, "[T] Celadon Window")
        XCTAssertEqual(try Data(contentsOf: imageURL), originalBytes)
        let state = await plugin.currentStateSnapshot()
        XCTAssertEqual(state.lastOrigin, "drop-image")
        XCTAssertEqual(state.translatedText, "[T] Celadon Window")

        // 3. Mist Shield blocks drop processing
        mist.value = true
        let mistSummary = try await plugin.handleIslandDrop(
            urls: [textURL],
            typeIdentifiers: [UTType.plainText.identifier]
        )
        XCTAssertEqual(mistSummary, MistShieldMask.fixedPlaceholder)
    }

    func testQuickCommandsShortcutsAndDeepLinkRouterIntegration() async throws {
        let mist = LockedFlag(false)
        let counter = TranslateEventCounter()
        let plugin = WeaveTranslatePlugin(
            hostActions: TranslatePluginHostActions(
                isMistEnabled: { mist.value },
                localize: { $0 },
                readClipboardText: { "Quick Clipboard" },
                openCompartment: { await counter.recordOpenCompartment() },
                showIslandSummary: { summary in await counter.recordIslandSummary(summary) }
            ),
            translationService: MockTranslateOfflineService(behavior: .prefix("[DL] "))
        )

        let registry = PluginRegistry()
        try await registry.register(plugin)
        try await registry.activate(id: WeaveTranslatePlugin.pluginID)
        let router = PluginDeepLinkRouter(
            registry: registry,
            mistShieldProvider: { mist.value }
        )

        // Shortcut & quick command execution
        try await registry.executeShortcut(actionID: WeaveTranslatePlugin.ActionID.openCompartment)
        let openedCount = await counter.openedCompartmentCount
        XCTAssertEqual(openedCount, 1)

        try await registry.executeQuickCommand(
            pluginID: WeaveTranslatePlugin.pluginID,
            commandID: WeaveTranslatePlugin.ActionID.translateClipboard
        )
        let summaries = await counter.islandSummaries
        XCTAssertEqual(summaries.last, "[DL] Quick Clipboard")

        // Deep link: text translation
        let textURL = try XCTUnwrap(URL(string: "weavepivot://plugin/builtin.translate/text?q=Hello&to=zh-Hans"))
        let textResponse = try await router.route(url: textURL)
        XCTAssertTrue(textResponse.succeeded)
        XCTAssertEqual(textResponse.message, "[DL] Hello")

        // Deep link under Mist Shield: `open` stays allowed, `clipboard` & `text` are blocked
        mist.value = true
        let openURL = try XCTUnwrap(URL(string: "weavepivot://plugin/builtin.translate/open"))
        let openResponse = try await router.route(url: openURL)
        XCTAssertTrue(openResponse.succeeded)

        let clipURL = try XCTUnwrap(URL(string: "weavepivot://plugin/builtin.translate/clipboard"))
        do {
            _ = try await router.route(url: clipURL)
            XCTFail("Expected Mist Shield to block clipboard deep link")
        } catch PluginDeepLinkError.blockedByMistShield {
            // Expected privacy barrier
        }
    }

    @MainActor
    func testAppIntentsAndApplicationControllerIntegration() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(pasteboard: board)
        )
        controller.launch()
        defer {
            WeaveAppIntentsBridge.translationServiceOverride = nil
            controller.cleanUp()
        }

        for _ in 0..<100 {
            await controller.refreshPluginRegistryState()
            if controller.pluginSnapshots.contains(where: { $0.id == BuiltInPluginID.translate && $0.state.isActive }) {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(controller.isPluginEnabled(BuiltInPluginID.translate))
        XCTAssertTrue(controller.pluginSnapshots.contains(where: { $0.id == BuiltInPluginID.translate && $0.state.isActive }))

        WeaveAppIntentsBridge.translationServiceOverride = MockTranslateOfflineService(behavior: .prefix("[INTENT] "))

        // 1. TranslateTextOfflineIntent succeeds normally (including bilingual output)
        let textResult = try await TranslateTextOfflineIntent(
            text: "Weave Pivot",
            targetLanguage: "zh-Hans",
            bilingual: true
        ).perform()
        XCTAssertEqual(textResult.value, "Weave Pivot\n\n[INTENT] Weave Pivot")

        // 2. TranslateClipboardOfflineIntent translates non-sensitive clipboard snippet and writes back
        _ = await controller.clipboardStore.createSnippet(text: "Hello Shortcut", pinned: false)
        let clipResult = try await TranslateClipboardOfflineIntent(
            targetLanguage: "zh-Hans",
            bilingual: false
        ).perform()
        XCTAssertEqual(clipResult.value, "[INTENT] Hello Shortcut")
        XCTAssertEqual(board.string(forType: .string), "[INTENT] Hello Shortcut")

        // 3. Mist Shield blocks both intents cleanly
        controller.setMistEnabled(true)
        let blockedText = try await TranslateTextOfflineIntent(text: "Secret").perform()
        XCTAssertEqual(blockedText.value, "")
        let blockedClip = try await TranslateClipboardOfflineIntent().perform()
        XCTAssertEqual(blockedClip.value, "")
        controller.setMistEnabled(false)

        // 4. Disabling builtin.translate gates both intents cleanly
        await controller.setPluginEnabled(false, pluginID: BuiltInPluginID.translate)
        let disabledText = try await TranslateTextOfflineIntent(text: "Disabled").perform()
        XCTAssertEqual(disabledText.value, "")
        await controller.setPluginEnabled(true, pluginID: BuiltInPluginID.translate)

        // 5. Updating Translate engine configuration propagates to shared router and plugin state
        var nextConfig = controller.translateEngineConfiguration
        nextConfig.primaryEngine = .microsoft
        nextConfig.microsoftChannel = .azureOfficial
        nextConfig.microsoftRegion = "eastasia"
        controller.updateTranslateEngineConfiguration(nextConfig)
        XCTAssertEqual(controller.translationRouter.configuration.primaryEngine, .microsoft)
        XCTAssertEqual(controller.translationRouter.configuration.microsoftRegion, "eastasia")
        XCTAssertEqual(controller.translateEngineConfiguration.primaryEngine, .microsoft)

        // 6. General Island file drop STILL collects to Weave Desk (zero hijack when Translate compartment is closed)
        let dropFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-desk-drop-\(UUID().uuidString).txt")
        try "Desk Collection Intact".write(to: dropFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: dropFile) }

        controller.handleIslandCollectedFiles([dropFile])
        var collectedToDesk = false
        for _ in 0..<50 {
            if controller.deskStore.items.contains(where: { $0.defaultDisplayTitle.contains(dropFile.lastPathComponent) }) {
                collectedToDesk = true
                break
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertTrue(collectedToDesk, "General Island drops must still go to Weave Desk when Translate compartment is closed")
    }

    @MainActor
    func testTranslateShortcutOpensUnpinnedIslandCompartmentAndDirectEngineSelection() async throws {
        // 1. Opening Translate compartment via global shortcut must work even when `widgetPlacements` is empty
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }

        let controller = ApplicationController(
            automated: true,
            storageConfiguration: ApplicationStorageConfiguration(pasteboard: board)
        )
        controller.launch()
        defer { controller.cleanUp() }

        for _ in 0..<100 {
            await controller.refreshPluginRegistryState()
            if controller.islandHost.registeredIslandWidgets.contains(where: { $0.id == WeaveTranslatePlugin.widgetID }) {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(controller.islandHost.activePluginCompartmentDescriptors.isEmpty)
        XCTAssertEqual(controller.islandHost.context.state, .dormant)

        // Simulate global shortcut (`⌃⇧⌘T` -> `builtin.translate.openCompartment` -> `selectPluginCompartment`)
        controller.islandHost.selectPluginCompartment(WeaveTranslatePlugin.widgetID)
        XCTAssertEqual(controller.islandHost.context.state, .expanded)
        XCTAssertEqual(controller.islandHost.context.activePluginCompartmentID, WeaveTranslatePlugin.widgetID)
        XCTAssertTrue(
            controller.islandHost.displayedPluginCompartmentDescriptors.contains(where: { $0.id == WeaveTranslatePlugin.widgetID }),
            "Shortcut-opened Translate compartment must appear transiently in the Island top tab bar"
        )
        // Swiping back from the transient compartment cleanly returns to built-in compartments
        controller.islandHost.stepCompartment(delta: -1)
        XCTAssertNil(controller.islandHost.context.activePluginCompartmentID)
        XCTAssertFalse(
            controller.islandHost.displayedPluginCompartmentDescriptors.contains(where: { $0.id == WeaveTranslatePlugin.widgetID })
        )

        // 2. Island Translate compartment exposes direct 1-click engine buttons for all 5 engines
        let engineBox = EngineSyncBox()
        let recorder = EngineRecordingTranslationService()
        let plugin = WeaveTranslatePlugin(
            hostActions: TranslatePluginHostActions(
                isMistEnabled: { false },
                localize: { $0 },
                readClipboardText: { "Hello Multi Engine" },
                pinTextToScreen: { _, _ in true },
                openCompartment: {},
                openLanguagePackSettings: {},
                onStateChanged: {},
                onDeskAssetsMutated: {},
                showIslandSummary: { _ in },
                onEngineConfigurationChanged: { config in
                    await engineBox.record(config.primaryEngine)
                }
            ),
            translationService: recorder
        )
        let snap = await plugin.renderIslandWidget(
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        let encoded = String(data: try JSONEncoder().encode(snap), encoding: .utf8) ?? ""
        for engine in TranslationEngineID.allCases {
            XCTAssertTrue(
                encoded.contains(WeaveTranslatePlugin.ActionID.selectEngine(engine)),
                "Island Translate compartment must render direct selector button for \(engine.rawValue)"
            )
        }

        // First translate, then switch directly to OpenAI-Compatible and verify router sync + re-translation
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.translateInput,
                fieldValues: ["draft": .string("Hello")]
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveTranslatePlugin.pluginID,
                surfaceID: WeaveTranslatePlugin.widgetID,
                actionID: WeaveTranslatePlugin.ActionID.selectEngine(.openAICompatible),
                fieldValues: [:]
            ),
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let syncedEngine = await engineBox.latest()
        XCTAssertEqual(syncedEngine, .openAICompatible)
        let state = await plugin.currentStateSnapshot()
        XCTAssertEqual(state.activeEngineID, .openAICompatible)

        // 3. Shared ImageBlockTranslationEngine forwards explicit `engineOverride`
        let ocrBlocks = [ImageOCRTextBlock(text: "Design System", normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.1))]
        let imgOutcome = await ImageBlockTranslationEngine.translateBlocks(
            ocrBlocks,
            sourceCode: "en",
            targetCode: "zh-Hans",
            engineOverride: .google,
            service: recorder
        )
        if case .translated(let blocks, _, _) = imgOutcome {
            XCTAssertEqual(blocks.first?.translatedText, "[google] Design System")
        } else {
            XCTFail("Expected translated image blocks with google override, got \(imgOutcome)")
        }

        // 4. JadePinOverlayManager switches translation engine directly on pinned text windows
        let pinManager = JadePinOverlayManager(localize: { $0 })
        pinManager.translationService = recorder
        let assetID = UUID()
        pinManager.pin(
            assetID: assetID,
            payload: .text(title: "Note", body: "Hello Pin", onCopy: { _ in }),
            presentWindow: false
        )
        defer { pinManager.dismissAll() }
        pinManager.selectTranslationEngine(.microsoft, for: assetID)
        for _ in 0..<40 {
            if pinManager.activeDisplayedText(for: assetID) == "[microsoft] Hello Pin" {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(pinManager.activeDisplayedText(for: assetID), "[microsoft] Hello Pin")
    }

    // MARK: - Pre-Release P1 Regression Guards (Offline Contract, Fallback Cache Isolation, Template Encoding, Partial Image OCR)

    func testStrictlyOfflineTranslationNeverUsesOnlineProviderEvenWhenSelected() async {
        let onlineProbe = CountingNetworkBroker(mode: .alwaysSucceedGoogle("ONLINE-RESULT"))
        let config = TranslationEngineConfiguration(
            primaryEngine: .google,
            fallbackToAppleOffline: true,
            googleChannel: .keylessWeb
        )
        let router = TranslationRouter(
            configuration: config,
            appleService: MockTranslateOfflineService(behavior: .prefix("[local] ")),
            networkProvider: { onlineProbe }
        )

        let single = await router.translateStrictlyOffline("Hello", sourceCode: "en", targetCode: "zh-Hans", outputMode: .translatedOnly)
        if case .translated(let text, _, _) = single {
            XCTAssertEqual(text, "[local] Hello")
        } else {
            XCTFail("Expected strictly offline result, got \(single)")
        }

        let batch = await router.translateBatchStrictlyOffline(["One", "Two"], sourceCode: "en", targetCode: "zh-Hans")
        XCTAssertEqual(batch.count, 2)
        let callCount = await onlineProbe.requestCount()
        XCTAssertEqual(callCount, 0, "translateStrictlyOffline / translateBatchStrictlyOffline must never invoke online providers")
    }

    func testOnlineFallbackToAppleOfflineDoesNotPoisonOnlineCacheNamespace() async {
        let broker = CountingNetworkBroker(mode: .failOnceThenSucceedGoogle("CLOUD-RECOVERED"))
        let config = TranslationEngineConfiguration(
            primaryEngine: .google,
            fallbackToAppleOffline: true,
            googleChannel: .keylessWeb
        )
        let router = TranslationRouter(
            configuration: config,
            appleService: MockTranslateOfflineService(behavior: .prefix("[apple-fallback] ")),
            networkProvider: { broker }
        )

        // First call: Google fails -> falls back to Apple offline
        let first = await router.translateWithEngine(
            "Hello world",
            sourceCode: "en",
            targetCode: "zh-Hans",
            outputMode: .translatedOnly,
            engineOverride: .google
        )
        if case .translated(let text, _, _) = first {
            XCTAssertEqual(text, "[apple-fallback] Hello world")
        } else {
            XCTFail("Expected Apple fallback on transient online failure, got \(first)")
        }

        // Second call: network recovered -> must hit Google again and NOT serve poisoned Apple fallback from Google cache
        let second = await router.translateWithEngine(
            "Hello world",
            sourceCode: "en",
            targetCode: "zh-Hans",
            outputMode: .translatedOnly,
            engineOverride: .google
        )
        if case .translated(let text, _, _) = second {
            XCTAssertEqual(text, "CLOUD-RECOVERED")
        } else {
            XCTFail("Expected recovered online translation, got \(second)")
        }
        let callCount = await broker.requestCount()
        XCTAssertEqual(callCount, 2, "Recovered online engine should be queried instead of serving cached fallback")
    }

    func testCustomHTTPTemplateHelperURLEncodesSeparatorsAndRendersSinglePass() {
        let encoded = TranslationTemplateHelper.urlQueryValueEncoded("a&b=c+d#e%f")
        XCTAssertFalse(encoded.contains("&"))
        XCTAssertFalse(encoded.contains("="))
        XCTAssertFalse(encoded.contains("+"))
        XCTAssertFalse(encoded.contains("#"))
        XCTAssertEqual(encoded, "a%26b%3Dc%2Bd%23e%25f")

        // Single-pass rendering must not expand a `{{target}}` token that appeared inside user text.
        let rendered = TranslationTemplateHelper.renderTemplate(
            "https://example.test/t?q={{text}}&to={{target}}",
            replacements: [
                "{{text}}": "literal-{{target}}",
                "{{target}}": "zh-Hans",
            ]
        )
        XCTAssertEqual(rendered, "https://example.test/t?q=literal-{{target}}&to=zh-Hans")
    }

    func testImageBlockTranslationContinuesWhenFirstBlockFails() async {
        let service = FirstBlockFailingTranslationService()
        let ocrBlocks = [
            ImageOCRTextBlock(text: "BAD", normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.1)),
            ImageOCRTextBlock(text: "GOOD", normalizedRect: CGRect(x: 0.1, y: 0.3, width: 0.3, height: 0.1)),
        ]
        let outcome = await ImageBlockTranslationEngine.translateBlocks(
            ocrBlocks,
            sourceCode: "en",
            targetCode: "zh-Hans",
            engineOverride: nil,
            service: service
        )
        if case .translated(let translated, _, _) = outcome {
            XCTAssertEqual(translated.count, 1)
            XCTAssertEqual(translated.first?.translatedText, "[ok] GOOD")
        } else {
            XCTFail("Expected partial success when block 0 fails and block 1 succeeds, got \(outcome)")
        }
    }
}

private actor CountingNetworkBroker: PluginNetworkBroker {
    enum Mode: Sendable {
        case alwaysSucceedGoogle(String)
        case failOnceThenSucceedGoogle(String)
    }

    private let mode: Mode
    private var count: Int = 0

    init(mode: Mode) {
        self.mode = mode
    }

    func requestCount() -> Int { count }

    func isNetworkEnabled() async -> Bool { true }

    func approvedHosts() async -> Set<String> { ["translate.googleapis.com"] }

    func send(_ request: PluginHTTPRequest) async throws -> PluginHTTPResponse {
        let host = request.url.host ?? "translate.googleapis.com"
        count += 1
        switch mode {
        case .alwaysSucceedGoogle(let translated):
            let json = "[[[\"\(translated)\",\"src\",null,null,1]],null,\"en\"]"
            return PluginHTTPResponse(statusCode: 200, headers: [:], body: Data(json.utf8), finalHost: host)
        case .failOnceThenSucceedGoogle(let translated):
            if count == 1 {
                return PluginHTTPResponse(statusCode: 503, headers: [:], body: Data(), finalHost: host)
            }
            let json = "[[[\"\(translated)\",\"src\",null,null,1]],null,\"en\"]"
            return PluginHTTPResponse(statusCode: 200, headers: [:], body: Data(json.utf8), finalHost: host)
        }
    }
}

private struct FirstBlockFailingTranslationService: OfflineTranslationProviding {
    func supportedLanguageCodes() async -> [String] { ["en", "zh-Hans"] }

    func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String) {
        ("en", preferredTargetCode ?? "zh-Hans")
    }

    func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        _ = outputMode
        if text == "BAD" {
            return .failed("block-0 failed")
        }
        return .translated(text: "[ok] \(text)", sourceCode: sourceCode ?? "en", targetCode: targetCode ?? "zh-Hans")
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

private actor EngineSyncBox {
    private var lastEngine: TranslationEngineID?

    func record(_ engine: TranslationEngineID) {
        lastEngine = engine
    }

    func latest() -> TranslationEngineID? {
        lastEngine
    }
}

private struct EngineRecordingTranslationService: OfflineTranslationProviding {
    func supportedLanguageCodes() async -> [String] { ["zh-Hans", "en"] }

    func inferLanguagePair(
        for text: String,
        preferredTargetCode: String?,
        systemPreferredLanguages: [String]
    ) -> (sourceCode: String, targetCode: String) {
        ("en", preferredTargetCode ?? "zh-Hans")
    }

    func translateStrictlyOffline(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode
    ) async -> OfflineTranslationOutcome {
        await translateWithEngine(
            text,
            sourceCode: sourceCode,
            targetCode: targetCode,
            outputMode: outputMode,
            engineOverride: nil
        )
    }

    func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        await translateBatchWithEngine(
            texts,
            sourceCode: sourceCode,
            targetCode: targetCode,
            engineOverride: nil
        )
    }

    func translateWithEngine(
        _ text: String,
        sourceCode: String?,
        targetCode: String?,
        outputMode: OfflineTranslationOutputMode,
        engineOverride: TranslationEngineID?
    ) async -> OfflineTranslationOutcome {
        let tag = engineOverride?.rawValue ?? "default"
        let translated = "[\(tag)] \(text)"
        let formatted = OfflineTranslationFormatter.format(source: text, translated: translated, mode: outputMode)
        return .translated(text: formatted, sourceCode: sourceCode ?? "en", targetCode: targetCode ?? "zh-Hans")
    }

    func translateBatchWithEngine(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?,
        engineOverride: TranslationEngineID?
    ) async -> [OfflineTranslationOutcome] {
        var out: [OfflineTranslationOutcome] = []
        for item in texts {
            out.append(await translateWithEngine(
                item,
                sourceCode: sourceCode,
                targetCode: targetCode,
                outputMode: .translatedOnly,
                engineOverride: engineOverride
            ))
        }
        return out
    }
}
