import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

extension ClipboardSmartGroup {
    var jadeIcon: JadeIconName {
        switch self {
        case .today: .clock
        case .code: .code
        case .color: .palette
        case .link: .link
        case .email: .mail
        }
    }
}

public enum ClipboardFilterChip: Hashable, Sendable {
    case all
    case kind(AssetKind)
    case pinned
}

enum ClipboardTextEditorMode: Identifiable {
    case createSnippet
    case editAsset(WeaveAsset)

    var id: String {
        switch self {
        case .createSnippet: "create-snippet"
        case .editAsset(let asset): "edit-\(asset.id.uuidString)"
        }
    }
}

struct ClipboardSourceExclusion: Identifiable {
    let id: String
    let name: String
}

enum ClipboardBoardEditorMode: Identifiable {
    case create
    case edit(ClipboardPinboard)

    var id: String {
        switch self {
        case .create: "create-board"
        case .edit(let board): "edit-board-\(board.id.uuidString)"
        }
    }
}

struct ClipboardTemplateFillTarget: Identifiable {
    let id = UUID()
    let asset: WeaveAsset
    let fields: [SnippetTemplateField]
    let allowDirectPaste: Bool
}

/// Searches and previews clipboard records with unified 3-column Jade layout (`15.6% / .infinity / 26.4%`).
public struct ClipboardHubView: View {
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.jadeTypography) var jadeTypography
    @Environment(\.jadeWarmTabActivity) var warmTabActivity

    @Bindable var store: ClipboardStore
    let localize: (String) -> String
    let onSendToFlow: (@MainActor (Set<UUID>) -> Void)?
    let matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])?
    let onRunFlowForAssets: (@MainActor (UUID, Set<UUID>) -> Void)?
    let onExcludeSource: (@MainActor (String) -> Bool)?
    let onOpenAssetWindow: (@MainActor (WeaveAsset) -> Void)?
    let openAssetWindowIDs: (@MainActor () -> Set<UUID>)?

    @State var pendingClear: PendingClear?
    @State var pendingRemovalIDs: Set<UUID>?
    @State var errorNotice: ClipboardErrorNotice?
    @State var dismissedMissingCount: Int? = nil
    @State private var missingScanTask: Task<Void, Never>?
    @State private var lastMissingScanUptime: TimeInterval = 0

    struct PendingClear: Identifiable {
        let id = UUID()
        let filter: ClipboardHistoryRemoval
        let scopeTitle: String
        let count: Int
    }

    struct ClipboardErrorNotice: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    @State var sourceExclusion: ClipboardSourceExclusion?
    @State var confirmSourceHistoryRemoval = false
    @State var sourceHistoryCount: Int?
    @State var showsAllSources = false
    @State var selectedAssetID: UUID?
    @State var selectedAssetIDs: Set<UUID> = []
    @State var hoveredRowID: UUID?
    @State var isInspectorPeeking = false
    @State var focusedBundleFilePath: String?
    @State var copiedAssetID: UUID?
    @State var copiedAsPlainText = false
    @State var transientFeedbackKey: String?
    @State var previewSheetAsset: WeaveAsset?
    @State var translationSourceText: String?
    @State var editorMode: ClipboardTextEditorMode?
    @State var editorDraftText: String = ""
    @State var editorPinSnippet: Bool = true
    @State var showingCustomMergeSheet = false
    @State var customMergeSeparator: String = " | "
    @State var boardEditorMode: ClipboardBoardEditorMode?
    @State var boardNameDraft: String = ""
    @State var boardIconDraft: String = "bookmark"
    @State var boardMaterialDraft: String = "celadonJade"
    @State var templateFillTarget: ClipboardTemplateFillTarget?
    @State var templateFieldValues: [String: String] = [:]
    @State var aliasDraft: String = ""
    @State var newTagDraft: String = ""
    @State var cachedInspectorAssetID: UUID?
    @State var cachedInspectorHint: AssetContextHint?
    @State var cachedInspectorSourceInfo: SourceAppInfo?
    @State var hydratedItemLimit: Int = Self.listHydrationPlan.initialCount
    @State var morphCoordinator: JadeGridListMorphCoordinator
    @State var cardChoreography = JadeCardChoreographyCoordinator<UUID>()
    @State var tabCascadeWave = JadeSimpleCascadeWave()
    @FocusState var isHistoryFocused: Bool

    static let listHydrationPlan = JadeProgressiveHydrationPlan(
        initialCount: 16,
        batchSize: 16,
        initialDelayMilliseconds: 260,
        batchIntervalMilliseconds: 20
    )

    static let gridHydrationPlan = JadeProgressiveHydrationPlan(
        initialCount: 18,
        batchSize: 18,
        initialDelayMilliseconds: 260,
        batchIntervalMilliseconds: 20
    )

    public init(
        store: ClipboardStore,
        onSendToFlow: (@MainActor (Set<UUID>) -> Void)? = nil,
        matchingFlowsForAssets: (@MainActor ([WeaveAsset]) -> [FlowQuickRunDescriptor])? = nil,
        onRunFlowForAssets: (@MainActor (UUID, Set<UUID>) -> Void)? = nil,
        onExcludeSource: (@MainActor (String) -> Bool)? = nil,
        onOpenAssetWindow: (@MainActor (WeaveAsset) -> Void)? = nil,
        openAssetWindowIDs: (@MainActor () -> Set<UUID>)? = nil,
        localize: @escaping (String) -> String
    ) {
        self.store = store
        self._morphCoordinator = State(
            initialValue: JadeGridListMorphCoordinator(initialIsList: store.viewMode == .list)
        )
        self.onSendToFlow = onSendToFlow
        self.matchingFlowsForAssets = matchingFlowsForAssets
        self.onRunFlowForAssets = onRunFlowForAssets
        self.onExcludeSource = onExcludeSource
        self.onOpenAssetWindow = onOpenAssetWindow
        self.openAssetWindowIDs = openAssetWindowIDs
        self.localize = localize
    }

    var displayedItems: [WeaveAsset] {
        store.displayedItems
    }

    var selectedAsset: WeaveAsset? {
        let items = displayedItems
        if let selectedAssetID, let index = store.displayedIndexByID[selectedAssetID] {
            return items[index]
        }
        return items.first
    }

    var multiSelectedAssets: [WeaveAsset] {
        displayedItems.filter { selectedAssetIDs.contains($0.id) }
    }

    var hasActiveFilter: Bool {
        store.pinnedOnly || store.selectedKind != nil || store.selectedSourceBundleID != nil ||
            store.followFrontmostApp ||
            store.selectedSmartGroup != nil || !store.selectedTags.isEmpty || store.selectedBoardID != nil ||
            !store.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var kindRows: [(kind: AssetKind, icon: JadeIconName, title: String)] {
        [
            (.text, .text, localize("clipboard.filter.text")),
            (.image, .image, localize("clipboard.filter.image")),
            (.file, .files, localize("clipboard.filter.file"))
        ]
    }

    var dropdownFilterTitle: String {
        if store.pinnedOnly { return localize("clipboard.filter.pinned") }
        if let kind = store.selectedKind { return filterTitle(for: kind) }
        return localize("clipboard.filter.all")
    }

    public var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: JadeLayout.columnSpacing) {
                libraryColumn
                    .frame(width: geometry.size.width * JadeLayout.leadingColumnRatio)
                    .frame(maxHeight: .infinity)
                    .jadeStageReveal(wave: tabCascadeWave, layer: .chrome)
                historyColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                inspectorColumn
                    .frame(width: geometry.size.width * JadeLayout.trailingColumnRatio)
                    .frame(maxHeight: .infinity)
                    .jadeStageReveal(wave: tabCascadeWave, layer: .inspector)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .foregroundStyle(JadePalette.ink)
        .jadeSpacebarQuickLook(isEnabled: canTriggerSpacebarQuickLook) {
            guard let selectedAsset else { return }
            openQuickLook(for: selectedAsset)
        }
        .onAppear {
            store.refreshCaptureState()
            lastMissingScanUptime = ProcessInfo.processInfo.systemUptime
            Task { await store.scanMissingExternalReferences() }
        }
        .onJadeWarmTabActivation { active, kind in
            if active {
                if kind != .initialMount && !store.mistEnabled && !morphCoordinator.isMorphing && isEnabled {
                    tabCascadeWave.trigger(isTabEntry: true, reduceMotion: reduceMotion)
                }
                let now = ProcessInfo.processInfo.systemUptime
                guard lastMissingScanUptime <= 0 || (now - lastMissingScanUptime) >= 3.0 else { return }
                missingScanTask?.cancel()
                missingScanTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    guard !Task.isCancelled, warmTabActivity.isActive else { return }
                    let currentNow = ProcessInfo.processInfo.systemUptime
                    guard lastMissingScanUptime <= 0 || (currentNow - lastMissingScanUptime) >= 3.0 else { return }
                    lastMissingScanUptime = currentNow
                    await store.scanMissingExternalReferences()
                }
            } else {
                tabCascadeWave.snapSettled()
                cardChoreography.resetImmediately()
                missingScanTask?.cancel()
                missingScanTask = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            lastMissingScanUptime = 0
            guard warmTabActivity.isActive else { return }
            missingScanTask?.cancel()
            missingScanTask = Task { @MainActor in
                await JadeTransitionActivity.shared.waitUntilTransitionsSettle()
                guard !Task.isCancelled, warmTabActivity.isActive else { return }
                store.refreshCaptureState()
                await store.scanMissingExternalReferences()
            }
        }
        .onChange(of: store.missingExternalCount) { _, count in
            if count == 0 {
                dismissedMissingCount = nil
            }
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "123456789")) { press in
            let hasOpenModal = editorMode != nil
                || boardEditorMode != nil
                || templateFillTarget != nil
                || pendingClear != nil
                || errorNotice != nil
                || sourceExclusion != nil
                || previewSheetAsset != nil
                || translationSourceText != nil
                || showingCustomMergeSheet
            guard !store.mistEnabled,
                  !hasOpenModal,
                  press.modifiers.contains(.command),
                  let firstChar = press.characters.first,
                  let num = Int(String(firstChar)),
                  (1...9).contains(num) else {
                return .ignored
            }
            let idx = num - 1
            guard idx < displayedItems.count else { return .ignored }
            let formatOverride: Bool? = press.modifiers.contains(.shift) ? !store.settings.clipboardPrefersPlainText : nil
            copy(displayedItems[idx], plainTextOnly: formatOverride)
            return .handled
        }
        .onChange(of: selectedAsset?.id, initial: true) { _, id in
            selectedAssetID = id
            isInspectorPeeking = false
            aliasDraft = selectedAsset?.customAlias ?? ""
            newTagDraft = ""
            store.clearSmartSuggestion()
            refreshInspectorCache(for: selectedAsset)
            if let selectedAsset {
                store.ensureThumbnail(for: selectedAsset)
            }
        }
        .onChange(of: store.mistEnabled) { _, enabled in
            if !enabled, hoveredRowID != nil {
                hoveredRowID = nil
            }
            refreshInspectorCache(for: selectedAsset)
        }
        .onChange(of: isInspectorPeeking) { _, peeking in
            if peeking, store.mistEnabled, cachedInspectorSourceInfo == nil {
                refreshInspectorCache(for: selectedAsset, forceUnmasked: true)
            }
        }
        .onChange(of: store.itemsVersion) { _, _ in
            let validKeys = store.displayedIndexByID
            if !selectedAssetIDs.isEmpty {
                selectedAssetIDs = selectedAssetIDs.filter { validKeys[$0] != nil }
            }
            refreshInspectorCache(for: selectedAsset)
        }
        .task(id: copiedAssetID) {
            guard copiedAssetID != nil else { return }
            try? await Task.sleep(for: .seconds(0.95))
            guard !Task.isCancelled else { return }
            copiedAssetID = nil
            transientFeedbackKey = nil
        }
        .jadeModal(
            isPresented: Binding(
                get: { pendingRemovalIDs != nil },
                set: { if !$0 { pendingRemovalIDs = nil } }
            )
        ) {
            let count = pendingRemovalIDs?.count ?? 0
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: localize("clipboard.remove.confirmTitle"),
                    scopeSummary: count > 1
                        ? String(format: localize("clipboard.remove.confirmScopeCount"), count)
                        : localize("clipboard.remove.confirmScope"),
                    externalFilesNotice: localize("component.confirm.externalSafe"),
                    confirmTitle: localize("clipboard.action.delete"),
                    cancelTitle: localize("component.action.cancel")
                ),
                safeCancelFocus: true,
                onCancel: { pendingRemovalIDs = nil },
                onConfirm: {
                    let ids = pendingRemovalIDs ?? []
                    pendingRemovalIDs = nil
                    selectedAssetIDs.subtract(ids)
                    Task { await store.removeBatch(ids) }
                }
            )
            .padding(16)
        }
        .jadeModal(item: $pendingClear) { request in
            let scopeKey = request.filter == .unpinned ? "clipboard.clear.scopeCount" : "clipboard.clear.scopeCountWithPinned"
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: request.scopeTitle,
                    scopeSummary: String(format: localize(scopeKey), request.count),
                    externalFilesNotice: localize("clipboard.clear.preserveDesk"),
                    confirmTitle: localize("clipboard.clear.confirmAction"),
                    cancelTitle: localize("component.action.cancel")
                ),
                safeCancelFocus: true,
                onCancel: { pendingClear = nil },
                onConfirm: {
                    pendingClear = nil
                    Task {
                        await store.clearClipboardHistory(matching: request.filter)
                        if store.historyClearFailed {
                            errorNotice = ClipboardErrorNotice(
                                title: localize("clipboard.clear"),
                                message: localize("clipboard.clear.incomplete")
                            )
                        }
                    }
                }
            )
            .padding(16)
        }
        .jadeModal(item: $errorNotice) { notice in
            JadeAlertDialog(
                tone: .warning,
                title: notice.title,
                message: notice.message,
                confirmTitle: localize("component.action.confirm"),
                onConfirm: { errorNotice = nil }
            )
        }
        .jadeModal(item: $sourceExclusion) { source in
            sourceExclusionSheet(source)
        }
        .jadeModal(
            isPresented: Binding(
                get: { translationSourceText != nil && !store.mistEnabled },
                set: { if !$0 { translationSourceText = nil } }
            ),
            onDismiss: { translationSourceText = nil }
        ) {
            if let text = translationSourceText {
                JadeOfflineTranslationDialog(
                    text: text,
                    autoTranslateOnAppear: true,
                    localize: localize,
                    onCopy: { translated in
                        if store.copyText(translated) {
                            JadeToastPresenter.shared.show(localize("clipboard.copied"), tone: .success)
                        }
                    },
                    onSaveToDesk: { translated in
                        await store.saveTextToDesk(translated, title: localize("capture.vision.translate")) != nil
                    },
                    onClose: { translationSourceText = nil }
                )
            }
        }
        .onChange(of: store.mistEnabled) { _, enabled in
            if enabled {
                pendingRemovalIDs = nil
                sourceExclusion = nil
                boardEditorMode = nil
                boardNameDraft = ""
                templateFillTarget = nil
                templateFieldValues = [:]
                focusedBundleFilePath = nil
                editorMode = nil
                editorDraftText = ""
                aliasDraft = ""
                newTagDraft = ""
                previewSheetAsset = nil
                translationSourceText = nil
                showingCustomMergeSheet = false
                isInspectorPeeking = false
                cardChoreography.resetImmediately()
            }
        }
        .onChange(of: selectedAssetID) { _, _ in
            focusedBundleFilePath = nil
        }
        .jadeModal(item: $previewSheetAsset) { asset in
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    JadeGlyph(store.mistEnabled ? .mistVeil : JadeIconName.forAsset(asset), size: 32)
                    Text(filterTitle(for: asset.kind))
                        .font(JadeTypography.panelTitle)
                    Spacer()
                    JadePill(localize("component.action.close"), emphasis: .regular, height: 34) {
                        previewSheetAsset = nil
                    }
                    .keyboardShortcut(.cancelAction)
                }
                inspectorPreview(for: asset, height: 240, isMasked: store.mistEnabled)
            }
            .padding(22)
            .frame(width: 530)
            .foregroundStyle(JadePalette.ink)
            .onKeyPress(.space) {
                previewSheetAsset = nil
                return .handled
            }
        }
        .jadeModal(item: $editorMode) { mode in
            snippetEditorSheet(for: mode)
        }
        .jadeModal(isPresented: $showingCustomMergeSheet) {
            customMergeSeparatorSheet
        }
        .jadeModal(item: $boardEditorMode) { mode in
            pinboardEditorSheet(for: mode)
        }
        .jadeModal(item: $templateFillTarget) { target in
            templateFillSheet(for: target)
        }
    }

    // MARK: - Helpers

    func beginEditing(_ asset: WeaveAsset, initialText: String) {
        editorDraftText = initialText
        editorMode = .editAsset(asset)
    }

    func runTransform(_ kind: TextTransformKind, on asset: WeaveAsset, replaceInPlace: Bool) {
        Task {
            if await store.applyTransform(kind, to: asset, replaceInPlace: replaceInPlace) != nil {
                transientFeedbackKey = "clipboard.copied"
                copiedAssetID = asset.id
            }
        }
    }

    func ocrActionTitle(for asset: WeaveAsset, busy: Bool) -> String {
        if busy {
            return localize("clipboard.ocr.running")
        }
        return asset.ocrText == nil
            ? localize("clipboard.action.extractOCR")
            : localize("clipboard.ocr.copyRecognized")
    }

    func runOCR(for asset: WeaveAsset) {
        Task {
            let outcome = await store.copyImageText(asset)
            let successKey: String
            switch outcome {
            case .copiedText:
                successKey = "capture.ocr.copied"
            case .copiedBarcode:
                successKey = "clipboard.ocr.copiedBarcode"
            case .noText:
                JadeToastPresenter.shared.show(localize("clipboard.ocr.noText"), tone: .info)
                return
            case .recognitionFailed:
                JadeToastPresenter.shared.show(localize("clipboard.ocr.failed"), tone: .error)
                return
            case .copyFailed:
                JadeToastPresenter.shared.show(localize("clipboard.copyFailed"), tone: .error)
                return
            case .unavailable:
                return
            }
            transientFeedbackKey = successKey
            copiedAssetID = asset.id
            JadeToastPresenter.shared.show(localize(successKey), duration: 1.2)
        }
    }

    func openQuickLook(for asset: WeaveAsset) {
        guard !store.mistEnabled else { return }
        Task {
            let opened = await store.previewWithQuickLook(asset)
            if !opened {
                previewSheetAsset = asset
            }
        }
    }

    func moveSelection(by offset: Int) -> KeyPress.Result {
        guard let selectedAsset, let index = displayedItems.firstIndex(where: { $0.id == selectedAsset.id }) else {
            return .ignored
        }
        let nextIndex = min(max(index + offset, 0), displayedItems.count - 1)
        let nextID = displayedItems[nextIndex].id
        selectedAssetID = nextID
        selectedAssetIDs = [nextID]
        return .handled
    }

    func copy(
        _ asset: WeaveAsset,
        plainTextOnly: Bool? = nil,
        allowDirectPaste: Bool = true,
        expandTemplate: Bool = true
    ) {
        selectedAssetID = asset.id
        if expandTemplate, !store.mistEnabled, let raw = asset.readableText {
            let fields = ClipboardSnippetTemplateEngine.extractInputFields(from: raw)
            if !fields.isEmpty {
                var defaults: [String: String] = [:]
                for field in fields { defaults[field.key] = field.defaultValue }
                templateFieldValues = defaults
                templateFillTarget = ClipboardTemplateFillTarget(
                    asset: asset,
                    fields: fields,
                    allowDirectPaste: allowDirectPaste
                )
                return
            }
        }
        executeCopy(
            asset,
            plainTextOnly: plainTextOnly,
            allowDirectPaste: allowDirectPaste,
            expandTemplate: expandTemplate,
            templateInputs: [:]
        )
    }

    func executeCopy(
        _ asset: WeaveAsset,
        plainTextOnly: Bool?,
        allowDirectPaste: Bool,
        expandTemplate: Bool,
        templateInputs: [String: String]
    ) {
        let asPlainText = asset.usesPlainTextForClipboardCopy(
            defaultPreference: store.settings.clipboardPrefersPlainText,
            override: plainTextOnly
        )
        Task {
            let outcome = await store.pasteOrCopy(
                asset,
                plainTextOnly: plainTextOnly,
                yieldFocus: allowDirectPaste,
                allowDirectPaste: allowDirectPaste,
                expandTemplate: expandTemplate,
                templateInputs: templateInputs
            )
            guard let feedbackKey = outcome.successMessageKey(plainTextOnly: asPlainText) else {
                if outcome.failureMessageKey != nil {
                    copiedAssetID = nil
                    showCopyFeedback(outcome)
                }
                return
            }
            copiedAsPlainText = asPlainText
            transientFeedbackKey = feedbackKey
            copiedAssetID = asset.id
        }
    }

    func mergeAndCopy(_ assets: [WeaveAsset], separator: String, allowDirectPaste: Bool = false) {
        Task {
            if let outcome = await store.mergeAndCopy(
                assets, separator: separator, yieldFocus: allowDirectPaste, allowDirectPaste: allowDirectPaste
            ) {
                showCopyFeedback(outcome)
            }
        }
    }

    func showCopyFeedback(_ outcome: DirectPasteOutcome) {
        if let failureKey = outcome.failureMessageKey {
            JadeToastPresenter.shared.show(localize(failureKey), tone: .error)
        } else if let successKey = outcome.successMessageKey() {
            JadeToastPresenter.shared.show(localize(successKey), duration: 1.2)
        }
    }

    func performUndo() {
        guard !store.mistEnabled else { return }
        if store.canUndoLastDelete {
            Task {
                let restored = await store.undoLastDelete()
                if restored > 0 {
                    JadeToastPresenter.shared.show(
                        String(format: localize("clipboard.toast.undoDelete"), restored),
                        duration: 1.4
                    )
                }
            }
        } else if store.canUndoLastTextEdit {
            Task {
                if await store.undoLastTextEdit() {
                    JadeToastPresenter.shared.show(localize("clipboard.toast.undoEdit"), duration: 1.2)
                }
            }
        }
    }

    func qrWebURL(for payload: String) -> URL? {
        guard let url = URL(string: payload),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    func truncatedQRLabel(_ payload: String) -> String {
        let singleLine = payload.replacingOccurrences(of: "\n", with: " ")
        return singleLine.count > 44 ? String(singleLine.prefix(43)) + "…" : singleLine
    }

    func copyQRPayload(_ payload: String, assetID: UUID) {
        if store.copyText(payload) {
            transientFeedbackKey = "clipboard.toast.qrCopied"
            copiedAssetID = assetID
            JadeToastPresenter.shared.show(localize("clipboard.toast.qrCopied"), duration: 1.2)
        }
    }

    func copyFilePaths(for asset: WeaveAsset) {
        let paths = asset.allExternalFilePaths
        guard !paths.isEmpty else { return }
        if store.copyText(paths.joined(separator: "\n")) {
            transientFeedbackKey = "clipboard.copied"
            copiedAssetID = asset.id
            JadeToastPresenter.shared.show(localize("clipboard.copied"), duration: 1.2)
        }
    }

    func performContextAction(_ hint: AssetContextHint) {
        switch hint {
        case .hexColor(_, let rgba):
            _ = store.copyText(AssetContextDetector.swiftUIColorSnippet(for: rgba))
        case .prettyJSON(let formatted):
            _ = store.copyText(formatted)
        case .webURL(let url):
            NSWorkspace.shared.open(url)
        }
    }

    func detectedHint(for asset: WeaveAsset) -> AssetContextHint? {
        guard asset.kind == .text || asset.kind == .link,
              let text = asset.readableText else {
            return nil
        }
        return AssetContextDetector.detect(in: text)
    }

    func filterTitle(for kind: AssetKind) -> String {
        switch kind {
        case .text: localize("clipboard.filter.text")
        case .image: localize("clipboard.filter.image")
        case .file: localize("clipboard.filter.file")
        case .link: localize("clipboard.filter.link")
        }
    }
}
