import AppKit
import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif

/// Shared Liquid Celadon offline translation sheet (`ADR-006`, `CAP-P2-05`).
/// Lives in `WeaveMediaUI` (Layer 3b) so Capture, Clipboard, Desk, and Toolbox reuse one
/// strictly on-device dialog with zero cross-plugin coupling (`BKD-03`).
public struct JadeOfflineTranslationDialog: View {
    private struct Request: Equatable {
        let id = UUID()
        let source: String
        let target: String
        let engineID: TranslationEngineID
    }

    public let text: String
    public let autoTranslateOnAppear: Bool
    public let service: any OfflineTranslationProviding
    public let localize: (String) -> String
    public let onCopy: @MainActor (String) -> Void
    public let onSaveToDesk: (@MainActor (String) async -> Bool)?
    public let onPinText: (@MainActor (String) -> Void)?
    public let onClose: @MainActor () -> Void

    @State private var source: String?
    @State private var target: String?
    @State private var selectedEngineID: TranslationEngineID
    @State private var languages: [String]
    @State private var outputModeIndex: Int
    @State private var request: Request?
    @State private var outcome: OfflineTranslationOutcome?
    @State private var isSavingToDesk = false
    @State private var didTriggerInitialAutoRun = false

    public init(
        text: String,
        initialOutcome: OfflineTranslationOutcome? = nil,
        initialEngineID: TranslationEngineID? = nil,
        autoTranslateOnAppear: Bool = false,
        service: any OfflineTranslationProviding = TranslationServiceRegistry.shared.current,
        localize: @escaping (String) -> String,
        onCopy: @escaping @MainActor (String) -> Void,
        onSaveToDesk: (@MainActor (String) async -> Bool)? = nil,
        onPinText: (@MainActor (String) -> Void)? = nil,
        onClose: @escaping @MainActor () -> Void
    ) {
        let inferred = service.inferLanguagePair(
            for: text,
            preferredTargetCode: OfflineTranslationPreferences.preferredTargetCode
        )
        let resolvedPair: (sourceCode: String, targetCode: String) = switch initialOutcome {
        case .translated(_, let src, let dst),
             .languagePackNotInstalled(let src, let dst),
             .unsupportedLanguagePair(let src, let dst):
            (src, dst)
        case .failed, nil:
            inferred
        }
        let savedMode = OfflineTranslationPreferences.preferredOutputMode
        self.text = text
        self.autoTranslateOnAppear = autoTranslateOnAppear
        self.service = service
        self.localize = localize
        self.onCopy = onCopy
        self.onSaveToDesk = onSaveToDesk
        self.onPinText = onPinText
        self.onClose = onClose
        _source = State(initialValue: resolvedPair.sourceCode)
        _target = State(initialValue: resolvedPair.targetCode)
        _selectedEngineID = State(initialValue: initialEngineID ?? TranslationServiceRegistry.shared.activePrimaryEngineID)
        _languages = State(initialValue: Array(Set([resolvedPair.sourceCode, resolvedPair.targetCode])))
        _outputModeIndex = State(initialValue: savedMode == .bilingual ? 1 : 0)
        _outcome = State(initialValue: initialOutcome)
    }

    private var activeOutputMode: OfflineTranslationOutputMode {
        outputModeIndex == 1 ? .bilingual : .translatedOnly
    }

    private var formattedTranslatedText: String? {
        guard case .translated(let rawTranslated, _, _) = outcome else { return nil }
        return OfflineTranslationFormatter.format(
            source: text,
            translated: rawTranslated,
            mode: activeOutputMode
        )
    }

