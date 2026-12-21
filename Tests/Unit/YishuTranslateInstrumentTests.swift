import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeavePluginKit
@testable import WeaveServices
@testable import WeaveTranslatePlugin

// MARK: - Deterministic Offline Stubs (Zero Network / Zero NSPasteboard.general)

private struct YishuStubTranslationService: OfflineTranslationProviding {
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
        let translated = "温润青玉，流转于指尖。"
        let formatted = OfflineTranslationFormatter.format(
            source: text,
            translated: translated,
            mode: outputMode
        )
        return .translated(
            text: formatted,
            sourceCode: sourceCode ?? inferred.sourceCode,
            targetCode: targetCode ?? inferred.targetCode
        )
    }

    func translateBatchStrictlyOffline(
        _ texts: [String],
        sourceCode: String?,
        targetCode: String?
    ) async -> [OfflineTranslationOutcome] {
        texts.map { .translated(text: "译：\($0)", sourceCode: sourceCode ?? "en", targetCode: targetCode ?? "zh-Hans") }
    }
}

private actor YishuStubPasteboardBroker: PluginPasteboardBroker {
    var stored: String? = "Celadon jade flows quietly across your workspace."
    func readCurrentText() async -> String? { stored }
    func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
        stored = text
        return true
    }
    func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { true }
}

private actor YishuStubFeedbackBroker: PluginFeedbackBroker {
    func showToast(message: String, tone: PluginFeedbackTone) async {}
    func announceVoiceOver(_ message: String) async {}
    func performHaptic(_ cue: PluginHapticCue) async {}
    func triggerReturnFlight(summary: String, assetID: UUID?) async {}
}

private actor YishuStubAssetBroker: PluginAssetBroker {
    func query(_ filter: AssetQuery) async throws -> [WeaveAsset] { [] }
    func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset { asset }
    func saveTextToDesk(
        _ text: String,
        alias: String?,
        tags: [String],
        triggerReturnFlight: Bool
    ) async throws -> WeaveAsset {
        WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText(text),
            contentFingerprint: "yishu-stub:\(UUID().uuidString)",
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
            contentFingerprint: "yishu-blob:\(UUID().uuidString)",
            customAlias: alias,
            tags: tags
        )
    }
    func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data { Data() }
    func remove(ids: Set<UUID>) async throws {}
}

final class YishuTranslateInstrumentTests: XCTestCase {

    private func makeTestContext() -> PluginContext {
        let services = PluginContextServices(
            assets: YishuStubAssetBroker(),
            pasteboard: YishuStubPasteboardBroker(),
            feedback: YishuStubFeedbackBroker()
        )
        return PluginContext(
            pluginID: WeaveTranslatePlugin.pluginID,
            grantedCapabilities: [.localTranslation],
            optionalGrantedCapabilities: [.pasteboardObserve, .pasteboardWrite, .assetStoreReadWrite, .overlayPinWindow],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: services
        )
    }

    @MainActor
    func testYishuSupportsFourSizesControlCenterMistShutterAndCodable() async throws {
        let plugin = WeaveTranslatePlugin(
            hostActions: TranslatePluginHostActions(
                isMistEnabled: { false },
                localize: { $0 }
            ),
            translationService: YishuStubTranslationService()
        )
        try await plugin.activate(context: makeTestContext())

        // 1. All 4 Island Bento footprints must be supported (including newly opened 1×2 Vertical Rosetta Slip)
        let widget = try XCTUnwrap(plugin.islandWidgets.first)
        XCTAssertEqual(
            widget.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            "Yishu must support all 4 Island Bento footprints"
        )
        XCTAssertEqual(widget.placement, .both)
        XCTAssertEqual(widget.preferredCompartmentWidth, 576)

        // 2. Render all 4 sizes + compartment and verify `.translateDeck` with all 5 engines
        for size in IslandWidgetSize.allCases {
            let snap = await plugin.renderIslandWidget(
                widgetID: WeaveTranslatePlugin.widgetID,
                size: size,
                mode: .live,
                isCompartment: false,
                fieldValues: [:]
            )
            guard case .translateDeck(_, let model) = snap.nodes.first else {
                return XCTFail("Expected .translateDeck for \(size.rawValue)")
            }
            XCTAssertEqual(model.engineOptions.count, TranslationEngineID.allCases.count)
        }

        // 3. Control Center descriptors & states (`translateQuick` 1×1/2×1 + `translateCard` 2×2/4×2)
        let ccDescriptors = plugin.controlCenterControls
        let ccIDs = Set(ccDescriptors.map(\.id))
        XCTAssertTrue(ccIDs.contains(ControlCenterBuiltInID.translateQuick))
        XCTAssertTrue(ccIDs.contains(ControlCenterBuiltInID.translateCard))

        let quickState = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.translateQuick,
            size: .small1x1,
            mistEnabled: false
        )
        XCTAssertEqual(quickState.detailOptions.count, 4 + TranslationEngineID.allCases.count)

