import AppKit
import SwiftUI
import WeaveDesignSystem

struct CaptureTranslationDialog: View {
    private struct Request: Equatable {
        let id = UUID()
        let source: String
        let target: String
    }

    let text: String
    let localize: (String) -> String
    let onClose: () -> Void

    @State private var source: String?
    @State private var target: String?
    @State private var languages: [String]
    @State private var request: Request?
    @State private var outcome: CaptureOfflineTranslationOutcome?

    init(
        text: String, initialOutcome: CaptureOfflineTranslationOutcome?,
        localize: @escaping (String) -> String, onClose: @escaping () -> Void
    ) {
        let pair = CaptureOfflineTranslationEngine.inferLanguagePair(for: text)
        self.text = text
        self.localize = localize
        self.onClose = onClose
        _source = State(initialValue: pair.sourceCode)
        _target = State(initialValue: pair.targetCode)
        _languages = State(initialValue: [pair.sourceCode, pair.targetCode])
        _outcome = State(initialValue: initialOutcome)
    }

    var body: some View {
        JadeSheetContainer(title: localize("capture.vision.translate"), icon: .translateText, minWidth: 400, idealWidth: 470) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    languagePicker("capture.vision.translation.source", selection: $source)
                    languagePicker("capture.vision.translation.target", selection: $target)
                }
                JadeScrollViewport {
                    result
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .frame(minHeight: 64, maxHeight: 220)
                .jadeSurface(.inset, radius: 12)
            }
        } footer: {
            JadePill(localize("component.action.cancel"), emphasis: .soft, height: 32, action: onClose)
                .keyboardShortcut(.cancelAction)
            Spacer()
            if case .languagePackNotInstalled = outcome {
                JadePill(localize("capture.vision.translation.openSettings"), icon: .settings, emphasis: .soft, height: 32) {
                    Self.openLanguageSettings()
                }
            }
            if case .translated(let result, _, _) = outcome {
                JadeIconButton(icon: .copy, title: localize("capture.action.copy"), size: 32) {
                    CaptureCoordinator.defaultTextPasteboardWrite(result)
                    JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                }
            }
            JadeBusyAction(title: localize("capture.vision.translate"), icon: .translateText, isBusy: request != nil) {
                guard let source, let target else { return }
                request = Request(source: source, target: target)
            }
            .disabled(source == nil || target == nil || source == target)
            .keyboardShortcut(.defaultAction)
        }
        .frame(width: 470)
        .task {
            let supported = await CaptureOfflineTranslationEngine.supportedLanguageCodes()
            guard !Task.isCancelled else { return }
            languages = Array(Set(languages).union(supported)).sorted {
                languageLabel($0).localizedStandardCompare(languageLabel($1)) == .orderedAscending
            }
        }
        .task(id: request) {
            guard let request else { return }
            let result = await CaptureOfflineTranslationEngine.translateStrictlyOffline(
                text, sourceCode: request.source, targetCode: request.target
            )
            guard !Task.isCancelled, self.request == request else { return }
            outcome = result
            self.request = nil
        }
        .onChange(of: source) { _, _ in clearResult() }
        .onChange(of: target) { _, _ in clearResult() }
        .accessibilityIdentifier("capture.translation.dialog")
    }

    private func languagePicker(_ labelKey: String, selection: Binding<String?>) -> some View {
        let label = localize(labelKey)
        return VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(JadeTypography.caption)
                .foregroundStyle(JadePalette.secondaryInk)
            JadeChoicePicker(
                label: label, choices: languages.map { JadeChoice(id: $0, title: languageLabel($0)) },
                selection: selection, placeholder: label
            )
        }
        .frame(maxWidth: 220)
    }

    @ViewBuilder private var result: some View {
        if request != nil {
            HStack(spacing: 8) {
                JadeSpinner(size: 14)
                Text(localize("capture.vision.translating"))
            }
            .font(JadeTypography.caption)
        } else {
            switch outcome {
            case .translated(let result, _, _):
                Text(result).textSelection(.enabled)
            case .languagePackNotInstalled:
                Text(localize("capture.vision.translation.packMissing"))
            case .unsupportedLanguagePair:
                Text(localize("capture.vision.translation.unsupported"))
            case .failed:
                Text(localize("capture.vision.translation.failed"))
            case nil:
                Text(text).textSelection(.enabled)
            }
        }
    }

    private func languageLabel(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }

    private func clearResult() {
        request = nil
        outcome = nil
    }

    static func openLanguageSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
