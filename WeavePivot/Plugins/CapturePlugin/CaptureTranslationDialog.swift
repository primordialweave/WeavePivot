import SwiftUI
import WeaveDesignSystem
import WeaveMediaUI
import WeavePluginKit
import WeaveServices

struct CaptureTranslationDialog: View {
    let text: String
    let initialOutcome: CaptureOfflineTranslationOutcome?
    let initialEngineID: TranslationEngineID?
    let localize: (String) -> String
    let onSaveToDesk: (@MainActor (String) async -> Bool)?
    let onClose: @MainActor () -> Void

    init(
        text: String,
        initialOutcome: CaptureOfflineTranslationOutcome?,
        initialEngineID: TranslationEngineID? = nil,
        localize: @escaping (String) -> String,
        onSaveToDesk: (@MainActor (String) async -> Bool)? = nil,
        onClose: @escaping @MainActor () -> Void
    ) {
        self.text = text
        self.initialOutcome = initialOutcome
        self.initialEngineID = initialEngineID
        self.localize = localize
        self.onSaveToDesk = onSaveToDesk
        self.onClose = onClose
    }

    var body: some View {
        JadeOfflineTranslationDialog(
            text: text,
            initialOutcome: initialOutcome,
            initialEngineID: initialEngineID,
            autoTranslateOnAppear: initialOutcome == nil,
            localize: localize,
            onCopy: { result in
                CaptureCoordinator.defaultTextPasteboardWrite(result)
                JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
            },
            onSaveToDesk: onSaveToDesk,
            onClose: onClose
        )
    }

    @MainActor
    static func openLanguageSettings() {
        LiveOfflineTranslationService.openSystemLanguageSettings()
    }
}
