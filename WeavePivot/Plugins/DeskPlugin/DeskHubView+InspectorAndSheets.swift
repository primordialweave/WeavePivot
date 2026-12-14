import AppKit
import SwiftUI
import UniformTypeIdentifiers
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveFlowEngine
import WeaveDesignSystem
import WeaveMediaUI

extension DeskHubView {
    // MARK: - Right Card: Detail Inspector (`26.4%` Unified Width)

    var detailCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let asset = inspectedAsset {
                let model = makeTileModel(for: asset)
                let copied = copiedAssetID == asset.id
                let revealURL = store.mistEnabled ? nil : store.resolveExternalFileURL(for: asset)

                let isInspectorMasked = store.mistEnabled && !isStagePeeking

                HStack(spacing: 6) {
                    JadeGlyph(jadeIcon(for: asset), size: 38)
                    Text(kindTitle(for: asset.kind))
                        .font(.system(size: 19, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                    if !isInspectorMasked && asset.isMultiFileBundle {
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
                        height: 34,
                        horizontalPadding: 9
                    ) {
                        guard !store.mistEnabled else { return }
                        if let onOpenAssetWindow {
                            onOpenAssetWindow(asset)
                        } else {
                            quickLookRequestGeneration &+= 1
                            store.ensureThumbnail(for: asset)
                            quickPreviewAsset = asset
                        }
                    }
                    .disabled(store.mistEnabled)
                }

                inspectorArtifactPreview(for: asset, model: model, height: 172, isPeeking: isStagePeeking)
                    .jadeWindowPortalAnchor(id: "desk.inspector.\(asset.id.uuidString)", cornerRadius: 14)
                    .onHover { isStagePeeking = $0 }
                    .task(id: "\(asset.id.uuidString)|\(isInspectorMasked)") {
                        guard !isInspectorMasked else { return }
                        if asset.isMultiFileBundle {
                            store.ensureBundleThumbnails(for: asset, limit: 12)
                        } else {
                            store.ensureThumbnail(for: asset)
                        }
                        await store.inspectReference(asset)
                    }

                let scrollBleed = JadeFocusRingModifier<RoundedRectangle>.scrollViewportBleed(outset: 1.5)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !isInspectorMasked && asset.isMultiFileBundle {
                            JadeBundleFileListView(
                                paths: asset.allExternalFilePaths,
                                thumbnails: store.filePathThumbnails,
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

                        if !store.mistEnabled {
                            inspectorAliasAndTags(for: asset)
                        }

                        JadeSectionHeader(localize("detail.section.info"), showsRule: true)
                            .padding(.top, 2)

                        let sourceInfo = SourceAppMetadataResolver.shared.resolve(
                            bundleID: asset.sourceBundleID,
                            fallbackName: localize("desk.preview.managedCopy")
                        )
                        VStack(spacing: 0) {
                            JadeDetailRow(
                                title: localize("detail.field.name"),
                                value: model.visibleTitle(isPeeking: isStagePeeking),
                                jadeIcon: .document
                            )
                            JadeDetailRow(title: localize("detail.field.type"), value: kindTitle(for: asset.kind), jadeIcon: .tag)
                            JadeDetailRow(
                                title: localize("detail.field.size"),
                                value: isInspectorMasked ? MistShieldMask.fixedPlaceholder : WeaveAssetFormatting.formattedByteCount(asset.byteCount),
                                jadeIcon: .fileSize
                            )
                            JadeDetailRow(title: localize("detail.field.time"), value: WeaveAssetFormatting.relativeTimeLabel(for: asset.updatedAt, localize: localize), jadeIcon: .clock)
                            JadeDetailRow(
                                title: localize("detail.field.source"),
                                value: isInspectorMasked
                                    ? MistShieldMask.fixedPlaceholder
                                    : (model.isExternalReference ? localize("desk.preview.externalRef") : sourceInfo.displayName),
                                jadeIcon: .sourceApp,
                                valueImage: (isInspectorMasked || model.isExternalReference) ? nil : sourceInfo.icon
                            )
                        }
                    }
                    .padding(scrollBleed)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(-scrollBleed)
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                // Unified 5-button circular carved jade inspector action dock (hover shows JadeTooltip)
                JadeInspectorActionDock {
                    JadeCaptionAction(
                        icon: copied ? .check : .copy,
                        title: localize(copied ? "clipboard.copied" : "capture.action.copy"),
                        height: 36,
                        selected: copied,
                        showsTitle: false,
                        circular: true
                    ) {
                        copyAsset(asset)
                    }

                    JadeCaptionAction(
                        icon: asset.isPinned ? .pinFilled : .pin,
                        title: localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                        height: 36,
                        selected: asset.isPinned,
                        showsTitle: false,
                        circular: true
                    ) {
                        Task { await store.togglePin(asset) }
                    }

                    if let onSendToFlow {
                        JadeCaptionAction(
                            icon: .flow,
                            title: localize("flow.sidebar.title"),
                            height: 36,
                            showsTitle: false,
                            circular: true
                        ) {
                            onSendToFlow([asset.id])
                        }
                    } else if let revealURL {
                        JadeCaptionAction(
                            icon: .folderOpen,
                            title: localize("desk.preview.revealInFinder"),
                            height: 36,
                            showsTitle: false,
                            circular: true
                        ) {
                            NSWorkspace.shared.activateFileViewerSelecting([revealURL])
                        }
                    } else {
                        JadeCaptionAction(
                            icon: .export,
                            title: localize("desk.action.export"),
                            height: 36,
                            showsTitle: false,
                            circular: true
                        ) {
                            store.selection.selectSingle(asset.id)
                            presentExportDestinationPanel()
                        }
                    }

                    JadeCaptionAction(
                        icon: .trash,
                        title: localize("component.asset.removeReference"),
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
            } else {
                VStack(spacing: 10) {
                    JadeIcon(name: .desk, size: 36, style: .relief)
                    Text(localize("desk.preview.noSelection"))
                        .font(JadeTypography.sectionHeader)
                        .foregroundStyle(JadePalette.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear.jadeSurface(.shell, radius: 20)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: inspectedAsset?.id)
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isStagePeeking)
        .onChange(of: inspectedAsset?.id) { _, _ in
            focusedBundleFilePath = nil
        }
        .onChange(of: store.mistEnabled) { _, enabled in
            if enabled {
                focusedBundleFilePath = nil
            }
        }
    }

    @ViewBuilder
    func inspectorArtifactPreview(for asset: WeaveAsset, model: AssetTileModel, height: CGFloat, isPeeking: Bool) -> some View {
        let isMasked = store.mistEnabled && !isPeeking
        let rawBody = asset.defaultSearchableText.isEmpty ? model.title : asset.defaultSearchableText
        let paths = asset.allExternalFilePaths
        let activeFocusedPath = (!isMasked && asset.isMultiFileBundle) ? focusedBundleFilePath : nil
        JadeInspectorArtifactPreviewCard(
            asset: asset,
            height: height,
            thumbnail: isMasked ? nil : store.thumbnails[asset.id],
            bundleThumbnails: isMasked ? [:] : store.filePathThumbnails,
            focusedBundlePath: activeFocusedPath,
            isMasked: isMasked,
            displayTitle: model.visibleTitle(isPeeking: isPeeking),
            displayBody: isMasked ? MistShieldMask.fixedPlaceholder : rawBody,
            fileFallbackIcon: jadeIcon(for: asset),
            missingSourceBadgeText: localize("component.asset.missingSource"),
            relocateActionTitle: localize("component.asset.relocate"),
            onRelocate: { store.presentRelocatePanel(for: asset) },
            onOpenURL: { url in
                guard AssetContextDetector.isAllowedExternalWebURL(url) else { return }
                NSWorkspace.shared.open(url)
            },
            onClearFocusedBundlePath: { focusedBundleFilePath = nil },
            onQuickLookBundlePath: { path in
                let idx = paths.firstIndex(of: path) ?? 0
                _ = store.previewBundleFileWithQuickLook(asset, fileIndex: idx)
            }
        )
    }

    @ViewBuilder
    func previewSurface(for asset: WeaveAsset, model: AssetTileModel, height: CGFloat, interactive: Bool) -> some View {
        let isMasked = store.mistEnabled && !(interactive && isStagePeeking)
        if asset.sourceAvailability == .missingExternalFile {
            VStack(spacing: 10) {
                StatusBadge(kind: .missingSource, text: localize("component.asset.missingSource"))
                if interactive {
                    JadePill(localize("component.asset.relocate"), icon: .locateFile, selected: true, height: 34) {
                        store.presentRelocatePanel(for: asset)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        } else if let thumb = store.thumbnails[asset.id] {
            if isMasked {
                ZStack {
                    JadeIcon(name: .mistVeil, size: 34, style: .relief)
                }
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .jadeSurface(.inset, radius: 13)
            } else {
                let isVideo = jadeIcon(for: asset) == .video
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay {
                        if isVideo {
                            JadeVideoPlayBadge(diameter: 30)
                        }
                    }
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.68), lineWidth: 0.9) }
                    .accessibilityLabel(model.visibleTitle(isPeeking: interactive && isStagePeeking))
            }
        } else if asset.kind == .file {
            VStack(spacing: 7) {
                if let ext = resolvedExtensionBadge(for: asset), ext == "ZIP" {
                    JadeArchiveBadge(width: 48, height: 52)
                } else {
                    let resolved = jadeIcon(for: asset)
                    if resolved != .document {
                        JadeGlyph(resolved, size: 48)
                    } else if let icon = resolvedFileIcon(for: asset) {
                        Image(nsImage: icon)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 48, height: 48)
                    } else {
                        JadeGlyph(resolved, size: 48)
                    }
                }
                Text(model.visibleTitle(isPeeking: interactive && isStagePeeking))
                    .font(JadeTypography.control)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        } else {
            JadeScrollViewport {
                VStack(alignment: .leading, spacing: 8) {
                    if interactive,
                       case .inlineText(let rawText) = asset.payloadLocation,
                       !isMasked,
                       let hint = AssetContextDetector.detect(in: rawText) {
                        switch hint {
                        case .hexColor(let hex, let rgba):
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(rgba.swiftUIColor)
                                    .frame(width: 26, height: 26)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.75), lineWidth: 1)
                                    }
                                Text(hex)
                                    .font(JadeTypography.code.weight(.semibold))
                                    .foregroundStyle(JadePalette.ink)
                            }
                        case .webURL(let url):
                            JadePill(url.host ?? url.absoluteString, icon: .openExternal, emphasis: .soft, height: 30, horizontalPadding: 10) {
                                NSWorkspace.shared.open(url)
                            }
                        case .prettyJSON:
                            EmptyView()
                        }
                    }

                    Text(model.visibleSummary(isPeeking: interactive && isStagePeeking))
                        .font(asset.kind == .text ? JadeTypography.code : JadeTypography.body)
                        .foregroundStyle(JadePalette.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(11)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .jadeSurface(.inset, radius: 13)
        }
    }

    // MARK: - Retained Bottom Floating Liquid-Glass Batch Toolbar

    var batchBar: some View {
        let count = selectedVisibleCount
        let hasSelection = count > 0
        return JadeFloatingBar(radius: 23, height: 60, horizontalPadding: 18) {
            HStack(spacing: 14) {
                HStack(spacing: 10) {
                    JadeCheckBadge(selected: hasSelection, size: 28)
                    HStack(spacing: 4) {
                        Text("\(count)")
                            .contentTransition(reduceMotion ? .identity : .numericText(value: Double(count)))
                        Text(localize("desk.selection.count"))
                    }
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(JadePalette.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                }
                .frame(minWidth: 144, alignment: .leading)

                JadeDivider(orientation: .vertical)
                    .frame(height: 30)

                DeskBatchActionButton(
                    title: localize("capture.action.copy"),
                    icon: .copy,
                    disabled: !hasSelection || store.mistEnabled
                ) {
                    Task {
                        let copied = await store.copySelectionToPasteboard()
                        JadeToastPresenter.shared.show(
                            localize(copied ? "clipboard.copied" : "clipboard.copyFailed"),
                            tone: copied ? .success : .error
                        )
                    }
                }

                DeskBatchActionButton(
                    title: localize("desk.action.export"),
                    icon: .export,
                    disabled: !hasSelection
                ) {
                    presentExportDestinationPanel()
                }

                if let onSendToFlow {
                    let selectedAssets = displayedItems.filter { store.selection.selectedIDs.contains($0.id) }
                    let selectedIDs = selectedAssets.map(\.id)
                    let matchingFlows = store.mistEnabled ? [] : (matchingFlowsForAssets?(selectedAssets) ?? [])
                    DeskBatchActionButton(
                        title: localize("desk.batch.sendToFlow"),
                        icon: .flow,
                        disabled: !hasSelection
                    ) {
                        if !matchingFlows.isEmpty, onRunFlowForAssets != nil {
                            showingBatchFlowMenu.toggle()
                        } else {
                            onSendToFlow(selectedIDs)
                        }
                    }
                    .jadePopover(isPresented: $showingBatchFlowMenu, edge: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(matchingFlows.prefix(6)) { flow in
                                JadeSelectableRow(
                                    flow.name,
                                    selected: false,
                                    height: 30,
                                    radius: 9,
                                    action: {
                                        showingBatchFlowMenu = false
                                        onRunFlowForAssets?(flow.id, selectedIDs)
                                    },
                                    leading: {
                                        JadeIcon(
                                            name: JadeIconName.resolve(flow.iconName, fallback: .flow),
                                            size: 15,
                                            style: .duoJade
                                        )
                                    }
                                )
                            }
                            JadeDivider(opacity: 0.2)
                                .padding(.vertical, 3)
                            JadeSelectableRow(
                                localize("flow.action.openInStudio"),
                                selected: false,
                                height: 30,
                                radius: 9,
                                action: {
                                    showingBatchFlowMenu = false
                                    onSendToFlow(selectedIDs)
                                },
                                leading: { JadeIcon(name: .openExternal, size: 14, style: .engraved, monochromeColor: JadePalette.secondaryInk) }
                            )
                        }
                        .padding(6)
                        .frame(minWidth: 180, alignment: .leading)
                    }
                }

                DeskBatchActionButton(
                    title: localize("component.asset.removeReference"),
                    icon: .trash,
                    disabled: !hasSelection
                ) {
                    pendingRemovalIDs = store.selection.selectedIDs
                }

                Button {
                    showingBatchMenu.toggle()
                } label: {
                    JadeIcon(name: .more, size: 22, style: .relief, active: showingBatchMenu)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(JadePressableStyle(scale: 0.92))
                .jadeTooltip(localize("component.action.more"), icon: .more)
                .accessibilityLabel(localize("component.action.more"))
                .jadePopover(isPresented: $showingBatchMenu, edge: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        JadeSelectableRow(
                            localize("clipboard.filter.all"),
                            selected: false,
                            height: 30,
                            radius: 9,
                            action: {
                                Task { await store.selectAllMatching() }
                                showingBatchMenu = false
                            },
                            leading: { JadeIcon(name: .checkCircle, size: 15, style: .duoJade) }
                        )
                        .disabled(displayedItems.isEmpty)

                        JadeSelectableRow(
                            localize("component.action.cancel"),
                            selected: false,
                            height: 30,
                            radius: 9,
                            action: {
                                store.selection.clear()
                                showingBatchMenu = false
                            },
                            leading: { JadeIcon(name: .xmark, size: 14, style: .engraved, monochromeColor: JadePalette.secondaryInk) }
                        )
                        .disabled(store.selection.selectedIDs.isEmpty)

                        if let anchor = inspectedAsset,
                           let actions = pluginContextActions?(anchor),
                           !actions.isEmpty {
                            JadeDivider(opacity: 0.2)
                                .padding(.vertical, 3)
                            let selectedAssets = displayedItems.filter { store.selection.selectedIDs.contains($0.id) }
                            let targetAssets = selectedAssets.isEmpty ? [anchor] : selectedAssets
                            ForEach(actions, id: \.descriptor.id) { entry in
                                JadeSelectableRow(
                                    localize(entry.descriptor.titleKey),
                                    selected: false,
                                    height: 30,
                                    radius: 9,
                                    action: {
                                        showingBatchMenu = false
                                        onExecutePluginContextAction?(entry.pluginID, entry.descriptor.id, targetAssets)
                                    },
                                    leading: {
                                        JadeIcon(
                                            name: JadeIconName.resolve(entry.descriptor.iconSystemName, fallback: .plugins),
                                            size: 15,
                                            style: .duoJade
                                        )
                                    }
                                )
                            }
                        }
                    }
                    .padding(6)
                    .frame(minWidth: 146, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Empty State, Banners, Sheets & Helpers

    @ViewBuilder
    var emptyWorkspace: some View {
        let isFiltered = store.selectedKind != nil || !store.searchText.isEmpty || store.revealedAssetIDs != nil
        VStack(spacing: 10) {
            JadeIcon(name: isFiltered ? .search : .desk, size: 36, style: .relief)
            Text(emptyDiscoveryTitle(filtered: isFiltered))
                .font(JadeTypography.sectionHeader)
                .foregroundStyle(JadePalette.secondaryInk)
            if isFiltered && !store.showsMissingReferences {
                Text(localize("component.results.tryAnotherSearch"))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.muted)
            }
        }
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    var ruleSuggestionBanner: some View {
        if let suggestion = store.activeRuleSuggestion {
            HStack(spacing: 10) {
                StatusBadge(kind: .info, text: suggestion.customTitle ?? localize(suggestion.titleKey))
                Spacer()
                JadePill(localize(suggestion.actionTitleKey), icon: .play, selected: true, height: 32, horizontalPadding: 12) {
                    onRunRuleSuggestion?(suggestion)
                }
                JadePill(localize("auto.rule.action.mute"), emphasis: .regular, height: 32, horizontalPadding: 11) {
                    onDisableRuleSuggestions?()
                }
                JadeIconButton(icon: .xmark, title: localize("component.action.cancel"), size: 28) {
                    store.dismissRuleSuggestion()
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .jadeSurface(.card, radius: 14)
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        } else if !store.mistEnabled, let pluginSuggestion = pluginSuggestions.first {
            HStack(spacing: 10) {
                JadeIcon(
                    name: JadeIconName.resolve(pluginSuggestion.iconName, fallback: .lightbulbHint),
                    size: 18,
                    style: .relief,
                    useSemanticMaterial: true
                )
                Text(localize(pluginSuggestion.title))
                    .font(JadeTypography.caption)
                    .foregroundStyle(JadePalette.ink)
                    .lineLimit(1)
                Spacer()
                JadePill(localize(pluginSuggestion.actionTitle), icon: .play, selected: true, height: 30, horizontalPadding: 11) {
                    onExecutePluginSuggestion?(pluginSuggestion)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .jadeSurface(.card, radius: 14)
            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    var taskListSection: some View {
        if !store.visibleTaskRecords.isEmpty {
            VStack(spacing: 6) {
                ForEach(store.visibleTaskRecords) { record in
                    TaskProgressRow(
                        model: TaskProgressDisplayModel(record: record, title: localize("desk.task.export")),
                        statusText: localize(taskStatusKey(for: record.state)),
                        cancelTitle: localize("component.action.cancel"),
                        retryTitle: localize("component.action.retry"),
                        onCancel: { Task { await store.cancelTask(id: record.id) } }
                    )
                }
            }
        }
    }

    @ViewBuilder
    var dropTargetOverlay: some View {
        if isDropTargeted {
            let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
            shape
                .fill(accentMaterial.spec.body.opacity(0.08))
                .overlay(
                    shape.strokeBorder(
                        accentMaterial.spec.body,
                        style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                    )
                )
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }

    var removalSheetPresented: Binding<Bool> {
        Binding(
            get: { pendingRemovalIDs != nil },
            set: { if !$0 { pendingRemovalIDs = nil } }
        )
    }

    var removalConfirmationSheet: some View {
        ConfirmSheet(
            model: ConfirmSheetModel(
                title: localize("desk.remove.confirmTitle"),
                scopeSummary: localize("desk.remove.confirmScope"),
                externalFilesNotice: localize("component.confirm.externalSafe"),
                confirmTitle: localize("component.asset.removeReference"),
                cancelTitle: localize("component.action.cancel")
            ),
            onCancel: { pendingRemovalIDs = nil },
            onConfirm: {
                let ids = pendingRemovalIDs ?? []
                pendingRemovalIDs = nil
                Task { await store.removeAssets(ids: ids) }
            }
        )
    }

    func quickPreviewSheet(for asset: WeaveAsset) -> some View {
        let model = makeTileModel(for: asset)
        let revealURL = store.resolveExternalFileURL(for: asset)
        return JadeSheetContainer(
            title: model.visibleTitle(isPeeking: false),
            icon: jadeIcon(for: asset),
            minWidth: 500,
            headerTrailing: {
                JadeTagPill(title: localize(model.isExternalReference ? "desk.preview.externalRef" : "desk.preview.managedCopy"))
            }
        ) {
            inspectorArtifactPreview(for: asset, model: model, height: 240, isPeeking: false)
        } footer: {
            Text(model.visibleMetadata(isPeeking: false))
                .font(JadeTypography.caption.monospacedDigit())
                .foregroundStyle(JadePalette.muted)
            Spacer()
            if let revealURL {
                JadePill(localize("desk.preview.revealInFinder"), icon: .folderOpen, emphasis: .soft, height: 34) {
                    NSWorkspace.shared.activateFileViewerSelecting([revealURL])
                }
            }
            JadePill(localize("component.action.confirm"), selected: true, height: 34) {
                quickPreviewAsset = nil
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    @JadeMenuBuilder
    func assetMenuEntries(_ asset: WeaveAsset) -> [JadeMenuEntry] {
        JadeMenuEntry.item(localize("capture.action.copy"), icon: .copy) {
            copyAsset(asset)
        }
        JadeMenuEntry.item(localize("desk.action.preview"), icon: .eye) {
            openQuickLook(for: asset)
        }
        if let url = store.resolveExternalFileURL(for: asset) {
            JadeMenuEntry.item(localize("desk.preview.revealInFinder"), icon: .folderOpen) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
        if let onSendToFlow {
            let targets = store.selection.selectedIDs.contains(asset.id)
                ? displayedItems.filter { store.selection.selectedIDs.contains($0.id) }
                : [asset]
            let targetIDs = targets.map(\.id)
            let matchingFlows = store.mistEnabled ? [] : (matchingFlowsForAssets?(targets) ?? [])
            if !matchingFlows.isEmpty, let onRunFlowForAssets {
                JadeMenuEntry.submenu(
                    localize("desk.batch.sendToFlow"),
                    icon: .flow,
                    items: matchingFlows.prefix(6).map { flow in
                        JadeMenuEntry.item(
                            flow.name,
                            id: "desk.flow.run.\(flow.id.uuidString)",
                            icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                        ) {
                            onRunFlowForAssets(flow.id, targetIDs)
                        }
                    } + [
                        JadeMenuEntry.divider(id: "desk.flow.div.\(asset.id)"),
                        JadeMenuEntry.item(
                            localize("flow.action.openInStudio"),
                            id: "desk.flow.open.\(asset.id)",
                            icon: .openExternal
                        ) {
                            onSendToFlow(targetIDs)
                        }
                    ]
                )
            } else {
                JadeMenuEntry.item(localize("desk.batch.sendToFlow"), icon: .flow) {
                    onSendToFlow(targetIDs)
                }
            }
        }
        if let dynamicActions = pluginContextActions?(asset), !dynamicActions.isEmpty {
            JadeMenuEntry.divider(id: "desk.ctx.plugin.\(asset.id)")
            for entry in dynamicActions {
                let icon = JadeIconName.resolve(entry.descriptor.iconSystemName, fallback: .plugins)
                JadeMenuEntry.item(
                    localize(entry.descriptor.titleKey),
                    id: "desk.plugin.\(entry.pluginID).\(entry.descriptor.id)",
                    icon: icon
                ) {
                    onExecutePluginContextAction?(entry.pluginID, entry.descriptor.id, [asset])
                }
            }
        }
        JadeMenuEntry.divider(id: "desk.ctx.1.\(asset.id)")
        JadeMenuEntry.item(
            localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
            icon: asset.isPinned ? .pinFilled : .pin
        ) {
            Task { await store.togglePin(asset) }
        }
        JadeMenuEntry.divider(id: "desk.ctx.2.\(asset.id)")
        JadeMenuEntry.item(localize("component.asset.removeReference"), icon: .trash, role: .destructive) {
            pendingRemovalIDs = [asset.id]
        }
    }

    func updateSearch(_ query: String) {
        Task { await store.updateSearch(query) }
    }

    func moveListSelection(by offset: Int) -> KeyPress.Result {
        guard let asset = inspectedAsset,
              let index = displayedItems.firstIndex(where: { $0.id == asset.id }) else {
            return .ignored
        }
        let next = min(max(index + offset, 0), displayedItems.count - 1)
        store.selection.selectSingle(displayedItems[next].id)
        return .handled
    }

    func pasteIntoDesk() {
        Task { await store.pasteFromSystemPasteboard() }
    }

    func copyAsset(_ asset: WeaveAsset) {
        Task {
            guard await store.copyToPasteboard(asset) else { return }
            copiedAssetID = asset.id
            try? await Task.sleep(for: .seconds(0.9))
            if copiedAssetID == asset.id { copiedAssetID = nil }
        }
    }

    func jadeIcon(for asset: WeaveAsset) -> JadeIconName {
        if asset.kind == .file, let badge = resolvedExtensionBadge(for: asset) {
            let fromBadge = JadeIconName.forFileExtension(badge)
            if fromBadge != .document { return fromBadge }
        }
        return JadeIconName.forAsset(asset)
    }

    func kindTitle(for kind: AssetKind) -> String {
        switch kind {
        case .image: localize("clipboard.filter.image")
        case .text: localize("clipboard.filter.text")
        case .file: localize("clipboard.filter.file")
        case .link: localize("clipboard.filter.link")
        }
    }

    func rowDetail(_ asset: WeaveAsset, model: AssetTileModel) -> String {
        let relativeTime = WeaveAssetFormatting.relativeTimeLabel(for: asset.updatedAt, localize: localize)
        if store.mistEnabled {
            return "\(kindTitle(for: asset.kind)) · \(relativeTime)"
        }
        let summary = model.visibleSummary(isPeeking: false)
        let detail = summary.hasPrefix(model.title) ? String(summary.dropFirst(model.title.count)) : summary
        let snippet = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        if asset.kind == .text && !snippet.isEmpty { return "\(model.metadataText) · \(snippet)" }
        return "\(kindTitle(for: asset.kind)) · \(model.metadataText) · \(relativeTime)"
    }

    func resolvedFileIcon(for asset: WeaveAsset) -> NSImage? {
        guard !store.mistEnabled, asset.kind == .file, case let .externalReference(_, path) = asset.payloadLocation else {
            return nil
        }
        return JadeFileIconCache.shared.icon(forFilePath: path)
    }

    func resolvedExtensionBadge(for asset: WeaveAsset) -> String? {
        guard asset.kind == .file else { return nil }
        let ext = (asset.defaultDisplayTitle as NSString).pathExtension
        return ext.isEmpty ? nil : ext.uppercased()
    }

    func handleDoubleClick(for asset: WeaveAsset) {
        guard !store.mistEnabled else { return }
        switch DeskStore.resolvedDoubleClickAction(
            store.doubleClickAction,
            canOpenWindow: onOpenAssetWindow != nil
        ) {
        case .quickLook:
            openQuickLook(for: asset)
        case .openWindow:
            onOpenAssetWindow?(asset)
        case .copy:
            copyAsset(asset)
        }
    }

    func openQuickLook(for asset: WeaveAsset) {
        guard !store.mistEnabled else { return }
        quickLookRequestGeneration &+= 1
        let requestGeneration = quickLookRequestGeneration
        quickPreviewAsset = nil
        Task {
            let opened = await store.previewWithQuickLook(asset)
            guard requestGeneration == quickLookRequestGeneration,
                  !opened,
                  !store.mistEnabled else {
                return
            }
            store.ensureThumbnail(for: asset)
            quickPreviewAsset = asset
        }
    }

    func makeTileModel(for asset: WeaveAsset) -> AssetTileModel {
        let formattedSize = WeaveAssetFormatting.formattedByteCount(asset.byteCount)
        let isExternal = asset.payloadLocation.isExternalUserFile
        return AssetTileModel(
            id: asset.id,
            kind: asset.kind,
            title: asset.preferredDisplayTitle,
            summary: asset.defaultSearchableText,
            metadataText: isExternal ? "\(localize("desk.badge.zeroCopy")) · \(formattedSize)" : formattedSize,
            isExternalReference: isExternal,
            isMissingSource: asset.sourceAvailability == .missingExternalFile,
            isPinned: asset.isPinned,
            isSelected: store.selection.selectedIDs.contains(asset.id),
            isDragSource: false,
            mistEnabled: store.mistEnabled
        )
    }

    func handleStreamRowClick(_ asset: WeaveAsset) {
        let flags = NSApp?.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) {
            store.selection.extendRange(to: asset.id, in: displayedItems.map(\.id))
        } else if flags.contains(.command) {
            store.selection.toggle(asset.id)
        } else {
            store.selection.selectSingle(asset.id)
        }
    }

    var isMetadataFieldFocused: Bool {
        isAliasFieldFocused || isTagFieldFocused
    }

    var canTriggerSpacebarQuickLook: Bool {
        pendingRemovalIDs == nil
            && quickPreviewAsset == nil
            && !isMetadataFieldFocused
            && !showingBatchMenu
            && !showingBatchFlowMenu
            && !store.mistEnabled
            && inspectedAsset != nil
    }

    func inspectorAliasAndTags(for asset: WeaveAsset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                JadeTextField(
                    placeholder: localize("clipboard.alias.placeholder"),
                    text: $aliasDraft,
                    height: 28,
                    radius: 8,
                    focus: $isAliasFieldFocused,
                    onSubmit: {
                        commitAlias(for: asset)
                    }
                )
                if aliasDraft != (asset.customAlias ?? "") {
                    JadePill(localize("component.action.confirm"), emphasis: .soft, height: 24, horizontalPadding: 8) {
                        commitAlias(for: asset)
                    }
                }
            }

            HStack(spacing: 6) {
                if !asset.tags.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(asset.tags, id: \.self) { tag in
                                JadeTagPill(title: "#\(tag)", emphasis: .soft) {
                                    removeTag(tag, from: asset)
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
                    focus: $isTagFieldFocused,
                    onSubmit: {
                        commitNewTag(for: asset)
                    }
                )
                .frame(width: asset.tags.isEmpty ? nil : 94)
            }
        }
    }

    func commitAlias(for asset: WeaveAsset) {
        let trimmed = aliasDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        aliasDraft = trimmed
        Task {
            let saved = await store.updateAssetMetadata(asset, customAlias: trimmed, tags: asset.tags)
            if !saved {
                JadeToastPresenter.shared.show(localize("desk.discovery.saveFailed"), tone: .warning)
            }
        }
    }

    func commitNewTag(for asset: WeaveAsset) {
        let draft = newTagDraft
        newTagDraft = ""
        let normalized = WeaveAsset.normalizedTags(asset.tags + [draft])
        guard normalized != asset.tags else { return }
        Task {
            let saved = await store.addTag(draft, to: asset)
            if !saved {
                JadeToastPresenter.shared.show(localize("desk.discovery.saveFailed"), tone: .warning)
            }
        }
    }

    func removeTag(_ tag: String, from asset: WeaveAsset) {
        Task {
            let saved = await store.removeTag(tag, from: asset)
            if !saved {
                JadeToastPresenter.shared.show(localize("desk.discovery.saveFailed"), tone: .warning)
            }
        }
    }

    func handleGridSelect(_ asset: WeaveAsset) {
        let flags = NSApp?.currentEvent?.modifierFlags ?? []
        if flags.contains(.shift) {
            store.selection.extendRange(to: asset.id, in: displayedItems.map(\.id))
        } else {
            store.selection.selectSingle(asset.id)
        }
        isListFocused = true
    }

    func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard !store.mistEnabled, DeskTransferInput.accepts(providers) else { return false }
        Task {
            let added = await store.ingestDroppedProviders(providers)
            reportDrop(added.count, offered: providers.count)
        }
        return true
    }

    func handleFileDrop(_ board: NSPasteboard) -> Bool {
        guard !store.mistEnabled else { return false }
        let count = board.pasteboardItems?.count ?? 0
        let payloads = DeskTransferInput.snapshot(board)
        guard !payloads.isEmpty else { return false }
        Task {
            let added = await store.ingestTransferPayloads(payloads)
            reportDrop(added.count, offered: count)
        }
        return true
    }

    private func reportDrop(_ count: Int, offered: Int) {
        guard !store.mistEnabled else { return }
        if count == 0 {
            JadeToastPresenter.shared.show(localize("desk.drop.failed"), tone: .error)
        } else if count < offered {
            JadeToastPresenter.shared.show(String(format: localize("desk.drop.partial"), count, offered), tone: .warning)
        } else {
            JadeToastPresenter.shared.show(localize("island.result.collected"), tone: .success)
        }
    }

    func presentImportPanel() {
        Task { @MainActor in
            let urls = await JadeFileDialog.open(selection: .filesAndFolders, allowsMultiple: true)
            if !urls.isEmpty {
                _ = await store.ingestDroppedURLs(urls)
            }
        }
    }

    func presentExportDestinationPanel() {
        Task { @MainActor in
            if let destination = await JadeFileDialog.open(
                selection: .folders,
                canCreateFolders: true,
                prompt: localize("desk.action.export")
            ).first {
                _ = await store.exportSelected(to: destination)
            }
        }
    }

    func taskStatusKey(for state: TaskState) -> String {
        switch state {
        case .queued, .running: "desk.task.status.running"
        case .succeeded: "desk.task.status.succeeded"
        case .failed: "desk.task.status.failed"
        case .cancelled: "desk.task.status.cancelled"
        }
    }
}

private struct DeskBatchActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let title: String
    let icon: JadeIconName
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        let isDark = colorScheme == .dark
        Button(action: action) {
            HStack(spacing: 8) {
                JadeIcon(
                    name: icon,
                    size: 23,
                    style: isHovered && !disabled ? .relief : .duoJade,
                    active: isHovered && !disabled
                )
                Text(title)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(
                        disabled
                            ? JadePalette.muted.opacity(0.65)
                            : (isHovered ? JadePalette.deep : JadePalette.ink)
                    )
                    .lineLimit(1)
            }
            .fixedSize()
            .frame(maxWidth: .infinity)
            .frame(height: 42)
            .background {
                if isHovered && !disabled {
                    Capsule()
                        .fill(.white.opacity(isDark ? 0.10 : 0.38))
                        .overlay {
                            Capsule().strokeBorder(.white.opacity(isDark ? 0.18 : 0.58), lineWidth: 0.8)
                        }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(JadePressableStyle(scale: 0.97))
        .onHover { JadeScrollActivity.shared.applyHover($0, to: &isHovered) }
        .animation(JadeMotion.resolve(JadeMotion.hover, reduceMotion: reduceMotion), value: isHovered)
        .disabled(disabled)
    }
}
