import AppKit
import SwiftUI
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveDesignSystem
import WeaveMediaUI

extension ClipboardHubView {
    // MARK: - Center Column (`.infinity`)

    var historyColumn: some View {
        VStack(alignment: .leading, spacing: 9) {
            historyToolbar

            if !store.mistEnabled,
               store.searchMode == .naturalLanguage,
               let plan = store.activeNLSearchPlan,
               plan.hasStructuredFilter {
                naturalLanguagePlanStrip(plan)
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -6))
            }

            if store.isPaused || store.captureState.isAccessRestricted || store.isSkipNextCopyArmed {
                captureStateBanner
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -8))
            }

            if store.pasteQueue.isActive || !store.pasteQueue.isEmpty {
                pasteQueueBanner
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: -8))
            }

            ZStack {
                if displayedItems.isEmpty {
                    VStack(spacing: 10) {
                        JadeIcon(name: hasActiveFilter ? .search : .clipboard, size: 36, style: .relief)
                        Text(localize(hasActiveFilter ? "component.results.none" : "clipboard.empty.title"))
                            .font(JadeTypography.sectionHeader)
                            .foregroundStyle(JadePalette.secondaryInk)
                        if hasActiveFilter || (!store.isPaused && !store.captureState.isAccessRestricted) {
                        Text(localize(!store.searchQuery.isEmpty && !store.isSearchRegexValid
                            ? "clipboard.search.invalidRegex"
                            : hasActiveFilter ? "component.results.tryAnotherSearch" : "clipboard.empty.subtitle"))
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(reduceMotion ? .identity : .opacity)
                } else {
                    historyList
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(JadeMotion.resolve(JadeMotion.page, reduceMotion: reduceMotion), value: store.viewMode)
            .animation(JadeMotion.resolve(JadeMotion.selection, reduceMotion: reduceMotion), value: store.isSortReversed)

            if selectedAssetIDs.count > 1 {
                multiSelectBatchBar
                    .transition(JadeMotion.revealTransition(reduceMotion: reduceMotion, offsetY: 10))
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jadeSurface(.shell, radius: 20)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.captureState)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: store.pasteQueue.isActive || !store.pasteQueue.isEmpty)
        .animation(JadeMotion.resolve(JadeMotion.enter, reduceMotion: reduceMotion), value: selectedAssetIDs.count > 1)
    }

    var multiSelectBatchBar: some View {
        let targets = multiSelectedAssets
        return HStack(spacing: 8) {
            JadeBadge(count: targets.count, style: .accent, compact: true)
            JadeCommandMenu(
                title: localize("clipboard.merge.menu"),
                icon: .merge,
                material: .celadonJade,
                height: 30
            ) {
                JadeMenuEntry.item(localize("clipboard.merge.newline"), icon: .merge) {
                    mergeAndCopy(targets, separator: "\n")
                }
                JadeMenuEntry.item(localize("clipboard.merge.comma"), icon: .mergeComma) {
                    mergeAndCopy(targets, separator: ", ")
                }
                JadeMenuEntry.item(localize("clipboard.merge.space"), icon: .mergeSpace) {
                    mergeAndCopy(targets, separator: " ")
                }
                JadeMenuEntry.divider(id: "clipboard.merge.divider")
                JadeMenuEntry.item(localize("clipboard.merge.custom"), icon: .sliders) {
                    showingCustomMergeSheet = true
                }
            }

            JadePill(localize("clipboard.queue.enqueue"), icon: .queue, emphasis: .soft, height: 30, horizontalPadding: 10) {
                store.enqueueToPasteQueue(targets.map(\.id))
            }

            JadePill(localize("capture.action.collect"), icon: .saveToDesk, emphasis: .soft, height: 30, horizontalPadding: 10) {
                let ids = selectedAssetIDs
                selectedAssetIDs.removeAll()
                Task { await store.promoteBatchToDesk(ids) }
            }

            if let onSendToFlow {
                let matchingFlows = store.mistEnabled ? [] : (matchingFlowsForAssets?(targets) ?? [])
                if !matchingFlows.isEmpty, let onRunFlowForAssets {
                    JadeCommandMenu(
                        title: localize("desk.batch.sendToFlow"),
                        icon: .flow,
                        material: .celadonJade,
                        height: 30
                    ) {
                        for flow in matchingFlows.prefix(6) {
                            JadeMenuEntry.item(
                                flow.name,
                                id: "clip.batch.flow.\(flow.id.uuidString)",
                                icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                            ) {
                                let ids = selectedAssetIDs
                                selectedAssetIDs.removeAll()
                                onRunFlowForAssets(flow.id, ids)
                            }
                        }
                        JadeMenuEntry.divider(id: "clip.batch.flow.div")
                        JadeMenuEntry.item(localize("flow.action.openInStudio"), icon: .openExternal) {
                            let ids = selectedAssetIDs
                            selectedAssetIDs.removeAll()
                            onSendToFlow(ids)
                        }
                    }
                } else {
                    JadePill(localize("desk.batch.sendToFlow"), icon: .flow, emphasis: .soft, height: 30, horizontalPadding: 10) {
                        let ids = selectedAssetIDs
                        selectedAssetIDs.removeAll()
                        onSendToFlow(ids)
                    }
                }
            }

            Spacer(minLength: 0)

            JadeIconButton(icon: .trash, title: localize("clipboard.action.delete"), size: 30) {
                let ids = selectedAssetIDs
                selectedAssetIDs.removeAll()
                Task { await store.removeBatch(ids) }
            }

            JadePill(localize("component.action.cancel"), height: 28, horizontalPadding: 9) {
                selectedAssetIDs.removeAll()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .jadeSurface(.card, radius: 14)
    }

    var historyList: some View {
        let currentSelectedID = selectedAsset?.id
        let indexByID = store.displayedIndexByID
        let queueOrdinals = store.pasteQueue.ordinalByAssetID
        let portalWindowIDs = openAssetWindowIDs?() ?? []

        return ScrollViewReader { proxy in
            ScrollView {
                if store.viewMode == .grid {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)
                        ],
                        spacing: 10
                    ) {
                        ForEach(displayedItems) { asset in
                            historyEntry(
                                asset,
                                index: indexByID[asset.id] ?? 0,
                                queueOrdinal: queueOrdinals[asset.id],
                                currentSelectedID: currentSelectedID,
                                portalWindowIDs: portalWindowIDs
                            )
                        }
                    }
                    .padding(2)
                } else {
                    let buckets = store.displayedTimelineBuckets
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(buckets) { bucket in
                            JadeSectionHeader(localize(bucket.section.localizationKey), showsRule: true)
                                .padding(.top, bucket.section == buckets.first?.section ? 0 : 6)
                                .padding(.horizontal, 4)

                            ForEach(bucket.items) { asset in
                                historyEntry(
                                    asset,
                                    index: indexByID[asset.id] ?? 0,
                                    queueOrdinal: queueOrdinals[asset.id],
                                    currentSelectedID: currentSelectedID,
                                    portalWindowIDs: portalWindowIDs
                                )
                            }
                        }
                    }
                    .padding(2)
                }
                if store.hasMoreHistory {
                    JadePill(localize("component.action.more"), icon: .chevronDown, height: 34) {
                        store.loadMoreHistory()
                    }
                    .padding(.vertical, 6)
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: selectedAssetID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .focusable()
        .focused($isHistoryFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { moveSelection(by: -1) }
        .onKeyPress(.downArrow) { moveSelection(by: 1) }
        .onKeyPress(.space) {
            guard let selectedAsset else { return .ignored }
            openQuickLook(for: selectedAsset)
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "c")) { press in
            guard isHistoryFocused, press.modifiers == .command, let selectedAsset else { return .ignored }
            if selectedAssetIDs.count > 1 {
                mergeAndCopy(multiSelectedAssets, separator: "\n")
            } else {
                copy(selectedAsset, allowDirectPaste: false)
            }
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "z")) { press in
            guard isHistoryFocused, press.modifiers == .command else { return .ignored }
            guard (!store.mistEnabled && store.canUndoLastDelete) || store.canUndoLastTextEdit else { return .ignored }
            performUndo()
            return .handled
        }
        .onKeyPress(keys: [.return]) { press in
            guard let selectedAsset else { return .ignored }
            if selectedAssetIDs.count > 1 {
                mergeAndCopy(multiSelectedAssets, separator: "\n", allowDirectPaste: true)
            } else {
                let formatOverride: Bool? = press.modifiers.contains(.shift) ? !store.settings.clipboardPrefersPlainText : nil
                copy(selectedAsset, plainTextOnly: formatOverride)
            }
            return .handled
        }
    }

    func handleRowSelection(_ asset: WeaveAsset) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selectedAssetIDs.isEmpty, let current = selectedAssetID {
                selectedAssetIDs.insert(current)
            }
            if selectedAssetIDs.contains(asset.id) {
                selectedAssetIDs.remove(asset.id)
            } else {
                selectedAssetIDs.insert(asset.id)
            }
            selectedAssetID = asset.id
        } else if flags.contains(.shift),
                  let anchorID = selectedAssetID,
                  let startIdx = displayedItems.firstIndex(where: { $0.id == anchorID }),
                  let endIdx = displayedItems.firstIndex(where: { $0.id == asset.id }) {
            let range = min(startIdx, endIdx)...max(startIdx, endIdx)
            selectedAssetIDs = Set(displayedItems[range].map(\.id))
            selectedAssetID = asset.id
        } else {
            selectedAssetIDs = [asset.id]
            selectedAssetID = asset.id
        }
        isHistoryFocused = true
    }

    private func historyEntry(
        _ asset: WeaveAsset,
        index: Int,
        queueOrdinal: Int?,
        currentSelectedID: UUID?,
        portalWindowIDs: Set<UUID>
    ) -> some View {
        let isInspected = asset.id == currentSelectedID
        return entryRow(
            for: asset,
            index: index,
            queueOrdinal: queueOrdinal,
            isSelected: isInspected || selectedAssetIDs.contains(asset.id)
        )
        .background {
            if onOpenAssetWindow != nil && (isInspected || portalWindowIDs.contains(asset.id)) {
                Color.clear
                    .jadeWindowPortalAnchor(id: "clipboard.asset.\(asset.id.uuidString)", cornerRadius: 16)
                    .allowsHitTesting(false)
            }
        }
        .id(asset.id)
        .onAppear { store.ensureThumbnail(for: asset) }
    }

    private func entryRow(for asset: WeaveAsset, index: Int, queueOrdinal: Int?, isSelected: Bool) -> some View {
        let isRowMasked = store.mistEnabled && hoveredRowID != asset.id
        let titleRaw = isRowMasked ? MistShieldMask.fixedPlaceholder : asset.preferredDisplayTitle
        let titleAttributed = ClipboardSearchHighlighter.attributedText(
            titleRaw,
            query: store.searchQuery,
            mode: store.searchMode,
            mistEnabled: store.mistEnabled,
            highlightBackground: JadePalette.jade.opacity(0.26),
            highlightForeground: JadePalette.deep
        )
        let relativeTime = ClipboardStore.relativeTimeLabel(for: asset.updatedAt, localize: localize)
        // TC-SIG-06: Never expose per-item byte counts or source app icons while Mist Shield masks the row.
        let detailText = isRowMasked
            ? "\(filterTitle(for: asset.kind)) · \(relativeTime)"
            : "\(filterTitle(for: asset.kind)) · \(ClipboardStore.formattedByteCount(asset.byteCount)) · \(relativeTime)"
        let sourceIcon = isRowMasked ? nil : asset.sourceBundleID.flatMap { ClipboardStore.sourceAppIcon(forBundleID: $0) }

        return HStack(spacing: 6) {
            Button {
                handleRowSelection(asset)
            } label: {
                HStack(spacing: 10) {
                    ClipboardHistoryThumbnail(store: store, asset: asset, isMasked: isRowMasked)
                    VStack(alignment: .leading, spacing: 3.5) {
                        HStack(spacing: 6) {
                            if let queueOrdinal {
                                Text(ClipboardPasteQueue.circledBadge(for: queueOrdinal))
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(JadeMaterial.amberHoney.resolvedSoftSelectionSpec(for: colorScheme).foreground)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            Text(titleAttributed)
                                .font(JadeTypography.cardTitle)
                                .foregroundStyle(JadePalette.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                            if !isRowMasked, let formatLabel = asset.richTextFormatLabel {
                                Text(formatLabel)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(JadePalette.deep)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(JadePalette.jade.opacity(0.16), in: Capsule())
                            }
                            if !isRowMasked && asset.isMultiFileBundle {
                                Text(String(format: localize("clipboard.fileBundle.count"), asset.bundledFilePaths.count))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(JadePalette.deep)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(JadePalette.jade.opacity(0.16), in: Capsule())
                            }
                            if !isRowMasked && asset.hasDetectedQRCodes {
                                Text(verbatim: "QR")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(JadePalette.deep)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(JadePalette.jade.opacity(0.16), in: Capsule())
                            }
                            if !isRowMasked, let text = asset.readableText,
                               ClipboardSnippetTemplateEngine.hasTemplateVariables(in: text) {
                                Text(verbatim: "{{}}")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(JadePalette.deep)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(JadePalette.jade.opacity(0.16), in: Capsule())
                            }
                            if index < 9 {
                                JadeKeycapBadge("⌘\(index + 1)")
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        HStack(spacing: 5) {
                            if let sourceIcon {
                                Image(nsImage: sourceIcon)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 13, height: 13)
                                    .accessibilityHidden(true)
                            }
                            Text(detailText)
                                .font(JadeTypography.caption)
                                .foregroundStyle(JadePalette.muted)
                                .monospacedDigit()
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                            if !isRowMasked && !asset.tags.isEmpty {
                                ForEach(asset.tags.prefix(2), id: \.self) { tag in
                                    Text("#\(tag)")
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(JadePalette.deep)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(JadePalette.jade.opacity(0.14), in: Capsule())
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .simultaneousGesture(TapGesture(count: 2).onEnded { copy(asset) })

            Button {
                Task { await store.togglePin(asset) }
            } label: {
                JadeIcon(
                    name: asset.isPinned ? .pinFilled : .pin,
                    size: 21,
                    style: asset.isPinned ? .relief : .duoJade,
                    material: asset.isPinned ? .cinnabarRed : nil
                )
                .frame(width: 32, height: 34)
            }
            .buttonStyle(JadePressableStyle(scale: 0.90))
            .jadeTooltip(
                localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                icon: asset.isPinned ? .pinFilled : .pin
            )
            .accessibilityLabel(localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"))
        }
        .padding(.horizontal, 12)
        .frame(height: 76)
        .jadeSurface(.card, radius: 16, selected: isSelected)
        .jadeHoverTrigger()
        .onHover { hovering in
            // Only track `hoveredRowID` while Mist Shield is active (un-redacting hovered row);
            // otherwise avoid triggering full ClipboardHubView body invalidations on pointer sweeps.
            guard store.mistEnabled else {
                if hoveredRowID != nil { hoveredRowID = nil }
                return
            }
            if hovering {
                if hoveredRowID != asset.id { hoveredRowID = asset.id }
            } else if hoveredRowID == asset.id {
                hoveredRowID = nil
            }
        }
        .onDrag { store.makeDragItemProvider(for: asset) }
        .jadeContextMenu {
            JadeMenuEntry.item(localize("capture.action.copy"), icon: .copy) {
                copy(asset, allowDirectPaste: false)
            }
            if !store.mistEnabled, store.settings.clipboardPrefersPlainText, asset.isRichText || asset.kind == .link {
                JadeMenuEntry.item(localize("clipboard.action.copyOriginalFormat"), icon: .copyRichFormat) {
                    copy(asset, plainTextOnly: false, allowDirectPaste: false)
                }
            }
            if let text = asset.readableText, !store.mistEnabled {
                JadeMenuEntry.item(localize("clipboard.action.copyPlainText"), icon: .text) {
                    copy(asset, plainTextOnly: true, allowDirectPaste: false)
                }
                if ClipboardSnippetTemplateEngine.hasTemplateVariables(in: text) {
                    JadeMenuEntry.item(localize("clipboard.action.copyRawTemplate"), icon: .code) {
                        copy(asset, plainTextOnly: true, allowDirectPaste: false, expandTemplate: false)
                    }
                }
                JadeMenuEntry.item(localize("clipboard.action.edit"), icon: .pencil) {
                    beginEditing(asset, initialText: text)
                }
                let transforms = AssetContextDetector.applicableTransforms(for: text)
                if !transforms.isEmpty {
                    JadeMenuEntry.submenu(
                        localize("clipboard.action.transform"),
                        icon: .textClean,
                        items: transforms.map { kind in
                            JadeMenuEntry.item(localize(kind.localizationKey), id: "transform.\(kind.id)", icon: JadeIconName.resolve(kind.iconName, fallback: .textClean)) {
                                runTransform(kind, on: asset, replaceInPlace: false)
                            }
                        }
                    )
                }
                JadeMenuEntry.submenu(
                    localize("clipboard.split.menu"),
                    icon: .split,
                    items: SplitCopyDelimiter.allCases.map { delimiter in
                        JadeMenuEntry.item(
                            localize(delimiter.localizationKey),
                            id: "split.\(delimiter.id)",
                            icon: .split
                        ) {
                            Task {
                                let count = await store.splitAndEnqueue(asset, delimiter: delimiter)
                                if count > 0 {
                                    JadeToastPresenter.shared.show(
                                        String(format: localize("clipboard.split.enqueued"), count),
                                        tone: .success
                                    )
                                } else {
                                    JadeToastPresenter.shared.show(
                                        localize("clipboard.split.nothingToSplit"),
                                        tone: .info
                                    )
                                }
                            }
                        }
                    }
                )
            }
            if asset.kind == .image, !store.mistEnabled {
                let busy = store.ocrInFlightIDs.contains(asset.id)
                JadeMenuEntry.item(ocrActionTitle(for: asset, busy: busy), icon: .ocr, enabled: !busy) {
                    runOCR(for: asset)
                }
            }
            if !store.mistEnabled && !asset.detectedQRPayloads.isEmpty {
                if asset.detectedQRPayloads.count == 1, let payload = asset.detectedQRPayloads.first {
                    if let url = qrWebURL(for: payload) {
                        JadeMenuEntry.submenu(localize("clipboard.qr.menu"), icon: .qrCode) {
                            JadeMenuEntry.item(localize("clipboard.action.openQR"), icon: .openExternal) {
                                NSWorkspace.shared.open(url)
                            }
                            JadeMenuEntry.item(localize("clipboard.action.copyQR"), icon: .copy) {
                                copyQRPayload(payload, assetID: asset.id)
                            }
                        }
                    } else {
                        JadeMenuEntry.item(localize("clipboard.action.copyQR"), icon: .qrCode) {
                            copyQRPayload(payload, assetID: asset.id)
                        }
                    }
                } else {
                    JadeMenuEntry.submenu(
                        localize("clipboard.qr.menu"),
                        icon: .qrCode,
                        items: Array(asset.detectedQRPayloads.prefix(6).enumerated()).map { idx, payload in
                            let label = truncatedQRLabel(payload)
                            if let url = qrWebURL(for: payload) {
                                return JadeMenuEntry.item(label, id: "clip.qr.\(asset.id).\(idx)", icon: .openExternal) {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            return JadeMenuEntry.item(label, id: "clip.qr.\(asset.id).\(idx)", icon: .copy) {
                                copyQRPayload(payload, assetID: asset.id)
                            }
                        }
                    )
                }
            }
            if !store.mistEnabled && asset.payloadLocation.isExternalUserFile {
                JadeMenuEntry.item(localize("weft.action.copyPath"), icon: .copyPath) {
                    copyFilePaths(for: asset)
                }
            }
            JadeMenuEntry.divider(id: "clip.ctx.1.\(asset.id)")
            JadeMenuEntry.item(localize("desk.action.preview"), icon: .eye) {
                openQuickLook(for: asset)
            }
            JadeMenuEntry.item(localize("capture.action.collect"), icon: .saveToDesk) {
                Task { await store.promoteToDesk(asset) }
            }
            JadeMenuEntry.item(localize("clipboard.queue.enqueue"), icon: .queue) {
                store.enqueueToPasteQueue([asset.id])
            }
            if let onSendToFlow {
                let matchingFlows = store.mistEnabled ? [] : (matchingFlowsForAssets?([asset]) ?? [])
                if !matchingFlows.isEmpty, let onRunFlowForAssets {
                    JadeMenuEntry.submenu(
                        localize("desk.batch.sendToFlow"),
                        icon: .flow,
                        items: matchingFlows.prefix(6).map { flow in
                            JadeMenuEntry.item(
                                flow.name,
                                id: "clip.ctx.flow.\(flow.id.uuidString)",
                                icon: JadeIconName.resolve(flow.iconName, fallback: .flow)
                            ) {
                                onRunFlowForAssets(flow.id, [asset.id])
                            }
                        } + [
                            JadeMenuEntry.divider(id: "clip.ctx.flow.div.\(asset.id)"),
                            JadeMenuEntry.item(
                                localize("flow.action.openInStudio"),
                                id: "clip.ctx.flow.open.\(asset.id)",
                                icon: .openExternal
                            ) {
                                onSendToFlow([asset.id])
                            }
                        ]
                    )
                } else {
                    JadeMenuEntry.item(localize("desk.batch.sendToFlow"), icon: .flow) {
                        onSendToFlow([asset.id])
                    }
                }
            }
            if !store.mistEnabled, let hint = detectedHint(for: asset) {
                JadeMenuEntry.item(localize(hint.localizationKey), icon: contextHintIcon(for: hint)) {
                    performContextAction(hint)
                }
            }
            JadeMenuEntry.item(
                localize(asset.isPinned ? "component.asset.unpin" : "component.asset.pin"),
                icon: asset.isPinned ? .pinFilled : .pin
            ) {
                Task { await store.togglePin(asset) }
            }
            if !store.mistEnabled && !store.pinboards.isEmpty {
                JadeMenuEntry.submenu(
                    localize("clipboard.boards.assignMenu"),
                    icon: .bookmark,
                    items: store.pinboards.map { board in
                        let isMember = asset.boardIDs.contains(board.id)
                        let icon = isMember ? JadeIconName.check : JadeIconName.resolve(board.iconName, fallback: .bookmark)
                        return JadeMenuEntry.item(board.name, id: "clip.board.\(board.id.uuidString)", icon: icon) {
                            Task { _ = await store.toggleBoardMembership(asset, boardID: board.id) }
                        }
                    }
                )
            }
            if !store.mistEnabled, onExcludeSource != nil,
               let bundleID = asset.sourceBundleID, !bundleID.isEmpty,
               bundleID != Bundle.main.bundleIdentifier,
               !store.settings.excludedClipboardBundleIDs.contains(bundleID) {
                JadeMenuEntry.item(localize("clipboard.exclude.action"), icon: .shield) {
                    let info = SourceAppMetadataResolver.shared.resolve(bundleID: bundleID, fallbackName: bundleID)
                    confirmSourceHistoryRemoval = false
                    sourceHistoryCount = nil
                    sourceExclusion = ClipboardSourceExclusion(id: bundleID, name: info.displayName)
                }
            }
            JadeMenuEntry.divider(id: "clip.ctx.2.\(asset.id)")
            JadeMenuEntry.item(localize("clipboard.action.delete"), icon: .trash, role: .destructive) {
                Task { await store.remove(asset) }
            }
        }
    }

}

private struct ClipboardHistoryThumbnail: View {
    let store: ClipboardStore
    let asset: WeaveAsset
    let isMasked: Bool

    var body: some View {
        let resolvedBundleThumb: (path: String, image: NSImage)? = {
            guard asset.isMultiFileBundle else { return nil }
            for path in asset.allExternalFilePaths.prefix(3) {
                if let img = store.filePathThumbnails[path] {
                    return (path, img)
                }
            }
            return nil
        }()
        if let bundleThumb = resolvedBundleThumb {
            if isMasked {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(JadePalette.recessedWell)
                    JadeIcon(name: .mistVeil, size: 22, style: .relief)
                }
                .frame(width: 74, height: 52)
            } else {
                let isVideo = WeftSlipcasePreviewTileView.isVideoPath(bundleThumb.path)
                let isImage = WeftSlipcasePreviewTileView.isImagePath(bundleThumb.path)
                let isDocumentCrop = !isVideo && !isImage
                ZStack(alignment: .bottomTrailing) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(JadePalette.recessedWell)
                        .overlay {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(JadePalette.ink.opacity(0.12), lineWidth: 0.65)
                        }
                        .frame(width: 68, height: 48)
                        .offset(x: 3, y: 2)

                    Image(nsImage: bundleThumb.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 68, height: 48, alignment: isDocumentCrop ? .top : .center)
                        .clipShape(.rect(cornerRadius: 9))
                        .overlay {
                            if isVideo {
                                JadeVideoPlayBadge(diameter: 20)
                            }
                        }
                        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.75), lineWidth: 0.9) }
                        .offset(x: -3, y: -2)
                }
                .frame(width: 74, height: 52)
                .accessibilityHidden(true)
            }
        } else if let thumb = store.thumbnails[asset.id] {
            if isMasked {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(JadePalette.recessedWell)
                    JadeIcon(name: .mistVeil, size: 22, style: .relief)
                }
                .frame(width: 74, height: 52)
            } else {
                let icon = JadeIconName.forAsset(asset)
                let isVideo = icon == .video
                let isDocumentCrop = asset.kind == .file && !isVideo && icon != .image
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 74, height: 52, alignment: isDocumentCrop ? .top : .center)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay {
                        if isVideo {
                            JadeVideoPlayBadge(diameter: 22)
                        }
                    }
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.65), lineWidth: 0.8) }
                    .accessibilityHidden(true)
            }
        } else {
            JadeGlyph(JadeIconName.forAsset(asset), size: 52)
        }
    }
}
