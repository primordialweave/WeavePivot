import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

extension ClipboardHubView {
    // MARK: - Right Inspector Column (`26.4%`)

    func refreshInspectorCache(for asset: WeaveAsset?, forceUnmasked: Bool = false) {
        guard let asset else {
            cachedInspectorAssetID = nil
            cachedInspectorHint = nil
            cachedInspectorSourceInfo = nil
            return
        }
        cachedInspectorAssetID = asset.id
        if store.mistEnabled && !forceUnmasked {
            cachedInspectorHint = nil
            cachedInspectorSourceInfo = nil
            return
        }
        cachedInspectorHint = detectedHint(for: asset)
        cachedInspectorSourceInfo = SourceAppMetadataResolver.shared.resolve(
            bundleID: asset.sourceBundleID,
            fallbackName: localize("app.name")
        )
    }

    var inspectorColumn: some View {
        let activeAsset = selectedAsset
        return VStack(alignment: .leading, spacing: 12) {
            if let asset = activeAsset {
                let cacheMatches = cachedInspectorAssetID == asset.id
                let contextHint: AssetContextHint? = cacheMatches ? cachedInspectorHint : nil
                let isMasked = store.mistEnabled && !isInspectorPeeking
                let sourceInfo = (cacheMatches ? cachedInspectorSourceInfo : nil)
                    ?? SourceAppInfo(bundleID: asset.sourceBundleID ?? "", displayName: localize("app.name"), icon: nil)

                HStack(spacing: 6) {
                    JadeGlyph(isMasked ? .mistVeil : JadeIconName.forAsset(asset), size: 38)
                    Text(filterTitle(for: asset.kind))
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    if !isMasked, let formatLabel = asset.richTextFormatLabel {
                        JadeTagPill(title: formatLabel, emphasis: .soft)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if !isMasked && asset.isMultiFileBundle {
                        JadeTagPill(
                            title: String(format: localize("clipboard.fileBundle.count"), asset.bundledFilePaths.count),
                            emphasis: .soft
                        )
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    Spacer(minLength: 4)
                    JadePill(
                        localize("detail.action.openWindow"),
                        icon: .openExternal,
                        height: 38,
                        horizontalPadding: 10
                    ) {
                        guard !store.mistEnabled else { return }
                        if let onOpenAssetWindow {
                            onOpenAssetWindow(asset)
                        } else {
                            previewSheetAsset = asset
                        }
                    }
                    .disabled(store.mistEnabled)
                }

                ZStack {
                    inspectorPreview(for: asset, height: 172, isMasked: isMasked)
                        .id(asset.id)
                        .transition(JadeStageChoreography.inspectorSwapTransition(reduceMotion: reduceMotion))
                }
                .animation(
                    JadeMotion.resolve(JadeMotion.interactive, reduceMotion: reduceMotion),
                    value: asset.id
                )
                .jadeWindowPortalAnchor(id: "clipboard.inspector.\(asset.id.uuidString)", cornerRadius: 14)
                .onHover { isInspectorPeeking = $0 }
                .task(id: "\(asset.id.uuidString)|\(asset.contentFingerprint)|\(store.mistEnabled)") {
                        guard !store.mistEnabled else { return }
                        store.ensureImageMetadata(for: asset)
                        if asset.isMultiFileBundle {
                            store.ensureBundleThumbnails(for: asset, limit: 12)
                        } else {
                            store.ensureThumbnail(for: asset)
                        }
                    }

                let scrollBleed = JadeFocusRingModifier<RoundedRectangle>.scrollViewportBleed(outset: 1.5)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !isMasked {
                            inspectorContextualBar(for: asset, contextHint: contextHint)
                            inspectorAliasAndTags(for: asset)
                        }

                        JadeSectionHeader(localize("detail.section.info"), showsRule: true)
                            .padding(.top, 2)

                        VStack(spacing: 0) {
                            JadeDetailRow(
                                title: localize("detail.field.name"),
                                value: isMasked ? MistShieldMask.fixedPlaceholder : asset.preferredDisplayTitle,
                                jadeIcon: .document
                            )
                            JadeDetailRow(title: localize("detail.field.type"), value: filterTitle(for: asset.kind), jadeIcon: .tag)
                            ClipboardInspectorSizeDetailRow(
                                store: store,
                                asset: asset,
                                isMasked: isMasked,
                                localize: localize
                            )
                            JadeDetailRow(title: localize("detail.field.time"), value: ClipboardStore.relativeTimeLabel(for: asset.updatedAt, localize: localize), jadeIcon: .clock)
                            JadeDetailRow(
                                title: localize("detail.field.source"),
                                value: isMasked ? MistShieldMask.fixedPlaceholder : sourceInfo.displayName,
                                jadeIcon: .sourceApp,
                                valueImage: isMasked ? nil : sourceInfo.icon
                            )
                        }
                    }
                    .padding(scrollBleed)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(-scrollBleed)
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(spacing: 10) {
                    JadeIcon(name: .clipboard, size: 36, style: .relief)
                    Text(localize("clipboard.empty.title"))
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if !store.mistEnabled && !store.availableTagCounts.isEmpty {
                JadeTagCloud(
                    title: localize("clipboard.tags.section"),
                    tags: store.availableTagCounts,
                    selectedTags: store.selectedTags,
                    clearTitle: localize("clipboard.tags.clearFilter"),
                    onToggleTag: { tag in
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            store.toggleTagFilter(tag)
                        }
                    },
                    onClearTags: {
                        withAnimation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion)) {
                            store.clearSelectedTags()
                        }
                    }
                )
            }

            if let asset = activeAsset {
                let copied = copiedAssetID == asset.id
                // Unified 5-button circular carved jade inspector action dock (hover shows JadeTooltip)
                JadeInspectorActionDock {
                    JadeCaptionAction(
                        icon: copied ? .check : .copy,
                        title: localize(
                            copied
                                ? (transientFeedbackKey ?? (copiedAsPlainText ? "clipboard.copiedPlainText" : "clipboard.copied"))
                                : "capture.action.copy"
                        ),
                        height: 36,
                        selected: copied,
                        showsTitle: false,
                        circular: true
                    ) {
                        copy(asset, allowDirectPaste: false)
                    }

                    JadeCaptionAction(
                        icon: asset.isPinnedInClipboard ? .pinFilled : .pin,
                        title: localize(asset.isPinnedInClipboard ? "component.asset.unpin" : "component.asset.pin"),
                        height: 36,
                        selected: asset.isPinnedInClipboard,
                        showsTitle: false,
                        circular: true
                    ) {
                        Task { await store.togglePin(asset) }
                    }

                    let inDesk = store.isInDesk(asset)
                    JadeCaptionAction(
                        icon: .saveToDesk,
                        title: localize(inDesk ? "island.result.collected" : "capture.action.collect"),
                        height: 36,
                        selected: inDesk,
                        showsTitle: false,
                        circular: true
                    ) {
                        Task { await store.promoteToDesk(asset) }
                    }

                    JadeCaptionAction(
                        icon: .trash,
                        title: localize("clipboard.action.delete"),
                        height: 36,
                        showsTitle: false,
                        circular: true
                    ) {
                        pendingRemovalIDs = [asset.id]
                    }

                    JadeCaptionAction(
                        icon: .eye,
                        title: localize("desk.action.preview"),
                        height: 36,
                        showsTitle: false,
                        circular: true
                    ) {
                        openQuickLook(for: asset)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear.jadeSurface(.shell, radius: 20)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: activeAsset?.id)
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isInspectorPeeking)
    }

    @ViewBuilder
    func inspectorContextualBar(for asset: WeaveAsset, contextHint: AssetContextHint?) -> some View {
        VStack(spacing: 6) {
            if let text = asset.readableText {
                HStack(spacing: 6) {
                    JadePill(
                        localize("clipboard.action.edit"),
                        icon: .pencil,
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        beginEditing(asset, initialText: text)
                    }

                    JadeCommandMenu(
                        title: localize("clipboard.action.transform"),
                        icon: .textClean,
                        material: .celadonJade,
                        height: 30,
                        fullWidth: true
                    ) {
                        AssetContextDetector.applicableTransforms(for: text).map { kind in
                            JadeMenuEntry.item(localize(kind.localizationKey), id: "inspector.transform.\(kind.id)", icon: JadeIconName.resolve(kind.iconName, fallback: .textClean)) {
                                runTransform(kind, on: asset, replaceInPlace: false)
                            }
                        }
                    }
                }

                JadePill(
                    localize("capture.vision.translate"),
                    icon: .translateText,
                    emphasis: .soft,
                    height: 30,
                    fullWidth: true
                ) {
                    guard !store.mistEnabled else { return }
                    translationSourceText = text
                }

                if store.settings.clipboardPrefersPlainText, asset.isRichText || asset.kind == .link {
                    JadePill(
                        localize("clipboard.action.copyOriginalFormat"),
                        icon: .copyRichFormat,
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        copy(asset, plainTextOnly: false, allowDirectPaste: false)
                    }
                } else if asset.isRichText {
                    JadePill(
                        localize("clipboard.action.copyPlainText"),
                        icon: .text,
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        copy(asset, plainTextOnly: true, allowDirectPaste: false)
                    }
                }
            } else if asset.kind == .image {
                let busy = store.ocrInFlightIDs.contains(asset.id)
                JadePill(
                    ocrActionTitle(for: asset, busy: busy),
                    icon: .ocr,
                    emphasis: .soft,
                    height: 32,
                    fullWidth: true
                ) {
                    runOCR(for: asset)
                }
                .disabled(busy)

                if !asset.detectedQRPayloads.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(asset.detectedQRPayloads.prefix(3).enumerated()), id: \.offset) { _, payload in
                            HStack(spacing: 6) {
                                JadeIcon(name: .qrCode, size: 15, style: .duoJade)
                                    .accessibilityHidden(true)
                                Text(payload)
                                    .font(JadeTypography.code)
                                    .foregroundStyle(JadePalette.ink)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                if let url = qrWebURL(for: payload) {
                                    JadeIconButton(
                                        icon: .openExternal,
                                        title: localize("clipboard.action.openQR"),
                                        size: 24,
                                        standAlone: false
                                    ) {
                                        NSWorkspace.shared.open(url)
                                    }
                                }
                                JadeIconButton(
                                    icon: .copy,
                                    title: localize("clipboard.action.copyQR"),
                                    size: 24,
                                    standAlone: false
                                ) {
                                    copyQRPayload(payload, assetID: asset.id)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .jadeSurface(.inset, radius: 10)
                        }
                    }
                }
            } else if asset.isMultiFileBundle {
                JadePill(
                    localize("weft.action.copyPath"),
                    icon: .copyPath,
                    emphasis: .soft,
                    height: 30,
                    fullWidth: true
                ) {
                    copyFilePaths(for: asset)
                }
                ClipboardInspectorBundleFileList(
                    store: store,
                    paths: asset.allExternalFilePaths,
                    focusedPath: focusedBundleFilePath,
                    moreOverflowText: { remaining in
                        String(format: localize("clipboard.fileBundle.more"), remaining)
                    },
                    quickLookTitle: localize("desk.action.preview"),
                    onToggleFocus: { path in
                        focusedBundleFilePath = (focusedBundleFilePath == path) ? nil : path
                    },
                    onQuickLookIndex: { index in
                        _ = store.previewBundleFileWithQuickLook(asset, fileIndex: index)
                    }
                )
            }

            if let contextHint {
                if case .hexColor(_, let rgba) = contextHint {
                    ScrollView(.horizontal) {
                        HStack(spacing: 5) {
                            ForEach(ColorFormatOption.allCases) { format in
                                JadePill(format.shortLabel, emphasis: .soft, height: 26, horizontalPadding: 9) {
                                    let snippet = AssetContextDetector.formattedColor(rgba, as: format)
                                    if store.copyText(snippet) {
                                        transientFeedbackKey = "clipboard.copied"
                                        copiedAssetID = asset.id
                                    }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                } else {
                    JadePill(
                        localize(contextHint.localizationKey),
                        icon: contextHintIcon(for: contextHint),
                        emphasis: .soft,
                        height: 30,
                        fullWidth: true
                    ) {
                        performContextAction(contextHint)
                    }
                }
            }
        }
    }

    func contextHintIcon(for hint: AssetContextHint) -> JadeIconName {
        switch hint {
        case .webURL: .openExternal
        case .prettyJSON: .jsonBraces
        case .hexColor: .eyedropper
        }
    }

    func inspectorAliasAndTags(for asset: WeaveAsset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                JadeTextField(
                    placeholder: localize("clipboard.alias.placeholder"),
                    text: $aliasDraft,
                    height: 28,
                    radius: 8,
                    onSubmit: {
                        let trimmed = aliasDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        aliasDraft = trimmed
                        Task { _ = await store.updateAssetMetadata(asset, customAlias: trimmed, tags: asset.tags) }
                    }
                )
                if aliasDraft != (asset.customAlias ?? "") {
                    JadePill(localize("component.action.confirm"), emphasis: .soft, height: 24, horizontalPadding: 8) {
                        let trimmed = aliasDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        aliasDraft = trimmed
                        Task { _ = await store.updateAssetMetadata(asset, customAlias: trimmed, tags: asset.tags) }
                    }
                }
                JadeIconButton(
                    icon: .lightbulbHint,
                    title: localize("clipboard.ai.suggest"),
                    selected: store.activeSmartSuggestionAssetID == asset.id && store.activeSmartSuggestion != nil,
                    size: 28,
                    standAlone: false
                ) {
                    Task {
                        let result = await store.requestSmartSuggestion(for: asset)
                        if result == nil {
                            JadeToastPresenter.shared.show(localize("clipboard.ai.noSuggestions"), tone: .info)
                        }
                    }
                }
                .disabled(store.isGeneratingSmartSuggestion)
            }

            if store.activeSmartSuggestionAssetID == asset.id,
               let suggestion = store.activeSmartSuggestion,
               !suggestion.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(suggestion.suggestedTags, id: \.self) { tag in
                            JadePill("+#\(tag)", emphasis: .soft, height: 24, horizontalPadding: 8) {
                                Task {
                                    await store.addTag(tag, to: asset)
                                    _ = await store.requestSmartSuggestion(for: asset)
                                }
                            }
                        }
                        if let boardID = suggestion.suggestedBoardID,
                           let boardName = suggestion.suggestedBoardName {
                            JadePill(boardName, icon: .bookmark, emphasis: .soft, height: 24, horizontalPadding: 8) {
                                Task {
                                    _ = await store.assignToBoard(asset, boardID: boardID)
                                    store.clearSmartSuggestion()
                                }
                            }
                        }
                        if let suggestedAlias = suggestion.suggestedAlias,
                           !suggestedAlias.isEmpty,
                           (asset.customAlias?.isEmpty ?? true) {
                            JadePill(suggestedAlias, icon: .pencil, emphasis: .soft, height: 24, horizontalPadding: 8) {
                                aliasDraft = suggestedAlias
                                Task {
                                    _ = await store.updateAssetMetadata(asset, customAlias: suggestedAlias, tags: asset.tags)
                                    store.clearSmartSuggestion()
                                }
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }

            HStack(spacing: 6) {
                if !asset.tags.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(asset.tags, id: \.self) { tag in
                                JadeTagPill(title: "#\(tag)", emphasis: .soft) {
                                    Task { await store.removeTag(tag, from: asset) }
                                }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                JadeTextField(
                    placeholder: localize("clipboard.tags.addPlaceholder"),
                    text: $newTagDraft,
                    height: 28,
                    radius: 8,
                    onSubmit: {
                        let draft = newTagDraft
                        newTagDraft = ""
                        Task { await store.addTag(draft, to: asset) }
                    }
                )
                .frame(width: asset.tags.isEmpty ? nil : 94)
            }
        }
    }

    var customMergeSeparatorSheet: some View {
        JadeSheetContainer(
            title: localize("clipboard.merge.custom"),
            icon: .merge,
            minWidth: 340,
            idealWidth: 360
        ) {
            JadeTextField(
                placeholder: localize("clipboard.merge.customPlaceholder"),
                text: $customMergeSeparator,
                monospaced: true,
                clearLabel: localize("component.search.clear")
            )
        } footer: {
            Spacer()
            JadePill(localize("component.action.cancel"), height: 32) {
                showingCustomMergeSheet = false
            }
            .keyboardShortcut(.cancelAction)
            JadePill(localize("component.action.confirm"), emphasis: .prominent, height: 32) {
                let sep = customMergeSeparator
                let targets = multiSelectedAssets
                showingCustomMergeSheet = false
                mergeAndCopy(targets, separator: sep)
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    var canTriggerSpacebarQuickLook: Bool {
        selectedAsset != nil
            && !store.mistEnabled
            && pendingClear == nil
            && errorNotice == nil
            && sourceExclusion == nil
            && previewSheetAsset == nil
            && editorMode == nil
            && boardEditorMode == nil
            && templateFillTarget == nil
            && !showingCustomMergeSheet
    }

    @ViewBuilder
    func inspectorPreview(for asset: WeaveAsset, height: CGFloat, isMasked: Bool) -> some View {
        let paths = asset.allExternalFilePaths
        let activeFocusedPath = (!isMasked && asset.isMultiFileBundle) ? focusedBundleFilePath : nil
        ClipboardInspectorPreviewCard(
            store: store,
            asset: asset,
            height: height,
            focusedBundlePath: activeFocusedPath,
            isMasked: isMasked,
            onClearFocusedBundlePath: { focusedBundleFilePath = nil },
            onQuickLookBundlePath: { path in
                let idx = paths.firstIndex(of: path) ?? 0
                _ = store.previewBundleFileWithQuickLook(asset, fileIndex: idx)
            }
        )
    }

    func snippetEditorSheet(for mode: ClipboardTextEditorMode) -> some View {
        let isCreating: Bool = {
            if case .createSnippet = mode { return true }
            return false
        }()
        return JadeSheetContainer(
            title: localize(isCreating ? "clipboard.snippet.new" : "clipboard.action.edit"),
            icon: isCreating ? .plus : .pencil,
            minWidth: 520,
            idealWidth: 520,
            headerTrailing: {
                if isCreating {
                    Toggle(localize("component.asset.pin"), isOn: $editorPinSnippet)
                        .toggleStyle(.jadeCheckbox)
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(ClipboardSnippetTemplateEngine.quickInsertTokens, id: \.self) { token in
                            JadePill(token, emphasis: .soft, height: 24, horizontalPadding: 8) {
                                editorDraftText += token
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                JadeTextArea(text: $editorDraftText, monospaced: true, minHeight: 180)
            }
        } footer: {
            let stats = AssetContextDetector.textStatistics(for: editorDraftText)
            Text(
                String(
                    format: localize("clipboard.stats.text"),
                    stats.characterCount,
                    stats.lineCount
                )
            )
            .font(JadeTypography.caption)
            .foregroundStyle(JadePalette.muted)
            .monospacedDigit()

            Spacer()

            JadePill(localize("component.action.cancel"), height: 34) {
                editorMode = nil
            }
            .keyboardShortcut(.cancelAction)

            if case .editAsset(let asset) = mode {
                JadePill(localize("clipboard.edit.saveAsNew"), emphasis: .soft, height: 34) {
                    let draft = editorDraftText
                    editorMode = nil
                    Task {
                        if let created = await store.updateTextAsset(asset, newText: draft, saveAsNew: true) {
                            selectedAssetID = created.id
                        }
                    }
                }
                .disabled(editorDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            JadePill(localize("component.action.confirm"), emphasis: .prominent, height: 34) {
                let draft = editorDraftText
                let pin = editorPinSnippet
                editorMode = nil
                Task {
                    switch mode {
                    case .createSnippet:
                        if let created = await store.createSnippet(text: draft, pinned: pin) {
                            selectedAssetID = created.id
                        }
                    case .editAsset(let asset):
                        if let updated = await store.updateTextAsset(asset, newText: draft, saveAsNew: false) {
                            selectedAssetID = updated.id
                        }
                    }
                }
            }
            .disabled(editorDraftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    func pinboardEditorSheet(for mode: ClipboardBoardEditorMode) -> some View {
        let isEditing: Bool = {
            if case .edit = mode { return true }
            return false
        }()
        let trimmed = boardNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        return JadeSheetContainer(
            title: localize(isEditing ? "clipboard.boards.edit" : "clipboard.boards.new"),
            icon: JadeIconName.resolve(boardIconDraft, fallback: .bookmark),
            iconMaterial: Self.resolvedPinboardMaterial(boardMaterialDraft),
            minWidth: 390,
            idealWidth: 410
        ) {
            VStack(alignment: .leading, spacing: 12) {
                JadeTextField(
                    placeholder: localize("clipboard.boards.namePlaceholder"),
                    text: $boardNameDraft,
                    height: 34,
                    clearLabel: localize("component.search.clear")
                )
                HStack(spacing: 6) {
                    ForEach(ClipboardPinboard.availableIconNames, id: \.self) { rawIcon in
                        let icon = JadeIconName.resolve(rawIcon, fallback: .bookmark)
                        JadeIconButton(
                            icon: icon,
                            title: localize(Self.pinboardIconTitleKey(for: rawIcon)),
                            selected: boardIconDraft == rawIcon,
                            size: 32
                        ) {
                            boardIconDraft = rawIcon
                        }
                    }
                }
                HStack(spacing: 8) {
                    ForEach(ClipboardPinboard.availableMaterialRaws, id: \.self) { rawMat in
                        let mat = Self.resolvedPinboardMaterial(rawMat)
                        let active = boardMaterialDraft == rawMat
                        JadeColorSwatchButton(
                            color: mat.spec.body,
                            selected: active,
                            size: 24,
                            accessibilityLabel: localize(Self.pinboardMaterialTitleKey(for: rawMat))
                        ) {
                            boardMaterialDraft = rawMat
                        }
                    }
                }
            }
        } footer: {
            Spacer()
            JadePill(localize("component.action.cancel"), height: 32) {
                boardEditorMode = nil
            }
            .keyboardShortcut(.cancelAction)
            JadePill(localize("component.action.confirm"), emphasis: .prominent, height: 32) {
                let name = trimmed
                let icon = boardIconDraft
                let mat = boardMaterialDraft
                let currentMode = mode
                boardEditorMode = nil
                switch currentMode {
                case .create:
                    if let created = store.createPinboard(name: name, iconName: icon, materialRaw: mat) {
                        store.selectedBoardID = created.id
                    }
                case .edit(var existing):
                    existing.name = name
                    existing.iconName = icon
                    existing.materialRaw = mat
                    store.updatePinboard(existing)
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(trimmed.isEmpty)
        }
    }

    private static func resolvedPinboardMaterial(_ raw: String) -> JadeMaterial {
        if raw == "obsidianJade" {
            return .obsidianInk
        }
        return JadeMaterial(rawValue: raw) ?? .celadonJade
    }

    private static func pinboardIconTitleKey(for rawIcon: String) -> String {
        switch rawIcon {
        case "bookmark": "clipboard.boards.icon.bookmark"
        case "star": "clipboard.boards.icon.star"
        case "workBag": "clipboard.boards.icon.workBag"
        case "code": "clipboard.boards.icon.code"
        case "palette": "clipboard.boards.icon.palette"
        case "book": "clipboard.boards.icon.book"
        case "flask": "clipboard.boards.icon.flask"
        case "link": "clipboard.boards.icon.link"
        default: "clipboard.boards.icon.bookmark"
        }
    }

    private static func pinboardMaterialTitleKey(for rawMaterial: String) -> String {
        switch rawMaterial {
        case "celadonJade": "jade.material.celadonJade"
        case "imperialEmerald": "jade.material.imperialEmerald"
        case "blueWater": "jade.material.blueWater"
        case "amberHoney": "jade.material.amberHoney"
        case "cinnabarRed": "jade.material.cinnabarRed"
        case "obsidianJade", "obsidianInk": "jade.material.obsidianInk"
        default: "jade.material.celadonJade"
        }
    }

    func templateFillSheet(for target: ClipboardTemplateFillTarget) -> some View {
        let preview = store.renderTemplate(for: target.asset, inputs: templateFieldValues) ?? ""
        return JadeSheetContainer(
            title: localize("clipboard.template.fillTitle"),
            icon: .code,
            minWidth: 440,
            idealWidth: 460
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(target.fields) { field in
                    HStack(spacing: 10) {
                        Text(field.label)
                            .font(JadeTypography.label)
                            .foregroundStyle(JadePalette.ink)
                            .frame(minWidth: 84, alignment: .leading)
                        JadeTextField(
                            placeholder: field.defaultValue.isEmpty
                                ? localize("clipboard.template.fieldPlaceholder")
                                : field.defaultValue,
                            text: Binding(
                                get: { templateFieldValues[field.key] ?? field.defaultValue },
                                set: { templateFieldValues[field.key] = $0 }
                            ),
                            height: 32
                        )
                    }
                }
                JadeScrollViewport {
                    Text(preview)
                        .font(JadeTypography.code)
                        .foregroundStyle(JadePalette.secondaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9)
                }
                .frame(maxHeight: 110)
                .jadeSurface(.inset, radius: 10)
            }
        } footer: {
            Spacer()
            JadePill(localize("component.action.cancel"), height: 32) {
                templateFillTarget = nil
            }
            .keyboardShortcut(.cancelAction)
            JadePill(localize("component.action.confirm"), emphasis: .prominent, height: 32) {
                let values = templateFieldValues
                let asset = target.asset
                let directPaste = target.allowDirectPaste
                templateFillTarget = nil
                executeCopy(
                    asset,
                    plainTextOnly: true,
                    allowDirectPaste: directPaste,
                    expandTemplate: true,
                    templateInputs: values
                )
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    @ViewBuilder
    func sourceExclusionSheet(_ source: ClipboardSourceExclusion) -> some View {
        if confirmSourceHistoryRemoval {
            let scope: String = if let sourceHistoryCount {
                String(format: localize("clipboard.exclude.clearScopeCount"), sourceHistoryCount, source.name)
            } else {
                String(format: localize("clipboard.exclude.clearScope"), source.name)
            }
            ConfirmSheet(
                model: ConfirmSheetModel(
                    title: localize("clipboard.exclude.clearTitle"),
                    scopeSummary: scope,
                    externalFilesNotice: localize("component.confirm.externalSafe"),
                    confirmTitle: localize("clipboard.exclude.stopAndClear"),
                    cancelTitle: localize("component.action.cancel")
                ),
                safeCancelFocus: true,
                onCancel: { sourceExclusion = nil },
                onConfirm: { finishSourceExclusion(source, clearHistory: true) }
            )
            .padding(16)
        } else {
            JadeSheetContainer(
                title: String(format: localize("clipboard.exclude.title"), source.name),
                icon: .shield,
                iconMaterial: .amberHoney,
                minWidth: 460,
                idealWidth: 520
            ) {
                Text(localize("clipboard.exclude.scope"))
                    .font(JadeTypography.label)
                    .foregroundStyle(JadePalette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            } footer: {
                Spacer()
                JadeButton(localize("component.action.cancel"), variant: .secondary) {
                    sourceExclusion = nil
                }
                .keyboardShortcut(.cancelAction)
                JadeButton(localize("clipboard.exclude.stopAndClearMenu"), variant: .destructive) {
                    confirmSourceHistoryRemoval = true
                }
                JadeButton(localize("clipboard.exclude.stopOnly"), variant: .primary) {
                    finishSourceExclusion(source, clearHistory: false)
                }
                .keyboardShortcut(.defaultAction)
            }
            .task(id: source.id) {
                let count = await store.clipboardHistoryCount(matching: .source(source.id))
                guard !Task.isCancelled, sourceExclusion?.id == source.id else { return }
                sourceHistoryCount = count
            }
        }
    }

    func finishSourceExclusion(_ source: ClipboardSourceExclusion, clearHistory: Bool) {
        sourceExclusion = nil
        guard !store.mistEnabled else { return }
        guard onExcludeSource?(source.id) == true else {
            errorNotice = ClipboardErrorNotice(
                title: localize("clipboard.exclude.action"),
                message: localize("clipboard.exclude.saveFailed")
            )
            return
        }
        if clearHistory {
            Task {
                await store.clearClipboardHistory(matching: .source(source.id))
                if store.historyClearFailed {
                    errorNotice = ClipboardErrorNotice(
                        title: localize("clipboard.exclude.clearTitle"),
                        message: localize("clipboard.clear.incomplete")
                    )
                }
            }
        }
    }
}

// MARK: - Isolated Observation Leaf Views (Zero Root-Hub Redraws on Thumbnail/Metadata Churn)

private struct ClipboardInspectorPreviewCard: View {
    let store: ClipboardStore
    let asset: WeaveAsset
    let height: CGFloat
    let focusedBundlePath: String?
    let isMasked: Bool
    let onClearFocusedBundlePath: () -> Void
    let onQuickLookBundlePath: (String) -> Void

    var body: some View {
        JadeInspectorArtifactPreviewCard(
            asset: asset,
            height: height,
            thumbnail: isMasked ? nil : store.thumbnails[asset.id],
            bundleThumbnails: isMasked ? [:] : store.filePathThumbnails,
            focusedBundlePath: focusedBundlePath,
            isMasked: isMasked,
            displayTitle: asset.preferredDisplayTitle,
            displayBody: asset.previewBodyText.isEmpty ? asset.defaultDisplayTitle : asset.previewBodyText,
            fileFallbackIcon: isMasked ? .mistVeil : JadeIconName.forAsset(asset),
            onOpenURL: { url in
                guard AssetContextDetector.isAllowedExternalWebURL(url) else { return }
                NSWorkspace.shared.open(url)
            },
            onClearFocusedBundlePath: onClearFocusedBundlePath,
            onQuickLookBundlePath: onQuickLookBundlePath
        )
    }
}

private struct ClipboardInspectorBundleFileList: View {
    let store: ClipboardStore
    let paths: [String]
    let focusedPath: String?
    let moreOverflowText: (Int) -> String
    let quickLookTitle: String
    let onToggleFocus: (String) -> Void
    let onQuickLookIndex: (Int) -> Void

    var body: some View {
        JadeBundleFileListView(
            paths: paths,
            thumbnails: store.filePathThumbnails,
            focusedPath: focusedPath,
            moreOverflowText: moreOverflowText,
            quickLookTitle: quickLookTitle,
            onToggleFocus: onToggleFocus,
            onQuickLookIndex: onQuickLookIndex
        )
    }
}

private struct ClipboardInspectorSizeDetailRow: View {
    let store: ClipboardStore
    let asset: WeaveAsset
    let isMasked: Bool
    let localize: (String) -> String

    private var summary: String {
        if isMasked {
            return MistShieldMask.fixedPlaceholder
        }
        let baseSize = ClipboardStore.formattedByteCount(asset.byteCount)
        if let text = asset.readableText {
            let stats = AssetContextDetector.textStatistics(for: text)
            let statsLabel = String(format: localize("clipboard.stats.text"), stats.characterCount, stats.lineCount)
            return "\(baseSize) · \(statsLabel)"
        }
        if asset.kind == .image, let meta = store.imageMetadata[asset.id] {
            return "\(meta.summaryLabel) · \(baseSize)"
        }
        return baseSize
    }

    var body: some View {
        JadeDetailRow(
            title: localize("detail.field.size"),
            value: summary,
            jadeIcon: .fileSize
        )
    }
}

