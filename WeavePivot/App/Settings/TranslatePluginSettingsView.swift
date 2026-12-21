import SwiftUI
import WeaveDesignSystem
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

/// Dedicated Liquid Celadon Jade settings view for 译枢 (`BuiltInPluginID.translate`, `ADR-040`).
/// Communicates exclusively via `ApplicationController` bridge methods (`BKD-08`) and pairs directly
/// with `PluginNetworkAccessSection` (`ADR-026`) rendered by `PluginSettingsHostView`.
struct TranslatePluginSettingsView: View {
    let controller: ApplicationController

    @State private var isTesting = false
    @State private var lastCheckResult: TranslationConnectivityCheckResult?

    private var config: TranslationEngineConfiguration {
        _ = controller.pluginSettingsRevision
        return controller.translateEngineConfiguration
    }

    private var selectedEngine: TranslationEngineID {
        config.primaryEngine
    }

    var body: some View {
        let currentConfig = config
        VStack(alignment: .leading, spacing: 16) {
            generalSection(config: currentConfig)
            enginesSection(config: currentConfig)
        }
    }

    // MARK: - Section 1: General & Privacy Guard

    private func generalSection(config: TranslationEngineConfiguration) -> some View {
        let preferZH = OfflineTranslationFormatter.prefersChineseUI { controller.text($0) }
        let autoLabel = controller.text("plugin.translate.lang.auto")
        let targetOptions = OfflineTranslationLanguagePreset.allCases
        let targetTitles = targetOptions.map {
            OfflineTranslationFormatter.localizedLanguageName(
                for: $0.rawValue,
                preferChinese: preferZH,
                autoLabel: autoLabel
            )
        }
        let currentTargetCode = controller.translateDefaultTargetLanguage

        return VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(controller.text("plugin.translate.settings.section"), showsRule: true)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Text(controller.text("plugin.translate.settings.defaultTarget"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink)
                    Spacer(minLength: 8)
                    JadeDropdown(
                        label: controller.text("plugin.translate.settings.defaultTarget"),
                        value: Binding(
                            get: {
                                OfflineTranslationFormatter.localizedLanguageName(
                                    for: currentTargetCode,
                                    preferChinese: preferZH,
                                    autoLabel: autoLabel
                                )
                            },
                            set: { picked in
                                if let match = targetOptions.first(where: {
                                    OfflineTranslationFormatter.localizedLanguageName(
                                        for: $0.rawValue,
                                        preferChinese: preferZH,
                                        autoLabel: autoLabel
                                    ) == picked
                                }) {
                                    controller.setTranslateDefaultTargetLanguage(match.rawValue)
                                }
                            }
                        ),
                        options: targetTitles,
                        height: 32,
                        radius: 16,
                        fontSize: 12.5,
                        fixedWidth: 168
                    )
                }

                JadeDivider()

                HStack(spacing: 12) {
                    Text(controller.text("plugin.translate.settings.outputMode"))
                        .font(JadeTypography.label)
                        .foregroundStyle(JadePalette.ink)
                    Spacer(minLength: 8)
                    JadeSegmentedControl(
                        titles: [
                            controller.text("plugin.translate.output.translatedOnly"),
                            controller.text("plugin.translate.output.bilingual")
                        ],
                        selection: Binding(
                            get: { controller.translateDefaultOutputMode == .bilingual ? 1 : 0 },
                            set: { idx in
                                controller.setTranslateDefaultOutputMode(idx == 1 ? .bilingual : .translatedOnly)
                            }
                        ),
                        style: .gem,
                        height: 30,
                        fontSize: 12,
                        maxWidth: 210
                    )
                }

                JadeDivider()

                SettingsToggleCardRow(
                    title: controller.text("plugin.translate.settings.autoCopy"),
                    isOn: Binding(
                        get: { controller.translateAutoCopyEnabled },
                        set: { controller.setTranslateAutoCopyEnabled($0) }
                    )
                )

                JadeDivider()

                SettingsToggleCardRow(
                    title: controller.text("settings.translate.fallbackOffline"),
                    isOn: Binding(
                        get: { config.fallbackToAppleOffline },
                        set: { next in updateConfig { $0.fallbackToAppleOffline = next } }
                    )
                )

                JadeDivider()

                SettingsToggleCardRow(
                    title: controller.text("settings.translate.blockSensitiveCloud"),
                    isOn: Binding(
                        get: { config.blockSensitiveContentFromCloud },
                        set: { next in updateConfig { $0.blockSensitiveContentFromCloud = next } }
                    )
                )
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    // MARK: - Section 2: Multi-Engine Selector & Per-Engine Configuration

    private func enginesSection(config: TranslationEngineConfiguration) -> some View {
        let engine = config.primaryEngine
        return VStack(alignment: .leading, spacing: 10) {
            JadeSectionHeader(controller.text("settings.translate.enginesSection"), showsRule: true)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    ForEach(TranslationEngineID.allCases) { item in
                        let isActive = item == engine
                        let icon = JadeIconName.resolve(item.iconName, fallback: .translateText)
                        JadePill(
                            controller.text(item.displayNameKey),
                            icon: icon,
                            selected: isActive,
                            material: isActive ? nil : icon.semanticMaterial,
                            height: 32,
                            horizontalPadding: 11
                        ) {
                            lastCheckResult = nil
                            updateConfig { $0.primaryEngine = item }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 11) {
                    engineDetailFields(engine: engine, config: config)

                    JadeDivider()

                    HStack(spacing: 10) {
                        if isTesting {
                            JadeSpinner(size: 14)
                        }
                        JadePill(
                            controller.text("settings.translate.testConnection"),
                            icon: .bolt,
                            emphasis: .soft,
                            height: 30,
                            horizontalPadding: 12
                        ) {
                            runConnectivityTest(engine: engine, config: config)
                        }
                        .disabled(isTesting)

                        if let result = lastCheckResult, result.engineID == engine {
                            if result.succeeded {
                                StatusBadge(
                                    kind: .succeeded,
                                    text: "\(result.sampleOutput ?? "OK") · \(result.latencyMs) ms"
                                )
                            } else {
                                StatusBadge(
                                    kind: .error,
                                    text: result.errorMessage ?? controller.text("capture.vision.translation.failed")
                                )
                            }
                        }

                        Spacer(minLength: 4)

                        if engine == .appleOffline {
                            JadePill(
                                controller.text("plugin.translate.action.languageSettings"),
                                icon: .settings,
                                emphasis: .soft,
                                height: 30,
                                horizontalPadding: 10
                            ) {
                                LiveOfflineTranslationService.openSystemLanguageSettings()
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .jadeSurface(.inset, radius: 12)
            }
            .padding(14)
            .jadeSurface(.card, radius: 16)
        }
    }

    @ViewBuilder
    private func engineDetailFields(
        engine: TranslationEngineID,
        config: TranslationEngineConfiguration
    ) -> some View {
        switch engine {
        case .appleOffline:
            HStack(spacing: 8) {
                JadeTagPill(
                    title: controller.text("settings.translate.badge.localOffline"),
                    material: .celadonJade,
                    emphasis: .soft
                )
                Spacer(minLength: 0)
            }

        case .google:
            HStack(spacing: 12) {
                Text(controller.text("settings.translate.channel"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 8)
                JadeSegmentedControl(
                    titles: [
                        controller.text("settings.translate.google.official"),
                        controller.text("settings.translate.google.keyless")
                    ],
                    selection: Binding(
                        get: { config.googleChannel == .keylessWeb ? 1 : 0 },
                        set: { idx in
                            updateConfig { $0.googleChannel = idx == 1 ? .keylessWeb : .officialAPIKey }
                        }
                    ),
                    style: .gem,
                    height: 30,
                    fontSize: 12,
                    maxWidth: 230
                )
            }
            if config.googleChannel == .officialAPIKey {
                secretRow(key: TranslationSecretKey.googleAPIKey)
            } else {
                HStack(spacing: 8) {
                    JadeTagPill(
                        title: controller.text("settings.translate.badge.keylessRateLimit"),
                        material: .amberHoney,
                        emphasis: .soft
                    )
                    Spacer(minLength: 0)
                }
            }

        case .microsoft:
            HStack(spacing: 12) {
                Text(controller.text("settings.translate.channel"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 8)
                JadeSegmentedControl(
                    titles: [
                        controller.text("settings.translate.microsoft.azure"),
                        controller.text("settings.translate.microsoft.edge")
                    ],
                    selection: Binding(
                        get: { config.microsoftChannel == .edgeKeyless ? 1 : 0 },
                        set: { idx in
                            updateConfig { $0.microsoftChannel = idx == 1 ? .edgeKeyless : .azureOfficial }
                        }
                    ),
                    style: .gem,
                    height: 30,
                    fontSize: 12,
                    maxWidth: 230
                )
            }
            if config.microsoftChannel == .azureOfficial {
                secretRow(key: TranslationSecretKey.microsoftAPIKey)
                labeledField(
                    title: controller.text("settings.translate.microsoft.region"),
                    placeholder: "global / eastasia",
                    monospaced: true,
                    text: Binding(
                        get: { config.microsoftRegion },
                        set: { next in updateConfig { $0.microsoftRegion = next } }
                    )
                )
            } else {
                HStack(spacing: 8) {
                    JadeTagPill(
                        title: controller.text("settings.translate.badge.keylessRateLimit"),
                        material: .amberHoney,
                        emphasis: .soft
                    )
                    Spacer(minLength: 0)
                }
            }

        case .openAICompatible:
            HStack(spacing: 6) {
                Text(controller.text("settings.translate.presets"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                presetPill("OpenAI") {
                    updateConfig {
                        $0.openAIBaseURL = "https://api.openai.com/v1"
                        $0.openAIModel = "gpt-4o-mini"
                    }
                }
                presetPill("DeepSeek") {
                    updateConfig {
                        $0.openAIBaseURL = "https://api.deepseek.com/v1"
                        $0.openAIModel = "deepseek-chat"
                    }
                }
                presetPill("Gemini") {
                    updateConfig {
                        $0.openAIBaseURL = "https://generativelanguage.googleapis.com/v1beta/openai"
                        $0.openAIModel = "gemini-2.5-flash"
                    }
                }
                presetPill("Ollama") {
                    updateConfig {
                        $0.openAIBaseURL = "http://127.0.0.1:11434/v1"
                        $0.openAIModel = "qwen2.5:7b"
                    }
                }
                Spacer(minLength: 0)
            }
            labeledField(
                title: controller.text("settings.translate.openAI.baseURL"),
                placeholder: TranslationEngineConfiguration.defaultOpenAIBaseURL,
                monospaced: true,
                text: Binding(
                    get: { config.openAIBaseURL },
                    set: { next in updateConfig { $0.openAIBaseURL = next } }
                )
            )
            labeledField(
                title: controller.text("settings.translate.openAI.model"),
                placeholder: TranslationEngineConfiguration.defaultOpenAIModel,
                monospaced: true,
                text: Binding(
                    get: { config.openAIModel },
                    set: { next in updateConfig { $0.openAIModel = next } }
                )
            )
            labeledField(
                title: controller.text("settings.translate.openAI.prompt"),
                placeholder: controller.text("settings.translate.openAI.promptPlaceholder"),
                monospaced: false,
                text: Binding(
                    get: { config.openAISystemPrompt },
                    set: { next in updateConfig { $0.openAISystemPrompt = next } }
                )
            )
            secretRow(key: TranslationSecretKey.openAIAPIKey)

        case .customHTTP:
            HStack(spacing: 6) {
                Text(controller.text("settings.translate.presets"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.secondaryInk)
                presetPill("DeepLX") {
                    updateConfig {
                        $0.customHTTPURL = "http://127.0.0.1:1188/translate"
                        $0.customHTTPMethod = .post
                        $0.customHTTPBodyTemplate = TranslationEngineConfiguration.defaultCustomBodyTemplate
                        $0.customHTTPResponsePath = "data"
                    }
                }
                presetPill("LibreTranslate") {
                    updateConfig {
                        $0.customHTTPURL = "http://127.0.0.1:5000/translate"
                        $0.customHTTPMethod = .post
                        $0.customHTTPBodyTemplate = #"{"q":"{{text}}","source":"{{source}}","target":"{{target}}","format":"text"}"#
                        $0.customHTTPResponsePath = "translatedText"
                    }
                }
                Spacer(minLength: 0)
            }
            labeledField(
                title: controller.text("settings.translate.custom.url"),
                placeholder: "https://example.com/translate",
                monospaced: true,
                text: Binding(
                    get: { config.customHTTPURL },
                    set: { next in updateConfig { $0.customHTTPURL = next } }
                )
            )
            HStack(spacing: 12) {
                Text(controller.text("settings.translate.custom.method"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.ink)
                Spacer(minLength: 8)
                JadeSegmentedControl(
                    titles: ["POST", "GET"],
                    selection: Binding(
                        get: { config.customHTTPMethod == .get ? 1 : 0 },
                        set: { idx in
                            updateConfig { $0.customHTTPMethod = idx == 1 ? .get : .post }
                        }
                    ),
                    style: .gem,
                    height: 28,
                    fontSize: 11.5,
                    maxWidth: 140
                )
            }
            labeledField(
                title: controller.text("settings.translate.custom.headers"),
                placeholder: #"{"X-Api-Key":"{{secret:custom_api_key}}"}"#,
                monospaced: true,
                text: Binding(
                    get: { config.customHTTPHeadersJSON },
                    set: { next in updateConfig { $0.customHTTPHeadersJSON = next } }
                )
            )
            if config.customHTTPMethod != .get {
                labeledField(
                    title: controller.text("settings.translate.custom.bodyTemplate"),
                    placeholder: TranslationEngineConfiguration.defaultCustomBodyTemplate,
                    monospaced: true,
                    text: Binding(
                        get: { config.customHTTPBodyTemplate },
                        set: { next in updateConfig { $0.customHTTPBodyTemplate = next } }
                    )
                )
            }
            labeledField(
                title: controller.text("settings.translate.custom.responsePath"),
                placeholder: "data / translatedText / translations[0].text",
                monospaced: true,
                text: Binding(
                    get: { config.customHTTPResponsePath },
                    set: { next in updateConfig { $0.customHTTPResponsePath = next } }
                )
            )
            secretRow(key: TranslationSecretKey.customAPIKey)
        }
    }

    // MARK: - Reusable Compact Rows

    private func secretRow(key: String) -> some View {
        SettingsSecretFieldRow(
            controller: controller,
            pluginID: BuiltInPluginID.translate,
            field: PluginSettingField(
                id: key,
                titleKey: "settings.translate.apiKey",
                control: .secret(placeholderKey: "settings.translate.apiKeyPlaceholder")
            ),
            placeholderKey: "settings.translate.apiKeyPlaceholder"
        )
        .id("secret.\(key)")
    }

    private func labeledField(
        title: String,
        placeholder: String,
        monospaced: Bool,
        text: Binding<String>
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(JadeTypography.label)
                .foregroundStyle(JadePalette.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            JadeTextField(
                placeholder: placeholder,
                text: text,
                monospaced: monospaced,
                height: 32,
                clearLabel: controller.text("component.search.clear")
            )
            .frame(maxWidth: 320)
        }
    }

    private func presetPill(_ title: String, action: @escaping () -> Void) -> some View {
        JadePill(title, emphasis: .soft, height: 24, horizontalPadding: 9, action: action)
    }

    private func updateConfig(_ mutate: (inout TranslationEngineConfiguration) -> Void) {
        var next = config
        mutate(&next)
        controller.updateTranslateEngineConfiguration(next)
    }

    private func runConnectivityTest(engine: TranslationEngineID, config: TranslationEngineConfiguration) {
        guard !isTesting else { return }
        isTesting = true
        lastCheckResult = nil
        Task { @MainActor in
            let result = await controller.testTranslateEngineConnection(for: engine, configuration: config)
            lastCheckResult = result
            isTesting = false
        }
    }
}