        let cc2x2 = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.translateCard,
            size: .card2x2,
            mistEnabled: false
        )
        guard case .translateDeck(_, let m2x2) = cc2x2.cardSnapshot?.nodes.first else {
            return XCTFail("Expected .translateDeck for Control Center 2×2 card")
        }
        XCTAssertEqual(m2x2.controlCenterTileSize, .card2x2)

        let cc4x2 = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.translateCard,
            size: .wide4x2,
            mistEnabled: false
        )
        guard case .translateDeck(_, let m4x2) = cc4x2.cardSnapshot?.nodes.first else {
            return XCTFail("Expected .translateDeck for Control Center 4×2 card")
        }
        XCTAssertEqual(m4x2.controlCenterTileSize, .wide4x2)

        // 4. Control Center Mist Shield redacts `translateCard` completely
        let ccMist = await plugin.controlCenterState(
            for: ControlCenterBuiltInID.translateCard,
            size: .card2x2,
            mistEnabled: true
        )
        XCTAssertTrue(ccMist.isMistRedacted)
        XCTAssertNil(ccMist.cardSnapshot)

        // 5. Mist Shield on Island Widget preserves iconName/subtitle contract & leaks zero text
        let mistPlugin = WeaveTranslatePlugin(
            hostActions: TranslatePluginHostActions(
                isMistEnabled: { true },
                localize: { $0 }
            ),
            translationService: YishuStubTranslationService()
        )
        try await mistPlugin.activate(context: makeTestContext())
        let mistSnap = await mistPlugin.renderIslandWidget(
            widgetID: WeaveTranslatePlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        XCTAssertEqual(mistSnap.iconName, "mistVeil")
        XCTAssertEqual(mistSnap.subtitle, MistShieldMask.fixedPlaceholder)
        guard case .translateDeck(_, let mistModel) = mistSnap.nodes.first else {
            return XCTFail("Expected .translateDeck for Mist Shield")
        }
        XCTAssertEqual(mistModel.status, .mistRedacted)
        XCTAssertTrue(mistModel.sourceText.isEmpty)
        XCTAssertTrue(mistModel.translatedText.isEmpty)

        // 6. Codable round-trip
        let encoded = try JSONEncoder().encode(m2x2)
        let roundTripped = try JSONDecoder().decode(JadeTranslateDeckModel.self, from: encoded)
        XCTAssertEqual(roundTripped, m2x2)
    }

    @MainActor
    func testYishuHorologicalInstrumentsVisualProofSheets() throws {
        let engineOptions: [JadeTranslateDeckEngineOption] = [
            JadeTranslateDeckEngineOption(
                id: "appleOffline",
                titleKey: "settings.translate.engine.appleOffline",
                iconName: "engineAppleLocal",
                actionID: "translate.selectEngine.appleOffline",
                isSelected: true
            ),
            JadeTranslateDeckEngineOption(
                id: "google",
                titleKey: "settings.translate.engine.google",
                iconName: "engineGoogle",
                actionID: "translate.selectEngine.google",
                isSelected: false
            ),
            JadeTranslateDeckEngineOption(
                id: "microsoft",
                titleKey: "settings.translate.engine.microsoft",
                iconName: "engineMicrosoft",
                actionID: "translate.selectEngine.microsoft",
                isSelected: false
            ),
            JadeTranslateDeckEngineOption(
                id: "openaiCompatible",
                titleKey: "settings.translate.engine.openaiCompatible",
                iconName: "engineOpenAI",
                actionID: "translate.selectEngine.openaiCompatible",
                isSelected: false
            ),
            JadeTranslateDeckEngineOption(
                id: "customHTTP",
                titleKey: "settings.translate.engine.customHTTP",
                iconName: "engineCustomHTTP",
                actionID: "translate.selectEngine.customHTTP",
                isSelected: false
            )
        ]

        func resolve(_ key: String) -> String {
            switch key {
            case "plugin.translate.title", "plugin.translate.widget.title": "译枢"
            case "plugin.translate.action.clipboardShort": "剪贴板"
            case "plugin.translate.cmd.clipboard": "翻译剪贴板"
            case "plugin.translate.cmd.cycleTarget": "切换目标语言"
            case "plugin.translate.action.swap": "互换语言"
            case "plugin.translate.action.copy": "复制"
            case "plugin.translate.action.saveToDesk": "存至织台"
            case "plugin.translate.action.pin": "置顶"
            case "plugin.translate.action.clear": "清空"
            case "plugin.translate.action.translate": "翻译"
            case "plugin.translate.action.languageSettings": "下载系统语言包"
            case "plugin.translate.input.placeholder": "输入或粘贴待译文本，回车翻译…"
            case "plugin.translate.output.translatedOnly": "译文"
            case "plugin.translate.output.bilingual": "双语"
            case "plugin.translate.empty": "拖入文字、截图或点击剪贴板即可本地翻译"
            case "plugin.translate.error.packNotInstalled", "capture.vision.translation.packMissing": "系统尚未下载当前语种的离线语言包"
            case "island.action.mist": "迷雾隐私保护"
            case "settings.translate.engine.appleOffline": "Apple Local"
            case "settings.translate.engine.google": "Google"
            case "settings.translate.engine.microsoft": "Microsoft"
            case "settings.translate.engine.openaiCompatible": "OpenAI"
            case "settings.translate.engine.customHTTP": "Custom API"
            default: key
            }
        }

        let sampleSource = "Song celadon glaze meets precision obsidian brass horology."
        let sampleTranslated = "宋瓷青玉釉色与玄曜精工黄铜器物在此交汇。"

        func makeModel(
            layout: JadeTranslateDeckLayout,
            status: JadeTranslateDeckStatus,
            isBilingual: Bool = true,
            draftText: String = "",
            sourceText: String = sampleSource,
            translatedText: String = sampleTranslated,
            statusMessageKey: String? = nil,
            controlCenterTileSize: ControlCenterTileSize? = nil
        ) -> JadeTranslateDeckModel {
            JadeTranslateDeckModel(
                layout: layout,
                status: status,
                title: "plugin.translate.widget.title",
                draftText: draftText,
                sourceText: sourceText,
                translatedText: translatedText,
                formattedOutput: isBilingual ? "\(sourceText)\n\(translatedText)" : translatedText,
                sourceShortCode: "EN",
                targetShortCode: "ZH",
                pairDisplayLabel: "EN → ZH",
                isBilingual: isBilingual,
                activeEngineID: "appleOffline",
                activeEngineTitleKey: "settings.translate.engine.appleOffline",
                activeEngineIconName: "engineAppleLocal",
                engineOptions: engineOptions,
                statusMessageKey: statusMessageKey,
                translatedCount: status == .translated ? 3 : 0,
                isPreviewMode: true,
                controlCenterTileSize: controlCenterTileSize
            )
        }

        // Proof 1: 4-Size Obsidian Gold Island Bento Matrix (1×1 · 2×1 · 1×2 · 2×2)
        let bentoBoard = VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1×1 POCKET ROSETTA SEAL")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.78, green: 0.67, blue: 0.45))
                    JadeObsidianTranslateDeckView(
                        pluginID: WeaveTranslatePlugin.pluginID,
                        surfaceID: WeaveTranslatePlugin.widgetID,
                        model: makeModel(layout: .compact1x1, status: .translated),
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 146, height: 146)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("2×1 QUICK TRANSCRIBER BAR")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.78, green: 0.67, blue: 0.45))
                    JadeObsidianTranslateDeckView(
                        pluginID: WeaveTranslatePlugin.pluginID,
                        surfaceID: WeaveTranslatePlugin.widgetID,
                        model: makeModel(layout: .wide2x1, status: .translated),
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 302, height: 146)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1×2 VERTICAL ROSETTA SLIP")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.78, green: 0.67, blue: 0.45))
                    JadeObsidianTranslateDeckView(
                        pluginID: WeaveTranslatePlugin.pluginID,
                        surfaceID: WeaveTranslatePlugin.widgetID,
                        model: makeModel(layout: .tall1x2, status: .translated),
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 146, height: 302)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("2×2 MASTER ROSETTA CONSOLE")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.78, green: 0.67, blue: 0.45))
                    JadeObsidianTranslateDeckView(
                        pluginID: WeaveTranslatePlugin.pluginID,
                        surfaceID: WeaveTranslatePlugin.widgetID,
                        model: makeModel(layout: .canvas2x2, status: .translated, isBilingual: true),
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 302, height: 302)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
        }
        .padding(24)
        .background(Color(red: 0.04, green: 0.044, blue: 0.043))
        .environment(\.colorScheme, .dark)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .pureObsidian)

        let bentoImg = renderRetinaImage(bentoBoard, size: CGSize(width: 514, height: 556))
        XCTAssertGreaterThan(bentoImg.width, 0)

        // Proof 2: Notch-Fused Independent Compartment (State 01 Ready ↔ State 02 Bilingual Folio ↔ State 02 Missing Pack)
        let compartmentBoard = VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("STATE 01 // QUIET ROSETTA DECK (READY)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.78, green: 0.67, blue: 0.45))
                JadeObsidianTranslateDeckView(
                    pluginID: WeaveTranslatePlugin.pluginID,
                    surfaceID: WeaveTranslatePlugin.widgetID,
                    model: makeModel(
                        layout: .compartment,
                        status: .ready,
                        sourceText: "",
                        translatedText: ""
                    ),
                    resolveText: resolve,
                    onAction: { _ in }
                )
                .frame(width: 576)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("STATE 02 // ENGRAVED BILINGUAL FOLIO (TRANSLATED)")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.34, green: 0.80, blue: 0.64))
                JadeObsidianTranslateDeckView(
                    pluginID: WeaveTranslatePlugin.pluginID,
                    surfaceID: WeaveTranslatePlugin.widgetID,
                    model: makeModel(
                        layout: .compartment,
                        status: .translated,
                        isBilingual: true
                    ),
                    resolveText: resolve,
                    onAction: { _ in }
                )
                .frame(width: 576)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("STATE 02 // MISSING LANGUAGE PACK ALERT")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.90, green: 0.68, blue: 0.34))
                JadeObsidianTranslateDeckView(
                    pluginID: WeaveTranslatePlugin.pluginID,
                    surfaceID: WeaveTranslatePlugin.widgetID,
                    model: makeModel(
                        layout: .compartment,
                        status: .missingLanguagePack,
                        sourceText: "Good morning",
                        translatedText: "",
                        statusMessageKey: "plugin.translate.error.packNotInstalled"
                    ),
                    resolveText: resolve,
                    onAction: { _ in }
                )
                .frame(width: 576)
            }
        }
        .padding(24)
        .background(Color(red: 0.03, green: 0.034, blue: 0.036))
        .environment(\.colorScheme, .dark)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .pureObsidian)

        let compartmentImg = renderRetinaImage(compartmentBoard, size: CGSize(width: 624, height: 676))
        XCTAssertGreaterThan(compartmentImg.width, 0)

        // Proof 3: Control Center Suite (Light Song Celadon + Dark Smoked Celadon)
        func makeCCColumn(scheme: ColorScheme) -> some View {
            VStack(alignment: .leading, spacing: 14) {
                Text(scheme == .light ? "SONG CELADON // LIGHT" : "SMOKED CELADON // DARK")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(scheme == .light ? Color(red: 0.18, green: 0.28, blue: 0.26) : Color(red: 0.78, green: 0.85, blue: 0.82))

                HStack(spacing: 12) {
                    YishuControlCenterTile(
                        title: "译枢",
                        subtitle: "ZH · Apple Local",
                        engineIconName: "engineAppleLocal",
                        size: .small1x1,
                        isActive: false,
                        action: {}
                    )
                    YishuControlCenterTile(
                        title: "译枢",
                        subtitle: "ZH · Apple Local",
                        engineIconName: "engineAppleLocal",
                        size: .small1x1,
                        isActive: true,
                        action: {}
                    )
                    YishuControlCenterTile(
                        title: "译枢",
                        subtitle: "EN → ZH",
                        engineIconName: "engineAppleLocal",
                        size: .pill2x1,
                        isActive: true,
                        action: {},
                        onDrillDown: {}
                    )
                    .frame(width: 148, height: 64)
                }

                HStack(spacing: 12) {
                    JadeObsidianTranslateDeckView(
                        pluginID: WeaveTranslatePlugin.pluginID,
                        surfaceID: WeaveTranslatePlugin.widgetID,
                        model: makeModel(
                            layout: .compact1x1,
                            status: .translated,
                            controlCenterTileSize: .card2x2
                        ),
                        compactControlCenterCard: true,
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 144, height: 144)

                    JadeObsidianTranslateDeckView(
                        pluginID: WeaveTranslatePlugin.pluginID,
                        surfaceID: WeaveTranslatePlugin.widgetID,
                        model: makeModel(
                            layout: .compact1x1,
                            status: .mistRedacted,
                            sourceText: "",
                            translatedText: "",
                            controlCenterTileSize: .card2x2
                        ),
                        compactControlCenterCard: true,
                        resolveText: resolve,
                        onAction: { _ in }
                    )
                    .frame(width: 144, height: 144)
                }

                JadeObsidianTranslateDeckView(
                    pluginID: WeaveTranslatePlugin.pluginID,
                    surfaceID: WeaveTranslatePlugin.widgetID,
                    model: makeModel(
                        layout: .wide2x1,
                        status: .translated,
                        controlCenterTileSize: .wide4x2
                    ),
                    compactControlCenterCard: true,
                    resolveText: resolve,
                    onAction: { _ in }
                )
                .frame(width: 300, height: 144)
            }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(scheme == .light ? Color(red: 0.87, green: 0.91, blue: 0.90) : Color(red: 0.08, green: 0.11, blue: 0.10))
            )
            .environment(\.colorScheme, scheme)
            .environment(\.jadeSurfacePalette, .celadon)
        }

        let ccBoard = HStack(alignment: .top, spacing: 20) {
            makeCCColumn(scheme: .light)
            makeCCColumn(scheme: .dark)
        }
        .padding(22)
        .background(Color(red: 0.42, green: 0.50, blue: 0.49))

        let ccImg = renderRetinaImage(ccBoard, size: CGSize(width: 736, height: 470))
        XCTAssertGreaterThan(ccImg.width, 0)

        let proofDir = ProcessInfo.processInfo.environment["WEAVE_YISHU_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_YISHU_PROOF_DIR"]
        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(bentoImg, to: dirURL.appendingPathComponent("yishu-bento-matrix.png"))
            try writePNG(compartmentImg, to: dirURL.appendingPathComponent("yishu-compartment-states.png"))
            try writePNG(ccImg, to: dirURL.appendingPathComponent("yishu-control-center.png"))
        }
    }

    @MainActor
    private func renderRetinaImage<V: View>(_ view: V, size: CGSize) -> CGImage {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = 2.0
        guard let cgImage = renderer.cgImage else {
            fatalError("ImageRenderer failed to render Yishu visual proof")
        }
        return cgImage
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "YishuProof", code: 1)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "YishuProof", code: 2)
        }
    }
}
