import CoreGraphics
import Foundation
import os
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

/// 译枢 (`WeaveTranslatePlugin`) — Built-in 100% strictly offline translation plugin (`ADR-006`, `ADR-016`, `ADR-022`).
///
/// Contributes:
/// - Weave Island Instant Translate Compartment & Bento Widget (`small1x1` / `wide2x1` / `canvas2x2`)
/// - Island Drag-to-Translate (`IslandDropHandling`) for text & image files (non-destructive read-only)
/// - Quick Commands & Customizable Global Shortcuts (`QuickCommandExecuting`, `ShortcutExecuting`)
/// - Deep Links (`weavepivot://plugin/builtin.translate/open|clipboard|text`)
/// - Declarative Settings & Redacted Diagnostics (`SettingsContributing`, `DiagnosticContributing`)
public final class WeaveTranslatePlugin: @unchecked Sendable,
    WeavePlugin,
    IslandWidgetContributing,
    IslandDropHandling,
    QuickCommandExecuting,
    ShortcutExecuting,
    DeepLinkContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.translate
    public static let widgetID = "builtin.translate.instant"

    private static let logger = Logger(subsystem: "com.willxue.pw.weavepivot", category: "TranslatePlugin")

    public enum SettingKey {
        public static let defaultTargetLanguage = "defaultTargetLanguage"
        public static let defaultOutputMode = "defaultOutputMode"
        public static let autoCopyOnTranslate = "autoCopyOnTranslate"
    }

    public enum ActionID {
        public static let submitDraft = "submit:draft"
        public static let translateInput = "translate.input"
        public static let translateClipboard = "translate.clipboard"
        public static let cycleTarget = "translate.cycleTarget"
        public static let cycleEngine = "translate.cycleEngine"
        public static let selectEnginePrefix = "translate.selectEngine."
        public static func selectEngine(_ engine: TranslationEngineID) -> String {
            "\(selectEnginePrefix)\(engine.rawValue)"
        }
        public static let swapLanguages = "translate.swap"
        public static let toggleBilingual = "translate.toggleBilingual"
        public static let copyResult = "translate.copy"
        public static let saveToDesk = "translate.saveToDesk"
        public static let pinToScreen = "translate.pin"
        public static let clear = "translate.clear"
        public static let openLanguageSettings = "translate.openLanguageSettings"
        public static let openCompartment = "builtin.translate.openCompartment"
        public static let shortcutClipboard = "builtin.translate.clipboard"
    }

    public enum DeepLinkAction {
        public static let open = "open"
        public static let clipboard = "clipboard"
        public static let text = "text"
    }

    public let manifest: PluginManifest

    public let islandWidgets: [IslandWidgetDescriptor] = [
        IslandWidgetDescriptor(
            id: WeaveTranslatePlugin.widgetID,
            pluginID: WeaveTranslatePlugin.pluginID,
            displayNameKey: "plugin.translate.widget.title",
            iconName: "translateText",
            supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            defaultSize: .wide2x1,
            placement: .both,
            supportsDormantLiveWing: false,
            preferredCompartmentWidth: 576,
            preferredCompartmentHeight: 268,
            order: 12
        )
    ]

    public let acceptedDropTypeIdentifiers: [String] = [
        "public.image",
        "public.utf8-plain-text",
        "public.plain-text",
        "public.text"
    ]

    public let quickCommands: [QuickCommandDescriptor] = [
        QuickCommandDescriptor(
            id: ActionID.openCompartment,
            titleKey: "plugin.translate.cmd.openCompartment",
            iconSystemName: "translateText"
        ),
        QuickCommandDescriptor(
            id: ActionID.translateClipboard,
            titleKey: "plugin.translate.cmd.clipboard",
            iconSystemName: "clipboard"
        ),
        QuickCommandDescriptor(
            id: ActionID.cycleTarget,
            titleKey: "plugin.translate.cmd.cycleTarget",
            iconSystemName: "swapHorizontal"
        ),
        QuickCommandDescriptor(
            id: ActionID.cycleEngine,
            titleKey: "settings.translate.cmd.cycleEngine",
            iconSystemName: "aiSpark"
        )
    ]

    public let shortcutDescriptors: [PluginShortcutDescriptor] = [
        PluginShortcutDescriptor(
            id: ActionID.openCompartment,
            ownerPluginID: WeaveTranslatePlugin.pluginID,
            titleKey: "plugin.translate.shortcut.openCompartment",
            scope: .global
        ),
        PluginShortcutDescriptor(
            id: ActionID.shortcutClipboard,
            ownerPluginID: WeaveTranslatePlugin.pluginID,
            titleKey: "plugin.translate.shortcut.clipboard",
            scope: .global
        )
    ]

    public let supportedDeepLinkActions: [String] = [
        DeepLinkAction.open,
        DeepLinkAction.clipboard,
        DeepLinkAction.text
    ]

    public let mistSafeDeepLinkActions: Set<String> = [
        DeepLinkAction.open
    ]

    public let settingsDescriptor: PluginSettingsDescriptor = PluginSettingsDescriptor(
        pluginID: WeaveTranslatePlugin.pluginID,
        titleKey: "plugin.translate.title",
        iconName: "translateText",
        order: 34,
        presentation: .builtInCustom
    )

    private let hostActions: TranslatePluginHostActions
    private let customTranslationService: (any OfflineTranslationProviding)?
    private let imageBlockDetector: @Sendable (CGImage) async -> [ImageOCRTextBlock]
    private let store = TranslatePluginStateActor()
    private let contextLock = NSLock()
    private var activeContext: PluginContext?

    public init(
        hostActions: TranslatePluginHostActions = TranslatePluginHostActions(),
        translationService: (any OfflineTranslationProviding)? = nil,
        imageBlockDetector: @escaping @Sendable (CGImage) async -> [ImageOCRTextBlock] = {
            await ImageBlockTranslationEngine.detectTextBlocks(in: $0)
        }
    ) {
        self.hostActions = hostActions
        self.customTranslationService = translationService
        self.imageBlockDetector = imageBlockDetector
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "plugin.translate.title",
            summaryKey: "plugin.translate.summary",
            iconName: "translateText",
            author: "Primordial Weave",
            category: .productivity,
            license: "Proprietary",
            version: "2.0.0",
            minKernelVersion: "0.1.0",
            minMacOSVersion: "26.0.0",
            tier: .builtInCore,
            trustLevel: .builtInCore,
            requiredCapabilities: [.localTranslation],
            optionalCapabilities: [
                .pasteboardObserve,
                .pasteboardWrite,
                .assetStoreReadWrite,
                .overlayPinWindow,
                .networkOutbound
            ],
            networkPolicy: TranslateOnlineNetworkPolicy.policy,
            activationEvents: [.onLaunch],
            canDisable: true
        )
    }

    // MARK: - Lifecycle & Settings

    public func activate(context: PluginContext) async throws {
        contextLock.withLock {
            activeContext = context
        }
        let allSettings = await context.services?.settings?.allValues() ?? [:]
        let target = allSettings[SettingKey.defaultTargetLanguage]?.stringValue
        let mode = allSettings[SettingKey.defaultOutputMode]?.stringValue
        let autoCopy = allSettings[SettingKey.autoCopyOnTranslate]?.boolValue
        let engineConfig = TranslationEngineConfiguration(pluginSettings: allSettings)
        await store.applySettings(
            targetLanguageCode: target,
            outputModeRaw: mode,
            autoCopy: autoCopy
        )
        _ = await store.applyEngineConfiguration(engineConfig)
        await hostActions.onEngineConfigurationChanged(engineConfig)
        Self.logger.debug("WeaveTranslatePlugin activated")
    }

    public func deactivate() async {
        contextLock.withLock {
            activeContext = nil
        }
        Self.logger.debug("WeaveTranslatePlugin deactivated")
    }

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        switch key {
        case SettingKey.defaultTargetLanguage:
            await store.applySettings(
                targetLanguageCode: value?.stringValue ?? "auto",
                outputModeRaw: nil,
                autoCopy: nil
            )
        case SettingKey.defaultOutputMode:
            await store.applySettings(
                targetLanguageCode: nil,
                outputModeRaw: value?.stringValue ?? OfflineTranslationOutputMode.translatedOnly.rawValue,
                autoCopy: nil
            )
        case SettingKey.autoCopyOnTranslate:
            await store.applySettings(
                targetLanguageCode: nil,
                outputModeRaw: nil,
                autoCopy: value?.boolValue ?? true
            )
        default:
            if key.hasPrefix("translate.") {
                let context = contextLock.withLock { activeContext }
                let allValues = await context?.services?.settings?.allValues() ?? [:]
                let updated = TranslationEngineConfiguration(pluginSettings: allValues)
                _ = await store.applyEngineConfiguration(updated)
                await hostActions.onEngineConfigurationChanged(updated)
            } else {
                return
            }
        }
        await hostActions.onStateChanged()
    }

    public func syncEngineConfiguration(_ configuration: TranslationEngineConfiguration) async {
        _ = await store.applyEngineConfiguration(configuration)
        await hostActions.onStateChanged()
    }

    public func currentStateSnapshot() async -> TranslatePluginState {
        await store.snapshot()
    }

    // MARK: - Weave Island Declarative Widget & Compartment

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
        let state = await store.snapshot()
        let deckLayout: JadeTranslateDeckLayout = if isCompartment {
            .compartment
        } else {
            switch size {
            case .small1x1: .compact1x1
            case .wide2x1: .wide2x1
            case .tall1x2: .tall1x2
            case .canvas2x2: .canvas2x2
            }
        }

        if hostActions.isMistEnabled() {
            let mistModel = JadeTranslateDeckModel(
                layout: deckLayout,
                status: .mistRedacted,
                title: "plugin.translate.widget.title",
                targetShortCode: TranslatePluginFormatting.shortCode(state.targetLanguageCode),
                activeEngineID: state.activeEngineID.rawValue,
                activeEngineTitleKey: state.activeEngineID.displayNameKey,
                activeEngineIconName: state.activeEngineID.iconName,
                engineOptions: Self.makeEngineOptions(active: state.activeEngineID)
            )
            return JadeDeclarativeViewSnapshot(
                title: "plugin.translate.widget.title",
                subtitle: MistShieldMask.fixedPlaceholder,
                iconName: "mistVeil",
                nodes: [.translateDeck(id: "translate.deck.\(deckLayout.rawValue).mist", model: mistModel)],
                revision: state.revision
            )
        }

        if mode == .preview {
            return makePreviewSnapshot(layout: deckLayout, activeEngine: state.activeEngineID, revision: state.revision)
        }

        let effectiveDraft = fieldValues["draft"]?.stringValue ?? state.draftText
        let targetBadge = targetDisplayLabel(for: state.targetLanguageCode)
        let resolvedPairLabel = state.pairDisplayLabel(localize: hostActions.localize)
        let sourceShort = (state.sourceLanguageCode ?? state.missingPackSourceCode).map {
            TranslatePluginFormatting.shortCode($0)
        }
        let targetShort = TranslatePluginFormatting.shortCode(
            state.resolvedTargetCode ?? state.missingPackTargetCode ?? state.targetLanguageCode
        )
        let status: JadeTranslateDeckStatus = if state.isMissingLanguagePack {
            .missingLanguagePack
        } else if state.hasTranslation {
            .translated
        } else if state.statusMessageKey != nil {
            .error
        } else {
            .ready
        }

        let model = JadeTranslateDeckModel(
            layout: deckLayout,
            status: status,
            title: "plugin.translate.widget.title",
            draftText: effectiveDraft,
            sourceText: state.sourceText,
            translatedText: state.translatedText,
            formattedOutput: state.formattedOutput,
            sourceShortCode: sourceShort,
            targetShortCode: targetShort,
            pairDisplayLabel: resolvedPairLabel,
            isBilingual: state.outputMode == .bilingual,
            activeEngineID: state.activeEngineID.rawValue,
            activeEngineTitleKey: state.activeEngineID.displayNameKey,
            activeEngineIconName: state.activeEngineID.iconName,
            engineOptions: Self.makeEngineOptions(active: state.activeEngineID),
            statusMessageKey: state.statusMessageKey,
            translatedCount: state.translatedCount,
            isPreviewMode: false
        )

        return JadeDeclarativeViewSnapshot(
            title: "plugin.translate.widget.title",
            subtitle: resolvedPairLabel ?? targetBadge,
            iconName: "translateText",
            nodes: [.translateDeck(id: "translate.deck.\(deckLayout.rawValue)", model: model)],
            revision: state.revision
        )
    }

    static func makeEngineOptions(active: TranslationEngineID) -> [JadeTranslateDeckEngineOption] {
        TranslationEngineID.allCases.map { engine in
            JadeTranslateDeckEngineOption(
                id: engine.rawValue,
                titleKey: engine.displayNameKey,
                iconName: engine.iconName,
                actionID: ActionID.selectEngine(engine),
                isSelected: engine == active
            )
        }
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        guard !hostActions.isMistEnabled() else {
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )
        }

        let context = contextLock.withLock { activeContext }
        switch event.actionID {
        case ActionID.submitDraft, ActionID.translateInput:
            let input: String
            if let fieldDraft = event.fieldValues["draft"]?.stringValue {
                input = fieldDraft
            } else {
                input = await store.snapshot().draftText
            }
            _ = await translateTextInternal(
                input,
                targetOverride: nil,
                origin: "input",
                notifyIslandSummary: false
            )
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.translateClipboard:
            _ = await translateClipboardInternal(notifyIslandSummary: false)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.cycleTarget:
            let next = await store.cycleTargetLanguage()
            await context?.services?.feedback?.performHaptic(.alignment)
            if !next.sourceText.isEmpty {
                _ = await translateTextInternal(
                    next.sourceText,
                    targetOverride: nil,
                    origin: "retranslate",
                    notifyIslandSummary: false
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.cycleEngine:
            let next = await store.cycleEngine()
            try? await context?.services?.settings?.setValue(
                .string(next.activeEngineID.rawValue),
                forKey: TranslationEngineConfiguration.StorageKey.primaryEngine
            )
            await hostActions.onEngineConfigurationChanged(next.engineConfiguration)
            await context?.services?.feedback?.performHaptic(.alignment)
            if !next.sourceText.isEmpty {
                _ = await translateTextInternal(
                    next.sourceText,
                    targetOverride: nil,
                    origin: "retranslate",
                    notifyIslandSummary: false
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case let actionID where actionID.hasPrefix(ActionID.selectEnginePrefix):
            let rawEngine = String(actionID.dropFirst(ActionID.selectEnginePrefix.count))
            guard let chosen = TranslationEngineID(rawValue: rawEngine) else { return nil }
            let next = await store.selectEngine(chosen)
            try? await context?.services?.settings?.setValue(
                .string(next.activeEngineID.rawValue),
                forKey: TranslationEngineConfiguration.StorageKey.primaryEngine
            )
            await hostActions.onEngineConfigurationChanged(next.engineConfiguration)
            await context?.services?.feedback?.performHaptic(.alignment)
            if !next.sourceText.isEmpty {
                _ = await translateTextInternal(
                    next.sourceText,
                    targetOverride: nil,
                    origin: "retranslate",
                    notifyIslandSummary: false
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.swapLanguages:
            let current = await store.snapshot()
            if current.hasTranslation, let previousSource = current.sourceLanguageCode {
                _ = await store.updateTargetLanguage(previousSource)
                _ = await translateTextInternal(
                    current.translatedText,
                    targetOverride: previousSource,
                    origin: "swap",
                    notifyIslandSummary: false
                )
            } else {
                _ = await store.cycleTargetLanguage()
            }
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.toggleBilingual:
            _ = await store.toggleOutputMode()
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.copyResult:
            let current = await store.snapshot()
            if current.hasTranslation {
                let copied = await copyText(current.formattedOutput)
                await context?.services?.feedback?.showToast(
                    message: hostActions.localize(copied ? "plugin.translate.toast.copied" : "capture.vision.translation.failed"),
                    tone: copied ? .success : .error
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.saveToDesk:
            let current = await store.snapshot()
            if current.hasTranslation {
                let pair = current.pairDisplayLabel(localize: hostActions.localize)
                let alias = pair.map { "\(hostActions.localize("plugin.translate.title")) · \($0)" }
                    ?? hostActions.localize("plugin.translate.title")
                let saved = try? await context?.services?.assets?.saveTextToDesk(
                    current.formattedOutput,
                    alias: alias,
                    tags: ["translation"],
                    triggerReturnFlight: true
                )
                if saved != nil {
                    await hostActions.onDeskAssetsMutated()
                }
                await context?.services?.feedback?.showToast(
                    message: hostActions.localize(saved != nil ? "plugin.translate.toast.savedToDesk" : "capture.vision.translation.failed"),
                    tone: saved != nil ? .success : .error
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.pinToScreen:
            let current = await store.snapshot()
            if current.hasTranslation {
                let title = current.pairDisplayLabel(localize: hostActions.localize) ?? hostActions.localize("plugin.translate.title")
                let pinned = await hostActions.pinTextToScreen(title, current.formattedOutput)
                await context?.services?.feedback?.showToast(
                    message: hostActions.localize(pinned ? "plugin.translate.toast.pinned" : "capture.vision.translation.failed"),
                    tone: pinned ? .success : .warning
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        case ActionID.clear:
            _ = await store.clearResult()
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: ["draft": .string("")]
            )

        case ActionID.openLanguageSettings:
            await hostActions.openLanguagePackSettings()
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )

        default:
            return nil
        }
    }

    // MARK: - Island Drag-to-Translate (`IslandDropHandling`)

    public func handleIslandDrop(urls: [URL], typeIdentifiers: [String]) async throws -> String? {
        guard !hostActions.isMistEnabled() else {
            return MistShieldMask.fixedPlaceholder
        }
        guard let payload = TranslateDropFileReader.readFirstSupportedPayload(from: urls) else {
            return nil
        }

        let current = await store.snapshot()
        let preferredTarget = TranslatePluginFormatting.targetCodeForService(current.targetLanguageCode)

        switch payload {
        case .text(let content, _):
            let translated = await translateTextInternal(
                content,
                targetOverride: preferredTarget,
                origin: "drop-text",
                notifyIslandSummary: false
            )
            await hostActions.onStateChanged()
            if let translated {
                return TranslatePluginFormatting.singleLineSummary(translated)
            }
            return hostActions.localize("capture.vision.translation.packMissing")

        case .image(let cgImage, _):
            let outcome = await ImageBlockTranslationEngine.translateImage(
                cgImage,
                sourceCode: nil,
                targetCode: preferredTarget,
                engineOverride: current.activeEngineID,
                blockDetector: imageBlockDetector,
                service: customTranslationService ?? RoutedTranslationService()
            )
            switch outcome {
            case .translated(let blocks, let sourceCode, let targetCode):
                let sourceCombined = blocks.map(\.sourceText).joined(separator: "\n")
                let translatedCombined = blocks.map(\.translatedText).joined(separator: "\n")
                let updated = await store.recordTranslationSuccess(
                    sourceText: sourceCombined,
                    translatedText: translatedCombined,
                    sourceCode: sourceCode,
                    targetCode: targetCode,
                    origin: "drop-image"
                )
                if updated.autoCopyOnTranslate {
                    _ = await copyText(updated.formattedOutput)
                }
                await hostActions.onStateChanged()
                return TranslatePluginFormatting.singleLineSummary(translatedCombined)

            case .noTextDetected:
                _ = await store.recordFailure(sourceText: nil, statusMessageKey: "capture.vision.empty", origin: "drop-image")
                await hostActions.onStateChanged()
                return hostActions.localize("capture.vision.empty")

            case .languagePackNotInstalled(let src, let dst):
                _ = await store.recordMissingPack(sourceText: "", sourceCode: src, targetCode: dst, origin: "drop-image")
                await hostActions.onStateChanged()
                return hostActions.localize("capture.vision.translation.packMissing")

            case .unsupportedLanguagePair:
                _ = await store.recordFailure(
                    sourceText: nil,
                    statusMessageKey: "capture.vision.translation.unsupported",
                    origin: "drop-image"
                )
                await hostActions.onStateChanged()
                return hostActions.localize("capture.vision.translation.unsupported")

            case .failed:
                _ = await store.recordFailure(
                    sourceText: nil,
                    statusMessageKey: "capture.vision.translation.failed",
                    origin: "drop-image"
                )
                await hostActions.onStateChanged()
                return hostActions.localize("capture.vision.translation.failed")
            }
        }
    }

    // MARK: - Quick Commands & Global Shortcuts

    public func executeQuickCommand(commandID: String) async throws {
        switch commandID {
        case ActionID.openCompartment:
            await hostActions.openCompartment()
        case ActionID.translateClipboard, ActionID.shortcutClipboard:
            _ = await translateClipboardInternal(notifyIslandSummary: true)
            await hostActions.onStateChanged()
        case ActionID.cycleTarget:
            _ = await store.cycleTargetLanguage()
            await hostActions.onStateChanged()
        case ActionID.cycleEngine:
            let next = await store.cycleEngine()
            let context = contextLock.withLock { activeContext }
            try? await context?.services?.settings?.setValue(
                .string(next.activeEngineID.rawValue),
                forKey: TranslationEngineConfiguration.StorageKey.primaryEngine
            )
            await hostActions.onEngineConfigurationChanged(next.engineConfiguration)
            await hostActions.onStateChanged()
        default:
            break
        }
    }

    public func executeShortcut(actionID: String) async throws {
        try await executeQuickCommand(commandID: actionID)
    }

    // MARK: - Deep Links (`weavepivot://plugin/builtin.translate/...`)

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        switch request.action {
        case DeepLinkAction.open:
            await hostActions.openCompartment()
            return PluginDeepLinkResponse(succeeded: true, message: "opened")

        case DeepLinkAction.clipboard:
            guard !request.mistEnabled && !hostActions.isMistEnabled() else {
                return PluginDeepLinkResponse(succeeded: false, message: "mist_blocked")
            }
            if let to = request.parameters["to"] {
                _ = await store.updateTargetLanguage(to)
            }
            let result = await translateClipboardInternal(notifyIslandSummary: true)
            await hostActions.onStateChanged()
            if let result {
                return PluginDeepLinkResponse(succeeded: true, message: result)
            }
            return PluginDeepLinkResponse(succeeded: false, message: "translation_unavailable")

        case DeepLinkAction.text:
            guard !request.mistEnabled && !hostActions.isMistEnabled() else {
                return PluginDeepLinkResponse(succeeded: false, message: "mist_blocked")
            }
            let raw = (request.parameters["q"] ?? request.parameters["text"] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else {
                return PluginDeepLinkResponse(succeeded: false, message: "empty_text")
            }
            let targetOverride = request.parameters["to"].flatMap { TranslatePluginFormatting.targetCodeForService($0) }
            let result = await translateTextInternal(
                raw,
                targetOverride: targetOverride,
                origin: "deepLink",
                notifyIslandSummary: true
            )
            await hostActions.onStateChanged()
            if let result {
                return PluginDeepLinkResponse(succeeded: true, message: result)
            }
            return PluginDeepLinkResponse(succeeded: false, message: "translation_unavailable")

        default:
            return PluginDeepLinkResponse(succeeded: false, message: "unsupported_action")
        }
    }

    // MARK: - Diagnostics (`DiagnosticContributing`)

    public func diagnosticMetrics() async -> [String: String] {
        let state = await store.snapshot()
        return [
            "translatedCount": "\(state.translatedCount)",
            "activeEngine": state.activeEngineID.rawValue,
            "targetLanguage": state.targetLanguageCode,
            "outputMode": state.outputMode.rawValue,
            "autoCopy": state.autoCopyOnTranslate ? "true" : "false",
            "missingLanguagePack": state.isMissingLanguagePack ? "true" : "false",
            "lastOrigin": state.lastOrigin
        ]
    }

    // MARK: - Private Execution Helpers

    @discardableResult
    private func translateClipboardInternal(notifyIslandSummary: Bool) async -> String? {
        guard !hostActions.isMistEnabled() else { return nil }
        guard let clipboardText = await hostActions.readClipboardText()?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !clipboardText.isEmpty else {
            _ = await store.recordFailure(
                sourceText: nil,
                statusMessageKey: "plugin.translate.error.emptyClipboard",
                origin: "clipboard"
            )
            let context = contextLock.withLock { activeContext }
            await context?.services?.feedback?.showToast(
                message: hostActions.localize("plugin.translate.error.emptyClipboard"),
                tone: .warning
            )
            return nil
        }
        return await translateTextInternal(
            clipboardText,
            targetOverride: nil,
            origin: "clipboard",
            notifyIslandSummary: notifyIslandSummary
        )
    }

    @discardableResult
    private func translateTextInternal(
        _ rawText: String,
        targetOverride: String?,
        origin: String,
        notifyIslandSummary: Bool
    ) async -> String? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            _ = await store.recordFailure(
                sourceText: "",
                statusMessageKey: "capture.vision.empty",
                origin: origin
            )
            return nil
        }

        let current = await store.snapshot()
        let effectiveTarget = targetOverride ?? TranslatePluginFormatting.targetCodeForService(current.targetLanguageCode)
        let context = contextLock.withLock { activeContext }

        let outcome: OfflineTranslationOutcome
        if let customTranslationService {
            outcome = await customTranslationService.translateStrictlyOffline(
                trimmed,
                sourceCode: nil,
                targetCode: effectiveTarget,
                outputMode: .translatedOnly
            )
        } else if let broker = context?.services?.translation {
            outcome = await broker.translate(
                trimmed,
                sourceCode: nil,
                targetCode: effectiveTarget,
                outputMode: .translatedOnly,
                engineOverride: current.activeEngineID
            )
        } else {
            outcome = await RoutedTranslationService().translate(
                trimmed,
                sourceCode: nil,
                targetCode: effectiveTarget,
                outputMode: .translatedOnly,
                engineOverride: current.activeEngineID
            )
        }

        switch outcome {
        case .translated(let translated, let sourceCode, let targetCode):
            let updated = await store.recordTranslationSuccess(
                sourceText: trimmed,
                translatedText: translated,
                sourceCode: sourceCode,
                targetCode: targetCode,
                origin: origin
            )
            let formatted = updated.formattedOutput
            if updated.autoCopyOnTranslate {
                _ = await copyText(formatted)
            }
            await context?.services?.feedback?.performHaptic(.confirmation)
            if notifyIslandSummary {
                await hostActions.showIslandSummary(TranslatePluginFormatting.singleLineSummary(translated))
            }
            return formatted

        case .languagePackNotInstalled(let src, let dst):
            _ = await store.recordMissingPack(
                sourceText: trimmed,
                sourceCode: src,
                targetCode: dst,
                origin: origin
            )
            await context?.services?.feedback?.showToast(
                message: hostActions.localize("capture.vision.translation.packMissing"),
                tone: .warning
            )
            return nil

        case .unsupportedLanguagePair:
            _ = await store.recordFailure(
                sourceText: trimmed,
                statusMessageKey: "capture.vision.translation.unsupported",
                origin: origin
            )
            await context?.services?.feedback?.showToast(
                message: hostActions.localize("capture.vision.translation.unsupported"),
                tone: .warning
            )
            return nil

        case .failed:
            _ = await store.recordFailure(
                sourceText: trimmed,
                statusMessageKey: "capture.vision.translation.failed",
                origin: origin
            )
            await context?.services?.feedback?.showToast(
                message: hostActions.localize("capture.vision.translation.failed"),
                tone: .error
            )
            return nil
        }
    }

    private func copyText(_ text: String) async -> Bool {
        let context = contextLock.withLock { activeContext }
        return await context?.services?.pasteboard?.writeText(text, currentHostOnly: true) == true
    }

    func hostActionsLocalize(_ key: String) -> String {
        hostActions.localize(key)
    }

    private func targetDisplayLabel(for setting: String) -> String {
        if setting == "auto" {
            return hostActions.localize("plugin.translate.lang.auto")
        }
        return TranslatePluginFormatting.shortCode(setting)
    }

    private func makePreviewSnapshot(
        layout: JadeTranslateDeckLayout,
        activeEngine: TranslationEngineID,
        revision: UInt64
    ) -> JadeDeclarativeViewSnapshot {
        let sampleSource = hostActions.localize("plugin.translate.preview.source")
        let sampleTarget = hostActions.localize("plugin.translate.preview.target")
        let resolvedSource = sampleSource == "plugin.translate.preview.source"
            ? "Liquid Celadon Glass"
            : sampleSource
        let resolvedTarget = sampleTarget == "plugin.translate.preview.target"
            ? "温润青玉 · 液态玻璃"
            : sampleTarget

        let previewPair = OfflineTranslationFormatter.pairDisplayLabel(
            source: "en",
            target: "zh-Hans",
            localize: hostActions.localize
        )
        let model = JadeTranslateDeckModel(
            layout: layout,
            status: .translated,
            title: "plugin.translate.widget.title",
            draftText: resolvedSource,
            sourceText: resolvedSource,
            translatedText: resolvedTarget,
            formattedOutput: resolvedTarget,
            sourceShortCode: "EN",
            targetShortCode: "简中",
            pairDisplayLabel: previewPair,
            isBilingual: false,
            activeEngineID: activeEngine.rawValue,
            activeEngineTitleKey: activeEngine.displayNameKey,
            activeEngineIconName: activeEngine.iconName,
            engineOptions: Self.makeEngineOptions(active: activeEngine),
            translatedCount: 1,
            isPreviewMode: true
        )

        return JadeDeclarativeViewSnapshot(
            title: "plugin.translate.widget.title",
            subtitle: previewPair,
            iconName: "translateText",
            nodes: [.translateDeck(id: "translate.deck.\(layout.rawValue).preview", model: model)],
            revision: revision
        )
    }
}