    public var body: some View {
        JadeSheetContainer(
            title: localize("capture.vision.translate"),
            icon: .translateText,
            minWidth: 420,
            idealWidth: 500
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .bottom, spacing: 8) {
                    languagePicker("capture.vision.translation.source", selection: $source)
                    JadeIconButton(
                        icon: .swapHorizontal,
                        title: localize("plugin.translation.swap"),
                        size: 32,
                        standAlone: false
                    ) {
                        swapLanguages()
                    }
                    .disabled(source == nil || target == nil || source == target)
                    languagePicker("capture.vision.translation.target", selection: $target)
                }

                HStack(spacing: 8) {
                    JadeTranslationEngineMenu(
                        selection: $selectedEngineID,
                        height: 28,
                        localize: localize
                    ) { _ in
                        triggerTranslation(rememberTarget: false)
                    }
                    JadeSegmentedControl(
                        titles: [
                            localize(OfflineTranslationOutputMode.translatedOnly.localizationKey),
                            localize(OfflineTranslationOutputMode.bilingual.localizationKey)
                        ],
                        selection: $outputModeIndex,
                        style: .gem,
                        height: 28,
                        fontSize: 12,
                        maxWidth: 168
                    )
                    Spacer(minLength: 0)
                    if let source, let target {
                        JadeTagPill(
                            title: OfflineTranslationFormatter.pairDisplayLabel(
                                source: source,
                                target: target,
                                localize: localize
                            ),
                            material: outcome?.isSuccess == true ? .celadonJade : .amberHoney,
                            emphasis: .soft
                        )
                    }
                }

                JadeScrollViewport {
                    resultContent
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(minHeight: 84, maxHeight: 240)
                .jadeSurface(.inset, radius: 12)
            }
        } footer: {
            JadePill(localize("component.action.cancel"), emphasis: .soft, height: 32, action: onClose)
                .keyboardShortcut(.cancelAction)
            Spacer()
            if case .languagePackNotInstalled = outcome {
                JadePill(
                    localize("capture.vision.translation.openSettings"),
                    icon: .settings,
                    emphasis: .soft,
                    height: 32
                ) {
                    LiveOfflineTranslationService.openSystemLanguageSettings()
                }
            }
            if let deliverable = formattedTranslatedText {
                if let onPinText {
                    JadeIconButton(
                        icon: .pinOnScreen,
                        title: localize("capture.action.pin"),
                        size: 32
                    ) {
                        onPinText(deliverable)
                    }
                }
                if let onSaveToDesk {
                    JadeIconButton(
                        icon: .saveToDesk,
                        title: localize("capture.action.collect"),
                        size: 32
                    ) {
                        guard !isSavingToDesk else { return }
                        isSavingToDesk = true
                        Task { @MainActor in
                            let saved = await onSaveToDesk(deliverable)
                            isSavingToDesk = false
                            if saved {
                                JadeToastPresenter.shared.show(localize("island.result.collected"), tone: .success)
                            }
                        }
                    }
                    .disabled(isSavingToDesk)
                }
                JadeIconButton(
                    icon: .copy,
                    title: localize("capture.action.copy"),
                    size: 32
                ) {
                    onCopy(deliverable)
                }
            }
            JadeBusyAction(
                title: localize("capture.vision.translate"),
                icon: .translateText,
                isBusy: request != nil
            ) {
                triggerTranslation(rememberTarget: true)
            }
            .disabled(source == nil || target == nil || source == target)
            .keyboardShortcut(.defaultAction)
        }
        .frame(width: 500)
        .task {
            let supported = await service.supportedLanguageCodes()
            guard !Task.isCancelled else { return }
            let merged = Array(Set(languages).union(supported)).sorted {
                languageLabel($0).localizedStandardCompare(languageLabel($1)) == .orderedAscending
            }
            languages = merged
            if autoTranslateOnAppear && outcome == nil && !didTriggerInitialAutoRun {
                didTriggerInitialAutoRun = true
                triggerTranslation(rememberTarget: false)
            }
        }
        .task(id: request) {
            guard let request else { return }
            let result = await service.translateWithEngine(
                text,
                sourceCode: request.source,
                targetCode: request.target,
                outputMode: .translatedOnly,
                engineOverride: request.engineID
            )
            guard !Task.isCancelled, self.request == request else { return }
            outcome = result
            self.request = nil
        }
        .onChange(of: source) { _, _ in clearResult() }
        .onChange(of: target) { _, _ in clearResult() }
        .onChange(of: outputModeIndex) { _, newValue in
            OfflineTranslationPreferences.preferredOutputMode = newValue == 1 ? .bilingual : .translatedOnly
        }
        .accessibilityIdentifier("capture.translation.dialog")
    }

    private func languagePicker(_ labelKey: String, selection: Binding<String?>) -> some View {
        let label = localize(labelKey)
        return VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
            JadeChoicePicker(
                label: label,
                choices: languages.map { JadeChoice(id: $0, title: languageLabel($0)) },
                selection: selection,
                placeholder: label
            )
        }
        .frame(maxWidth: 214)
    }

    @ViewBuilder
    private var resultContent: some View {
        if request != nil {
            HStack(spacing: 8) {
                JadeSpinner(size: 14)
                Text(localize("capture.vision.translating"))
            }
            .font(JadeTypography.caption)
        } else {
            switch outcome {
            case .translated:
                if let deliverable = formattedTranslatedText {
                    Text(deliverable)
                        .font(JadeTypography.body)
                        .foregroundStyle(JadePalette.ink)
                        .textSelection(.enabled)
                }
            case .languagePackNotInstalled:
                HStack(alignment: .top, spacing: 8) {
                    JadeIcon(name: .warning, size: 15, style: .relief, material: .amberHoney)
                    Text(localize("capture.vision.translation.packMissing"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.ink)
                }
            case .unsupportedLanguagePair:
                HStack(alignment: .top, spacing: 8) {
                    JadeIcon(name: .warning, size: 15, style: .relief, material: .amberHoney)
                    Text(localize("capture.vision.translation.unsupported"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                }
            case .failed(let message):
                Text(message.isEmpty ? localize("capture.vision.translation.failed") : message)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
            case nil:
                Text(text)
                    .font(JadeTypography.body)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .textSelection(.enabled)
            }
        }
    }

    private func swapLanguages() {
        guard let currentSource = source, let currentTarget = target, currentSource != currentTarget else { return }
        source = currentTarget
        target = currentSource
        clearResult()
    }

    private func triggerTranslation(rememberTarget: Bool) {
        guard let source, let target, source != target else { return }
        if rememberTarget {
            OfflineTranslationPreferences.preferredTargetCode = target
        }
        request = Request(source: source, target: target, engineID: selectedEngineID)
    }

    private func languageLabel(_ code: String) -> String {
        OfflineTranslationFormatter.localizedLanguageName(
            for: code,
            preferChinese: OfflineTranslationFormatter.prefersChineseUI(localize: localize)
        )
    }

    private func clearResult() {
        request = nil
        outcome = nil
    }
}
