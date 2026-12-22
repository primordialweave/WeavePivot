import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif
#if canImport(WeaveDesignSystem)
import WeaveDesignSystem
#endif

/// Side-by-side strictly offline translation reader pane embedded in independent asset windows (`P1`, `ADR-006`).
public struct JadeBilingualTextSplitPane: View {
    private struct Request: Equatable {
        let id = UUID()
        let source: String
        let target: String
        let engineID: TranslationEngineID
    }

    public let sourceText: String
    public let service: any OfflineTranslationProviding
    public let localize: (String) -> String
    public let onCopy: @MainActor (String) -> Void
    public let onSaveToDesk: (@MainActor (String) async -> Bool)?
    public let onClose: @MainActor () -> Void

    @State private var source: String?
    @State private var target: String?
    @State private var selectedEngineID: TranslationEngineID
    @State private var languages: [String]
    @State private var request: Request?
    @State private var outcome: OfflineTranslationOutcome?
    @State private var isSavingToDesk = false

    public init(
        sourceText: String,
        initialEngineID: TranslationEngineID? = nil,
        service: any OfflineTranslationProviding = TranslationServiceRegistry.shared.current,
        localize: @escaping (String) -> String,
        onCopy: @escaping @MainActor (String) -> Void,
        onSaveToDesk: (@MainActor (String) async -> Bool)? = nil,
        onClose: @escaping @MainActor () -> Void
    ) {
        let pair = service.inferLanguagePair(
            for: sourceText,
            preferredTargetCode: OfflineTranslationPreferences.preferredTargetCode
        )
        self.sourceText = sourceText
        self.service = service
        self.localize = localize
        self.onCopy = onCopy
        self.onSaveToDesk = onSaveToDesk
        self.onClose = onClose
        _source = State(initialValue: pair.sourceCode)
        _target = State(initialValue: pair.targetCode)
        _selectedEngineID = State(initialValue: initialEngineID ?? TranslationServiceRegistry.shared.activePrimaryEngineID)
        _languages = State(initialValue: Array(Set([pair.sourceCode, pair.targetCode])))
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                languagePicker(selection: $source, labelKey: "capture.vision.translation.source")
                JadeIconButton(
                    icon: .swapHorizontal,
                    title: localize("plugin.translation.swap"),
                    size: 28,
                    standAlone: false
                ) {
                    swapLanguages()
                }
                .disabled(source == nil || target == nil || source == target)
                languagePicker(selection: $target, labelKey: "capture.vision.translation.target")
                JadeTranslationEngineMenu(
                    selection: $selectedEngineID,
                    height: 28,
                    localize: localize
                ) { _ in
                    triggerTranslation(rememberTarget: false)
                }
                Spacer(minLength: 4)
                if case .translated(let translated, _, _) = outcome {
                    if let onSaveToDesk {
                        JadeIconButton(
                            icon: .saveToDesk,
                            title: localize("capture.action.collect"),
                            size: 28,
                            standAlone: false
                        ) {
                            guard !isSavingToDesk else { return }
                            isSavingToDesk = true
                            Task { @MainActor in
                                _ = await onSaveToDesk(translated)
                                isSavingToDesk = false
                            }
                        }
                        .disabled(isSavingToDesk)
                    }
                    JadeIconButton(
                        icon: .copy,
                        title: localize("capture.action.copy"),
                        size: 28,
                        standAlone: false
                    ) {
                        onCopy(translated)
                    }
                }
                JadeIconButton(
                    icon: .xmark,
                    title: localize("component.action.close"),
                    size: 28,
                    standAlone: false,
                    action: onClose
                )
            }

            JadeScrollViewport {
                paneContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .jadeSurface(.inset, radius: 12)
        }
        .padding(12)
        .task {
            let supported = await service.supportedLanguageCodes()
            guard !Task.isCancelled else { return }
            languages = Array(Set(languages).union(supported)).sorted {
                languageLabel($0).localizedStandardCompare(languageLabel($1)) == .orderedAscending
            }
            triggerTranslation(rememberTarget: false)
        }
        .task(id: request) {
            guard let request else { return }
            let result = await service.translateWithEngine(
                sourceText,
                sourceCode: request.source,
                targetCode: request.target,
                outputMode: .translatedOnly,
                engineOverride: request.engineID
            )
            guard !Task.isCancelled, self.request == request else { return }
            outcome = result
            self.request = nil
        }
        .onChange(of: source) { _, _ in
            triggerTranslation(rememberTarget: false)
        }
        .onChange(of: target) { _, _ in
            triggerTranslation(rememberTarget: true)
        }
        .accessibilityIdentifier("asset.window.translationSplitPane")
    }

    private func languagePicker(selection: Binding<String?>, labelKey: String) -> some View {
        let label = localize(labelKey)
        return JadeChoicePicker(
            label: label,
            choices: languages.map { JadeChoice(id: $0, title: languageLabel($0)) },
            selection: selection,
            placeholder: label
        )
        .frame(maxWidth: 110)
    }

    @ViewBuilder
    private var paneContent: some View {
        if request != nil {
            HStack(spacing: 8) {
                JadeSpinner(size: 14)
                Text(localize("capture.vision.translating"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
            }
        } else {
            switch outcome {
            case .translated(let translated, _, _):
                Text(translated)
                    .font(JadeTypography.body)
                    .foregroundStyle(JadePalette.ink)
                    .lineSpacing(4)
                    .textSelection(.enabled)

            case .languagePackNotInstalled(let src, let dst):
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 6) {
                        JadeIcon(name: .warning, size: 15, style: .relief, material: .amberHoney)
                        Text(localize("capture.vision.translation.packMissing"))
                            .font(JadeTypography.caption)
                            .foregroundStyle(JadePalette.ink)
                    }
                    JadeTagPill(
                        title: OfflineTranslationFormatter.pairDisplayLabel(source: src, target: dst, localize: localize),
                        material: .amberHoney,
                        emphasis: .soft
                    )
                    JadePill(
                        localize("capture.vision.translation.openSettings"),
                        icon: .settings,
                        emphasis: .soft,
                        height: 30
                    ) {
                        LiveOfflineTranslationService.openSystemLanguageSettings()
                    }
                }

            case .unsupportedLanguagePair(let src, let dst):
                HStack(spacing: 6) {
                    JadeIcon(name: .warning, size: 15, style: .relief, material: .amberHoney)
                    Text(localize("capture.vision.translation.unsupported"))
                        .font(JadeTypography.caption)
                        .foregroundStyle(JadePalette.secondaryInk)
                    JadeTagPill(
                        title: OfflineTranslationFormatter.pairDisplayLabel(source: src, target: dst, localize: localize),
                        material: .amberHoney,
                        emphasis: .soft
                    )
                }

            case .failed(let message):
                Text(message.isEmpty ? localize("capture.vision.translation.failed") : message)
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)

            case nil:
                EmptyView()
            }
        }
    }

    private func swapLanguages() {
        guard let src = source, let dst = target, src != dst else { return }
        source = dst
        target = src
    }

    private func triggerTranslation(rememberTarget: Bool) {
        guard let source, let target, source != target else {
            request = nil
            outcome = nil
            return
        }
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
}
